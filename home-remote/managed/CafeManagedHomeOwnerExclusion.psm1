#Requires -Version 5.1
# Review-only proof adapter. No native session census, launch, or stop.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru

function Test-HomeExclusionInteger($Value,[long]$Min,[long]$Max){
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Min -and $Value -le $Max)
}
function Test-HomeExclusionShape($Object,[string[]]$Fields){
    if($Object -isnot [pscustomobject] -or @($Object.PSObject.Properties.Name).Count -ne $Fields.Count){return $false}
    foreach($name in $Fields){if($name -cnotin $Object.PSObject.Properties.Name){return $false}}
    return $true
}
function Test-HomeExclusionIdentity($Item,$Expected){
    if(-not (Test-HomeExclusionShape $Item @('ownerSid','sessionId','logonSid','bootUtcTicks','pid','startUtcTicks'))){return $false}
    return (
        $Item.ownerSid -is [string] -and $Item.ownerSid -ceq $Expected.ownerSid -and
        $Item.logonSid -is [string] -and $Item.logonSid -ceq $Expected.logonSid -and
        (Test-HomeExclusionInteger $Item.sessionId $Expected.sessionId $Expected.sessionId) -and
        (Test-HomeExclusionInteger $Item.pid $Expected.pid $Expected.pid) -and
        (Test-HomeExclusionInteger $Item.bootUtcTicks $Expected.bootUtcTicks $Expected.bootUtcTicks) -and
        (Test-HomeExclusionInteger $Item.startUtcTicks $Expected.startUtcTicks $Expected.startUtcTicks)
    )
}
function Test-HomeExclusionFence([string]$Root,[IO.FileStream]$Fence){
    # This callback is only supplied an originally acquired FileShare.None
    # activity handle from the sequencer. Do not accept a handle from UI/disk.
    if(-not $Fence -or -not $Fence.CanRead -or -not $Fence.CanWrite -or $Fence.SafeFileHandle.IsClosed){return $false}
    $fixed=& $script:Core {
        param($r)
        $r=Get-CafeManagedLocalPath $r
        Assert-CafeManagedPath $r -Directory
        $path=Join-Path $r 'activity.lock'
        Assert-CafeManagedPath $path
        return $path
    } $Root
    return ($Fence.Name -ieq $fixed)
}

function Test-HomeExclusionEvidence($Policy,$Evidence,[string]$Nonce,[long]$ChallengeTicks,[long]$FinishedTicks){
    if(-not (Test-HomeExclusionShape $Evidence @('schema','scope','nonce','intentSha256','ownerSid','observedUtcTicks','sessionCensusComplete',
        'workerCensusComplete','ownerLogons','managedWorkers','legacyExit','managedWorkerHoldsSessionGate'))){return $false}
    if(-not (Test-HomeExclusionInteger $Evidence.schema 1 1) -or $Evidence.scope -isnot [string] -or $Evidence.scope -cne 'CafeHomeOwnerExclusion' -or
        $Evidence.nonce -isnot [string] -or $Evidence.nonce -cne $Nonce -or $Evidence.intentSha256 -isnot [string] -or
        $Evidence.intentSha256 -cne $Policy.intentSha256 -or $Evidence.ownerSid -isnot [string] -or $Evidence.ownerSid -cne $Policy.ownerSid -or
        -not (Test-HomeExclusionInteger $Evidence.observedUtcTicks $ChallengeTicks $FinishedTicks) -or
        $Evidence.sessionCensusComplete -isnot [bool] -or -not $Evidence.sessionCensusComplete -or
        $Evidence.workerCensusComplete -isnot [bool] -or -not $Evidence.workerCensusComplete -or
        $Evidence.managedWorkerHoldsSessionGate -isnot [bool] -or -not $Evidence.managedWorkerHoldsSessionGate){return $false}
    # Count every owner session, including disconnected ones. A complete
    # observation with zero/multiple sessions or workers cannot qualify.
    if($Evidence.ownerLogons -isnot [array] -or $Evidence.ownerLogons.Count -ne 1 -or
        $Evidence.managedWorkers -isnot [array] -or $Evidence.managedWorkers.Count -ne 1){return $false}
    $logon=$Evidence.ownerLogons[0]
    if(-not (Test-HomeExclusionShape $logon @('ownerSid','sessionId','logonSid','bootUtcTicks')) -or
       $logon.ownerSid -isnot [string] -or $logon.ownerSid -cne $Policy.ownerSid -or $logon.logonSid -isnot [string] -or $logon.logonSid -cne $Policy.logonSid -or
       -not (Test-HomeExclusionInteger $logon.sessionId $Policy.sessionId $Policy.sessionId) -or
       -not (Test-HomeExclusionInteger $logon.bootUtcTicks $Policy.bootUtcTicks $Policy.bootUtcTicks)){return $false}
    if(-not (Test-HomeExclusionIdentity $Evidence.managedWorkers[0] $Policy.managedWorker)){return $false}

    $retired=$Evidence.legacyExit
    if(-not (Test-HomeExclusionShape $retired @('worker','exitObservedUtcTicks','graceful','exactProcessHandleExited','canReenterOtherSession')) -or
       -not (Test-HomeExclusionIdentity $retired.worker $Policy.legacyWorker) -or
       -not (Test-HomeExclusionInteger $retired.exitObservedUtcTicks $Policy.intentIssuedUtcTicks $Evidence.observedUtcTicks) -or
       $retired.exitObservedUtcTicks -lt $Policy.legacyWorker.startUtcTicks -or
       $retired.graceful -isnot [bool] -or -not $retired.graceful -or
       $retired.exactProcessHandleExited -isnot [bool] -or -not $retired.exactProcessHandleExited -or
       $retired.canReenterOtherSession -isnot [bool] -or $retired.canReenterOtherSession){return $false}
    return $true
}

function Invoke-HomeOwnerExclusionProof($Policy,[scriptblock]$Observe,[string]$Root,[string]$Owner,[string]$Intent,[IO.FileStream]$Fence){
    try{
        if($Root -ine $Policy.root -or $Owner -cne $Policy.ownerSid -or $Intent -cne $Policy.intentSha256 -or
           -not (Test-HomeExclusionFence $Root $Fence)){return $false}
        $now=[DateTime]::UtcNow.Ticks
        if(-not (Test-HomeExclusionInteger $now $Policy.intentIssuedUtcTicks $Policy.intentExpiresUtcTicks)){return $false}
        $nonce=[guid]::NewGuid().ToString('N')
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $observed=& $Observe $Root $Owner $Intent $nonce
        $finished=[DateTime]::UtcNow.Ticks
        if($timer.ElapsedMilliseconds -gt 2500 -or $finished -lt $now -or $finished -gt $Policy.intentExpiresUtcTicks -or
           -not (Test-HomeExclusionFence $Root $Fence)){return $false}
        return (Test-HomeExclusionEvidence $Policy $observed $nonce $now $finished)
    }catch{return $false}
}

function New-CafeManagedHomeOwnerExclusionGate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$AuthenticatedPolicy,[Parameter(Mandatory)][scriptblock]$ObserveNativeEvidence)
    # Supply only from the authenticated fixed native controller after the
    # signed route-intent and separate durable commit witness. Echoing a nonce
    # makes evidence fresh, not trusted. The observer must itself be trusted.
    $p=$AuthenticatedPolicy
    $names=@('root','ownerSid','intentSha256','intentIssuedUtcTicks','intentExpiresUtcTicks','sessionId','logonSid','bootUtcTicks','legacyWorker','managedWorker')
    $now=[DateTime]::UtcNow.Ticks
    if(-not (Test-HomeExclusionShape $p $names) -or $p.root -isnot [string] -or $p.ownerSid -isnot [string] -or
       $p.ownerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $p.intentSha256 -isnot [string] -or
       $p.intentSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       $p.logonSid -isnot [string] -or $p.logonSid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z' -or
       -not (Test-HomeExclusionInteger $p.bootUtcTicks 1 $now) -or
       -not (Test-HomeExclusionInteger $p.intentIssuedUtcTicks $p.bootUtcTicks $now) -or
       -not (Test-HomeExclusionInteger $p.intentExpiresUtcTicks $now ($p.intentIssuedUtcTicks+[TimeSpan]::FromMinutes(5).Ticks)) -or
       -not (Test-HomeExclusionInteger $p.sessionId 1 ([int]::MaxValue))){throw 'Invalid authenticated owner-exclusion policy.'}
    foreach($worker in @($p.legacyWorker,$p.managedWorker)){
        if(-not (Test-HomeExclusionIdentity $worker $worker) -or $worker.ownerSid -cne $p.ownerSid -or $worker.logonSid -cne $p.logonSid -or
           $worker.bootUtcTicks -ne $p.bootUtcTicks -or $worker.sessionId -ne $p.sessionId -or
           -not (Test-HomeExclusionInteger $worker.pid 1 ([int]::MaxValue)) -or
           -not (Test-HomeExclusionInteger $worker.startUtcTicks $p.bootUtcTicks $now)){throw 'Unknown exact legacy or managed worker.'}
    }
    if($p.legacyWorker.pid -eq $p.managedWorker.pid -or $p.managedWorker.startUtcTicks -lt $p.intentIssuedUtcTicks){
        throw 'Ambiguous handoff worker identity.'
    }
    # Clone to stop mutable caller objects from changing authorization during callbacks.
    $state=($p|ConvertTo-Json -Depth 5 -Compress|ConvertFrom-Json)
    $invoke=$ExecutionContext.InvokeCommand.GetCommand('Invoke-HomeOwnerExclusionProof',[Management.Automation.CommandTypes]::Function)
    return {param($r,$s,$h,$f) & $invoke $state $ObserveNativeEvidence $r $s $h $f}.GetNewClosure()
}
Export-ModuleMember -Function New-CafeManagedHomeOwnerExclusionGate
