#Requires -Version 5.1
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeCoreEnrollmentPromotion.psm1') -Force
$tag='cafe-github-core-enrollment-v2026.12.24.2'
$title='Regular Managed Cafe setup companion 2026.12.24.2'
$notes='Exact independently reviewed release notes.'
$source='1'*40
$files=@{'Setup-Managed-Cafe.cmd'=@{Hash='2'*64;Size=123};'companion-proof.jsonl'=@{Hash='3'*64;Size=456}}
function New-Fixture{
 [pscustomobject]@{id=12;tag_name=$tag;name=$title;body=$notes;target_commitish='main';draft=$true;prerelease=$true;immutable=$false;published_at=$null;
  assets=@([pscustomobject]@{id=13;name='Setup-Managed-Cafe.cmd';state='uploaded';digest=('sha256:'+('2'*64));size=123},
           [pscustomobject]@{id=14;name='companion-proof.jsonl';state='uploaded';digest=('sha256:'+('3'*64));size=456})}
}
function Reject([scriptblock]$Action){
 $rejected=$false
 try{& $Action|Out-Null}catch{$rejected=$true}
 if(-not $rejected){throw 'Unexpected fixture acceptance.'}
}
$draft=New-Fixture
$other=New-Fixture;$other.id=42;$other.name='Unrelated';$other.tag_name='unrelated'
if($null -ne (Select-CafeCoreEnrollmentDraft @($other) $tag $title $notes $source)){throw 'Unexpected unrelated selection.'}
if((Select-CafeCoreEnrollmentDraft @($other,$draft) $tag $title $notes $source) -ne 12){throw 'Exact draft not selected.'}
Assert-CafeCoreEnrollmentAssets $draft $files
Reject {Select-CafeCoreEnrollmentDraft @($draft,$draft) $tag $title $notes $source}
$public=New-Fixture;$public.draft=$false;$public.immutable=$true;$public.published_at='2026-12-24T18:33:00Z'
Assert-CafeCoreEnrollmentReleaseIdentity $public $tag $title $notes $source $false
Assert-CafeCoreEnrollmentAssets $public $files
Reject {Select-CafeCoreEnrollmentDraft @($public) $tag $title $notes $source}
foreach($key in @('name','tag_name','body','target_commitish')){
 $mut=New-Fixture;$mut.$key='Wrong'
 Reject {Select-CafeCoreEnrollmentDraft @($mut) $tag $title $notes $source}
}
$mut=New-Fixture;$mut.draft='true';Reject {Select-CafeCoreEnrollmentDraft @($mut) $tag $title $notes $source}
$mut=New-Fixture;$mut.prerelease=$false;Reject {Select-CafeCoreEnrollmentDraft @($mut) $tag $title $notes $source}
$mut=New-Fixture;$mut.immutable=$true;Reject {Select-CafeCoreEnrollmentDraft @($mut) $tag $title $notes $source}
$mut=New-Fixture;$mut.assets=@();Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets=@($mut.assets[0]);Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets[1].digest='wrong';Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets[1].size++;Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets[1].name=$mut.assets[0].name;Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets[1].id=$mut.assets[0].id;Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets[1].state='new';Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
$mut=New-Fixture;$mut.assets+=@($mut.assets[1]);Reject {Assert-CafeCoreEnrollmentAssets $mut $files}
'PASS: ID-based release selection permits only the exact complete draft, rejects unrelated, duplicate, public, partial and modified assets; no GitHub writes.'
