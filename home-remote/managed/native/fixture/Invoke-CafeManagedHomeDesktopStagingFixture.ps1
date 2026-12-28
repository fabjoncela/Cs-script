#Requires -Version 5.1
param([Parameter(Mandatory)][ValidateSet('HomeDesktop')][string]$Operation)
$ErrorActionPreference = 'Stop'
if (Test-Path Env:CAFE_FIXTURE_CALLER_GUARD) { exit 58 }
if ($env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS -cnotmatch '\A[0-9]{1,5},[0-9]{1,5},[0-9]{1,5}\z') { exit 59 }

# All 40 fixed controller resources must still deny writes when the inert
# child starts. Do not import the real controller modules or open a runtime.
$resources = @(Get-ChildItem -LiteralPath $PSScriptRoot -File)
if ($resources.Count -ne 40) { exit 60 }
foreach ($resource in $resources) {
    try {
        $writer = [IO.File]::Open($resource.FullName, 'Open', 'Write', 'Read')
        $writer.Dispose()
        exit 61
    } catch [IO.IOException] {
        if (($_.Exception.HResult -band 0xffff) -ne 32) { exit 62 }
    }
}
# CAFEFIXTURE_DESKTOP_STAGING_EXACT_BYTES
exit 23
