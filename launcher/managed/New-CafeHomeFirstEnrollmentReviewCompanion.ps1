#Requires -Version 5.1
# Build a review-only companion from an independently authenticated checkout
# and separate plan/pins. This never creates activation authority.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputPath,
      [Parameter(Mandatory)][Collections.IDictionary]$ApprovedPlan,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedReviewerSourceSha,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedWorkflowSha,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedArchiveSha256,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedProofSha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$sha=git -C $repo rev-parse HEAD
if($LASTEXITCODE -or $sha -cne $ApprovedReviewerSourceSha){throw 'Expected separately approved reviewer source checkout.'}
$dirty=@(git -C $repo status --porcelain)
if($LASTEXITCODE -or $dirty.Count){throw 'Expected clean reviewed checkout.'}
$fields=@('setupVersion','setupSourceSha','runtimeVersion','runtimeSourceSha','minimumRuntimeVersion','runtimeManifestSha256','runtimeZipSha256','runtimeProofSha256','controllerSha256','controllerProofSha256')
if($ApprovedPlan.Count -ne $fields.Count){throw 'Invalid independent Home enrollment plan.'}
$plan=[ordered]@{}
foreach($name in $fields){
    if($name -cnotin @($ApprovedPlan.Keys) -or $ApprovedPlan[$name] -isnot [string]){throw 'Incomplete independent plan.'}
    $value=$ApprovedPlan[$name]
    if($name.EndsWith('Sha256')){
        if($value -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid exact artifact digest.'}
    }elseif($name.EndsWith('Sha')){
        if($value -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid exact source digest.'}
    }else{
        if($value -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid exact Home version.'}
        $null=[datetime]::ParseExact($value.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture)
    }
    $plan[$name]=$value
}
if([version]$plan.runtimeVersion -le [version]$plan.minimumRuntimeVersion){throw 'Independent Home runtime must be newer than its floor.'}
function Read-CafeReviewLeaf([string]$Name) {
    $path=Join-Path $repo ($Name.Replace([char]47,[char]92))
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or [bool]($a -band [IO.FileAttributes]::Directory) -ne ($p -ine $path)){throw 'Unsafe reviewed source leaf.'}
    }
    $bytes=[IO.File]::ReadAllBytes($path)
    if($bytes.Length -lt 1 -or $bytes.Length -gt 2MB){throw 'Unexpected source size.'}
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput([Text.UTF8Encoding]::new($false,$true).GetString($bytes),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Invalid trusted reviewer source.'}
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
    [ordered]@{name=$Name;sha256=$digest;base64=[Convert]::ToBase64String($bytes)}
}
$leaves=@(foreach($name in @(
    'launcher/managed/CafeManagedGitHubHomeFirstEnrollmentBuild.psm1',
    'launcher/managed/CafeManagedInstallerAttestation.psm1',
    'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1',
    'launcher/managed/CafeManagedGitHubReleaseLocator.psm1',
    'launcher/managed/CafeManagedGitHubHomeControllerInstall.psm1',
    'home-remote/managed/CafeManagedCore.psm1',
    'home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1')){
        Read-CafeReviewLeaf $name
    })
$pins=[ordered]@{reviewerSourceSha=$ApprovedReviewerSourceSha;workflowSha=$ApprovedWorkflowSha
    verifierSha256=$IndependentVerifierSha256;rootSha256=$IndependentRootSha256;archiveSha256=$ApprovedArchiveSha256;proofSha256=$ApprovedProofSha256}
$data=ConvertTo-Json -InputObject ([ordered]@{schema=1;scope='CafeHomeIndependentDeliveryReviewOnly';activationAuthorized=$false;plan=$plan;pins=$pins;sourceLeaves=$leaves}) -Depth 6 -Compress
if($data.Contains("'")){throw 'Unexpected plan encoding.'}
$payloadLeaf=Read-CafeReviewLeaf 'launcher/managed/CafeHomeFirstEnrollmentReviewCompanion.ps1'
$payload=[Text.UTF8Encoding]::new($false,$true).GetString([Convert]::FromBase64String($payloadLeaf.base64))
$invoke=@'
$cfg=ConvertFrom-Json -InputObject $encodedReview
if($cfg.schema -ne 1 -or $cfg.scope -cne 'CafeHomeIndependentDeliveryReviewOnly' -or $cfg.activationAuthorized -isnot [bool] -or $cfg.activationAuthorized){throw 'Unexpected Home review manifest.'}
$approved=@{};foreach($field in $cfg.plan.PSObject.Properties){$approved[$field.Name]=$field.Value}
try{
    $inputFolder=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($env:CAFE_HOME_ENROLLMENT_REVIEW))
    $result=Invoke-CafeHomeEnrollmentReviewCompanion $approved $cfg.pins $cfg.sourceLeaves $inputFolder
    Write-Output 'Home delivery proof verified. This is a review copy only; nothing was installed or changed. Wait for separately authorized Managed Home setup.'
}catch{
    Write-Error 'Home delivery verification failed. Nothing was installed or changed. Obtain a separately approved exact review bundle.'
    exit 1
}
'@
$body=$payload+[Environment]::NewLine+('$encodedReview='+"'"+$data+"'")+[Environment]::NewLine+$invoke
$tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors)
if($errors.Count -or $body -match '[^\x09\x0a\x0d\x20-\x7e]'){throw 'Invalid Home companion payload.'}
$head=@'
@echo off
setlocal
set "CAFE_HOME_ENROLLMENT_REVIEW=%~f0"
echo Managed Home independent review only. It cannot install or activate.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$ErrorActionPreference='Stop'; $l=[IO.File]::ReadAllLines($env:CAFE_HOME_ENROLLMENT_REVIEW); $i=[Array]::IndexOf($l,'# CAFE_HOME_REVIEW_PAYLOAD'); if($i -lt 0){throw 'Home review payload missing.'}; & ([scriptblock]::Create(($l[($i+1)..($l.Length-1)] -join [Environment]::NewLine)))"
exit /b %errorlevel%
# CAFE_HOME_REVIEW_PAYLOAD
'@
$lf=[string][char]10;$crlf=[string][char]13+[char]10
$bytes=[Text.Encoding]::ASCII.GetBytes((($head.TrimEnd()+$lf+$body).Replace($crlf,$lf)).Replace($lf,$crlf))
$out=[IO.Path]::GetFullPath($OutputPath)
if([IO.Path]::GetFileName($out) -cne 'Review-Managed-Home.cmd'){throw 'Use exact review-only filename Review-Managed-Home.cmd.'}
for($p=[IO.Path]::GetDirectoryName($out);$p;$p=[IO.Path]::GetDirectoryName($p)){
    $a=[IO.File]::GetAttributes($p);if($a -band [IO.FileAttributes]::ReparsePoint -or -not ($a -band [IO.FileAttributes]::Directory)){throw 'Unsafe companion output parent.'}
}
$f=[IO.FileStream]::new($out,'CreateNew','Write','None')
try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
[pscustomobject]@{Status='HomeIndependentReviewCompanionBuiltNotAuthorized';ActivationAuthorized=$false;Path=$out;Sha256=(Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLowerInvariant();ReviewerSourceSha=$sha}
