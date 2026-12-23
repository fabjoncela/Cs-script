#Requires -Version 5.1
# Private managed Starter lifecycle. A normal stop, pause, and update-yield
# never produce authority for phone Start.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeManagedStarterLifecyclePath($Context){
    if([IO.Path]::GetFileName($Context.Root) -cne 'HomeStarter' -or
       $Context.Owner -cnotmatch '\A(S-1-5-21-(?:[0-9]+-){3}[0-9]+)\z' -or
       $Context.Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Context.PairTag -cnotmatch '\A[a-f0-9]{64}\z' -or
       $Context.Logon -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z' -or $Context.Boot -cnotmatch '\A[a-f0-9]{16}\z' -or
       $Context.Session -isnot [int] -or $Context.Session -lt 1){throw 'Unverified Starter lifecycle identity.'}
    $path=Join-Path $Context.Root 'starter-quit-lifecycle.v1'
    & $script:Core {param($r,$p) Assert-CafeManagedPath $r -Directory; Assert-CafeManagedPath $p -MayBeMissing} $Context.Root $path
    return $path
}

function Get-CafeManagedStarterLifecycleEntropy($Context){
    return ,$script:Utf8.GetBytes(('CafeManagedStarterQuit-v1|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f
        $Context.Root.ToUpperInvariant(),$Context.Owner,$Context.Controller,$Context.PairTag,$Context.Logon,$Context.Boot,$Context.Session))
}

function New-CafeManagedStarterLifecycleRecord($Context,[string]$Status,[string]$Epoch,[int]$Agent,[long]$AgentStarted){
    if($Status -cnotin @('Running','QuitArmed','Disarmed','StartAttempted') -or $Epoch -cnotmatch '\A[a-f0-9]{32}\z' -or
       $Agent -le 0 -or $AgentStarted -le 0 -or $AgentStarted -gt [DateTime]::UtcNow.Ticks){throw 'Unverified Starter lifecycle record.'}
    return [ordered]@{schema=1;scope='CafeManagedStarterQuit';owner=$Context.Owner;controller=$Context.Controller;pairTag=$Context.PairTag;
        logon=$Context.Logon;boot=$Context.Boot;session=$Context.Session;status=$Status;epoch=$Epoch;agent=$Agent;agentStarted=$AgentStarted}
}

function Read-CafeManagedStarterLifecycle($Context){
    $path=Get-CafeManagedStarterLifecyclePath $Context
    $sealed=& $script:Provision {param($p) return ,(Read-Artifact $p 12KB)} $path
    Add-Type -AssemblyName System.Security
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,(Get-CafeManagedStarterLifecycleEntropy $Context),[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf8.GetString($clear)
        $r=ConvertFrom-Json -InputObject $raw
        $canonical=New-CafeManagedStarterLifecycleRecord $Context ([string]$r.status) ([string]$r.epoch) ([int]$r.agent) ([long]$r.agentStarted)
        if((ConvertTo-Json -InputObject $canonical -Compress) -cne $raw){throw 'Noncanonical Starter lifecycle state.'}
        return $canonical
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}

function Write-CafeManagedStarterLifecycle($Context,$Record){
    $path=Get-CafeManagedStarterLifecyclePath $Context
    Add-Type -AssemblyName System.Security
    $raw=ConvertTo-Json -InputObject $Record -Compress
    $clear=$script:Utf8.GetBytes($raw)
    try{$sealed=[Security.Cryptography.ProtectedData]::Protect($clear,(Get-CafeManagedStarterLifecycleEntropy $Context),[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    finally{[Array]::Clear($clear,0,$clear.Length)}
    if([IO.File]::Exists($path)){$null=& $script:Provision {param($p) Read-Artifact $p 12KB} $path}
    $tmp=Join-Path $Context.Root ('.starter-quit-'+[guid]::NewGuid().ToString('N'))
    $h=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
    try{
        try{$h.Write($sealed,0,$sealed.Length);$h.Flush($true)}finally{$h.Dispose()}
        if([IO.File]::Exists($path)){[IO.File]::Replace($tmp,$path,[NullString]::Value)}
        else{[IO.File]::Move($tmp,$path)}
        if((ConvertTo-Json -InputObject (Read-CafeManagedStarterLifecycle $Context) -Compress) -cne $raw){throw 'Starter lifecycle readback failed.'}
    }finally{[IO.File]::Delete($tmp)}
}

function Invoke-CafeManagedStarterLifecycleTransition($Context,[ValidateSet('Running','Disarm','ArmAfterDrainedQuit','ReserveStartAttempt')][string]$Operation,
    [int]$Agent,[long]$AgentStarted,[string]$ExpectedEpoch,[scriptblock]$ActiveEnrollment,[scriptblock]$DrainEvidence){
    $lock=$null
    try{
        if(-not (& $ActiveEnrollment)){return}
        $null=Get-CafeManagedStarterLifecyclePath $Context
        $path=Join-Path $Context.Root 'starter-quit-lifecycle.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        # Initialise the single-link check on the required active enrollment, not the new lock.
        if(-not ('CafeBootstrapIdentity' -as [type])){
            $null=& $script:Provision {param($p) Read-Artifact $p 12KB} (Join-Path $Context.Root 'starter-enrollment.v1')
        }
        $lock=[IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($lock.SafeFileHandle) -or -not (& $ActiveEnrollment)){return}
        if($Operation -cne 'Running'){
            $before=Read-CafeManagedStarterLifecycle $Context
            $priorStatus=if($Operation -ceq 'ReserveStartAttempt'){'QuitArmed'}else{'Running'}
            if($before.status -cne $priorStatus -or $before.epoch -cne $ExpectedEpoch -or
               $before.agent -ne $Agent -or $before.agentStarted -ne $AgentStarted){return}
        }
        $status=switch -CaseSensitive ($Operation){
            'Running' {'Running'}
            'Disarm' {'Disarmed'}
            'ReserveStartAttempt' {
                # A later supervisor must hold this local reservation before
                # asking Task Scheduler. A crash after the durable write is
                # treated as an uncertain dispatch, not as permission to retry.
                $d=& $DrainEvidence
                if($d -isnot [hashtable] -or $d.Count -ne 2 -or
                   $d['PreviousAgentExited'] -isnot [bool] -or -not $d['PreviousAgentExited'] -or
                   $d['RequestAlreadyRecorded'] -isnot [bool] -or -not $d['RequestAlreadyRecorded']){return}
                'StartAttempted'
            }
            'ArmAfterDrainedQuit' {
                $d=& $DrainEvidence
                if($d -isnot [hashtable] -or $d.Count -ne 5){return}
                foreach($name in @('ExplicitLocalQuit','WorkerDrained','JobIdle','OwnerGateHeld','NotPaused')){
                    if($d[$name] -isnot [bool] -or -not $d[$name]){return}
                }
                'QuitArmed'
            }
        }
        if(-not $status -or -not (& $ActiveEnrollment)){return}
        $record=New-CafeManagedStarterLifecycleRecord $Context $status ([guid]::NewGuid().ToString('N')) $Agent $AgentStarted
        Write-CafeManagedStarterLifecycle $Context $record
        return $record
    }catch{return}
    finally{if($lock){$lock.Dispose()}}
}

function Get-CafeManagedStarterArmedEpoch($Context,[scriptblock]$ActiveEnrollment,[scriptblock]$ObserveIdleExactAgent){
    try{
        if(-not (& $ActiveEnrollment)){return}
        $r=Read-CafeManagedStarterLifecycle $Context
        if($r.status -cne 'QuitArmed' -or -not (& $ObserveIdleExactAgent $r.agent $r.agentStarted)){return}
        if(-not (& $ActiveEnrollment)){return}
        $after=Read-CafeManagedStarterLifecycle $Context
        if($after.status -ceq 'QuitArmed' -and $after.epoch -ceq $r.epoch){return $r.epoch}
    }catch{return}
}
Export-ModuleMember -Function @()
