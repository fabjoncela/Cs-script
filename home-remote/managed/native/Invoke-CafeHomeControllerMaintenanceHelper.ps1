#Requires -Version 5.1
param([Parameter(Mandatory)][ValidateSet('ControllerMaintenance')][string]$Operation)
# Build-only review candidate. The native entry and resource closure are
# authenticatable independently; do not accept an unimplemented ownership
# or release bridge as authority. No installed state is inspected or modified.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceWitness.psm1') -DisableNameChecking
exit 78
