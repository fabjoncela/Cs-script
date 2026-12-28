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

# Exact reviewed executor functions are defined only, not auto-invoked. The
# actual test-mode guard must refuse before reaching any live root/receipt or
# opening UI. A fixed action-only parameter contract prevents arbitrary args.
. (Join-Path $PSScriptRoot 'Invoke-CafePairedStarterBaselineReview.ps1')
$prior=$env:CAFE_LAUNCHER_TEST_MODE
try{
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    foreach($phase in 'Prepare','Trial'){Assert ((Invoke-CafePairedStarterBaselineReview -Phase $phase) -ceq 'ReviewNotAuthorized') 'Explicit test guard did not refuse before live state.'}
}finally{$env:CAFE_LAUNCHER_TEST_MODE=$prior}
$fn=(Get-Command Invoke-CafePairedStarterBaselineReview -CommandType Function).ScriptBlock.Ast
$source=$fn.Extent.Text
Assert ($fn.Body.ParamBlock.Parameters.Count -eq 1 -and $fn.Body.ParamBlock.Parameters[0].Name.VariablePath.UserPath -ceq 'Phase') 'Reviewed executor accepted caller paths or coordinates.'
Assert ($source.Contains('Get-CafeCenterBoundHomeTrust $root') -and $source.Contains('Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $Owner -AuthenticatedControllerSha256 $Controller -InspectOnly') -and $source.Contains('Test-CafePairedStarterBaselineBoot $boot') -and $source.Contains('Invoke-CafeManagedStarterFirstUseSettings $b $p -PreparePilot') -and $source.Contains('Invoke-CafeManagedStarterFirstUseSettings $b $p -ReviewedPilotTrial') -and -not $source.Contains('AlreadyApproved') -and -not $source.Contains('Stop-Process') -and -not $source.Contains('Start-ScheduledTask')) 'Fixed genuine owner/Boot/consent route changed or bypass added.'
'PASS: reviewed paired executor refuses test mode, fixed Prepare/Trial only and genuine held route/consent call paths. No actual modal, proof acquisition or paired action.'
