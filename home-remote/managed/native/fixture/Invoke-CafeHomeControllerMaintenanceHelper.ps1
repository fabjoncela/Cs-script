#Requires -Version 5.1
param([Parameter(Mandatory)][ValidateSet('ControllerMaintenance')][string]$Operation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(Test-Path Env:CAFE_FIXTURE_CALLER_GUARD){exit 58}
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceWitness.psm1') -PassThru -DisableNameChecking
# CAFE_HELPER_INERT_FIXTURE_EXACT_BYTES
# The fixture never touches installed state, scheduler, network or game.
# It admits only the exact two verified native process-exit witnesses.
$ok=& $module {
    $now=[DateTime]::UtcNow.Ticks
    $plan=@{Id=('a'*32);Owner='fixture';Pair=('b'*64);CurrentSha=('c'*64);CandidateSha=('d'*64);SessionId=1;Issued=$now}
    $original=@{Id=10;Started=$now-3;Session=1;Hash=$plan.CurrentSha;Process=@{Id=10;HasExited=$true}}
    $worker=@{Id=11;Started=$now-2;Session=1;Process=@{Id=11;HasExited=$true}}
    if(New-CafeControllerMaintenanceAck $plan $original $worker 'NormalQuit' $true){return $false}
    if(New-CafeControllerMaintenanceAck $plan $original $worker 'Off' $true){return $false}
    if(New-CafeControllerMaintenanceAck $plan $original $worker 'ControllerMaintenance' $false){return $false}
    $ack=New-CafeControllerMaintenanceAck $plan $original $worker 'ControllerMaintenance' $true
    if(-not (Test-CafeControllerMaintenanceAck $plan $ack $original $worker ([DateTime]::UtcNow.Ticks))){return $false}
    $original.Process.HasExited=$false
    if(Test-CafeControllerMaintenanceAck $plan $ack $original $worker ([DateTime]::UtcNow.Ticks)){return $false}
    return $true
}
if($ok -isnot [bool] -or -not $ok){exit 76}
exit 26
