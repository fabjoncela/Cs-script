#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ManagedReleaseFixtureEvidence.psm1') -Force
function Job([string]$Name,[string]$Conclusion,[string[]]$Steps=@()){
    [pscustomobject]@{name=$Name;conclusion=$Conclusion;status='completed';run_attempt=1;steps=@($Steps|ForEach-Object{[pscustomobject]@{name=$_;conclusion='success'}})}
}
$old=@((Job 'fixtures' 'success' @('Disposable release and rollback fixtures')),(Job 'center-status-only-candidate' 'success'),(Job 'candidate' 'skipped'),(Job 'continue-routine' 'skipped'),(Job 'publish-home' 'skipped'))
Assert-CafeSelectedCenterBuildJobs ([pscustomobject]@{total_count=5;jobs=$old})
$new=@((Job 'fixtures' 'success' @('Verify exact fixture inventory and aggregate refusal behavior','Require every selected fixture family to succeed')))+$old[1..4]+@((Job 'fixture-center-starter' 'success' @('Disposable Center, release-locator and Starter fixtures')),(Job 'fixture-package' 'success' @('Disposable package, proof and first-install fixtures')),(Job 'fixture-home-lifecycle' 'success' @('Disposable Home lifecycle, update and settings fixtures')),(Job 'fixture-core-extra' 'skipped'))
Assert-CafeSelectedCenterBuildJobs ([pscustomobject]@{total_count=9;jobs=$new})
function Refuse($Rows,[int]$Count){$denied=$false;try{Assert-CafeSelectedCenterBuildJobs ([pscustomobject]@{total_count=$Count;jobs=$Rows})}catch{$denied=$true};if(-not $denied){throw 'Unexpected partial/new job inventory accepted.'}}
$bad=@($old|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[0].PSObject.Properties.Remove('steps');Refuse $bad 5
$bad=@($old|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[0].steps[0].name='Wrong old step';Refuse $bad 5
$bad=@($old|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[0].steps[0].conclusion='skipped';Refuse $bad 5
$bad=@($new[0..4]|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[0].steps=@();Refuse $bad 5
Refuse ($new[0..4]) 5
Refuse ($new[0..7]) 8
Refuse ($new+@(Job 'fixture-extra' 'success')) 10
Refuse ($new[0..7]+@(Job 'fixture-package' 'success')) 9
Refuse $new 5
$bad=@($new|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[6].conclusion='failure';Refuse $bad 9
$bad=@($new|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[0].steps[1].conclusion='skipped';Refuse $bad 9
$bad=@($new|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[-1].conclusion='success';Refuse $bad 9
$bad=@($new|ForEach-Object{$_|ConvertTo-Json -Depth 6|ConvertFrom-Json});$bad[7].run_attempt=2;Refuse $bad 9
'PASS: exact historical 5 and sharded 9 job inventories; partial/extra/missing/failed/wrong attempt and aggregate step refusal.'
