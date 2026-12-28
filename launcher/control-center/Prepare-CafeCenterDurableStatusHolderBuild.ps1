#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Fixed source-only hosted acquisition. No release, owner capture, setup,
# shortcut, pairing, control or publication route.
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderHostedContextReview.ps1')
function Test-CafeDurableHolderExactJsonId($Value,[long]$Expected){
 return ((Test-CafeDurableHolderInputNumber $Value 1 ([long]::MaxValue)) -and $Value -eq $Expected)
}
function Assert-CafeDurableNativeBuildEvidence($Plan,$Run,$Artifact,$Listed,$Jobs,$Compare,[string]$CurrentSource){
 # Actual provider metadata, not the independent pin alone. No inferred
 # approval from source, no matching-name fallback or repeated run acceptance.
 $repo='fabjoncela/Cs-script';$repoId=1416110203L;$owner=99296979L
 if(-not (Test-CafeDurableHolderExactJsonId $Run.id $Plan.runId) -or -not (Test-CafeDurableHolderInputNumber $Run.run_attempt 1 1) -or
    $Run.path -cnotin @('.github/workflows/cafe-control-center-durable-status-build.yml','.github/workflows/cafe-control-center-durable-status-build.yml@refs/heads/main') -or
    $Run.head_branch -cne 'main' -or $Run.head_sha -cne $Plan.sourceSha -or $Run.event -cne 'workflow_dispatch' -or
    $Run.actor.login -cne 'fabjoncela' -or -not (Test-CafeDurableHolderExactJsonId $Run.actor.id $owner) -or
    $Run.triggering_actor.login -cne 'fabjoncela' -or -not (Test-CafeDurableHolderExactJsonId $Run.triggering_actor.id $owner) -or
    $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
    $Run.repository.full_name -cne $repo -or $Run.head_repository.full_name -cne $repo -or
    -not (Test-CafeDurableHolderExactJsonId $Run.repository.id $repoId) -or -not (Test-CafeDurableHolderExactJsonId $Run.head_repository.id $repoId)){
  throw 'Exact native producer run metadata refused.'
 }
 $name='cafe-control-center-durable-installed-proof-not-installed-'+$Plan.runId
 if(-not (Test-CafeDurableHolderExactJsonId $Artifact.id $Plan.artifactId) -or $Artifact.name -cne $name -or
    $Artifact.expired -isnot [bool] -or $Artifact.expired -or -not (Test-CafeDurableHolderExactJsonId $Artifact.size_in_bytes $Plan.archiveBytes) -or
    $Artifact.digest -cne ('sha256:'+$Plan.archiveSha256) -or
    -not (Test-CafeDurableHolderExactJsonId $Artifact.workflow_run.id $Plan.runId) -or $Artifact.workflow_run.head_branch -cne 'main' -or
    $Artifact.workflow_run.head_sha -cne $Plan.sourceSha -or -not (Test-CafeDurableHolderExactJsonId $Artifact.workflow_run.repository_id $repoId) -or
    -not (Test-CafeDurableHolderExactJsonId $Artifact.workflow_run.head_repository_id $repoId) -or
    -not (Test-CafeDurableHolderExactJsonId $Listed.total_count 1) -or $Listed.artifacts -isnot [array] -or $Listed.artifacts.Count -ne 1 -or
    -not (Test-CafeDurableHolderExactJsonId $Listed.artifacts[0].id $Plan.artifactId) -or $Listed.artifacts[0].name -cne $name -or
    $Listed.artifacts[0].digest -cne ('sha256:'+$Plan.archiveSha256) -or -not (Test-CafeDurableHolderExactJsonId $Listed.artifacts[0].size_in_bytes $Plan.archiveBytes) -or
    $Listed.artifacts[0].expired -isnot [bool] -or $Listed.artifacts[0].expired){
  throw 'Exact native producer retained artifact metadata refused.'
 }
 if(-not (Test-CafeDurableHolderInputHash $CurrentSource 40) -or $Compare.base_commit.sha -cne $Plan.sourceSha -or
    $Compare.merge_base_commit.sha -cne $Plan.sourceSha -or $Compare.status -cnotin @('identical','ahead') -or
    ($Compare.status -ceq 'identical' -and $CurrentSource -cne $Plan.sourceSha) -or
    ($Compare.status -ceq 'ahead' -and $CurrentSource -ceq $Plan.sourceSha)){
  throw 'Native producer is not the reviewed main lineage.'
 }
 if(-not (Test-CafeDurableHolderExactJsonId $Jobs.total_count 2) -or $Jobs.jobs -isnot [array] -or $Jobs.jobs.Count -ne 2){
  throw 'Exact native producer job inventory refused.'
 }
 foreach($jobName in @('source-fixtures','candidate')){
  $j=@($Jobs.jobs|Where-Object name -ceq $jobName)
  if($j.Count -ne 1 -or -not (Test-CafeDurableHolderExactJsonId $j[0].run_id $Plan.runId) -or
     -not (Test-CafeDurableHolderInputNumber $j[0].run_attempt 1 1) -or $j[0].head_sha -cne $Plan.sourceSha -or
     $j[0].status -cne 'completed' -or $j[0].conclusion -cne 'success'){throw 'Exact native producer job evidence refused.'}
  if($jobName -ceq 'candidate'){
   if($j[0].steps -isnot [array]){throw 'Exact native producer step evidence refused.'}
   foreach($stepName in @('Prepare exact historical Controller and selected status companion only',
       'Verify independently pinned input proofs, regenerate and compile exact closure',
       'Attest exact durable build-only subjects','Verify exact two-subject build-only proof',
       'Retain independently attested durable host, not installed or admitted')){
    $step=@($j[0].steps|Where-Object name -ceq $stepName)
    if($step.Count -ne 1 -or $step[0].status -cne 'completed' -or $step[0].conclusion -cne 'success'){throw 'Exact native producer step evidence refused.'}
   }
  }
 }
}
function Get-CafeDurableHolderCompanionCoordinates{
 [pscustomobject]@{version='2026.12.28.3';sourceSha='70cb16f564936c81d009321f788422ed452706c2';
    runId=52342283406L;artifactId=18068249691L;archiveBytes=35781;archiveSha256='3bb54b4c9f1fb4cfeb2ab3366f43889658cd359c41584c147b16ccffcfe0177d'}
}
function Assert-CafeDurableCompanionEvidence($Pin,$Run,$Artifact,$Listed,$Ref){
 $repo='fabjoncela/Cs-script';$repoId=1416110203L;$owner=99296979L
 $tag='cafe-github-home-v'+$Pin.version;$name='cafe-control-center-status-only-review-not-installed'
 if(-not (Test-CafeDurableHolderExactJsonId $Run.id $Pin.runId) -or -not (Test-CafeDurableHolderInputNumber $Run.run_attempt 1 1) -or
    $Run.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$tag)) -or
    $Run.head_branch -cne $tag -or $Run.head_sha -cne $Pin.sourceSha -or $Run.event -cne 'workflow_dispatch' -or
    $Run.display_title -cne ('Center status-only review '+$tag) -or $Run.actor.login -cne 'fabjoncela' -or
    -not (Test-CafeDurableHolderExactJsonId $Run.actor.id $owner) -or $Run.triggering_actor.login -cne 'fabjoncela' -or
    -not (Test-CafeDurableHolderExactJsonId $Run.triggering_actor.id $owner) -or $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
    $Run.repository.full_name -cne $repo -or $Run.head_repository.full_name -cne $repo -or
    -not (Test-CafeDurableHolderExactJsonId $Run.repository.id $repoId) -or -not (Test-CafeDurableHolderExactJsonId $Run.head_repository.id $repoId) -or
    $Ref.ref -cne ('refs/tags/'+$tag) -or $Ref.object.type -cne 'commit' -or $Ref.object.sha -cne $Pin.sourceSha -or
    -not (Test-CafeDurableHolderExactJsonId $Artifact.id $Pin.artifactId) -or $Artifact.name -cne $name -or
    $Artifact.expired -isnot [bool] -or $Artifact.expired -or -not (Test-CafeDurableHolderExactJsonId $Artifact.size_in_bytes $Pin.archiveBytes) -or
    $Artifact.digest -cne ('sha256:'+$Pin.archiveSha256) -or -not (Test-CafeDurableHolderExactJsonId $Artifact.workflow_run.id $Pin.runId) -or
    $Artifact.workflow_run.head_branch -cne $tag -or $Artifact.workflow_run.head_sha -cne $Pin.sourceSha -or
    -not (Test-CafeDurableHolderExactJsonId $Artifact.workflow_run.repository_id $repoId) -or -not (Test-CafeDurableHolderExactJsonId $Artifact.workflow_run.head_repository_id $repoId) -or
    -not (Test-CafeDurableHolderExactJsonId $Listed.total_count 1) -or $Listed.artifacts -isnot [array] -or $Listed.artifacts.Count -ne 1 -or
    -not (Test-CafeDurableHolderExactJsonId $Listed.artifacts[0].id $Pin.artifactId) -or $Listed.artifacts[0].name -cne $name -or
    $Listed.artifacts[0].digest -cne ('sha256:'+$Pin.archiveSha256) -or $Listed.artifacts[0].expired -isnot [bool] -or $Listed.artifacts[0].expired){
  throw 'Exact historical status-only companion evidence refused.'
 }
}
function Read-CafeDurableHolderApi([string]$Gh,[string]$Endpoint){
 if($Endpoint -cnotmatch '\A(?:actions/runs/[1-9][0-9]{0,18}(?:/(?:artifacts|jobs)\?per_page=100)?|actions/artifacts/[1-9][0-9]{0,18}|compare/[a-f0-9]{40}\.\.\.[a-f0-9]{40}|git/ref/tags/cafe-github-home-v2026\.12\.28\.3)\z'){throw 'Fixed holder metadata path refused.'}
 $payload=@(& $Gh api --hostname github.com ('repos/fabjoncela/Cs-script/'+$Endpoint) 2>$null)
 if($LASTEXITCODE){throw 'Exact hosted metadata unavailable.'}
 $raw=$payload -join ([string][char]10)
 if($raw.Length -lt 2 -or $raw.Length -gt 16MB){throw 'Bounded hosted metadata unavailable.'}
 try{return (ConvertFrom-Json -InputObject $raw -ErrorAction Stop)}catch{throw 'Exact hosted metadata unavailable.'}
}
function Save-CafeDurableHolderArchive([string]$Gh,[long]$Id,[string]$Path,[long]$Length,[string]$Hash){
 if(-not (Test-CafeDurableHolderInputNumber $Id 1 ([long]::MaxValue)) -or -not (Test-CafeDurableHolderInputNumber $Length 1 8MB) -or
    -not (Test-CafeDurableHolderInputHash $Hash 64) -or [IO.File]::Exists($Path) -or [IO.Directory]::Exists($Path)){throw 'Exact new archive coordinates refused.'}
 # PowerShell 7.4 preserves native stdout bytes; this fixed numeric GET is
 # read only. Independent proof and exact closed archive checks occur later.
 & $Gh api --hostname github.com ('repos/fabjoncela/Cs-script/actions/artifacts/'+$Id+'/zip') 2>$null > $Path
 if($LASTEXITCODE -or (Get-Item -LiteralPath $Path).Length -ne $Length -or (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() -cne $Hash){throw 'Exact numeric retained archive refused.'}
}
function Expand-CafeDurableHolderArchive([string]$Archive,[string]$Directory,$Pins){
 if([IO.Directory]::Exists($Directory) -or [IO.File]::Exists($Directory)){throw 'Fresh exact extraction directory required.'}
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $z=[IO.Compression.ZipFile]::OpenRead($Archive)
 try{
  if($z.Entries.Count -ne $Pins.Count){throw 'Unexpected exact archive inventory.'}
  $null=[IO.Directory]::CreateDirectory($Directory)
  foreach($name in $Pins.Keys){
   if($name -cnotin @('CafeControlCenterDurableInstalledProof.exe','durable-installed.review.json','durable-host-proof.jsonl','CafeControlCenter.ps1','control-center-proof.jsonl')){throw 'Unexpected exact archive member.'}
   $e=@($z.Entries|Where-Object FullName -ceq $name);$pin=$Pins[$name]
   if($e.Count -ne 1 -or $e[0].FullName -cne $e[0].Name -or $e[0].Length -ne $pin[0] -or
      ($e[0].ExternalAttributes -band 0xf0000000) -notin @(0,(-2147483648)) -or ($e[0].ExternalAttributes -band 0x410) -ne 0){throw 'Unexpected exact archive member.'}
   $bytes=[byte[]]::new([int]$pin[0]);$stream=$e[0].Open()
   try{for($n=0;$n -lt $bytes.Length;$n+=$got){$got=$stream.Read($bytes,$n,$bytes.Length-$n);if($got -lt 1){throw 'Truncated exact archive member.'}};if($stream.ReadByte() -ne -1){throw 'Extra exact archive member bytes.'}}
   finally{$stream.Dispose()}
   if((Get-CafeDurableHolderSha $bytes) -cne $pin[1]){throw 'Exact archive member bytes refused.'}
   $out=[IO.FileStream]::new((Join-Path $Directory $name),'CreateNew','Write','None')
   try{$out.Write($bytes,0,$bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
  }
 }finally{$z.Dispose()}
}
# BEGIN HOSTED PREPARATION ENTRY
Assert-CafeDurableHolderHostedContext $true
$planText=$env:CAFE_DURABLE_NATIVE_PLAN
$plan=ConvertFrom-CafeDurableHolderPlanReview $planText $env:APPROVED_NATIVE_PLAN_SHA
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
$run=Read-CafeDurableHolderApi $gh ('actions/runs/'+$plan.runId)
$artifact=Read-CafeDurableHolderApi $gh ('actions/artifacts/'+$plan.artifactId)
$listed=Read-CafeDurableHolderApi $gh ('actions/runs/'+$plan.runId+'/artifacts?per_page=100')
$jobs=Read-CafeDurableHolderApi $gh ('actions/runs/'+$plan.runId+'/jobs?per_page=100')
$compare=Read-CafeDurableHolderApi $gh ('compare/'+$plan.sourceSha+'...'+$env:APPROVED_HOLDER_SOURCE)
Assert-CafeDurableNativeBuildEvidence $plan $run $artifact $listed $jobs $compare $env:APPROVED_HOLDER_SOURCE
$cp=Get-CafeDurableHolderCompanionCoordinates
$cr=Read-CafeDurableHolderApi $gh ('actions/runs/'+$cp.runId);$ca=Read-CafeDurableHolderApi $gh ('actions/artifacts/'+$cp.artifactId)
$cl=Read-CafeDurableHolderApi $gh ('actions/runs/'+$cp.runId+'/artifacts?per_page=100')
$tag=Read-CafeDurableHolderApi $gh 'git/ref/tags/cafe-github-home-v2026.12.28.3'
Assert-CafeDurableCompanionEvidence $cp $cr $ca $cl $tag
$cj=Read-CafeDurableHolderApi $gh ('actions/runs/'+$cp.runId+'/jobs?per_page=100')
Import-Module (Join-Path $PSScriptRoot 'native/ManagedReleaseFixtureEvidence.psm1') -Force
Assert-CafeSelectedCenterBuildJobs -Inventory $cj
$base=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')
if($base -ine $env:RUNNER_TEMP.TrimEnd('\') -or $base -cnotmatch '\A[A-Za-z]:\\' -or -not [IO.Directory]::Exists($base)){throw 'Fixed hosted scratch unavailable.'}
for($p=$base;$p;$p=[IO.Path]::GetDirectoryName($p)){if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Fixed hosted scratch unavailable.'}}
$folder=Join-Path $base 'CafeCenterDurableHolderInputs'
if([IO.Directory]::Exists($folder) -or [IO.File]::Exists($folder)){throw 'Fresh holder preparation required.'}
$null=[IO.Directory]::CreateDirectory($folder)
[IO.File]::WriteAllText((Join-Path $folder 'approved-input.json'),$planText,[Text.UTF8Encoding]::new($false,$true))
$hostArchive=Join-Path $folder 'native.zip';$companionArchive=Join-Path $folder 'companion.zip'
Save-CafeDurableHolderArchive $gh $plan.artifactId $hostArchive $plan.archiveBytes $plan.archiveSha256
Save-CafeDurableHolderArchive $gh $cp.artifactId $companionArchive $cp.archiveBytes $cp.archiveSha256
$hp=[ordered]@{};foreach($row in $plan.files){$hp[$row.name]=@($row.bytes,$row.sha256)}
Expand-CafeDurableHolderArchive $hostArchive (Join-Path $folder 'host') $hp
Expand-CafeDurableHolderArchive $companionArchive (Join-Path $folder 'companion') (Get-CafeDurableHolderKnownCompanionPins)
$trust=Join-Path $folder 'trust';$null=[IO.Directory]::CreateDirectory($trust)
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe';$tp=Get-CafeDurableHolderKnownTrustPins
foreach($name in $tp.Keys){
 $url='https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$name
 $path=Join-Path $trust $name
 & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $tp[$name][0] --output $path $url 2>$null
 if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $tp[$name][0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $tp[$name][1]){throw 'Independent public holder verifier/root differs.'}
}
# No credential is passed into the subsequent native WinPS5.1 generator.
# Generator independently verifies real cryptographic proof and held bytes.
'PASS: exact provider native and companion run/artifact/job evidence, raw ZIP and pinned trust prepared; no build admission or live changes.'
