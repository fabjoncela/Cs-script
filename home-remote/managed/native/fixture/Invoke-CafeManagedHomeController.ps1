#Requires -Version 5.1
param(
    [Parameter(Mandatory)][ValidateSet('HomeMigrate','HomeSignIn','HomeDesktop','HomeStarter','HomeStatus','Scheduled')][string]$Operation
)
$ErrorActionPreference = 'Stop'
if (Test-Path Env:CAFE_FIXTURE_CALLER_GUARD) { exit 58 }
if($Operation -ceq 'HomeDesktop'){
    if($env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS -cnotmatch '\A[0-9]{1,5},[0-9]{1,5},[0-9]{1,5}\z'){exit 59}
}elseif($env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS){exit 59}
if($Operation -ceq 'HomeStatus'){
    [Console]::Error.WriteLine('fixture private stderr must not pass')
    [Console]::WriteLine('{"schema":1,"status":"HomeStatusUnavailable"}')
    exit 0
}
Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerFixture.psm1') -ErrorAction Stop
exit (Get-CafeFixtureExit -Operation $Operation)
