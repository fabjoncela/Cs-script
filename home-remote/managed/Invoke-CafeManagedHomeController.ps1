#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('HomeMigrate','HomeSignIn','HomeDesktop','Scheduled')][string]$Operation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

# Setup is intentionally unavailable in this preview.
if($Operation -cnotin @('Scheduled','HomeSignIn','HomeDesktop')){exit 78}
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
    $approval=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
    $migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
    $supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -PassThru
    $scheduled=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeScheduledRoute.psm1') -DisableNameChecking -PassThru

    $owned=& $migration {param($p) Get-MigrationPath $p -Directory} $root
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
