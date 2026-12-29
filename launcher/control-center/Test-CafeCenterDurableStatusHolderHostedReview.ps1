#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Offline source evidence fixture only. No actual provider, hosted action,
# candidate proof, installed state, repository mutation or credentials.
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderHostedContextReview.ps1')
function Check([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Refuse([scriptblock]$Body,[string]$Message=''){
 $refused=$false;try{$null=& $Body}catch{$refused=(-not $Message -or $_.Exception.Message -ceq $Message)}
 if(-not $refused){throw 'Expected closed hosted holder fixture refusal.'}
}
function Read-Functions([string]$Path){
 $t=$null;$e=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($Path,[ref]$t,[ref]$e)
 if($e.Count){throw 'Hosted holder source parse failed.'}
 ($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]}|ForEach-Object {$_.Extent.Text}) -join ([string][char]10)
}
$prepare=Join-Path $PSScriptRoot 'Prepare-CafeCenterDurableStatusHolderBuild.ps1'
. ([scriptblock]::Create((Read-Functions $prepare)))
$repo=[pscustomobject]@{id=1416110203L;full_name='fabjoncela/Cs-script'}
$owner=[pscustomobject]@{id=99296979L;login='fabjoncela'}
$source='a'*40;$current='b'*40
$plan=[pscustomobject]@{sourceSha=$source;runId=100001L;artifactId=100002L;archiveBytes=1234L;archiveSha256=('c'*64)}
$run=[pscustomobject]@{id=$plan.runId;run_attempt=1L;path='.github/workflows/cafe-control-center-durable-status-build.yml';head_branch='main';head_sha=$source;
 event='workflow_dispatch';actor=$owner;triggering_actor=$owner;status='completed';conclusion='success';repository=$repo;head_repository=$repo}
$artifact=[pscustomobject]@{id=$plan.artifactId;name=('cafe-control-center-durable-installed-proof-not-installed-'+$plan.runId);
 expired=$false;size_in_bytes=$plan.archiveBytes;digest=('sha256:'+$plan.archiveSha256);
 workflow_run=[pscustomobject]@{id=$plan.runId;head_branch='main';head_sha=$source;repository_id=1416110203L;head_repository_id=1416110203L}}
$listed=[pscustomobject]@{total_count=1L;artifacts=@($artifact)}
$compare=[pscustomobject]@{base_commit=[pscustomobject]@{sha=$source};merge_base_commit=[pscustomobject]@{sha=$source};status='ahead'}
$steps=@(foreach($name in @('Prepare exact historical Controller and selected status companion only',
    'Verify independently pinned input proofs, regenerate and compile exact closure',
    'Attest exact durable build-only subjects','Verify exact two-subject build-only proof',
    'Retain independently attested durable host, not installed or admitted')){
 [pscustomobject]@{name=$name;status='completed';conclusion='success'}
})
$jobs=[pscustomobject]@{total_count=2L;jobs=@(
 [pscustomobject]@{name='source-fixtures';run_id=$plan.runId;run_attempt=1L;head_sha=$source;status='completed';conclusion='success'},
 [pscustomobject]@{name='candidate';run_id=$plan.runId;run_attempt=1L;head_sha=$source;status='completed';conclusion='success';steps=$steps}
)}
function Copy-Row($Row){ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Row -Depth 20 -Compress)}
Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $jobs $compare $current
foreach($mutation in @(
 {param($v)$v.run_attempt=2L},{param($v)$v.run_attempt='1'},{param($v)$v.event='push'},{param($v)$v.head_branch='review'},
 {param($v)$v.head_sha='d'*40},{param($v)$v.actor.id=111L},{param($v)$v.triggering_actor.login='github-actions[bot]'},
 {param($v)$v.repository.id='1416110203'},{param($v)$v.conclusion='failure'},{param($v)$v.path='.github/workflows/unrelated.yml'}
)){
 $bad=Copy-Row $run;& $mutation $bad
 Refuse {Assert-CafeDurableNativeBuildEvidence $plan $bad $artifact $listed $jobs $compare $current} 'Exact native producer run metadata refused.'
}
foreach($mutation in @(
 {param($v)$v.id=90001L},{param($v)$v.expired=$true},{param($v)$v.expired='false'},{param($v)$v.digest='sha256:'+('d'*64)},
 {param($v)$v.workflow_run.head_sha='d'*40},{param($v)$v.workflow_run.head_repository_id=17L},{param($v)$v.size_in_bytes='1234'}
)){
 $bad=Copy-Row $artifact;& $mutation $bad
 Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $bad $listed $jobs $compare $current} 'Exact native producer retained artifact metadata refused.'
}
$bad=Copy-Row $listed;$bad.total_count=2L
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $bad $jobs $compare $current} 'Exact native producer retained artifact metadata refused.'
$bad=Copy-Row $listed;$bad.artifacts[0].digest='sha256:'+('d'*64)
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $bad $jobs $compare $current} 'Exact native producer retained artifact metadata refused.'
$bad=Copy-Row $compare;$bad.status='diverged'
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $jobs $bad $current} 'Native producer is not the reviewed main lineage.'
$bad=Copy-Row $compare;$bad.merge_base_commit.sha='d'*40
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $jobs $bad $current} 'Native producer is not the reviewed main lineage.'
$bad=Copy-Row $jobs;$bad.total_count=3L
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $bad $compare $current} 'Exact native producer job inventory refused.'
$bad=Copy-Row $jobs;$bad.jobs[1].run_attempt=2L
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $bad $compare $current} 'Exact native producer job evidence refused.'
$bad=Copy-Row $jobs;$bad.jobs[1].steps[3].conclusion='skipped'
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $bad $compare $current} 'Exact native producer step evidence refused.'
$bad=Copy-Row $jobs;$bad.jobs[1].steps+=@($bad.jobs[1].steps[3])
Refuse {Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $bad $compare $current} 'Exact native producer step evidence refused.'
$cp=Get-CafeDurableHolderCompanionCoordinates
$tag='cafe-github-home-v'+$cp.version
$cr=Copy-Row $run;$cr.id=$cp.runId;$cr.path='.github/workflows/cafe-managed-github-release.yml';$cr.head_branch=$tag;$cr.head_sha=$cp.sourceSha
$cr|Add-Member -NotePropertyName display_title -NotePropertyValue ('Center status-only review '+$tag)
$ca=Copy-Row $artifact;$ca.id=$cp.artifactId;$ca.name='cafe-control-center-status-only-review-not-installed';$ca.size_in_bytes=$cp.archiveBytes
$ca.digest='sha256:'+$cp.archiveSha256;$ca.workflow_run.id=$cp.runId;$ca.workflow_run.head_branch=$tag;$ca.workflow_run.head_sha=$cp.sourceSha
$cl=[pscustomobject]@{total_count=1L;artifacts=@($ca)}
$ref=[pscustomobject]@{ref=('refs/tags/'+$tag);object=[pscustomobject]@{type='commit';sha=$cp.sourceSha}}
Assert-CafeDurableCompanionEvidence $cp $cr $ca $cl $ref
$bad=Copy-Row $ref;$bad.object.sha='d'*40
Refuse {Assert-CafeDurableCompanionEvidence $cp $cr $ca $cl $bad} 'Exact historical status-only companion evidence refused.'
$bad=Copy-Row $ca;$bad.expired=$true
Refuse {Assert-CafeDurableCompanionEvidence $cp $cr $bad $cl $ref} 'Exact historical status-only companion evidence refused.'
Refuse {Read-CafeDurableHolderApi 'NOT_EXECUTED' 'releases/latest'} 'Fixed holder metadata path refused.'
Refuse {Read-CafeDurableHolderApi 'NOT_EXECUTED' 'actions/artifacts/1/zip'} 'Fixed holder metadata path refused.'
Refuse {Save-CafeDurableHolderArchive 'NOT_EXECUTED' 0 'unused.zip' 1 ('c'*64)} 'Exact new archive coordinates refused.'
# Hosted archive extractor uses only fixed leaf names and bounded exact
# bytes. Test actual local disposable ZIP extraction, no producer proof.
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$scratch=Join-Path $temp ('CafeCenterHolderHostedFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
try{
 Add-Type -AssemblyName System.IO.Compression
 $utf=[Text.UTF8Encoding]::new($false,$true)
 $members=[ordered]@{'CafeControlCenter.ps1'=$utf.GetBytes('synthetic companion');'control-center-proof.jsonl'=$utf.GetBytes('synthetic proof')}
 function New-FixtureZip([string]$Path,$Members){
  $f=[IO.FileStream]::new($Path,'CreateNew','ReadWrite','None')
  try{$z=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Create,$true)
   try{foreach($name in $Members.Keys){$e=$z.CreateEntry($name);$e.ExternalAttributes=0;$st=$e.Open();try{$st.Write($Members[$name],0,$Members[$name].Length)}finally{$st.Dispose()}}}
   finally{$z.Dispose()}
  }finally{$f.Dispose()}
 }
 $pins=[ordered]@{};foreach($name in $members.Keys){$pins[$name]=@($members[$name].Length,(Get-CafeDurableHolderSha $members[$name]))}
 $archive=Join-Path $scratch 'valid.zip';New-FixtureZip $archive $members
 $out=Join-Path $scratch 'valid';Expand-CafeDurableHolderArchive $archive $out $pins
 Check (@([IO.Directory]::EnumerateFileSystemEntries($out)).Count -eq 2 -and
        (Get-FileHash -LiteralPath (Join-Path $out 'CafeControlCenter.ps1')).Hash.ToLowerInvariant() -ceq $pins['CafeControlCenter.ps1'][1]) 'Exact disposable archive extraction differs.'
 $badPins=[ordered]@{'CafeControlCenter.ps1'=@($pins['CafeControlCenter.ps1'][0],('d'*64));'control-center-proof.jsonl'=$pins['control-center-proof.jsonl']}
 Refuse {Expand-CafeDurableHolderArchive $archive (Join-Path $scratch 'badHash') $badPins} 'Exact archive member bytes refused.'
 $extra=[ordered]@{};foreach($name in $members.Keys){$extra[$name]=$members[$name]};$extra['../escaped.txt']=$utf.GetBytes('never extract')
 $extraArchive=Join-Path $scratch 'extra.zip';New-FixtureZip $extraArchive $extra
 Refuse {Expand-CafeDurableHolderArchive $extraArchive (Join-Path $scratch 'extra') $pins} 'Unexpected exact archive inventory.'
 Check (-not [IO.File]::Exists((Join-Path $scratch 'escaped.txt'))) 'Unexpected ZIP path write.'
}finally{
 if([IO.Directory]::Exists($scratch)){
  $r=(Resolve-Path -LiteralPath $scratch -ErrorAction Stop).ProviderPath
  if($r -cne $scratch -or [IO.Path]::GetDirectoryName($r) -ine $temp -or
     [IO.Path]::GetFileName($r) -cnotmatch '\ACafeCenterHolderHostedFixture-[a-f0-9]{32}\z' -or
     ([IO.File]::GetAttributes($r) -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected hosted fixture cleanup path.'}
  Remove-Item -LiteralPath $r -Recurse -Force
 }
}
# Local non-dispatch refusal is verified when these source fixtures are run
# as a pull request or ordinary development, not as a real owner build.
if($env:GITHUB_EVENT_NAME -cne 'workflow_dispatch'){
 foreach($name in @('Prepare-CafeCenterDurableStatusHolderBuild.ps1','Build-CafeCenterDurableStatusHolderReview.ps1','Verify-CafeCenterDurableStatusHolderProofReview.ps1')){
  $path=Join-Path $PSScriptRoot $name
  $null=Read-Functions $path
  Refuse {& $path} 'Exact owner hosted-main durable holder build only.'
 }
}
$workflow=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../.github/workflows/cafe-control-center-durable-status-holder-build.yml') -Raw
Check ($workflow -match 'contents: read' -and $workflow -notmatch 'contents: write|environment:|self-hosted|release create|release edit' -and
 $workflow -match 'github.actor_id == ''99296979''' -and $workflow -match 'needs: source-fixtures' -and
 $workflow -match 'BUILD-DURABLE-STATUS-HOLDER-NO-INSTALL' -and $workflow -match 'durable-holder-proof\.jsonl') 'Hosted holder build authority or dispatch gate changed.'
'PASS: exact typed producer and companion provider evidence, job/step refusals, source-only workflow guard and no local dispatch; no actual candidate or proof.'
