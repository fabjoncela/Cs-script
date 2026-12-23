#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomePromotionApproval.psm1') -Force -DisableNameChecking
function Reject([scriptblock]$Code,[string]$Label) {
    try{& $Code}catch{return}
    throw "Accepted $Label."
}
$tag='cafe-github-home-v2026.12.23.5'
$source='1'*40
$approval=[ordered]@{tag=$tag;source=$source;runId=51289363927;runAttempt=1;artifactId=17644535554;
    artifactSha256='a'*64;manifestSha256='b'*64;runtimeSha256='c'*64;proofSha256='d'*64}
$json=ConvertTo-Json -InputObject @($approval) -Compress
$a=Get-CafeHomePromotionApproval '2026.12.23.5' $json
if($a.tag -cne $tag){throw 'Approval did not match the intended Home tag.'}
Reject {Get-CafeHomePromotionApproval '2026.12.23.6' $json} 'other version'
Reject {Get-CafeHomePromotionApproval '2026.12.23.5' $json.Replace('-home-','-core-')} 'Core approval'
Reject {Get-CafeHomePromotionApproval '2026.12.23.5' (ConvertTo-Json -InputObject @($approval,$approval))} 'duplicate approval'
Reject {Get-CafeHomePromotionApproval '2026.12.23.5' $json.Replace(('a'*64),('a'*63))} 'short hash'
Reject {Get-CafeHomePromotionApproval '2026.12.23.5' ($json.Replace('"runAttempt":1','"runAttempt":"1"'))} 'untyped attempt'
$id=[pscustomobject]@{full_name='fabjoncela/Cs-script'}
$r=[pscustomobject]@{id=$a.runId;run_attempt=1;head_branch=$a.tag;head_sha=$a.source;status='completed';conclusion='success';
    event='workflow_dispatch';path='.github/workflows/cafe-managed-github-release.yml';repository=$id;head_repository=$id}
$d=[pscustomobject]@{id=$a.artifactId;name='cafe-github-runtime-review-not-for-install';digest=('sha256:'+$a.artifactSha256);expired=$false;
    workflow_run=[pscustomobject]@{id=$r.id;head_branch=$a.tag;head_sha=$source}}
$j=@([pscustomobject]@{name='fixtures';run_attempt=1;conclusion='success'},[pscustomobject]@{name='candidate';run_attempt=1;conclusion='success'},
    [pscustomobject]@{name='publish-home';run_attempt=1;conclusion='skipped'},[pscustomobject]@{name='publish-core';run_attempt=1;conclusion='skipped'})
$l=[pscustomobject]@{total_count=1;artifacts=@([pscustomobject]@{id=$a.artifactId})}
Assert-CafeHomePromotionRun $a $r $d $j $l
foreach($change in @(
   @($r,'run_attempt',2),@($r,'head_branch','cafe-github-home-v2026.12.23.6'),@($r,'head_sha',('2'*40)),
   @($r,'event','pull_request'),@($j[0],'conclusion','failure'),@($j[1],'run_attempt',2),@($j[2],'conclusion','success'),
   @($d,'expired',$true),@($d,'id',999),@($d,'name','cafe-github-home-controller-not-activated'),
   @($d,'digest',('sha256:'+('0'*64))),@($l,'total_count',2)
)){
    $target=$change[0];$prop=$change[1];$prior=$target.$prop
    try{$target.$prop=$change[2];Reject {Assert-CafeHomePromotionRun $a $r $d $j $l} $prop}finally{$target.$prop=$prior}
}
$files=@{'cafe-home-runtime.manifest.json'=@{Hash=$a.manifestSha256};'cafe-home-runtime.zip'=@{Hash=$a.runtimeSha256};'runtime-proof.jsonl'=@{Hash=$a.proofSha256}}
Assert-CafeHomePromotionFileHashes $a $files
foreach($key in @($files.Keys)){
    $prior=$files[$key].Hash
    $files[$key].Hash='0'*64
    Reject {Assert-CafeHomePromotionFileHashes $a $files} ('altered '+$key)
    $files[$key].Hash=$prior
}
$files['CafeManagedUpdateHost.exe']=@{Hash='4'*64}
Reject {Assert-CafeHomePromotionFileHashes $a $files} 'controller in the runtime archive'
'PASS: exact Home approval, fixed original run and attempt, successful Windows fixtures and build, unique retained artifact and exact file bytes.'
