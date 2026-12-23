#Requires -Version 5.1
param(
    [Parameter(Mandatory)][ValidateSet('HomeMigrate','HomeSignIn','HomeDesktop','HomeStarter','Scheduled')][string]$Operation
)
$ErrorActionPreference = 'Stop'
if (Test-Path Env:CAFE_FIXTURE_CALLER_GUARD) { exit 58 }
Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerFixture.psm1') -ErrorAction Stop
exit (Get-CafeFixtureExit -Operation $Operation)
