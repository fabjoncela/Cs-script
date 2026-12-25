#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
function Assert-Rejected([scriptblock]$Try,[string]$Reason) {
    try{& $Try}catch{return}
    throw "Accepted $Reason before upload."
}
$first=[ordered]@{tag='cafe-github-core-v2026.12.22.4';source='1'*40;runId=51295823258;artifactId=17646262533;
    artifactSha256='a'*64;manifestSha256='b'*64;runtimeSha256='c'*64;proofSha256='d'*64;
    setupArtifactId=17647710005;setupArtifactSha256='4'*64;setupSha256='5'*64;setupProofSha256='6'*64}
$second=[ordered]@{tag='cafe-github-core-v2026.12.22.5';source='1'*40;runId=51295840087;artifactId=17646377827;
    artifactSha256='e'*64;manifestSha256='f'*64;runtimeSha256='2'*64;proofSha256='3'*64}
$receipt=ConvertTo-Json -InputObject @($first,$second) -Compress
$a=Get-CafeCorePromotionApproval '2026.12.22.4' $receipt
$b=Get-CafeCorePromotionApproval '2026.12.22.5' $receipt
if($a.runId -ne $first.runId -or $b.runId -ne $second.runId){throw 'Two versions sharing a source did not select distinct artifacts.'}
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.6' $receipt} 'unapproved same-source release'
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.4' (ConvertTo-Json -InputObject @($first,$first) -Compress)} 'duplicate receipt'
Assert-Rejected {Get-CafeCorePromotionApproval 'v0.7.15' $receipt} 'Web Runner version'
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.4' ($receipt.Replace('cafe-github-core-v','cafe-github-home-v'))} 'Home receipt'
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.4' ($receipt.Replace(('b'*64),('b'*63)))} 'invalid digest'
$id=[pscustomobject]@{full_name='fabjoncela/Cs-script'}
$r=[pscustomobject]@{id=$a.runId;head_branch=$a.tag;head_sha=$a.source;event='workflow_dispatch';status='completed';conclusion='success';
    path='.github/workflows/cafe-managed-github-release.yml';repository=$id;head_repository=$id}
$d=[pscustomobject]@{id=$a.artifactId;name='cafe-github-runtime-review-not-for-install';digest=('sha256:'+$a.artifactSha256);expired=$false;
    workflow_run=[pscustomobject]@{id=$a.runId;head_branch=$a.tag;head_sha=$a.source}}
$jobs=@([pscustomobject]@{name='candidate';conclusion='success'},[pscustomobject]@{name='publish-home';conclusion='skipped'},
    [pscustomobject]@{name='publish-core';conclusion='skipped'})
Assert-CafeCorePromotionRun $a $r $d $jobs
Assert-Rejected {Assert-CafeCorePromotionRun $b $r $d $jobs} 'different version built from same source'
$jobs[2].conclusion='success'
Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} 'publication run as candidate'
$jobs[2].conclusion='skipped'
$r.path='.github/workflows/cafe-core-hosted-rollout-review.yml'
Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} 'different signing workflow'
$r.path='.github/workflows/cafe-managed-github-release.yml'
$d.expired=$true
Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} 'expired artifact'
$d.expired=$false
foreach($prop in @('id','name','digest')){
    $saved=$d.$prop
    $d.$prop='changed'
    Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} ('wrong artifact '+$prop)
    $d.$prop=$saved
}
$f=@{'cafe-core-runtime.manifest.json'=@{Hash=$a.manifestSha256};'cafe-core-runtime.zip'=@{Hash=$a.runtimeSha256};'runtime-proof.jsonl'=@{Hash=$a.proofSha256}}
Assert-CafeCorePromotionFileHashes $a $f
foreach($key in @($f.Keys)) {
    $saved=$f[$key].Hash
    $f[$key].Hash='0'*64
    Assert-Rejected {Assert-CafeCorePromotionFileHashes $a $f} ('changed '+$key)
    $f[$key].Hash=$saved
}
$f['HomeRemote.ps1']=@{Hash='0'*64}
Assert-Rejected {Assert-CafeCorePromotionFileHashes $a $f} 'a Home asset in Core'
$approvedSetup=Get-CafeCorePromotionApproval '2026.12.22.4' $receipt 'Setup'
if($approvedSetup.SelectedArtifactId -ne $first.setupArtifactId){throw 'Core setup picked a runtime artifact.'}
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.5' $receipt 'Setup'} 'runtime-only approval for setup'
Assert-Rejected {Assert-CafeCorePromotionRun $approvedSetup $r $d $jobs} 'runtime archive used as setup'
$d.id=$approvedSetup.SelectedArtifactId
$d.name=$approvedSetup.SelectedArtifactName
$d.digest='sha256:'+$approvedSetup.SelectedArtifactSha256
Assert-CafeCorePromotionRun $approvedSetup $r $d $jobs
$sf=@{'cafe-core-setup.zip'=@{Hash=$approvedSetup.setupSha256};'core-setup-proof.jsonl'=@{Hash=$approvedSetup.setupProofSha256}}
Assert-CafeCorePromotionFileHashes $approvedSetup $sf
Assert-Rejected {Assert-CafeCorePromotionFileHashes $a $sf} 'setup file inventory used as runtime'
foreach($key in @($sf.Keys)){
    $saved=$sf[$key].Hash
    $sf[$key].Hash='9'*64
    Assert-Rejected {Assert-CafeCorePromotionFileHashes $approvedSetup $sf} ('altered '+$key)
    $sf[$key].Hash=$saved
}

$now=[DateTimeOffset]::Parse('2026-12-23T09:06:00+00:00')
Assert-CafeCoreRecentImmutabilityRead ($now.AddMinutes(-1).ToString('o')) $now
Assert-Rejected {Assert-CafeCoreRecentImmutabilityRead '' $now} 'missing release-lock result'
Assert-Rejected {Assert-CafeCoreRecentImmutabilityRead ($now.AddMinutes(-11).ToString('o')) $now} 'stale release-lock result'
Assert-Rejected {Assert-CafeCoreRecentImmutabilityRead ($now.AddMinutes(1).ToString('o')) $now} 'future release-lock result'
if((Get-CafeCoreSetupDestinationProbe 0 @('HTTP/2.0 200 OK','{approved-ref}')) -cne 'Present' -or
   (Get-CafeCoreSetupDestinationProbe 1 @('HTTP/2.0 404 Not Found','gh: Not Found (HTTP 404)')) -cne 'Missing'){
    throw 'Setup tag probe did not distinguish an expected missing tag from a present tag.'
}
foreach($status in @(401,403,429,500,502)){
    Assert-Rejected {Get-CafeCoreSetupDestinationProbe 1 @("HTTP/2.0 $status Error")} ("HTTP "+$status)
}
Assert-Rejected {Get-CafeCoreSetupDestinationProbe 1 @('gh: timed out while resolving a reported 404')} 'transport failure as missing tag'
Assert-Rejected {Get-CafeCoreSetupDestinationProbe 0 @('HTTP/2.0 404 Not Found')} 'mismatched native status'
Assert-Rejected {Get-CafeCoreSetupDestinationProbe 1 @('HTTP/2.0 403 Forbidden','HTTP/2.0 404 Not Found')} 'ambiguous HTTP response'
$tag='cafe-github-core-setup-v2026.12.22.4'
Assert-CafeCoreReleaseInventory $tag 0 @("unrelated-tag`t42")
Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t123") 123
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t123")} 'existing hidden setup draft'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t123","$tag`t124") 123} 'duplicate draft on later page'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t124") 123} 'draft ID changed'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 1 @("other-tag`t42")} 'partial release inventory'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @('malformed row')} 'malformed release inventory'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("other-tag`t42") 123} 'created draft disappeared'
'PASS: exact pilot approval, hosted build-only run, original artifact and all three file digests; different sources and rebuilt or cross-family bytes rejected.'
