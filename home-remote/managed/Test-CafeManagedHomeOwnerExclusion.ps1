#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeOwnerExclusion.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeOwnerExclusionFixture-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($root)
function Assert([bool]$Pass,[string]$Message){if(-not $Pass){throw $Message}}
$logon='S-1-5-5-11-22'
$owner='S-1-5-21-111-222-333-1001'
$now=[DateTime]::UtcNow
$boot=$now.AddHours(-1).Ticks
$issued=$now.AddSeconds(-30).Ticks
$intent='2'*64
$legacy=[pscustomobject]@{ownerSid=$owner;sessionId=8;logonSid=$logon;bootUtcTicks=$boot;pid=1011;startUtcTicks=$now.AddMinutes(-10).Ticks}
$managed=[pscustomobject]@{ownerSid=$owner;sessionId=8;logonSid=$logon;bootUtcTicks=$boot;pid=2022;startUtcTicks=$now.AddSeconds(-15).Ticks}
$policy=[pscustomobject]@{root=$root;ownerSid=$owner;intentSha256=$intent;intentIssuedUtcTicks=$issued
    intentExpiresUtcTicks=$now.AddMinutes(2).Ticks;sessionId=8;logonSid=$logon;bootUtcTicks=$boot;legacyWorker=$legacy;managedWorker=$managed}
$mode=@{Value='Good';Cached=$null;Calls=0;SawFence=$false}
$evidence={
    param($path,$sid,$hash,$nonce)
    ++$mode.Calls
    $probe=Enter-CafeManagedActivityFence -Root $path
    $mode.SawFence=$null -eq $probe
    if($probe){$probe.Dispose()}
    if($mode.Value -ceq 'Replay'){return $mode.Cached}
    $managedCopy=$managed|ConvertTo-Json|ConvertFrom-Json
    $legacyCopy=$legacy|ConvertTo-Json|ConvertFrom-Json
    $current=[pscustomobject]@{ownerSid=$sid;sessionId=8;logonSid=$logon;bootUtcTicks=$boot}
    $answer=[pscustomobject]@{
        schema=1;scope='CafeHomeOwnerExclusion';nonce=$nonce;intentSha256=$hash;ownerSid=$sid;observedUtcTicks=[DateTime]::UtcNow.Ticks
        sessionCensusComplete=$true;workerCensusComplete=$true;ownerLogons=@($current);managedWorkers=@($managedCopy)
        legacyExit=[pscustomobject]@{worker=$legacyCopy;exitObservedUtcTicks=$now.AddSeconds(-16).Ticks
            graceful=$true;exactProcessHandleExited=$true;canReenterOtherSession=$false}
        managedWorkerHoldsSessionGate=$true
    }
    switch -CaseSensitive ($mode.Value){
        'OldHeartbeatOnly' {$answer.legacyExit.exactProcessHandleExited=$false}
        'UnknownExit' {$answer.legacyExit.graceful=$false}
        'OldWorkerCanReenter' {$answer.legacyExit.canReenterOtherSession=$true}
        'RecycledOldPid' {$answer.legacyExit.worker.startUtcTicks++}
        'CompetingWorker' {$other=$managedCopy|ConvertTo-Json|ConvertFrom-Json; $other.pid=4044; $answer.managedWorkers=@($managedCopy,$other)}
        'UnknownWorkerCensus' {$answer.workerCensusComplete=$false}
        'UnknownSessionCensus' {$answer.sessionCensusComplete=$false}
        'WrongSessionLogon' {$answer.ownerLogons[0].logonSid='S-1-5-5-33-44'}
        'CompetingSession' {$other=$current|ConvertTo-Json|ConvertFrom-Json; $other.sessionId=44; $answer.ownerLogons=@($current,$other)}
        'UnknownSessionGate' {$answer.managedWorkerHoldsSessionGate=$false}
        'BadIntent' {$answer.intentSha256='3'*64}
        'StaleObservation' {$answer.observedUtcTicks=$now.AddMinutes(-1).Ticks}
        'Good' {$mode.Cached=$answer}
    }
    return $answer
}.GetNewClosure()
$lease=$null
try{
    $lease=Enter-CafeManagedActivityFence -Root $root
    Assert ($null -ne $lease) 'Fixture could not take real activity fence.'
    $gate=New-CafeManagedHomeOwnerExclusionGate -AuthenticatedPolicy $policy -ObserveNativeEvidence $evidence
    Assert ((& $gate $root $owner $intent $lease) -and $mode.SawFence) 'Exact evidence and held per-user activity lock should qualify.'
    $wrong='4'*64
    $beforeCalls=$mode.Calls
    Assert (-not (& $gate $root $owner $wrong $lease) -and $mode.Calls -eq $beforeCalls) 'Do not query origin for an unrelated intent.'
    foreach($scenario in @('Replay','OldHeartbeatOnly','UnknownExit','OldWorkerCanReenter','RecycledOldPid','CompetingWorker','UnknownWorkerCensus',
        'UnknownSessionCensus','WrongSessionLogon','CompetingSession','UnknownSessionGate','BadIntent','StaleObservation')){
        $mode.Value=$scenario
        Assert (-not (& $gate $root $owner $intent $lease)) ('Expected fail-closed evidence: '+$scenario)
    }
    $mode.Value='Good'
    $policy.ownerSid='S-1-5-21-111-222-333-1002'
    Assert ((& $gate $root $owner $intent $lease)) 'Mutation of the input policy must not change a bound callback.'
    $policy.ownerSid=$owner

    # Same native sign-in, second actual Windows process. Agent never starts.
    # The independent second WinStation is modeled by CompetingSession above.
    $childPath=Join-Path $root 'inert-probe.ps1'
    [IO.File]::WriteAllText($childPath, 'param([string]$Path)
try {
    $h=[IO.FileStream]::new((Join-Path $Path "activity.lock"),"Open","ReadWrite","None")
    $h.Dispose()
    exit 0
} catch [IO.IOException] {
    if(($_.Exception.HResult -band 65535) -eq 32){exit 24}
    exit 25
}')
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argsText='-NoLogo -NoProfile -NonInteractive -File "'+$childPath+'" "'+$root+'"'
    $other=Start-Process -FilePath $exe -ArgumentList $argsText -PassThru -WindowStyle Hidden
    try{Assert ($other.WaitForExit(12000) -and $other.ExitCode -eq 24) 'Second process must fail with real sharing violation.'}finally{$other.Dispose()}
    $lease.Dispose()
    Assert (-not (& $gate $root $owner $intent $lease)) 'Disposed ownership fence must not authorize.'
    $other=Start-Process -FilePath $exe -ArgumentList $argsText -PassThru -WindowStyle Hidden
    try{Assert ($other.WaitForExit(12000) -and $other.ExitCode -eq 0) 'New process can acquire only after release.'}finally{$other.Dispose()}
    $policy.intentExpiresUtcTicks=$now.AddSeconds(-1).Ticks
    $expiredRefused=$false
    try{$null=New-CafeManagedHomeOwnerExclusionGate -AuthenticatedPolicy $policy -ObserveNativeEvidence $evidence}
    catch{$expiredRefused=$true}
    Assert $expiredRefused 'Expired local authority cannot mint another gate.'
    Write-Host 'Owner exclusion proof model passed, including real cross-process activity sharing and simulated competing Windows sessions. No native session inspection or changes.'
}finally{
    if($lease){$lease.Dispose()}
    if([IO.Path]::GetFullPath($root) -ceq (Join-Path $temp $ticket) -and [IO.Directory]::Exists($root)){Remove-Item -LiteralPath $root -Recurse -Force}
}
