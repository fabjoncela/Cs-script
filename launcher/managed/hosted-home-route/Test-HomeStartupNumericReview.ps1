#Requires -Version 5.1
# Inert synthetic numeric strings only; no attestation substitutes or UI.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartupNumericReview.psm1') -Force
function Assert-True($Condition,[string]$Label){if(-not $Condition){throw $Label}}
function Assert-Refuses([scriptblock]$Run){$failed=$false;try{$null=& $Run}catch{$failed=$true};if(-not $failed){throw 'Invalid numeric evidence accepted.'}}
$prefix='2026-12-27T17:00:00.0000000Z HomeDesktopStartup '
$dispatch=ConvertFrom-CafeHomeDesktopStartupTimingLine ($prefix+'PayloadDispatch NativePreflight=10ms RuntimeProof=640ms RunspaceSetup=30ms')
Assert-True ($dispatch.Outcome -ceq 'PayloadDispatch' -and $dispatch.Stages.RuntimeProof -eq 640 -and $null -eq $dispatch.Stages.HeldPayload -and 'HeldPayload' -cin $dispatch.Unknown -and $dispatch.Unknown.Count -eq 11) 'Partial dispatch mislabeled.'
$abort=ConvertFrom-CafeHomeDesktopStartupTimingLine ($prefix+'Aborted ActivityFence=0ms')
Assert-True ($abort.Outcome -ceq 'Aborted' -and 0 -eq $abort.Stages.ActivityFence -and $abort.Unknown.Count -eq 13) 'Abort or genuine zero lost.'
$capped=ConvertFrom-CafeHomeDesktopStartupTimingLine ($prefix+'PayloadDispatch NativePreflight=60000ms ControllerBootstrap=60000ms RuntimeProof=60000ms RunspaceSetup=59999ms')
Assert-True ($capped.CappedAtLeast60000Ms.Count -eq 3 -and $null -eq $capped.Stages.NativePreflight -and
    $null -eq $capped.Stages.ControllerBootstrap -and $null -eq $capped.Stages.RuntimeProof -and
    $capped.Stages.RunspaceSetup -eq 59999 -and 'RuntimeProof' -cin $capped.Unknown) 'Saturated time counted as exact.'
foreach($bad in @('PayloadDispatch RuntimeProof=1ms RuntimeProof=2ms','PayloadDispatch RuntimeProof=1ms NativePreflight=1ms','PayloadDispatch runtimeproof=1ms','PayloadDispatch RuntimeProof=60001ms','PayloadDispatch RuntimeProof=1ms Unexpected=1ms','PayloadDispatch RuntimeProof=1ms ','PayloadDispatch RuntimeProof=1ms  RunspaceSetup=2ms')){
    Assert-Refuses {ConvertFrom-CafeHomeDesktopStartupTimingLine ($prefix+$bad)}
}
Assert-Refuses {ConvertFrom-CafeHomeDesktopStartupTimingLine '2026-02-30T17:00:00.0000000Z HomeDesktopStartup Aborted '}
$end='    |    App-observed wait time; overlapping requests are shown individually. Latest 500 operations.'
$paint=ConvertFrom-CafeHomeStartupTimingHeader ('First dashboard paint: 1,245.0 ms    |    Startup checks: 3,001.5 ms (complete)'+$end) 'Read source: Backend API'
Assert-True ($paint.PaintMs -eq 1245 -and $paint.ChecksMs -eq 3001.5 -and $paint.ChecksComplete -and $paint.ReadSource -ceq 'Backend') 'Existing app clock projection differs.'
$pending=ConvertFrom-CafeHomeStartupTimingHeader ('First dashboard paint: pending    |    Startup checks: 125.0 ms (in progress)'+$end) 'Unknown'
Assert-True ($null -eq $pending.PaintMs -and $null -eq $pending.ChecksMs -and -not $pending.ChecksComplete) 'Pending clock was converted to success.'
$fallback=ConvertFrom-CafeHomeStartupTimingHeader ('First dashboard paint: 35.5 ms    |    Startup checks: 125.0 ms (complete)'+$end) 'Read source: Local pending edits'
Assert-True ($fallback.ReadSource -ceq 'LocalPending') 'Pending edits mislabeled as fresh.'
Assert-Refuses {ConvertFrom-CafeHomeStartupTimingHeader ('First dashboard paint: pending    |    Startup checks: 125.0 ms (complete)'+$end) 'Unknown'}
Assert-Refuses {ConvertFrom-CafeHomeStartupTimingHeader ('First dashboard paint: 135.0 ms    |    Startup checks: 125.0 ms (complete)'+$end) 'Unknown'}
Assert-Refuses {ConvertFrom-CafeHomeStartupTimingHeader ('First dashboard paint: 15.0 ms    |    Startup checks: 125.0 ms (complete)'+$end) 'Unexpected'}
$stats=Get-CafeHomeStartupNumericSummary @(3000,1000,2000,4000) -UnknownCount 1
Assert-True ($stats.KnownCount -eq 4 -and $stats.UnknownCount -eq 1 -and $stats.MedianMs -eq 2500 -and $stats.WorstMs -eq 4000) 'Median/worst projection differs.'
$stats=Get-CafeHomeStartupNumericSummary @() -UnknownCount 3
Assert-True ($stats.KnownCount -eq 0 -and $stats.UnknownCount -eq 3 -and $null -eq $stats.MedianMs -and $null -eq $stats.WorstMs) 'Unknown metric became measured.'
Assert-Refuses {Get-CafeHomeStartupNumericSummary @([double]::NaN)}
Assert-Refuses {Get-CafeHomeStartupNumericSummary @(120001)}
Assert-Refuses {Get-CafeHomeStartupNumericSummary @(1,$null,2)}
Assert-Refuses {Get-CafeHomeStartupNumericSummary @($true)}
Assert-Refuses {Get-CafeHomeStartupNumericSummary @('0')}
Assert-Refuses {Get-CafeHomeStartupNumericSummary @(1) -UnknownCount $true}
Assert-Refuses {Get-CafeHomeStartupNumericSummary @(1) -UnknownCount '1'}
'PASS: fixed Home dispatch/app clocks, unknown/aborted/source isolation, bounded median/worst; inert numeric fixture only.'
