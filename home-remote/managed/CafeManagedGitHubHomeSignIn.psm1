#Requires -Version 5.1
# Local, independently authenticated controller code only. No task access on import.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:UnconfirmedProbeSlot=$null
$script:HomeGitHubQuotaBackoffUtcTicks=[long]0
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -DisableNameChecking
$script:Route=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -PassThru -DisableNameChecking
$script:Supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -PassThru -DisableNameChecking

function Get-CafeHomeSignInJournalContext {
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Wrong Windows profile.'}
    $root=& $script:Core {param($p) Get-CafeManagedRoot $p} (Join-Path $local 'CafeLauncher\Managed')
    $file=Join-Path $root 'github-home-signin-recovery.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $file
    @{Root=$root;File=$file;Entropy=$script:Utf8.GetBytes('CafeGitHubHomeSignIn-v1|'+$root.ToUpperInvariant())}
}

function Protect-CafeHomeSignInJournal($Context,$Payload) {
    Add-Type -AssemblyName System.Security
    $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Payload -Compress))
    [Security.Cryptography.ProtectedData]::Protect($bytes,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
}

function Read-CafeHomeSignInJournal($Context,$Policy) {
    Add-Type -AssemblyName System.Security
    $bytes=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 512KB)} $Context.File
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $raw=$script:Utf8.GetString($clear)
    $row=ConvertFrom-Json -InputObject $raw
    $fields=[ordered]@{schema=1;owner=$Policy.Owner;version=$Policy.Version;controller=$Policy.Controller;
        legacy=$Policy.Legacy;before=$row.before;after=$row.after}
    if($row.before -isnot [string] -or $row.after -isnot [string] -or $row.before -ceq $row.after -or
       $row.before.Length -lt 4 -or $row.before.Length -gt 175000 -or $row.after.Length -lt 4 -or $row.after.Length -gt 175000 -or
       (ConvertTo-Json -InputObject $fields -Compress) -cne $raw){throw 'Wrong Home sign-in journal identity.'}
    return $fields
}

function Write-CafeHomeSignInJournal($Context,$Payload) {
    $bytes=[byte[]](Protect-CafeHomeSignInJournal $Context $Payload)
    $scratch=Join-Path $Context.Root ('.signin-'+[guid]::NewGuid().ToString('N'))
    $owned=$false
    try{
        $stream=[IO.FileStream]::new($scratch,'CreateNew','Write','None')
        $owned=$true
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        [IO.File]::Move($scratch,$Context.File)
        $owned=$false
    }finally{if($owned){[IO.File]::Delete($scratch)}}
}

function Get-CafeHomeSignInPosition($Routes,$Journal) {
    try{
        $value=& $Routes.ReadRoute 'SignIn'
        if($value -isnot [string]){return 'Unknown'}
        if($value -ceq $Journal.before){return 'Legacy'}
        if($value -ceq $Journal.after){return 'Managed'}
    }catch{}
    return 'Unknown'
}

function Test-CafeHomeSignInGate([scriptblock]$Gate) {
    try{$result=& $Gate;return ($result -is [bool] -and $result)}catch{return $false}
}

function Invoke-CafeGitHubHomeSignInRoute {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidateSet('Switch','Restore')][string]$Operation,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][string]$ExpectedVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][scriptblock]$IsIdleAndOwnsRoutes,
        [scriptblock]$VerifyCandidateAndFreshCheckIn,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # Gate callbacks must be provided by independently authenticated local
    # installer code, never by the downloaded package, server or task XML.
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($identity.IsSystem -or $identity.User.Value -cne $PairedUserSid -or $self.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NotAuthorized'}
    }finally{$self.Dispose();$identity.Dispose()}
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $ExpectedVersion
    if($Operation -cnotin @('Switch','Restore')){return 'NotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('CafeLauncherHomeRemote sign-in action',$Operation)){return 'NotAuthorized'}
    $context=Get-CafeHomeSignInJournalContext
    $policy=@{Owner=$PairedUserSid;Version=$ExpectedVersion;Controller=$AuthenticatedControllerSha256;Legacy=$ApprovedLegacyArgumentsSha256}
    $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $ApprovedLegacyArgumentsSha256 -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent
    $fence=Enter-CafeManagedActivityFence -Root $context.Root
    if(-not $fence){return 'Busy'}
    try{
        if(-not (Test-CafeManagedCS2Idle) -or -not (Test-CafeHomeSignInGate $IsIdleAndOwnsRoutes)){return 'Deferred'}
        if($Operation -ceq 'Switch' -and -not $VerifyCandidateAndFreshCheckIn){return 'FreshCheckInRequired'}
        if([IO.File]::Exists($context.File)){
            $journal=Read-CafeHomeSignInJournal $context $policy
        }else{
            if($Operation -ceq 'Restore'){return 'NoRecoveryRecord'}
            if(-not (Test-CafeHomeSignInGate $VerifyCandidateAndFreshCheckIn)){return 'FreshCheckInRequired'}
            $before=& $routes.ReadRoute 'SignIn'
            if($before -isnot [string] -or -not $before){return 'RouteConflict'}
            $after=& $routes.PlanRoute 'SignIn' $before
            if($after -isnot [string] -or -not $after -or $before -ceq $after){return 'RouteConflict'}
            $journal=[ordered]@{schema=1;owner=$policy.Owner;version=$policy.Version;controller=$policy.Controller;
                legacy=$policy.Legacy;before=$before;after=$after}
            Write-CafeHomeSignInJournal $context $journal
        }
        # Never overwrite a route edited by Windows or the user meanwhile.
        # Keep the protected recovery record across an interruption.
        $position=Get-CafeHomeSignInPosition $routes $journal
        $from=if($Operation -ceq 'Switch'){'Legacy'}else{'Managed'}
        $to=if($Operation -ceq 'Switch'){'Managed'}else{'Legacy'}
        if($Operation -ceq 'Switch' -and $position -ceq 'Managed' -and
           -not (Test-CafeHomeSignInGate $VerifyCandidateAndFreshCheckIn)){
            return Restore-CafeGitHubHomeSignInAfterFailedHealth $routes $journal $IsIdleAndOwnsRoutes
        }
        if($position -ceq $to){return ($to+'RouteVerified')}
        if($position -cne $from){return 'RouteConflict'}
        if(-not (Test-CafeManagedCS2Idle) -or -not (Test-CafeHomeSignInGate $IsIdleAndOwnsRoutes)){return 'Deferred'}
        if($Operation -ceq 'Switch' -and -not (Test-CafeHomeSignInGate $VerifyCandidateAndFreshCheckIn)){return 'FreshCheckInRequired'}
        if($Operation -ceq 'Switch'){
            $null=& $routes.CompareAndSetRoute 'SignIn' $journal.before $journal.after
        }else{
            $null=& $routes.CompareAndSetRoute 'SignIn' $journal.after $journal.before
        }
        if((Get-CafeHomeSignInPosition $routes $journal) -cne $to){return 'RouteNeedsRecovery'}
        if($Operation -ceq 'Switch' -and -not (Test-CafeHomeSignInGate $VerifyCandidateAndFreshCheckIn)){
            return Restore-CafeGitHubHomeSignInAfterFailedHealth $routes $journal $IsIdleAndOwnsRoutes
        }
        return ($to+'RouteVerified')
    }catch{return 'RouteNeedsRecovery'}
    finally{$fence.Dispose()}
}
function Restore-CafeGitHubHomeSignInAfterFailedHealth($Routes,$Journal,[scriptblock]$IsIdleAndOwnsRoutes) {
    if((Get-CafeHomeSignInPosition $Routes $Journal) -cne 'Managed'){return 'RouteNeedsRecovery'}
    if(-not (Test-CafeManagedCS2Idle) -or -not (Test-CafeHomeSignInGate $IsIdleAndOwnsRoutes)){return 'RouteNeedsRecovery'}
    $null=& $Routes.CompareAndSetRoute 'SignIn' $Journal.after $Journal.before
    if((Get-CafeHomeSignInPosition $Routes $Journal) -ceq 'Legacy'){return 'LegacyRouteRestoredAfterFailedHealth'}
    return 'RouteNeedsRecovery'
}

$script:GitHubRuntime=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking -PassThru
$script:GitHubSupervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -PassThru -DisableNameChecking

function Connect-CafePublishedHomeSignIn {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$PairedUserSid,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256,
        [Parameter(Mandatory)][string]$ApprovedLegacyArgumentsSha256,
        [Parameter(Mandatory)][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][scriptblock]$IsIdleAndOwnsRoutes,
        [Parameter(Mandatory)][scriptblock]$ReadPairedHealth,
        [Parameter(Mandatory)][int]$CandidateProcessId,
        [Parameter(Mandatory)][long]$CandidateStartUtcTicks,
        [Parameter(Mandatory)][long]$SwitchRequestedUtcTicks,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # Only the independently authenticated local installer supplies inputs.
    # No script blocks or process evidence from downloads or the dashboard.
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    if($CandidateProcessId -le 0 -or $SwitchRequestedUtcTicks -le 0 -or
       $CandidateStartUtcTicks -lt $SwitchRequestedUtcTicks -or
       $CandidateStartUtcTicks -gt [DateTime]::UtcNow.Ticks){return 'FreshCheckInRequired'}
    if(-not $PSCmdlet.ShouldProcess('CafeLauncherHomeRemote sign-in task','Switch to verified Home runtime')){return 'NotAuthorized'}
    $trust=@{Family='Home';Version=$Version;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$ApprovedSourceSha
        VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath
        IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
    $candidate=$null
    try{
        try{$candidate=Open-CafePublishedGitHubRuntimeSlot @trust}catch{return 'RuntimeNotVerified'}
        if($candidate.Status -cne 'RetainedProofVerifiedHeld' -or -not $candidate.AgentPath){return 'RuntimeNotVerified'}
        $supervisor=$script:GitHubSupervisor
        $digest=& $supervisor {param($release) Get-CafeSupervisorAgentDigest $release} $candidate
        $lifecycle=@{ReadHealth=$ReadPairedHealth}
        $ticket=@{ProcessId=$CandidateProcessId;ProcessStartedUtcTicks=$CandidateStartUtcTicks}
        $health={
            # Keep every verified file held through all task checks.
            return [bool](& $supervisor {
                param($adapter,$release,$hash,$process,$after)
                Read-CafeSupervisorHealth $adapter $release $hash $process $after
            } $lifecycle $candidate $digest $ticket $SwitchRequestedUtcTicks)
        }.GetNewClosure()
        $route=@{Operation='Switch';PairedUserSid=$PairedUserSid;ExpectedVersion=$Version
            ApprovedLegacyArgumentsSha256=$ApprovedLegacyArgumentsSha256;AuthenticatedControllerSha256=$AuthenticatedControllerSha256
            IsIdleAndOwnsRoutes=$IsIdleAndOwnsRoutes;VerifyCandidateAndFreshCheckIn=$health;ExplicitConsent=$true;Confirm=$false}
        Invoke-CafeGitHubHomeSignInRoute @route
    }finally{if($candidate){$candidate.Dispose()}}
}



function Clear-CafeRolledBackHomeJournal($Context,$Policy,[scriptblock]$IsIdleAndOwnsRoutes){
    # Called only after the verified candidate is gone, the old route is back,
    # and the old worker is healthy. Keep the pending marker until cleanup
    # succeeds. Acquire the same activity fence used by task compare-and-set.
    $fence=$null
    try{
        $fence=Enter-CafeManagedActivityFence -Root $Context.Root
        if(-not $fence -or -not (Test-CafeManagedCS2Idle) -or
           -not (Test-CafeHomeSignInGate $IsIdleAndOwnsRoutes)){return $false}
        $active=Join-Path $Context.Root 'github-home-active.v1'
        & $script:Core {param($a,$j) Assert-CafeManagedPath $a -MayBeMissing; Assert-CafeManagedPath $j -MayBeMissing} $active $Context.File
        # An active receipt could be evidence of an interrupted commit. Do
        # not erase state or pretend it is safe to repeat the transition.
        if([IO.File]::Exists($active)){return $false}
        if(-not [IO.File]::Exists($Context.File)){return $true}
        $expected=@{Owner=$Policy.PairedUserSid;Version=$Policy.Version;Controller=$Policy.AuthenticatedControllerSha256;
            Legacy=$Policy.ApprovedLegacyArgumentsSha256}
        $journal=Read-CafeHomeSignInJournal $Context $expected
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $expected.Owner -ApprovedLegacyArgumentsSha256 $expected.Legacy -AuthenticatedControllerSha256 $expected.Controller -ExplicitConsent
        if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Legacy'){return $false}
        [IO.File]::Delete($Context.File)
        return (-not [IO.File]::Exists($Context.File))
    }catch{return $false}
    finally{if($fence){$fence.Dispose()}}
}

function Test-CafeHomeHandoffOwner([string]$Sid){
    if(-not [Environment]::UserInteractive -or $Sid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){return $false}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    $process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        return ($actor.IsAuthenticated -and -not $actor.IsSystem -and $actor.User.Value -ceq $Sid -and
            $process.SessionId -ne 0 -and
            -not ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
    }finally{$actor.Dispose();$process.Dispose()}
}

function Get-CafeHomeFirstSwitchRoutePolicy([hashtable]$Policy){
    $keys=@('PairedUserSid','Version','MinimumVersion','ApprovedSourceSha','VerifierPath','TrustedRootPath',
        'IndependentVerifierSha256','IndependentRootSha256','ApprovedLegacyArgumentsSha256','AuthenticatedControllerSha256')
    $allowed=$keys+@('AllowAutomaticHomeUpdates')
    foreach($key in $Policy.Keys){if($key -cnotin $allowed){throw 'Invalid Home handoff policy key.'}}
    if('AllowAutomaticHomeUpdates' -cin $Policy.Keys -and $Policy.AllowAutomaticHomeUpdates -isnot [bool]){throw 'Invalid Home automatic update consent.'}
    $route=@{}
    foreach($key in $keys){
        if($key -cnotin $Policy.Keys -or $Policy[$key] -isnot [string] -or -not $Policy[$key]){throw 'Invalid Home handoff policy.'}
        $route[$key]=$Policy[$key]
    }
    return $route
}

function Invoke-CafePublishedHomeFirstSwitch {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][hashtable]$Policy,
        [Parameter(Mandatory)][hashtable]$Local,
        [switch]$UseHeldCheckIn,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # This transaction is an internal controller operation, not an enrollment
    # entry point. All policy and callbacks come from authenticated local code.
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    $routePolicy=Get-CafeHomeFirstSwitchRoutePolicy $Policy
    $keys=@($routePolicy.Keys)
    $actions=@('IsIdleAndOwnsRoutes','CaptureLegacy','ParkLegacy','RestoreLegacy')
    if(-not $UseHeldCheckIn){$actions+=@('StartVerified','ReadPairedHealth','StopCandidate')}
    if($Local.Count -ne $actions.Count){throw 'Incomplete Home handoff policy.'}
    foreach($key in $actions){
        if($key -cnotin $Local.Keys -or $Local[$key] -isnot [scriptblock]){throw 'Missing trusted Home handoff adapter.'}
    }
    if(-not (Test-CafeHomeHandoffOwner $Policy.PairedUserSid)){return 'NotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Current paired Home Agent','Hand off to the GitHub-verified Home release')){return 'NotAuthorized'}
    $slot=$null
    $lease=$null
    $legacy=$null
    $marker=$null
    $markerOwned=$false
    $parkAttempted=$false
    $candidateAttempted=$false
    $routeAttempted=$false
    $ticket=$null
    $heldAttempt=@{Route=$false;ProbeExitKnown=$false;Status='CandidateStartUnconfirmed'}
    $status='RuntimeNotVerified'
    $restoreRoute=@{Operation='Restore';PairedUserSid=$Policy.PairedUserSid;ExpectedVersion=$Policy.Version
        ApprovedLegacyArgumentsSha256=$Policy.ApprovedLegacyArgumentsSha256
        AuthenticatedControllerSha256=$Policy.AuthenticatedControllerSha256;ExplicitConsent=$true;Confirm=$false
        IsIdleAndOwnsRoutes=$Local.IsIdleAndOwnsRoutes}
    try{
        $trust=@{Family='Home'}
        foreach($key in $keys){
            if($key -cnotin @('PairedUserSid','ApprovedLegacyArgumentsSha256','AuthenticatedControllerSha256')){
                $trust[$key]=$Policy[$key]
            }
        }
        $slot=Open-CafePublishedGitHubRuntimeSlot @trust
        if($slot.Status -cne 'RetainedProofVerifiedHeld' -or -not $slot.AgentPath){return 'RuntimeNotVerified'}
        $context=Get-CafeHomeSignInJournalContext
        # Different from activity.lock, which the startup route owns during
        # its CAS. Serialize first-switch attempts without moving that lock.
        $lockPath=Join-Path $context.Root 'github-home-handoff.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockPath
        $status='Busy'
        $lease=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
        $status='Deferred'
        if(-not (Test-CafeManagedCS2Idle) -or -not (Test-CafeHomeSignInGate $Local.IsIdleAndOwnsRoutes)){return $status}
        # A previous interrupted transition is never replayed automatically.
        $marker=Join-Path $context.Root 'github-home-handoff.pending'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $marker
        $active=Join-Path $context.Root 'github-home-active.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $active
        if([IO.File]::Exists($context.File) -or [IO.File]::Exists($marker) -or [IO.File]::Exists($active)){return 'ExistingHandoffNeedsReview'}
        # Prove the exact candidate can enter the persistent tray and that an
        # action-only startup change has an independently verified target.
        # Neither check writes the task or stops the existing agent.
        $status=Test-CafeGitHubHomeInstallerPreflight $Policy $slot
        if($status -cne 'PreflightVerified'){return $status}
        $legacy=& $Local.CaptureLegacy
        if($null -eq $legacy){return 'LegacyNotVerified'}
        # A crash before the task journal is written must not allow a new
        # installer to assume neither process was touched.
        $record=[IO.FileStream]::new($marker,'CreateNew','Write','None')
        $markerOwned=$true
        try{$record.WriteByte(1);$record.Flush($true)}finally{$record.Dispose()}
        $parkAttempted=$true
        $status='LegacyParkUnconfirmed'
        if((Test-CafeManagedCS2Idle) -and (Test-CafeHomeSignInGate $Local.IsIdleAndOwnsRoutes)){
            $parked=& $Local.ParkLegacy $legacy
            if($parked -is [bool] -and $parked -and $UseHeldCheckIn){
                $candidateAttempted=$true
                $probeInputs=$trust.Clone()
                $probeInputs.Remove('Family')
                $routeCommand=$ExecutionContext.InvokeCommand.GetCommand('Connect-CafePublishedHomeSignIn',[Management.Automation.CommandTypes]::Function)
                $connect={
                    param($held,$pulse,$process)
                    if($held.Version -cne $Policy.Version -or $held.SourceSha -cne $Policy.ApprovedSourceSha -or
                       $process -isnot [Diagnostics.Process] -or $process.HasExited){return $false}
                    $readHealth={
                        param($ignore)
                        if(-not $process.HasExited){return $pulse}
                    }.GetNewClosure()
                    $switch=$routePolicy.Clone() # exclude receipt-only automatic-update consent from task route arguments
                    $switch.IsIdleAndOwnsRoutes=$Local.IsIdleAndOwnsRoutes
                    $switch.ReadPairedHealth=$readHealth
                    $switch.CandidateProcessId=[int]$pulse.ProcessId
                    $switch.CandidateStartUtcTicks=[long]$pulse.ProcessStartedUtcTicks
                    $switch.SwitchRequestedUtcTicks=[long]$pulse.ProcessStartedUtcTicks
                    $switch.ExplicitConsent=$true
                    $switch.Confirm=$false
                    $heldAttempt.Route=$true
                    $heldAttempt.Status=& $routeCommand @switch
                    return ($heldAttempt.Status -ceq 'ManagedRouteVerified' -and -not $process.HasExited)
                }.GetNewClosure()
                $probe=Invoke-CafeVerifiedHomeCheckInProbe -HomeTrust $probeInputs -PairedUserSid $Policy.PairedUserSid -ConfirmExclusiveHandoff $Local.IsIdleAndOwnsRoutes -WhileCheckedIn $connect -ExplicitConsent -Confirm:$false
                $heldAttempt.ProbeExitKnown=($null -eq $script:UnconfirmedProbeSlot -and
                    ($probe -isnot [string] -or $probe -cin @('NotAuthorized','Deferred','RuntimeNotVerified','ProbeRejected')))
                $status=$heldAttempt.Status
                if($probe -isnot [string] -and $probe.Status -ceq 'PairedCheckInProbePassed' -and
                   $heldAttempt.ProbeExitKnown -and $heldAttempt.Status -ceq 'ManagedRouteVerified'){
                    $status='CommitNeedsRecovery'
                    Write-CafeGitHubHomeBootReceipt $context $Policy $slot
                    $status='ManagedRouteVerified'
                }elseif($status -ceq 'ManagedRouteVerified'){$status='RouteNeedsRecovery'}
            }elseif($parked -is [bool] -and $parked){
                $status='CandidateStartUnconfirmed'
                $request=[DateTime]::UtcNow.Ticks
                $candidateAttempted=$true
                $ticket=& $Local.StartVerified $slot $request
                if($ticket -and $ticket.ProcessId -is [int] -and $ticket.ProcessId -gt 0 -and
                   $ticket.ProcessStartedUtcTicks -is [long] -and $ticket.ProcessStartedUtcTicks -ge $request){
                    $seen=& $script:GitHubSupervisor {
                        param($adapter,$candidate,$process,$after)
                        $sha=Get-CafeSupervisorAgentDigest $candidate
                        $time=[Diagnostics.Stopwatch]::StartNew()
                        do{
                            if(Read-CafeSupervisorHealth $adapter $candidate $sha $process $after){return $true}
                            Start-Sleep -Milliseconds 250
                        }while($time.Elapsed.TotalSeconds -lt 20)
                        return $false
                    } @{ReadHealth=$Local.ReadPairedHealth} $slot $ticket $request
                    if(-not $seen){throw 'Candidate did not check in.'}
                    $switch=$routePolicy.Clone() # exclude receipt-only automatic-update consent from task route arguments
                    $switch.IsIdleAndOwnsRoutes=$Local.IsIdleAndOwnsRoutes
                    $switch.ReadPairedHealth=$Local.ReadPairedHealth
                    $switch.CandidateProcessId=$ticket.ProcessId
                    $switch.CandidateStartUtcTicks=$ticket.ProcessStartedUtcTicks
                    $switch.SwitchRequestedUtcTicks=$request
                    $switch.ExplicitConsent=$true
                    $switch.Confirm=$false
                    $routeAttempted=$true
                    $status=Connect-CafePublishedHomeSignIn @switch
                    if($status -ceq 'ManagedRouteVerified'){
                        $status='CommitNeedsRecovery'
                        Write-CafeGitHubHomeBootReceipt $context $Policy $slot
                        $status='ManagedRouteVerified'
                    }
                }
            }
        }
    }catch{
        if($routeAttempted){$status='RouteNeedsRecovery'}
    }finally{
        try{
            if($UseHeldCheckIn -and $heldAttempt.Route){$routeAttempted=$true}
            if($parkAttempted -and $status -cne 'ManagedRouteVerified'){
                # Stop adapter must prove absence even if the start threw or
                # returned no ticket. Never launch fallback on ambiguous exit.
                $stopped=-not $candidateAttempted
                if($candidateAttempted -and $UseHeldCheckIn){$stopped=$heldAttempt.ProbeExitKnown}
                elseif($candidateAttempted){
                    try{$value=& $Local.StopCandidate $ticket $slot;$stopped=($value -is [bool] -and $value)}catch{$stopped=$false}
                }
                $routeSafe=-not $routeAttempted
                if($stopped -and $routeAttempted){
                    try{
                        $restored=Invoke-CafeGitHubHomeSignInRoute @restoreRoute
                        $routeSafe=$restored -cin @('NoRecoveryRecord','LegacyRouteVerified')
                    }catch{$routeSafe=$false}
                }
                if($stopped -and $routeSafe){
                    try{
                        $value=& $Local.RestoreLegacy $legacy
                        if($value -is [bool] -and $value -and (Clear-CafeRolledBackHomeJournal $context $Policy $Local.IsIdleAndOwnsRoutes)){
                            $status='LegacyRestored'
                        }else{$status='RecoveryRequired'}
                    }catch{$status='RecoveryRequired'}
                }else{$status='RecoveryRequired'}
            }
        }finally{
            try{
                if($markerOwned -and $status -cin @('ManagedRouteVerified','LegacyRestored')){
                    try{[IO.File]::Delete($marker)}catch{$status='RecoveryRequired'}
                }
                if($slot){$slot.Dispose()}
            }finally{if($lease){$lease.Dispose()}}
        }
    }
    return $status
}


function Invoke-CafePublishedHomeSwitchAfterLocalQuit {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][hashtable]$Policy,[Parameter(Mandatory)][switch]$ExplicitConsent)
    # This is intentionally the simple opt-in path: the owner quits the old
    # tray locally. Setup never kills or tries to automate an unknown agent.
    # Policy comes from the authenticated installer, not a downloaded file.
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $Policy.PairedUserSid) -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Home Agent Windows startup','Switch after the old tray is quit')){return 'NotAuthorized'}
    try{
        $sid=$Policy.PairedUserSid
        $sessionModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        $lifeModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -PassThru -DisableNameChecking
        $route=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $sid -ApprovedLegacyArgumentsSha256 $Policy.ApprovedLegacyArgumentsSha256 -AuthenticatedControllerSha256 $Policy.AuthenticatedControllerSha256 -ExplicitConsent
        $before=& $route.ReadRoute 'SignIn'
        if($before -isnot [string] -or -not $before){return 'LegacyNotVerified'}
        $after=& $route.PlanRoute 'SignIn' $before
        if($after -isnot [string] -or -not $after -or $before -ceq $after){return 'LegacyNotVerified'}
        $idleCommand=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeManagedCS2Idle',[Management.Automation.CommandTypes]::Function)
        $idle={
            try{
                if((-not (& $idleCommand)) -or (& $sessionModule {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
                $observed=& $route.ReadRoute 'SignIn'
                return ($observed -ceq $before -or $observed -ceq $after)
            }catch{return $false}
        }.GetNewClosure()
        $stopped={
            try{
                return ((& $idle) -and (& $route.ReadRoute 'SignIn') -ceq $before -and
                    (& $lifeModule {param($owner) Test-CafeInitialOwnerAgentGates $owner} $sid))
            }catch{return $false}
        }.GetNewClosure()
        if(-not (& $stopped)){return 'QuitOldTrayLocallyFirst'}
        $adapter=@{
            IsIdleAndOwnsRoutes=$idle
            CaptureLegacy={
                if(& $stopped){return $before}
            }.GetNewClosure()
            ParkLegacy={param($snap) return ($snap -ceq $before -and (& $stopped))}.GetNewClosure()
            RestoreLegacy={
                param($snap)
                if($snap -cne $before){return $false}
                return ((& $route.RequestLegacyRestart $before $stopped) -ceq 'LegacyCheckInVerified')
            }.GetNewClosure()
        }
        $result=Invoke-CafePublishedHomeFirstSwitch -Policy $Policy -Local $adapter -UseHeldCheckIn -ExplicitConsent -Confirm:$false
        if($result -ceq 'ManagedRouteVerified'){return 'SwitchStagedForNextSignIn'}
        return $result
    }catch{return 'FirstSwitchNotCompleted'}
}


function Invoke-CafeVerifiedHomeCheckInProbe {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][hashtable]$HomeTrust,
        [Parameter(Mandatory)][string]$PairedUserSid,
        [Parameter(Mandatory)][scriptblock]$ConfirmExclusiveHandoff,
        [scriptblock]$WhileCheckedIn,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # Internal controller operation: trust comes from independent enrollment.
    # This starts only the check-in probe, not the persistent dispatch worker.
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    if($script:UnconfirmedProbeSlot){return 'ProbeExitUnconfirmed'}
    if($HomeTrust.ContainsKey('Family')){throw 'The Home probe accepts only a Home runtime.'}
    if(-not $PSCmdlet.ShouldProcess('Paired Home Agent','Run one non-dispatch check-in')){return 'NotAuthorized'}
    $slot=$null
    $process=$null
    try{
        $slot=Open-CafePublishedGitHubRuntimeSlot -Family Home @HomeTrust
        if($slot.Status -cne 'RetainedProofVerifiedHeld' -or -not $slot.AgentPath){return 'RuntimeNotVerified'}
        if(-not (Test-CafeManagedCS2Idle) -or -not (Test-CafeHomeSignInGate $ConfirmExclusiveHandoff)){return 'Deferred'}
        $digest=& $script:GitHubSupervisor {param($s) Get-CafeSupervisorAgentDigest $s} $slot
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $system=[Environment]::GetFolderPath([Environment+SpecialFolder]::System)
        if(-not $system -or $slot.AgentPath -match '["\r\n]'){return 'NotAuthorized'}
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=Join-Path $system 'WindowsPowerShell\v1.0\powershell.exe'
        $info.WorkingDirectory=[IO.Path]::GetDirectoryName($slot.AgentPath)
        $info.Arguments='-NoLogo -NoProfile -NonInteractive -File "'+$slot.AgentPath+'" -Mode Agent -PackageHash '+$digest+
            ' -ManagedVersion '+$slot.Version+' -GitHubProbeNonce '+$nonce
        $info.CreateNoWindow=$true
        $info.UseShellExecute=$false
        $info.RedirectStandardOutput=$true
        $info.RedirectStandardError=$true
        if($WhileCheckedIn){
            $info.Arguments+=' -GitHubProbeHold'
            $info.RedirectStandardInput=$true
        }
        $request=[DateTime]::UtcNow.Ticks
        $process=[Diagnostics.Process]::Start($info)
        if(-not $process){return 'ProbeLaunchUnconfirmed'}
        $result=if($WhileCheckedIn){$process.StandardOutput.ReadLineAsync()}else{$process.StandardOutput.ReadToEndAsync()}
        $errors=$process.StandardError.ReadToEndAsync()
        $id=$process.Id
        $sameStarted=$process.StartTime.ToUniversalTime().Ticks
        # Windows process creation and wall-clock timestamps have different
        # precision on some hosts. The native process handle and unique pipe
        # nonce bind the candidate, and the actual poll must still be fresh.
        if($sameStarted -lt ($request-[TimeSpan]::FromSeconds(1).Ticks)){return 'ProbeRejected'}
        if($WhileCheckedIn){
            if(-not $result.Wait(12000) -or $process.HasExited -or -not $result.Result -or $result.Result.Length -gt 2048){
                Write-Verbose ('Probe did not produce a bounded receipt while alive.'); return 'ProbeRejected'
            }
        }else{
            if(-not $process.WaitForExit(12000)){return 'ProbeExitUnconfirmed'}
            if(-not $result.Wait(1000) -or -not $errors.Wait(1000) -or $process.ExitCode -ne 0 -or $errors.Result -or
               -not $result.Result -or $result.Result.Length -gt 2048){return 'ProbeRejected'}
        }
        $receipt=$result.Result|ConvertFrom-Json -ErrorAction Stop
        if($receipt.nonce -cne $nonce){Write-Verbose 'Probe nonce mismatch.'; return 'ProbeRejected'}
        if($receipt.LastSuccessfulPollUtcTicks -isnot [long] -or $receipt.LastSuccessfulPollUtcTicks -lt $request){
            Write-Verbose 'Probe poll timestamp was missing or predated the request.'
            return 'ProbeRejected'
        }
        $validate=@{ReadHealth={param($ignored) $receipt}.GetNewClosure()}
        $ticket=@{ProcessId=$id;ProcessStartedUtcTicks=$sameStarted}
        $accepted=& $script:GitHubSupervisor {
            param($a,$s,$hash,$t,$after)
            Read-CafeSupervisorHealth $a $s $hash $t $after
        } $validate $slot $digest $ticket $sameStarted
        if(-not $accepted){Write-Verbose 'Probe receipt did not match the native process and fresh check-in.';return 'ProbeRejected'}
        if($WhileCheckedIn){
            # Internal controller-only callback while the exact candidate
            # stays alive holding the agent mutexes. This is a maintenance
            # check-in; it must not be sold as a persistent tray or ready.
            if($process.HasExited){return 'ProbeRejected'}
            $usable=& $WhileCheckedIn $slot $receipt $process
            $alive=-not $process.HasExited
            $process.StandardInput.Close()
            if(-not $process.WaitForExit(3500)){return 'ProbeExitUnconfirmed'}
            if($process.ExitCode -ne 0){Write-Verbose 'Probe exited with an error.'; return 'ProbeRejected'}
            if(-not $errors.Wait(1000) -or $errors.Result){Write-Verbose 'Probe diagnostic stream was not clean.'; return 'ProbeRejected'}
            if(-not $alive -or $usable -isnot [bool] -or -not $usable){Write-Verbose 'Installer did not accept the live probe.'; return 'ProbeRejected'}
        }
        return [pscustomobject]@{Status='PairedCheckInProbePassed';Version=$slot.Version;SourceSha=$slot.SourceSha}
    }catch{Write-Verbose ('Probe failed before completion.');return 'ProbeRejected'}
    finally{
        if($process){
            try{
                if($WhileCheckedIn -and -not $process.HasExited){
                    try{$process.StandardInput.Close();$null=$process.WaitForExit(1500)}catch{}
                }
                if(-not $process.HasExited){
                    # This is only the probe process opened by this controller.
                    # Never use a PID lookup or stop the existing tray agent.
                    $process.Kill()
                    if(-not $process.WaitForExit(3000)){throw 'Probe exit is unconfirmed.'}
                }
            }catch{
                if($slot){$script:UnconfirmedProbeSlot=$slot;$slot=$null}
            }finally{$process.Dispose()}
        }
        if($slot){$slot.Dispose()}
    }
}


function Open-CafeCommittedGitHubHomeAtSignIn {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [switch]$InspectOnly
    )
    # Called by the installed, independently verified Windows controller.
    # Boot arguments do not select a release or grant permission to run one.
    if(-not (Test-CafeHomeHandoffOwner $PairedUserSid) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    $held=$null
    $routeLock=$null;$centerReview=$null
    try{
        $context=Get-CafeHomeSignInJournalContext
        $lockPath=Join-Path $context.Root 'github-home-handoff.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockPath
        $routeLock=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
        $pending=Join-Path $context.Root 'github-home-handoff.pending'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $pending
        if([IO.File]::Exists($pending)){return 'RecoveryRequired'}
        $rebindReview=Join-Path $context.Root 'github-home-controller-rebind.v2'
        $rebindV4=Join-Path $context.Root 'github-home-controller-rebind.v4'
        $null=& $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $rebindV4
        if([IO.File]::Exists($rebindV4)){return 'RecoveryRequired'}
        $rebindV3=Join-Path $context.Root 'github-home-controller-rebind.v3'
        & $script:Core {param($a,$b) Assert-CafeManagedPath $a -MayBeMissing;Assert-CafeManagedPath $b -MayBeMissing} $rebindReview $rebindV3
        $inV3=[IO.File]::Exists($rebindV3)
        if($inV3 -and ($InspectOnly -or [IO.File]::Exists($rebindReview))){return 'RecoveryRequired'}
        $active=Join-Path $context.Root 'github-home-active.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $active
        if(-not [IO.File]::Exists($active)){
            # An authenticated recovery journal without its commit is not a
            # legacy install. Never fall back while the task could be switched.
            if([IO.File]::Exists($context.File) -or $inV3){return 'RecoveryRequired'}
            return 'NoGitHubEnrollment'
        }
        # The protected receipt is deliberately distinct from candidate proof
        # intake and the task rollback journal. Neither is a committed install.
        $record=Read-CafeGitHubHomeBootReceipt $context $PairedUserSid $AuthenticatedControllerSha256
        $routePolicy=@{Owner=$PairedUserSid;Version=$record.version;Controller=$AuthenticatedControllerSha256;Legacy=$record.legacy}
        $before=Read-CafeHomeSignInJournal $context $routePolicy
        $priorDigest=& $script:Route {param($route) Get-CafeApprovedLegacyArgumentsDigest $route} $before.before
        if($priorDigest -cne $record.legacy){return 'RecoveryRequired'}
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent
        if((Get-CafeHomeSignInPosition $routes $before) -cne 'Managed'){return 'StartupRouteChanged'}
        $inControllerReview=[IO.File]::Exists($rebindReview)
        if($inControllerReview){
            $review=Read-CafeControllerRebindRecovery $context $rebindReview
            if(-not (Test-CafeControllerMaintenanceMatch $context $review $before.after $AuthenticatedControllerSha256)){
                return 'RecoveryRequired'
            }
        }
        $pickVersion=$record.version
        $pickSource=$record.source
        $pendingState=$null
        if($record.Contains('autoUpdates') -and $record.autoUpdates -eq $true){
            $updateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
            $selection=& $updateModule {Get-Command Update-CafeGitHubHomeSelection -CommandType Function}
            $readOperation=if($InspectOnly -or $inV3){'Read'}else{'Rollback'}
            $pendingState=& $selection -Root $context.Root -Lock $routeLock -Enrollment $record -Operation $readOperation
            if(($InspectOnly -or $inV3) -and $pendingState.Pending){return 'RecoveryRequired'}
            $pickVersion=$pendingState.Active
            $pickSource=$pendingState.Source
        }
        $trust=@{Family='Home';Version=$pickVersion;MinimumVersion=$record.minimumVersion;ApprovedSourceSha=$pickSource
            VerifierPath=$record.verifierPath;TrustedRootPath=$record.rootPath;IndependentVerifierSha256=$record.verifier
            IndependentRootSha256=$record.root}
        $held=Open-CafePublishedGitHubRuntimeSlot @trust
        if($held.Status -cne 'RetainedProofVerifiedHeld' -or $held.Version -cne $pickVersion -or
           $held.SourceSha -cne $pickSource -or (Get-CafeHomeSignInPosition $routes $before) -cne 'Managed'){
            return 'RuntimeNotVerified'
        }
        $position=Get-Command Get-CafeHomeSignInPosition -CommandType Function
        $stillOwnsRoute={ (& $position $routes $before) -ceq 'Managed' }.GetNewClosure()
        $ready=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=$held;HandoffLock=$routeLock;
            Record=$record;UpdateState=$pendingState;ControllerReview=($inControllerReview -or $inV3);StillOwnsRoute=$stillOwnsRoute;UpdateTrial=$null;IdleUpdatePoll=$null;CenterReview=$null}
        if($inV3){
            if(-not $pendingState){return 'RecoveryRequired'}
            $pair=Get-CafeControllerPairDigest $context
            $v3=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
            $centerReview=& $v3 {param($r,$l,$o,$p,$route,$h,$g) Open-CafeCenterV3BootReview $r $l $o $p $route $h $g} $context.Root $routeLock $PairedUserSid $pair $before.after $AuthenticatedControllerSha256 $stillOwnsRoute
            if(-not $centerReview){return 'RecoveryRequired'}
            $ready.CenterReview=$centerReview
            $ready.UpdateTrial=New-CafeControllerCenterV3MaintenanceTrial $context $centerReview $pickVersion $pickSource $stillOwnsRoute $routeLock
            if(-not $ready.UpdateTrial){return 'RecoveryRequired'}
        }elseif($inControllerReview){
            if(-not $pendingState){return 'RecoveryRequired'}
            $ready.UpdateTrial=New-CafeControllerMaintenanceTrial $context $review $before.after $AuthenticatedControllerSha256 $pickVersion $pickSource $stillOwnsRoute $routeLock
        }elseif(-not $InspectOnly){
            $restoreTrial=New-CafeControllerAutoRestorationTrial $context $routeLock $before.after $AuthenticatedControllerSha256 $pickVersion $pickSource $stillOwnsRoute
            if(-not $restoreTrial){
                $restoreTrial=New-CafeControllerAutoDeferralTrial $context $routeLock $before.after $AuthenticatedControllerSha256 $pickVersion $pickSource $stillOwnsRoute $PairedUserSid
            }
            if($restoreTrial){
                $ready.UpdateTrial=$restoreTrial
                $ready|Add-Member NoteProperty AutoRestoreReview $true
            }else{
                $null=Repair-CafeControllerAutoConfirmedArchive $context $routeLock $before.after $AuthenticatedControllerSha256 $stillOwnsRoute
            }
        }
        $ready|Add-Member -MemberType ScriptMethod -Name Dispose -Value {
            try{$this.Slot.Dispose()}finally{try{if($this.CenterReview){$this.CenterReview.CenterLock.Dispose()}}finally{$this.HandoffLock.Dispose()}}
        }
        $held=$null
        $routeLock=$null;$centerReview=$null
        return $ready
    }catch{return 'RecoveryRequired'}
    finally{try{if($held){$held.Dispose()}}finally{try{if($centerReview){$centerReview.CenterLock.Dispose()}}finally{if($routeLock){$routeLock.Dispose()}}}}
}



function Invoke-CafeHomeStartupPreferenceTransition([string]$Root,[string]$Owner,[string]$Pair,[string]$Controller,
    [ValidateSet('Read','Enable','Disable','Grant','Consume')][string]$Operation,[long]$Now,[bool]$StarterPresent=$false){
    # Local preference only: the exact Windows task/ACL/journal remain
    # unchanged. One short-lived grant is consumed atomically on normal boot.
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or
       $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Now -le 0){return 'StartupChoiceNotVerified'}
    $lock=$null
    try{
        $path=Join-Path $Root 'github-home-startup-preference.v1'
        $gate=Join-Path $Root 'github-home-startup-preference.lock'
        & $script:Core {param($p,$g) Assert-CafeManagedPath $p -MayBeMissing;Assert-CafeManagedPath $g -MayBeMissing} $path $gate
        $lock=[IO.FileStream]::new($gate,'OpenOrCreate','ReadWrite','None')
        $oldHash=$null;$row=$null
        $entropy=$script:Utf8.GetBytes('CafeHomeStartupPreference-v1|'+$Root.ToUpperInvariant())
        Add-Type -AssemblyName System.Security
        if([IO.File]::Exists($path)){
            $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 8192)} $path
            $oldHash=& $script:Core {param($b) Get-CafeManagedSHA $b} $sealed
            $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            $raw=$script:Utf8.GetString($clear)
            $read=ConvertFrom-Json -InputObject $raw
            if($read.owner -cne $Owner -or $read.pair -cnotmatch '\A[a-f0-9]{64}\z' -or $read.enabled -isnot [bool] -or
               $read.grant -isnot [string] -or $read.grantController -isnot [string] -or
               ($read.expires -isnot [int] -and $read.expires -isnot [long])){return 'StartupChoiceNotVerified'}
            $row=[ordered]@{schema=1;owner=$Owner;pair=$read.pair;enabled=$read.enabled;grant=$read.grant;grantController=$read.grantController;expires=$read.expires}
            if((ConvertTo-Json -InputObject $row -Compress) -cne $raw){return 'StartupChoiceNotVerified'}
            if($row.grant){
                if($row.enabled -or $row.grant -cnotmatch '\A[a-f0-9]{32}\z' -or $row.grantController -cnotmatch '\A[a-f0-9]{64}\z' -or $row.expires -le 0){return 'StartupChoiceNotVerified'}
            }elseif($row.grantController -or $row.expires -ne 0){return 'StartupChoiceNotVerified'}
            if($row.pair -cne $Pair -and $Operation -cnotin @('Enable','Disable')){return 'StartupChoicePairChanged'}
        }else{$row=[ordered]@{schema=1;owner=$Owner;pair=$Pair;enabled=$true;grant='';grantController='';expires=0}}
        if($Operation -ceq 'Read'){if($row.enabled){return 'Enabled'};return 'Disabled'}
        if($Operation -ceq 'Disable' -and $StarterPresent){return 'StarterSeparate'}
        if($Operation -cin @('Enable','Disable')){
            $desired=$Operation -ceq 'Enable'
            if($row.pair -ceq $Pair -and $row.enabled -eq $desired -and -not $row.grant){if($desired){return 'Enabled'};return 'Disabled'}
            $row.pair=$Pair;$row.enabled=$desired;$row.grant='';$row.grantController='';$row.expires=0
            $result=if($desired){'Enabled'}else{'Disabled'}
        }elseif($row.enabled){return 'Enabled'}
        elseif($Operation -ceq 'Grant'){
            if($row.grant -and $row.expires -gt $Now){return 'ManualStartPending'}
            $row.grant=[Guid]::NewGuid().ToString('N');$row.grantController=$Controller
            $row.expires=$Now+[TimeSpan]::FromSeconds(45).Ticks
            $result='ManualStartGranted'
        }else{
            if(-not $row.grant -or $row.grantController -cne $Controller -or $row.expires -lt $Now -or
               $row.expires -gt ($Now+[TimeSpan]::FromSeconds(45).Ticks)){return 'StartupDisabled'}
            $row.grant='';$row.grantController='';$row.expires=0
            $result='ManualStartAuthorized'
        }
        $bytes=[byte[]][Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json -InputObject $row -Compress)),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        if($oldHash){Set-CafeControllerRebindFile $path $bytes $oldHash}else{Publish-CafeControllerRebindFile $path $bytes}
        return $result
    }catch{return 'StartupChoiceNotVerified'}
    finally{if($lock){$lock.Dispose()}}
}
function Test-CafeHomeStarterBlocksStartupOff($Context){
    try{
        $remote=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'HomeRemote'
        foreach($path in @((Join-Path $Context.Root 'HomeStarter'),(Join-Path $remote 'StartBroker'))){
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $path
            if([IO.Directory]::Exists($path)){return $true}
        }
        if(Test-CafeLegacyStarterBlocksNewSetup $remote){return $true}
        return $false
    }catch{return $true}
}
function Get-CafeCommittedGitHubHomeStartupPreference {
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256)
    try{
        if(-not(Test-CafeHomeHandoffOwner $PairedUserSid) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'StartupChoiceNotVerified'}
        $context=Get-CafeHomeSignInJournalContext
        $path=Join-Path $context.Root 'github-home-startup-preference.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        if(-not [IO.File]::Exists($path)){return 'Enabled'}
        $id=Get-CafeLocalControllerConsentIdentity $PairedUserSid $AuthenticatedControllerSha256
        return Invoke-CafeHomeStartupPreferenceTransition $id.Context.Root $PairedUserSid $id.Pair $AuthenticatedControllerSha256 Read ([DateTime]::UtcNow.Ticks)
    }catch{return 'StartupChoiceNotVerified'}
}

function Set-CafeCommittedGitHubHomeStartupPreference {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [Parameter(Mandatory)][ValidateSet('Enable','Disable')][string]$Mode,
          [Parameter(Mandatory)][switch]$ExplicitConsent)
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    $activity=$null
    try{
        $id=Get-CafeLocalControllerConsentIdentity $PairedUserSid $AuthenticatedControllerSha256
        if(-not $PSCmdlet.ShouldProcess('Verified current Windows Home pairing',($Mode+' automatic sign-in startup; existing Agent and pairing are unchanged'))){return 'NotAuthorized'}
        $activity=Enter-CafeManagedActivityFence -Root $id.Context.Root
        if(-not $activity -or -not (Test-CafeManagedCS2Idle) -or -not (Test-CafeGitHubHomeDesktopFree $id.Context.Root)){return 'Deferred'}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4')){
            $guard=Join-Path $id.Context.Root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $guard
            if([IO.File]::Exists($guard)){return 'RecoveryRequired'}
        }
        $again=Get-CafeLocalControllerConsentIdentity $PairedUserSid $AuthenticatedControllerSha256
        if($again.Pair -cne $id.Pair){return 'PairChanged'}
        $blocked=Test-CafeHomeStarterBlocksStartupOff $again.Context
        return Invoke-CafeHomeStartupPreferenceTransition $again.Context.Root $PairedUserSid $again.Pair $AuthenticatedControllerSha256 $Mode ([DateTime]::UtcNow.Ticks) $blocked
    }catch{return 'StartupChoiceNotVerified'}
    finally{if($activity){$activity.Dispose()}}
}
function Get-CafeHomeStartupPreferenceFromBoot($Boot,[ValidateSet('Read','Consume')][string]$Operation){
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not (& $Boot.StillOwnsRoute)){return 'StartupChoiceNotVerified'}
        $ctx=@{Root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)}
        $path=Join-Path $ctx.Root 'github-home-startup-preference.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        if(-not [IO.File]::Exists($path)){return 'Enabled'}
        $pair=Get-CafeControllerPairDigest $ctx
        return Invoke-CafeHomeStartupPreferenceTransition $ctx.Root $Boot.Record.owner $pair $Boot.Record.controller $Operation ([DateTime]::UtcNow.Ticks)
    }catch{return 'StartupChoiceNotVerified'}
}

function Request-CafeCommittedGitHubHomeLocalStart {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='Medium')]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [Parameter(Mandatory)][switch]$ExplicitConsent)
    # Trusted local callers only: the controller pin must come from independent
    # approval, never from the current binary or an unverified status file.
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'ManagedStartNotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Verified Home sign-in task','Request local Cafe Home Agent start')){return 'ManagedStartNotAuthorized'}
    $boot=$null;$fence=$null;$controller=$null
    try{
        $context=Get-CafeHomeSignInJournalContext
        $fence=Enter-CafeManagedActivityFence -Root $context.Root
        if(-not $fence -or -not (Test-CafeManagedCS2Idle) -or -not (Test-CafeGitHubHomeDesktopFree $context.Root) -or
            (Get-Process -Name CafeManagedUpdateHost -ErrorAction SilentlyContinue)){return 'ManagedStartDeferred'}
        $pair=Get-CafeGitHubHomeDesktopPair $context
        $entry=Join-Path $context.Root 'entry\CafeManagedUpdateHost.exe'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $entry
        $controller=[IO.FileStream]::new($entry,'Open','Read','Read')
        if($controller.Length -lt 1 -or $controller.Length -gt 32MB){return 'ManagedStartNotAuthorized'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($controller)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $AuthenticatedControllerSha256){return 'ManagedStartNotAuthorized'}
        $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -InspectOnly
        if($boot -is [string] -or $boot.Status -cne 'BootRuntimeVerifiedHeld' -or $boot.ControllerReview -or
           -not (& $boot.StillOwnsRoute)){return 'ManagedStartNotAuthorized'}
        $record=$boot.Record
        $policy=@{Owner=$PairedUserSid;Version=$record.version;Controller=$AuthenticatedControllerSha256;Legacy=$record.legacy}
        $journal=Read-CafeHomeSignInJournal $context $policy
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent
        $again=Get-CafeGitHubHomeDesktopPair $context
        if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed' -or $again.PairTag -cne $pair.PairTag -or
            $again.Origin -cne $pair.Origin -or -not (Test-CafeManagedCS2Idle)){return 'ManagedStartDeferred'}
        $startup=Invoke-CafeHomeStartupPreferenceTransition $context.Root $PairedUserSid $pair.PairTag $AuthenticatedControllerSha256 Grant ([DateTime]::UtcNow.Ticks)
        if($startup -cnotin @('Enabled','ManualStartGranted')){return $startup}
        # Release the boot/update leases before requesting the scheduler so
        # the new normal controller can obtain them. Keep the exact approved
        # controller image held across submission; native adapter verifies
        # task owner/least privilege/exact snapshot/Ready state again.
        $boot.Dispose();$boot=$null
        $fence.Dispose();$fence=$null
        $gate={
            try{
                $a=Get-CafeGitHubHomeDesktopPair $context
                return ($a.PairTag -ceq $pair.PairTag -and $a.Origin -ceq $pair.Origin -and
                    (Test-CafeManagedCS2Idle) -and (Test-CafeGitHubHomeDesktopFree $context.Root) -and
                    (Get-CafeHomeSignInPosition $routes $journal) -ceq 'Managed')
            }catch{return $false}
        }
        # Acceptance is deliberately not a claim of Agent readiness. The
        # normal controller boot re-verifies the retained slot and route.
        return (& $routes.RequestManagedStart $journal.after $gate)
    }catch{return 'ManagedStartUnconfirmed'}
    finally{
        if($boot -and $boot -isnot [string]){$boot.Dispose()}
        if($fence){$fence.Dispose()}
        if($controller){$controller.Dispose()}
    }
}


function Request-CafeCommittedGitHubHomeLocalQuit {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='Medium')]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [Parameter(Mandatory)][switch]$ExplicitConsent)
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'LocalQuitNotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Verified local Home Agent','Quit until next Windows sign-in or explicit Start')){return 'LocalQuitNotAuthorized'}
    return Request-CafeCommittedGitHubHomeLocalControl -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent:$ExplicitConsent -Action Quit -Confirm:$false
}

# A bounded pre-signal acquisition wait for an explicitly requested local Quit.
# Never hold the lock while sleeping, never wait for a busy desktop/game, and
# never invoke the signal from this helper. Other control actions are unchanged.
function Get-CafeLocalQuitUpdateStateIdentity([string]$Root){
    return & $script:Core {
        param($r)
        $p=Join-Path $r 'github-home-update-state.v1'
        Assert-CafeManagedPath $p -MayBeMissing
        if(-not [IO.File]::Exists($p)){return 'Absent'}
        return (Get-CafeManagedSHA (Read-CafeManagedBytes $p 12KB))
    } $Root
}

function Wait-CafeLocalQuitActivityFence([scriptblock]$TryEnter,[scriptblock]$StillIdle,[scriptblock]$Delay={Start-Sleep -Milliseconds 250}){
    $clock=[Diagnostics.Stopwatch]::StartNew()
    for($i=0;$i -lt 21 -and $clock.ElapsedMilliseconds -lt 5000;$i++){
        $held=$null
        try{
            $safe=& $StillIdle
            if($safe -isnot [bool] -or -not $safe -or $clock.ElapsedMilliseconds -ge 5000){return}
            $held=& $TryEnter
            if($held){
                $safe=& $StillIdle
                if($held -isnot [IO.FileStream] -or $safe -isnot [bool] -or -not $safe -or $clock.ElapsedMilliseconds -ge 5000){return}
                $result=$held;$held=$null;return $result
            }
        }catch{return}
        finally{if($held -is [IDisposable]){$held.Dispose()}}
        if($i -lt 20 -and $clock.ElapsedMilliseconds -lt 5000){$null=& $Delay}
    }
}

function Request-CafeCommittedGitHubHomeLocalControl {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='Medium')]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [Parameter(Mandatory)][switch]$ExplicitConsent,
          [ValidateSet('Quit','Pause','Resume','CheckUpdate')][string]$Action='Quit')
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'LocalQuitNotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Verified local Home Agent',$Action)){return 'LocalQuitNotAuthorized'}
    $activity=$null;$controller=$null;$slot=$null
    try{
        $ctx=Get-CafeHomeSignInJournalContext
        $waitingPair=$null
        $activity=Enter-CafeManagedActivityFence -Root $ctx.Root
        if(-not $activity -and $Action -ceq 'Quit'){
            Write-CafeHomeControllerMaintenanceDiagnostic $ctx 'HomeLocalQuit' 'IdleGate' 'ActivityFenceWaitStarted'
            $waitingPair=Get-CafeGitHubHomeDesktopPair $ctx
            $activity=Wait-CafeLocalQuitActivityFence {Enter-CafeManagedActivityFence -Root $ctx.Root} {
                try{
                    $freshPair=Get-CafeGitHubHomeDesktopPair $ctx
                    return ((Test-CafeHomeHandoffOwner $PairedUserSid) -and (Test-CafeManagedCS2Idle) -and (Test-CafeGitHubHomeDesktopFree $ctx.Root) -and
                        $freshPair.PairTag -ceq $waitingPair.PairTag -and $freshPair.Origin -ceq $waitingPair.Origin)
                }catch{return $false}
            }
            if($activity){Write-CafeHomeControllerMaintenanceDiagnostic $ctx 'HomeLocalQuit' 'IdleGate' 'ActivityFenceWaitAcquired'}
        }
        if(-not $activity){Write-CafeHomeControllerMaintenanceDiagnostic $ctx ('HomeLocal'+$Action) 'IdleGate' 'ActivityFenceBusy';return 'LocalQuitDeferred'}
        if(-not (Test-CafeManagedCS2Idle)){Write-CafeHomeControllerMaintenanceDiagnostic $ctx ('HomeLocal'+$Action) 'IdleGate' 'CS2Running';return 'LocalQuitDeferred'}
        if(-not (Test-CafeGitHubHomeDesktopFree $ctx.Root)){Write-CafeHomeControllerMaintenanceDiagnostic $ctx ('HomeLocal'+$Action) 'IdleGate' 'DesktopBusyOrRecoveryPending';return 'LocalQuitDeferred'}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            $guard=Join-Path $ctx.Root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $guard
            if([IO.File]::Exists($guard)){return 'RecoveryRequired'}
        }
        $pair=Get-CafeGitHubHomeDesktopPair $ctx
        if($waitingPair -and ($pair.PairTag -cne $waitingPair.PairTag -or $pair.Origin -cne $waitingPair.Origin)){return 'StartupRouteChanged'}
        $entry=Join-Path $ctx.Root 'entry\CafeManagedUpdateHost.exe'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $entry
        $controller=[IO.FileStream]::new($entry,'Open','Read','Read')
        if($controller.Length -lt 1 -or $controller.Length -gt 32MB){return 'LocalQuitNotAuthorized'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=[BitConverter]::ToString($sha.ComputeHash($controller)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($hash -cne $AuthenticatedControllerSha256){return 'LocalQuitNotAuthorized'}
        $record=Read-CafeGitHubHomeBootReceipt $ctx $PairedUserSid $AuthenticatedControllerSha256
        $policy=@{Owner=$PairedUserSid;Version=$record.version;Controller=$AuthenticatedControllerSha256;Legacy=$record.legacy}
        $journal=Read-CafeHomeSignInJournal $ctx $policy
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent
        if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'StartupRouteChanged'}
        $v=$record.version;$source=$record.source
        if($record.Contains('autoUpdates') -and $record.autoUpdates){
            $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
            $state=& $stateModule {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $ctx.Root $activity $record
            $v=$state.Active;$source=$state.Source
        }
        $trust=@{Family='Home';Version=$v;MinimumVersion=$record.minimumVersion;ApprovedSourceSha=$source;
            VerifierPath=$record.verifierPath;TrustedRootPath=$record.rootPath;IndependentVerifierSha256=$record.verifier;IndependentRootSha256=$record.root}
        $slot=Open-CafePublishedGitHubRuntimeSlot @trust
        $expected=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$v)
        $tray=Read-CafeVerifiedGitHubHomeTray $slot $expected
        if($tray -is [string] -or $tray.Status -cne 'VerifiedPersistentTray'){return 'LocalQuitNotAuthorized'}
        if($Action -cin @('Pause','Resume') -and -not $tray.SupportsLocalPause){return 'LocalControlNotSupported'}
        $again=Get-CafeGitHubHomeDesktopPair $ctx
        if($again.PairTag -cne $pair.PairTag -or $again.Origin -cne $pair.Origin -or (Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'StartupRouteChanged'}
        # The existing Agent's own activity lock must be free to accept the
        # graceful Quit signal. Keep exact slot and controller held instead.
        # Compare the authenticated selected-state bytes during the bounded
        # ready wait, without acquiring activity again (which could defeat
        # the next poll). A changed update selection is terminal.
        $selectionWitness=if($Action -ceq 'Quit' -and $record.Contains('autoUpdates') -and $record.autoUpdates){Get-CafeLocalQuitUpdateStateIdentity $ctx.Root}else{$null}
        $activity.Dispose();$activity=$null
        # Require a heartbeat after our own activity lease was released.
        # A prior Ready snapshot may predate a failed worker lease acquisition.
        $releasedAt=if($Action -ceq 'Quit'){[DateTime]::UtcNow.Ticks}else{0L}
        $gate={
            try{
                $fresh=Get-CafeGitHubHomeDesktopPair $ctx
                return ($fresh.PairTag -ceq $pair.PairTag -and $fresh.Origin -ceq $pair.Origin -and
                    (Get-CafeHomeSignInPosition $routes $journal) -ceq 'Managed' -and (Test-CafeManagedCS2Idle) -and
                    ($Action -cne 'Quit' -or ((Test-CafeHomeHandoffOwner $PairedUserSid) -and (Test-CafeGitHubHomeDesktopFree $ctx.Root) -and
                        ($null -eq $selectionWitness -or (Get-CafeLocalQuitUpdateStateIdentity $ctx.Root) -ceq $selectionWitness))))
            }catch{return $false}
        }
        if($Action -ceq 'CheckUpdate'){
            if(-not $record.Contains('autoUpdates') -or -not $record.autoUpdates -or -not (& $gate)){return 'ManualUpdateNotAvailable'}
            $name=Get-CafeGitHubHomeManualUpdateName $record $pair.PairTag $slot
            $signal=Open-CafeGitHubHomeManualUpdateSignal $name $PairedUserSid
            if($signal -isnot [Threading.EventWaitHandle]){return 'ManualUpdateNotAvailable'}
            try{if($signal.Set()){return 'ManualUpdateRequested'};return 'ManualUpdateNotConfirmed'}finally{$signal.Dispose()}
        }
        $observationRefusal=$null
        $result=Request-CafeExactLocalHomeAgentQuit -ExpectedControllerSha256 $AuthenticatedControllerSha256 -ExpectedAgentBuild ($tray.AgentSha256.Substring(0,12)) -RecheckRoute $gate -Action $Action -ObservationRefusal ([ref]$observationRefusal) -RequirePollAfterUtcTicks $releasedAt
        if($result -ceq 'NotIdleOrStale' -and $observationRefusal){
            Write-CafeHomeControllerMaintenanceDiagnostic $ctx ('HomeLocal'+$Action) 'StatusObservation' $observationRefusal
        }
        return $result
    }catch{return 'LocalQuitNotConfirmed'}
    finally{
        if($slot -and $slot -isnot [string]){$slot.Dispose()}
        if($activity){$activity.Dispose()}
        if($controller){$controller.Dispose()}
    }
}

function Read-CafeAutoControllerClaimForRecovery($Context,$Commands){
    $path=Join-Path $Context.Root 'github-home-controller-claim.v1'
    & $Commands.Assert $path -MayBeMissing
    if(-not [IO.File]::Exists($path)){return}
    Add-Type -AssemblyName System.Security
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $entropy=$encoding.GetBytes('CafeHomeControllerAuto-Intent-v1|'+$Context.Root.ToUpperInvariant())
    $raw=[Security.Cryptography.ProtectedData]::Unprotect((& $Commands.Read $path 16KB),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $claim=ConvertFrom-Json -InputObject ($encoding.GetString($raw))
    if($claim.Schema -ne 1 -or $claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or
       $claim.CurrentSha -cnotmatch '\A[a-f0-9]{64}\z' -or $claim.CandidateSha -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid automatic claim.'}
    return $claim
}
function New-CafeControllerAutoRestorationTrial($Context,[IO.FileStream]$Lock,[string]$Route,[string]$Controller,
    [string]$Version,[string]$Source,[scriptblock]$StillOwns){
    $centerLock=$null;$keep=$false
    try{
        $commands=Get-CafeControllerReviewCommands
        $claim=Read-CafeAutoControllerClaimForRecovery $Context $commands
        if(-not $claim -or $claim.CurrentSha -cne $Controller){return}
        $path=Join-Path $Context.Root ('github-home-controller-restored-'+$claim.CandidateSha+'.v2')
        $v3path=Join-Path $Context.Root ('github-home-controller-restored-'+$claim.CandidateSha+'.v3')
        & $commands.Assert $path -MayBeMissing; & $commands.Assert $v3path -MayBeMissing
        $schema=2;$count=4
        if([IO.File]::Exists($v3path)){
            if([IO.File]::Exists($path)){return}
            $path=$v3path;$schema=3;$count=6
            $commands=Get-CafeControllerCenterV3Commands
            $centerPath=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'ControlCenter\install.lock'
            & $commands.Assert $centerPath
            $centerLock=[IO.FileStream]::new($centerPath,'Open','ReadWrite','None')
        }
        if(-not [IO.File]::Exists($path)){return}
        $review=& $commands.ReadReview $Context $path $commands
        if($schema -eq 3 -and -not (& $commands.V3RestoredMatch $Context $review $Route $Controller)){return}
        if($review.schema -ne $schema -or $review.items.Count -ne $count -or $review.route -cne $Route -or
           $review.items[0].before -cne $Controller -or $review.items[0].after -cne $claim.CandidateSha -or
           (& $commands.PairDigest $Context $commands) -cne $claim.Pair){return}
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoConfirmation.psm1') -DisableNameChecking -PassThru
        $finalizer=& $auto {Get-Command Complete-CafeControllerAutoConfirmedArchive -CommandType Function}
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $start=[DateTime]::UtcNow.Ticks
        $diagnostic=@{Code='CallbackNotInvoked';Phase='NotStarted';ExceptionType='None';ExceptionCategory='None';AutoSelection='Pending'}
        $once=@{Confirmed=$false}
        $confirm={
            param($v,$s,$n,[long]$t,[int]$p)
            $now=[DateTime]::UtcNow.Ticks
            if($once.Confirmed -or $v -cne $Version -or $s -cne $Source -or $n -cne $nonce -or
               $p -ne $PID -or $t -lt $start -or $t -gt $now -or ($now-$t) -gt [TimeSpan]::FromSeconds(30).Ticks -or
               -not (& $commands.Gate $StillOwns)){return $false}
            $once.Confirmed=$true
            try{
                $result=& $finalizer $Context $Lock $review $Route $Controller $StillOwns $commands -Restored
                $diagnostic.AutoSelection=if($result -ceq 'AutoRestorationCommitted'){$result}else{'AutoConfirmationRecoveryRequired'}
            }catch{$diagnostic.AutoSelection='AutoConfirmationRecoveryRequired'}
            # Actual retained controller/runtime health was accepted. A
            # pending optional receipt must not strand the working tray.
            # No future auto trial is allowed while its claim remains.
            $diagnostic.Code='Confirmed';$diagnostic.Phase='RestoredHealth'
            if($centerLock){$centerLock.Dispose()}
            return $true
        }.GetNewClosure()
        $keep=$true
        return @{Nonce=$nonce;Confirm=$confirm;MaintenanceDiagnostic=$diagnostic}
    }catch{return}
    finally{if(-not $keep -and $centerLock){$centerLock.Dispose()}}
}

function New-CafeControllerAutoDeferralTrial($Context,[IO.FileStream]$Lock,[string]$Route,[string]$Controller,
    [string]$Version,[string]$Source,[scriptblock]$StillOwns,[string]$Owner){
    try{
        $pair=Get-CafeControllerPairDigest $Context
        $commands=Get-CafeControllerReviewCommands
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
        $verify=& $auto {Get-Command Test-CafeControllerAutoDeferredReceipt -CommandType Function}
        $proof=& $verify $Context.Root $Lock $Owner $pair $Controller $Route -AllowCommittedRecovery
        if(-not $proof){return}
        $finalizer=& $auto {Get-Command Complete-CafeControllerAutoDeferredHealth -CommandType Function}
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $start=[DateTime]::UtcNow.Ticks
        $once=@{Confirmed=$false}
        $diagnostic=@{Code='CallbackNotInvoked';Phase='NotStarted';ExceptionType='None';ExceptionCategory='None';AutoSelection='Pending'}
        $health={
            try{return ((& $commands.Gate $StillOwns) -and (& $commands.PairDigest $Context $commands) -ceq $pair)}
            catch{return $false}
        }.GetNewClosure()
        $confirm={
            param($v,$s,$n,[long]$t,[int]$p)
            $now=[DateTime]::UtcNow.Ticks
            if($once.Confirmed -or $v -cne $Version -or $s -cne $Source -or $n -cne $nonce -or
               $p -ne $PID -or $t -lt $start -or $t -gt $now -or ($now-$t) -gt [TimeSpan]::FromSeconds(30).Ticks -or
               -not (& $health)){return $false}
            $once.Confirmed=$true
            try{$diagnostic.AutoSelection=& $finalizer $Context.Root $Lock $Owner $pair $Controller $Route $proof.Id $health}
            catch{$diagnostic.AutoSelection='AutoDeferralHealthRecoveryRequired'}
            $diagnostic.Code='Confirmed';$diagnostic.Phase='DeferredHealth'
            # Old runtime's exact authenticated health is still valid if the
            # optional receipt cannot finish; the claim blocks further trials.
            return $true
        }.GetNewClosure()
        return @{Nonce=$nonce;Confirm=$confirm;MaintenanceDiagnostic=$diagnostic}
    }catch{return}
}
function Repair-CafeControllerAutoConfirmedArchive($Context,[IO.FileStream]$Lock,[string]$Route,[string]$Controller,[scriptblock]$StillOwns){
    $centerLock=$null
    try{
        $commands=Get-CafeControllerReviewCommands
        $claim=Join-Path $Context.Root 'github-home-controller-claim.v1'
        & $commands.Assert $claim -MayBeMissing
        if(-not [IO.File]::Exists($claim)){return 'NoAutoClaim'}
        $archive=Join-Path $Context.Root ('github-home-controller-rebind-history-'+$Controller+'.v2')
        $v3path=Join-Path $Context.Root ('github-home-controller-rebind-history-'+$Controller+'.v3')
        & $commands.Assert $archive -MayBeMissing; & $commands.Assert $v3path -MayBeMissing
        if([IO.File]::Exists($v3path)){
            if([IO.File]::Exists($archive)){return 'AutoConfirmationRecoveryRequired'}
            $archive=$v3path;$commands=Get-CafeControllerCenterV3Commands
            $centerPath=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'ControlCenter\install.lock'
            & $commands.Assert $centerPath
            $centerLock=[IO.FileStream]::new($centerPath,'Open','ReadWrite','None')
        }
        if(-not [IO.File]::Exists($archive)){return 'AutoConfirmationRecoveryRequired'}
        $review=& $commands.ReadReview $Context $archive $commands
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoConfirmation.psm1') -DisableNameChecking -PassThru
        $finalizer=& $auto {Get-Command Complete-CafeControllerAutoConfirmedArchive -CommandType Function}
        $result=& $finalizer $Context $Lock $review $Route $Controller $StillOwns $commands
        if($result -ceq 'AutoConfirmationCommitted'){
            Write-CafeHomeControllerMaintenanceDiagnostic $Context HomeSignIn AutoConfirmation Committed
        }elseif($result -cne 'NoAutoClaim'){
            Write-CafeHomeControllerMaintenanceDiagnostic $Context HomeSignIn AutoConfirmation RecoveryRequired
        }
        return $result
    }catch{return 'AutoConfirmationRecoveryRequired'}
    finally{if($centerLock){$centerLock.Dispose()}}
}

function Read-CafeVerifiedGitHubHomeTray($slot,[string]$ExpectedDirectory) {
    # Use the same exact verified entry before parking the old agent and at
    # subsequent sign-ins. A check-in probe alone cannot satisfy this gate.
    if($slot.Family -cne 'Home' -or $slot.Status -cne 'RetainedProofVerifiedHeld' -or
       $slot.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return 'RuntimeNotVerified'}
    if($slot.AgentPath -ine (Join-Path $ExpectedDirectory 'HomeRemote.ps1') -or
       $slot.LauncherPath -ine (Join-Path $ExpectedDirectory 'cafe.bat')){return 'RuntimeNotVerified'}
    $agentLease=@($slot.Handles|Where-Object {
        $_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $slot.AgentPath
    })
    $launcherLease=@($slot.Handles|Where-Object {
        $_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $slot.LauncherPath
    })
    if($agentLease.Count -ne 1 -or $launcherLease.Count -ne 1 -or
       $agentLease[0].Length -lt 1 -or $agentLease[0].Length -gt 2MB){return 'RuntimeNotVerified'}
    # A legacy or probe-only worker must not enter the tray as if it were
    # the GitHub-managed agent. Require the exact protocol in verified bytes.
    $bytes=New-Object byte[] ([int]$agentLease[0].Length)
    $agentLease[0].Position=0
    for($p=0;$p -lt $bytes.Length;$p+=$n){
        $n=$agentLease[0].Read($bytes,$p,$bytes.Length-$p)
        if($n -le 0){return 'RuntimeNotVerified'}
    }
    $agentLease[0].Position=0
    if($script:Utf8.GetString($bytes) -cnotmatch '(?m)^# CAFE_GITHUB_MANAGED_HOME_TRAY_V1\r?$'){return 'PersistentTrayProtocolMissing'}
    $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes
    return [pscustomobject]@{Status='VerifiedPersistentTray';AgentSha256=$digest;
        SupportsUpdateTrial=($script:Utf8.GetString($bytes) -cmatch '(?m)^# CAFE_GITHUB_MANAGED_HOME_TRIAL_V1\r?$');
        SupportsIdleUpdate=($script:Utf8.GetString($bytes) -cmatch '(?m)^# CAFE_GITHUB_MANAGED_HOME_IDLE_UPDATE_V1\r?$'); SupportsLocalPause=($script:Utf8.GetString($bytes) -cmatch '(?m)^# CAFE_GITHUB_MANAGED_HOME_LOCAL_PAUSE_V1\r?$');
        SupportsControllerMaintenance=($script:Utf8.GetString($bytes) -cmatch '(?m)^# CAFE_GITHUB_MANAGED_HOME_CONTROLLER_MAINTENANCE_V1\r?$'); SupportsSettingsHandoff=($script:Utf8.GetString($bytes) -cmatch '(?m)^# CAFE_GITHUB_MANAGED_HOME_SETTINGS_HANDOFF_V1\r?$')}
}

function Test-CafeVerifiedGitHubHomeRuntimeUpdateContract($Slot) {
    # V1's two endpoints must work together. The slot is supplied only by the
    # retained-proof reader. Versions order releases and never negotiate V1.
    try{
        $tray=Read-CafeVerifiedGitHubHomeTray $Slot ([IO.Path]::GetDirectoryName($Slot.AgentPath))
        if($tray -is [string] -or -not $tray.SupportsUpdateTrial){return $false}
        $null=Read-CafeGitHubHomeDesktopPayload $Slot
        return $true
    }catch{return $false}
}

function Test-CafeGitHubHomeInstallerPreflight($Policy,$Slot) {
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){return 'NotAuthorized'}
    $trust=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
    if($Policy.VerifierPath -ine (Join-Path $trust 'gh.exe') -or
       $Policy.TrustedRootPath -ine (Join-Path $trust 'trusted-root.jsonl')){return 'IndependentTrustRequired'}
    if($Slot.Version -cne $Policy.Version -or $Slot.SourceSha -cne $Policy.ApprovedSourceSha){return 'RuntimeNotVerified'}
    $expected=Join-Path $local ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$Policy.Version)
    $entry=Read-CafeVerifiedGitHubHomeTray $Slot $expected
    if($entry -is [string]){return $entry}
    if(-not $entry -or $entry.Status -cne 'VerifiedPersistentTray'){return 'RuntimeNotVerified'}
    try{
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $Policy.PairedUserSid -ApprovedLegacyArgumentsSha256 $Policy.ApprovedLegacyArgumentsSha256 -AuthenticatedControllerSha256 $Policy.AuthenticatedControllerSha256 -ExplicitConsent
        $before=& $routes.ReadRoute 'SignIn'
        if($before -isnot [string] -or -not $before){return 'RouteConflict'}
        # The native plan confirms the installed controller digest and re-reads
        # the exact least-privilege task. No hypothetical or guessed task action.
        $after=& $routes.PlanRoute 'SignIn' $before
        if($after -isnot [string] -or -not $after -or $before -ceq $after -or
           (& $routes.ReadRoute 'SignIn') -cne $before){return 'RouteConflict'}
        return 'PreflightVerified'
    }catch{return 'RouteConflict'}
}

function Initialize-CafeSettingsPipeNative {
    if('CafeSettingsPipeNative' -as [type]){return}
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
public static class CafeSettingsPipeNative {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetNamedPipeClientProcessId(SafePipeHandle f, out uint pid);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetNamedPipeServerProcessId(SafePipeHandle f, out uint pid);
 [StructLayout(LayoutKind.Sequential)] private struct SECURITY_ATTRIBUTES { public int nLength;public IntPtr lpSecurityDescriptor;[MarshalAs(UnmanagedType.Bool)] public bool bInheritHandle; }
 [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] private static extern SafePipeHandle CreateNamedPipe(string name,uint openMode,uint pipeMode,uint maxInstances,uint outSize,uint inSize,uint timeout,ref SECURITY_ATTRIBUTES security);
 public static SafePipeHandle CreateLocalOnly(string name,byte[] descriptor) {
  GCHandle pinned=GCHandle.Alloc(descriptor,GCHandleType.Pinned);
  try {
   SECURITY_ATTRIBUTES sa=new SECURITY_ATTRIBUTES(); sa.nLength=Marshal.SizeOf(typeof(SECURITY_ATTRIBUTES)); sa.lpSecurityDescriptor=pinned.AddrOfPinnedObject(); sa.bInheritHandle=false;
   // overlapped + first-instance + duplex; reject remote clients in kernel.
   return CreateNamedPipe(@"\\.\pipe\"+name,0x40080003,8,1,256,256,0,ref sa);
  } finally {pinned.Free();}
 }
}
"@
}
function New-CafeSettingsHandoffIdentity([string]$Owner,[string]$Controller,[string]$Pair,[string]$Version,[string]$Source,[int]$Session,[int]$AgentPid,[long]$Started){
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or
       $Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or $Source -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Session -lt 1 -or $AgentPid -lt 1 -or $Started -le 0){throw 'Invalid local Settings identity.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("CafeHomeSettingsV1|$Owner|$Controller|$Pair|$Version|$Source|$Session|$AgentPid|$Started"))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    return @{Owner=$Owner;Name=('CafeHomeSettingsV1-'+$hash);Session=$Session;AgentPid=$AgentPid;Started=$Started}
}
function Test-CafeSettingsPipeOwner($Context){
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$p=[Diagnostics.Process]::GetCurrentProcess()
    try{return ($id.IsAuthenticated -and -not $id.IsSystem -and $id.User.Value -ceq $Context.Owner -and $p.SessionId -eq $Context.Session -and $Context.Name -cmatch '\ACafeHomeSettingsV1-[a-f0-9]{64}\z')}
    finally{$id.Dispose();$p.Dispose()}
}
function Test-CafeSettingsPipePeer($Pipe,$Context,[bool]$Server){
    $process=$null
    try{
        Initialize-CafeSettingsPipeNative
        [uint32]$peer=0
        if($Server){
            if(-not [CafeSettingsPipeNative]::GetNamedPipeClientProcessId($Pipe.SafePipeHandle,[ref]$peer)){return $false}
        }elseif(-not [CafeSettingsPipeNative]::GetNamedPipeServerProcessId($Pipe.SafePipeHandle,[ref]$peer) -or $peer -ne $Context.AgentPid){return $false}
        if($peer -le 0 -or $peer -gt [int]::MaxValue){return $false}
        $process=[Diagnostics.Process]::GetProcessById([int]$peer)
        if($process.HasExited -or $process.SessionId -ne $Context.Session){return $false}
        if(-not $Server -and $process.StartTime.ToUniversalTime().Ticks -ne $Context.Started){return $false}
        if($Server){
            # The verified owner-only pipe DACL + native remote-client refusal/session
            # is the authorization boundary. No external process is launched.
            $name=$Pipe.GetImpersonationUserName()
            $peerSid=([Security.Principal.NTAccount]::new($name)).Translate([Security.Principal.SecurityIdentifier]).Value
            if($peerSid -cne $Context.Owner){return $false}
        }
        return $true
    }catch{return $false}
    finally{if($process){$process.Dispose()}}
}
function Test-CafeSettingsPipeAcl($Pipe,[string]$Owner){
    try{
        $security=$Pipe.GetAccessControl();$rules=@($security.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
        return ($security.AreAccessRulesProtected -and $security.GetOwner([Security.Principal.SecurityIdentifier]).Value -ceq $Owner -and $rules.Count -eq 1 -and
            $rules[0].IdentityReference.Value -ceq $Owner -and $rules[0].AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and
            $rules[0].PipeAccessRights -eq [IO.Pipes.PipeAccessRights]::FullControl)
    }catch{return $false}
}
function Open-CafeSettingsHandoffListener($Context){
    $pipe=$null
    try{
        if(-not(Test-CafeSettingsPipeOwner $Context) -or $Context.AgentPid -ne $PID){return}
        $process=[Diagnostics.Process]::GetCurrentProcess();try{if($process.StartTime.ToUniversalTime().Ticks -ne $Context.Started){return}}finally{$process.Dispose()}
        $owner=[Security.Principal.SecurityIdentifier]::new($Context.Owner)
        $acl=[IO.Pipes.PipeSecurity]::new();$acl.SetOwner($owner);$acl.SetAccessRuleProtection($true,$false)
        $acl.AddAccessRule([IO.Pipes.PipeAccessRule]::new($owner,[IO.Pipes.PipeAccessRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
        Initialize-CafeSettingsPipeNative
        $native=[CafeSettingsPipeNative]::CreateLocalOnly($Context.Name,$acl.GetSecurityDescriptorBinaryForm())
        if(-not $native -or $native.IsInvalid){if($native){$native.Dispose()};return}
        try{$pipe=[IO.Pipes.NamedPipeServerStream]::new([IO.Pipes.PipeDirection]::InOut,$true,$false,$native)}catch{$native.Dispose();return}
        if(-not(Test-CafeSettingsPipeAcl $pipe $Context.Owner)){return}
        $state=@{Pipe=$pipe;Wait=$pipe.BeginWaitForConnection($null,$null);Read=$null;Byte=[byte[]]::new(1);Phase='Waiting';Clock=$null;Context=$Context}
        $pipe=$null;return $state
    }catch{return}
    finally{if($pipe){$pipe.Dispose()}}
}
function Close-CafeSettingsHandoffListener($Listener){if($Listener -and $Listener.Pipe){$Listener.Pipe.Dispose();$Listener.Pipe=$null}}
function Poll-CafeSettingsHandoffListener($Listener,[scriptblock]$Eligible){
    # Called on existing tray UI timer. One connection is one request, no
    # persistent queue/retry and no action when eligibility is unknown.
    if(-not $Listener -or -not $Listener.Pipe){return 'Unavailable'}
    $pipe=$Listener.Pipe
    try{
        if($Listener.Phase -ceq 'Waiting'){
            if(-not $Listener.Wait.IsCompleted){return 'Waiting'}
            $pipe.EndWaitForConnection($Listener.Wait)
            $Listener.Clock=[Diagnostics.Stopwatch]::StartNew()
            $Listener.Read=$pipe.BeginRead($Listener.Byte,0,1,$null,$null);$Listener.Phase='Request'
            return 'Waiting'
        }
        if($Listener.Clock.ElapsedMilliseconds -gt 4000){Close-CafeSettingsHandoffListener $Listener;return 'Expired'}
        if(-not $Listener.Read.IsCompleted){return 'Waiting'}
        if($pipe.EndRead($Listener.Read) -ne 1){Close-CafeSettingsHandoffListener $Listener;return 'Rejected'}
        $ok=& $Eligible $Listener.Phase
        if($ok -isnot [bool] -or -not $ok -or -not(Test-CafeSettingsPipePeer $pipe $Listener.Context $true)){
            try{$pipe.WriteByte(0x4e);$pipe.Flush()}catch{};Close-CafeSettingsHandoffListener $Listener;return 'Rejected'
        }
        if($Listener.Phase -ceq 'Request' -and $Listener.Byte[0] -eq 0x53){
            $pipe.WriteByte(0x52);$pipe.Flush()
            $Listener.Read=$pipe.BeginRead($Listener.Byte,0,1,$null,$null);$Listener.Phase='Commit';return 'Waiting'
        }
        if($Listener.Phase -ceq 'Commit' -and $Listener.Byte[0] -eq 0x43){
            # Ack means accepted by current tray, not proof dialog painted.
            # If client disappeared the final write must succeed before action.
            $pipe.WriteByte(0x41);$pipe.Flush()
            Close-CafeSettingsHandoffListener $Listener
            return 'Accepted'
        }
        Close-CafeSettingsHandoffListener $Listener;return 'Rejected'
    }catch{Close-CafeSettingsHandoffListener $Listener;return 'Rejected'}
}
function Read-CafeSettingsPipeByte($Pipe,[Diagnostics.Stopwatch]$Clock){
    $buffer=[byte[]]::new(1);$pending=$Pipe.BeginRead($buffer,0,1,$null,$null)
    $left=[int][Math]::Max(0,5000-$Clock.ElapsedMilliseconds)
    if(-not $pending.AsyncWaitHandle.WaitOne($left) -or $Pipe.EndRead($pending) -ne 1){return -1}
    return [int]$buffer[0]
}
function Request-CafeSettingsHandoff($Context,[scriptblock]$StillOwns){
    # Call only AFTER Desktop settings modal closes and its mutex is released.
    $pipe=$null;$committed=$false
    try{
        $ok=& $StillOwns
        if($ok -isnot [bool] -or -not $ok -or -not(Test-CafeSettingsPipeOwner $Context)){return 'Unavailable'}
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $rights=[IO.Pipes.PipeAccessRights]::ReadWrite -bor [IO.Pipes.PipeAccessRights]::ReadPermissions
        $pipe=[IO.Pipes.NamedPipeClientStream]::new('.',$Context.Name,$rights,[IO.Pipes.PipeOptions]::Asynchronous,[Security.Principal.TokenImpersonationLevel]::Identification,[IO.HandleInheritability]::None)
        $pipe.Connect(500)
        if(-not(Test-CafeSettingsPipeAcl $pipe $Context.Owner) -or -not(Test-CafeSettingsPipePeer $pipe $Context $false)){return 'Unavailable'}
        $pipe.WriteByte(0x53);$pipe.Flush()
        if((Read-CafeSettingsPipeByte $pipe $clock) -ne 0x52){return 'RejectedOrUnavailable'}
        $ok=& $StillOwns
        if($clock.ElapsedMilliseconds -gt 4000 -or $ok -isnot [bool] -or -not $ok){return 'RejectedOrUnavailable'}
        $committed=$true;$pipe.WriteByte(0x43);$pipe.Flush()
        if((Read-CafeSettingsPipeByte $pipe $clock) -eq 0x41){return 'Accepted'}
        return 'UnconfirmedDoNotRetry'
    }catch{if($committed){return 'UnconfirmedDoNotRetry'};return 'Unavailable'}
    finally{if($pipe){$pipe.Dispose()}}
}

function Get-CafeGitHubHomeManualUpdateName($Record,[string]$Pair,$Slot) {
    if($Record.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or
       $Slot.Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or $Slot.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Slot.Family -cne 'Home' -or $Slot.Status -cne 'RetainedProofVerifiedHeld'){throw 'Invalid manual update binding.'}
    $hash=& $script:Core {param($b) Get-CafeManagedSHA $b} ($script:Utf8.GetBytes(($Record.owner+'|'+$Record.controller+'|'+$Pair+'|'+$Slot.Version+'|'+$Slot.SourceSha)))
    'Local\CafeHomeManualUpdate-'+$Record.owner+'-'+$hash
}

function New-CafeGitHubHomeManualUpdateSignal($Record,[string]$Pair,$Slot) {
    try{
        if(-not (Test-CafeHomeHandoffOwner $Record.owner)){return}
        $name=Get-CafeGitHubHomeManualUpdateName $Record $Pair $Slot
        $owner=[Security.Principal.SecurityIdentifier]::new($Record.owner)
        $security=[Security.AccessControl.EventWaitHandleSecurity]::new()
        $security.SetOwner($owner)
        $security.SetAccessRuleProtection($true,$false)
        $security.AddAccessRule([Security.AccessControl.EventWaitHandleAccessRule]::new(
            $owner,[Security.AccessControl.EventWaitHandleRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
        $created=$false
        $signal=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,$name,[ref]$created,$security)
        if(-not $created){$signal.Dispose();return}
        return $signal
    }catch{return}
}

function Open-CafeGitHubHomeManualUpdateSignal([string]$Name,[string]$Owner) {
    $signal=$null
    try{
        if($Name -cnotmatch '\ALocal\\CafeHomeManualUpdate-S-1-5-21-(?:[0-9]+-){3}[0-9]+-[a-f0-9]{64}\z'){return}
        $rights=[Security.AccessControl.EventWaitHandleRights]::Modify -bor [Security.AccessControl.EventWaitHandleRights]::ReadPermissions
        $signal=[Threading.EventWaitHandle]::OpenExisting($name,$rights)
        $security=$signal.GetAccessControl()
        $rules=@($security.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
        if(-not $security.AreAccessRulesProtected -or $security.GetOwner([Security.Principal.SecurityIdentifier]).Value -cne $Owner -or
           $rules.Count -ne 1 -or $rules[0].IdentityReference.Value -cne $Owner -or
           $rules[0].AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow -or
           $rules[0].EventWaitHandleRights -ne [Security.AccessControl.EventWaitHandleRights]::FullControl){return}
        $verified=$signal;$signal=$null;return $verified
    }catch{return}
    finally{if($signal){$signal.Dispose()}}
}

function Get-CafeGitHubHomeUpdateCheckDisposition($Monitor,[long]$Elapsed,$Signal){
    # A request accelerates only discovery. It supplies no code, version,
    # path or authorization and cannot make an idle/health gate succeed.
    if($Monitor.Pending -or $Monitor.Offered){return 'Wait'}
    # The AutoReset event is a coalescing pending request. Keep it signaled
    # while the known GitHub quota backoff forbids any discovery. When the
    # window expires an already-due scheduled check can satisfy it once.
    if($Monitor.Contains('QuotaUntil') -and $Elapsed -lt $Monitor.QuotaUntil){return 'Wait'}
    $requested=$Signal -and $Signal.WaitOne(0)
    if($Elapsed -ge $Monitor.Next){return 'Scheduled'}
    if($requested){return 'Manual'}
    return 'Wait'
}

function Get-CafeHomeRemainingQuotaMilliseconds([long]$UntilUtcTicks,[long]$NowUtcTicks){
    # Avoid PS5.1 overload inference from int literal 0 and a negative
    # epoch-sized double when quota delay is unset or expired.
    if($NowUtcTicks -le 0 -or $UntilUtcTicks -le $NowUtcTicks){return [long]0}
    $ticks=$UntilUtcTicks-$NowUtcTicks
    if($ticks -ge [TimeSpan]::FromHours(1).Ticks){return [long]3600000}
    # A positive sub-millisecond delay remains pending until its reset.
    return [long][Math]::Ceiling(([double]$ticks)/[TimeSpan]::TicksPerMillisecond)
}
# Optional controller discovery policy from committed local state only.
# It is deliberately absent until a separately authenticated current helper
# binding exists; ordinary runtime/Starter checks don't depend on this route.
# Until audited Control Center rebinding can be done as part of the same
# controller transaction, fail closed rather than strand local controls.
function Test-CafeControllerAutoPreservesControlCenter([string]$Root){
    try{
        $area=[IO.Path]::GetDirectoryName($Root)
        $binding=Join-Path $area 'ControlCenter\home-control.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $binding
        return (-not [IO.File]::Exists($binding))
    }catch{return $false}
}
# Scheduled post-confirm provisioning. Staging copies only the exact
# archived candidate inventory; actual canonical helper replacement is
# later delivered through the verified tray's idle transition.
function Get-CafeControllerMigrationIdlePolicy($Boot){
    try{
        if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           -not (& $Boot.StillOwnsRoute) -or (Get-CafeHomeStartupPreferenceFromBoot $Boot Read) -cne 'Enabled'){return}
        $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        $ctx=@{Root=$root}
        $pair=(Get-CafeGitHubHomeDesktopPair $ctx).PairTag
        if(-not(Test-CafeLocalControllerConsentReceipt $ctx $Boot.Record.owner $pair) -or
           -not(Test-CafeControllerReplacementPreservesStarter $root $Boot.Record.owner) -or
           -not(Test-CafeControllerAutoPreservesControlCenter $root)){return}
        $provision=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerHelperProvision.psm1') -PassThru -DisableNameChecking
        $stateModule=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
        $current=& $stateModule {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $Boot.HandoffLock
        if($current.Pending -or $current.Digest -cne $Boot.Record.controller -or $current.Owner -cne $Boot.Record.owner -or $current.Pair -cne $pair){return}
        $bindingPath=Join-Path $root 'github-home-controller-helper-binding.v1'
        $binding=& $stateModule {param($r,$p) Read-CafeControllerAutoRecord $r $p HelperBinding} $root $bindingPath
        $journal=Join-Path $root 'github-home-controller-helper-migration.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $journal
        if($binding.ControllerSha -ceq $current.Digest -and -not [IO.File]::Exists($journal)){return}
        $gate={return (& $Boot.StillOwnsRoute)}
        if(-not [IO.File]::Exists($journal)){
            $staged=& $provision {param($r,$l,$b,$g) Copy-CafeConfirmedControllerHelperProofInventory $r $l $b $g} $root $Boot.HandoffLock $Boot $gate
            if($staged -cne 'CurrentHelperProofInventoryRetained'){return}
        }
        $paths=@{}
        foreach($path in @((Join-Path $root 'github-home-controller-selection.v1'),$bindingPath,
            (Join-Path ([IO.Path]::GetDirectoryName($root)) 'HomeRemote\Device.json'),
            (Join-Path $root 'github-home-controller-maintenance-consent.v1'))){
            $paths[$path]=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 64KB)} $path
        }
        return @{Root=$root;Current=$current;Pair=$pair;Paths=$paths;Trust=$Boot.Record;Lock=$Boot.HandoffLock;
            Module=(Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerHelperProvision.psm1');Migration=$true}
    }catch{return}
}
function Get-CafeControllerIdleMonitorPolicy($Boot){
    try{
        if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           -not (& $Boot.StillOwnsRoute) -or (Get-CafeHomeStartupPreferenceFromBoot $Boot Read) -cne 'Enabled'){return}
        $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        $ctx=@{Root=$root}
        foreach($leaf in @('github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-handoff.pending')){
            $path=Join-Path $root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
            if([IO.File]::Exists($path)){return}
        }
        $pair=(Get-CafeGitHubHomeDesktopPair $ctx).PairTag
        if(-not(Test-CafeLocalControllerConsentReceipt $ctx $Boot.Record.owner $pair) -or
           -not(Test-CafeControllerReplacementPreservesStarter $root $Boot.Record.owner) -or
           -not(Test-CafeControllerAutoPreservesControlCenter $root)){return}
        $choice=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
        $bindingPath=Join-Path $root 'github-home-controller-helper-binding.v1'
        $snapshot=& $choice {
            param($r,$l,$p)
            $state=Read-CafeControllerAutoSelection $r $l
            $binding=Read-CafeControllerAutoRecord $r $p 'HelperBinding'
            @{State=$state;Binding=$binding}
        } $root $Boot.HandoffLock $bindingPath
        $state=$snapshot.State;$binding=$snapshot.Binding
        if($state.Pending -or $state.Owner -cne $Boot.Record.owner -or $state.Pair -cne $pair -or $state.Digest -cne $Boot.Record.controller -or
           $binding.Schema -ne 1 -or $binding.Owner -cne $state.Owner -or $binding.Pair -cne $pair -or
           $binding.ControllerSha -cne $state.Digest -or $binding.Version -cne $state.Version -or $binding.SourceSha -cne $state.SourceSha -or
           $binding.HelperSha -cnotmatch '\A[a-f0-9]{64}\z' -or $binding.HelperProofSha -cnotmatch '\A[a-f0-9]{64}\z'){return}
        # Keep only bounded digests of protected records. Worker rechecks
        # those exact bytes before any fetch or candidate proof admission.
        $paths=@{}
        foreach($path in @((Join-Path $root 'github-home-controller-selection.v1'),$bindingPath,
            (Join-Path ([IO.Path]::GetDirectoryName($root)) 'HomeRemote\Device.json'),
            (Join-Path $root 'github-home-controller-maintenance-consent.v1'))){
            $paths[$path]=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 64KB)} $path
        }
        $state|Add-Member NoteProperty HelperDigest $binding.HelperSha
        $state|Add-Member NoteProperty HelperProofDigest $binding.HelperProofSha
        return @{Root=$root;Current=$state;Paths=$paths;Trust=$Boot.Record;Module=(Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerHelperProvision.psm1')}
    }catch{return}
}
function Get-CafeRemoteDiscoveryDeadlineDisposition([bool]$Remote,[bool]$Expired,[long]$Deadline,[long]$Elapsed){
    if(-not $Remote){return 'Ordinary'}
    if($Expired){return 'DiscardLate'}
    if($Deadline -le 0 -or $Elapsed -ge $Deadline){return 'Expire'}
    return 'RemotePending'
}
function Set-CafeRemoteDiscoveryExpired($Monitor,$Boot,[long]$Elapsed){
    if((Get-CafeRemoteDiscoveryDeadlineDisposition $Monitor.Remote $Monitor.RemoteExpired $Monitor.RemoteDeadline $Elapsed) -cne 'Expire'){return $false}
    $Monitor.RemoteExpired=$true
    $Boot.RemoteCenter.Outcome=@{Updates=@{cafe='failed';agent='failed'};StarterVersion=$null}
    return $true
}
function New-CafeGitHubHomeIdleMonitor($Boot) {
    $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
    $selectionModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
    $select=& $selectionModule {Get-Command Update-CafeGitHubHomeSelection -CommandType Function}
    $runtime=(Get-Command Save-CafeGitHubHomeUpdateCandidate -CommandType Function -ErrorAction Stop).Module.Path
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $remaining=Get-CafeHomeRemainingQuotaMilliseconds $script:HomeGitHubQuotaBackoffUtcTicks ([DateTime]::UtcNow.Ticks)
    $monitor=@{Remote=$false;RemoteExpired=$false;RemoteDeadline=[long]0;Next=[long][TimeSpan]::FromHours(4).TotalMilliseconds;QuotaUntil=$remaining;Worker=$null;Pending=$null;Offered='';ControllerOffer=$null;Manual=$false}
    $signal=$null
    try{$signal=New-CafeGitHubHomeManualUpdateSignal $Boot.Record (Get-CafeControllerPairDigest @{Root=$root}) $Boot.Slot}catch{}
    $checkDue=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeGitHubHomeUpdateCheckDisposition',[Management.Automation.CommandTypes]::Function)
    $diagnostic=$ExecutionContext.InvokeCommand.GetCommand('Write-CafeHomeControllerMaintenanceDiagnostic',[Management.Automation.CommandTypes]::Function)
    $failureCode=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeHomeUpdateFailureCode',[Management.Automation.CommandTypes]::Function)
    $quotaBackoff=$ExecutionContext.InvokeCommand.GetCommand('Set-CafeHomeUpdateQuotaBackoff',[Management.Automation.CommandTypes]::Function)
    $expireRemote=$ExecutionContext.InvokeCommand.GetCommand('Set-CafeRemoteDiscoveryExpired',[Management.Automation.CommandTypes]::Function)
    $entry=@'
param($module,$policy,$starter,$controller,$signInPath,$remoteCheck)
$ErrorActionPreference='Stop'
$runtimeModule=Import-Module -Name $module -DisableNameChecking -PassThru -ErrorAction Stop
$staged=$null
try{$staged=Save-CafeGitHubHomeUpdateCandidate @policy}catch{if($remoteCheck -or -not $starter){throw}}
# Windows PowerShell reserves $HOME case-insensitively in new runspaces.
$homeUpdateStatus=if($staged -ceq 'UpToDate'){'no_candidate'}else{'failed'}
if($staged -and $staged -isnot [string]){
    try{
        $signIn=Import-Module -Name $signInPath -DisableNameChecking -PassThru -ErrorAction Stop
        if(& $signIn {param($slot) Test-CafeVerifiedGitHubHomeRuntimeUpdateContract $slot} $staged){
            if(-not $remoteCheck){return [string]$staged.Version}
            $homeUpdateStatus='available'
        }
    }finally{$staged.Dispose()}
}
$status=@{cafe=$homeUpdateStatus;agent=$homeUpdateStatus}
if($starter){
    $candidate=& $runtimeModule {
        param($b,$remoteCheck)
        $eligible={
            if(Test-CafeLegacyStarterBlocksNewSetup $b.Remote){return $false}
            foreach($barrier in @((Join-Path $b.Root 'StarterOff'),(Join-Path $b.Remote 'UnpairPending'))){
                if(& $script:CoreModule {param($p) Test-CafeManagedExists $p} $barrier){return $false}
            }
            return (& $script:CoreModule {
                param($p,$e,$t,$s)
                return ((Get-CafeManagedSHA (Read-CafeManagedBytes $p 16KB)) -ceq $t -and
                        (Get-CafeManagedSHA (Read-CafeManagedBytes $e 12KB)) -ceq $s)
            } $b.PairPath $b.ReceiptPath $b.PairTag $b.ReceiptHash)
        }
        Save-CafeCommittedStarterUpdateCandidate $b.Root $b.High $b.Trust $eligible -ReportNoCandidate:$remoteCheck
    } $starter ([bool]$remoteCheck)
    if($candidate -ceq 'UpToDate'){
        $status.starter='no_candidate'
    }elseif($candidate){
        try{
            if($remoteCheck){$status.starter='available'}else{return ('Starter:'+[string]$candidate.Version)}
        }finally{$candidate.Dispose()}
    }
}
if($controller -and -not $remoteCheck){
    $controllerModule=Import-Module $controller.Module -DisableNameChecking -PassThru
    $found=& $controllerModule {
        param($p)
        if($p.ContainsKey('Migration') -and $p.Migration){Find-CafeScheduledControllerMigrationReview $p}else{Find-CafeScheduledControllerReview $p}
    } $controller
    if($found){return $found}
}
if($remoteCheck){return @{Updates=$status;StarterVersion=if($status.Contains('starter')){$starter.Active}else{$null}}}
'@
    $record=$Boot.Record
    $signInPath=Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1'
    $starterPolicy=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeStarterIdleMonitorPolicy',[Management.Automation.CommandTypes]::Function)
    $controllerPolicy=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeControllerIdleMonitorPolicy',[Management.Automation.CommandTypes]::Function)
    $migrationPolicy=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeControllerMigrationIdlePolicy',[Management.Automation.CommandTypes]::Function)
    $poll={
        param([switch]$RemoteRequest,[switch]$CollectRemote)
        $requestStarted=$clock.ElapsedMilliseconds
        try{
            if($RemoteRequest -and ($monitor.Pending -or $monitor.Offered -or $monitor.ControllerOffer -or
               $clock.ElapsedMilliseconds -lt $monitor.QuotaUntil -or
               ($monitor.Contains('RemoteNext') -and $clock.ElapsedMilliseconds -lt $monitor.RemoteNext))){return $false}
            if(-not $Boot.HandoffLock.CanWrite){return $false}
            if($monitor.Pending){
                # A remote discovery receipt must precede the backend's 120-second
                # claim lease, allowing 12 seconds for tray dispatch and margin for
                # delivery. This is a monotonic admission deadline, not an OS-level
                # interrupt. Drain late work without publishing its result or offer.
                if((& $expireRemote $monitor $Boot $clock.ElapsedMilliseconds)){& $diagnostic @{Root=$root} HomeRemoteUpdate Discovery DeadlineExpired}
                if(-not $monitor.Pending.IsCompleted){return $false}
                try{
                    $captured=@($monitor.Worker.EndInvoke($monitor.Pending))
                    # A ready asynchronous handle is not evidence of timely results.
                    # Recheck after the collector returns, before publishing anything.
                    if((& $expireRemote $monitor $Boot $clock.ElapsedMilliseconds)){& $diagnostic @{Root=$root} HomeRemoteUpdate Discovery DeadlineExpired}
                    if($monitor.Remote){
                        $terminal=if(-not $monitor.Worker.HadErrors -and $captured.Count -eq 1 -and
                            $captured[0] -is [hashtable]){$captured[0]}else{@{Updates=@{cafe='failed';agent='failed'};StarterVersion=$null}}
                        # Decode and check the terminal result before the final
                        # monotonic admission check immediately preceding publication.
                        $outcome=if($terminal.Updates.cafe -ceq 'failed'){'CheckFailed'}else{'CheckCompleted'}
                        if((& $expireRemote $monitor $Boot $clock.ElapsedMilliseconds)){& $diagnostic @{Root=$root} HomeRemoteUpdate Discovery DeadlineExpired}
                        if($monitor.RemoteExpired){& $diagnostic @{Root=$root} HomeRemoteUpdate Discovery LateResultDiscarded}
                        else{
                            $Boot.RemoteCenter.Outcome=$terminal
                            & $diagnostic @{Root=$root} HomeRemoteUpdate Discovery $outcome
                        }
                    }elseif(-not $monitor.Worker.HadErrors -and $captured.Count -eq 1 -and
                       [string]$captured[0] -cmatch '\A(?:Starter:)?\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z'){
                        $monitor.Offered=[string]$captured[0]
                    }
                    if(-not $monitor.Worker.HadErrors -and $captured.Count -eq 1 -and $captured[0] -is [hashtable] -and
                       $captured[0].Status -cin @('ControllerCandidateProofVerifiedNotActivated','ControllerHelperMigrationVerified')){
                        if($monitor.ControllerOffer){$monitor.ControllerOffer.Review.Dispose()}
                        $monitor.ControllerOffer=$captured[0]
                    }
                    if($monitor.Manual){
                        $outcome=if($monitor.Worker.HadErrors){'CheckFailed'}elseif($monitor.Offered){'VerifiedCandidate'}else{'NoNewVerifiedCandidate'}
                        & $diagnostic @{Root=$root} HomeManualUpdate Discovery $outcome
                    }
                }catch{
                    if((& $expireRemote $monitor $Boot $clock.ElapsedMilliseconds)){& $diagnostic @{Root=$root} HomeRemoteUpdate Discovery DeadlineExpired}
                    if($monitor.Remote){
                        if($monitor.RemoteExpired){& $diagnostic @{Root=$root} HomeRemoteUpdate Discovery LateFailureDiscarded}
                        else{$Boot.RemoteCenter.Outcome=@{Updates=@{cafe='failed';agent='failed'};StarterVersion=$null}}
                    }
                    $failure=$_
                    if($monitor.Worker.Streams.Error.Count){$failure=$monitor.Worker.Streams.Error[0]}
                    $code=& $failureCode $failure
                    if($code -ceq 'GitHubApiRateLimited'){
                        $monitor.QuotaUntil=$clock.ElapsedMilliseconds+(& $quotaBackoff $failure)
                    }
                    $operation=if($monitor.Remote){'HomeRemoteUpdate'}elseif($monitor.Manual){'HomeManualUpdate'}else{'HomeRuntimeUpdate'}
                    & $diagnostic @{Root=$root} $operation Discovery $code
                    throw
                }finally{
                    $monitor.Worker.Dispose();$monitor.Worker=$null;$monitor.Pending=$null;$monitor.Manual=$false;$monitor.Remote=$false;$monitor.RemoteExpired=$false;$monitor.RemoteDeadline=[long]0
                }
            }
            if($CollectRemote){return $false}
            if($monitor.Offered){return $true}
            if($monitor.ControllerOffer -and ([DateTime]::UtcNow.Ticks-$monitor.ControllerOffer.Review.VerifiedUtc) -gt [TimeSpan]::FromMinutes(5).Ticks){
                $monitor.ControllerOffer.Review.Dispose();$monitor.ControllerOffer=$null
            }
            $disposition=if($RemoteRequest){'Remote'}else{& $checkDue $monitor $clock.ElapsedMilliseconds $signal}
            if($disposition -ceq 'Wait'){return $false}
            if($disposition -ceq 'Scheduled'){$monitor.Next=$clock.ElapsedMilliseconds+[TimeSpan]::FromHours(4).TotalMilliseconds}
            if(-not (& $Boot.StillOwnsRoute)){return $false}
            $selected=& $select -Root $root -Lock $Boot.HandoffLock -Enrollment $record -Operation Read
            if($selected.Pending){return $false}
            $policy=@{CurrentVersion=$selected.High;VerifierPath=$record.verifierPath;TrustedRootPath=$record.rootPath;
                IndependentVerifierSha256=$record.verifier;IndependentRootSha256=$record.root}
            # Network and proof verification run away from the tray and job loop.
            $monitor.Worker=[PowerShell]::Create()
            # An early manual Cafe check does not accelerate the separate Starter schedule.
            $starter=if($disposition -cin @('Scheduled','Remote')){& $starterPolicy $Boot}else{$null}
            if($RemoteRequest){$Boot.RemoteCenter.Outcome=$null}
            $controller=if($disposition -ceq 'Scheduled'){$p=& $controllerPolicy $Boot;if($p){$p}else{& $migrationPolicy $Boot}}else{$null}
            $null=$monitor.Worker.AddScript($entry).AddArgument($runtime).AddArgument($policy).AddArgument($starter).AddArgument($controller).AddArgument($signInPath).AddArgument($RemoteRequest.IsPresent)
            $monitor.Manual=($disposition -ceq 'Manual')
            $monitor.Pending=$monitor.Worker.BeginInvoke()
            $monitor.Remote=$RemoteRequest.IsPresent
            if($RemoteRequest){
                $monitor.RemoteNext=$clock.ElapsedMilliseconds+60000
                $monitor.RemoteDeadline=$requestStarted+75000
                $monitor.RemoteExpired=$false
                & $diagnostic @{Root=$root} HomeRemoteUpdate Discovery Started
                return $true
            }
            if($monitor.Manual){& $diagnostic @{Root=$root} HomeManualUpdate Discovery Started}
        }catch{
            if($monitor.Worker -and -not $monitor.Pending){$monitor.Worker.Dispose();$monitor.Worker=$null}
        }
        return $false
    }.GetNewClosure()
    $close={
        try{
            if($monitor.Worker){
                try{
                    if($monitor.Pending -and -not $monitor.Pending.IsCompleted){$monitor.Worker.Stop()}
                    elseif($monitor.Pending){
                        foreach($result in @($monitor.Worker.EndInvoke($monitor.Pending))){
                            if($result -is [hashtable] -and $result.Status -cin @('ControllerCandidateProofVerifiedNotActivated','ControllerHelperMigrationVerified') -and $result.Review){$result.Review.Dispose()}
                        }
                    }
                }catch{}
                finally{$monitor.Worker.Dispose();$monitor.Worker=$null;$monitor.Pending=$null}
            }
        }finally{if($monitor.ControllerOffer){$monitor.ControllerOffer.Review.Dispose();$monitor.ControllerOffer=$null};if($signal){$signal.Dispose()}}
    }.GetNewClosure()
    @{Poll=$poll;Close=$close;ControllerOffer={return $monitor.ControllerOffer}.GetNewClosure()}
}

function Test-CafeControllerV4Pending([string]$ManagedRoot){
    try{
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v4')){
            $path=Join-Path $ManagedRoot $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
            if([IO.File]::Exists($path) -or [IO.Directory]::Exists($path)){return $true}
        }
        return $false
    }catch{return $true}
}
function Get-CafeStarterIdleMonitorPolicy($Boot){
    $f=$null;$p=$null;$r=$null
    try{
        $h=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        if(Test-CafeControllerV4Pending $h){return}
        $root=Join-Path $h 'HomeStarter'
        $remote=Join-Path ([IO.Path]::GetDirectoryName($h)) 'HomeRemote'
        $enrolled=Join-Path $root 'starter-enrollment.v1'
        if(-not (& $script:Core {param($e) Test-CafeManagedExists $e} $enrolled)){return}
        $lock=Join-Path $root 'starter-update.lock'
        $pairPath=Join-Path $remote 'Device.json'
        & $script:Core {param($a,$b,$c) Assert-CafeManagedPath $a -MayBeMissing; Assert-CafeManagedPath $b; Assert-CafeManagedPath $c} $lock $pairPath $enrolled
        $f=[IO.FileStream]::new($lock,'OpenOrCreate','ReadWrite','None')
        $p=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $r=[IO.FileStream]::new($enrolled,'Open','Read','Read')
        $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
        $en=& $state {param($boot,$f,$p,$r) Open-CafeStarterUpdateEnrollment $boot $f $p $r} $Boot $f $p $r
        if(-not $en){return}
        $snapshot=& $state {param($e) & $script:HomeUpdate {param($c) Invoke-UpdateTransition $c Read '' '' ''} $e.State} $en
        if($snapshot.Pending){return}
        return @{Root=$root;Remote=$remote;High=$snapshot.High;Active=$snapshot.Active;Trust=$Boot.Record;PairPath=$pairPath;PairTag=$en.Receipt.pairTag;ReceiptPath=$enrolled;
            ReceiptHash=(& $script:Core {param($s) Get-CafeManagedSHA (Read-CafeManagedExactStream $s ([int]$s.Length))} $r)}
    }catch{return}
    finally{if($r){$r.Dispose()};if($p){$p.Dispose()};if($f){$f.Dispose()}}
}

function Invoke-CafeCommittedStarterMaintenance($Boot){
    $activity=$null;$fence=$null;$pair=$null;$receipt=$null;$active=$null;$candidate=$null;$launchWitness=$null
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or
           ($Boot.PSObject.Properties['UpdateTrial'] -and $Boot.UpdateTrial) -or
           ($Boot.PSObject.Properties['ControllerReview'] -and $Boot.ControllerReview)){return 'Deferred'}
        $managedHomeRoot=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        if(Test-CafeControllerV4Pending $managedHomeRoot){return 'RecoveryRequired'}
        $root=Join-Path $managedHomeRoot 'HomeStarter'
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managedHomeRoot)) 'HomeRemote'
        $approved=Join-Path $root 'starter-enrollment.v1'
        if(-not (& $script:Core {param($p) Test-CafeManagedExists $p} $approved)){return 'NotEnrolledOrOff'}
        $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
        $supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterControllerTrial.psm1') -PassThru -DisableNameChecking
        $probe=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterNativeProbe.psm1') -PassThru -DisableNameChecking
        $handoffTest=$Boot.StillOwnsRoute
        $core=$script:Core
        $game=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeManagedCS2Idle',[Management.Automation.CommandTypes]::Function)
        $desktop=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeGitHubHomeDesktopFree',[Management.Automation.CommandTypes]::Function)
        $canSwitch={
            return ((& $handoffTest) -and (& $game) -and (& $desktop $managedHomeRoot) -and
                -not (& $state {param($r,$h) Test-CafeStarterLocalOff $r $h} $root $remote))
        }.GetNewClosure()
        if(-not (& $canSwitch)){return 'Deferred'}
        $activity=Enter-CafeManagedActivityFence -Root $managedHomeRoot
        if($activity -isnot [IO.FileStream]){return 'Deferred'}
        $lockPath=Join-Path $root 'starter-update.lock'
        $pairPath=Join-Path $remote 'Device.json'
        & $core {
            param($l,$p,$a)
            Assert-CafeManagedPath $l -MayBeMissing
            Assert-CafeManagedPath $p
            Assert-CafeManagedPath $a
        } $lockPath $pairPath $approved
        $fence=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $receipt=[IO.FileStream]::new($approved,'Open','Read','Read')
        if($Boot.PSObject.Properties['StarterCanChange']){$Boot.StarterCanChange=$canSwitch}
        else{$Boot|Add-Member NoteProperty StarterCanChange $canSwitch}
        $en=& $state {param($b,$f,$p,$r) Open-CafeStarterUpdateEnrollment $b $f $p $r} $Boot $fence $pair $receipt
        if(-not $en){return 'NotEnrolledOrOff'}
        $selection=& $state {param($e) & $script:HomeUpdate {param($c) Invoke-UpdateTransition $c Read '' '' ''} $e.State} $en
        $runtime=$script:GitHubRuntime
        $active=& $runtime {param($r,$v,$b,$s) Open-CafeCommittedStarterRuntimeSlot $r $v '2026.12.23.1' $b $s} $root $selection.Active $Boot.Record $selection.Source
        if(-not $active -or $active.SourceSha -cne $selection.Source){return 'RetainedNotVerified'}
        $free={
            $l=$null
            try{
                $p=Join-Path $root 'starter-loop.lock'
                & $core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $p
                $l=[IO.FileStream]::new($p,'OpenOrCreate','ReadWrite','None')
                return [CafeBootstrapIdentity]::SingleRegular($l.SafeFileHandle)
            }catch{return $false}
            finally{if($l){$l.Dispose()}}
        }.GetNewClosure()
        $startConfirmed=$ExecutionContext.InvokeCommand.GetCommand('Start-CafeCommittedGitHubStarter',[Management.Automation.CommandTypes]::Function)
        # A prior controller may have failed after creating the native trial
        # but before confirming its exact exit. Its process witness was local
        # to that invocation. A vacant listener lease says nothing about a
        # non-dispatching trial, so hold the pending record for manual review.
        $restartGate=& $supervisor {param($j) Get-CafeStarterRestartDisposition $j} $selection
        if($restartGate -cne 'MayDiscover'){return $restartGate}
        $candidate=& $runtime {param($r,$high,$b,$ok) Save-CafeCommittedStarterUpdateCandidate $r $high $b $ok} $root $selection.High $Boot.Record $canSwitch
        if(-not $candidate){return 'NoReadyUpdate'}
        $nativeTrial=& $probe {Get-Command Invoke-CafeHeldStarterNativeTrial}
        $pairTag=$en.Receipt.pairTag
        $check={param($b,$a,$c) if(& $canSwitch){return 'Eligible'}}.GetNewClosure()
        $park={
            param($old,$n)
            # The exact running receiver sees Pending and releases its
            # exclusive local loop; the controller does not kill anything.
            $watch=[Diagnostics.Stopwatch]::StartNew()
            while($watch.ElapsedMilliseconds -lt 12000 -and (& $canSwitch)){
                if(& $free){return 'ExclusiveRetainedParked'}
                Start-Sleep -Milliseconds 250
            }
        }.GetNewClosure()
        $start={
            param($new,$n)
            $facts=@{SpawnInitiated=$false;Terminated=$false}
            $result=& $nativeTrial $new $n $canSwitch $pairTag $facts
            if($result){return @{Status='ExactTrialStarted';Ready=$result}}
            return @{Status='ExactTrialUnavailable';ProvenNotRunning=(-not $facts.SpawnInitiated -or $facts.Terminated)}
        }.GetNewClosure()
        $health={
            param($new,$peer,$n)
            if($peer.Ready.Status -ceq 'ObservedExactStarterReceiverReady' -and $peer.Ready.Nonce -ceq $n -and (& $free)){
                $peer.Ready.Status='ObservedExactStarterReady'
                $peer.Ready.PreviousReleased=$true
                return $peer.Ready
            }
        }.GetNewClosure()
        $stop={
            param($new,$peer,$n)
            # The exact trial is bounded, non-dispatching and returned only
            # after observed exit. Retake the exclusive loop as independent
            # evidence before any rollback can restart the retained receiver.
            if(& $free){
                if(-not $peer){return 'NoTrialObserved'}
                if($peer.Status -ceq 'ExactTrialStarted' -or ($peer.Status -ceq 'ExactTrialUnavailable' -and $peer.ProvenNotRunning -is [bool] -and $peer.ProvenNotRunning)){return 'ExactTrialStopped'}
            }
        }.GetNewClosure()
        $restore={param($old) & $startConfirmed $Boot.Record.owner $Boot.Record.controller}.GetNewClosure()
        $status=& $supervisor {param($b,$f,$p,$r,$a,$c,$n) Invoke-CafeManagedStarterControllerTrial $b $f $p $r $a $c $n} $Boot $fence $pair $receipt $active $candidate @{
            Check=$check;Park=$park;Start=$start;Health=$health;Stop=$stop;Restore=$restore}
        if($status -ceq 'StarterUpdateVerified' -and (& $canSwitch)){
            $tracking=@{SpawnInitiated=$false;DefinitePreflightFailure=$false}
            $started=& $startConfirmed $Boot.Record.owner $Boot.Record.controller -ReturnLaunchWitness -LaunchTracking $tracking
            if($started -is [pscustomobject] -and $started.Status -ceq 'LaunchRequested'){
                $launchWitness=$started
                $proof=New-CafeHomeStarterTrayLifecycle $Boot
                if($proof){
                    $wait=[Diagnostics.Stopwatch]::StartNew()
                    while($wait.ElapsedMilliseconds -lt 18000 -and (& $canSwitch)){
                        if(& $proof.Check){return 'CandidateFreshlyVerified'}
                        if(Test-CafeStarterCreatedProcessExited $launchWitness $candidate.Exe.Name $candidate.ExeSha){break}
                        Start-Sleep -Milliseconds 250
                    }
                }
            }
            # Never guess from a missing heartbeat or kill an incumbent.
            # Only proven vacancy under the fixed loop fence authorizes the
            # previous held slot to become committed again.
            $provenAbsent=Test-CafeStarterLaunchDefinitelyAbsent $tracking $launchWitness $candidate.Exe.Name $candidate.ExeSha
            if((& $canSwitch) -and $provenAbsent){
                $dispatch=Enter-CafeStarterDispatchFence $root
                if(-not $dispatch){return 'ConfirmedTrialLaunchUnverified'}
                try{
                    if(-not (& $free)){return 'ConfirmedTrialLaunchUnverified'}
                    $missing=@{Status='ConfirmedExactReceiverAbsent';Version=$candidate.Version;ExeSha=$candidate.ExeSha;PairTag=$pairTag}
                    $restored=& $state {
                        param($b,$f,$p,$r,$a,$c,$h)
                        Invoke-CafeGitHubStarterSelectionReview $b $f $p $r $a RestoreAfterConfirmedStartFailure $c '' $h
                    } $Boot $fence $pair $receipt $active $candidate $missing
                }finally{$dispatch.Dispose()}
                if($restored -ceq 'RolledBackToRetained' -and (& $canSwitch)){
                    $null=& $startConfirmed $Boot.Record.owner $Boot.Record.controller
                    return 'RollbackLaunchRequested'
                }
            }
            return 'ConfirmedTrialLaunchUnverified'
        }
        return $status
    }catch{return 'Unavailable'}
    finally{
        if($launchWitness){$launchWitness.Process.Dispose()}
        if($candidate){$candidate.Dispose()}
        if($active){$active.Dispose()}
        if($receipt){$receipt.Dispose()}
        if($pair){$pair.Dispose()}
        if($fence){$fence.Dispose()}
        if($activity){$activity.Dispose()}
    }
}

function New-CafeHistoricalStarterRetirementReview([scriptblock]$Gate,[Management.Automation.FunctionInfo]$Read,[Management.Automation.FunctionInfo]$Inspect,$Pins){
    # These two FunctionInfo objects are resolved from the exact retained
    # payload declarations above. Definition contains only the BODY; dot-
    # sourcing it would execute without the required Boot/path arguments.
    # Capture the complete reviewed declarations before closing the scope.
    $readAst=$Read.ScriptBlock.Ast
    $inspectAst=$Inspect.ScriptBlock.Ast
    if($readAst -isnot [Management.Automation.Language.FunctionDefinitionAst] -or $readAst.Name -cne 'Read-CafePilotRemovalFile' -or
       $inspectAst -isnot [Management.Automation.Language.FunctionDefinitionAst] -or $inspectAst.Name -cne 'Invoke-CafePilotRemovalFiles'){return}
    $readDeclaration=$readAst.Extent.Text
    $inspectDeclaration=$inspectAst.Extent.Text
    return {param($a)
        # Same actual read-only native removal inspection as the historical
        # Settings probe. No delete callback or old remote registration.
        try{
            $owns=& $Gate
            if($owns -isnot [bool] -or -not $owns -or -not $a.Historical){return 'ApprovalUnavailable'}
            . ([scriptblock]::Create($readDeclaration))
            . ([scriptblock]::Create($inspectDeclaration))
            $barrier=Read-CafePilotRemovalFile $a.Boot (Join-Path $a.Root 'StarterOff') 128
            if(-not $barrier -or [Text.Encoding]::UTF8.GetString($barrier) -cne 'Disabled locally.'){return 'ApprovalUnavailable'}
            if((Invoke-CafePilotRemovalFiles $a.Boot $a.Root $a.ExePin $Pins -InspectOnly) -ceq 'AlreadyRemoved'){return 'HistoricRemovedLocalOnly'}
            return 'HistoricOffRemovalPending'
        }catch{return 'ApprovalUnavailable'}
    }.GetNewClosure()
}
function Open-CafeVerifiedHistoricalStarterReviewFromBoot($Boot,$Context,$Pair){
    # Fixed, attested historical authority definitions from the current held
    # runtime and exact pinned old package. No raw portable script execution,
    # and no pretend Desktop gate in the controller-local inspection host.
    $old=$null;$closure=$null;$authority=$null;$keep=$false
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not (Test-CafeHomeHandoffOwner $Boot.Record.owner) -or
           -not (& $Boot.StillOwnsRoute) -or -not (Test-CafeManagedCS2Idle)){return}
        $payload=Read-CafeGitHubHomeDesktopPayload $Boot.Slot
        $errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$null,[ref]$errors)
        if($errors.Count){return}
        foreach($name in @('Get-CafeHomeStarterPilotPackageHash','Initialize-CafeHomeStarterPilotWindowsSecurity','Read-CafePilotRemovalFile',
            'Invoke-CafePilotRemovalFiles','Open-HomeStarterSettingsClosure','Enter-CafeManagedStarterMaintenanceAuthority','Get-CafeManagedStarterMaintenanceProbe')){
            $defs=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
            if($defs.Count -ne 1){return}
            . ([scriptblock]::Create($defs[0].Extent.Text))
        }
        $pin=Get-CafeHomeStarterPilotPackageHash
        if($pin -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'HomeRemote'
        $file=Join-Path $remote ('HomeRemote-'+$pin+'.ps1')
        & $script:Core {param($p) Assert-CafeManagedPath $p} $file
        $old=[IO.FileStream]::new($file,'Open','Read','Read')
        if($old.Length -lt 1 -or $old.Length -gt 1MB){return}
        $bytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $old
        if((& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $pin){return}
        $errors=$null;$prior=[Management.Automation.Language.Parser]::ParseInput($script:Utf8.GetString($bytes),[ref]$null,[ref]$errors)
        if($errors.Count){return}
        foreach($name in @('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeManagedSetupPublisherPin','Get-HomeStarterPinnedModuleSet','Get-HomeStarterSettingsClosurePins')){
            $defs=@($prior.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
            if($defs.Count -ne 1){return}
            . ([scriptblock]::Create($defs[0].Extent.Text))
        }
        if(-not(Initialize-CafeHomeStarterPilotWindowsSecurity)){return}
        $pairRead=Get-Command Get-CafeGitHubHomeDesktopPair -CommandType Function
        $ownerCheck=Get-Command Test-CafeHomeHandoffOwner -CommandType Function
        $idleCheck=Get-Command Test-CafeManagedCS2Idle -CommandType Function
        $gate={try{$o=& $Boot.StillOwnsRoute;if($o -isnot [bool] -or -not $o -or -not (& $ownerCheck $Boot.Record.owner) -or -not (& $idleCheck)){return $false};$now=& $pairRead $Context;return ($now.PairTag -ceq $Pair.PairTag -and $now.Origin -ceq $Pair.Origin)}catch{return $false}}.GetNewClosure()
        # Explicit verified Boot route exists only in this reviewed payload
        # generation. Old runtimes lacking it fail closed, never fake Desktop.
        $cmd=Get-Command Open-HomeStarterSettingsClosure -CommandType Function
        if(-not $cmd.Parameters.ContainsKey('VerifiedBootGate')){return}
        $closure=Open-HomeStarterSettingsClosure -VerifiedBootGate $gate
        if(-not $closure){return}
        $authority=Enter-CafeManagedStarterMaintenanceAuthority (Get-HomeManagedSetupPublisherPin) $pin $Pair $closure
        if(-not $authority){return}
        $closure=$null
        $pins=Get-HomeStarterPinnedModuleSet
        $probe=Get-Command Get-CafeManagedStarterMaintenanceProbe -CommandType Function
        $read=Get-Command Read-CafePilotRemovalFile -CommandType Function
        $inspect=Get-Command Invoke-CafePilotRemovalFiles -CommandType Function
        $review=New-CafeHistoricalStarterRetirementReview $gate $read $inspect $pins
        if($review -isnot [scriptblock]){return}
        if((& $probe $authority $pins) -cne 'HistoricRemovedLocalOnly'){return}
        $keep=$true
        return @{Authority=$authority;Gate=$gate;Review=$review;LegacyLease=$old}
    }catch{return}
    finally{if(-not $keep){if($authority){foreach($h in $authority.Files){$h.Dispose()};foreach($h in $authority.Closure.Leases){$h.Dispose()}};if($closure){foreach($h in $closure.Leases){$h.Dispose()}};if($old){$old.Dispose()}}}
}

function Close-CafeVerifiedHistoricalStarterReview($Review){
    if($Review){foreach($h in $Review.Authority.Files){$h.Dispose()};foreach($h in $Review.Authority.Closure.Leases){$h.Dispose()};$Review.LegacyLease.Dispose()}
}
function Get-CafeStarterHistoricalControllerFromRebind($History,[string]$Controller,[string]$Pair,[string]$Route){
    try{
        if($History.schema -ne 2 -or $History.id -cnotmatch '\A[a-f0-9]{32}\z' -or
           $History.route -cne $Route -or -not $Route -or $History.pair -cne $Pair -or $History.items.Count -ne 4 -or
           $History.items[0].after -cne $Controller -or $History.items[0].before -ceq $Controller){return ''}
        foreach($item in $History.items){
            if($item.before -cnotmatch '\A[a-f0-9]{64}\z' -or $item.after -cnotmatch '\A[a-f0-9]{64}\z'){return ''}
            $bytes=[Convert]::FromBase64String($item.old)
            if($bytes.Length -lt 1 -or $bytes.Length -gt 8MB -or (& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $item.before){return ''}
        }
        return [string]$History.items[0].before
    }catch{return ''}
}
function Get-CafeVerifiedStarterMigrationPriorControllers($Boot,$Context,$Migration){
    # The only prior controller authority is the authenticated completed rebind
    # archive chain, tied to the exact current held boot, pair and managed task.
    # Bound work; older or incomplete history requires separate recovery.
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or
           -not $Boot.UpdateState -or $Boot.UpdateState.Pending -or
           $Boot.Record.owner -cne $Migration.Owner -or $Boot.Record.controller -cne $Migration.Controller -or
           $Context.Root -ine $Migration.Root -or -not (Test-CafeHomeHandoffOwner $Migration.Owner) -or
           -not $Boot.HandoffLock.CanWrite -or $Boot.HandoffLock.Name -ine (Join-Path $Context.Root 'github-home-handoff.lock') -or
           -not (Test-CafeHomeSignInGate $Boot.StillOwnsRoute) -or (Get-CafeControllerPairDigest $Context) -cne $Migration.Pair){return}
        $record=Read-CafeGitHubHomeBootReceipt $Context $Migration.Owner $Migration.Controller
        $policy=@{Owner=$Migration.Owner;Version=$record.version;Controller=$Migration.Controller;Legacy=$record.legacy}
        $journal=Read-CafeHomeSignInJournal $Context $policy
        $prior=[Collections.Generic.List[string]]::new();$cursor=$Migration.Controller
        for($i=0;$i -lt 8;$i++){
            $archive=Join-Path $Context.Root ('github-home-controller-rebind-history-'+$cursor+'.v2')
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
            if(-not [IO.File]::Exists($archive)){break}
            $history=Read-CafeControllerRebindRecovery $Context $archive
            $before=Get-CafeStarterHistoricalControllerFromRebind $history $cursor $Migration.Pair $journal.after
            if(-not $before -or $before -ceq $Migration.Controller -or $before -cin $prior){return}
            $prior.Add($before);$cursor=$before
        }
        if(-not (Test-CafeHomeSignInGate $Boot.StillOwnsRoute) -or (Get-CafeControllerPairDigest $Context) -cne $Migration.Pair){return}
        return $prior.ToArray()
    }catch{return}
}
function Complete-CafeHistoricalStarterSetupConsent($Module,$Migration,$Review,$Boot,$Context){
    if(-not $Review){return $true}
    $prior=@()
    if([IO.File]::Exists($Migration.File)){$prior=@(Get-CafeVerifiedStarterMigrationPriorControllers $Boot $Context $Migration)}
    $out=& $Module {param($c,$r,$p) New-CafeStarterMigrationReceipt $c $r.Authority $true $r.Gate $r.Review -PriorControllers $p} $Migration $Review $prior
    return ($out -cin @('ReviewedNotEnrolled','ReReviewedNotEnrolled','AlreadyReviewed'))
}

function New-CafeStarterFirstUseAuthorityGate($StartupRead,$StageModule,$Boot,$Context,$Record,[string]$Root,$Diagnostic){
    # Capture the original private FunctionInfo and exact module instance.
    # Require one Boolean result, never a truthy collection from nested imports.
    return {
        try{
            $Diagnostic.Reason='StartupPreferenceChanged';$Diagnostic.Failure=$null
            if((& $StartupRead $Boot Read) -cne 'Enabled'){return $false}
            $Diagnostic.Reason='SeedAuthorityRejected'
            $ready=& $StageModule {param($b,$c,$r,$d,$diag) Test-CafeStarterSeedAuthority $b $c $r -Dormant:$d -Diagnostic $diag} $Boot $Context $Record ([bool][IO.Directory]::Exists($Root)) $Diagnostic
            if($ready -isnot [bool] -or -not $ready){return $false}
            $Diagnostic.Reason='Ready';return $true
        }catch{$Diagnostic.Reason='SeedAuthorityException';$Diagnostic.Failure=$_;return $false}
    }.GetNewClosure()
}
function New-CafeProductionStarterDormantVerifier($ProofModule,[string]$Root,$Record){
    # Dormant local acceptance can originate from an advanced unpublished pilot.
    # Normal Enable must prove this exact seed is now immutable and published,
    # with the same accepted source and bytes. No latest/pilot fallback.
    return {
        param($v,$p,$s)
        & $ProofModule {
            param($parent,$ver,$dir,$r,$source)
            $accepted=Open-CafePreviouslyAcceptedStarterInputs $parent $ver $source $dir $r
            if(-not $accepted -or $accepted.SourceSha -cne $source -or $accepted.Version -cne $ver){return}
            $published=Open-CafeVerifiedImmutableStarterInputs -Version $ver -MinimumVersion '2026.12.23.1' -ReleaseDirectory $dir -VerifierPath $r.verifierPath -TrustedRootPath $r.rootPath -IndependentVerifierSha256 $r.verifier -IndependentRootSha256 $r.root
            if($published -and $published.Family -ceq 'Starter' -and $published.Version -ceq $ver -and $published.SourceSha -ceq $source){return $published}
        } $Root $v $p $Record $s
    }.GetNewClosure()
}
function Get-CafeExactStarterDormantOffer($StageModule,$Context,[string]$Remote,$Record,[scriptblock]$Verify,[scriptblock]$Eligible){
    # Read-only preflight. Hold and verify the exact existing dormant seed and
    # current pairing just long enough to identify the public offer; release
    # the leases before opening the one local consent dialog.
    $previewPair=$null;$preview=$null
    try{
        if(-not (& $Eligible)){return}
        $path=Join-Path $Remote 'Device.json'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        $previewPair=[IO.FileStream]::new($path,'Open','Read','Read')
        $preview=& $StageModule {param($h,$r,$b,$f,$v,$e) Open-CafeStarterRetainedDormantAtRoot $h $r $b $f $v $e} $Context.Root $Remote $Record $previewPair $Verify $Eligible
        if($preview -and $preview.Status -ceq 'DormantSeedProofVerifiedHeld' -and (& $Eligible)){
            return [pscustomobject]@{Version=$preview.Version;SourceSha=$preview.SourceSha;ManifestSha=$preview.Receipt.manifestSha;
                PackageSha=$preview.Receipt.packageSha;ProofSha=$preview.Receipt.proofSha;SeedSha=$preview.Receipt.seedSha}
        }
    }catch{return}
    finally{if($preview){$preview.Dispose()};if($previewPair){$previewPair.Dispose()}}
}
function Test-CafeExactStarterOffer($Offer){
    if($Offer -isnot [pscustomobject] -or (@($Offer.PSObject.Properties.Name|Sort-Object) -join ',') -cne 'ManifestSha,PackageSha,ProofSha,SeedSha,SourceSha,Version' -or
       $Offer.Version -isnot [string] -or $Offer.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $Offer.SourceSha -isnot [string] -or $Offer.SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){return $false}
    foreach($leaf in @('ManifestSha','PackageSha','ProofSha','SeedSha')){if($Offer.$leaf -isnot [string] -or $Offer.$leaf -cnotmatch '\A[a-f0-9]{64}\z'){return $false}}
    return $true
}
function Test-CafeExactStarterOfferMatch($Offer,$HeldSeed){
    try{
        if(-not (Test-CafeExactStarterOffer $Offer) -or -not $HeldSeed -or $HeldSeed.Status -cne 'DormantSeedProofVerifiedHeld' -or
           $HeldSeed.Family -cne 'Starter' -or $HeldSeed.Version -cne $Offer.Version -or $HeldSeed.SourceSha -cne $Offer.SourceSha -or
           $HeldSeed.ExeSha -cne $Offer.SeedSha -or -not $HeldSeed.Receipt){return $false}
        foreach($field in @('ManifestSha','PackageSha','ProofSha','SeedSha')){if($HeldSeed.Receipt.$field -cne $Offer.$field){return $false}}
        return $true
    }catch{return $false}
}
function Get-CafeReviewedStarterApproval($ProofModule,[string]$Coordinates){
    # Private maintainer review input only. No manual UI field, environment
    # override, raw download URL, arbitrary command, or public release fallback.
    try{
        $approval=& $ProofModule {param($c) ConvertFrom-CafeStarterPilotApproval $c} $Coordinates
        if($approval -isnot [hashtable] -or -not (& $ProofModule {param($v) Test-CafeUnpublishedStarterReviewTag $v} $approval.Version)){return}
        return $approval
    }catch{return}
}
function Get-CafeReviewedStarterInputDirectory($Context,[string]$Directory){
    try{
        $base=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'StarterReviewInput'
        $path=[IO.Path]::GetFullPath($Directory)
        if($path -ine $Directory -or [IO.Path]::GetDirectoryName($path) -ine $base -or [IO.Path]::GetFileName($path) -cnotmatch '\A[a-f0-9]{32}\z'){return}
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $path
        $limits=@{'cafe-starter-runtime.manifest.json'=8KB;'cafe-starter-runtime.zip'=16MB;'runtime-proof.jsonl'=4MB}
        $files=@(Get-ChildItem -LiteralPath $path -Force|Select-Object -First 4)
        if($files.Count -ne 3){return}
        foreach($file in $files){
            if($file -isnot [IO.FileInfo] -or $file.Name -cnotin $limits.Keys -or $file.Length -lt 1 -or $file.Length -gt $limits[$file.Name] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){return}
            & $script:Core {param($p) Assert-CafeManagedPath $p} $file.FullName
        }
        return $path
    }catch{return}
}
function New-CafeReviewedStarterDormantVerifier($ProofModule,[string]$Root,$Record,[hashtable]$Approval){
    return {
        param($v,$p,$s)
        if($v -cne $Approval.Version -or $s -cne $Approval.SourceSha){return}
        & $ProofModule {
            param($parent,$ver,$dir,$r,$source,$approved)
            $accepted=Open-CafePreviouslyAcceptedStarterInputs $parent $ver $source $dir $r
            if(-not $accepted -or $accepted.Version -cne $ver -or $accepted.SourceSha -cne $source){return}
            Open-CafeGitHubRuntimeInputs -Family Starter -Version $ver -MinimumVersion '2026.12.23.1' -SourceSha $source -ReleaseDirectory $dir -VerifierPath $r.verifierPath -TrustedRootPath $r.rootPath -IndependentVerifierSha256 $r.verifier -IndependentRootSha256 $r.root -ApprovedStarterPilot $approved
        } $Root $v $p $Record $s $Approval
    }.GetNewClosure()
}
function Get-CafeStarterPartialScopedClassification([string]$Root){
    # Presence only, never enrollment/retirement authority. The scoped
    # receipt can survive a failed nonce trial without an active receipt.
    # Do not decrypt it or synthesize the missing active enrollment.
    try{
        if([IO.Path]::GetFileName($Root) -cne 'HomeStarter'){return 'PartialStarterStateUnverified'}
        return (& $script:Core {
            param($r)
            Assert-CafeManagedPath $r -Directory -MayBeMissing
            if(-not (Test-CafeManagedExists $r)){return 'NoPartialScopedMarker'}
            $scoped=Join-Path $r 'starter-scoped.v1';$active=Join-Path $r 'starter-enrollment.v1'
            Assert-CafeManagedPath $scoped -MayBeMissing
            Assert-CafeManagedPath $active -MayBeMissing
            if((Test-CafeManagedExists $scoped) -and -not (Test-CafeManagedExists $active)){return 'PartialStarterRecoveryRequired'}
            return 'NoPartialScopedMarker'
        } $Root)
    }catch{return 'PartialStarterStateUnverified'}
}
function Invoke-CafeManagedStarterFirstUseSettings($Boot,$Parent,[switch]$PreparePilot,[switch]$ReviewedPilotTrial,[string]$ReviewedCoordinates,[string]$ReviewedDirectory){
    $held=$null;$pair=$null;$seed=$null;$activity=$null;$scratch=$null;$historicalReview=$null;$migration=$null;$migrationModule=$null
    $context=$null;$diagnosticContext=$null;$phase='BootGate';$operation=if($PreparePilot){'StarterPreparePilot'}elseif($ReviewedPilotTrial){'StarterReviewedPilotTrial'}else{'StarterSetup'}
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if($local){$diagnosticContext=@{Root=(Join-Path $local 'CafeLauncher\Managed')}}
        $startupRead=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeHomeStartupPreferenceFromBoot',[Management.Automation.CommandTypes]::Function)
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or
           -not (Test-CafeHomeSignInGate $Boot.StillOwnsRoute) -or -not (Test-CafeHomeHandoffOwner $Boot.Record.owner)){Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext $operation $phase 'NotAuthorized';return 'NotAuthorized'}
        if(($PreparePilot -and $ReviewedPilotTrial) -or ((-not $PreparePilot -and -not $ReviewedPilotTrial) -and ($ReviewedCoordinates -or $ReviewedDirectory)) -or
           ($ReviewedPilotTrial -and $ReviewedDirectory)){return 'PilotApprovalInvalid'}
        $phase='JournalContext'
        $context=Get-CafeHomeSignInJournalContext
        $phase='StartupPreference'
        if($Boot.HandoffLock.Name -ine (Join-Path $context.Root 'github-home-handoff.lock')){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'HandoffMismatch';return 'NotAuthorized'}
        if((& $startupRead $Boot Read) -cne 'Enabled'){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'StartupDisabled';return 'StartupDisabled'}
        if(Test-CafeControllerV4Pending $context.Root){return 'RecoveryRequired'}
        $phase='LegacyFence'
        $remote=Join-Path ([IO.Path]::GetDirectoryName($context.Root)) 'HomeRemote'
        $root=Join-Path $context.Root 'HomeStarter'
        # A legacy Off path or residual files remain protected. Setup cannot
        # retire the old helper, erase its Tombstone, or rotate its credential.
        if(Test-CafeLegacyStarterBlocksNewSetup $remote){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'LegacyStarterSeparate';return 'LegacyStarterSeparate'}
        $partial=Get-CafeStarterPartialScopedClassification $root
        if($partial -cne 'NoPartialScopedMarker'){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'PartialScopedState' $partial;return $partial}
        foreach($item in @('StarterOff','starter-scoped.v1','starter-enrollment.v1')){
            if(& $script:Core {param($p) Test-CafeManagedExists $p} (Join-Path $root $item)){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'AlreadyExistsOrOff';return 'AlreadyExistsOrOff'}
        }
        $phase='ImportStageModule'
        $stageModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
        $phase='ImportActivationModule'
        $activation=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterActivation.psm1') -PassThru -DisableNameChecking
        $proofModule=$script:GitHubRuntime
        $phase='ReadBootReceipt'
        $record=Read-CafeGitHubHomeBootReceipt $context $Boot.Record.owner $Boot.Record.controller
        $phase='HistoricalMigrationReview'
        $migrationModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -PassThru -DisableNameChecking
        $currentPair=Get-CafeGitHubHomeDesktopPair $context
        $migration=& $migrationModule {param($r,$h,$o,$p,$c) Get-CafeStarterMigrationIdentity $r $h $o $p $c} $context.Root $remote $record.owner $currentPair.PairTag $record.controller
        $migrationState=& $migrationModule {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $migration
        if($migrationState -ceq 'HistoricalRetiredNeedsReview'){
            $historicalReview=Open-CafeVerifiedHistoricalStarterReviewFromBoot $Boot $context $currentPair
            if(-not $historicalReview){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'LegacyMigrationReviewUnavailable';return 'LegacyMigrationReviewUnavailable'}
        }elseif($migrationState -cnotin @('NoLegacy','HistoricalRetiredReviewed')){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'HistoricalMigrationReview' 'LegacyMigrationReviewUnavailable';return 'LegacyMigrationReviewUnavailable'}
        $migrationNote=if($historicalReview){' This also records the already verified local retirement of the older Starter for the current verified controller; if a prior controller receipt must be replaced, its exact old proof is preserved. Historical proofs and current pairing remain unchanged.'}else{''}
        $dormant=[bool][IO.Directory]::Exists($root)
        $phase='SeedAuthority'
        $eligibility=@{Reason='NotChecked';Failure=$null}
        $eligible=New-CafeStarterFirstUseAuthorityGate $startupRead $stageModule $Boot $context $record $root $eligibility
        if(-not (& $eligible)){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase $eligibility.Reason $eligibility.Failure
            return 'NotAuthorized'
        }
        $phase='ConsentDialog'
        Add-Type -AssemblyName System.Windows.Forms
        if($PreparePilot){
            if($dormant){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'AlreadyExistsOrOff';return 'AlreadyExistsOrOff'}
            $phase='PilotCoordinates'
            $pilot=Get-CafeReviewedStarterApproval $proofModule $ReviewedCoordinates
            $inputs=Get-CafeReviewedStarterInputDirectory $context $ReviewedDirectory
            if(-not $pilot -or -not $inputs){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'PilotApprovalInvalid';return 'PilotApprovalInvalid'}
            $phase='ReviewProof'
            try{
                $review=& $proofModule {param($r,$a,$dir) Open-CafeGitHubRuntimeInputs -Family Starter -Version $a.Version -MinimumVersion '2026.12.23.1' -SourceSha $a.SourceSha -ReleaseDirectory $dir -VerifierPath $r.verifierPath -TrustedRootPath $r.rootPath -IndependentVerifierSha256 $r.verifier -IndependentRootSha256 $r.root -ApprovedStarterPilot $a} $record $pilot $inputs
                if(-not $review -or $review.SourceSha -cne $pilot.SourceSha -or $review.Version -cne $pilot.Version){return 'PilotApprovalInvalid'}
            }catch{Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'PilotApprovalInvalid' $_;return 'PilotApprovalInvalid'}
            $phase='ConsentDialog'
            $message="Prepare GitHub Home Starter pilot $($pilot.Version) from source $($pilot.SourceSha) for this Windows account? This only stages the verified files. It does not start a listener, contact the dashboard or change pairing or startup."
            if([Windows.Forms.MessageBox]::Show($Parent,($message+$migrationNote),'Prepare exact Home Starter pilot','YesNo','Question','Button2') -ne [Windows.Forms.DialogResult]::Yes){return 'Declined'}
            if(-not (& $proofModule {param($v) Test-CafeUnpublishedStarterReviewTag $v} $pilot.Version)){return 'PilotApprovalInvalid'}
            if(-not (& $eligible)){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'SeedAuthority' $eligibility.Reason $eligibility.Failure;return 'NotAuthorized'}
            if(-not (Complete-CafeHistoricalStarterSetupConsent $migrationModule $migration $historicalReview $Boot $context)){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'HistoricalMigrationReview' 'LegacyMigrationReviewUnavailable';return 'LegacyMigrationReviewUnavailable'}
            Close-CafeVerifiedHistoricalStarterReview $historicalReview;$historicalReview=$null
            $phase='PreparePilot'
            $prepared=& $stageModule {
                param($b,$p,$d,$ok)
                Prepare-CafeGitHubStarterFirstEnrollment -VerifiedHomeBoot $b -Version $p.Version -ReleaseDirectory $d -AlreadyApproved $ok -ApprovedUnpublishedPilot $p
            } $Boot $pilot $inputs $eligible
            if($prepared -is [pscustomobject] -and $prepared.Status -ceq 'DormantSeedPreparedNotActivated'){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'PilotPreparedNotEnabled';return 'PilotPreparedNotEnabled'}
            $reason=if($prepared -is [string] -and $prepared -cin @('NotApproved','NotAuthorized','NotVacantOrOwned','NotVerified','DeferredBusy','UnexpectedStageInventory','Unavailable','VerifiedReleaseUnavailable')){$prepared}else{'UnverifiedResult'}
            Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase $reason
            return 'PilotPreparationUnverified'
        }
        $phase='ReleasePreflight'
        if($ReviewedPilotTrial){
            if(-not $dormant){return 'PilotApprovalInvalid'}
            $pilot=Get-CafeReviewedStarterApproval $proofModule $ReviewedCoordinates
            if(-not $pilot){return 'PilotApprovalInvalid'}
            $reviewVerifier=New-CafeReviewedStarterDormantVerifier $proofModule $root $record $pilot
            $offer=Get-CafeExactStarterDormantOffer $stageModule $context $remote $record $reviewVerifier $eligible
            if(-not (Test-CafeExactStarterOffer $offer) -or $offer.Version -cne $pilot.Version -or $offer.SourceSha -cne $pilot.SourceSha -or
               $offer.ManifestSha -cne $pilot.ManifestSha256 -or $offer.PackageSha -cne $pilot.PackageSha256 -or $offer.ProofSha -cne $pilot.ProofSha256){return 'PilotApprovalInvalid'}
        }else{
            $publishedVerifier=New-CafeProductionStarterDormantVerifier $proofModule $root $record
            try{
                if($dormant){
                    $offer=Get-CafeExactStarterDormantOffer $stageModule $context $remote $record $publishedVerifier $eligible
                }else{
                    $candidateScratch=Join-Path $local ('.starter-opt-in-download-'+[guid]::NewGuid().ToString('N'))
                    if([IO.Directory]::Exists($candidateScratch) -or [IO.File]::Exists($candidateScratch)){return 'Unavailable'}
                    $null=New-Item -Path $candidateScratch -ItemType Directory -ErrorAction Stop
                    $scratch=$candidateScratch # cleanup only the directory created by this attempt
                    $offer=& $proofModule {param($r,$p,$ok) Save-CafeImmutableStarterFirstInputs $r $p $ok} $record $scratch $eligible
                }
            }catch{Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'VerifiedReleaseUnavailable' $_;return 'VerifiedReleaseUnavailable'}
            if(-not (Test-CafeExactStarterOffer $offer)){
                Write-CafeHomeControllerMaintenanceDiagnostic $context $operation $phase 'VerifiedReleaseUnavailable'
                return 'VerifiedReleaseUnavailable'
            }
        }
        if(-not (& $eligible)){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'SeedAuthority' $eligibility.Reason $eligibility.Failure;return 'NotAuthorized'}
        $phase='ConsentDialog'
        if($ReviewedPilotTrial){
            $prompt="Run the independently reviewed unpublished Home Starter $($offer.Version) on this Windows account for a private acceptance trial? This uses your existing paired Home Agent and installs its own optional startup task. It is not the public production release, and this approval does not publish anything. Normal Cafe, Home Agent and Windows sign-in stay unchanged."
            if([Windows.Forms.MessageBox]::Show($Parent,($prompt+$migrationNote),'Run exact Home Starter review trial','YesNo','Question','Button2') -ne [Windows.Forms.DialogResult]::Yes){return 'Declined'}
            # Still unpublished after consent, before any history/enrollment writes.
            if(-not (& $proofModule {param($v) Test-CafeUnpublishedStarterReviewTag $v} $pilot.Version)){return 'PilotApprovalInvalid'}
        }else{
            $prompt="Enable Home Starter $($offer.Version) for this Windows account? It uses your existing Cafe Home Agent pairing so your private dashboard can start the Agent after you deliberately quit it. Cafe verifies the published release and installs a separate optional startup task. No new pairing or key is needed. Your normal Cafe, Home Agent and Windows sign-in stay unchanged."
            if([Windows.Forms.MessageBox]::Show($Parent,($prompt+$migrationNote),'Enable Home Starter','YesNo','Question','Button2') -ne [Windows.Forms.DialogResult]::Yes){return 'Declined'}
        }
        if(-not (& $eligible)){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'SeedAuthority' $eligibility.Reason $eligibility.Failure;return 'NotAuthorized'}
        if(-not (Complete-CafeHistoricalStarterSetupConsent $migrationModule $migration $historicalReview $Boot $context)){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'HistoricalMigrationReview' 'LegacyMigrationReviewUnavailable';return 'LegacyMigrationReviewUnavailable'}
        Close-CafeVerifiedHistoricalStarterReview $historicalReview;$historicalReview=$null
        if(-not $dormant){
            $phase='PrepareReleasedSeed'
            $prepared=& $stageModule {
                param($b,$v,$p,$g)
                Prepare-CafeGitHubStarterFirstEnrollment -VerifiedHomeBoot $b -Version $v -ReleaseDirectory $p -AlreadyApproved $g
            } $Boot $offer.Version $scratch $eligible
            if($prepared -isnot [pscustomobject] -or $prepared.Status -cne 'DormantSeedPreparedNotActivated'){return $prepared}
            if($prepared.Version -cne $offer.Version -or $prepared.SourceSha -cne $offer.SourceSha){return 'VerifiedReleaseUnavailable'}
        }
        $activity=Enter-CafeManagedActivityFence -Root $context.Root
        if($activity -isnot [IO.FileStream] -or -not (& $eligible)){return 'DeferredBusy'}
        if((& $migrationModule {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $migration) -cnotin @('NoLegacy','HistoricalRetiredReviewed')){Write-CafeHomeControllerMaintenanceDiagnostic $context $operation 'HistoricalMigrationReview' 'LegacyMigrationReviewUnavailable';return 'LegacyMigrationReviewUnavailable'}
        $exe=Join-Path $context.Root 'entry\CafeManagedUpdateHost.exe'
        $pairPath=Join-Path $remote 'Device.json'
        & $script:Core {param($a,$b) Assert-CafeManagedPath $a; Assert-CafeManagedPath $b} $exe $pairPath
        $held=[IO.FileStream]::new($exe,'Open','Read','Read')
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        if((& $script:Core {param($f) Get-CafeManagedSHA (Read-CafeManagedBytes $f 32MB)} $exe) -cne $record.controller){return 'NotAuthorized'}
        # The exact public coordinates were verified before consent. Recheck
        # retained protected bytes and all local fences here, without holding
        # the activity lock while making a GitHub request.
        $verify={
            param($v,$p,$s)
            & $proofModule {param($parent,$ver,$dir,$r,$source) Open-CafePreviouslyAcceptedStarterInputs $parent $ver $source $dir $r} $root $v $p $record $s
        }.GetNewClosure()
        $seed=& $stageModule {param($h,$r,$b,$f,$v,$e) Open-CafeStarterRetainedDormantAtRoot $h $r $b $f $v $e} $context.Root $remote $record $pair $verify $eligible
        if(-not (Test-CafeExactStarterOfferMatch $offer $seed)){return 'VerifiedReleaseUnavailable'}
        $core=$script:Core
        $legacyFence=Get-Command Test-CafeLegacyStarterBlocksNewSetup -CommandType Function -ErrorAction Stop
        $binding={
            if(-not (& $Boot.StillOwnsRoute) -or -not (& $stageModule {Test-CafeStarterSeedIdle}) -or
               (& $legacyFence $remote) -or
               (& $core {param($p) Test-CafeManagedExists $p} (Join-Path $remote 'UnpairPending'))){return}
            & $core {
                param($f,$tag)
                $f.Position=0
                $bytes=Read-CafeManagedExactStream $f ([int]$f.Length)
                $f.Position=0
                try{
                    if((Get-CafeManagedSHA $bytes) -cne $tag){return}
                    $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
                    Assert-CafeManagedJsonKeys $text @{origin=1;secret=1;launcher=1;allowed=1}
                    $p=ConvertFrom-Json -InputObject $text
                    if($p.origin -isnot [string] -or $p.origin -cnotmatch '\Ahttps://[a-z0-9-]+\.[a-z0-9-]+\.ts\.net(?::[1-9][0-9]{0,4})?\z' -or
                       $p.secret -isnot [string] -or $p.secret -cnotmatch '\A(?:[a-fA-F0-9]{2}){1,4096}\z'){return}
                    return @{Origin=$p.origin;ProtectedSecret=$p.secret}
                }finally{[Array]::Clear($bytes,0,$bytes.Length)}
            } $pair $seed.Receipt.pairTag
        }.GetNewClosure()
        $pairConfig=& $binding
        if(-not $pairConfig){return 'NotAuthorized'}
        $origin=$pairConfig.Origin
        $pairConfig=$null
        $currentPair={
            $now=& $binding
            return ($now -and $now.Origin -ceq $origin)
        }.GetNewClosure()
        $openPair={
            $now=& $binding
            if(-not $now -or $now.Origin -cne $origin){return}
            $secret=ConvertTo-SecureString -String $now.ProtectedSecret -ErrorAction Stop
            if($secret.Length -ne 43){$secret.Dispose();return}
            $secret.MakeReadOnly()
            return $secret
        }.GetNewClosure()
        $authority=@{Status='VerifiedLocalStarterEnrollmentAuthorized';Root=$root;Owner=$record.owner;Controller=$record.controller;
            PairTag=$seed.Receipt.pairTag;Origin=$origin;StartupEntryVerified=$true}
        $recoveryNext=if($ReviewedPilotTrial){' If it succeeds, request another separately approved review trial.'}else{' If it succeeds, choose Enable Home Starter again yourself.'}
        $retireUnused={
            $message='The private dashboard could not confirm setup. Retire only an unused Home Starter registration from an interrupted setup? This cannot change your Home Agent or pairing.'+$recoveryNext
            return ([Windows.Forms.MessageBox]::Show($Parent,$message,'Recover interrupted Home Starter setup','YesNo','Question','Button2') -eq [Windows.Forms.DialogResult]::Yes)
        }.GetNewClosure()
        $enrollmentTrace=@{}
        $activated=& $activation {
            param($a,$seed,$c,$verify,$open,$recover,$trace)
            Invoke-CafeManagedStarterLocalSetup $a $seed $c {$true} $verify $open $recover $trace
        } $authority $seed $held $currentPair $openPair $retireUnused $enrollmentTrace
        if($activated -cnotin @('RegisteredExact','AlreadyRegisteredExact')){
            Write-CafeStarterEnrollmentTrace $context $operation $enrollmentTrace
        }
        if($activated -cin @('RegisteredExact','AlreadyRegisteredExact')){
            $launch=Start-CafeCommittedGitHubStarter $record.owner $record.controller
            if($launch -cin @('LaunchRequested','AlreadyRunning')){return 'RegisteredStartRequested'}
            return 'RegisteredStartNotVerified'
        }
        return $activated
    }catch{Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext $operation $phase 'Unavailable' $_;return 'Unavailable'}
    finally{
        Close-CafeVerifiedHistoricalStarterReview $historicalReview
        if($seed){$seed.Dispose()}
        if($pair){$pair.Dispose()}
        if($held){$held.Dispose()}
        if($activity){$activity.Dispose()}
        if($scratch -and [IO.Directory]::Exists($scratch)){
            try{
                & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $scratch
                foreach($name in @('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl')){
                    $file=Join-Path $scratch $name
                    if([IO.File]::Exists($file)){
                        & $script:Core {param($p) Assert-CafeManagedPath $p} $file
                        [IO.File]::Delete($file)
                    }
                }
                [IO.Directory]::Delete($scratch,$false)
            }catch{} # Never remove unknown/surprising files or mask the setup result.
        }
    }
}

function New-CafeHomeStarterTrayLifecycle($Boot){
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not (& $Boot.StillOwnsRoute)){return}
        $managedHomeRoot=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        if(Test-CafeControllerV4Pending $managedHomeRoot){return 'RecoveryRequired'}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managedHomeRoot)) 'HomeRemote'
        $root=Join-Path $managedHomeRoot 'HomeStarter'
        $enrolled=Join-Path $root 'starter-enrollment.v1'
        if(-not (& $script:Core {param($p) Test-CafeManagedExists $p} $enrolled)){return}
        $identity=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterNative.psm1') -PassThru -DisableNameChecking
        $life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterQuitLifecycle.psm1') -PassThru -DisableNameChecking
        $heartbeat=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterHeartbeat.psm1') -PassThru -DisableNameChecking
        $id=& $identity {Get-CafeStarterCurrentIdentity}
        if($id.Owner -cne $Boot.Record.owner){return}
        $pairPath=Join-Path $remote 'Device.json'
        $pair=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 16KB)} $pairPath
        $context=@{Root=$root;Owner=$id.Owner;Controller=$Boot.Record.controller;PairTag=$pair;Session=[int]$id.Session;
            Logon=$id.Logon;Boot=(& $identity {param($i) Get-CafeStarterBootScope $i} $id)}
        $receiptBytes=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $enrolled
        $bound=('{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$context.Owner,$context.Controller,$context.PairTag)
        Add-Type -AssemblyName System.Security
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($receiptBytes,$script:Utf8.GetBytes('CafeGitHubStarterEnrollment-v1|'+$bound),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        try{
            $text=$script:Utf8.GetString($clear)
            $r=ConvertFrom-Json -InputObject $text
            $expected=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$context.Owner;controller=$context.Controller;pairTag=$context.PairTag;
                protocol='VerifiedHomeStarterHostV1';version=[string]$r.version;source=[string]$r.source;seedSha=[string]$r.seedSha}
            if((ConvertTo-Json -InputObject $expected -Compress) -cne $text -or $expected.seedSha -cnotmatch '\A[a-f0-9]{64}\z' -or
               $expected.source -cnotmatch '\A[a-f0-9]{40}\z'){return}
        }finally{[Array]::Clear($clear,0,$clear.Length)}
        $journal=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
        $entropy=$script:Utf8.GetBytes(('CafeGitHubStarterUpdate-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$context.Controller,$pair,$expected.seedSha))
        $state=@{Root=$root;File=(Join-Path $root 'starter-update-state.v1');Entropy=$entropy;BaseVersion=$expected.version;BaseSource=$expected.source}
        $selected=& $journal {param($c) Invoke-UpdateTransition $c Read '' '' ''} $state
        if($selected.Pending){return}
        $runtime=$script:GitHubRuntime
        $candidate=& $runtime {
            param($r,$v,$dir,$b,$s)
            Open-CafePreviouslyAcceptedStarterInputs $r $v $s $dir $b
        } $root $selected.Active (Join-Path $root ('slots\'+$selected.Active)) $Boot.Record $selected.Source
        if(-not $candidate -or $candidate.Version -cne $selected.Active -or $candidate.SourceSha -cne $selected.Source){return}
        $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} $candidate.Payload['CafeHomeStartBroker.exe']
        if($selected.Active -ceq $expected.version -and $digest -cne $expected.seedSha){return}
        $core=$script:Core
        $readBeat=& $heartbeat {Get-Command Read-CafeStarterHeartbeat}
        $change=& $life {Get-Command Invoke-CafeManagedStarterLifecycleTransition}
        $legacyFence=Get-Command Test-CafeLegacyStarterBlocksNewSetup -CommandType Function -ErrorAction Stop
        $runtimeActive={
            try{
                if(-not (& $Boot.StillOwnsRoute)){return $false}
                if(& $legacyFence $remote){return $false}
                foreach($stop in @((Join-Path $root 'StarterOff'),(Join-Path $remote 'UnpairPending'))){
                    if(& $core {param($p) Test-CafeManagedExists $p} $stop){return $false}
                }
                $s=& $journal {param($c) Invoke-UpdateTransition $c Read '' '' ''} $state
                if($s.Pending -or $s.Active -cne $selected.Active -or $s.Source -cne $selected.Source){return $false}
                $ok=& $core {
                    param($p,$r,$b,$tag)
                    return ((Get-CafeManagedSHA (Read-CafeManagedBytes $p 16KB)) -ceq $tag -and
                            (Get-CafeManagedSHA (Read-CafeManagedBytes $r 12KB)) -ceq (Get-CafeManagedSHA $b))
                } $pairPath $enrolled $receiptBytes $pair
                if(-not $ok){return $false}
                return [bool](& $readBeat $context $selected.Active $digest)
            }catch{return $false}
        }.GetNewClosure()
        $p=[Diagnostics.Process]::GetCurrentProcess()
        try{$processStarted=$p.StartTime.ToUniversalTime().Ticks}finally{$p.Dispose()}
        $start={& $change $context Running $PID $processStarted '' $runtimeActive}.GetNewClosure()
        $arm={
            param($ticket,$evidence)
            & $change $context ArmAfterDrainedQuit $PID $processStarted $ticket.epoch $runtimeActive {$evidence}
        }.GetNewClosure()
        return @{Start=$start;Arm=$arm;Check=$runtimeActive}
    }catch{return}
}


function Invoke-CafeManagedStarterRetirementSettings($Boot,$Parent,[ValidateSet('Off','Remove')][string]$Choice){
    # Fixed local Settings callback, never a phone action.
    $activity=$null;$fence=$null;$dispatch=$null;$pair=$null;$receipt=$null;$loop=$null;$controller=$null
    $quiescence=@{Lease=$null}
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not (& $Boot.StillOwnsRoute) -or
           ($Boot.PSObject.Properties['UpdateTrial'] -and $Boot.UpdateTrial) -or
           ($Boot.PSObject.Properties['ControllerReview'] -and $Boot.ControllerReview) -or
           $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
        if(-not (Test-CafeHomeHandoffOwner $Boot.Record.owner)){return 'NotAuthorized'}
        $managedHomePath=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        if(Test-CafeControllerV4Pending $managedHomePath){return 'RecoveryRequired'}
        $root=Join-Path $managedHomePath 'HomeStarter'
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managedHomePath)) 'HomeRemote'
        # A scoped-only receipt is not an active enrollment. Existing normal
        # retirement requires that active receipt and cannot safely archive it.
        # Report before acquiring or creating any component mutation fence.
        $partial=Get-CafeStarterPartialScopedClassification $root
        if($partial -cne 'NoPartialScopedMarker'){return $partial}
        $core=$script:Core;$runtime=$script:GitHubRuntime
        $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
        $taskAdapter=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterSignInTask.psm1') -PassThru -DisableNameChecking
        $deletion=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -PassThru -DisableNameChecking
        & $deletion {Initialize-CafeDesktopNativeApi}
        $activity=Enter-CafeManagedActivityFence -Root $managedHomePath
        if(-not $activity){return 'DeferredBusy'}
        $fencePath=Join-Path $root 'starter-update.lock'
        $pairPath=Join-Path $remote 'Device.json'
        $receiptPath=Join-Path $root 'starter-enrollment.v1'
        $controllerPath=Join-Path $managedHomePath 'entry\CafeManagedUpdateHost.exe'
        if(-not [IO.Directory]::Exists($root)){
            & $core {param($p) Assert-CafeManagedPath $p} $pairPath
            $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
            if(& $state {param($b,$p) Test-CafeCompletedStarterArchive $b $p} $Boot $pair){
                return 'LocalOffAlreadyRemovedRemoteConfirmed'
            }
            return 'NotAuthorized'
        }
        & $core {param($a,$b,$c,$d) Assert-CafeManagedPath $a -MayBeMissing;Assert-CafeManagedPath $b;Assert-CafeManagedPath $c;Assert-CafeManagedPath $d} $fencePath $pairPath $receiptPath $controllerPath
        $fence=[IO.FileStream]::new($fencePath,'OpenOrCreate','ReadWrite','None')
        $dispatch=Enter-CafeStarterDispatchFence $root
        if(-not $dispatch){return 'DeferredBusy'}
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $receipt=[IO.FileStream]::new($receiptPath,'Open','Read','Read')
        $controller=[IO.FileStream]::new($controllerPath,'Open','Read','Read')
        if(-not [CafeBootstrapIdentity]::SingleRegular($controller.SafeFileHandle) -or
           (& $state {param($c) Get-CafeStarterHeldSHA $c} $controller) -cne $Boot.Record.controller){return 'NotAuthorized'}
        # Use the same fixed task identity as registration, never a task name
        # supplied by Settings, the signed release or a remote request.
        $service=New-Object -ComObject Schedule.Service
        $service.Connect()
        $folder=$service.GetFolder('\')
        $readTask={
            try{$folder.GetTask('\CafeLauncherManagedHomeStarter')}
            catch [Runtime.InteropServices.COMException]{if(($_.Exception.HResult -band 65535) -eq 2){return};throw}
        }.GetNewClosure()
        $matchesTask={
            param($t)
            & $taskAdapter {param($x,$owner,$exe) Test-CafeStarterScheduledTask $x $owner $exe -AllowDisabled} $t $Boot.Record.owner $controllerPath
        }.GetNewClosure()
        $auth={
            try{
                return ((& $Boot.StillOwnsRoute) -and
                    [IO.File]::Exists((Join-Path $root 'StarterOff')) -and
                    -not [IO.File]::Exists((Join-Path $remote 'UnpairPending')))
            }catch{return $false}
        }.GetNewClosure()
        $disableTask={param($t) $t.Enabled=$false}
        $deleteTask={param($t) $folder.DeleteTask('CafeLauncherManagedHomeStarter',0)}.GetNewClosure()
        $taskRetire=& $taskAdapter {Get-Command Invoke-CafeStarterScheduledRetire}
        $confirm={
            param($c)
            $msg=if($c -ceq 'Remove'){'Remove the verified optional Home Starter from this PC? Phone Start Agent will be turned off first. Cafe, your current pairing, Home Agent and its normal Windows sign-in task are unchanged.'}
                 else{'Turn off the optional Home Starter? Phone Start Agent will no longer work. Cafe and its normal Windows sign-in remain unchanged.'}
            return ([Windows.Forms.MessageBox]::Show($Parent,$msg,'Home Starter Settings','YesNo','Question','Button2') -eq [Windows.Forms.DialogResult]::Yes)
        }.GetNewClosure()
        $quiesce={
            param($en,$selected)
            $disabled=& $taskRetire $auth $readTask $disableTask $deleteTask $matchesTask $false
            if($disabled -cnotin @('DisabledExact','AlreadyAbsent')){return $false}
            $wait=[Diagnostics.Stopwatch]::StartNew()
            while($wait.ElapsedMilliseconds -lt 12000 -and (& $auth)){
                $l=$null;$keep=$false
                try{
                    $p=Join-Path $root 'starter-loop.lock'
                    & $core {param($x) Assert-CafeManagedPath $x -MayBeMissing} $p
                    $l=[IO.FileStream]::new($p,'OpenOrCreate','ReadWrite','None')
                    if(-not [CafeBootstrapIdentity]::SingleRegular($l.SafeFileHandle)){return $false}
                    # Absence of the exclusive listener alone is insufficient:
                    # a native process could have started but not yet acquired it.
                    $processes=@([Diagnostics.Process]::GetProcessesByName('CafeHomeStartBroker'))
                    try{
                        if($processes.Count -eq 0){
                            $quiescence.Lease=$l;$keep=$true
                            return $true
                        }
                    }finally{foreach($process in $processes){$process.Dispose()}}
                }catch [IO.IOException]{}
                finally{if($l -and -not $keep){$l.Dispose()}}
                Start-Sleep -Milliseconds 250
            }
            return $false
        }.GetNewClosure()

        $serve=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterServeEnrollment.psm1') -PassThru -DisableNameChecking
        $acknowledgeScope={
            param($en,$sealed,$scopedRecord)
            $scopeHash=if($sealed){& $core {param($b) Get-CafeManagedSHA $b} $sealed}else{''}
            $enrollmentHash=& $state {param($f) Get-CafeStarterHeldSHA $f} $receipt
            $fresh={
                try{
                    return ((& $auth) -and (& $state {param($p) Get-CafeStarterHeldSHA $p} $pair) -ceq $en.Receipt.pairTag)
                }catch{return $false}
            }.GetNewClosure()
            $exchange={
                param($digest)
                $fullSecret=$null;$scopedSecret=$null
                try{
                    if(-not $scopedRecord -or -not (& $fresh)){return}
                    $binding=& $core {
                        param($f,$tag)
                        $f.Position=0
                        $bytes=Read-CafeManagedExactStream $f ([int]$f.Length)
                        $f.Position=0
                        try{
                            if((Get-CafeManagedSHA $bytes) -cne $tag){return}
                            $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
                            Assert-CafeManagedJsonKeys $text @{origin=1;secret=1;launcher=1;allowed=1}
                            $p=ConvertFrom-Json -InputObject $text
                            if($p.origin -isnot [string] -or $p.secret -isnot [string] -or $p.secret -cnotmatch '\A(?:[a-fA-F0-9]{2}){1,4096}\z'){return}
                            return @{Origin=$p.origin;ProtectedSecret=$p.secret}
                        }finally{[Array]::Clear($bytes,0,$bytes.Length)}
                    } $pair $en.Receipt.pairTag
                    if(-not $binding -or $binding.Origin -cne $scopedRecord.origin){return}
                    $fullSecret=ConvertTo-SecureString -String $binding.ProtectedSecret -ErrorAction Stop
                    if($fullSecret.Length -ne 43){return}
                    $fullSecret.MakeReadOnly()
                    $scopedSecret=[Security.SecureString]::new()
                    foreach($ch in $scopedRecord.token.ToCharArray()){$scopedSecret.AppendChar($ch)}
                    $scopedSecret.MakeReadOnly()
                    return (& $serve {
                        param($a,$p,$s,$d,$f) Request-CafeManagedStarterActiveRetirementByServe $a $p $s $d $f
                    } @{Owner=$en.Receipt.owner;Origin=$binding.Origin} $fullSecret $scopedSecret $digest $fresh)
                }finally{
                    if($fullSecret){$fullSecret.Dispose()}
                    if($scopedSecret){$scopedSecret.Dispose()}
                }
            }.GetNewClosure()
            return (& $state {param($e,$h,$s,$x) Resolve-CafeStarterRemoteRetirementReceipt $e $h $s $x} $en $enrollmentHash $scopeHash $exchange)
        }.GetNewClosure()
        $remove={
            param($en)
            if(-not $quiescence.Lease -or -not (& $auth)){return 'Incomplete'}
            # Authenticate the full fixed slot inventory before any executable
            # deletion. Accepted proof/ZIP/receipt are immutable retry evidence.
            $slots=Join-Path $root 'slots'
            $plan=New-Object 'System.Collections.Generic.List[object]'
            if([IO.Directory]::Exists($slots)){
                & $core {param($x) Assert-CafeManagedPath $x -Directory} $slots
                $dirs=@([IO.Directory]::EnumerateFileSystemEntries($slots)|Select-Object -First 65)
                if($dirs.Count -gt 64){return 'Incomplete'}
                $known=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','starter-accepted.v1','CafeHomeStartBroker.exe')
                foreach($dir in $dirs){
                    & $core {param($x) Assert-CafeManagedPath $x -Directory} $dir
                    $v=[IO.Path]::GetFileName($dir)
                    $null=& $core {param($x) Get-CafeManagedVersion $x} $v
                    $names=@([IO.Directory]::EnumerateFileSystemEntries($dir)|Select-Object -First 6 | ForEach-Object {[IO.Path]::GetFileName($_)})
                    if($names.Count -notin @(4,5) -or @($names|Where-Object {$_ -cnotin $known}).Count){return 'Incomplete'}
                    foreach($name in $known[0..3]){if($name -cnotin $names){return 'Incomplete'}}
                    $proof=& $runtime {
                        param($r,$d,$version,$record)
                        $bytes=& $script:CoreModule {param($x) ,(Read-CafeManagedBytes $x 12KB)} (Join-Path $d 'starter-accepted.v1')
                        $clear=[Security.Cryptography.ProtectedData]::Unprotect($bytes,(Get-CafeStarterAcceptedEntropy $r $record $version),[Security.Cryptography.DataProtectionScope]::CurrentUser)
                        try{$source=([Text.UTF8Encoding]::new($false,$true).GetString($clear)|ConvertFrom-Json).source}
                        finally{[Array]::Clear($clear,0,$clear.Length)}
                        Open-CafePreviouslyAcceptedStarterInputs $r $version $source $d $record
                    } $root $dir $v $Boot.Record
                    if(-not $proof -or $proof.Version -cne $v -or -not $proof.Payload['CafeHomeStartBroker.exe']){return 'Incomplete'}
                    if($known[4] -cin $names){
                        $exe=Join-Path $dir $known[4]
                        & $core {param($x) Assert-CafeManagedPath $x} $exe
                        $plan.Add(@{Path=$exe;Bytes=$proof.Payload['CafeHomeStartBroker.exe']})
                    }
                }
            }
            $retired=& $taskRetire $auth $readTask $disableTask $deleteTask $matchesTask $true
            if($retired -cnotin @('RemovedExact','AlreadyAbsent')){return 'Incomplete'}
            $removed=$retired -ceq 'RemovedExact'
            foreach($item in $plan){
                if(-not (& $auth) -or -not [CafeLauncher.ManagedHome.DesktopLinkFile]::DeleteExact($item.Path,$item.Bytes)){return 'Incomplete'}
                $removed=$true
            }
            # Never decrypt or delete current pairing. Retire only the separately
            # scoped Starter credential after verifying its bound envelope.
            $cred=Join-Path $root 'starter-scoped.v1'
            & $core {param($x) Assert-CafeManagedPath $x -MayBeMissing} $cred
            if([IO.File]::Exists($cred)){
                $sealed=& $core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $cred
                $entropy=[Text.UTF8Encoding]::new($false,$true).GetBytes(('CafeGitHubStarterScoped-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$en.Receipt.owner,$en.Receipt.controller,$en.Receipt.pairTag))
                $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
                try{
                    $raw=[Text.UTF8Encoding]::new($false,$true).GetString($clear)
                    $r=$raw|ConvertFrom-Json
                    $expected=[ordered]@{schema=1;scope='CafeGitHubHomeStarterScoped';owner=$en.Receipt.owner;controller=$en.Receipt.controller;pairTag=$en.Receipt.pairTag;origin=$r.origin;token=$r.token}
                    if((ConvertTo-Json -InputObject $expected -Compress) -cne $raw -or $r.token -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){return 'Incomplete'}
                }finally{[Array]::Clear($clear,0,$clear.Length)}
                if((& $acknowledgeScope $en $sealed $r) -cne 'Acknowledged'){return 'Incomplete'}
                $r=$null
                $raw=$null
                if(-not (& $auth) -or -not [CafeLauncher.ManagedHome.DesktopLinkFile]::DeleteExact($cred,$sealed)){return 'Incomplete'}
                $removed=$true
            }elseif((& $acknowledgeScope $en $null $null) -cne 'Acknowledged'){return 'Incomplete'}
            if($removed){return 'Removed'}
            return 'AlreadyRemoved'
        }.GetNewClosure()
        $result=& $state {param($b,$f,$p,$r,$c,$ask,$q,$clean) Invoke-CafeStarterRetirementReview $b $f $p $r $c $ask $q $clean} $Boot $fence $pair $receipt $Choice $confirm $quiesce $remove
        if($Choice -cne 'Remove' -or $result -cnotin @('LocalOffRemovedRemoteUnconfirmed','LocalOffAlreadyRemovedRemoteUnconfirmed')){return $result}
        $en=& $state {param($b,$f,$p,$r) Open-CafeStarterUpdateEnrollment $b $f $p $r -ForRetirement} $Boot $fence $pair $receipt
        if(-not $en){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'}
        $releaseHandles={
            if($quiescence.Lease){$quiescence.Lease.Dispose();$quiescence.Lease=$null}
            $receipt.Dispose()
            $dispatch.Dispose()
            $fence.Dispose()
            return $true
        }.GetNewClosure()
        $noReceiver={
            try{
                if(-not (& $auth) -or (& $readTask)){return $false}
                $procs=@([Diagnostics.Process]::GetProcessesByName('CafeHomeStartBroker'))
                try{return ($procs.Count -eq 0)}finally{foreach($p in $procs){$p.Dispose()}}
            }catch{return $false}
        }.GetNewClosure()
        if((& $state {param($b,$p,$e,$release,$q) Complete-CafeStarterRetirementArchive $b $p $e $release $q} $Boot $pair $en $releaseHandles $noReceiver) -cne 'Archived'){
            return 'LocalOffRemovalIncompleteRemoteUnconfirmed'
        }
        return 'LocalOffRemovedRemoteConfirmed'
    }catch{return 'NotAuthorized'}
    finally{
        if($quiescence.Lease){$quiescence.Lease.Dispose()}
        foreach($h in @($controller,$receipt,$pair,$dispatch,$fence,$activity)){if($h){$h.Dispose()}}
    }
}

# Local controller supplier consumes only a held result from the existing
# idle worker. The tray invokes Prepare under its two actual idle fences.
function New-CafeControllerIdleMaintenanceSupplier($Boot,$Monitor){
    $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
    $ctx=@{Root=$root}
    $provision=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerHelperProvision.psm1') -PassThru -DisableNameChecking
    $planner=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoUpdatePlan.psm1') -PassThru -DisableNameChecking
    $witness=Import-Module (Join-Path $PSScriptRoot 'native/CafeHomeControllerMaintenanceWitness.psm1') -PassThru -DisableNameChecking
    $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
    $policyGetter=Get-Command Get-CafeControllerIdleMonitorPolicy -CommandType Function
    $identityGetter=Get-Command Get-CafeGitHubHomeDesktopPair -CommandType Function
    $consent=Get-Command Test-CafeLocalControllerConsentReceipt -CommandType Function
    $startup=Get-Command Get-CafeHomeStartupPreferenceFromBoot -CommandType Function
    $starter=Get-Command Test-CafeControllerReplacementPreservesStarter -CommandType Function
    $center=Get-Command Test-CafeControllerAutoPreservesControlCenter -CommandType Function
    $game=Get-Command Test-CafeManagedCS2Idle -CommandType Function
    $routeGetter=Get-Command Read-CafeHomeSignInJournal -CommandType Function
    $journalContext=Get-Command Get-CafeHomeSignInJournalContext -CommandType Function
    $core=$script:Core
    $state=@{Callbacks=$null;Consumed=$false;Started=$null;Witness=$null;Plan=$null;Abandoned=$false}
    $getGate={
        param($pair,$route)
        try{
            if(-not (& $Boot.StillOwnsRoute) -or (& $startup $Boot Read) -cne 'Enabled' -or
               (& $identityGetter $ctx).PairTag -cne $pair -or -not (& $consent $ctx $Boot.Record.owner $pair) -or
               -not (& $starter $root $Boot.Record.owner) -or -not (& $center $root) -or -not (& $game)){return $false}
            $p=@{Owner=$Boot.Record.owner;Version=$Boot.Record.version;Controller=$Boot.Record.controller;Legacy=$Boot.Record.legacy}
            return ((& $routeGetter (& $journalContext) $p).after -ceq $route)
        }catch{return $false}
    }.GetNewClosure()
    $prepare={
        try{
            if($state.Callbacks){
                if($state.Started.Process.HasExited){
                    if(-not $state.Abandoned){
                        $state.Abandoned=$true
                        $null=& $provision {param($r,$l,$b,$a,$p,$g) Archive-CafeUnacknowledgedControllerIntent $r $l $b $a $p $g} $root $Boot.HandoffLock $Boot $state.Started $state.Plan $state.Callbacks.Gate
                    }
                    return
                }
                return (& $state.Callbacks.Route.Prepare)
            }
            if($state.Consumed){return}
            $offer=& $Monitor.ControllerOffer
            if($offer -and $offer.Status -ceq 'ControllerHelperMigrationVerified'){
                $state.Consumed=$true
                $pair=$offer.Current.Pair
                $p=@{Owner=$Boot.Record.owner;Version=$Boot.Record.version;Controller=$Boot.Record.controller;Legacy=$Boot.Record.legacy}
                $route=(& $routeGetter (& $journalContext) $p).after
                $gate={return (& $getGate $pair $route)}.GetNewClosure()
                if((& $gate) -and ([DateTime]::UtcNow.Ticks-$offer.Review.VerifiedUtc) -le [TimeSpan]::FromMinutes(5).Ticks){
                    $null=& $provision {param($r,$l,$b,$v,$g) Complete-CafeConfirmedControllerHelperBinding $r $l $b $v $g} $root $Boot.HandoffLock $Boot $offer.Review $gate
                }
                return
            }
            if(-not $offer -or $offer.Status -cne 'ControllerCandidateProofVerifiedNotActivated' -or
               $offer.Review.Status -cne 'ControllerMaintenanceInputsVerifiedHeldNotActivated' -or
               ([DateTime]::UtcNow.Ticks-$offer.Review.VerifiedUtc) -gt [TimeSpan]::FromMinutes(5).Ticks){return}
            $state.Consumed=$true
            $policy=& $policyGetter $Boot
            if(-not $policy -or $policy.Current.Digest -cne $offer.Current.Digest -or $policy.Current.High -cne $offer.Current.High -or
               $policy.Current.Pair -cne $offer.Current.Pair -or $policy.Current.HelperDigest -cne $offer.Current.HelperDigest){return}
            $review=$offer.Review
            if(@($review.Handles).Count -ne 10 -or @($review.Handles|Where-Object {-not $_.CanRead -or $_.CanWrite}).Count){return}
            $p=@{Owner=$Boot.Record.owner;Version=$Boot.Record.version;Controller=$Boot.Record.controller;Legacy=$Boot.Record.legacy}
            $route=(& $routeGetter (& $journalContext) $p).after
            $pair=$policy.Current.Pair
            $gate={return (& $getGate $pair $route)}.GetNewClosure()
            if(-not (& $gate)){return}
            $self=[Diagnostics.Process]::GetCurrentProcess()
            $parent=$null
            try{
                $childRow=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop
                $parent=Get-Process -Id ([int]$childRow.ParentProcessId) -ErrorAction Stop
                $pw=& $witness {param($r,$o,$s,$c,$ct,$w,$wt,$h) Open-CafeControllerMaintenanceProcessPair $r $o $s $c $ct $w $wt $h} $root $Boot.Record.owner $self.SessionId $parent.Id $parent.StartTime.ToUniversalTime().Ticks $self.Id $self.StartTime.ToUniversalTime().Ticks $Boot.Record.controller
            }finally{if($parent){$parent.Dispose()};$self.Dispose()}
            if(-not $pw){return}
            $state.Witness=$pw
            if((& $sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return}
            $snapshot=@{Mode='HomePC';Owner=$Boot.Record.owner;Pair=$pair;SessionId=[int]$pw.Session;ControllerSha=$Boot.Record.controller;
                RouteDigest=(& $core {param($v) Get-CafeManagedSHA ([Text.Encoding]::UTF8.GetBytes($v))} $route);
                SelectionDigest=(& $core {param($r) Get-CafeManagedSHA (Read-CafeManagedBytes (Join-Path $r 'github-home-update-state.v1') 64KB)} $root)}
            foreach($g in @('OwnerAndPairVerified','StandingConsentVerified','RouteVerified','SingleInteractiveSession','AgentReady','JobIdle',
                'DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending')){$snapshot[$g]=$true}
            $choice=$policy.Current
            $choice|Add-Member NoteProperty Authenticated $true
            if($review.Auto49CapabilityVerified -isnot [bool] -or -not $review.Auto49CapabilityVerified){return}
            $proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;Auto49CapabilityVerified=$true;Version=$review.Version;SourceSha=$review.SourceSha;
                ControllerSha256=$review.ControllerSha;ControllerProofSha256=$review.ControllerProofSha256;HelperSha256=$review.HelperSha;HelperProofSha256=$review.HelperProofSha256}
            $plan=& $planner {param($s,$c,$o,$p) New-CafeHomeControllerAutoPlan $s $c $o $p ([DateTime]::UtcNow.Ticks)} $snapshot $choice $offer.Offer $proof
            if($plan.Status -cne 'LocalHandoffPlanOnly'){return}
            $plan['CandidateAssets']=$offer.Offer.Assets
            $verified=@{Status='CurrentControllerHelperProofVerifiedHeld';Owner=$choice.Owner;Pair=$pair;Version=$choice.Version;SourceSha=$choice.SourceSha;
                ControllerSha256=$choice.Digest;HelperDigest=$choice.HelperDigest;HelperProofDigest=$choice.HelperProofDigest}
            $launch=& $provision {param($r,$l,$b,$v,$w,$p,$g) Start-CafeCurrentControllerMaintenanceHelper $r $l $b $v $w $p $g} $root $Boot.HandoffLock $Boot $verified $pw $plan $gate
            if($launch -is [string] -or -not $launch -or $launch.Status -cne 'HelperLaunchRequestedNotAcknowledged'){return}
            $state.Started=$launch;$state.Plan=$plan
            $state.Callbacks=& $provision {param($r,$b,$c,$l,$w,$g) New-CafeControllerMaintenanceTrayCallbacks $r $b $c $l $w $g} $root $Boot $plan $launch $pw $gate
        }catch{return}
    }.GetNewClosure()
    $commit={param($id,$evidence) if(-not $state.Callbacks){return $false};return (& $state.Callbacks.Route.Commit $id $evidence)}.GetNewClosure()
    $complete={
        param($result)
        try{
            if($state.Callbacks -and $result -ceq 'VerifiedTrayControllerMaintenanceAcknowledged'){
                return (& $provision {param($cb,$r) Complete-CafeControllerMaintenanceTrayExit $cb $r} $state.Callbacks $result)
            }
            return 'MaintenanceExitNotAcknowledged'
        }catch{return 'MaintenanceExitNotAcknowledged'}
    }.GetNewClosure()
    $close={
        if($state.Started){$state.Started.Process.Dispose()}
        if($state.Witness){$state.Witness.Dispose()}
    }.GetNewClosure()
    return @{Route=@{Prepare=$prepare;Commit=$commit};Complete=$complete;Close=$close}
}

function New-CafeHomeTraySettingsHandoff($Boot){
    try{
        $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        $pair=Get-CafeControllerPairDigest @{Root=$root}
        $p=[Diagnostics.Process]::GetCurrentProcess()
        try{$identity=New-CafeSettingsHandoffIdentity $Boot.Record.owner $Boot.Record.controller $pair $Boot.Slot.Version $Boot.Slot.SourceSha $p.SessionId $PID $p.StartTime.ToUniversalTime().Ticks}finally{$p.Dispose()}
        $open=Get-Command Open-CafeSettingsHandoffListener -CommandType Function
        $poll=Get-Command Poll-CafeSettingsHandoffListener -CommandType Function
        $close=Get-Command Close-CafeSettingsHandoffListener -CommandType Function
        $pairRead=Get-Command Get-CafeControllerPairDigest -CommandType Function
        $state=@{Listener=(& $open $identity);Closed=$false}
        return @{
            Poll={param($eligible)
                if($state.Closed){return 'Unavailable'}
                if(-not $state.Listener -or -not $state.Listener.Pipe){$state.Listener=& $open $identity}
                if(-not $state.Listener){return 'Unavailable'}
                $check={param($phase)
                    try{$owns=& $Boot.StillOwnsRoute;if($owns -isnot [bool] -or -not $owns -or (& $pairRead @{Root=$root}) -cne $pair){return $false};$ok=& $eligible $phase;return ($ok -is [bool] -and $ok)}catch{return $false}
                }.GetNewClosure()
                return (& $poll $state.Listener $check)
            }.GetNewClosure()
            Close={ $state.Closed=$true;if($state.Listener){& $close $state.Listener} }.GetNewClosure()
        }
    }catch{return}
}
function Get-CafeHomeDesktopSettingsHandoff($Context,$Record,$Pair,$Slot){
    try{
        $area=[IO.Path]::GetDirectoryName($Context.Root)
        $statusPath=Join-Path $area 'HomeRemote\AgentStatus.json'
        $row=& $script:Core {param($p) [Text.UTF8Encoding]::new($false,$true).GetString((Read-CafeManagedBytes $p 4096))|ConvertFrom-Json} $statusPath
        $now=[DateTime]::UtcNow.Ticks
        if($row.version -ne 1 -or $row.updated -isnot [long] -or $row.updated -gt $now -or $now-$row.updated -gt [TimeSpan]::FromSeconds(10).Ticks -or
           $row.pid -isnot [int] -or $row.pid -le 0 -or $row.started -isnot [long]){return}
        $tray=Read-CafeVerifiedGitHubHomeTray $Slot ([IO.Path]::GetDirectoryName($Slot.AgentPath))
        if($tray -is [string] -or $tray.Status -cne 'VerifiedPersistentTray' -or -not $tray.SupportsSettingsHandoff -or $row.packageBuild -cne $tray.AgentSha256.Substring(0,12)){return}
        $p=[Diagnostics.Process]::GetProcessById($row.pid);$self=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if($p.HasExited -or $p.ProcessName -ine 'powershell' -or $p.SessionId -ne $self.SessionId -or $p.StartTime.ToUniversalTime().Ticks -ne $row.started){return}
            return New-CafeSettingsHandoffIdentity $Record.owner $Record.controller $Pair.PairTag $Slot.Version $Slot.SourceSha $self.SessionId $p.Id $row.started
        }finally{$p.Dispose();$self.Dispose()}
    }catch{return}
}

function Invoke-CafeGitHubHomeTrayFromVerifiedBoot($Boot) {
    if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not $Boot.Slot){return 'RuntimeNotVerified'}
    $slot=$Boot.Slot
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){return 'RuntimeNotVerified'}
    $expected=Join-Path $local ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$slot.Version)
    $entry=Read-CafeVerifiedGitHubHomeTray $slot $expected
    if($entry -is [string]){return $entry}
    if(-not $entry -or $entry.Status -cne 'VerifiedPersistentTray'){return 'RuntimeNotVerified'}
    # Synchronous invocation inside the verified native controller's own
    # STA PowerShell child: retain the proof/launcher handles until Quit,
    # and do not fall back to a legacy launcher or override execution policy.
    $monitor=$null;$supplier=$null;$settingsHandoff=$null
    $diagnosticContext=@{Root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)}
    $trayPhase='IdleMonitor'
    try{
        if($entry.PSObject.Properties['SupportsIdleUpdate'] -and $entry.SupportsIdleUpdate -and
           $Boot.PSObject.Properties['UpdateState'] -and $Boot.UpdateState){
            $monitor=New-CafeGitHubHomeIdleMonitor $Boot
            $Boot.IdleUpdatePoll=$monitor.Poll
            try{
                if($entry.PSObject.Properties['SupportsControllerMaintenance'] -and $entry.SupportsControllerMaintenance -and -not $Boot.ControllerReview -and -not $Boot.UpdateTrial -and
                   (& $script:Core {param($r) Test-CafeManagedExists (Join-Path $r 'github-home-controller-helper-binding.v1')} $diagnosticContext.Root)){
                    $supplier=New-CafeControllerIdleMaintenanceSupplier $Boot $monitor
                    $Boot|Add-Member NoteProperty ControllerMaintenance $supplier.Route -Force
                }
            }catch{$supplier=$null}
            if($Boot.PSObject.Properties['RemoteCenter']){$Boot.RemoteCenter.Check=$monitor.Poll}
        }
        # The optional component uses its distinct proof and journal. Its failure
        # does not prevent normal Home Agent startup or reuse legacy enrollment.
        # A completed opt-in Home enrollment provisions the stable Desktop link once.
        # Never create it during a pending runtime/controller review or after removal.
        $trayPhase='DesktopShortcut'
        if($Boot.PSObject.Properties['Record'] -and (-not $Boot.PSObject.Properties['ControllerReview'] -or -not $Boot.ControllerReview) -and (-not $Boot.PSObject.Properties['UpdateTrial'] -or -not $Boot.UpdateTrial)){
            $null=Install-CafeCommittedGitHubHomeDesktopShortcut -PairedUserSid $Boot.Record.owner -AuthenticatedControllerSha256 $Boot.Record.controller -ExplicitConsent -Confirm:$false
        }
        $trayPhase='StarterMaintenance'
        $null=Invoke-CafeCommittedStarterMaintenance $Boot
        $trayPhase='StarterBindings'
        $setup=$ExecutionContext.InvokeCommand.GetCommand('Invoke-CafeManagedStarterFirstUseSettings',[Management.Automation.CommandTypes]::Function)
        $settingsEntry={param($parent) & $setup $Boot $parent}.GetNewClosure()
        if($Boot.PSObject.Properties['StarterSetup']){$Boot.StarterSetup=$settingsEntry}
        else{$Boot|Add-Member NoteProperty StarterSetup $settingsEntry}
        $pilotEntry={param($parent,$coordinates,$directory) & $setup $Boot $parent -PreparePilot -ReviewedCoordinates $coordinates -ReviewedDirectory $directory}.GetNewClosure()
        if($Boot.PSObject.Properties['StarterReviewPrepare']){$Boot.StarterReviewPrepare=$pilotEntry}
        else{$Boot|Add-Member NoteProperty StarterReviewPrepare $pilotEntry}
        # Private reviewed harness only; no production Settings button or remote action.
        $reviewTrialEntry={param($parent,$coordinates) & $setup $Boot $parent -ReviewedPilotTrial -ReviewedCoordinates $coordinates}.GetNewClosure()
        if($Boot.PSObject.Properties['StarterReviewedPilotTrial']){$Boot.StarterReviewedPilotTrial=$reviewTrialEntry}
        else{$Boot|Add-Member NoteProperty StarterReviewedPilotTrial $reviewTrialEntry}
        $retire=$ExecutionContext.InvokeCommand.GetCommand('Invoke-CafeManagedStarterRetirementSettings',[Management.Automation.CommandTypes]::Function)
        $retirementEntry={param($parent,$choice) & $retire $Boot $parent $choice}.GetNewClosure()
        if($Boot.PSObject.Properties['StarterRetirement']){$Boot.StarterRetirement=$retirementEntry}
        else{$Boot|Add-Member NoteProperty StarterRetirement $retirementEntry}
        if($Boot.PSObject.Properties['StarterLifecycle']){$Boot.StarterLifecycle=New-CafeHomeStarterTrayLifecycle $Boot}
        else{$Boot|Add-Member NoteProperty StarterLifecycle (New-CafeHomeStarterTrayLifecycle $Boot)}
        # Keep the paired health callback unchanged. Shortcut provisioning happens
        # on an ordinary verified boot or via the approved local create-only route.
        # The fixed private fragment is included only in the native verified
        # controller closure. No dashboard command or external callback is wired.
        $statusCommand=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeHomeHeldComponentStatus',[Management.Automation.CommandTypes]::Function)
        if($statusCommand){
            $statusEntry={ & $statusCommand $Boot }.GetNewClosure()
            if($Boot.PSObject.Properties['ComponentStatus']){$Boot.ComponentStatus=$statusEntry}
            else{$Boot|Add-Member NoteProperty ComponentStatus $statusEntry}
        }
        $trayPhase='Payload'
        Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn TrayStart VerifiedPersistentTray
        $settingsHandoff=if($entry.PSObject.Properties['SupportsSettingsHandoff'] -and $entry.SupportsSettingsHandoff){New-CafeHomeTraySettingsHandoff $Boot}
        if($settingsHandoff){$Boot|Add-Member NoteProperty SettingsHandoff $settingsHandoff -Force}
        $result=& $slot.AgentPath -Mode Agent -PackageHash $entry.AgentSha256 -VerifiedGitHubBoot $Boot
        if($supplier -and $result -ceq 'VerifiedTrayControllerMaintenanceAcknowledged'){
            if((& $supplier.Complete $result) -cne 'MaintenanceExitAcknowledged'){$result='VerifiedTrayControllerMaintenanceUnconfirmed'}
        }
        if($Boot.PSObject.Properties['ControllerReview'] -and $Boot.ControllerReview -and
           $Boot.UpdateTrial -and $Boot.UpdateTrial.MaintenanceDiagnostic){
            $code=$Boot.UpdateTrial.MaintenanceDiagnostic.Code
            if($code -cin @('CallbackNotInvoked','CallbackDispatched','CallbackEntered','TrialEvidenceMismatch',
                'FinalizationRejected','Confirmed','ConfirmationException','CallbackNonBoolean','CallbackInvocationException')){
                Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn MaintenanceOutcome $code
                $detail=$Boot.UpdateTrial.MaintenanceDiagnostic
                if($detail.Phase -cin @('NotStarted','TrialEvidence','InvokeFinalizer','Handoff','HandoffLost','Route','StartupRouteChanged','HandoffPending',
                    'ReadReview','ReviewReadBytes','ReviewDecrypt','ReviewParse','ReviewChanged','VerifyReviewFiles','ReviewedFilesOrPairChanged','ArchivePath','FinalRouteAndPair','FinalRouteOrPairChanged','ArchiveMove','ArchiveCommitted')){
                    Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn MaintenancePhase $detail.Phase
                }
                if($detail.ExceptionType -cmatch '\A[A-Za-z0-9_.-]{1,100}\z' -and $detail.ExceptionCategory -cmatch '\A[A-Za-z]{1,40}\z'){
                    Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn MaintenanceExceptionType $detail.ExceptionType
                    Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn MaintenanceExceptionCategory $detail.ExceptionCategory
                }
            }
        }
        if($Boot.PSObject.Properties['UpdateTrial'] -and $Boot.UpdateTrial -is [hashtable] -and $Boot.UpdateTrial.ContainsKey('MaintenanceDiagnostic') -and $Boot.UpdateTrial.MaintenanceDiagnostic -and
           $Boot.UpdateTrial.MaintenanceDiagnostic.ContainsKey('AutoSelection')){
            $autoOutcome=$Boot.UpdateTrial.MaintenanceDiagnostic.AutoSelection
            if($autoOutcome -cin @('AutoConfirmationCommitted','AutoRestorationCommitted','AutoDeferralCommitted','AutoDeferralHealthRecoveryRequired','AutoConfirmationRecoveryRequired',
                'AutoConfirmationLockLost','AutoConfirmationReviewMismatch','AutoConfirmationArchiveMismatch','AutoConfirmationClaimMismatch',
                'AutoConfirmationStageMismatch','AutoConfirmationSelectionMismatch','AutoConfirmationFinalGateRejected')){
                Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn AutoSelection $autoOutcome
            }
        }
        if($result -is [string]){
            Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn TrayReturn $result
        }else{Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn TrayReturn UnexpectedResult}
        return $result
    }catch{
        # Phase names are fixed source literals; no user path or raw error.
        $phaseFunction=@{IdleMonitor='New-CafeGitHubHomeIdleMonitor';DesktopShortcut='Install-CafeCommittedGitHubHomeDesktopShortcut';
            StarterMaintenance='Invoke-CafeCommittedStarterMaintenance';StarterBindings='New-CafeHomeStarterTrayLifecycle';
            Payload='Invoke-CafeGitHubHomeTrayFromVerifiedBoot'}[$trayPhase]
        Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeSignIn ('Tray'+$trayPhase) TrayFailed $_ $phaseFunction
        throw
    }
    finally{
        try{if($settingsHandoff){& $settingsHandoff.Close}}
        finally{
            try{if($supplier){& $supplier.Close}}finally{
                if($Boot.PSObject.Properties['RemoteCenter']){$Boot.RemoteCenter.Check=$null}
                if($monitor){$Boot.IdleUpdatePoll=$null;& $monitor.Close}
            }
        }
    }
}

function Test-CafeGitHubHomeDesktopFree([string]$Root,$AssertCommand=$null) {
    $held=$null
    try{
        $path=Join-Path $Root 'desktop-session.lock'
        if($AssertCommand){& $AssertCommand $path -MayBeMissing}
        else{& $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path}
        $held=[IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
        foreach($guard in @('desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            try{$null=[IO.File]::GetAttributes((Join-Path $Root $guard));return $false}
            catch [IO.FileNotFoundException]{}
        }
        return $true
    }catch{return $false}
    finally{if($held){$held.Dispose()}}
}

function Get-CafeGitHubHomeDesktopPair($Context){
    $area=[IO.Path]::GetDirectoryName($Context.Root)
    $digest=Get-CafeControllerPairDigest $Context
    $settings=Join-Path $area 'DeviceSettings.json'
    $pairPath=Join-Path $area 'HomeRemote\Device.json'
    $mode=& $script:Core {param($p) [Text.Encoding]::UTF8.GetString((Read-CafeManagedBytes $p 1MB))|ConvertFrom-Json} $settings
    if($mode.Environment -cne 'HomePC'){throw 'Home Mode is not enabled.'}
    $pair=& $script:Core {param($p) [Text.Encoding]::UTF8.GetString((Read-CafeManagedBytes $p 64KB))|ConvertFrom-Json} $pairPath
    if([string]$pair.origin -cnotmatch '^https://[a-z0-9][a-z0-9.-]*\.ts\.net(?::[1-9][0-9]{0,4})?$'){throw 'Invalid private Home origin.'}; $origin=[uri]$pair.origin
    if(-not $origin.IsAbsoluteUri -or $origin.Scheme -cne 'https' -or $origin.UserInfo -or
       $origin.Query -or $origin.Fragment -or $origin.AbsolutePath -cne '/' -or
       $digest -cne (Get-CafeControllerPairDigest $Context)){throw 'Invalid or changed Home pairing.'}
    return @{PairTag=$digest;Origin=[string]$pair.origin}
}

function Read-CafeGitHubHomeDesktopPayload($Slot){
    if($Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Slot.Family -cne 'Home' -or
       $Slot.LauncherSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Home slot not verified.'}
    $handles=@($Slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $Slot.LauncherPath})
    if($handles.Count -ne 1 -or $handles[0].Length -lt 1 -or $handles[0].Length -gt 4MB){throw 'Launcher not held.'}
    $stream=$handles[0];$stream.Position=0
    $bytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $stream
    if((& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $Slot.LauncherSha256){throw 'Launcher digest changed.'}
    $lines=$script:Utf8.GetString($bytes) -split '\r\n'
    $i=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
    if($i -lt 1 -or $i -ge 32 -or $i -ge $lines.Length-1 -or '# CAFE_MANAGED_LAUNCH_V1' -cnotin $lines[0..([Math]::Min(31,$lines.Length-1))]){throw 'Unsupported managed launcher payload.'}
    # Return the identical authenticated payload text. The dedicated STA
    # PowerShell.AddScript parses it before executing; pre-parsing here and
    # stringifying the ScriptBlock caused a second full parse on every launch.
    return ($lines[($i+1)..($lines.Length-1)] -join [Environment]::NewLine)
}

function Invoke-CafeVerifiedDesktopRunspace([string]$Payload,[IO.FileStream]$Launcher,[string]$Path,[IO.FileStream]$Desktop,[string]$Lock,$Pair,$StartupTiming=$null,$TimingContext=$null,$UpdateName=$null,$UpdateOwner=$null,$MigrationControllerDigest=$null,$SettingsHandoff=$null){
    # The native desktop controller is a separate process. Run the exact
    # held payload in a dedicated STA runspace, with a top-level scope like
    # the original BAT. WinForms event closures must not inherit the private
    # controller module scope (which hides launcher functions).
    if(-not $Payload -or -not $Launcher.CanRead -or $Launcher.CanWrite -or
       $Launcher.Name -ine $Path -or -not $Desktop.CanWrite -or $Desktop.Name -ine $Lock){throw 'Verified desktop lease unavailable.'}
    $previousScript=$env:CAFE_SCRIPT
    $previousManaged=$env:CAFE_MANAGED_LAUNCH
    $runspace=$null
    $power=$null
    try{
        $env:CAFE_SCRIPT=$Path
        $env:CAFE_MANAGED_LAUNCH='1'
        $runspace=[RunspaceFactory]::CreateRunspace()
        $runspace.ApartmentState=[Threading.ApartmentState]::STA
        $runspace.ThreadOptions=[Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
        $runspace.Open()
        $runspace.SessionStateProxy.SetVariable('CafeVerifiedDesktopContext',@{Launcher=$Launcher;Path=$Path;Lease=$Desktop;Lock=$Lock;Pair=$Pair;UpdateName=$UpdateName;UpdateOwner=$UpdateOwner;MigrationControllerDigest=$MigrationControllerDigest;SettingsHandoff=$SettingsHandoff})
        $power=[PowerShell]::Create()
        $power.Runspace=$runspace
        $setup=@'
function Test-CafeGitHubHomeSettingsLaunch {
    $c=$global:CafeVerifiedDesktopContext
    return ($c.Launcher -is [IO.FileStream] -and $c.Launcher.CanRead -and -not $c.Launcher.CanWrite -and
        $c.Launcher.Name -ieq $c.Path -and $c.Lease.CanWrite -and $c.Lease.Name -ieq $c.Lock -and
        $env:CAFE_SCRIPT -ieq $c.Path -and $env:CAFE_MANAGED_LAUNCH -ceq '1' -and
        [Environment]::UserInteractive -and [Threading.Thread]::CurrentThread.ApartmentState -eq 'STA')
}
function Get-CafeGitHubHomeSettingsPair {
    if(Test-CafeGitHubHomeSettingsLaunch){return $global:CafeVerifiedDesktopContext.Pair}
}
function Open-CafeGitHubHomeStarterMigrationController {
    # A lazy read at explicit local maintenance, not another startup hash.
    # The current Desktop context already owns the verified launcher and
    # desktop lease. Never source the controller identity from environment,
    # task arguments, the pair record, or the historical helper.
    $owner=$null;$handle=$null;$keep=$false
    try{
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return}
        $c=$global:CafeVerifiedDesktopContext
        if($c.MigrationControllerDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $c.UpdateOwner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $c.Pair -isnot [hashtable] -or $c.Pair.PairTag -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent()
        if($owner.User.Value -cne $c.UpdateOwner){return}
        $root=[IO.Path]::GetDirectoryName($c.Lock)
        if([IO.Path]::GetFileName($root) -cne 'Managed' -or $c.Lease.Name -ine (Join-Path $root 'desktop-session.lock')){return}
        $path=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
        for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $attr=[IO.File]::GetAttributes($p)
            if(($attr -band [IO.FileAttributes]::ReparsePoint) -or ([bool]($attr -band [IO.FileAttributes]::Directory) -ne ($p -ine $path))){return}
        }
        $handle=[IO.FileStream]::new($path,'Open','Read','Read')
        if($handle.Length -lt 1 -or $handle.Length -gt 32MB){return}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($handle)).Replace('-','').ToLowerInvariant()}finally{$handle.Position=0;$sha.Dispose()}
        if($actual -cne $c.MigrationControllerDigest -or -not (Test-CafeGitHubHomeSettingsLaunch)){return}
        $keep=$true
        return @{Controller=$actual;Owner=$c.UpdateOwner;PairTag=$c.Pair.PairTag;Root=$root;Held=$handle}
    }catch{return}
    finally{if($handle -and -not $keep){$handle.Dispose()};if($owner){$owner.Dispose()}}
}
function Request-CafeGitHubHomeTraySettings {
    if(-not (Test-CafeGitHubHomeSettingsLaunch)){return 'Unavailable'}
    $c=$global:CafeVerifiedDesktopContext
    if(-not $c.SettingsHandoff){return 'Unavailable'}
    return Request-CafeSettingsHandoff $c.SettingsHandoff { Test-CafeGitHubHomeSettingsLaunch }
}
function Request-CafeGitHubHomeUpdateNow {
    try{
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return $false}
        $c=$global:CafeVerifiedDesktopContext
        $signal=Open-CafeGitHubHomeManualUpdateSignal $c.UpdateName $c.UpdateOwner
        if($signal -isnot [Threading.EventWaitHandle]){return $false}
        try{return $signal.Set()}finally{$signal.Dispose()}
    }catch{return $false}
}
'@
        # Use the controller's exact local ACL-checking function, never a
        # callback from remote data or the caller's environment.
        $open=Get-Command Open-CafeGitHubHomeManualUpdateSignal -CommandType Function -ErrorAction Stop
        $setup+=([Environment]::NewLine+'function Open-CafeGitHubHomeManualUpdateSignal {'+$open.Definition+'}')
        foreach($n in @('Initialize-CafeSettingsPipeNative','Test-CafeSettingsPipeOwner','Test-CafeSettingsPipePeer','Test-CafeSettingsPipeAcl','Read-CafeSettingsPipeByte','Request-CafeSettingsHandoff')){
            $fn=Get-Command $n -CommandType Function -ErrorAction Stop
            $setup+=([Environment]::NewLine+'function '+$n+' {'+$fn.Definition+'}')
        }
        $null=$power.AddScript($setup,$false)
        $null=$power.Invoke()
        if($power.HadErrors -or $power.Streams.Error.Count -gt 0 -or $power.InvocationStateInfo.State -ne [Management.Automation.PSInvocationState]::Completed){throw 'Verified settings bridge initialization failed.'}
        $power.Commands.Clear()
        $null=$power.AddScript($Payload,$false)
        if($StartupTiming){
            Add-CafeHomeDesktopStartupStage $StartupTiming 'RunspaceSetup'
            Write-CafeHomeDesktopStartupTiming $TimingContext $StartupTiming 'PayloadDispatch'
        }
        # A handled/suppressed PowerShell error can set HadErrors without
        # emitting any ErrorRecord. Never index an empty error stream.
        $priorTimingType='CafeTimingTrace' -as [type]
        $null=$power.Invoke()
        if($power.Streams.Error.Count -gt 0){throw $power.Streams.Error[0]}
        if($power.InvocationStateInfo.State -ne [Management.Automation.PSInvocationState]::Completed){
            if($power.InvocationStateInfo.Reason){throw $power.InvocationStateInfo.Reason}
            throw 'Verified desktop pipeline did not complete.'
        }
        if($power.HadErrors){
            # This exception-to-success path is restricted to a real fresh
            # dashboard that reached its own Shown/first-paint milestone in
            # this controller process. A stale type, missing form, or an
            # early return cannot excuse missing error details.
            $timingType='CafeTimingTrace' -as [type]
            $window=$runspace.SessionStateProxy.GetVariable('form')
            $ready=if($timingType -and -not $priorTimingType){$timingType.GetProperty('DashboardReadyMs').GetValue($null,$null)}else{$null}
            if($window -isnot [Windows.Forms.Form] -or $null -eq $ready -or $ready -lt 0){
                throw 'Verified desktop reported handled errors without a fresh window-entry witness.'
            }
        }
        return 'Closed'
    }finally{
        if($power){$power.Dispose()}
        if($runspace){$runspace.Dispose()}
        $env:CAFE_SCRIPT=$previousScript
        $env:CAFE_MANAGED_LAUNCH=$previousManaged
    }
}

function Enter-CafeDesktopActivityFence([string]$Root,[ValidateRange(0,3000)][int]$WaitMilliseconds=2500) {
    # A tray poll may hold the same activity lock for a short interval.
    # This is a bounded wait for permission to begin, not a job retry or
    # a bypass. Every durable route/pair/CS2 check still runs after entry.
    $clock=[Diagnostics.Stopwatch]::StartNew()
    do{
        if(-not (Test-CafeManagedCS2Idle)){return}
        $fence=Enter-CafeManagedActivityFence -Root $Root
        if($fence){return $fence}
        $left=$WaitMilliseconds-$clock.ElapsedMilliseconds
        if($left -le 0){return}
        Start-Sleep -Milliseconds ([int][Math]::Min(125,$left))
    }while($clock.ElapsedMilliseconds -lt $WaitMilliseconds)
}

function New-CafeHomeDesktopStartupTiming([long]$BootstrapMilliseconds,[string]$NativeTimings) {
    $values=[ordered]@{}
    if($NativeTimings -cmatch '\A([0-9]{1,5}),([0-9]{1,5}),([0-9]{1,5})\z'){
        $native=@([int]$Matches[1],[int]$Matches[2],[int]$Matches[3])
        if(@($native|Where-Object {$_ -gt 60000}).Count -eq 0){
            $values.NativePreflight=$native[0];$values.NativeResources=$native[1];$values.NativeStage=$native[2]
        }
    }
    if($BootstrapMilliseconds -ge 0 -and $BootstrapMilliseconds -le 60000){$values.ControllerBootstrap=$BootstrapMilliseconds}
    return @{Clock=[Diagnostics.Stopwatch]::StartNew();Last=[long]0;Values=$values;Written=$false}
}
function Add-CafeHomeDesktopStartupStage($Timing,[ValidateSet('OwnerAndContext','ActivityFence','DesktopAndSession','EnrollmentRoute','Pairing','RuntimeSelection','RuntimeProof','HeldPayload','FinalGate','RunspaceSetup')][string]$Stage) {
    try {
        if(-not $Timing -or $Timing.Written -or $Timing.Values.Contains($Stage)){return}
        $now=$Timing.Clock.ElapsedMilliseconds
        $Timing.Values[$Stage]=[Math]::Min(60000L,[Math]::Max(0L,($now-$Timing.Last)))
        $Timing.Last=$now
    }catch{} # A diagnostic must never change verification behavior.
}
function Format-CafeHomeDesktopStartupTiming($Timing,[ValidateSet('PayloadDispatch','Aborted')][string]$Outcome) {
    $stages=@('NativePreflight','NativeResources','NativeStage','ControllerBootstrap','OwnerAndContext','ActivityFence',
        'DesktopAndSession','EnrollmentRoute','Pairing','RuntimeSelection','RuntimeProof','HeldPayload','FinalGate','RunspaceSetup')
    $parts=[Collections.Generic.List[string]]::new()
    foreach($stage in $stages){
        if(-not $Timing.Values.Contains($stage)){continue}
        $value=$Timing.Values[$stage]
        if(($value -isnot [long] -and $value -isnot [int]) -or $value -lt 0 -or $value -gt 60000){continue}
        $parts.Add(('{0}={1}ms' -f $stage,$value))
    }
    return ('{0:o} HomeDesktopStartup {1} {2}' -f [DateTime]::UtcNow,$Outcome,($parts -join ' '))
}
function Write-CafeHomeDesktopStartupTiming($Context,$Timing,[ValidateSet('PayloadDispatch','Aborted')][string]$Outcome) {
    try {
        if(-not $Timing -or $Timing.Written){return}
        $Timing.Written=$true
        # The fixed, current-user local path is the only log destination.
        $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed'
        if(-not $Context -or $Context.Root -ine $root -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return}
        $path=Join-Path $root 'desktop-startup-timing.log'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        $line=Format-CafeHomeDesktopStartupTiming $Timing $Outcome
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes($line+[Environment]::NewLine)
        $file=[IO.FileStream]::new($path,'OpenOrCreate','Write','Read')
        try {
            # At most one short line per startup attempt, hard file bound.
            if($file.Length+$bytes.Length -gt 64KB){return}
            $null=$file.Seek(0,[IO.SeekOrigin]::End)
            $file.Write($bytes,0,$bytes.Length)
        }finally{$file.Dispose()}
    }catch{} # Never delay, reject or retry a launch because logging failed.
}

function Invoke-CafeCommittedGitHubHomeDesktop {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [long]$BootstrapMilliseconds=-1,[string]$NativeTimings)
    if(-not (Test-CafeHomeHandoffOwner $PairedUserSid) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA'){return 'NotAuthorized'}
    $activity=$null;$desktop=$null;$slot=$null;$context=$null;$updateName=$null
    $timing=New-CafeHomeDesktopStartupTiming $BootstrapMilliseconds $NativeTimings
    try{
        $context=Get-CafeHomeSignInJournalContext
        $root=$context.Root
        Add-CafeHomeDesktopStartupStage $timing OwnerAndContext
        $active=Join-Path $root 'github-home-active.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $active
        if(-not [IO.File]::Exists($active)){
            if([IO.File]::Exists($context.File) -or [IO.File]::Exists((Join-Path $root 'github-home-controller-rebind.v3')) -or [IO.File]::Exists((Join-Path $root 'github-home-controller-rebind.v4'))){return 'RecoveryRequired'}
            return 'NoGitHubEnrollment'
        }
        if(-not (Test-CafeManagedCS2Idle)){return 'CS2Running'}
        $activity=Enter-CafeDesktopActivityFence -Root $root
        Add-CafeHomeDesktopStartupStage $timing ActivityFence
        if(-not $activity){
            if(-not (Test-CafeManagedCS2Idle)){return 'CS2Running'}
            return 'Busy'
        }
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            $guard=Join-Path $root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $guard
            if([IO.File]::Exists($guard)){return 'RecoveryRequired'}
        }
        $lock=Join-Path $root 'desktop-session.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lock
        try{$desktop=[IO.FileStream]::new($lock,'OpenOrCreate','ReadWrite','None')}catch{return 'DesktopBusy'}
        if(-not (Test-CafeManagedCS2Idle)){return 'CS2Running'}
        $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        if((& $sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return 'NotAuthorized'}
        Add-CafeHomeDesktopStartupStage $timing DesktopAndSession
        $record=Read-CafeGitHubHomeBootReceipt $context $PairedUserSid $AuthenticatedControllerSha256
        $policy=@{Owner=$PairedUserSid;Version=$record.version;Controller=$AuthenticatedControllerSha256;Legacy=$record.legacy}
        $journal=Read-CafeHomeSignInJournal $context $policy
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent
        if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'StartupRouteChanged'}
        Add-CafeHomeDesktopStartupStage $timing EnrollmentRoute
        $pair=Get-CafeGitHubHomeDesktopPair $context
        Add-CafeHomeDesktopStartupStage $timing Pairing
        $v=$record.version;$source=$record.source
        if($record.Contains('autoUpdates') -and $record.autoUpdates){
            $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
            $state=& $stateModule {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $root $activity $record
            $v=$state.Active;$source=$state.Source
        }
        $trust=@{Family='Home';Version=$v;MinimumVersion=$record.minimumVersion;ApprovedSourceSha=$source;
            VerifierPath=$record.verifierPath;TrustedRootPath=$record.rootPath;IndependentVerifierSha256=$record.verifier;IndependentRootSha256=$record.root}
        Add-CafeHomeDesktopStartupStage $timing RuntimeSelection
        $slot=Open-CafePublishedGitHubRuntimeSlot @trust
        Add-CafeHomeDesktopStartupStage $timing RuntimeProof
        if($slot.Version -cne $v -or $slot.SourceSha -cne $source){return 'RuntimeNotVerified'}
        $payload=Read-CafeGitHubHomeDesktopPayload $slot
        Add-CafeHomeDesktopStartupStage $timing HeldPayload
        $again=Get-CafeGitHubHomeDesktopPair $context
        if($again.PairTag -cne $pair.PairTag -or $again.Origin -cne $pair.Origin -or
           (Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed' -or -not (Test-CafeManagedCS2Idle)){return 'Deferred'}
        # Keep both exact held leases in the controller until the foreground
        # runspace exits. The verified launcher alone obtains its settings gate.
        $path=$slot.LauncherPath
        $launcher=@($slot.Handles|Where-Object {$_.Name -ieq $path})[0]
        $activity.Dispose();$activity=$null
        Add-CafeHomeDesktopStartupStage $timing FinalGate
        try{
            if($record.Contains('autoUpdates') -and $record.autoUpdates){
                $updateName=Get-CafeGitHubHomeManualUpdateName $record $pair.PairTag $slot
            }
            $settingsHandoff=Get-CafeHomeDesktopSettingsHandoff $context $record $pair $slot
            return Invoke-CafeVerifiedDesktopRunspace $payload $launcher $path $desktop $lock $pair $timing $context $updateName $record.owner $record.controller $settingsHandoff
        }catch{
            Write-CafeHomeControllerMaintenanceDiagnostic $context HomeDesktop Payload DesktopPayloadFailed $_
            return 'DesktopPayloadFailed'
        }
    }catch{return 'DesktopLaunchNotVerified'}
    finally{if($slot){$slot.Dispose()};if($desktop){$desktop.Dispose()};if($activity){$activity.Dispose()};Write-CafeHomeDesktopStartupTiming $context $timing 'Aborted'}
}

function Install-CafeCommittedGitHubHomeDesktopShortcut {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [Parameter(Mandatory)][switch]$ExplicitConsent)
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Cafe.lnk on the paired Windows Desktop','Create the verified Home shortcut')){return 'NotAuthorized'}
    $activity=$null
    try{
        $context=Get-CafeHomeSignInJournalContext
        $activity=Enter-CafeManagedActivityFence -Root $context.Root
        if(-not $activity -or -not (Test-CafeManagedCS2Idle) -or -not (Test-CafeGitHubHomeDesktopFree $context.Root)){return 'Deferred'}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4')){
            $guard=Join-Path $context.Root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $guard
            if([IO.File]::Exists($guard)){return 'RecoveryRequired'}
        }
        $record=Read-CafeGitHubHomeBootReceipt $context $PairedUserSid $AuthenticatedControllerSha256
        $policy=@{Owner=$PairedUserSid;Version=$record.version;Controller=$AuthenticatedControllerSha256;Legacy=$record.legacy}
        $journal=Read-CafeHomeSignInJournal $context $policy
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -ExplicitConsent
        if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'StartupRouteChanged'}
        $null=Get-CafeGitHubHomeDesktopPair $context
        $proof=Join-Path $context.Root 'setup-desktop-link.bin'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $proof
        # A prior shortcut creation or removal is not permission to recreate it.
        if([IO.File]::Exists($proof)){return 'ShortcutAlreadyHandled'}
        $module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking -PassThru
        $route=& $module {param($s,$h) New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $s -AuthenticatedControllerSha256 $h -ExplicitConsent} $PairedUserSid $AuthenticatedControllerSha256
        if($null -ne (& $route.ReadRoute 'Desktop')){return 'ExistingShortcutPreserved'}
        $planned=& $route.PlanRoute 'Desktop' $null
        if(-not $planned -or (Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'ShortcutNotCreated'}
        if(& $route.CompareAndSetRoute 'Desktop' $null $planned){return 'ShortcutCreated'}
        return 'ShortcutNotCreated'
    }catch{return 'ShortcutNotCreated'}
    finally{if($activity){$activity.Dispose()}}
}

function Get-CafeRollbackTrialPath([string]$Root) {
    $path=Join-Path $Root 'github-home-local-rollback-trial.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
    $path
}

function New-CafeLocalRollbackTrialApproval($Boot,$Candidate,[string]$Pair,[long]$Now) {
    # Call only after owner consent with the held genuine update candidate.
    if($Candidate.Status -cne 'RetainedProofVerifiedHeld' -or $Candidate.Family -cne 'Home' -or
       $Candidate.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or
       [version]$Candidate.Version -le [version]$Boot.UpdateState.High){throw 'Expected newer verified Home update.'}
    [ordered]@{schema=1;id=[guid]::NewGuid().ToString('N');owner=$Boot.Record.owner
        controller=$Boot.Record.controller;pair=$Pair;beforeVersion=$Boot.Slot.Version;beforeSource=$Boot.Slot.SourceSha
        candidateVersion=$Candidate.Version;candidateSource=$Candidate.SourceSha;issued=$Now}
}

function Protect-CafeLocalRollbackTrial([string]$Root,$Approval){
    Add-Type -AssemblyName System.Security
    $entropy=$script:Utf8.GetBytes('CafeGitHubHomeLocalRollbackTrial-v1|'+$Root.ToUpperInvariant())
    $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Approval -Compress))
    ,([Security.Cryptography.ProtectedData]::Protect($clear,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}

function Read-CafeLocalRollbackTrial([string]$Root,[string]$Path,$Commands=$null){
    Add-Type -AssemblyName System.Security
    if(-not $Commands){$Commands=Get-CafeControllerReviewCommands}
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $entropy=$encoding.GetBytes('CafeGitHubHomeLocalRollbackTrial-v1|'+$Root.ToUpperInvariant())
    $sealed=& $Commands.Read $Path 8KB
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $saved=ConvertFrom-Json -InputObject ($encoding.GetString($clear))
    if($saved.schema -ne 1 -or $saved.id -cnotmatch '\A[a-f0-9]{32}\z' -or
       $saved.issued -isnot [long]){throw 'Invalid protected local rollback approval.'}
    $saved
}

function Get-CafeLocalRollbackTrialCommands {
    # Capture every private operation while still in the verified controller
    # scope. A separate tray script's callback can otherwise lose $script:Core.
    $commands=Get-CafeControllerReviewCommands
    foreach($pair in @(@('ReadReceipt','Read-CafeLocalRollbackTrial'),@('Verdict','Get-CafeLocalRollbackTrialVerdict'),
        @('Finalizer','Use-CafeLocalRollbackTrial'),@('DesktopFree','Test-CafeGitHubHomeDesktopFree'),
        @('CS2Idle','Test-CafeManagedCS2Idle'))){
        $command=$ExecutionContext.InvokeCommand.GetCommand($pair[1],[Management.Automation.CommandTypes]::Function)
        if($command -isnot [Management.Automation.FunctionInfo]){throw 'Verified rollback command unavailable.'}
        $commands[$pair[0]]=$command
    }
    return $commands
}

function Get-CafeLocalRollbackTrialVerdict([string]$Root,$Boot,$Before,$Candidate,$Commands=$null) {
    # Never return receipt contents or raw errors to a dashboard or log.
    $step='ReceiptPath'
    try{
        if(-not $Commands){$Commands=Get-CafeLocalRollbackTrialCommands}
        $path=Join-Path $Root 'github-home-local-rollback-trial.v1'
        & $Commands.Assert $path -MayBeMissing
        try{$null=[IO.File]::GetAttributes($path)}
        catch [IO.FileNotFoundException]{return @{Code='NotArmed'}}
        $step='HandoffLock'
        if(-not $Boot.HandoffLock.CanWrite -or $Boot.HandoffLock.Name -ine (Join-Path $Root 'github-home-handoff.lock')){
            return @{Code='HandoffLockUnavailable'}
        }
        $step='ReadReceipt'
        $saved=& $Commands.ReadReceipt $Root $path $Commands
        $step='ReceiptVersion'
        if($saved.candidateVersion -cnotmatch '\A\d{4}\.\d{1,2}\.\d{1,2}\.[1-9]\d{0,8}\z'){return @{Code='ReceiptVersionInvalid'}}
        if([version]$Candidate.Version -gt [version]$saved.candidateVersion){return @{Code='OlderTrialNotApplicable'}}
        if($saved.candidateVersion -cne $Candidate.Version){return @{Code='CandidateVersionMismatch'}}
        if($saved.candidateSource -cne $Candidate.SourceSha){return @{Code='CandidateSourceMismatch'}}
        $now=[DateTime]::UtcNow.Ticks
        if($saved.issued -gt $now -or $saved.issued -lt ($now-[TimeSpan]::FromMinutes(30).Ticks)){return @{Code='ReceiptOutsideWindow'}}
        if($saved.owner -cne $Boot.Record.owner){return @{Code='OwnerMismatch'}}
        if($saved.controller -cne $Boot.Record.controller){return @{Code='ControllerMismatch'}}
        if($saved.beforeVersion -cne $Before.Version -or $saved.beforeSource -cne $Before.SourceSha){return @{Code='PriorSelectionMismatch'}}
        if($Candidate.Status -cne 'RetainedProofVerifiedHeld' -or $Candidate.Family -cne 'Home'){return @{Code='CandidateProofUnavailable'}}
        $step='ReadPair'
        if($saved.pair -cne (& $Commands.PairDigest @{Root=$Root} $Commands)){return @{Code='PairChanged'}}
        $step='Route'
        if(-not (& $Commands.Gate $Boot.StillOwnsRoute)){return @{Code='RouteChanged'}}
        $step='CS2'
        if(-not (& $Commands.CS2Idle)){return @{Code='CS2Busy'}}
        $step='Desktop'
        if(-not (& $Commands.DesktopFree $Root $Commands.Assert)){return @{Code='DesktopBusyOrRecoveryPending'}}
        return @{Code='Armed';Id=$saved.id;Path=$path}
    }catch{return @{Code=($step+'Failed')}}
}

function Use-CafeLocalRollbackTrial([string]$Root,$Boot,$Before,$Candidate,$Expected,$Commands=$null) {
    # Only after an exact fresh trial check-in. Never make an unconsumed
    # authorization (including one that vanished) look like ordinary success.
    if(-not $Commands){$Commands=Get-CafeLocalRollbackTrialCommands}
    $current=& $Commands.Verdict $Root $Boot $Before $Candidate $Commands
    if($Expected.Code -cne 'Armed'){
        if($current.Code -cin @('NotArmed','OlderTrialNotApplicable')){return 'Ordinary'}
        if($current.Code -ceq 'Armed'){return 'UnexpectedArm'}
        return $current.Code
    }
    if($current.Code -ceq 'NotArmed'){return 'ArmedReceiptMissing'}
    if($current.Code -cne 'Armed'){return $current.Code}
    if($current.Id -cne $Expected.Id){return 'ArmedReceiptChanged'}
    try{
        $used=Join-Path $Root ('github-home-local-rollback-used-'+$current.Id+'.v1')
        & $Commands.Assert $used -MayBeMissing
        # Only the atomic move to a previously absent consumed receipt
        # authorizes the deliberately induced refusal.
        [IO.File]::Move($current.Path,$used)
        return 'ConsumedLocalRefusal'
    }catch{return 'ReceiptConsumeFailed'}
}

function Get-CafeSupersededRollbackApprovalKind([string]$Root,$Boot,$Previous,[string]$Pair){
    # Archive authority is far narrower than update/rollback authority. A
    # superseded request is only evidence about the exact now-selected slot;
    # it never becomes consent for the new candidate.
    try{
        if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or
           -not $Boot.UpdateState -or $Boot.UpdateState.Pending -or
           -not $Boot.HandoffLock.CanWrite -or $Boot.HandoffLock.Name -ine (Join-Path $Root 'github-home-handoff.lock') -or
           -not (Test-CafeHomeSignInGate $Boot.StillOwnsRoute)){return ''}
        if($Previous.schema -ne 1 -or $Previous.id -cnotmatch '\A[a-f0-9]{32}\z' -or
           $Previous.issued -isnot [long] -or $Previous.issued -gt [DateTime]::UtcNow.Ticks -or
           $Previous.owner -cne $Boot.Record.owner -or $Previous.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Previous.controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Boot.Record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or $Previous.pair -cne $Pair -or
           $Previous.candidateVersion -cnotmatch '\A\d{4}\.\d{1,2}\.\d{1,2}\.[1-9]\d{0,8}\z' -or
           $Previous.beforeVersion -cnotmatch '\A\d{4}\.\d{1,2}\.\d{1,2}\.[1-9]\d{0,8}\z' -or
           $Previous.beforeSource -cnotmatch '\A[a-f0-9]{40}\z' -or $Previous.candidateSource -cnotmatch '\A[a-f0-9]{40}\z' -or
           [version]$Previous.beforeVersion -ge [version]$Previous.candidateVersion){return ''}
        if($Boot.Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Boot.Slot.Family -cne 'Home' -or
           $Boot.Slot.Version -cne $Previous.candidateVersion -or $Boot.Slot.SourceSha -cne $Previous.candidateSource -or
           $Boot.UpdateState.Active -cne $Previous.candidateVersion -or $Boot.UpdateState.Source -cne $Previous.candidateSource -or
           $Boot.UpdateState.High -cne $Previous.candidateVersion){return ''}
        if((Get-CafeControllerPairDigest @{Root=$Root}) -cne $Pair){return ''}
        if($Previous.controller -ceq $Boot.Record.controller){return 'SupersededSelected'}
        # A prior controller can be identified only by the authenticated
        # completed rebind archive for this exact current image, not by a
        # caller-provided controller digest or by an unfinished review.
        $archive=Join-Path $Root ('github-home-controller-rebind-history-'+$Boot.Record.controller+'.v2')
        & $script:Core {param($p) Assert-CafeManagedPath $p} $archive
        $history=Read-CafeControllerRebindRecovery @{Root=$Root} $archive
        if($history.schema -ne 2 -or $history.id -cnotmatch '\A[a-f0-9]{32}\z' -or -not $history.route -or
           $history.items.Count -ne 4 -or $history.pair -cne $Pair -or
           $history.items[0].before -cne $Previous.controller -or $history.items[0].after -cne $Boot.Record.controller){return ''}
        $bytes=[Convert]::FromBase64String($history.items[0].old)
        if((& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $Previous.controller){return ''}
        return 'SupersededReboundController'
    }catch{return ''}
}

function Get-CafeRollbackApprovalArchiveKind([string]$Root,$Boot,$Previous,[string]$Pair){
    if($Previous.owner -cne $Boot.Record.owner){return ''}
    $superseded=Get-CafeSupersededRollbackApprovalKind $Root $Boot $Previous $Pair
    if($superseded){return $superseded}
    if($Previous.issued -lt [DateTime]::UtcNow.AddMinutes(-30).Ticks){return 'Expired'}
    return ''
}

function Get-CafeHomeUpdateFailureCode($Failure){
    # Fixed reason codes only. Never emit URLs, response bodies, exception
    # messages, pairing contents, API credentials or request headers.
    try{
        $cause=$Failure.Exception
        for($i=0;$cause -and $i -lt 5;$i++){
            $prop=$cause.PSObject.Properties['Response']
            if($prop -and $prop.Value){
                $response=$prop.Value
                $status=$response.PSObject.Properties['StatusCode']
                if($status){
                    $code=[int]$status.Value
                    $headers=$response.PSObject.Properties['Headers']
                    $remaining=if($headers -and $headers.Value){[string]$headers.Value['X-RateLimit-Remaining']}else{''}
                    if($code -eq 429 -or ($code -eq 403 -and $remaining -ceq '0')){return 'GitHubApiRateLimited'}
                    if($code -eq 403){return 'GitHubApiForbidden'}
                    if($code -eq 404){return 'GitHubApiNotFound'}
                    if($code -ge 500 -and $code -le 599){return 'GitHubApiUnavailable'}
                    if($code -ge 400 -and $code -le 499){return 'GitHubApiRejected'}
                }
            }
            $state=$cause.PSObject.Properties['Status']
            if($state -and [string]$state.Value -ceq 'Timeout'){return 'GitHubRequestTimedOut'}
            $inner=$cause.PSObject.Properties['InnerException']
            $cause=if($inner){$inner.Value}else{$null}
        }
    }catch{}
    return 'UnexpectedFailure'
}

function Get-CafeHomeUpdateQuotaDelayMilliseconds($Failure,[long]$NowUnixSeconds){
    # Honor a numeric provider reset time without accepting unbounded delay.
    # No persistent files, no retries in this helper, no alternate endpoint.
    $seconds=900L
    try{
        $cause=$Failure.Exception
        for($i=0;$cause -and $i -lt 5;$i++){
            $prop=$cause.PSObject.Properties['Response']
            if($prop -and $prop.Value){
                $headers=$prop.Value.PSObject.Properties['Headers']
                if($headers -and $headers.Value){
                    $reset=[string]$headers.Value['X-RateLimit-Reset']
                    $retry=[string]$headers.Value['Retry-After']
                    if($reset -cmatch '\A[0-9]{1,12}\z'){$seconds=[long]$reset-$NowUnixSeconds+5;break}
                    if($retry -cmatch '\A[0-9]{1,6}\z'){$seconds=[long]$retry+5;break}
                }
            }
            $inner=$cause.PSObject.Properties['InnerException']
            $cause=if($inner){$inner.Value}else{$null}
        }
    }catch{}
    if($seconds -lt 60L){return [long]60000}
    if($seconds -gt 3600L){return [long]3600000}
    return [long]($seconds*1000L)
}
function Set-CafeHomeUpdateQuotaBackoff($Failure){
    $now=[DateTimeOffset]::UtcNow
    $delay=Get-CafeHomeUpdateQuotaDelayMilliseconds $Failure $now.ToUnixTimeSeconds()
    $script:HomeGitHubQuotaBackoffUtcTicks=$now.AddMilliseconds($delay).UtcDateTime.Ticks
    return $delay
}
function Request-CafeLocalHomeRollbackTrial {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$PairedUserSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
          [Parameter(Mandatory)][string]$CandidateVersion,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$CandidateSource,
          [Parameter(Mandatory)][switch]$ExplicitConsent)
    if(-not $ExplicitConsent -or -not (Test-CafeHomeHandoffOwner $PairedUserSid) -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
    $boot=$null;$fence=$null;$slot=$null;$diagnosticContext=@{Root=''};$step='BootInspection'
    try{
        # Read-only opening cannot clean up a pending trial.
        $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -InspectOnly
        if($boot -is [string]){return $boot}
        if(-not $boot.UpdateState -or $boot.ControllerReview){return 'ControllerNotReady'}
        $root=[IO.Path]::GetDirectoryName($boot.HandoffLock.Name)
        $diagnosticContext.Root=$root;$step='ActivityFence'
        $fence=Enter-CafeManagedActivityFence -Root $root
        if(-not $fence){return 'Deferred'}
        $step='IdleGate'
        $life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
        $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        $idle=Get-Command Test-CafeManagedCS2Idle -CommandType Function
        $desktop=Get-Command Test-CafeGitHubHomeDesktopFree -CommandType Function
        $safe={
            (& $idle) -and (& $desktop $root) -and (& $boot.StillOwnsRoute) -and
            ((& $sessions {Get-CafeObservedInteractiveSession}) -ceq 'SingleObservedInteractiveSession') -and
            (& $life {param($sid) Test-CafeInitialOwnerAgentGates $sid} $PairedUserSid)
        }.GetNewClosure()
        if(-not (Test-CafeHomeSignInGate $safe)){return 'Deferred'}
        $rec=$boot.Record
        $step='CandidateDiscoveryAndProof'
        $slot=Save-CafeGitHubHomeUpdateCandidate -CurrentVersion $boot.UpdateState.High -VerifierPath $rec.verifierPath -TrustedRootPath $rec.rootPath -IndependentVerifierSha256 $rec.verifier -IndependentRootSha256 $rec.root
        if($slot -is [string] -or $slot.Version -cne $CandidateVersion -or $slot.SourceSha -cne $CandidateSource){
            return 'ExactVerifiedCandidateUnavailable'
        }
        $step='CandidateCapabilities'
        if(-not (Test-CafeVerifiedGitHubHomeRuntimeUpdateContract $slot)){return 'TrialNotSupported'}
        $step='PairIdentity'
        $pair=Get-CafeControllerPairDigest @{Root=$root}
        $path=Get-CafeRollbackTrialPath $root
        $archive=$null;$archiveKind=''
        $step='ReadPriorReceipt'
        if([IO.File]::Exists($path)){
            $previous=Read-CafeLocalRollbackTrial $root $path
            $archiveKind=Get-CafeRollbackApprovalArchiveKind $root $boot $previous $pair
            if(-not $archiveKind){return 'RollbackApprovalAlreadyPresent'}
            $label=if($archiveKind -ceq 'Expired'){'expired'}else{'superseded'}
            $archive=Join-Path $root ('github-home-local-rollback-'+$label+'-'+$previous.id+'.v1')
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
            if([IO.File]::Exists($archive)){return 'RollbackApprovalArchiveAlreadyPresent'}
        }
        $step='LocalConsentPrompt'
        Add-Type -AssemblyName System.Windows.Forms
        $description="Run one local rollback proof for verified Home Agent $CandidateVersion. Its first healthy maintenance check will deliberately be refused before any jobs, then Cafe will keep $($boot.Slot.Version). This PC will skip $CandidateVersion and can update to a newer release later. Continue only while Cafe and CS2 are idle."
        if($archiveKind -cin @('SupersededSelected','SupersededReboundController')){
            $description+=" The earlier request matches the now-confirmed runtime and will be archived, not reused."
        }
        $answer=[Windows.Forms.MessageBox]::Show($description,'Cafe local rollback proof',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning,[Windows.Forms.MessageBoxDefaultButton]::Button2)
        if($answer -ne [Windows.Forms.DialogResult]::Yes){return 'NotAuthorized'}
        if(-not (Test-CafeHomeSignInGate $safe) -or $pair -cne (Get-CafeControllerPairDigest @{Root=$root})){return 'Deferred'}
        $step='ArchiveAndArmReceipt'
        $approval=New-CafeLocalRollbackTrialApproval $boot $slot $pair ([DateTime]::UtcNow.Ticks)
        if($archive){
            # State is still held under the original handoff and activity
            # fences. Check both exact receipt contents and current authority
            # again after the explicit Yes; Move is create-only.
            $fresh=Read-CafeLocalRollbackTrial $root $path
            if((ConvertTo-Json $fresh -Compress) -cne (ConvertTo-Json $previous -Compress) -or
               (Get-CafeRollbackApprovalArchiveKind $root $boot $fresh $pair) -cne $archiveKind -or
               [IO.File]::Exists($archive)){return 'RollbackApprovalChanged'}
            [IO.File]::Move($path,$archive)
            Write-CafeHomeControllerMaintenanceDiagnostic @{Root=$root} HomeRollbackTrial ArchivePrior $archiveKind
        }elseif([IO.File]::Exists($path)){return 'RollbackApprovalChanged'}
        Publish-CafeControllerRebindFile $path (Protect-CafeLocalRollbackTrial $root $approval)
        return 'RollbackTrialArmedForNextStartup'
    }catch{
        Write-CafeHomeControllerMaintenanceDiagnostic $diagnosticContext HomeRollbackTrial $step (Get-CafeHomeUpdateFailureCode $_) $_
        return 'RollbackTrialNotArmed'
    }
    finally{try{if($slot -and $slot -isnot [string]){$slot.Dispose()}}finally{try{if($fence){$fence.Dispose()}}finally{if($boot -and $boot -isnot [string]){$boot.Dispose()}}}}
}

function Invoke-CafeGitHubHomeUpdateAtSignIn($Boot) {
    # Run before dispatch and only after explicit enrollment consent. The
    # existing controller and Windows task remain untouched.
    if(-not $Boot.UpdateState -or -not (Test-CafeManagedCS2Idle) -or -not (& $Boot.StillOwnsRoute)){
        return Invoke-CafeGitHubHomeTrayFromVerifiedBoot $Boot
    }
    $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
    $active=$Boot.Slot
    $record=$Boot.Record
    $candidate=$null
    $activity=$null
    $began=$false;$step='ActivityFence'
    $decision=@{Confirmed=$false;RollbackTrialCode='NotCalled'}
    $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
    $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
    $select=& $stateModule {Get-Command Update-CafeGitHubHomeSelection -CommandType Function}
    try{
        $activity=Enter-CafeManagedActivityFence -Root $root
        if($activity -isnot [IO.FileStream]){return Invoke-CafeGitHubHomeTrayFromVerifiedBoot $Boot}
        $step='CandidateDiscoveryAndProof'
        $candidate=Save-CafeGitHubHomeUpdateCandidate -CurrentVersion $Boot.UpdateState.High -VerifierPath $record.verifierPath -TrustedRootPath $record.rootPath -IndependentVerifierSha256 $record.verifier -IndependentRootSha256 $record.root
        if($candidate -is [string]){return Invoke-CafeGitHubHomeTrayAfterUnlock $Boot ([ref]$activity)}
        $step='CandidateCapabilities'
        if(-not (Test-CafeVerifiedGitHubHomeRuntimeUpdateContract $candidate)){
            Write-CafeHomeControllerMaintenanceDiagnostic @{Root=$root} HomeRuntimeUpdate $step IncompatibleRuntime
            return Invoke-CafeGitHubHomeTrayAfterUnlock $Boot ([ref]$activity)
        }
        if(-not (Test-CafeManagedCS2Idle) -or
           -not (Test-CafeGitHubHomeDesktopFree $root) -or -not (& $Boot.StillOwnsRoute)){
            return Invoke-CafeGitHubHomeTrayAfterUnlock $Boot ([ref]$activity)
        }
        $step='LocalTrialPreflight'
        $context=@{Root=$root}
        $rollbackCommands=Get-CafeLocalRollbackTrialCommands
        $expectedTrial=& $rollbackCommands.Verdict $root $Boot $active $candidate $rollbackCommands
        if($expectedTrial.Code -cne 'NotArmed'){
            Write-CafeHomeControllerMaintenanceDiagnostic $context HomeRollbackTrial Preflight $expectedTrial.Code
        }
        if($expectedTrial.Code -cnotin @('NotArmed','OlderTrialNotApplicable','Armed')){
            # Preserve the previous runtime and high-water mark. A bad local
            # receipt must not silently confirm or skip the matched candidate.
            return Invoke-CafeGitHubHomeTrayAfterUnlock $Boot ([ref]$activity)
        }
        $step='BeginTrial'
        $null=& $select -Root $root -Lock $Boot.HandoffLock -Enrollment $record -Operation Begin -Slot $candidate -Nonce $nonce
        $began=$true
        $trialStart=[DateTime]::UtcNow.Ticks
        $confirm={
            param([string]$CheckedVersion,[string]$CheckedSource,[string]$TrialNonce,[long]$PollUtcTicks,[int]$ProcessId)
            if($decision.Confirmed){return $false}
            try{
                if($CheckedVersion -cne $candidate.Version){$decision.RollbackTrialCode='HealthVersionMismatch';return $false}
                if($CheckedSource -cne $candidate.SourceSha){$decision.RollbackTrialCode='HealthSourceMismatch';return $false}
                if($TrialNonce -cne $nonce -or $ProcessId -ne $PID){$decision.RollbackTrialCode='HealthIdentityMismatch';return $false}
                if($PollUtcTicks -lt $trialStart -or $PollUtcTicks -gt [DateTime]::UtcNow.Ticks){$decision.RollbackTrialCode='HealthTimeOutsideWindow';return $false}
                if(-not (& $Boot.StillOwnsRoute)){$decision.RollbackTrialCode='HealthRouteChanged';return $false}
                $decision.RollbackTrialCode=& $rollbackCommands.Finalizer $root $Boot $active $candidate $expectedTrial $rollbackCommands
                if($decision.RollbackTrialCode -cne 'Ordinary'){return $false}
                $null=& $select -Root $root -Lock $Boot.HandoffLock -Enrollment $record -Operation Confirm -Slot $candidate -Nonce $nonce
                $decision.Confirmed=$true
                return $true
            }catch{$decision.RollbackTrialCode='ConfirmationFailed';return $false}
        }.GetNewClosure()
        $Boot.Slot=$candidate
        $Boot.UpdateTrial=@{Nonce=$nonce;Confirm=$confirm}
        $activity.Dispose();$activity=$null
        $step='TrayTrial'
        $result=Invoke-CafeGitHubHomeTrayFromVerifiedBoot $Boot
        if($decision.RollbackTrialCode -cnotin @('Ordinary','NotCalled') -or $expectedTrial.Code -ceq 'Armed'){
            Write-CafeHomeControllerMaintenanceDiagnostic $context HomeRollbackTrial Confirmation $decision.RollbackTrialCode
        }
        if($decision.Confirmed){return $result}
        if($result -cnotin @('VerifiedTrayTrialFailed','RuntimeNotVerified','PersistentTrayProtocolMissing')){return 'TrayExitUnconfirmed'}
        # The trial returned before dispatch; only now may the old tray start.
        $null=& $select -Root $root -Lock $Boot.HandoffLock -Enrollment $record -Operation Rollback -Nonce $nonce
        $Boot.Slot=$active;$Boot.UpdateTrial=$null
        return Invoke-CafeGitHubHomeTrayFromVerifiedBoot $Boot
    }catch{
        $code=Get-CafeHomeUpdateFailureCode $_
        if($code -ceq 'GitHubApiRateLimited'){$null=Set-CafeHomeUpdateQuotaBackoff $_}
        Write-CafeHomeControllerMaintenanceDiagnostic @{Root=$root} HomeRuntimeUpdate $step $code $_
        if($began){return 'TrayExitUnconfirmed'}
        # Invalid or unavailable downloads do not stop the working agent.
        return Invoke-CafeGitHubHomeTrayAfterUnlock $Boot ([ref]$activity)
    }finally{
        $Boot.Slot=$active;$Boot.UpdateTrial=$null
        if($activity){$activity.Dispose()}
        if($candidate -and $candidate -isnot [string]){$candidate.Dispose()}
    }
}

function Invoke-CafeGitHubHomeTrayAfterUnlock($Boot,[ref]$Lock) {
    if($Lock.Value){$Lock.Value.Dispose();$Lock.Value=$null}
    Invoke-CafeGitHubHomeTrayFromVerifiedBoot $Boot
}

function Invoke-CafeCommittedGitHubHomeAtSignIn {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [ValidatePattern('\A(?:[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})?\z')][string]$ControllerVersion=''
    )
    # Ordinary Quit keeps its existing meaning. A remote restart is only
    # carried in memory across a fresh verified boot within this controller.
    $initialBoot=$true
    $restart=$null
    $authority=@{PairedUserSid=$PairedUserSid;AuthenticatedControllerSha256=$AuthenticatedControllerSha256}
    while($true){
        $boot=Open-CafeCommittedGitHubHomeAtSignIn @authority
        if($boot -is [string]){return $boot}
        try{
            if($initialBoot){
                $startup=Get-CafeHomeStartupPreferenceFromBoot $boot Consume
                if($startup -cnotin @('Enabled','ManualStartAuthorized')){return $startup}
                $initialBoot=$false
            }
            # Use an identical verified selected runtime for controller
            # review; its worker and idle monitor cannot tick until the
            # fresh confirmation closes the controller recovery journal.
            $inReview=(($boot.PSObject.Properties['ControllerReview'] -and $boot.ControllerReview) -or ($boot.PSObject.Properties['AutoRestoreReview'] -and $boot.AutoRestoreReview))
            $restarting=$null -ne $restart
            if($restarting){
                $currentPair=Get-CafeControllerPairDigest @{Root=[IO.Path]::GetDirectoryName($boot.HandoffLock.Name)}
                if($inReview -or $restart.Pair -cne $currentPair){return 'TrayExitUnconfirmed'}
            }
            $center=@{Check=$null;Outcome=$null;Restart=$null;ConfirmRestart=$restart}
            $restart=$null
            if(-not $inReview){
                Add-Member -InputObject $boot -NotePropertyName RemoteCenter -NotePropertyValue $center
                Add-Member -InputObject $boot -NotePropertyName ControllerVersion -NotePropertyValue $ControllerVersion
            }
            $exit=if(-not $restarting -and -not $inReview -and $boot.PSObject.Properties['UpdateState'] -and $boot.UpdateState){
                Invoke-CafeGitHubHomeUpdateAtSignIn $boot
            }else{Invoke-CafeGitHubHomeTrayFromVerifiedBoot $boot}
            if($exit -isnot [string]){return 'TrayExitUnconfirmed'}
            if($exit -ceq 'VerifiedTrayRestartRequested' -and $center.Restart -and -not $inReview){
                $restart=$center.Restart
                $restart.Result='center_confirmed'
                continue
            }
            if($exit -cne 'VerifiedTrayYieldForUpdate' -or -not ($boot.PSObject.Properties['UpdateState'] -and $boot.UpdateState)){return $exit}
        }catch{try{if($boot.PSObject.Properties['HandoffLock']){Write-CafeHomeControllerMaintenanceDiagnostic @{Root=[IO.Path]::GetDirectoryName($boot.HandoffLock.Name)} HomeSignIn ControllerException TrayFailed $_}}catch{};return 'TrayFailed'}
        finally{$boot.Dispose()}
    }
}

# Verify the current enrollment and plan the two protected replacements.
# The independently verified installer owns the transaction; no writes here.
function New-CafeGitHubHomeControllerRebindPlan($Context,[string]$Owner,[string]$CurrentController,[string]$NextController,[string]$ObservedRoute,[IO.FileStream]$HandoffLock) {
    if($CurrentController -cnotmatch '\A[a-f0-9]{64}\z' -or $NextController -cnotmatch '\A[a-f0-9]{64}\z' -or
       $CurrentController -ceq $NextController){throw 'Expected distinct verified controller identities.'}
    $record=Read-CafeGitHubHomeBootReceipt $Context $Owner $CurrentController
    $startupPath=Join-Path $Context.Root 'github-home-startup-preference.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $startupPath
    if([IO.File]::Exists($startupPath)){
        $pair=Get-CafeControllerPairDigest $Context
        if((Invoke-CafeHomeStartupPreferenceTransition $Context.Root $Owner $pair $CurrentController Read ([DateTime]::UtcNow.Ticks)) -cne 'Enabled'){throw 'Enable automatic Home startup before controller replacement.'}
    }
    if($record.schema -cnotin @(2,3)){throw 'Unexpected Home enrollment schema.'}
    $policy=@{Owner=$Owner;Version=$record.version;Controller=$CurrentController;Legacy=$record.legacy}
    $journal=Read-CafeHomeSignInJournal $Context $policy
    if($journal.after -cne $ObservedRoute){throw 'The Windows startup route changed.'}
    $legacy=& $script:Route {param($snapshot) Get-CafeApprovedLegacyArgumentsDigest $snapshot} $journal.before
    if($legacy -cne $record.legacy){throw 'The legacy fallback no longer matches enrollment.'}
    $statePlan=$null
    if($record.schema -eq 3){
        $module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
        $statePlan=& $module {param($r,$l,$e,$n) New-CafeGitHubHomeUpdateControllerStatePlan $r $l $e $n} $Context.Root $HandoffLock $record $NextController
    }
    $record.controller=$NextController
    $record.schema=3
    $record.autoUpdates=$true
    $journal.controller=$NextController
    [pscustomobject]@{BaselineVersion=$record.version;BaselineSource=$record.source
        ActiveBytes=[byte[]](Protect-CafeGitHubHomeBootRecord $Context $record)
        JournalBytes=[byte[]](Protect-CafeHomeSignInJournal $Context $journal);Selection=$statePlan;PairDigest=''}
}

# The deployment adapter must hold the native handoff and activity locks and
# verify the task is idle. Both controllers honor this pending marker on boot.
# Strict native one-use V4 stage adapter. Unreachable from ordinary Stage,
# Restore or the old native helper. The future independently verified
# companion producer and operational native helper must pass the existing
# parked-process/route/Starter/CS2/desktop/consent gates first.
function Invoke-CafeControllerV4NativeOneUseStage($Context,[IO.FileStream]$Handoff,[IO.FileStream]$Center,$Record,$Claim,$Review,$VerifiedCompanion,$PairWitness,$FourTargetPlan,[string]$ObservedRoute,[scriptblock]$Gate){
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $Context -or $Context.Root -ine (Join-Path $local 'CafeLauncher\Managed') -or
           -not $Handoff.CanWrite -or $Handoff.Name -ine (Join-Path $Context.Root 'github-home-handoff.lock')){return 'V4NativeNotAuthorized'}
        $centerPath=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'ControlCenter\install.lock'
        if(-not $Center.CanWrite -or $Center.Name -ine $centerPath -or
           $Record.schema -ne 3 -or $Review.Status -cne 'ControllerMaintenanceInputsVerifiedHeld' -or
           $VerifiedCompanion.Status -cne 'IndependentCompanionProofVerifiedHeld' -or $Claim.Status -cne 'LocalHandoffPlanOnly' -or
           $Claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $Claim.Owner -cne $Record.owner -or $Claim.CurrentSha -cne $Record.controller -or
           $Review.CurrentSha -cne $Claim.CurrentSha -or $Review.ControllerSha -cne $Claim.CandidateSha -or $Review.Version -cne $Claim.CandidateVersion -or
           $Review.SourceSha -cne $Claim.CandidateSource -or $Claim.Native.HelperSha -cne $Review.CurrentHelperSha -or
           $PairWitness.Owner -cne $Claim.Owner -or $PairWitness.Session -ne $Claim.SessionId -or
           $PairWitness.Original.Id -ne $Claim.Native.OriginalId -or $PairWitness.Original.Started -ne $Claim.Native.OriginalStarted -or
           $PairWitness.Worker.Id -ne $Claim.Native.WorkerId -or $PairWitness.Worker.Started -ne $Claim.Native.WorkerStarted -or
           -not $PairWitness.Original.Process.HasExited -or -not $PairWitness.Worker.Process.HasExited){return 'V4NativeNotAuthorized'}
        if(-not(Test-CafeHomeHandoffOwner $Claim.Owner) -or -not(Test-CafeHomeSignInGate $Gate) -or
           -not(Test-CafeLocalControllerConsentReceipt $Context $Claim.Owner $Claim.Pair) -or
           -not(Test-CafeControllerReplacementPreservesStarter $Context.Root $Claim.Owner) -or
           -not(Test-CafeManagedCS2Idle) -or -not(Test-CafeGitHubHomeDesktopFree $Context.Root)){return 'V4NativeNotIdle'}
        $parentRow=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop
        $parent=Get-Process -Id ([int]$parentRow.ParentProcessId) -ErrorAction Stop
        try{
            $helper=Join-Path $Context.Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
            if($parent.Path -ine $helper -or $parent.SessionId -ne $Claim.SessionId -or
               (Invoke-CimMethod -InputObject $parentRow -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $Claim.Owner -or
               (Get-FileHash -LiteralPath $helper -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Review.CurrentHelperSha){return 'V4NativeNotAuthorized'}
        }finally{$parent.Dispose()}
        $task=Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\' -ErrorAction Stop
        if($task.State -ne 'Ready' -or @($task.Actions).Count -ne 1 -or
           $task.Actions.Execute -ine (Join-Path $Context.Root 'entry\CafeManagedUpdateHost.exe') -or $task.Actions.Arguments -cne '--home-sign-in' -or
           (Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue)){return 'V4NativeNotIdle'}
        $v4=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
        $plan=& $v4 {param($r,$h,$c,$o,$p,$route,$prev,$four,$review,$cc,$g) New-CafeCenterV4Plan $r $h $c $o $p $route $prev $four $review $cc $g} $Context.Root $Handoff $Center $Claim.Owner $Claim.Pair $ObservedRoute $Claim.CurrentSha $FourTargetPlan $Review $VerifiedCompanion $Gate
        if(-not $plan -or $plan.Status -cne 'StrictV4ReviewPlanOnly' -or -not(Test-CafeHomeSignInGate $Gate)){return 'V4CompatibilityRequired'}
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
        # Re-authenticate the exact existing maintenance-specific ack/claim
        # before the future one-use stage. Do not consume it while the V4
        # native boot/old-health finalizer is not connected.
        $allowed=& $auto {param($r,$h,$id,$o,$p,$prev,$route,$version,$source,$candidate) Test-CafeControllerAutoClaimForStage $r $h $id $o $p $prev $route $version $source $candidate} $Context.Root $Handoff $Claim.Id $Claim.Owner $Claim.Pair $Claim.CurrentSha $ObservedRoute $Claim.CandidateVersion $Claim.CandidateSource $Claim.CandidateSha
        if($allowed -isnot [bool] -or -not $allowed){return 'V4NativeClaimRejected'}
        # Next reviewed adapter must perform Use-CafeControllerAutoClaimForStage
        # and exact V4 journal publication under these same held locks, with
        # the claim ID bound into the journal. This source has no authorized
        # operational helper marker or native trial finalizer; leave claim
        # and all installed bytes untouched rather than create a one-shot
        # receipt with no safe continuation.
        return 'V4NativeClaimVerifiedActivationNotAvailable'
    }catch{return 'V4NativeStageNotVerified'}
}
function Invoke-CafeControllerRebindFileSet($Context,$Plan,[byte[]]$Image,[string]$PreviousController,[string]$NextController,[scriptblock]$Gate,[string]$ObservedRoute) {
    if(-not (Test-CafeHomeSignInGate $Gate)){return 'Deferred'}
    $version=if($Plan.Selection){2}else{1}
    $targets=Get-CafeControllerRebindTargets $Context $version
    $marker=Join-Path $Context.Root 'github-home-handoff.pending'
    $v1=Join-Path $Context.Root 'github-home-controller-rebind.v1'
    $v2=Join-Path $Context.Root 'github-home-controller-rebind.v2'
    $v3=Join-Path $Context.Root 'github-home-controller-rebind.v3'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $v3
    if([IO.File]::Exists($v3)){return 'RecoveryRequired'}
    $recovery=if($version -eq 2){$v2}else{$v1}
    $core=$script:Core
    & $core {param($m,$r,$r2) Assert-CafeManagedPath $m -MayBeMissing; Assert-CafeManagedPath $r -MayBeMissing; Assert-CafeManagedPath $r2 -MayBeMissing} $marker $v1 $v2
    if([IO.File]::Exists($marker) -or [IO.File]::Exists($recovery) -or [IO.File]::Exists($v2)){return 'RecoveryRequired'}
    if($version -eq 2){
        # Preserve each prior recovery record. A subsequently healthy
        # rebind proves ownership via the archive for its exact image.
        $history=Join-Path $Context.Root ('github-home-controller-rebind-history-'+$PreviousController+'.v2')
        & $core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $history
        $hasHistory=[IO.File]::Exists($history)
        $prior=if($hasHistory){Read-CafeControllerRebindRecovery $Context $history}else{Read-CafeControllerRebindRecovery $Context $v1}
        $priorVersion=if($hasHistory){2}else{1}
        if($prior.schema -ne $priorVersion -or $prior.route -cne $ObservedRoute -or
           $prior.items.Count -ne ($priorVersion+2)){return 'RecoveryRequired'}
        for($k=0;$k -lt 3;$k++){
            $live=& $core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $targets[$k]
            $oldBytes=[Convert]::FromBase64String($prior.items[$k].old)
            $oldHash=& $core {param($b) Get-CafeManagedSHA $b} $oldBytes
            if($oldHash -cne $prior.items[$k].before -or $live -cne $prior.items[$k].after){return 'RecoveryRequired'}
        }
    }
    $data=@($Image,$Plan.ActiveBytes,$Plan.JournalBytes)
    if($version -eq 2){$data+= ,([byte[]]$Plan.Selection.ReplacementBytes)}
    $records=@(for($i=0;$i -lt $targets.Count;$i++){
        $old=& $core {param($p) ,(Read-CafeManagedBytes $p 8MB)} $targets[$i]
        $oldDigest=& $core {param($b) Get-CafeManagedSHA $b} $old
        $nextDigest=& $core {param($b) Get-CafeManagedSHA $b} $data[$i]
        if($i -eq 0 -and ($oldDigest -cne $PreviousController -or $nextDigest -cne $NextController)){throw 'Controller identity changed.'}
        if($i -eq 3 -and $oldDigest -cne $Plan.Selection.BeforeSha256){throw 'Home selection changed after planning.'}
        [ordered]@{old=[Convert]::ToBase64String($old);before=$oldDigest;after=$nextDigest}
    })
    if(-not (Test-CafeHomeSignInGate $Gate)){return 'Deferred'}
    $id=[guid]::NewGuid().ToString('N')
    $state=[ordered]@{schema=$version;id=$id;route=$ObservedRoute;items=$records}
    if($version -eq 2){
        if($Plan.PairDigest -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Current paired configuration identity is required.'}
        $state.pair=$Plan.PairDigest
    }
    $proof=Protect-CafeControllerRebindRecovery $Context $state
    Publish-CafeControllerRebindFile $recovery $proof
    Publish-CafeControllerRebindFile $marker ($script:Utf8.GetBytes('controller-rebind:'+ $id))
    try{
        for($i=0;$i -lt $targets.Count;$i++){
            if(-not (Test-CafeHomeSignInGate $Gate)){throw 'The startup window is no longer idle.'}
            Set-CafeControllerRebindFile $targets[$i] $data[$i] $records[$i].before
        }
        [IO.File]::Delete($marker)
        return 'ControllerStagedForHealthCheck'
    }catch{
        # Leaving the marker in place is safer than starting a mixed version.
        # The restore path only accepts the authenticated old and new files.
        Write-CafeHomeControllerMaintenanceDiagnostic $Context Stage ApplyFiles RecoveryRequired $_
        return 'RecoveryRequired'
    }
}

function Get-CafeControllerRebindTargets($Context,[int]$Version=1) {
    $items=@((Join-Path $Context.Root 'entry\CafeManagedUpdateHost.exe'),
        (Join-Path $Context.Root 'github-home-active.v1'),$Context.File)
    if($Version -eq 2){$items+=Join-Path $Context.Root 'github-home-update-state.v1'}
    $items
}
function Get-CafeControllerReviewCommands {
    # Resolve the exact private commands while still in the authenticated
    # controller module. Later tray execution must not depend on ambient
    # script-scoped module variables or re-importing a module.
    $read=& $script:Core {Get-Command Read-CafeManagedBytes -CommandType Function}
    $hash=& $script:Core {Get-Command Get-CafeManagedSHA -CommandType Function}
    $assert=& $script:Core {Get-Command Assert-CafeManagedPath -CommandType Function}
    if($read -isnot [Management.Automation.FunctionInfo] -or $hash -isnot [Management.Automation.FunctionInfo] -or
       $assert -isnot [Management.Automation.FunctionInfo]){throw 'Verified controller review commands unavailable.'}
    return @{Read=$read;Hash=$hash;Assert=$assert;
        ReadReview=$ExecutionContext.InvokeCommand.GetCommand('Read-CafeControllerRebindRecovery',[Management.Automation.CommandTypes]::Function)
        MatchReview=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeControllerMaintenanceMatch',[Management.Automation.CommandTypes]::Function)
        PairDigest=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeControllerPairDigest',[Management.Automation.CommandTypes]::Function)
        Targets=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeControllerRebindTargets',[Management.Automation.CommandTypes]::Function)
        Gate=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeHomeSignInGate',[Management.Automation.CommandTypes]::Function)}
}

function Read-CafeControllerRebindRecovery($Context,[string]$File,$Commands=$null,$Diagnostic=$null) {
    if(-not $Commands){$Commands=Get-CafeControllerReviewCommands}
    # Boot has already loaded System.Security before the tray starts.
    if($Diagnostic){$Diagnostic.Phase='ReviewReadBytes'}else{Add-Type -AssemblyName System.Security}
    $protected=& $Commands.Read $File 14MB
    if($Diagnostic){$Diagnostic.Phase='ReviewDecrypt'}
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $entropy=$encoding.GetBytes('CafeGitHubHomeControllerRebind-v1|'+$Context.Root.ToUpperInvariant())
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($protected,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    if($Diagnostic){$Diagnostic.Phase='ReviewParse'}
    ConvertFrom-Json -InputObject ($encoding.GetString($clear))
}

function Get-CafeControllerPairDigest($Context,$Commands=$null){
    if(-not $Commands){$Commands=Get-CafeControllerReviewCommands}
    $remote=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'HomeRemote'
    $revocation=Join-Path $remote 'UnpairPending'
    & $Commands.Assert $revocation -MayBeMissing
    if([IO.File]::Exists($revocation)){throw 'Pair removal is pending.'}
    & $Commands.Hash (& $Commands.Read (Join-Path $remote 'Device.json') 64KB)
}
function Get-CafeLocalControllerConsentPath($Context){
    $path=Join-Path $Context.Root 'github-home-controller-maintenance-consent.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
    $path
}
function New-CafeLocalControllerConsent($Context,[string]$Owner,[string]$Pair){
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid consent identity.'}
    Add-Type -AssemblyName System.Security
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerMaintenanceConsent-v1|'+$Context.Root.ToUpperInvariant())
    $row=[ordered]@{schema=1;owner=$Owner;pair=$Pair;scope='github-verified-home-controller-maintenance'}
    ,([Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $row -Compress)),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Test-CafeLocalControllerConsentReceipt($Context,[string]$Owner,[string]$Pair){
    try {
        $path=Get-CafeLocalControllerConsentPath $Context
        if(-not [IO.File]::Exists($path)){return $false}
        $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 8KB)} $path
        Add-Type -AssemblyName System.Security
        $entropy=$script:Utf8.GetBytes('CafeHomeControllerMaintenanceConsent-v1|'+$Context.Root.ToUpperInvariant())
        $raw=$script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
        $expected=[ordered]@{schema=1;owner=$Owner;pair=$Pair;scope='github-verified-home-controller-maintenance'}
        return ((ConvertTo-Json $expected -Compress) -ceq $raw)
    }catch{return $false}
}
function Get-CafeLocalControllerConsentIdentity([string]$Owner,[string]$Controller){
    if(-not (Test-CafeHomeHandoffOwner $Owner) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Owner not verified.'}
    $ctx=Get-CafeHomeSignInJournalContext
    $installed=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} (Join-Path $ctx.Root 'entry\CafeManagedUpdateHost.exe')
    if($installed -cne $Controller){throw 'Controller changed.'}
    $rec=Read-CafeGitHubHomeBootReceipt $ctx $Owner $Controller
    if($rec.schema -ne 3 -or -not $rec.autoUpdates){throw 'No verified Home enrollment.'}
    $policy=@{Owner=$Owner;Version=$rec.version;Controller=$Controller;Legacy=$rec.legacy}
    $journal=Read-CafeHomeSignInJournal $ctx $policy
    $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $Owner -ApprovedLegacyArgumentsSha256 $rec.legacy -AuthenticatedControllerSha256 $Controller -ExplicitConsent
    if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){throw 'Startup route changed.'}
    @{Context=$ctx;Pair=(Get-CafeControllerPairDigest $ctx)}
}
function Test-CafeLocalControllerMaintenanceConsent {
    param([Parameter(Mandatory)][string]$PairedUserSid,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256)
    try{
        $id=Get-CafeLocalControllerConsentIdentity $PairedUserSid $AuthenticatedControllerSha256
        return (Test-CafeLocalControllerConsentReceipt $id.Context $PairedUserSid $id.Pair)
    }catch{return $false}
}
function Set-CafeLocalControllerMaintenanceConsent {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Enable','Disable')][string]$Mode,
        [Parameter(Mandatory)][string]$PairedUserSid,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256)
    $activity=$null
    try{
        $id=Get-CafeLocalControllerConsentIdentity $PairedUserSid $AuthenticatedControllerSha256
        $path=Get-CafeLocalControllerConsentPath $id.Context
        if($Mode -ceq 'Enable' -and (Test-CafeLocalControllerConsentReceipt $id.Context $PairedUserSid $id.Pair)){return 'AlreadyEnabled'}
        if($Mode -ceq 'Disable' -and -not [IO.File]::Exists($path)){return 'AlreadyDisabled'}
        Add-Type -AssemblyName System.Windows.Forms
        $message=if($Mode -ceq 'Enable'){
            'Allow future independently GitHub-verified Home controller maintenance on this paired Windows account without a separate confirmation for each maintenance operation? The installer still checks the exact release, idle PC, unchanged pairing and startup route, and automatically restores the previous controller if a trial fails. This does not allow arbitrary commands or new remote access.'
        }else{'Turn off saved permission for Home controller maintenance? Normal Home Agent updates and pairing are unchanged.'}
        $answer=[Windows.Forms.MessageBox]::Show($message,'Cafe Home controller maintenance',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
        if($answer -ne [Windows.Forms.DialogResult]::Yes){return 'NotAuthorized'}
        $activity=Enter-CafeManagedActivityFence -Root $id.Context.Root
        if(-not $activity){return 'Deferred'}
        $fresh=Get-CafeLocalControllerConsentIdentity $PairedUserSid $AuthenticatedControllerSha256
        if($fresh.Pair -cne $id.Pair){return 'PairChanged'}
        $path=Get-CafeLocalControllerConsentPath $fresh.Context
        if($Mode -ceq 'Disable'){
            if([IO.File]::Exists($path)){[IO.File]::Delete($path)}
            return 'Disabled'
        }
        if([IO.File]::Exists($path)){return 'ExistingConsentNeedsDisable'}
        Publish-CafeControllerRebindFile $path (New-CafeLocalControllerConsent $fresh.Context $PairedUserSid $fresh.Pair)
        return 'Enabled'
    }catch{return 'ConsentNotChanged'}
    finally{if($activity){$activity.Dispose()}}
}

function Test-CafeControllerMaintenanceMatch($Context,$Review,[string]$ObservedRoute,[string]$Controller,$Commands=$null){
    if(-not $Commands){$Commands=Get-CafeControllerReviewCommands}
    if($Review.schema -ne 2 -or $Review.id -cnotmatch '\A[a-f0-9]{32}\z' -or
       $Review.items.Count -ne 4 -or $Review.route -cne $ObservedRoute -or
       $Review.items[0].after -cne $Controller -or $Review.pair -cnotmatch '\A[a-f0-9]{64}\z' -or
       (& $Commands.PairDigest $Context $Commands) -cne $Review.pair){return $false}
    $targets=& $Commands.Targets $Context 2
    for($i=0;$i -lt $targets.Count;$i++){
        $live=& $Commands.Hash (& $Commands.Read $targets[$i] 8MB)
        if($live -cne $Review.items[$i].after){return $false}
    }
    return $true
}

function Complete-CafeControllerMaintenance($Context,$Review,[string]$Route,[string]$Controller,[scriptblock]$StillOwns,[IO.FileStream]$Lock,$Diagnostic,$Commands) {
    # Keep the precise failing stage in shared state. Emit only from the
    # controller after the tray returns; logging cannot break finalization.
    $Diagnostic.Phase='Handoff'
    $v2=Join-Path $Context.Root 'github-home-controller-rebind.v2'
    $marker=Join-Path $Context.Root 'github-home-handoff.pending'
    if(-not $Lock.CanWrite -or $Lock.Name -ine (Join-Path $Context.Root 'github-home-handoff.lock')){
        $Diagnostic.Phase='HandoffLost'
        return $false
    }
    $Diagnostic.Phase='Route'
    if(-not (& $Commands.Gate $StillOwns)){
        $Diagnostic.Phase='StartupRouteChanged'
        return $false
    }
    if([IO.File]::Exists($marker)){
        $Diagnostic.Phase='HandoffPending'
        return $false
    }
    $Diagnostic.Phase='ReadReview'
    $fresh=& $Commands.ReadReview $Context $v2 $Commands $Diagnostic
    if($fresh.id -cne $Review.id){
        $Diagnostic.Phase='ReviewChanged'
        return $false
    }
    $Diagnostic.Phase='VerifyReviewFiles'
    if(-not (& $Commands.MatchReview $Context $fresh $Route $Controller $Commands)){
        $Diagnostic.Phase='ReviewedFilesOrPairChanged'
        return $false
    }
    $Diagnostic.Phase='ArchivePath'
    $archive=Join-Path $Context.Root ('github-home-controller-rebind-history-'+$Controller+'.v2')
    & $Commands.Assert $archive -MayBeMissing
    # Atomic create-only archive records this completed controller review.
    # Both the exact original v1 history and the exact v2 bytes survive.
    $Diagnostic.Phase='FinalRouteAndPair'
    if(-not (& $Commands.Gate $StillOwns) -or (& $Commands.PairDigest $Context $Commands) -cne $fresh.pair){
        $Diagnostic.Phase='FinalRouteOrPairChanged'
        return $false
    }
    $Diagnostic.Phase='ArchiveMove'
    [IO.File]::Move($v2,$archive)
    $Diagnostic.Phase='ArchiveCommitted'
    # The archive is the existing authenticated proof of a fresh health poll.
    # Automatic receipt completion runs with the live controller's already
    # held lock, after archive creation. If interrupted, keep the healthy
    # agent and blocked claim for exact archive-based recovery on next boot.
    if($Commands.ContainsKey('AutoConfirmation')){
        try{
            $autoResult=& $Commands.AutoConfirmation $Context $Lock $fresh $Route $Controller $StillOwns $Commands
            $Diagnostic.AutoSelection=if($autoResult -is [string] -and $autoResult -cin @('NoAutoClaim','AutoConfirmationCommitted',
                'AutoConfirmationLockLost','AutoConfirmationReviewMismatch','AutoConfirmationArchiveMismatch','AutoConfirmationClaimMismatch',
                'AutoConfirmationStageMismatch','AutoConfirmationSelectionMismatch','AutoConfirmationFinalGateRejected','AutoConfirmationRecoveryRequired')){
                $autoResult
            }else{'AutoConfirmationRecoveryRequired'}
        }catch{$Diagnostic.AutoSelection='AutoConfirmationRecoveryRequired'}
    }
    return $true
}
function Invoke-CafeControllerMaintenanceConfirmation($TrialState,[string]$CheckedVersion,[string]$CheckedSource,[string]$TrialNonce,[long]$PollUtcTicks,[int]$ProcessId){
    $TrialState.Diagnostic.Code='CallbackEntered'
    $TrialState.Diagnostic.Phase='TrialEvidence'
    $TrialState.Diagnostic.ExceptionType='None'
    $TrialState.Diagnostic.ExceptionCategory='None'
    $now=[DateTime]::UtcNow.Ticks
    if($TrialState.Confirmed -or $CheckedVersion -cne $TrialState.Version -or $CheckedSource -cne $TrialState.Source -or
       $TrialNonce -cne $TrialState.Nonce -or $ProcessId -ne $PID -or $PollUtcTicks -lt $TrialState.Start -or
       $PollUtcTicks -gt $now -or ($now-$PollUtcTicks) -gt [TimeSpan]::FromSeconds(30).Ticks){
        $TrialState.Diagnostic.Code='TrialEvidenceMismatch'

        return $false
    }
    try{
        $TrialState.Diagnostic.Phase='InvokeFinalizer'
        $finalized=& $TrialState.Finalizer $TrialState.Context $TrialState.Review $TrialState.Route $TrialState.Controller $TrialState.StillOwns $TrialState.Lock $TrialState.Diagnostic $TrialState.Commands
        if($finalized -isnot [bool] -or -not $finalized){
            $TrialState.Diagnostic.Code='FinalizationRejected'

            return $false
        }
        $TrialState.Confirmed=$true
        $TrialState.Diagnostic.Code='Confirmed'

        return $true
    }catch{
        $TrialState.Diagnostic.Code='ConfirmationException'
        $TrialState.Diagnostic.ExceptionType=$_.Exception.GetType().Name
        $TrialState.Diagnostic.ExceptionCategory=$_.CategoryInfo.Category.ToString()
        return $false
    }
}

# Capture distinct v3 review commands. A v2 archive never becomes a v3
# receipt and existing v2 verification remains unchanged.
function Get-CafeControllerCenterV3Commands {
    $commands=Get-CafeControllerReviewCommands
    $v3=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
    $read=& $v3 {Get-Command Read-CafeCenterV3Record -CommandType Function}
    $position=& $v3 {Get-Command Get-CafeCenterV3Position -CommandType Function}
    $gate=& $v3 {Get-Command Test-CafeCenterV3ReviewGate -CommandType Function}
    $targets=& $v3 {Get-Command Get-CafeCenterRebindV3Targets -CommandType Function}
    $commands.V3=$true
    $commands.V3RestoredMatch={param($c,$r,$route,$controller) return ($r.schema -eq 3 -and $r.items[0].before -ceq $controller -and (& $position $c.Root $r) -ceq 'AllOld' -and (& $gate $c.Root $r $r.owner $r.pair $route {$true}))}.GetNewClosure()
    $commands.ReadReview={param($c,$f,$x,$d) & $read $c.Root $f}.GetNewClosure()
    $commands.MatchReview={
        param($c,$r,$route,$controller,$x)
        return ($r.schema -eq 3 -and $r.items.Count -eq 6 -and $r.items[0].after -ceq $controller -and
            (& $position $c.Root $r) -ceq 'AllNew' -and (& $gate $c.Root $r $r.owner $r.pair $route {$true}))
    }.GetNewClosure()
    $commands.Targets={param($c,$version) if($version -eq 3){& $targets $c.Root}else{throw 'Expected v3 targets'}}.GetNewClosure()
    return $commands
}
function New-CafeControllerCenterV3MaintenanceTrial($Context,$ReviewContext,[string]$Version,[string]$Source,[scriptblock]$StillOwns,[IO.FileStream]$Lock){
    try{
        $commands=Get-CafeControllerCenterV3Commands
        $v3=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
        $commit=& $v3 {Get-Command Confirm-CafeCenterRebindV3 -CommandType Function}
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoConfirmation.psm1') -PassThru -DisableNameChecking
        $finalize=& $auto {Get-Command Complete-CafeControllerAutoConfirmedArchive -CommandType Function}
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $start=[DateTime]::UtcNow.Ticks
        $once=@{Confirmed=$false}
        $diagnostic=@{Code='CallbackNotInvoked';Phase='NotStarted';ExceptionType='None';ExceptionCategory='None';AutoSelection='Pending'}
        $confirm={
            param($v,$s,$n,[long]$t,[int]$p)
            $now=[DateTime]::UtcNow.Ticks
            if($once.Confirmed -or $v -cne $Version -or $s -cne $Source -or $n -cne $nonce -or
               $p -ne $PID -or $t -lt $start -or $t -gt $now -or ($now-$t) -gt [TimeSpan]::FromSeconds(30).Ticks -or
               -not (& $commands.Gate $StillOwns)){return $false}
            try{
                $result=& $commit $Context.Root $Lock $ReviewContext.CenterLock $ReviewContext.Owner $ReviewContext.Pair $ReviewContext.Route $ReviewContext.Controller $StillOwns
                if($result -cne 'V3ControllerConfirmed'){return $false}
                $once.Confirmed=$true
                try{
                    $diagnostic.AutoSelection=& $finalize $Context $Lock $ReviewContext.Review $ReviewContext.Route $ReviewContext.Controller $StillOwns $commands
                }catch{$diagnostic.AutoSelection='AutoConfirmationRecoveryRequired'}
                $diagnostic.Code='Confirmed';$diagnostic.Phase='ArchiveCommitted'
                $ReviewContext.CenterLock.Dispose()
                return $true
            }catch{return $false}
        }.GetNewClosure()
        return @{Nonce=$nonce;Confirm=$confirm;MaintenanceDiagnostic=$diagnostic}
    }catch{return}
}
# Exact V4 native trial/finalizer source. Does not alter the existing normal
# SignIn V4 pending refusal; actual proof producer/operational helper/one-use
# native start adapter must be independently completed before wiring.
function Get-CafeControllerCenterV4Commands([string]$Owner){
    $commands=Get-CafeControllerReviewCommands
    $v4=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
    $read=& $v4 {Get-Command Read-CafeCenterV4Journal -CommandType Function}
    $position=& $v4 {Get-Command Get-CafeCenterV4Position -CommandType Function}
    $gate=& $v4 {Get-Command Test-CafeCenterV4Gate -CommandType Function}
    $records=& $v4 {Get-Command Test-CafeCenterV4Records -CommandType Function}
    $targets=& $v4 {Get-Command Get-CafeCenterV4Targets -CommandType Function}
    $readBytes=$commands.Read
    $commands.V4=$true
    $commands.ReadReview={param($c,$f,$x) & $read $c.Root $Owner $f}.GetNewClosure()
    $commands.V4RestoredMatch={
        param($c,$r,$route,$controller)
        return ($r.schema -eq 4 -and $r.items.Count -eq 8 -and $r.items[0].before -ceq $controller -and
            (& $position $c.Root $r) -ceq 'AllOld' -and (& $gate $c.Root $r $r.owner $r.pair $route {$true} -Restore))
    }.GetNewClosure()
    $commands.MatchReview={
        param($c,$r,$route,$controller,$x)
        if($r.schema -ne 4 -or $r.items.Count -ne 8 -or $r.items[0].after -cne $controller -or
           (& $position $c.Root $r) -cne 'AllNew' -or -not (& $gate $c.Root $r $r.owner $r.pair $route {$true})){return $false}
        $p=& $targets $c.Root
        return (& $records $c.Root $r (& $readBytes $p[6] 64KB) (& $readBytes $p[7] 64KB))
    }.GetNewClosure()
    $commands.Targets={param($c,$version) if($version -eq 4){& $targets $c.Root}else{throw 'Expected strict v4 targets'}}.GetNewClosure()
    return $commands
}
function Test-CafeControllerV4ClaimWitness($Context,[IO.FileStream]$Lock,$Review,[string]$Route,[switch]$Restored){
    try{
        if(-not $Lock.CanWrite -or $Lock.Name -ine (Join-Path $Context.Root 'github-home-handoff.lock') -or $Review.schema -ne 4 -or
           $Review.compatibility.nativeClaim -cnotmatch '\A[a-f0-9]{32}\z'){return $false}
        $root=$Context.Root
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
        return (& $auto {
            param($root,$lock,$r,$route,$restored)
            Assert-CafeControllerStateLock $root $lock
            $id=$r.compatibility.nativeClaim
            $claim=Read-CafeControllerAutoRecord $root (Get-CafeControllerClaimPath $root) Intent
            $state=Read-CafeControllerAutoSelection $root $lock
            $stage=Read-CafeControllerAutoRecord $root (Join-Path $root ('github-home-controller-stage-used-'+$id+'.v1')) StageUsed
            $ack=Read-CafeControllerAutoRecord $root (Join-Path $root ('github-home-controller-ack-'+$id+'.v1')) MaintenanceAck
            if($claim.Id -cne $id -or $claim.Owner -cne $r.owner -or $claim.Pair -cne $r.pair -or
               $claim.CurrentSha -cne $r.items[0].before -or $claim.CandidateSha -cne $r.items[0].after -or $claim.Selection -cne $r.items[3].before -or
               $claim.CandidateVersion -cne $r.compatibility.controller.version -or $claim.CandidateSource -cne $r.compatibility.controller.source -or
               $claim.Route -cne (& $script:Core {param($x) Get-CafeManagedSHA ([Text.Encoding]::UTF8.GetBytes($x))} $route) -or
               $stage.Schema -ne 1 -or $ack.Schema -ne 1 -or $stage.Id -cne $id -or $ack.Id -cne $id -or
               $stage.Owner -cne $claim.Owner -or $ack.Owner -cne $claim.Owner -or $stage.Pair -cne $claim.Pair -or $ack.Pair -cne $claim.Pair -or
               $stage.Previous -cne $claim.CurrentSha -or $ack.Controller -cne $claim.CurrentSha -or $stage.Candidate -cne $claim.CandidateSha -or $ack.Candidate -cne $claim.CandidateSha -or
               $ack.Reason -cne 'ControllerMaintenance' -or $ack.Accepted -lt $claim.Issued -or $stage.Started -lt $ack.Accepted -or
               $stage.Started -gt ($claim.Issued+[TimeSpan]::FromMinutes(5).Ticks)){return $false}
            $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
            try{if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $identity.User.Value -cne $claim.Owner){return $false}}finally{$identity.Dispose()}
            return ($state.Schema -eq 1 -and $state.Owner -ceq $claim.Owner -and $state.Pair -ceq $claim.Pair -and $state.Digest -ceq $claim.CurrentSha -and
                $state.Version -ceq $claim.CurrentVersion -and $state.SourceSha -ceq $claim.CurrentSource -and [version]$claim.CandidateVersion -gt [version]$claim.CurrentHigh -and
                $state.High -ceq $claim.CandidateVersion -and $state.Pending -and $state.Pending.Id -ceq $id -and $state.Pending.Digest -ceq $claim.CandidateSha -and
                $state.Pending.Version -ceq $claim.CandidateVersion -and $state.Pending.Source -ceq $claim.CandidateSource)
        } $root $Lock $Review $Route ([bool]$Restored))
    }catch{return $false}
}
function New-CafeControllerCenterV4MaintenanceTrial($Context,$ReviewContext,[string]$Version,[string]$Source,[scriptblock]$StillOwns,[IO.FileStream]$Lock,[switch]$Restored){
    try{
        if(-not $ReviewContext -or -not (Test-CafeControllerV4ClaimWitness $Context $Lock $ReviewContext.Review $ReviewContext.Route -Restored:$Restored)){return}
        $commands=Get-CafeControllerCenterV4Commands $ReviewContext.Owner
        $v4=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
        $commit=& $v4 {Get-Command Confirm-CafeCenterV4Review -CommandType Function}
        $bootReview=& $v4 {Get-Command Test-CafeCenterV4BootReview -CommandType Function}
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoConfirmation.psm1') -PassThru -DisableNameChecking
        $finalize=& $auto {Get-Command Complete-CafeControllerAutoConfirmedArchive -CommandType Function}
        $claimCheck=Get-Command Test-CafeControllerV4ClaimWitness -CommandType Function
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $started=[DateTime]::UtcNow.Ticks;$once=@{Done=$false}
        $restoring=[bool]$Restored
        if(-not $restoring -and -not (& $bootReview $Context.Root $Lock $ReviewContext.CenterLock $ReviewContext.Owner $ReviewContext.Pair $ReviewContext.Route $ReviewContext.Controller $StillOwns)){return}
        if($restoring -and -not (& $commands.V4RestoredMatch $Context $ReviewContext.Review $ReviewContext.Route $ReviewContext.Controller)){return}
        $confirm={
            param($v,$s,$n,[long]$t,[int]$p)
            $now=[DateTime]::UtcNow.Ticks
            if($once.Done -or $v -cne $Version -or $s -cne $Source -or $n -cne $nonce -or $p -ne $PID -or
               $t -lt $started -or $t -gt $now -or ($now-$t) -gt [TimeSpan]::FromSeconds(30).Ticks -or
               -not(& $commands.Gate $StillOwns) -or -not(& $claimCheck $Context $Lock $ReviewContext.Review $ReviewContext.Route -Restored:$restoring)){return $false}
            try{
                if(-not $restoring){
                    $result=& $commit $Context.Root $Lock $ReviewContext.CenterLock $ReviewContext.Owner $ReviewContext.Pair $ReviewContext.Route $ReviewContext.Controller $StillOwns
                    if($result -cne 'V4ControllerConfirmedReviewOnly'){return $false}
                }
                $expected=if($restoring){'AutoRestorationCommitted'}else{'AutoConfirmationCommitted'}
                $done=& $finalize $Context $Lock $ReviewContext.Review $ReviewContext.Route $ReviewContext.Controller $StillOwns $commands -Restored:$restoring
                if($done -cne $expected){return $false}
                $once.Done=$true;$ReviewContext.CenterLock.Dispose()
                return $true
            }catch{return $false}
        }.GetNewClosure()
        return @{Nonce=$nonce;Confirm=$confirm}
    }catch{return}
}
# Private startup dispatch for the future exact native task. The caller
# supplies the already authenticated retained runtime and route. This
# function neither selects a runtime nor grants permission for maintenance.
# Normal SignIn remains fail-closed until the separately reviewed native
# operational helper and independent companion selection producer exist.
function Open-CafeControllerV4StartupTrial($Context,[IO.FileStream]$Lock,[string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,
    [string]$Version,[string]$Source,[scriptblock]$StillOwns){
    $center=$null;$keep=$false
    try{
        if(-not $Lock.CanWrite -or $Lock.Name -ine (Join-Path $Context.Root 'github-home-handoff.lock') -or
           -not(Test-CafeHomeHandoffOwner $Owner) -or -not(Test-CafeHomeSignInGate $StillOwns) -or
           $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Source -cnotmatch '\A[a-f0-9]{40}\z'){return}
        $root=$Context.Root;$commands=Get-CafeControllerCenterV4Commands $Owner
        $claim=Read-CafeAutoControllerClaimForRecovery $Context $commands
        if(-not $claim -or $claim.Owner -cne $Owner -or $claim.Pair -cne $Pair -or
           (Get-CafeControllerPairDigest $Context) -cne $Pair){return}
        foreach($leaf in @('github-home-controller-rebind.v2','github-home-controller-rebind.v3')){
            $p=Join-Path $root $leaf;& $commands.Assert $p -MayBeMissing
            if([IO.File]::Exists($p) -or [IO.Directory]::Exists($p)){return}
        }
        $journal=Join-Path $root 'github-home-controller-rebind.v4'
        $marker=Join-Path $root 'github-home-handoff.pending'
        foreach($p in @($journal,$marker)){
            & $commands.Assert $p -MayBeMissing
            if([IO.Directory]::Exists($p)){return}
        }
        $centerPath=Join-Path ([IO.Path]::GetDirectoryName($root)) 'ControlCenter\install.lock'
        & $commands.Assert $centerPath
        $center=[IO.FileStream]::new($centerPath,'Open','ReadWrite','None')
        # A candidate may enter only from the exact staged journal and
        # matching pending marker. An old runtime may enter only through
        # the exact completed restoration archive, never a partial set.
        # Archive/marker interruption remains recovery required and does
        # not silently enter ordinary startup.
        $restoring=$false
        if([IO.File]::Exists($journal)){
            if(-not [IO.File]::Exists($marker) -or $Controller -cne $claim.CandidateSha){return}
            $review=& $commands.ReadReview $Context $journal $commands
        }elseif(-not [IO.File]::Exists($marker) -and $Controller -ceq $claim.CurrentSha){
            $restoring=$true
            $archive=Join-Path $root ('github-home-controller-restored-'+$claim.CandidateSha+'.v4')
            & $commands.Assert $archive
            $review=& $commands.ReadReview $Context $archive $commands
        }else{return}
        if($review.owner -cne $Owner -or $review.pair -cne $Pair -or $review.route -cne $Route -or
           $review.compatibility.nativeClaim -cne $claim.Id){return}
        $rc=@{Review=$review;CenterLock=$center;Owner=$Owner;Pair=$Pair;Route=$Route;Controller=$Controller}
        $trial=New-CafeControllerCenterV4MaintenanceTrial $Context $rc $Version $Source $StillOwns $Lock -Restored:$restoring
        if(-not $trial){return}
        $keep=$true
        return @{CenterReview=$rc;UpdateTrial=$trial;ControllerReview=$true;AutoRestoreReview=$restoring}
    }catch{return}
    finally{if($center -and -not $keep){$center.Dispose()}}
}

# A previously authenticated exact V4 archive can finish a claim whose
# selection commit or claim move was interrupted. Pending marker still
# requires a new authenticated health witness through the distinct path.
function Repair-CafeControllerV4AutoArchive($Context,[IO.FileStream]$Lock,[string]$Route,[string]$Controller,[scriptblock]$StillOwns,[switch]$Restored){
    $center=$null
    try{
        $root=$Context.Root;$commands=Get-CafeControllerReviewCommands
        if(-not $Lock.CanWrite -or $Lock.Name -ine (Join-Path $root 'github-home-handoff.lock') -or
           -not(& $commands.Gate $StillOwns)){return 'AutoConfirmationRecoveryRequired'}
        foreach($leaf in @('github-home-controller-rebind.v4','github-home-handoff.pending')){
            $p=Join-Path $root $leaf;& $commands.Assert $p -MayBeMissing
            if([IO.File]::Exists($p) -or [IO.Directory]::Exists($p)){return 'AutoConfirmationRecoveryRequired'}
        }
        $claim=Read-CafeAutoControllerClaimForRecovery $Context $commands
        if(-not $claim){return 'NoAutoClaim'}
        $commands=Get-CafeControllerCenterV4Commands $claim.Owner
        $centerPath=Join-Path ([IO.Path]::GetDirectoryName($root)) 'ControlCenter\install.lock'
        & $commands.Assert $centerPath
        $center=[IO.FileStream]::new($centerPath,'Open','ReadWrite','None')
        $archive=Join-Path $root $(if($Restored){'github-home-controller-restored-'+$claim.CandidateSha+'.v4'}else{'github-home-controller-rebind-history-'+$Controller+'.v4'})
        & $commands.Assert $archive
        $review=& $commands.ReadReview $Context $archive $commands
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoConfirmation.psm1') -PassThru -DisableNameChecking
        $finalize=& $auto {Get-Command Complete-CafeControllerAutoConfirmedArchive -CommandType Function}
        return (& $finalize $Context $Lock $review $Route $Controller $StillOwns $commands -Restored:$Restored)
    }catch{return 'AutoConfirmationRecoveryRequired'}finally{if($center){$center.Dispose()}}
}
function New-CafeControllerMaintenanceTrial($Context,$Review,[string]$Route,[string]$Controller,[string]$Version,[string]$Source,[scriptblock]$StillOwns,[IO.FileStream]$Lock){
    # Capture the private FunctionInfo itself, just like the working runtime
    # update callback. The tray script need not resolve a module or function.
    $confirmationCommand=$ExecutionContext.InvokeCommand.GetCommand('Invoke-CafeControllerMaintenanceConfirmation',[Management.Automation.CommandTypes]::Function)
    $finalizerCommand=$ExecutionContext.InvokeCommand.GetCommand('Complete-CafeControllerMaintenance',[Management.Automation.CommandTypes]::Function)
    if(-not $confirmationCommand -or -not $finalizerCommand){throw 'Maintenance confirmation command unavailable.'}
    $maintenanceDiagnostic=@{Code='CallbackNotInvoked';Phase='NotStarted';ExceptionType='None';ExceptionCategory='None';AutoSelection='NotPending'}
    $commands=Get-CafeControllerReviewCommands
    $claimPath=Join-Path $Context.Root 'github-home-controller-claim.v1'
    & $commands.Assert $claimPath -MayBeMissing
    if([IO.File]::Exists($claimPath)){
        $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoConfirmation.psm1') -DisableNameChecking -PassThru
        $commands.AutoConfirmation=& $auto {Get-Command Complete-CafeControllerAutoConfirmedArchive -CommandType Function}
        if($commands.AutoConfirmation -isnot [Management.Automation.FunctionInfo]){throw 'Automatic confirmation command unavailable.'}
    }
    $maintenanceState=@{Context=$Context;Review=$Review;Route=$Route;Controller=$Controller;Version=$Version;Source=$Source
        StillOwns=$StillOwns;Lock=$Lock;Nonce=([guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N'))
        Start=[DateTime]::UtcNow.Ticks;Confirmed=$false;Diagnostic=$maintenanceDiagnostic;Finalizer=$finalizerCommand;Commands=$commands}
    $confirm={
        param([string]$CheckedVersion,[string]$CheckedSource,[string]$TrialNonce,[long]$PollUtcTicks,[int]$ProcessId)
        $maintenanceState.Diagnostic.Code='CallbackDispatched'
        try{
            $answer=& $confirmationCommand $maintenanceState $CheckedVersion $CheckedSource $TrialNonce $PollUtcTicks $ProcessId
            if($answer -isnot [bool]){
                $maintenanceState.Diagnostic.Code='CallbackNonBoolean'
                return $false
            }
            return $answer
        }catch{
            $maintenanceState.Diagnostic.Code='CallbackInvocationException'
            return $false
        }
    }.GetNewClosure()
    @{Nonce=$maintenanceState.Nonce;Confirm=$confirm;MaintenanceDiagnostic=$maintenanceDiagnostic}
}
function Protect-CafeControllerRebindRecovery($Context,$State) {
    Add-Type -AssemblyName System.Security
    $entropy=$script:Utf8.GetBytes('CafeGitHubHomeControllerRebind-v1|'+$Context.Root.ToUpperInvariant())
    $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $State -Depth 5 -Compress))
    [Security.Cryptography.ProtectedData]::Protect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
}

function Write-CafeControllerRebindFile([string]$Path,[byte[]]$Bytes) {
    $f=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}

function Publish-CafeControllerRebindFile([string]$Path,[byte[]]$Bytes) {
    $temp=Join-Path ([IO.Path]::GetDirectoryName($Path)) ('.rebind-'+[guid]::NewGuid().ToString('N'))
    try{
        Write-CafeControllerRebindFile $temp $Bytes
        [IO.File]::Move($temp,$Path)
    }finally{[IO.File]::Delete($temp)}
}

function Set-CafeControllerRebindFile([string]$Path,[byte[]]$Bytes,[string]$Expected) {
    $core=$script:Core
    $temp=Join-Path ([IO.Path]::GetDirectoryName($Path)) ('.rebind-'+[guid]::NewGuid().ToString('N'))
    Write-CafeControllerRebindFile $temp $Bytes
    try{
        $current=& $core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $Path
        if($current -cne $Expected){throw 'The installed Home file changed.'}
        [IO.File]::Replace($temp,$Path,[NullString]::Value)
    }finally{[IO.File]::Delete($temp)}
}

function Restore-CafeControllerRebindFileSet($Context,[scriptblock]$Gate,[string]$ObservedRoute,[string]$PreviousController) {
    if(-not (Test-CafeHomeSignInGate $Gate)){return 'Deferred'}
    $marker=Join-Path $Context.Root 'github-home-handoff.pending'
    $v2=Join-Path $Context.Root 'github-home-controller-rebind.v2'
    $core=$script:Core
    try{
        & $core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $v2
        $version=if([IO.File]::Exists($v2)){2}else{1}
        $targets=Get-CafeControllerRebindTargets $Context $version
        $recovery=Join-Path $Context.Root ('github-home-controller-rebind.v'+$version)
        $state=Read-CafeControllerRebindRecovery $Context $recovery
        if($state.schema -ne $version -or $state.id -cnotmatch '\A[a-f0-9]{32}\z' -or $state.items.Count -ne $targets.Count -or $state.route -cne $ObservedRoute -or ($PreviousController -and $state.items[0].before -cne $PreviousController)){return 'RecoveryRequired'}
        $markerText='controller-rebind:'+$state.id
        & $core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $marker
        $present=[IO.File]::Exists($marker)
        if($present -and $script:Utf8.GetString((& $core {param($p) ,(Read-CafeManagedBytes $p 256)} $marker)) -cne $markerText){return 'RecoveryRequired'}
        $rows=@(for($i=0;$i -lt $targets.Count;$i++){
            $r=$state.items[$i]
            $old=[Convert]::FromBase64String($r.old)
            $oldDigest=& $core {param($b) Get-CafeManagedSHA $b} $old
            $live=& $core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $targets[$i]
            if($oldDigest -cne $r.before -or $live -cnotin @($r.before,$r.after)){throw 'Unexpected installed file during recovery.'}
            @{Bytes=$old;Live=$live;Before=$r.before}
        })
        if(-not (Test-CafeHomeSignInGate $Gate)){return 'Deferred'}
        if(-not $present){Publish-CafeControllerRebindFile $marker ($script:Utf8.GetBytes($markerText))}
        for($i=0;$i -lt $targets.Count;$i++){
            if(-not (Test-CafeHomeSignInGate $Gate)){return 'RecoveryRequired'}
            if($rows[$i].Live -cne $rows[$i].Before){Set-CafeControllerRebindFile $targets[$i] $rows[$i].Bytes $rows[$i].Live}
        }
        # Keep exact restoration evidence only if the protected automatic
        # claim binds this specific old/new/pair/route and prior selected bytes.
        # Normal manual restore remains unchanged, even if auto evidence fails.
        if($version -eq 2){
            $claimPath=Join-Path $Context.Root 'github-home-controller-claim.v1'
            if([IO.File]::Exists($claimPath)){
                try{
                    $commands=Get-CafeControllerReviewCommands
                    $claim=Read-CafeAutoControllerClaimForRecovery $Context $commands
                    if($claim -and $claim.CurrentSha -ceq $state.items[0].before -and
                       $claim.CandidateSha -ceq $state.items[0].after -and $claim.Pair -ceq $state.pair -and
                       $claim.Selection -ceq $state.items[3].before -and
                       $claim.Route -ceq (& $commands.Hash ($script:Utf8.GetBytes($ObservedRoute)))){
                        $archive=Join-Path $Context.Root ('github-home-controller-restored-'+$claim.CandidateSha+'.v2')
                        & $commands.Assert $archive -MayBeMissing
                        $exact=& $commands.Read $recovery 14MB
                        if([IO.File]::Exists($archive)){
                            if((& $commands.Hash (& $commands.Read $archive 14MB)) -cne (& $commands.Hash $exact)){throw 'Conflicting restoration evidence.'}
                        }else{Publish-CafeControllerRebindFile $archive $exact}
                    }
                }catch{Write-CafeHomeControllerMaintenanceDiagnostic $Context Restore AutoEvidence RecoveryRequired $_}
            }
        }
        [IO.File]::Delete($marker)
        [IO.File]::Delete($recovery)
        return 'PreviousControllerRestored'
    }catch{Write-CafeHomeControllerMaintenanceDiagnostic $Context Restore RestoreFiles RecoveryRequired $_;return 'RecoveryRequired'}
}

function Protect-CafeGitHubHomeBootRecord($Context,$Record) {
    Add-Type -AssemblyName System.Security
    $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Record -Compress))
    $entropy=$script:Utf8.GetBytes('CafeGithubHomeBoot-v1|'+$Context.Root.ToUpperInvariant())
    [Security.Cryptography.ProtectedData]::Protect($clear,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
}

function Write-CafeGitHubHomeBootReceipt($Context,$Policy,$Slot) {
    if($Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Slot.Version -cne $Policy.Version -or
       $Slot.SourceSha -cne $Policy.ApprovedSourceSha){throw 'Only the verified held Home slot can be committed.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $enrollment=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
    if($Policy.VerifierPath -ine (Join-Path $enrollment 'gh.exe') -or $Policy.TrustedRootPath -ine (Join-Path $enrollment 'trusted-root.jsonl')){
        throw 'Refusing to enroll trust from the release directory.'
    }
    Add-Type -AssemblyName System.Security
    if($Policy.ApprovedLegacyArgumentsSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing verified legacy route digest.'}
    $record=[ordered]@{schema=2;owner=$Policy.PairedUserSid;controller=$Policy.AuthenticatedControllerSha256;version=$Policy.Version
        legacy=$Policy.ApprovedLegacyArgumentsSha256
        minimumVersion=$Policy.MinimumVersion;source=$Policy.ApprovedSourceSha;verifierPath=$Policy.VerifierPath
        rootPath=$Policy.TrustedRootPath;verifier=$Policy.IndependentVerifierSha256;root=$Policy.IndependentRootSha256}
    if($Policy.ContainsKey('AllowAutomaticHomeUpdates') -and $Policy.AllowAutomaticHomeUpdates -eq $true){
        $record.schema=3;$record.autoUpdates=$true
    }
    $bytes=[byte[]](Protect-CafeGitHubHomeBootRecord $Context $record)
    $file=Join-Path $Context.Root 'github-home-active.v1'
    $temp=Join-Path $Context.Root ('.github-home-active-'+[guid]::NewGuid().ToString('N'))
    $stream=[IO.FileStream]::new($temp,'CreateNew','Write','None')
    try{
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        # No overwrite of an existing installation or recovery.
        [IO.File]::Move($temp,$file)
    }finally{[IO.File]::Delete($temp)}
}

function Read-CafeGitHubHomeBootReceipt($Context,[string]$Owner,[string]$Controller) {
    Add-Type -AssemblyName System.Security
    $path=Join-Path $Context.Root 'github-home-active.v1'
    $bytes=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $path
    $entropy=$script:Utf8.GetBytes('CafeGithubHomeBoot-v1|'+$Context.Root.ToUpperInvariant())
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $raw=$script:Utf8.GetString($clear)
    $record=ConvertFrom-Json -InputObject $raw
    $canonical=[ordered]@{schema=2;owner=$Owner;controller=$Controller;version=$record.version;legacy=$record.legacy;minimumVersion=$record.minimumVersion
        source=$record.source;verifierPath=$record.verifierPath;rootPath=$record.rootPath;verifier=$record.verifier;root=$record.root}
    if($record.schema -eq 3 -and $record.PSObject.Properties['autoUpdates'] -and $record.autoUpdates -is [bool] -and $record.autoUpdates){
        $canonical.schema=3;$canonical.autoUpdates=$true
    }
    if((ConvertTo-Json -InputObject $canonical -Compress) -cne $raw -or
       $record.source -isnot [string] -or $record.source -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Wrong committed Home release identity.'}
    foreach($field in @('legacy','verifier','root')){
        if($record.$field -isnot [string] -or $record.$field -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid committed Home trust digest.'}
    }
    foreach($field in @('version','minimumVersion')){
        if($record.$field -isnot [string]){throw 'Invalid committed Home version.'}
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $record.$field
    }
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $enrollment=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
    if($record.verifierPath -isnot [string] -or $record.rootPath -isnot [string] -or
       $record.verifierPath -ine (Join-Path $enrollment 'gh.exe') -or $record.rootPath -ine (Join-Path $enrollment 'trusted-root.jsonl')){
        throw 'Committed Home verifier must be in its independent enrollment directory.'
    }
    return $canonical
}

function Select-CafeStarterEnrollmentTraceCode($Value,[string[]]$Allowed){
    if($Value -is [string]){
        foreach($literal in $Allowed){if([string]::Equals($Value,$literal,[StringComparison]::Ordinal)){return $literal}}
    }
    return 'Unclassified'
}
function Write-CafeStarterEnrollmentTrace($Context,[string]$Operation,[hashtable]$Trace){
    # Deliberately allowlist each field, not just its grammar. No raw exception,
    # Authorization, response body, URL, owner/pair/nonce or receipt can enter logs.
    if($null -eq $Trace){return}
    $phase=Select-CafeStarterEnrollmentTraceCode $Trace.Phase @('LocalGate','TransportModule','OwnerGate','PairGate','Endpoint','ChallengeTransport','ChallengeProof','CommitTransport','CommitReply','NativeActivation','TaskRegistration')
    $reason=Select-CafeStarterEnrollmentTraceCode $Trace.Reason @('LocalAuthorityRejected','TransportUnavailable','OwnerUnavailable','PairUnavailable','OriginRejected','ReplyBoundsOrDeadline','InvalidProofShape','FreshPrivateProofRejected','CommitReplyUnconfirmed','ActivationUnconfirmed','RegistrationUnconfirmed','Accepted','challenge_shape','challenge_owner_route','challenge_topology','commit_shape','commit_owner_route','commit_approval','commit_topology','commit_registration')
    $transport=Select-CafeStarterEnrollmentTraceCode $Trace.Transport @('NotStarted','RequestSetup','RequestStream','RequestWrite','ResponseWait','ResponseHeaders','ResponseRead','ResponseComplete')
    $http=Select-CafeStarterEnrollmentTraceCode $Trace.HttpClass @('NotObserved','Timeout','Http200','Http401','Http403','Http409','Http3xx','Http4xx','Http5xx','HttpOther')
    Write-CafeHomeControllerMaintenanceDiagnostic $Context $Operation ('Enrollment'+$phase) $reason
    Write-CafeHomeControllerMaintenanceDiagnostic $Context $Operation ('Enrollment'+$transport) $http
}
function Write-CafeHomeControllerMaintenanceDiagnostic($Context,[string]$Operation,[string]$Step,[string]$Code,$Failure=$null,[string]$PhaseFunction=''){
    # Only fixed stage/reason codes, never exception text, arguments, tokens,
    # protected receipts, pairing contents, URLs or command lines.
    $safe=@($Operation,$Step,$Code)
    if($safe.Where({$_ -cnotmatch '\A[A-Za-z0-9_.-]{1,100}\z'}).Count){return}
    $detail=''
    if($Failure){
        $type=$Failure.Exception.GetType().Name
        $category=$Failure.CategoryInfo.Category.ToString()
        if($type -cmatch '\A[A-Za-z0-9_.-]{1,100}\z'){$detail+=' exception='+$type}
        if($category -cmatch '\A[A-Za-z]{1,40}\z'){$detail+=' category='+$category}
        $functionPattern='\A(?:Get|New|Read|Write|Invoke|Test|Open|Complete|Set|Protect|Publish|Use|Restore|Install|Request|Connect|Clear|Enter|Start|Add|Format)-Cafe[A-Za-z0-9]{1,90}\z'
        if($PhaseFunction -cmatch $functionPattern){$detail+=' function='+$PhaseFunction}
        try{
            $invocation=$Failure.InvocationInfo
            if($invocation){
                $name=$invocation.MyCommand.Name
                if(-not $PhaseFunction -and $name -cmatch $functionPattern){$detail+=' function='+$name}
                $sourceLine=[int]$invocation.ScriptLineNumber
                if($sourceLine -gt 0 -and $sourceLine -le 20000){$detail+=' line='+$sourceLine}
            }
        }catch{}
    }
    $line=('{0:o} {1} {2} {3}{4}' -f [DateTime]::UtcNow,$Operation,$Step,$Code,$detail)
    Write-Information $line -InformationAction Continue
    try{
        $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed'
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $Context.Root -ine $root){return}
        $path=Join-Path $root 'controller-maintenance.log'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        $file=[IO.FileStream]::new($path,'OpenOrCreate','Write','Read')
        try{
            if($file.Length -gt 256KB){return}
            $null=$file.Seek(0,[IO.SeekOrigin]::End)
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes($line+[Environment]::NewLine)
            $file.Write($bytes,0,$bytes.Length);$file.Flush()
        }finally{$file.Dispose()}
    }catch{} # A logging failure must not change transaction behavior.
}

function New-CafeHomeControllerRebindIdleGate($Context,$Route,[string]$Observed,$Sessions,$Life,[string]$OwnerSid,$Diagnostic){
    # Capture FunctionInfo objects before GetNewClosure. A private module
    # function name alone cannot be resolved from the closure's module.
    $idleCommand=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeManagedCS2Idle',[Management.Automation.CommandTypes]::Function)
    $desktopCommand=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeGitHubHomeDesktopFree',[Management.Automation.CommandTypes]::Function)
    return {
        try{
            $Diagnostic.Reason='CS2Running'
            if(-not (& $idleCommand)){return $false}
            $Diagnostic.Reason='DesktopBusyOrRecoveryPending'
            if(-not (& $desktopCommand $Context.Root)){return $false}
            $Diagnostic.Reason='InteractiveSessionNotVerified'
            if((& $Sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
            $Diagnostic.Reason='SignInRouteChanged'
            if((& $Route.ReadRoute 'SignIn') -cne $Observed){return $false}
            $Diagnostic.Reason='AgentNotIdle'
            if(-not (& $Life {param($sid) Test-CafeInitialOwnerAgentGates $sid} $OwnerSid)){return $false}
            $Diagnostic.Reason='Ready'
            return $true
        }catch{$Diagnostic.Reason='GateException';$Diagnostic.Failure=$_;return $false}
    }.GetNewClosure()
}

function Test-CafeControllerReplacementPreservesStarter([string]$Root,[string]$Owner){
    # Dormant pending and accepted receipts, as well as enrolled Starter
    # journals, include the exact controller SHA. Until their own atomic
    # rebind exists, preserve them rather than stranding authenticated state.
    $starterRoot=Join-Path $Root 'HomeStarter'
    try{
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $starterRoot
        if(& $script:Core {param($p) Test-CafeManagedExists $p} $starterRoot){
            # A lone accepted slot, partial state, Off marker or unknown
            # inventory is not an empty Starter. No traversal or mutation.
            if(@([IO.Directory]::EnumerateFileSystemEntries($starterRoot)|Select-Object -First 1).Count){return $false}
        }
    }catch{return $false}
    if(-not $Owner){$Owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
    $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
    if(-not (& $state {param($r,$o) Test-CafeStarterRetirementHistory $r $o} $Root $Owner)){return $false}
    return $true
}
function Invoke-CafePublishedHomeControllerRebind {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidateSet('Stage','Restore')][string]$Operation,
        [Parameter(Mandatory)][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PreviousControllerSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
        [Parameter(Mandatory)][string]$BaselineVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$BaselineSource,
        [hashtable]$VerifiedController,
        [ValidatePattern('\A[a-f0-9]{32}\z')][string]$AutomaticMaintenanceClaimId,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       -not (Test-CafeHomeHandoffOwner $PairedUserSid)){return 'NotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('Existing paired Home controller',$Operation)){return 'NotAuthorized'}
    $fence=$null;$handoff=$null;$slot=$null;$context=$null;$step='Context'
    $gateStatus=@{Reason='NotChecked';Failure=$null}
    try{
        $context=Get-CafeHomeSignInJournalContext
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Ready'
        $step='Handoff'
        $lockPath=Join-Path $context.Root 'github-home-handoff.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockPath
        try{$handoff=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')}
        catch [IO.IOException]{Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'QuitHomeTrayLocallyFirst' $_;return 'QuitHomeTrayLocallyFirst'}
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Acquired'
        $v4Barrier=Join-Path $context.Root 'github-home-controller-rebind.v4'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $v4Barrier
        if([IO.File]::Exists($v4Barrier) -or [IO.Directory]::Exists($v4Barrier)){return 'RecoveryRequired'}
        $step='ActivityFence'
        $fence=Enter-CafeManagedActivityFence -Root $context.Root
        if(-not $fence){Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'ActivityBusy';return 'Deferred'}
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Acquired'
        $step='SignInRoute'
        $route=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $PairedUserSid -ApprovedLegacyArgumentsSha256 $ApprovedLegacyArgumentsSha256 -AuthenticatedControllerSha256 $PreviousControllerSha256 -ExplicitConsent
        $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        $life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
        $observed=& $route.ReadRoute 'SignIn'
        if(-not $observed){Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'RouteNotVerified';return 'Deferred'}
        $step='IdleGate'
        $gate=New-CafeHomeControllerRebindIdleGate $context $route $observed $sessions $life $PairedUserSid $gateStatus
        if(-not (Test-CafeHomeSignInGate $gate)){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step $gateStatus.Reason $gateStatus.Failure
            return 'Deferred'
        }
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Ready'
        if($Operation -ceq 'Restore'){
            $step='RestoreFileSet'
            $v3path=Join-Path $context.Root 'github-home-controller-rebind.v3'
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $v3path
            if([IO.File]::Exists($v3path)){
                $commands=Get-CafeControllerCenterV3Commands
                $v2path=Join-Path $context.Root 'github-home-controller-rebind.v2'
                & $commands.Assert $v2path -MayBeMissing
                if([IO.File]::Exists($v2path)){return 'RecoveryRequired'}
                $claim=Read-CafeAutoControllerClaimForRecovery $context $commands
                $review=& $commands.ReadReview $context $v3path $commands
                $pair=Get-CafeControllerPairDigest $context
                if(-not $claim -or $claim.Owner -cne $PairedUserSid -or $claim.Pair -cne $pair -or
                   $claim.CurrentSha -cne $PreviousControllerSha256 -or $claim.CandidateSha -cne $review.items[0].after){return 'RecoveryRequired'}
                $centerPath=Join-Path ([IO.Path]::GetDirectoryName($context.Root)) 'ControlCenter\install.lock'
                & $commands.Assert $centerPath
                $center=[IO.FileStream]::new($centerPath,'Open','ReadWrite','None')
                try{
                    $v3=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
                    $restored=& $v3 {param($r,$h,$c,$o,$p,$route,$prev,$g) Restore-CafeCenterRebindV3 $r $h $c $o $p $route $prev $g} $context.Root $handoff $center $PairedUserSid $pair $observed $PreviousControllerSha256 $gate
                    if($restored -ceq 'V3PreviousControllerRestored'){return 'PreviousControllerRestored'}
                    return 'RecoveryRequired'
                }finally{$center.Dispose()}
            }
            $result=Restore-CafeControllerRebindFileSet $context $gate $observed $PreviousControllerSha256
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step $result
            if($gateStatus.Reason -cne 'Ready'){Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation 'IdleGate' $gateStatus.Reason $gateStatus.Failure}
            return $result
        }
        $step='StartupPreference'
        $startup=Get-CafeCommittedGitHubHomeStartupPreference -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $PreviousControllerSha256
        if($startup -cne 'Enabled'){Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'EnableHomeStartupFirst';return 'EnableHomeStartupFirst'}
        $step='StarterBinding'
        if(-not (Test-CafeControllerReplacementPreservesStarter $context.Root $PairedUserSid)){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'StarterRebindRequired'
            return 'StarterRebindRequired'
        }
        $step='Candidate'
        if(-not $VerifiedController -or $VerifiedController.Status -cne 'HomeControllerProofVerified' -or
           $VerifiedController.ControllerSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           $VerifiedController.ImageBytes -isnot [byte[]]){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'ControllerNotVerified';return 'ControllerNotVerified'
        }
        $step='Enrollment'
        $record=Read-CafeGitHubHomeBootReceipt $context $PairedUserSid $PreviousControllerSha256
        if($record.version -cne $BaselineVersion -or $record.source -cne $BaselineSource -or
           $record.legacy -cne $ApprovedLegacyArgumentsSha256){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'EnrollmentChanged';return 'EnrollmentChanged'
        }
        if($record.schema -eq 3 -and ($VerifiedController.MaintenanceV2 -isnot [bool] -or -not $VerifiedController.MaintenanceV2)){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'ControllerMaintenanceCapabilityMissing';return 'ControllerMaintenanceCapabilityMissing'
        }
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Verified'
        $step='Plan'
        $plan=New-CafeGitHubHomeControllerRebindPlan $context $PairedUserSid $PreviousControllerSha256 $VerifiedController.ControllerSha256 $observed $handoff
        if($plan.Selection){
            $plan.PairDigest=Get-CafeControllerPairDigest $context
            $digestCommand=Get-Command Get-CafeControllerPairDigest -CommandType Function
            $pair=$plan.PairDigest
            $priorGate=$gate
            $gate={
                try{
                    if(-not (& $priorGate)){return $false}
                    $gateStatus.Reason='PairingChanged'
                    if((& $digestCommand $context) -cne $pair){return $false}
                    $gateStatus.Reason='Ready';return $true
                }catch{$gateStatus.Reason='PairingGateException';$gateStatus.Failure=$_;return $false}
            }.GetNewClosure()
        }
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Prepared'
        $selectedVersion=if($plan.Selection){$plan.Selection.ActiveVersion}else{$record.version}
        $selectedSource=if($plan.Selection){$plan.Selection.ActiveSource}else{$record.source}
        # Existing task/physical session, Starter preservation, exact
        # current retained runtime and pair guards remain authoritative.
        # If an automatic claim exists, the independently verified helper
        # must pass its exact protected ID; no ordinary Stage may consume it.
        $step='AutomaticClaim'
        $claimPath=Join-Path $context.Root 'github-home-controller-claim.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $claimPath
        if([IO.File]::Exists($claimPath) -or $AutomaticMaintenanceClaimId){
            if(-not $AutomaticMaintenanceClaimId -or $record.schema -ne 3 -or -not $plan.Selection -or -not(Test-CafeControllerAutoPreservesControlCenter $context.Root)){
                return 'AutomaticMaintenancePending'
            }
            if(-not (Test-CafeLocalControllerConsentReceipt $context $PairedUserSid $plan.PairDigest)){
                return 'LocalMaintenanceConsentRequired'
            }
            $auto=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -DisableNameChecking -PassThru
            $allowed=& $auto {
                param($r,$l,$id,$o,$pair,$previous,$route,$candidate)
                Use-CafeControllerAutoClaimForStage $r $l $id $o $pair $previous $route $candidate.Version $candidate.SourceSha $candidate.ControllerSha256
            } $context.Root $handoff $AutomaticMaintenanceClaimId $PairedUserSid $plan.PairDigest $PreviousControllerSha256 $observed $VerifiedController
            if($allowed -isnot [bool] -or -not $allowed){return 'AutomaticMaintenanceClaimRejected'}
        }
        $step='RetainedRuntime'
        $trust=@{Family='Home';Version=$selectedVersion;MinimumVersion=$record.minimumVersion;ApprovedSourceSha=$selectedSource
            VerifierPath=$record.verifierPath;TrustedRootPath=$record.rootPath;IndependentVerifierSha256=$record.verifier;IndependentRootSha256=$record.root}
        $slot=Open-CafePublishedGitHubRuntimeSlot @trust
        if($slot.Status -cne 'RetainedProofVerifiedHeld' -or -not $slot.AgentPath -or $slot.Version -cne $selectedVersion -or $slot.SourceSha -cne $selectedSource){
            Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'SelectedRuntimeNotVerified';return 'SelectedRuntimeNotVerified'
        }
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'Verified'
        $step='StageFileSet'
        if($AutomaticMaintenanceClaimId -and -not (Test-CafeLocalControllerConsentReceipt $context $PairedUserSid $plan.PairDigest)){
            return 'LocalMaintenanceConsentRequired'
        }
        $result=Invoke-CafeControllerRebindFileSet $context $plan $VerifiedController.ImageBytes $PreviousControllerSha256 $VerifiedController.ControllerSha256 $gate $observed
        Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step $result
        if($gateStatus.Reason -cne 'Ready'){Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation 'IdleGate' $gateStatus.Reason $gateStatus.Failure}
        return $result
    }catch{Write-CafeHomeControllerMaintenanceDiagnostic $context $Operation $step 'ControllerRebindNotCompleted' $_;return 'ControllerRebindNotCompleted'}
    finally{try{if($slot){$slot.Dispose()}}finally{try{if($fence){$fence.Dispose()}}finally{if($handoff){$handoff.Dispose()}}}}
}

function Test-CafeStarterCreatedProcessExited($Witness,[string]$ExpectedPath,[string]$ExpectedSha) {
    try{
        return ($Witness -and $Witness.Path -ieq $ExpectedPath -and $Witness.ExeSha -ceq $ExpectedSha -and
                $Witness.Process -is [Diagnostics.Process] -and $Witness.Process.Id -eq $Witness.ProcessId -and
                $Witness.Process.HasExited)
    }catch{return $false}
}

function Test-CafeStarterLaunchDefinitelyAbsent([hashtable]$Tracking,$Witness,[string]$ExpectedPath,[string]$ExpectedSha){
    return (($Tracking -and $Tracking['DefinitePreflightFailure'] -is [bool] -and $Tracking['DefinitePreflightFailure'] -and
        $Tracking['SpawnInitiated'] -is [bool] -and -not $Tracking['SpawnInitiated']) -or
        (Test-CafeStarterCreatedProcessExited $Witness $ExpectedPath $ExpectedSha))
}

function Enter-CafeStarterDispatchFence([string]$Root){
    $lock=$null
    try{
        $path=Join-Path $Root 'starter-dispatch.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        $lock=[IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($lock.SafeFileHandle)){return}
        $held=$lock;$lock=$null
        return $held
    }catch{return}
    finally{if($lock){$lock.Dispose()}}
}

function Start-CafeCommittedGitHubStarter([string]$Owner,[string]$Controller,[switch]$ReturnLaunchWitness,[hashtable]$LaunchTracking){
    $held=$null;$pairFile=$null;$lock=$null;$dispatch=$null
    if($LaunchTracking){$LaunchTracking.SpawnInitiated=$false;$LaunchTracking.DefinitePreflightFailure=$false}
    try{
        if(-not (Test-CafeHomeHandoffOwner $Owner) -or $Controller -cnotmatch '\A[a-f0-9]{64}\z'){return 'NotAuthorized'}
        $managedHomeRoot=Get-CafeHomeSignInJournalContext
        if(Test-CafeControllerV4Pending $managedHomeRoot.Root){return 'RecoveryRequired'}
        $root=Join-Path $managedHomeRoot.Root 'HomeStarter'
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managedHomeRoot.Root)) 'HomeRemote'
        if(-not [IO.Directory]::Exists($root)){return 'NotEnrolledOrOff'}
        $controllerPath=Join-Path $managedHomeRoot.Root 'entry\CafeManagedUpdateHost.exe'
        if((& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 32MB)} $controllerPath) -cne $Controller){return 'NotAuthorized'}
        $boot=Read-CafeGitHubHomeBootReceipt $managedHomeRoot $Owner $Controller
        $pairPath=Join-Path $remote 'Device.json'
        $enrolled=Join-Path $root 'starter-enrollment.v1'
        $v4Pending=Get-Command Test-CafeControllerV4Pending -CommandType Function
        $still={
            if((& $v4Pending $managedHomeRoot.Root) -or (Test-CafeLegacyStarterBlocksNewSetup $remote)){return $false}
            foreach($stop in @((Join-Path $root 'StarterOff'),(Join-Path $remote 'UnpairPending'))){
                if(& $script:Core {param($p) Test-CafeManagedExists $p} $stop){return $false}
            }
            return (& $script:Core {param($p) Test-CafeManagedExists $p} $enrolled)
        }
        if(-not (& $still)){return 'NotEnrolledOrOff'}
        # Initial proof read loads the shared native file identity helper.
        $provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
        $null=& $provision {param($p) Read-Artifact $p 12KB} $enrolled
        $dispatch=Enter-CafeStarterDispatchFence $root
        if(-not $dispatch){return 'DispatchBusy'}
        & $script:Core {param($p) Assert-CafeManagedPath $p} $pairPath
        $pairFile=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $pairTag=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 16KB)} $pairPath
        if((Invoke-CafeHomeStartupPreferenceTransition $managedHomeRoot.Root $Owner $pairTag $Controller Read ([DateTime]::UtcNow.Ticks)) -cne 'Enabled'){return 'NotEnrolledOrOff'}
        $cred=Join-Path $root 'starter-scoped.v1'
        if(-not (& $script:Core {param($p) Test-CafeManagedExists $p} $cred)){return 'NotEnrolledOrOff'}
        $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $enrolled
        $entropy=$script:Utf8.GetBytes(('CafeGitHubStarterEnrollment-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$Owner,$Controller,$pairTag))
        Add-Type -AssemblyName System.Security
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        try{
            $raw=$script:Utf8.GetString($plain)
            $parsed=ConvertFrom-Json -InputObject $raw
            $record=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$Owner;controller=$Controller;pairTag=$pairTag;
                protocol='VerifiedHomeStarterHostV1';version=[string]$parsed.version;source=[string]$parsed.source;seedSha=[string]$parsed.seedSha}
            if((ConvertTo-Json -InputObject $record -Compress) -cne $raw -or $record.source -cnotmatch '\A[a-f0-9]{40}\z' -or
               $record.seedSha -cnotmatch '\A[a-f0-9]{64}\z'){return 'NotAuthorized'}
        }finally{[Array]::Clear($plain,0,$plain.Length)}
        $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
        $stateEntropy=$script:Utf8.GetBytes(('CafeGitHubStarterUpdate-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$Controller,$pairTag,$record.seedSha))
        $context=@{Root=$root;File=(Join-Path $root 'starter-update-state.v1');Entropy=$stateEntropy;BaseVersion=$record.version;BaseSource=$record.source}
        $s=& $stateModule {param($c) Invoke-UpdateTransition $c Read '' '' ''} $context
        if($s.Pending){return 'TrialNeedsRecovery'}
        $slot=Join-Path $root ('slots\'+$s.Active)
        $exe=Join-Path $slot 'CafeHomeStartBroker.exe'
        try{
            & $script:Core {param($p) Assert-CafeManagedPath $p} $exe
            $held=[IO.FileStream]::new($exe,'Open','Read','Read')
        }catch{
            if($LaunchTracking){$LaunchTracking.DefinitePreflightFailure=$true}
            return 'NotVerified'
        }
        $runtime=$script:GitHubRuntime
        $candidate=& $runtime {
            param($r,$v,$dir,$b,$s)
            Open-CafePreviouslyAcceptedStarterInputs $r $v $s $dir $b
        } $root $s.Active $slot $boot $s.Source
        if(-not $candidate -or $candidate.SourceSha -cne $s.Source -or $candidate.Version -cne $s.Active){
            if($LaunchTracking){$LaunchTracking.DefinitePreflightFailure=$true}
            return 'NotVerified'
        }
        $digest=& $script:Core {param($p,$b) $a=Get-CafeManagedSHA (Read-CafeManagedBytes $p 12MB); if($a -ceq (Get-CafeManagedSHA $b)){return $a}} $exe $candidate.Payload['CafeHomeStartBroker.exe']
        if(-not $digest -or ($s.Active -ceq $record.version -and $digest -cne $record.seedSha)){
            if($LaunchTracking){$LaunchTracking.DefinitePreflightFailure=$true}
            return 'NotVerified'
        }
        if(-not (& $still)){return 'NotEnrolledOrOff'}
        $loop=Join-Path $root 'starter-loop.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $loop
        try{$lock=[IO.FileStream]::new($loop,'OpenOrCreate','ReadWrite','None')}catch [IO.IOException]{return 'AlreadyRunning'}
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=$exe;$info.Arguments='--listen';$info.UseShellExecute=$false;$info.CreateNoWindow=$true
        foreach($key in @($info.EnvironmentVariables.Keys)){if($key -like 'CAFE_*'){$info.EnvironmentVariables.Remove($key)}}
        if(-not (& $still)){return 'NotEnrolledOrOff'}
        # The independent receiver owns the loop after exact startup. Its own
        # re-verification and held lease precede the first network operation.
        $lock.Dispose();$lock=$null
        if($LaunchTracking){$LaunchTracking.SpawnInitiated=$true}
        try{$process=[Diagnostics.Process]::Start($info)}
        catch [ComponentModel.Win32Exception]{
            # Documented native invalid/missing image errors mean CreateProcess
            # did not create a usable process. Access denial, cancellation or
            # any unclassified failure remain uncertain.
            if($LaunchTracking -and $_.Exception.NativeErrorCode -in @(2,3,193,216)){
                $LaunchTracking.SpawnInitiated=$false
                $LaunchTracking.DefinitePreflightFailure=$true
                return 'NotStarted'
            }
            throw
        }
        if(-not $process){return 'NotStarted'}
        if($ReturnLaunchWitness){
            # Retain the original process object/handle rather than looking
            # up a recycled PID or inferring exit from the unclaimed lock.
            $null=$process.Handle
            return [pscustomobject]@{Status='LaunchRequested';Process=$process;ProcessId=$process.Id;Path=$exe;ExeSha=$digest}
        }
        $process.Dispose()
        return 'LaunchRequested'
    }catch{return 'NotAuthorized'}
    finally{if($lock){$lock.Dispose()};if($pairFile){$pairFile.Dispose()};if($held){$held.Dispose()};if($dispatch){$dispatch.Dispose()}}
}

Export-ModuleMember -Function Invoke-CafePublishedHomeSwitchAfterLocalQuit,Invoke-CafeGitHubHomeSignInRoute,Connect-CafePublishedHomeSignIn,Invoke-CafePublishedHomeFirstSwitch,Invoke-CafeVerifiedHomeCheckInProbe,Open-CafeCommittedGitHubHomeAtSignIn,Invoke-CafeCommittedGitHubHomeAtSignIn,Invoke-CafePublishedHomeControllerRebind,Request-CafeLocalHomeRollbackTrial,Invoke-CafeCommittedGitHubHomeDesktop,Install-CafeCommittedGitHubHomeDesktopShortcut,Test-CafeLocalControllerMaintenanceConsent,Set-CafeLocalControllerMaintenanceConsent,Request-CafeCommittedGitHubHomeLocalStart,Request-CafeCommittedGitHubHomeLocalQuit,Request-CafeCommittedGitHubHomeLocalControl,Set-CafeCommittedGitHubHomeStartupPreference,Get-CafeCommittedGitHubHomeStartupPreference
