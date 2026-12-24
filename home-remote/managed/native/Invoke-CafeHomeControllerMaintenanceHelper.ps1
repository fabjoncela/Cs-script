#Requires -Version 5.1
param([Parameter(Mandatory)][ValidateSet('ControllerMaintenance')][string]$Operation)
# Build-only review candidate. The native entry and resource closure are
# authenticatable independently; do not accept an unimplemented ownership
# or release bridge as authority. No installed state is inspected or modified.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceWitness.psm1') -DisableNameChecking
$adapter=Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceNativeAdapter.psm1') -PassThru -DisableNameChecking
$result=& $adapter {Invoke-CafeNativeControllerMaintenanceHelperFromIntent}
if($result -cin @('ControllerConfirmedHealthy','PreviousControllerRestoredHealthy')){exit 0}
exit 78
