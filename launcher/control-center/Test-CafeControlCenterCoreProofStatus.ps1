#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenterCoreProofStatus.ps1')
$module=Import-Module (Join-Path $PSScriptRoot '../managed/CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking
$owner='S-1-5-21-100-200-300-1001'
$policy=@{Version='2026.12.24.5';MinimumVersion='2026.12.24.4';ApprovedSourceSha=('a'*40);IndependentVerifierSha256=('b'*64);IndependentRootSha256=('c'*64)}
$generated=& $module {param($o,$p) New-CoreEntryPlan $o $p} $owner $policy
$dir=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreStatusFixture-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir);$file=Join-Path $dir 'cafe.bat'
function Read-Fixture([byte[]]$Bytes){
    [IO.File]::WriteAllBytes($file,$Bytes)
    $h=[IO.FileStream]::new($file,'Open','Read','Read')
    try{return Read-CafeCenterCoreEntryPlan $h}finally{$h.Dispose()}
}
try{
    $plan=Read-Fixture $generated.Entry
    if($plan.Owner -cne $owner -or $plan.Version -cne $policy.Version -or $plan.Minimum -cne $policy.MinimumVersion -or $plan.Source -cne $policy.ApprovedSourceSha -or $plan.GhPin -cne $policy.IndependentVerifierSha256 -or $plan.RootPin -cne $policy.IndependentRootSha256){throw 'Exact enrollment mismatch.'}
    if($plan.Pins.Count -ne $generated.Pins.Count){throw 'Closure mismatch.'}; foreach($leaf in $plan.Pins.Keys){if($plan.Pins[$leaf] -cne $generated.Pins[$leaf]){throw 'Closure pin mismatch.'}}
    $bad=[Text.Encoding]::ASCII.GetBytes('@echo off');$rejected=$false;try{$null=Read-Fixture $bad}catch{$rejected=$true};if(-not $rejected){throw 'Raw BAT accepted.'}
    $text=[Text.Encoding]::ASCII.GetString($generated.Entry);$match=[regex]::Match($text,'-EncodedCommand ([A-Za-z0-9+/=]+)');$decoded=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($match.Groups[1].Value))
    $changed=$decoded.Replace("-Owner '$owner'",'-Owner $env:USERNAME');$b64=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($changed));$rejected=$false;try{$null=Read-Fixture ([Text.Encoding]::ASCII.GetBytes($text.Replace($match.Groups[1].Value,$b64)))}catch{$rejected=$true};if(-not $rejected){throw 'Dynamic enrollment accepted.'}
    'PASS: exact generated stable entry literal enrollment and fixed closure parsed without executing BAT; raw/dynamic input refused.'
}finally{[IO.File]::Delete($file);[IO.Directory]::Delete($dir,$false);Remove-Module $module -Force}
