#Requires -Version 5.1
# Local, independently authenticated controller code only. No task access on import.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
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

Export-ModuleMember -Function Invoke-CafeGitHubHomeSignInRoute