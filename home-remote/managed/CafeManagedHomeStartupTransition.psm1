#Requires -Version 5.1
# Precommit startup proof only. No production entry imports this module yet.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:approval=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerApproval.psm1') -DisableNameChecking -PassThru
$script:routes=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -DisableNameChecking -PassThru
$script:setup=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSetup.psm1') -DisableNameChecking -PassThru
$script:utf=[Text.UTF8Encoding]::new($false,$true)

function Test-CafeStartupTransitionPresent([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
}

function Initialize-CafeStartupTransitionWin32 {
    if('CafeLauncher.HomeStartup.TransitionMove' -as [type]){return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace CafeLauncher.HomeStartup {
public static class TransitionMove {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool MoveFileEx(string existing, string destination, int flags);
    public static void Publish(string existing, string destination) {
        const int WriteThrough = 8;
        if(!MoveFileEx(existing,destination,WriteThrough))
            throw new Win32Exception(Marshal.GetLastWin32Error());
    }
}
}
'@
}

function Write-CafeStartupTransitionRecord([string]$Path,$Record,[string]$EntropyLabel){
    $verify=& $script:approval {Get-Item Function:Assert-CafeControllerPath}
    $parent=[IO.Path]::GetDirectoryName($Path)
    $null=& $verify $parent $true
    if(Test-CafeStartupTransitionPresent $Path){throw 'A startup record already exists; it will not be replaced.'}
    Add-Type -AssemblyName System.Security
    $plain=$script:utf.GetBytes((ConvertTo-Json -InputObject $Record -Compress))
    $entropy=$script:utf.GetBytes(('CafeLauncher.HomeStartupTransition.v1:'+$EntropyLabel))
    $protected=[Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    if($protected.Length -lt 1 -or $protected.Length -gt 8192){throw 'Unexpected protected startup record size.'}
    $stage=Join-Path $parent ('.home-startup-transition-'+[guid]::NewGuid().ToString('N'))
    Initialize-CafeStartupTransitionWin32
    $created=$false
    try{
        $f=[IO.FileStream]::new([string]$stage,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,[int]4096,[IO.FileOptions]::WriteThrough)
        $created=$true
        try{$f.Write($protected,0,$protected.Length);$f.Flush($true)}finally{$f.Dispose()}
        $null=& $verify $parent $true
        [CafeLauncher.HomeStartup.TransitionMove]::Publish($stage,$Path)
        $created=$false
    }finally{if($created){[IO.File]::Delete($stage)}}
}

function Read-CafeStartupTransitionRecord([string]$Path,[string]$EntropyLabel){
    $read=& $script:approval {Get-Item Function:Get-CafeControllerFile}
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        [byte[]]$cipher=& $read $Path 8192 $held
        Add-Type -AssemblyName System.Security
        $entropy=$script:utf.GetBytes(('CafeLauncher.HomeStartupTransition.v1:'+$EntropyLabel))
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($cipher,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        return ($script:utf.GetString($plain) | ConvertFrom-Json -ErrorAction Stop)
    }finally{foreach($f in $held){$f.Dispose()}}
}

function Test-CafeStartupTransitionLogin($Login,[string]$OwnerSid) {
    return ($Login -and $Login.OwnerSid -ceq $OwnerSid -and
        $Login.LogonSid -cmatch '\AS-1-5-5-[0-9]{1,10}-[0-9]{1,10}\z' -and
        $Login.BootUtcTicks -is [long] -and $Login.BootUtcTicks -gt 0 -and
        $Login.LogonStartedUtcTicks -is [long] -and $Login.LogonStartedUtcTicks -ge $Login.BootUtcTicks -and
        $Login.LogonStartedUtcTicks -le [datetime]::UtcNow.Ticks)
}
function Test-CafeStartupTransitionFence([string]$Root,[IO.FileStream]$ActivityFence){
    return (& $script:setup {param($r,$f) Test-SetupActivityFence $r $f} $Root $ActivityFence)
}
function Test-CafeStartupTransitionPolicy($Policy,$SignPolicy){
    return ($Policy.OwnerSid -cmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -and
        $Policy.Version -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -and
        $Policy.Pin -cmatch '\A[a-f0-9]{64}\z' -and $Policy.LegacyPin -cmatch '\A[a-f0-9]{64}\z' -and
        $Policy.ControllerSha256 -cmatch '\A[a-f0-9]{64}\z' -and $Policy.SignInPin -cmatch '\A[a-f0-9]{64}\z' -and
        $SignPolicy.OwnerSid -ceq $Policy.OwnerSid -and $SignPolicy.LegacyArgumentsSha256 -ceq $Policy.SignInPin -and
        $SignPolicy.ControllerSha256 -ceq $Policy.ControllerSha256 -and
        $SignPolicy.ControllerPath -ceq (Join-Path $Policy.Root 'entry\CafeManagedUpdateHost.exe') -and
        $SignPolicy.PowerShellPath -ceq (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::System)) 'WindowsPowerShell\v1.0\powershell.exe'))
}
function Get-CafeStartupTransitionEvidenceToken($Policy){
    # Caller has independently validated these exact values. The state is
    # bound to one reviewed release, existing owner and approved legacy route.
    $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
    return (& $digest ($script:utf.GetBytes(($Policy.OwnerSid+':'+$Policy.Pin+':'+$Policy.ControllerSha256+':'+
        $Policy.Version+':'+$Policy.LegacyPin+':'+$Policy.SignInPin+':'+$Policy.Legacy))))
}

function Save-CafeProvisionalStartupOriginAtRoot {
    param($Policy,$SignPolicy,$SetupLogin,[string]$VerifiedLegacyBefore,[IO.FileStream]$ActivityFence,[bool]$ExplicitConsent)
    if(-not $ExplicitConsent -or -not (Test-CafeStartupTransitionPolicy $Policy $SignPolicy) -or
       -not (Test-CafeStartupTransitionLogin $SetupLogin $Policy.OwnerSid) -or
       -not (Test-CafeStartupTransitionFence $Policy.Root $ActivityFence)){return 'NotApproved'}
    try{
        $state=Join-Path $Policy.Root 'home-setup-input'
        $origin=Join-Path $state 'home-startup-origin.bin'
        if((Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'migration.json')) -or
           (Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'setup-routes.json')) -or
           (Test-CafeStartupTransitionPresent (Join-Path $state 'home-startup-retired.bin'))){
            return 'RecoveryRequired'
        }
        # The before snapshot must already represent a recognized, enabled
        # native legacy logon task; computing its exact replacement makes no writes.
        $valid=& $script:routes {
            param($p,$old)
            $prepared=Get-CafePlannedSignInRoute $p $old
            return (Get-CafeProvisionalLegacySignInCommand $p $old $prepared $prepared 4)
        } $SignPolicy $VerifiedLegacyBefore
        if(-not $valid){return 'NotApproved'}
        $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
        $bound=Get-CafeStartupTransitionEvidenceToken $Policy
        $expected=[ordered]@{schema=1;scope='CafeHomeStartupTransitionOrigin';evidence=$bound;ownerSid=$Policy.OwnerSid
            setupLogonSid=$SetupLogin.LogonSid;setupBootUtcTicks=$SetupLogin.BootUtcTicks
            setupLogonStartedUtcTicks=$SetupLogin.LogonStartedUtcTicks;capturedUtcTicks=[datetime]::UtcNow.Ticks
            beforeSha256=(& $digest ($script:utf.GetBytes($VerifiedLegacyBefore)))}
        if(Test-CafeStartupTransitionPresent $origin){
            $stored=Read-CafeStartupTransitionRecord $origin ('origin:'+$bound)
            if($stored.capturedUtcTicks -isnot [long] -or $stored.capturedUtcTicks -lt $SetupLogin.LogonStartedUtcTicks -or
               $stored.capturedUtcTicks -gt $expected.capturedUtcTicks){return 'RecoveryRequired'}
            $expected.capturedUtcTicks=$stored.capturedUtcTicks
            if((ConvertTo-Json -InputObject $stored -Compress) -ceq (ConvertTo-Json -InputObject $expected -Compress)){return 'AlreadyRecorded'}
            return 'RecoveryRequired'
        }
        Write-CafeStartupTransitionRecord $origin $expected ('origin:'+$bound)
        return 'Recorded'
    }catch{return 'RecoveryRequired'}
}

function Retire-CafeProvisionalStartupAtRoot {
    param($Policy,$SignPolicy,[IO.FileStream]$ActivityFence,[scriptblock]$VerifyCommitted)
    try{
        if(-not (Test-CafeStartupTransitionPolicy $Policy $SignPolicy) -or
           -not (Test-CafeStartupTransitionFence $Policy.Root $ActivityFence) -or
           -not (Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'migration.json'))){return 'CommitNotVerified'}
        $verified=& $VerifyCommitted $Policy $ActivityFence
        if($verified -isnot [bool] -or -not $verified){return 'CommitNotVerified'}
        $bound=Get-CafeStartupTransitionEvidenceToken $Policy
        $path=Join-Path $Policy.Root 'home-setup-input\home-startup-retired.bin'
        if(Test-CafeStartupTransitionPresent $path){return 'AlreadyRetired'}
        $record=[ordered]@{schema=1;scope='CafeHomeStartupTransitionRetired';evidence=$bound;ownerSid=$Policy.OwnerSid}
        Write-CafeStartupTransitionRecord $path $record ('retired:'+$bound)
        return 'Retired'
    }catch{return 'RecoveryRequired'}
}

function Protect-CafeStartupLegacyInputs($Policy,[string]$Arguments,[Collections.Generic.List[IO.FileStream]]$Handles){
    $read=& $script:approval {Get-Item Function:Get-CafeControllerFile}
    $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
    if($Arguments -cnotmatch '\A-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand ([A-Za-z0-9+/]+={0,2})\z' -or
       (& $digest ($script:utf.GetBytes($Arguments))) -cne $Policy.SignInPin){return $false}
    $launcher=& $read $Policy.Legacy 4MB $Handles
    if((& $digest $launcher) -cne $Policy.LegacyPin){return $false}
    $decoded=[Text.UnicodeEncoding]::new($false,$false,$true).GetString([Convert]::FromBase64String($Matches[1]))
    $homeRemote=Join-Path ([IO.Path]::GetDirectoryName($Policy.Root)) 'HomeRemote'
    $pair=[regex]::Match($decoded,'(?m)^\$packages=@\(''([a-f0-9]{64})'',''([a-f0-9]{64}|)''\)\r?$')
    if($pair.Success){
        $pins=@($pair.Groups[1].Value,$pair.Groups[2].Value) | Where-Object {$_} | Select-Object -Unique
        foreach($pin in $pins){
            $payload=& $read (Join-Path $homeRemote ('HomeRemote-'+$pin+'.ps1')) 1MB $Handles
            if((& $digest $payload) -cne $pin){return $false}
        }
    }else{
        $pins=[regex]::Matches($decoded,"'([a-f0-9]{64})'")
        if($pins.Count -ne 2 -or $pins[0].Groups[1].Value -cne $pins[1].Groups[1].Value){return $false}
        $payload=& $read (Join-Path $homeRemote 'HomeRemote.ps1') 1MB $Handles
        if((& $digest $payload) -cne $pins[0].Groups[1].Value){return $false}
    }
    return $true
}

function Invoke-CafeProvisionalStartupOnceAtRoot {
    param($Policy,$SignPolicy,$Login,[IO.FileStream]$ActivityFence,[scriptblock]$ReadSnapshots,
          [scriptblock]$ReadOwnedNativeTask,[scriptblock]$IsIdle,[scriptblock]$LaunchLegacy)
    # These adapters are internal and must originate in the independently
    # authenticated native host. They are supplied as fakes in the fixture.
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        if(-not (Test-CafeStartupTransitionPolicy $Policy $SignPolicy) -or
           -not (Test-CafeStartupTransitionLogin $Login $Policy.OwnerSid) -or
           -not (Test-CafeStartupTransitionFence $Policy.Root $ActivityFence)){return 'NotEligible'}
        if(Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'migration.json')){return 'NeverLegacyAfterCommit'}
        if(Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'home-setup-input\home-startup-retired.bin')){return 'NeverLegacyAfterCommit'}
        $state=Join-Path $Policy.Root 'home-setup-input'
        $origin=Join-Path $state 'home-startup-origin.bin'
        if(-not (Test-CafeStartupTransitionPresent $origin)){return 'RecoveryRequired'}
        $bound=Get-CafeStartupTransitionEvidenceToken $Policy
        $before=Read-CafeStartupTransitionRecord $origin ('origin:'+$bound)
        $validateFields=& $script:approval {Get-Item Function:Assert-CafeHomeApprovalFields}
        & $validateFields $before @('schema','scope','evidence','ownerSid','setupLogonSid','setupBootUtcTicks','setupLogonStartedUtcTicks','capturedUtcTicks','beforeSha256')
        if($before.schema -ne 1 -or $before.scope -cne 'CafeHomeStartupTransitionOrigin' -or
           $before.evidence -cne $bound -or $before.ownerSid -cne $Policy.OwnerSid -or
           $before.setupLogonSid -cnotmatch '\AS-1-5-5-[0-9]{1,10}-[0-9]{1,10}\z' -or
           $before.setupBootUtcTicks -isnot [long] -or $before.setupBootUtcTicks -le 0 -or
           $before.setupBootUtcTicks -gt $Login.BootUtcTicks -or $before.setupLogonStartedUtcTicks -isnot [long] -or
           $before.setupLogonStartedUtcTicks -lt $before.setupBootUtcTicks -or $before.capturedUtcTicks -isnot [long] -or
           $before.capturedUtcTicks -lt $before.setupLogonStartedUtcTicks -or
           $before.capturedUtcTicks -gt [datetime]::UtcNow.Ticks -or $before.beforeSha256 -cnotmatch '\A[a-f0-9]{64}\z'){
            return 'RecoveryRequired'
        }
        if($before.setupLogonSid -ceq $Login.LogonSid -and $before.setupBootUtcTicks -eq $Login.BootUtcTicks){
            return 'SetupLogin'
        }

        if($Login.LogonStartedUtcTicks -le $before.capturedUtcTicks){return 'NotFreshLogin'}
        $journal=& $ReadSnapshots $Policy $ActivityFence
        if(-not $journal){return 'RecoveryRequired'}
        $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
        if((& $digest ($script:utf.GetBytes($journal.Before))) -cne $before.beforeSha256){return 'LegacyRouteChanged'}
        $observed=& $ReadOwnedNativeTask $SignPolicy
        if(-not $observed){return 'LegacyRouteChanged'}
        $command=& $script:routes {
            param($p,$j,$s)
            Get-CafeProvisionalLegacySignInCommand $p $j.Before $j.After $s.Snapshot $s.State
        } $SignPolicy $journal $observed
        if(-not $command -or $command.FileName -cne $SignPolicy.PowerShellPath -or
           -not (Protect-CafeStartupLegacyInputs $Policy $command.Arguments $held)){return 'LegacyRouteChanged'}
        $idle=& $IsIdle $Policy.Root
        if($idle -isnot [bool] -or -not $idle){return 'DeferredBusy'}
        $again=& $ReadOwnedNativeTask $SignPolicy
        if(-not $again -or $again.State -ne 4 -or $again.Snapshot -cne $observed.Snapshot){return 'LegacyRouteChanged'}
        if(Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'migration.json')){return 'NeverLegacyAfterCommit'}
        if(Test-CafeStartupTransitionPresent (Join-Path $Policy.Root 'home-setup-input\home-startup-retired.bin')){return 'NeverLegacyAfterCommit'}

        $claimId=& $digest ($script:utf.GetBytes(($Login.BootUtcTicks.ToString([Globalization.CultureInfo]::InvariantCulture)+':'+$Login.LogonSid)))
        $receipt=Join-Path $state ('home-startup-consumed.'+$claimId+'.bin')
        if(Test-CafeStartupTransitionPresent $receipt){return 'AlreadyConsumed'}
        # Persist before launch, and never retry an uncertain start in this logon.
        $consumed=[ordered]@{schema=1;scope='CafeHomeStartupTransitionConsumed';evidence=$bound;ownerSid=$Policy.OwnerSid
            logonSid=$Login.LogonSid;bootUtcTicks=$Login.BootUtcTicks}
        Write-CafeStartupTransitionRecord $receipt $consumed ('consumed:'+$bound+':'+$claimId)
        try{
            $result=& $LaunchLegacy $command
            if($result -is [bool] -and $result){return 'LegacyLaunchRequested'}
        }catch{}
        return 'LegacyLaunchUnconfirmed'
    }catch{return 'RecoveryRequired'}
    finally{foreach($f in $held){$f.Dispose()}}
}

# No public process-launch, receipt-deletion or trust override entry.
Export-ModuleMember -Function @()
