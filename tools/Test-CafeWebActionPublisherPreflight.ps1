#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ArtifactRepository,[Parameter(Mandatory)][string]$ApprovedSource,
    [Parameter(Mandatory)][string]$ApprovedLauncherSha256,[Parameter(Mandatory)][string]$ApprovedGraphicsBlob,[Parameter(Mandatory)][string]$ApprovedGraphicsSha256)
$ErrorActionPreference='Stop'
$native=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$publisher=Join-Path $PSScriptRoot 'Publish-WebActionPackage.ps1'
function Test-Offline([string]$Source,[string]$Launcher,[string]$Blob,[string]$Graphics,[bool]$Pass,[string]$Expected){
    # Unreachable fixture origin: any accidental network call fails. No live
    # token, PUT, launcher invocation, or publication path is exercised.
    $oldPreference=$ErrorActionPreference
    try{$ErrorActionPreference='Continue'
    $output=(& $native -NoProfile -NonInteractive -File $publisher -ArtifactRepository $ArtifactRepository -ApprovedSource $Source -ApprovedLauncherSha256 $Launcher -ApprovedGraphicsBlob $Blob -ApprovedGraphicsSha256 $Graphics -OfflinePreflightOnly -BaseUrl 'http://127.0.0.1:1' 2>&1|Out-String);$exitCode=$LASTEXITCODE
    }finally{$ErrorActionPreference=$oldPreference}
    if(($exitCode -eq 0) -ne $Pass -or -not $output.Contains($Expected)){throw 'Unexpected offline preflight result.'}
}
Test-Offline $ApprovedSource $ApprovedLauncherSha256 $ApprovedGraphicsBlob $ApprovedGraphicsSha256 $true 'All seven fixed Web Runner action markers verified.'
Test-Offline ('f'*40) $ApprovedLauncherSha256 $ApprovedGraphicsBlob $ApprovedGraphicsSha256 $false 'exact independently approved source'
Test-Offline $ApprovedSource ('f'*64) $ApprovedGraphicsBlob $ApprovedGraphicsSha256 $false 'independently approved SHA-256'
Test-Offline $ApprovedSource $ApprovedLauncherSha256 'b6fa5619e13df559b40c02cd8a11d9d7cd99d7e8' $ApprovedGraphicsSha256 $false 'reviewed pin'
Test-Offline $ApprovedSource $ApprovedLauncherSha256 $ApprovedGraphicsBlob ('f'*64) $false 'independently approved Git blob/SHA-256'
$runner=[IO.File]::ReadAllBytes((Join-Path $ArtifactRepository 'web-runner/CafeLauncherWebRunner.cs'))
$launcher=[IO.File]::ReadAllText((Join-Path $ArtifactRepository 'cafe.bat')).Replace('# CAFE_WEB_DO_ALL_LOGFC_V1','# missing required Do All marker')
$rejected=$false
try{& (Join-Path $PSScriptRoot 'Test-CafeWebActionPackageCoverage.ps1') -RunnerBytes $runner -LauncherBytes ([Text.Encoding]::UTF8.GetBytes($launcher))}catch{$rejected=$true}
if(-not $rejected){throw 'Missing required marker was accepted.'}
Write-Host 'PASS: exact offline release checks and stale/incorrect input refusal; no real service mutation.'
# The final inert negative probe intentionally returns nonzero; all assertions passed.
exit 0
