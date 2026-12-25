#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('HomeMigrate','HomeSignIn','HomeDesktop','HomeStarter','HomeStatus','Scheduled')][string]$Operation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$desktopBootstrapClock=if($Operation -ceq 'HomeDesktop'){[Diagnostics.Stopwatch]::StartNew()}else{$null}

# Setup is intentionally unavailable in this preview.
if($Operation -cnotin @('Scheduled','HomeSignIn','HomeDesktop','HomeStarter','HomeStatus')){exit 78}
if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){exit 77}
try{
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if(-not $actor.IsAuthenticated -or $actor.IsSystem -or $self.SessionId -eq 0 -or
            ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){exit 77}
        $sid=$actor.User.Value
        if($sid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){exit 77}
    }finally{$actor.Dispose();$self.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){exit 77}
    $root=Join-Path $local 'CafeLauncher\Managed'
    $pin='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
    $core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
    if($Operation -cin @('HomeSignIn','HomeStarter','HomeDesktop','HomeStatus')){
        # Internally chosen controller path only. The installed bytes must
        # match the controller independently approved by the startup receipt.
        $exe=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
        $controllerHash=& $core {param($e) Get-CafeManagedSHA (Read-CafeManagedBytes $e 32MB)} $exe
        $gitHubSignIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking -PassThru
        if($Operation -ceq 'HomeStatus'){
            # Fixed native read-only operation, no legacy fallback or status file.
            # The parent retains the verified script/resources and the fixed image
            # is held while the module revalidates the actual protected receipt.
            $lease=$null
            try{
                & $core {param($p) Assert-CafeManagedPath $p} $exe
                $lease=[IO.FileStream]::new($exe,'Open','Read','Read')
                $result=& $gitHubSignIn {param($o,$h,$f) Get-CafeHomeControllerReadOnlyStatus $o $h $f} $sid $controllerHash $lease
                $response=& $gitHubSignIn {param($r,$h) ConvertTo-CafeHomeControllerStatusReceipt $r $h} $result $controllerHash
                [Console]::WriteLine($response)
                exit 0
            }finally{if($lease){$lease.Dispose()}}
        }
        if($Operation -ceq 'HomeStarter'){
            $status=& $gitHubSignIn {param($o,$h) Start-CafeCommittedGitHubStarter $o $h} $sid $controllerHash
            if($status -cin @('LaunchRequested','AlreadyRunning','NotEnrolledOrOff')){exit 0}
            exit 75
        }
        if($Operation -ceq 'HomeDesktop'){
            $bootstrapMs=[Math]::Min(60000L,$desktopBootstrapClock.ElapsedMilliseconds)
            $status=& $gitHubSignIn {
                param($o,$h,$ms,$native)
                Invoke-CafeCommittedGitHubHomeDesktop -PairedUserSid $o -AuthenticatedControllerSha256 $h -BootstrapMilliseconds $ms -NativeTimings $native
            } $sid $controllerHash $bootstrapMs ([string]$env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS)
            if($status -ceq 'Closed'){exit 0}
            if($status -cne 'NoGitHubEnrollment'){
                Add-Type -AssemblyName System.Windows.Forms
                $message=if($status -ceq 'CS2Running'){'Close CS2 before opening managed Cafe.'}elseif($status -ceq 'DesktopBusy'){'Cafe is already open. Return to its existing window.'}elseif($status -ceq 'Busy'){'Cafe Home Agent is temporarily busy. Try again when it is idle.'}elseif($status -ceq 'DesktopPayloadFailed'){'Cafe was verified, but its window encountered an error. No portable copy was opened.'}else{'The managed Home launcher could not be verified. No portable copy was opened.'}
                $null=[Windows.Forms.MessageBox]::Show($message,'Cafe Home',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)
                exit 75
            }
        }else{
        $version='CAFE_REVIEW_CONTROLLER_VERSION'
        if($version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){$version=''}
        $boot=& $gitHubSignIn {
            param($owner,$hash,$version)
            Invoke-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $owner -AuthenticatedControllerSha256 $hash -ControllerVersion $version
        } $sid $controllerHash $version
        # The task itself has only an exit code; retain the exact safe boot result.
        try{& $gitHubSignIn {param($r,$status) Write-CafeHomeControllerMaintenanceDiagnostic @{Root=$r} HomeSignIn ControllerResult $status} $root $boot}catch{}
        if($boot -cin @('VerifiedTrayClosed','VerifiedTrayAlreadyRunning','StartupDisabled','VerifiedTrayControllerMaintenanceAcknowledged')){exit 0}
        # Never route an incomplete, changed or rejected GitHub enrollment to
        # the publisher-signed implementation. A prior legacy install can continue.
        if($boot -cne 'NoGitHubEnrollment'){exit 75}
        }
    }
    $approval=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
    $migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
    $supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -PassThru
    $scheduled=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeScheduledRoute.psm1') -DisableNameChecking -PassThru

    $owned=& $migration {param($p) Get-MigrationPath $p -Directory} $root
    if(& $migration {param($r) Test-MigrationItem (Join-Path $r 'home-clean-enrolled.bin')} $owned){
        if(& $migration {param($r) Test-MigrationItem (Join-Path $r 'migration.json')} $owned){exit 77}
        $authority=& $migration {param($r,$p) Read-MigrationCleanEnrollment $r $p} $owned $pin
        $installedReader=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeInstallPreflight.psm1') -DisableNameChecking -PassThru
        $checked=& $installedReader {
            param($sid,$v,$hash)
            Get-CafeManagedInstalledControllerEvidence -PairedUserSid $sid -ControllerVersion $v -IndependentControllerManifestSha256 $hash
        } $sid $authority.controllerVersion $authority.controllerManifestSha256
        if($checked.Status -cne 'VerifiedInstalledBytes' -or $checked.ControllerSha256 -cne $authority.controllerSha256){exit 77}
        $taskPlan=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -DisableNameChecking -PassThru
        $taskIO=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskApply.psm1') -DisableNameChecking -PassThru
        $nativeSessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        $plans=& $taskPlan {
            param($o,$l)
            $sign=New-CafeManagedCleanSignInTaskPlan -OwnerSid $o -InteractiveSid $o -LocalAppData $l -Mode HomePC -FreshCheckInVerified -ControllerVerified -LocalOptIn
            $sched=New-CafeManagedHomeTaskPlan -PairOwnerSid $o -InteractiveUserSid $o -LocalAppData $l -Mode HomePC -SignedPairVerified -TrustedControllerVerified -MigrationVerified -HomeUpdateOptIn
            if($sign.Status -cne 'CreateOnlyPending' -or $sched.Status -cne 'CreateOnlyPending'){throw 'Unexpected clean task plans.'}
            return @($sign.Task,$sched.Task)
        } $sid $local
        $planBody=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $plans -Depth 5 -Compress))
        if((& $core {param($b) Get-CafeManagedSHA $b} $planBody) -cne $authority.taskPairSha256){exit 77}
        $routes=& $taskIO {param($a,$b) New-CafeNativeCleanTaskAdapters $a $b {$false}} $plans[0] $plans[1]
        $clean={
            param($store)
            if($store -ine $owned -or (& $nativeSessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
            try{
                if(& $migration {param($r) Test-MigrationItem (Join-Path $r 'migration.json')} $owned){return $false}
                $now=& $migration {param($r,$p) Read-MigrationCleanEnrollment $r $p} $owned $pin
                if($now.nonce -cne $authority.nonce -or $now.taskPairSha256 -cne $authority.taskPairSha256 -or $now.controllerSha256 -cne $authority.controllerSha256){return $false}
                foreach($task in $plans){if((& $routes.Read $task) -cne 'Exact'){return $false}}
                return $true
            }catch{return $false}
        }.GetNewClosure()
        if(-not (& $clean $owned)){exit 77}
        if($Operation -ceq 'Scheduled'){
            $result=& $scheduled {
                param($owner,$publisher,$digest,$idle)
                Invoke-CafeManagedHomeScheduledRoute -PairedUserSid $owner -IndependentPublisherPin $publisher -AuthenticatedControllerSha256 $digest -InteractiveIdleCheck $idle
            } $sid $pin $authority.controllerSha256 $clean
            if($result.Status -cin @('Updated','UpToDate')){exit 0}
            exit 75
        }
        if($Operation -ceq 'HomeSignIn'){
            $windows=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
            $status=& $windows {
                param($owner,$publisher,$idle)
                Start-CafeManagedHomeAgentAtSignIn -OwnerSid $owner -IndependentPublisherPin $publisher -InteractiveIdleCheck $idle
            } $sid $pin $clean
            if($status -cin @('LaunchRequested','AlreadyRequested')){exit 0}
            exit 75
        }
        if($Operation -ceq 'HomeDesktop'){
            $desktop=Import-Module (Join-Path $PSScriptRoot 'CafeManagedDesktop.psm1') -DisableNameChecking -PassThru
            $provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
            $encoding=[Text.UTF8Encoding]::new($false,$true)
            $eligible={
                try{
                    if(-not (& $clean $owned)){return $false}
                    return (& $provision {
                        param($area,$utf)
                        $remote=Join-Path $area 'HomeRemote'
                        $null=Resolve-Artifact (Join-Path $remote 'Device.json') $false
                        if(Test-ArtifactExists (Join-Path $remote 'UnpairPending')){return $false}
                        return (($utf.GetString((Read-Artifact (Join-Path $area 'DeviceSettings.json') 1MB))|ConvertFrom-Json).Environment -ceq 'HomePC')
                    } (Join-Path $local 'CafeLauncher') $encoding)
                }catch{return $false}
            }.GetNewClosure()
            $result=& $desktop {
                param($r,$check)
                Invoke-CafeManagedDesktopLaunch -Root $r -IsEligible $check -StartVerified {
                    param($selected)
                    $info=New-CafeManagedDesktopProcessInfo -LauncherPath $selected.LauncherPath -LauncherSha256 $selected.LauncherSha256
                    return [Diagnostics.Process]::Start($info)
                } -WaitForExit {
                    param($process)
                    $process.WaitForExit()
                    return ($process.HasExited -and $process.ExitCode -eq 0)
                }
            } $owned $eligible
            if($result.Status -ceq 'Closed'){exit 0}
            exit 75
        }
        exit 78
    }
    $fence=& $supervisor {param($r) Enter-CafeManagedActivityFence -Root $r} $owned
    if($fence -isnot [IO.FileStream]){exit 75}
    try{
        # The receipt and signed route intent bind this exact executable to the
        # current user's committed install. Never trust a hash from the task.
        $record=& $approval {param($r) Read-HomeCommittedRouteApproval $r} $owned
        if($record.Commit.Publisher -cne $pin -or $record.Commit.HomeIntent -cne $record.Digest){exit 77}
        $utf=[Text.UTF8Encoding]::new($false,$true)
        $hint=$utf.GetString($record.Intent)|ConvertFrom-Json
        if(!$hint -or $hint.ownerSid -cne $sid -or $hint.controllerSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
            $hint.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){exit 77}
        $policy=@{Root=$owned;OwnerSid=$sid;Pin=$pin;Controller=$hint.controllerSha256;Version=$hint.version}
        $intent=& $approval {param($b,$s,$p) Read-HomeFinalizationIntent $b $s $p} $record.Intent $record.Signature $policy
        $approved=& $approval {param($p,$h,$f) Test-HomePreparedRouteWitness $p $h $f} $policy $record.Digest $fence
        if($approved -isnot [bool] -or -not $approved){exit 77}
        # The file hash is also checked by the signed task route before every
        # updater action. Retain the original immutable witness and key pin.
        $exe=Join-Path $owned 'entry\CafeManagedUpdateHost.exe'
        $actual=& $core {param($e) Get-CafeManagedSHA (Read-CafeManagedBytes $e 32MB)} $exe
        if($actual -cne $policy.Controller){exit 77}
    }finally{$fence.Dispose()}

    $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
    $taskIdle={
        param($store)
        if($store -ine $owned -or (& $sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
        try{
            $mark=& $migration {param($r) Read-MigrationCommit (Read-MigrationFile (Join-Path $r 'migration.json') 256)} $owned
            return ($mark.Publisher -ceq $pin -and $mark.HomeIntent -ceq $record.Digest)
        }catch{return $false}
    }.GetNewClosure()
    if($Operation -ceq 'HomeDesktop'){
        $expected=$intent.routes[0]
        if($expected.Name -cne 'Desktop' -or $expected.After -isnot [string]){exit 77}
        $routeModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking -PassThru
        $desktop=Import-Module (Join-Path $PSScriptRoot 'CafeManagedDesktop.psm1') -DisableNameChecking -PassThru
        $route=& $routeModule {
            param($s,$digest)
            New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $s -AuthenticatedControllerSha256 $digest -ExplicitConsent
        } $sid $policy.Controller
        $desktopCheck={
            try{
                if(-not (& $taskIdle $owned)){return $false}
                if((& $route.ReadRoute 'Desktop') -cne $expected.After){return $false}
                $homeRemote=Join-Path $local 'CafeLauncher\HomeRemote'
                return (& $migration {
                    param($c,$remote,$encoding)
                    $null=Get-MigrationPath (Join-Path $remote 'Device.json')
                    if(Test-MigrationItem (Join-Path $remote 'UnpairPending')){return $false}
                    $bytes=Read-MigrationFile (Join-Path $c 'DeviceSettings.json') 1MB
                    return (($encoding.GetString($bytes)|ConvertFrom-Json).Environment -ceq 'HomePC')
                } (Join-Path $local 'CafeLauncher') $homeRemote $utf)
            }catch{return $false}
        }.GetNewClosure()
        $launched=& $desktop {
            param($r,$eligible)
            Invoke-CafeManagedDesktopLaunch -Root $r -IsEligible $eligible -StartVerified {
                param($selected)
                $info=New-CafeManagedDesktopProcessInfo -LauncherPath $selected.LauncherPath -LauncherSha256 $selected.LauncherSha256
                return [Diagnostics.Process]::Start($info)
            } -WaitForExit {
                param($process)
                $process.WaitForExit()
                return ($process.HasExited -and $process.ExitCode -eq 0)
            }
        } $owned $desktopCheck
        if($launched.Status -ceq 'Closed'){exit 0}
        exit 75
    }
    if($Operation -ceq 'HomeSignIn'){
        $route=$intent.routes[1]
        if($route.Name -cne 'SignIn' -or $route.Before -isnot [string] -or $route.After -isnot [string] -or $route.Before -ceq $route.After){exit 77}
        $signInTask=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -DisableNameChecking -PassThru
        $legacyPin=& $signInTask {param($s) Get-CafeApprovedLegacyArgumentsDigest $s} $route.Before
        $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInRoute.psm1') -DisableNameChecking -PassThru
        $status=& $signIn {
            param($owner,$publisher,$controller,$legacy,$version,$body,$sig,$idle)
            Invoke-CafeManagedHomeSignInRoute -OwnerSid $owner -IndependentPublisherPin $publisher -AuthenticatedControllerSha256 $controller -ApprovedLegacyArgumentsSha256 $legacy -ExpectedVersion $version -ApprovedIntent $body -ApprovalSignature $sig -InteractiveIdleCheck $idle
        } $sid $pin $policy.Controller $legacyPin $policy.Version $record.Intent $record.Signature $taskIdle
        if($status -cin @('LaunchRequested','AlreadyRequested')){exit 0}
        exit 75
    }
    $result=& $scheduled {
        param($owner,$publisher,$digest,$idle)
        Invoke-CafeManagedHomeScheduledRoute -PairedUserSid $owner -IndependentPublisherPin $publisher -AuthenticatedControllerSha256 $digest -InteractiveIdleCheck $idle
    } $sid $pin $policy.Controller $taskIdle
    if($result.Status -cin @('Applied','Updated','NoUpdate','UpToDate')){exit 0}
    exit 75
}catch{exit 77}
