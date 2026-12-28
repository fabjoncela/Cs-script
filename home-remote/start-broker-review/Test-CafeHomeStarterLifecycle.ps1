#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterLifecycle.psm1') -DisableNameChecking -PassThru
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeLifecycleFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
$root=Join-Path $fixture 'StartBroker'
$null=New-Item -ItemType Directory -Path $root
function Eq($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
$ctx=@{Root=$root;Owner='S-1-5-21-111-222-333-1001';Logon='S-1-5-5-10-20';Session=3;ProcessId=1989
    ProcessStartUtcTicks=[DateTime]::UtcNow.AddMinutes(-3).Ticks;PairTag=('a'*64);BootScope=('b'*16);Version='2026.12.19.1'}
$settings=@{Consent=$true;Pair=$ctx.PairTag;Drained=$true;NoJob=$true;Normal=$true;OwnsGate=$true
    Epoch=$null;DrainCalls=0;LoseOnSecond=$false}
$probe={
    [pscustomobject]@{Owner=$ctx.Owner;Logon=$ctx.Logon;Session=$ctx.Session;ProcessId=$ctx.ProcessId
        ProcessStartUtcTicks=$ctx.ProcessStartUtcTicks;PairTag=$settings.Pair;BootScope=$ctx.BootScope;ConsentCurrent=$settings.Consent}
}.GetNewClosure()
$drain={
    ++$settings.DrainCalls
    [pscustomobject]@{ownerSid=$ctx.Owner;logonSid=$ctx.Logon;sessionId=$ctx.Session;processId=$ctx.ProcessId
        processStartUtcTicks=$ctx.ProcessStartUtcTicks;epoch=$settings.Epoch;normalQuit=$settings.Normal
        workerDrained=($settings.Drained -and -not ($settings.LoseOnSecond -and $settings.DrainCalls -eq 2))
        noActiveJob=$settings.NoJob;sessionGateHeld=$settings.OwnsGate;currentPairing=($settings.Pair -ceq $ctx.PairTag)}
}.GetNewClosure()
function Begin {& $module {param($c,$p) Start-CafeStarterLifecycleAtRoot $c $p} $ctx $probe}
function Quit($ticket,[bool]$explicit=$true){& $module {param($c,$t,$p,$d,$e) Complete-CafeStarterLifecycleAtRoot $c $t $p $d $e} $ctx $ticket $probe $drain $explicit}
function ReadLifecycle {& $module {param($c) Read-CafeStarterLifecycleRecord $c} $ctx}
try{
    # This byte only initializes the native link check; the trusted
    # product consent probe is mocked above. No real profile is accessed.
    [IO.File]::WriteAllBytes((Join-Path $root 'starter-consent.bin'),[byte[]]@(42))
    $run=Begin
    Eq ($null -ne $run) $true 'atomic verified startup readback'
    $settings.Epoch=$run.Epoch
    $running=ReadLifecycle
    Eq $running.status 'Running' 'startup cannot arm the starter'
    Eq $running.epoch $run.Epoch 'exact startup epoch'
    Eq $running.schema 1 'exact lifecycle schema'
    Eq $running.scope 'CafeHomeStarterLifecycle' 'exact lifecycle scope'
    Eq $running.epoch.StartsWith($ctx.BootScope) $true 'boot prefix'

    Eq (Quit $run $false) 'NotRequested' 'ordinary Quit cannot arm'
    Eq $settings.DrainCalls 0 'ordinary Quit cannot consult arm hook'
    $settings.Drained=$false
    Eq (Quit $run) 'NotDrained' 'undrained worker remains unarmed'
    $settings.Drained=$true;$settings.NoJob=$false
    Eq (Quit $run) 'NotDrained' 'active job remains unarmed'
    $settings.NoJob=$true;$settings.Normal=$false
    Eq (Quit $run) 'NotDrained' 'forced or abnormal stop remains unarmed'
    $settings.Normal=$true;$settings.OwnsGate=$false
    Eq (Quit $run) 'NotDrained' 'exited or ambiguous worker ownership cannot arm'
    $settings.OwnsGate=$true;$settings.Pair='f'*64
    Eq (Quit $run) 'NotEligible' 'different current pairing cannot arm'
    $settings.Pair=$ctx.PairTag;$settings.Consent=$false
    Eq (Quit $run) 'NotEligible' 'local off or revoked consent cannot arm'
    $settings.Consent=$true
    $settings.LoseOnSecond=$true;$settings.DrainCalls=0
    Eq (Quit $run) 'NotEligible' 'drainage ambiguity under the write fence must fail closed'
    Eq (ReadLifecycle).status 'Running' 'failed second probe leaves producer disarmed'
    $settings.LoseOnSecond=$false

    Eq (Quit $run) 'QuitArmed' 'explicit normal local Quit arms after positive drainage'
    $armed=ReadLifecycle
    Eq $armed.status 'QuitArmed' 'exact protected readback'
    Eq ($armed.epoch -cne $run.Epoch) $true 'new Quit epoch nets a fresh owner request'
    Eq $armed.pairTag $ctx.PairTag 'same pairing binding'
    Eq (Quit $run) 'StaleRun' 'cannot repeat a stale startup ticket'
    Eq (ReadLifecycle).epoch $armed.epoch 'no change after stale ticket'

    $second=Begin
    Eq (ReadLifecycle).status 'Running' 'new startup invalidates prior Quit'
    Eq ((ReadLifecycle).epoch -cne $armed.epoch) $true 'new startup epoch'
    Eq (Quit $run) 'StaleRun' 'old process epoch cannot replace new Running record'
    $settings.Epoch=$second.Epoch
    $ctx.ProcessStartUtcTicks++
    Eq (Quit $second) 'NotEligible' 'recycled PID must not reuse startup proof'
    $ctx.ProcessStartUtcTicks--
    $locked=[IO.FileStream]::new((Join-Path $root 'starter-lifecycle.lock'),'Open','ReadWrite','None')
    try{
        Eq ($null -eq (Begin)) $true 'busy publisher lock cannot claim startup invalidated'
        Eq (Quit $second) 'Unavailable' 'busy writer must not claim Quit armed'
    }finally{$locked.Dispose()}
    Eq (ReadLifecycle).status 'Running' 'failed lock did not arm'
    $changed=[IO.File]::ReadAllBytes((Join-Path $root 'starter-lifecycle.bin'))
    $changed[$changed.Length-1]=$changed[$changed.Length-1] -bxor 1
    [IO.File]::WriteAllBytes((Join-Path $root 'starter-lifecycle.bin'),$changed)
    Eq (Quit $second) 'Unavailable' 'corrupted DPAPI evidence cannot be armed'
    Write-Host 'Starter lifecycle fixture passed: actual DPAPI/atomic write-through/readback, modeled agent task drainage and owner trust. No installed profile touched.'
}finally{
    if([IO.Path]::GetFullPath($fixture) -ceq (Join-Path $temp $ticket) -and [IO.Directory]::Exists($fixture)){
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}
