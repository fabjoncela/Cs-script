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
# The independently supplied commit and ordinary blob identity must not be
# resolved through an alternate repository, index, namespace or object store.
$unsafe=@('GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_COMMON_DIR','GIT_NAMESPACE','GIT_REPLACE_REF_BASE','GIT_SHALLOW_FILE','GIT_QUARANTINE_PATH','GIT_CEILING_DIRECTORIES','GIT_DISCOVERY_ACROSS_FILESYSTEM','GIT_PREFIX','GIT_INTERNAL_SUPER_PREFIX')
foreach($variable in @(Get-ChildItem Env:)){
    if($variable.Name -iin $unsafe -or $variable.Name -ilike 'GIT_CONFIG*'){throw 'Redirected Git repository or configuration environment is not accepted.'}
}
$git=(Get-Command git.exe -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
$top=& $git --no-replace-objects -C $repo rev-parse --show-toplevel
if($LASTEXITCODE -or [IO.Path]::GetFullPath($top) -ine $repo){throw 'Unexpected reviewer Git root.'}
$sha=& $git --no-replace-objects -C $repo rev-parse HEAD
if($LASTEXITCODE -or $sha -cne $ApprovedReviewerSourceSha){throw 'Expected separately approved reviewer source checkout.'}
$dirty=@(& $git --no-replace-objects -C $repo status --porcelain)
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
    # Resolve only an ordinary committed Git blob. Do not build from a
    # worktree that may conceal edits via skip-worktree, assume-unchanged or filters.
    $record=@(& $git --no-replace-objects -C $repo ls-tree $sha -- $Name)
    if($LASTEXITCODE -or $record.Count -ne 1 -or $record[0] -cnotmatch ('\A100(?:644|755) blob ([a-f0-9]{40})\t'+[regex]::Escape($Name)+'\z')){throw 'Expected ordinary committed reviewer source blob.'}
    $object=$Matches[1]
    $index=@(& $git --no-replace-objects -C $repo ls-files -v -- $Name)
    if($LASTEXITCODE -or $index.Count -ne 1 -or $index[0] -cne ('H '+$Name)){throw 'Reviewer source must not be hidden or assume-unchanged.'}
    $attrs=@(& $git --no-replace-objects -C $repo check-attr filter working-tree-encoding -- $Name)
    if($LASTEXITCODE -or $attrs.Count -ne 2 -or @($attrs|Where-Object {$_ -cnotmatch ': (?:unspecified|unset)$'}).Count){throw 'Filtered reviewer source is not accepted.'}
    $info=[Diagnostics.ProcessStartInfo]::new($git,('--no-replace-objects cat-file blob '+$object))
    $info.WorkingDirectory=$repo;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $proc=[Diagnostics.Process]::Start($info)
    $buffer=[IO.MemoryStream]::new()
    try{
        $err=$proc.StandardError.ReadToEndAsync()
        $chunk=[byte[]]::new(8192)
        while(($n=$proc.StandardOutput.BaseStream.Read($chunk,0,$chunk.Length)) -gt 0){
            if($buffer.Length+$n -gt 2MB){throw 'Committed reviewer source too large.'}
            $buffer.Write($chunk,0,$n)
        }
        if(-not $proc.WaitForExit(5000) -or $proc.ExitCode -ne 0 -or -not $err.Wait(1000) -or $err.Result){throw 'Unable to obtain exact committed reviewer blob.'}
        $bytes=$buffer.ToArray()
    }finally{
        if(-not $proc.HasExited){$proc.Kill();$null=$proc.WaitForExit(3000)}
        $proc.Dispose();$buffer.Dispose()
    }
    if($bytes.Length -lt 1){throw 'Empty committed source.'}
    # Recompute the Git object identity from the actual bytes (including
    # the canonical blob header), independent of git cat-file's resolution.
    $header=[Text.Encoding]::ASCII.GetBytes(('blob '+$bytes.Length.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]0))
    $oidHash=[Security.Cryptography.SHA1]::Create()
    try{
        $null=$oidHash.TransformBlock($header,0,$header.Length,$header,0)
        $null=$oidHash.TransformFinalBlock($bytes,0,$bytes.Length)
        $actualOid=[BitConverter]::ToString($oidHash.Hash).Replace('-','').ToLowerInvariant()
    }finally{$oidHash.Dispose()}
    if($actualOid -cne $object){throw 'Committed reviewer source does not match the ordinary Git blob identity.'}
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $sourceText=$utf8.GetString($bytes)
    $held=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        if($held.Length -lt 1 -or $held.Length -gt 2MB){throw 'Unexpected worktree source length.'}
        $local=[byte[]]::new([int]$held.Length);$offset=0
        while($offset -lt $local.Length){$n=$held.Read($local,$offset,$local.Length-$offset);if($n -le 0){throw 'Truncated worktree source.'};$offset+=$n}
        if($held.ReadByte() -ne -1){throw 'Worktree source exceeds declared size.'}
        # Only CRLF checkout normalization is tolerated. Generated code
        # always uses the raw committed blob, not worktree bytes.
        $localText=$utf8.GetString($local)
        $crlf=[string][char]13+[char]10;$lf=[string][char]10
        if($localText -cne $sourceText -and $localText.Replace($crlf,$lf) -cne $sourceText){throw 'Working source differs from committed reviewer blob.'}
    }finally{$held.Dispose()}
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($sourceText,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Invalid trusted reviewer source.'}
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
    [ordered]@{name=$Name;sha256=$digest;base64=[Convert]::ToBase64String($bytes)}
}
$null=Read-CafeReviewLeaf 'launcher/managed/New-CafeHomeFirstEnrollmentReviewCompanion.ps1'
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
echo Review only. It cannot install or activate. Use the independently authenticated Home reviewer with the approved companion SHA-256.
exit /b 1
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
