#Requires -Version 5.1
param([string]$FixtureController)
Set-StrictMode -Version Latest;$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Read-CafePairedStarterBaselineReview.ps1')
function Assert([bool]$Ok,[string]$Label){if(-not $Ok){throw $Label}}
$bad=Join-Path ([IO.Path]::GetTempPath()) ('CafePairedReviewRejected-'+[guid]::NewGuid().ToString('N')+'.bin')
[IO.File]::WriteAllText($bad,'inert test only')
$h=[IO.FileStream]::new($bad,'Open','Read','Read')
try{$failed=$false;try{Read-CafePairedStarterBaselineControllerResources $h|Out-Null}catch{$failed=$_.Exception.Message -match 'digest mismatch'};Assert $failed 'Unproved image was admitted.'}finally{$h.Dispose();[IO.File]::Delete($bad)}
Assert (-not (Test-CafePairedStarterBaselineBoot $null $null 'not-an-account')) 'Missing real Boot authorized private review.'
$pins=Get-CafePairedStarterBaselinePins
Assert ($pins.homeVersion -ceq '2026.12.24.20' -and $pins.version -ceq '2026.12.23.3' -and $pins.runId -eq 51301180534L) 'Exact baseline changed.'
if($FixtureController){
    $h=[IO.FileStream]::new($FixtureController,'Open','Read','Read')
    try{
        $h.Position=10;$resources=Read-CafePairedStarterBaselineControllerResources $h
        Assert ($resources.Count -eq 39 -and $h.Position -eq 10) 'Resource count/position mismatch.'
        $signin=[Text.UTF8Encoding]::new($false,$true).GetString($resources['CafeManagedGitHubHomeSignIn.psm1'].Bytes)
        Assert ($signin.Contains('NoteProperty StarterReviewPrepare') -and $signin.Contains('NoteProperty StarterReviewedPilotTrial') -and $signin.Contains('function Get-CafeHomeControllerReadOnlyStatus') -and -not $signin.Contains('NoteProperty StarterPreparePilot')) 'Exact reviewed .20 private resource capability mismatch.'
        'PASS: exact genuine .20 image, bounded 41 resources / 39 inherited modules, desired private callbacks, no native execution.'
    }finally{$h.Dispose()}
}
'PASS: fixed exact .20/.23.3 pin, unproved image and missing genuine Boot refused. No actual paired operation.'
