#Requires -Version 5.1
[CmdletBinding()]
param([string]$CoreArchive,[string]$HomeArchive)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$repo=Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $repo 'launcher/managed/review/CafeStartupResidualReview.psm1') -Force -DisableNameChecking
$utf=[Text.UTF8Encoding]::new($false,$true)
function Sha([byte[]]$Bytes){$h=[Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function Assert($Condition,[string]$Reason){if(-not $Condition){throw $Reason}}
function Refuse([scriptblock]$Action,[string]$Reason){$refused=$false;try{& $Action|Out-Null}catch{$refused=$true};Assert $refused $Reason}
function New-Row([string]$Name,[double]$Start,[double]$Elapsed,[bool]$Complete=$true,[string]$Group='Startup',[string]$Outcome='Success'){
    [pscustomobject]@{Name=$Name;Type='Local';Group=$Group;StartOffsetMs=$Start;ElapsedMs=$Elapsed;IsComplete=$Complete;Outcome=$Outcome;HostPath='https://synthetic-secret.invalid/private'}
}
$rows=@(
    (New-Row 'Launcher initialization' 0 100),
    (New-Row 'Review initial gap' 1 9),
    (New-Row 'Display and NVIDIA helper initialization' 2 2),
    (New-Row 'Review device settings' 12 10),
    (New-Row 'Local profile settings load' 24 10),
    (New-Row 'Tools & Apps tiles' 110 12 $true 'Later'),
    (New-Row 'LIVE LOGS controls' 40 0 $false),
    (New-Row 'Dashboard finalization' 95 10),
    (New-Row 'synthetic-secret-label' 98 1)
)
$r=Get-CafeStartupResidualReview -Entries $rows -PaintMs 100.0
Assert ($r.Kind -ceq 'StartupResidualReviewOnly' -and $r.CoveredLeafUnionMs -eq 29 -and $r.UnattributedMs -eq 71) 'Parent/nested/late interval incorrectly counted.'
Assert (($r.Rows|Where-Object {$_.Stage -ceq 'ToolsTiles'}).State -ceq 'Missing') 'Later activity counted as startup.'
Assert (($r.Rows|Where-Object {$_.Stage -ceq 'LogControls'}).ElapsedMs -eq -1) 'Incomplete row treated as zero.'
Assert (($r.Rows|Where-Object {$_.Stage -ceq 'Finalization'}).State -ceq 'IncompleteAtPaint') 'Post-paint completion counted.'
Assert ((($r|ConvertTo-Json -Depth 5) -notmatch 'synthetic-secret|HostPath|https?://')) 'Private row label/path leaked.'
Refuse {Get-CafeStartupResidualReview -Entries ($rows+@(New-Row 'Review device settings' 13 1)) -PaintMs 100.0} 'Duplicate fixed row accepted.'
Refuse {Get-CafeStartupResidualReview -Entries @(New-Row 'Review device settings' ([double]::NaN) 1) -PaintMs 100.0} 'Nonfinite row accepted.'
Refuse {Get-CafeStartupResidualReview -Entries @() -PaintMs ([double]::PositiveInfinity)} 'Nonfinite paint accepted.'
Refuse {Get-CafeStartupResidualReview -Entries @(New-Row 'Review device settings' 119999 2) -PaintMs 100.0} 'Out-of-bound interval accepted.'
$raw=[IO.File]::ReadAllBytes((Join-Path $repo 'cafe.bat'));$rawText=$utf.GetString($raw)
# Compile only the exact existing native timing-entry/trace classes, not any
# launcher functions. This proves actual snapshot interface compatibility and
# exercises a synthetic elapsed interval without UI, profiles or network.
$traceStart=$rawText.IndexOf('public sealed class CafeTimingEntry {',[StringComparison]::Ordinal)
$traceEnd=$rawText.IndexOf("'@`r`n[System.Windows.Forms.Application]::EnableVisualStyles()",$traceStart,[StringComparison]::Ordinal)
if($traceStart -lt 0 -or $traceEnd -le $traceStart){throw 'Exact native trace source not found.'}
$trace=$rawText.Substring($traceStart,$traceEnd-$traceStart)
if($trace -notmatch 'public static class CafeTimingTrace' -or $trace -match 'Add-Type|DllImport|Process.Start|WebClient|HttpWebRequest'){throw 'Unexpected native timing-only source.'}
Add-Type -Language CSharp -TypeDefinition ("using System; using System.Collections.Generic; using System.Collections.Concurrent; using System.Diagnostics; using System.Threading; using System.Text.RegularExpressions;`r`n"+$trace)
$id=[CafeTimingTrace]::Start('Local','Review device settings','','Startup');[Threading.Thread]::Sleep(5);[CafeTimingTrace]::Complete($id,'Success',0);[CafeTimingTrace]::MarkDashboardReady()
$actual=Get-CafeStartupResidualReview -Entries ([CafeTimingTrace]::Snapshot()) -PaintMs ([CafeTimingTrace]::DashboardReadyMs)
Assert (($actual.Rows|Where-Object {$_.Stage -ceq 'DeviceSettings'}).State -ceq 'Measured') 'Actual timing trace projection failed.'
Assert ($actual.CoveredLeafUnionMs -gt 0 -and $actual.UnattributedMs -ge 0) 'Actual numeric trace not bounded.'
# Raw structural test only; no payload is executed or materialized.
$rawSha=Sha $raw;$candidate=New-CafeStartupResidualReviewSource -LauncherBytes $raw -ExpectedSha256 $rawSha
Assert ($candidate.Kind -ceq 'StartupResidualSourceReviewOnly' -and $candidate.OriginalSha256 -ceq $rawSha -and $candidate.CandidateSha256 -cne $rawSha -and $candidate.InsertedBlocks -eq 8) 'Raw review source structural split failed.'
Refuse {New-CafeStartupResidualReviewSource -LauncherBytes $raw -ExpectedSha256 ('0'*64)} 'Wrong source digest accepted.'
$changed=$utf.GetBytes($rawText.Replace("`r`nLoad-FaceitDeviceSettingsAtStartup`r`n","`r`nLoad-FaceitDeviceSettingsAtStartup`r`nLoad-FaceitDeviceSettingsAtStartup`r`n"))
Refuse {New-CafeStartupResidualReviewSource -LauncherBytes $changed -ExpectedSha256 (Sha $changed)} 'Duplicate top-level anchor accepted.'
Refuse {New-CafeStartupResidualReviewSource -LauncherBytes $candidate.ReviewLauncherBytes -ExpectedSha256 $candidate.CandidateSha256} 'Review source reinstrumentation accepted.'
function Test-Archive([string]$Path,[string]$ZipSha,[string]$PayloadSha,[string]$Family){
    if((Get-Item -LiteralPath $Path).Length -gt 16MB){throw 'Review archive exceeds bounds.'}
    $zip=[IO.File]::ReadAllBytes($Path);if((Sha $zip) -cne $ZipSha){throw 'Pinned review ZIP differs.'}
    Add-Type -AssemblyName System.IO.Compression
    $mem=[IO.MemoryStream]::new($zip,$false);$archive=[IO.Compression.ZipArchive]::new($mem,[IO.Compression.ZipArchiveMode]::Read,$false)
    try{$entry=$archive.GetEntry('cafe.bat');if(-not $entry -or $entry.Length -gt 4MB){throw 'Review payload bounds differ.'};$st=$entry.Open();$copy=[IO.MemoryStream]::new();try{$st.CopyTo($copy);$payload=$copy.ToArray()}finally{$copy.Dispose();$st.Dispose()}}finally{$archive.Dispose();$mem.Dispose()}
    $review=New-CafeStartupResidualReviewSource -LauncherBytes $payload -ExpectedSha256 $PayloadSha
    Assert ($review.InsertedBlocks -eq 8 -and $review.CandidateSha256 -cne $PayloadSha) 'Archive review source split differs.'
    Write-Host ('PASS exact '+$Family+' archive source split/reversal; candidate review hash '+$review.CandidateSha256+'; not executed or written.')
}
if($CoreArchive){Test-Archive $CoreArchive 'c4c8516eefb362463ace817ef7c51694bbc5c69502d893751d115bd5a87e3fbe' '2764dcfee3204a1811506f654753c2cc96442b76aeae4b16548018c7c4db15ef' 'Core26.6'}
if($HomeArchive){Test-Archive $HomeArchive '9559078fffad16941d15f058bc0910851f6bee93dbdac5ed30dd2c412d0a7866' '8b78f1a72bb70375748a9e0a1b90a93b2d0ea56521f8e78b55111b995b9a2554' 'Home26.8'}
Write-Host 'PASS numeric-only union projection, bounded invalid/duplicate refusal, actual native timing snapshot, structural exact-source split/reversal. No runtime, UI, proof, or device action.'
