#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterPromotionApproval.psm1') -DisableNameChecking -Force
function Clone-Model($value){ConvertFrom-Json (ConvertTo-Json $value -Depth 12 -Compress)}
function Reject([scriptblock]$Action,[string]$Case){$rejected=$false;try{& $Action|Out-Null}catch{$rejected=$true};if(-not $rejected){throw ('Accepted '+$Case)}}
$version='2026.12.24.20'
$raw=[ordered]@{schema=1;tag='cafe-github-control-center-v'+$version;source=('a'*40);runId=123;runAttempt=1;artifactId=456;artifactSha256=('b'*64);artifactBytes=30000;
    companionSha256=('c'*64);companionBytes=89000;proofSha256=('d'*64);proofBytes=12000;
    acceptance=[ordered]@{source=('e'*40);runId=124;runAttempt=1;artifactId=457;artifactBytes=5000;artifactSha256=('f'*64);receiptSha256=('1'*64);pairedEvidenceSha256=('2'*64);ownerEnrollmentSha256=('3'*64)}}
$a=Get-CafeCenterPromotionApproval $version (ConvertTo-Json @($raw) -Depth 8 -Compress)
Reject {Get-CafeCenterPromotionApproval $version ''} 'unconfigured approval'
$copy=Clone-Model $a;$copy.acceptance.ownerEnrollmentSha256='';Reject {Get-CafeCenterPromotionApproval $version (ConvertTo-Json @($copy) -Depth 8 -Compress)} 'missing owner enrollment'
$copy=Clone-Model $a;$copy.acceptance.pairedEvidenceSha256=$true;Reject {Get-CafeCenterPromotionApproval $version (ConvertTo-Json @($copy) -Depth 8 -Compress)} 'fake positive evidence'
$copy=Clone-Model $a;$copy.acceptance.runId=$a.runId;Reject {Get-CafeCenterPromotionApproval $version (ConvertTo-Json @($copy) -Depth 8 -Compress)} 'build masquerading as acceptance'
Reject {Get-CafeCenterPromotionApproval $version (ConvertTo-Json @($a,$a) -Depth 8 -Compress)} 'duplicated approval'
$copy=Clone-Model $a;$copy.tag='cafe-github-home-v'+$version;Reject {Get-CafeCenterPromotionApproval $version (ConvertTo-Json @($copy) -Depth 8 -Compress)} 'foreign family'
$repo=[pscustomobject]@{id=111;full_name='fabjoncela/Cs-script'}
$run=[pscustomobject]@{id=$a.runId;run_attempt=1;head_branch=$a.tag;head_sha=$a.source;event='workflow_dispatch';status='completed';conclusion='success';path='.github/workflows/cafe-control-center-github-release-review.yml';repository=$repo;head_repository=$repo}
function Artifact($x,$name,$branch){[pscustomobject]@{id=$x.artifactId;name=$name;expired=$false;digest=('sha256:'+$x.artifactSha256);size_in_bytes=$x.artifactBytes;
    workflow_run=[pscustomobject]@{id=$x.runId;head_sha=$x.source;head_branch=$branch;repository_id=111;head_repository_id=111}}}
$artifact=Artifact $a ('cafe-control-center-independent-review-not-installed-'+$a.runId) $a.tag
$list=[pscustomobject]@{total_count=1;artifacts=@($artifact)}
$jobs=@(foreach($n in @('fixtures','preflight','candidate')){[pscustomobject]@{name=$n;run_attempt=1;conclusion='success'}})
Assert-CafeCenterPromotionBuild $a $run $artifact $jobs $list
$bad=Clone-Model $run;$bad.head_sha='f'*40;Reject {Assert-CafeCenterPromotionBuild $a $bad $artifact $jobs $list} 'wrong source'
$bad=Clone-Model $run;$bad.run_attempt=2;Reject {Assert-CafeCenterPromotionBuild $a $bad $artifact $jobs $list} 'rerun'
$bad=Clone-Model $artifact;$bad.expired=$true;Reject {Assert-CafeCenterPromotionBuild $a $run $bad $jobs $list} 'expired artifact'
$bad=Clone-Model $artifact;$bad.digest='sha256:'+('0'*64);Reject {Assert-CafeCenterPromotionBuild $a $run $bad $jobs $list} 'different archive'
$bad=Clone-Model $artifact;$bad.size_in_bytes++;Reject {Assert-CafeCenterPromotionBuild $a $run $bad $jobs $list} 'wrong archive length'
Reject {Assert-CafeCenterPromotionBuild $a $run $artifact ($jobs+@([pscustomobject]@{name='publish';run_attempt=1;conclusion='success'})) $list} 'not build-only'
$acc=$a.acceptance
$acceptRun=[pscustomobject]@{id=$acc.runId;run_attempt=1;head_branch='main';head_sha=$acc.source;event='workflow_dispatch';status='completed';conclusion='success';path='.github/workflows/cafe-control-center-independent-acceptance.yml';repository=$repo;head_repository=$repo}
$acceptArtifact=Artifact $acc ('cafe-control-center-independent-acceptance-'+$acc.runId) 'main'
$acceptList=[pscustomobject]@{total_count=1;artifacts=@($acceptArtifact)}
$acceptJobs=@(foreach($n in @('native-disposable','paired-evidence-review')){[pscustomobject]@{name=$n;run_attempt=1;conclusion='success'}})
$receipt=[pscustomobject]@{schema=1;tag=$a.tag;source=$a.source;companionSha256=$a.companionSha256;proofSha256=$a.proofSha256;pairedEvidenceSha256=$acc.pairedEvidenceSha256;ownerEnrollmentSha256=$acc.ownerEnrollmentSha256;
    disposableNative='ExactNativeSelectionAndRollbackVerified';pairedSameBytes='ExactPairedSameBytesVerified';ownerEnrollment='ExplicitLocalIndependentEnrollmentVerified'}
Assert-CafeCenterPromotionAcceptance $a $acceptRun $acceptArtifact $acceptJobs $acceptList $receipt
$bad=Clone-Model $receipt;$bad.ownerEnrollment='NotEnrolled';Reject {Assert-CafeCenterPromotionAcceptance $a $acceptRun $acceptArtifact $acceptJobs $acceptList $bad} 'missing real consent'
$bad=Clone-Model $receipt;$bad.pairedEvidenceSha256='0'*64;Reject {Assert-CafeCenterPromotionAcceptance $a $acceptRun $acceptArtifact $acceptJobs $acceptList $bad} 'changed pair acceptance evidence'
$bad=Clone-Model $receipt;$bad.proofSha256='0'*64;Reject {Assert-CafeCenterPromotionAcceptance $a $acceptRun $acceptArtifact $acceptJobs $acceptList $bad} 'different independent proof'
$bad=Clone-Model $acceptJobs;$bad[1].conclusion='skipped';Reject {Assert-CafeCenterPromotionAcceptance $a $acceptRun $acceptArtifact $bad $acceptList $receipt} 'paired acceptance skipped'
$policy=[pscustomobject]@{name='cafe-control-center-production';deployment_branch_policy=[pscustomobject]@{custom_branch_policies=$true;protected_branches=$false};protection_rules=@([pscustomobject]@{type='required_reviewers';prevent_self_review=$true;reviewers=@([pscustomobject]@{id=1})})}
$branches=[pscustomobject]@{total_count=1;branch_policies=@([pscustomobject]@{name='main';type='branch'})}
$immutable=[pscustomobject]@{enabled=$true}
Assert-CafeCenterPromotionEnvironment $policy $branches $immutable
$bad=Clone-Model $policy;$bad.protection_rules[0].prevent_self_review=$false;Reject {Assert-CafeCenterPromotionEnvironment $bad $branches $immutable} 'self-approval'
$bad=Clone-Model $branches;$bad.branch_policies[0].name='*';Reject {Assert-CafeCenterPromotionEnvironment $policy $bad $immutable} 'wildcard promotion branch'
Reject {Assert-CafeCenterPromotionEnvironment $policy $branches ([pscustomobject]@{enabled=$false})} 'mutable releases'
$files=@{'CafeControlCenter.ps1'=@{Hash=$a.companionSha256;Size=$a.companionBytes};'control-center-proof.jsonl'=@{Hash=$a.proofSha256;Size=$a.proofBytes}}
Assert-CafeCenterPromotionFiles $a $files
$bad=$files.Clone();$bad['control-center-proof.jsonl']=@{Hash=('0'*64);Size=$a.proofBytes};Reject {Assert-CafeCenterPromotionFiles $a $bad} 'changed proof bytes'
$assetId=100
$release=[pscustomobject]@{id=55L;tag_name=$a.tag;draft=$false;prerelease=$true;immutable=$true;published_at='2026-12-24T21:00:00Z';assets=@(foreach($n in $files.Keys){[pscustomobject]@{id=(++$assetId);name=$n;size=$files[$n].Size;digest=('sha256:'+$files[$n].Hash);state='uploaded'}})}
Assert-CafeCenterPromotionRelease $a $release $files $false 55
$bad=Clone-Model $release;$bad.immutable=$false;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'mutable published release'
$bad=Clone-Model $release;$bad.prerelease=$false;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'Latest-capable release'
$bad=Clone-Model $release;$bad.assets[0].digest='sha256:'+('0'*64);Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'changed released asset'
$bad=Clone-Model $release;$bad.id=56;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'wrong released ID'
$bad=Clone-Model $release;$bad.assets[0].id=$bad.assets[1].id;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'duplicate asset ID'
$draft=Clone-Model $release;$draft.draft=$true;$draft.immutable=$false;$draft.published_at=$null;$draft.assets=@()
Assert-CafeCenterPromotionRelease $a $draft $files $true 55 @()
$bad=Clone-Model $draft;$bad.published_at=$release.published_at;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $true 55 @()} 'draft has published timestamp'
$bad=Clone-Model $release;$bad.published_at=$null;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'published release missing timestamp'
$bad=Clone-Model $release;$bad.published_at=123;Reject {Assert-CafeCenterPromotionRelease $a $bad $files $false 55} 'published release nonstring timestamp'
$other="cafelauncher-web-runner-v0.7.17`t33";$same="$($a.tag)`t55"
Assert-CafeCenterDestinationInventory $a.tag 0 @($other)
Assert-CafeCenterDestinationInventory $a.tag 0 @($other,$same) 55
Reject {Assert-CafeCenterDestinationInventory $a.tag 0 @($other,$same)} 'existing hidden draft'
Reject {Assert-CafeCenterDestinationInventory $a.tag 1 @($other)} 'failed paginated inventory'
Reject {Assert-CafeCenterDestinationInventory $a.tag 0 @($other,'malformed')} 'malformed inventory row'
Reject {Assert-CafeCenterDestinationInventory $a.tag 0 @($other,"another`t33")} 'duplicate numeric release ID'
Reject {Assert-CafeCenterDestinationInventory $a.tag 0 @($other,"cafelauncher-web-runner-v0.7.17`t34")} 'duplicate release tag'
Reject {Assert-CafeCenterDestinationInventory $a.tag 0 @($other) 55} 'missing expected release ID'
Reject {Assert-CafeCenterDestinationInventory $a.tag 0 @($other,$same) 56} 'wrong expected release ID'
$draft.assets=@($release.assets[0]);$name=$draft.assets[0].name
Assert-CafeCenterPromotionRelease $a $draft $files $true 55 @($name)
Reject {Assert-CafeCenterPromotionRelease $a $draft $files $true 55 @()} 'unexpected asset before upload'
Reject {Assert-CafeCenterPromotionRelease $a $draft $files $false 55 @($name)} 'incomplete final release'
$latest=Clone-Model $release;$latest.tag_name='cafelauncher-web-runner-v0.7.17';$latest.prerelease=$false
$before=Get-CafeCenterLatestIdentity $latest
$bad=Clone-Model $latest;$bad.id++;if((Get-CafeCenterLatestIdentity $bad) -ceq $before){throw 'Latest release ID change ignored.'}
$bad=Clone-Model $latest;$bad.assets[0].id+=100;if((Get-CafeCenterLatestIdentity $bad) -ceq $before){throw 'Latest asset ID change ignored.'}
$bad=Clone-Model $latest;$bad.assets[0].digest='sha256:'+('1'*64);if((Get-CafeCenterLatestIdentity $bad) -ceq $before){throw 'Latest asset digest change ignored.'}
$bad=Clone-Model $latest;$bad.assets[0].size++;if((Get-CafeCenterLatestIdentity $bad) -ceq $before){throw 'Latest asset size change ignored.'}
$bad=Clone-Model $latest;$bad.immutable=$false;Reject {Get-CafeCenterLatestIdentity $bad} 'mutable Latest'
$bad=Clone-Model $latest;$bad.tag_name=$a.tag;Reject {Get-CafeCenterLatestIdentity $bad} 'wrong Latest family'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Publish-CafeControlCenterIndependentCompanion.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Publisher parse failed.'}
# Exercise the exact private numeric/readback helper from the disarmed
# publisher with inert API responses only. Never dot-source the publisher.
& {
    $tag=$a.tag;$observedIds=@{}
    $helper=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Assert-CenterDestination'},$true)
    if(-not $helper){throw 'Missing exact numeric destination helper.'}
    . ([scriptblock]::Create($helper.Extent.Text))
    $fixtureResponse=Clone-Model $release;$fixtureResponse.draft=$true;$fixtureResponse.immutable=$false;$fixtureResponse.published_at=$null;$fixtureResponse.assets=@()
    $expectedEndpoint='releases/55'
    function Assert-CenterInventory([long]$ExpectedId){Assert-CafeCenterDestinationInventory $tag 0 @($same) $ExpectedId}
    function Read-CenterApi($Endpoint){if($Endpoint -cne $expectedEndpoint){throw 'Wrong numeric readback route.'};return $fixtureResponse}
    Assert-CenterDestination 55 $true @()
    $fixtureResponse.assets=@($release.assets[0])
    Assert-CenterDestination 55 $true @($release.assets[0].name)
    $fixtureResponse=Clone-Model $fixtureResponse;$fixtureResponse.assets[0].id+=50
    Reject {Assert-CenterDestination 55 $true @($release.assets[0].name)} 'changed previously uploaded asset ID'
    $fixtureResponse=Clone-Model $release;$expectedEndpoint='releases/tags/'+$tag
    Assert-CenterDestination 55 $false @($files.Keys) -ByTag
}
$publisher=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Publish-CafeControlCenterIndependentCompanion.ps1'))
if($publisher -match '(?i)release upload' -or
   -not $publisher.Contains('Invoke-CafeCenterExactAssetUpload $draft.id $name $files[$name] $env:GH_TOKEN') -or
   -not $publisher.Contains('Assert-CenterDestination $draft.id $false $names -ByTag')){throw 'Publisher does not retain exact ID-bound upload/final readback.'}

$workflow=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../../.github/workflows/cafe-control-center-github-promote.yml'))
if($workflow -notmatch '(?m)^    if: \$\{\{ false \}\}\r?$' -or $workflow -match '(?m)^  workflow_dispatch:'){throw 'Promotion workflow must stay disarmed.'}
'PASS: exact independent retained build, separate paired/native/owner acceptance, protected main/reviewer/immutability and exact final prerelease asset gates. Synthetic evidence only; no GitHub write or actual publication.'
