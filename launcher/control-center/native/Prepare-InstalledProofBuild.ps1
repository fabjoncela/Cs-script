#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-installed-proof-build.yml@refs/heads/main' -or
   $env:CAFE_CENTER_NATIVE_PREFLIGHT_BUILD -cne 'BUILD-INSTALLED-PROOF-NO-PUBLISH' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or
   @(git status --porcelain).Count -or -not $env:GH_TOKEN){throw 'Exact reviewed hosted-main installed-proof build only.'}
# A canonical plan and independently approved digest must be provided by the
# owner workflow input; the generator is source-only, not a proof verifier.
if($env:APPROVED_PLAN_SHA256 -cnotmatch '\A[a-f0-9]{64}\z' -or -not $env:APPROVED_PLAN -or $env:APPROVED_PLAN.Length -gt 8192){throw 'Exact installed-proof plan required.'}
$planFile=Join-Path $env:RUNNER_TEMP 'CafeCenterInstalledProofPlan.json'
$generated=Join-Path $env:RUNNER_TEMP 'CafeCenterInstalledProofGenerated'
if([IO.File]::Exists($planFile) -or [IO.Directory]::Exists($generated)){throw 'Installed-proof scratch already exists.'}
$repoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
[IO.File]::WriteAllText($planFile,$env:APPROVED_PLAN,[Text.UTF8Encoding]::new($false,$true))
& python -B (Join-Path $PSScriptRoot 'installed_proof_plan.py') --repo $repoRoot --plan $planFile --approved-sha256 $env:APPROVED_PLAN_SHA256 --output $generated
if($LASTEXITCODE -or (Get-FileHash -LiteralPath $planFile).Hash.ToLowerInvariant() -cne $env:APPROVED_PLAN_SHA256){throw 'Approved build plan rejected.'}
$plan=Get-Content -LiteralPath $planFile -Raw|ConvertFrom-Json
# Reuse exact historic .17/.19/independent20 archive preparation and pinned
# verifier/root. No legacy .20 controller download or runtime build.
& (Join-Path $PSScriptRoot '../Prepare-CafeCenterHostedSameBytesFixture.ps1')
$folder=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$gh=(Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source
$repo='fabjoncela/Cs-script'
$runId=51978252869;$artifactId=17924325385;$source='555e0cb0227683f16892f19279eb5c94f964e2f0';$tag='cafe-github-home-v2026.12.26.6'
$archiveHash='f51b3e58d755fd68a4bb45d61900f368bfb8fb765dc2afef2ec270661ccf0951';$archiveLength=228022
$artifactName='cafe-github-home-controller-not-activated'
function Read-Api([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'Exact hosted metadata unavailable.'}
    return ($json|ConvertFrom-Json)
}
$run=Read-Api "actions/runs/$runId";$a=Read-Api "actions/artifacts/$artifactId";$ref=Read-Api "git/ref/tags/$tag"
$listed=Read-Api "actions/runs/$runId/artifacts";$match=@($listed.artifacts|Where-Object {$_.name -ceq $artifactName})
if($run.id -ne $runId -or $run.run_attempt -ne 1 -or $run.head_branch -cne $tag -or $run.head_sha -cne $source -or
   $run.event -cne 'workflow_dispatch' -or $run.actor.login -cne 'fabjoncela' -or $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or
   $run.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$tag)) -or
   $run.repository.full_name -cne $repo -or $run.head_repository.full_name -cne $repo -or
   $ref.ref -cne ('refs/tags/'+$tag) -or $ref.object.type -cne 'commit' -or $ref.object.sha -cne $source -or
   $a.id -ne $artifactId -or $a.name -cne $artifactName -or $a.expired -isnot [bool] -or $a.expired -or
   $a.size_in_bytes -ne $archiveLength -or $a.digest -cne ('sha256:'+$archiveHash) -or
   $a.workflow_run.id -ne $runId -or $a.workflow_run.head_sha -cne $source -or $a.workflow_run.head_branch -cne $tag -or
   $a.workflow_run.repository_id -ne $run.repository.id -or $a.workflow_run.head_repository_id -ne $run.head_repository.id -or
   $match.Count -ne 1 -or $match[0].id -ne $artifactId){throw 'Exact controller build/tag/artifact metadata mismatch.'}
$jobs=Read-Api "actions/runs/$runId/jobs?per_page=100"
foreach($name in 'fixtures','candidate','publish-home','continue-routine'){
    $expected=if($name -cin @('fixtures','candidate')){'success'}else{'skipped'}
    $j=@($jobs.jobs|Where-Object name -ceq $name)
    if($j.Count -ne 1 -or $j[0].run_attempt -ne 1 -or $j[0].conclusion -cne $expected){throw 'Controller build-only job evidence differs.'}
}
$archive=Join-Path $folder 'controller266.zip'
& $gh api --hostname github.com "repos/$repo/actions/artifacts/$artifactId/zip" > $archive
if($LASTEXITCODE -or (Get-Item -LiteralPath $archive).Length -ne $archiveLength -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $archiveHash){throw 'Exact controller archive mismatch.'}
$out=Join-Path $folder 'controller266';$null=[IO.Directory]::CreateDirectory($out)
$entries=@{'CafeManagedUpdateHost.exe'=@(1005568,'93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894');'controller-proof.jsonl'=@(11683,'2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1')}
$z=[IO.Compression.ZipFile]::OpenRead($archive)
try{
    if($z.Entries.Count -ne 2){throw 'Unexpected controller archive inventory.'}
    foreach($name in $entries.Keys){
        $e=@($z.Entries|Where-Object FullName -ceq $name)
        if($e.Count -ne 1 -or $e[0].Length -ne $entries[$name][0]){throw 'Unexpected controller entry.'}
        $path=Join-Path $out $name
        [IO.Compression.ZipFileExtensions]::ExtractToFile($e[0],$path,$false)
        if((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $entries[$name][1]){throw 'Controller entry hash mismatch.'}
    }
}finally{$z.Dispose()}

# Distinct selected-companion capability; exact genuine hosted artifact only.
# No selected companion is accepted from a local installation or generated fixture.
function Confirm-ReviewedTag([string]$Tag,[string]$ObjectSha,[string]$Source,[bool]$AllowDirect){
    $ref=Read-Api "git/ref/tags/$Tag"
    if($ref.ref -cne ('refs/tags/'+$Tag) -or $ref.object.sha -cne $ObjectSha){throw 'Approved tag identity differs.'}
    if($ref.object.type -ceq 'commit' -and $AllowDirect -and $ObjectSha -ceq $Source){return}
    if($ref.object.type -cne 'tag'){throw 'Approved annotated tag required.'}
    $obj=Read-Api ('git/tags/'+$ObjectSha)
    if($obj.sha -cne $ObjectSha -or $obj.tag -cne $Tag -or $obj.object.type -cne 'commit' -or $obj.object.sha -cne $Source){throw 'Approved one-hop tag source differs.'}
}
if($plan.capability -ceq 'InstalledStatusOnlySelectionV1'){
    $pin=$plan.selectedCompanion
    $centerTag='cafe-github-home-v'+$pin.version
    Confirm-ReviewedTag $centerTag $pin.tagObjectSha $pin.sourceSha $true
    $centerRun=Read-Api ('actions/runs/'+$pin.runId)
    $centerArtifact=Read-Api ('actions/artifacts/'+$pin.artifactId)
    $artifactName='cafe-control-center-status-only-review-not-installed'
    $listed=Read-Api ('actions/runs/'+$pin.runId+'/artifacts?per_page=100')
    $match=@($listed.artifacts|Where-Object name -CEQ $artifactName)
    if($centerRun.id -ne $pin.runId -or $centerRun.run_attempt -ne 1 -or $centerRun.event -cne 'workflow_dispatch' -or
       $centerRun.actor.login -cne 'fabjoncela' -or $centerRun.triggering_actor.login -cne 'fabjoncela' -or $centerRun.status -cne 'completed' -or $centerRun.conclusion -cne 'success' -or
       $centerRun.head_branch -cne $centerTag -or $centerRun.head_sha -cne $pin.sourceSha -or
       $centerRun.display_title -cne ('Center status-only review '+$centerTag) -or
       $centerRun.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$centerTag)) -or
       $centerRun.repository.full_name -cne $repo -or $centerRun.head_repository.full_name -cne $repo -or
       $centerArtifact.id -ne $pin.artifactId -or $centerArtifact.name -cne $artifactName -or $centerArtifact.expired -isnot [bool] -or $centerArtifact.expired -or
       $centerArtifact.size_in_bytes -ne $pin.archiveBytes -or $centerArtifact.digest -cne ('sha256:'+$pin.archiveSha256) -or
       $centerArtifact.workflow_run.id -ne $pin.runId -or $centerArtifact.workflow_run.head_sha -cne $pin.sourceSha -or $centerArtifact.workflow_run.head_branch -cne $centerTag -or
       $centerArtifact.workflow_run.repository_id -ne $centerRun.repository.id -or $centerArtifact.workflow_run.head_repository_id -ne $centerRun.head_repository.id -or
       $listed.total_count -ne 1 -or $match.Count -ne 1 -or $match[0].id -ne $pin.artifactId){throw 'Exact selected status-only build/artifact metadata mismatch.'}
    $jobs=Read-Api ('actions/runs/'+$pin.runId+'/jobs?per_page=100')
    if($jobs.total_count -ne 5){throw 'Unexpected selected status-only build job inventory.'}
    foreach($name in 'fixtures','center-status-only-candidate','candidate','continue-routine','publish-home'){
        $expected=if($name -cin @('fixtures','center-status-only-candidate')){'success'}else{'skipped'}
        $j=@($jobs.jobs|Where-Object name -ceq $name)
        if($j.Count -ne 1 -or $j[0].run_attempt -ne 1 -or $j[0].conclusion -cne $expected){throw 'Selected status-only build job evidence differs.'}
    }
    $archive=Join-Path $folder 'selected-status-only.zip'
    & $gh api --hostname github.com ("repos/$repo/actions/artifacts/"+$pin.artifactId+'/zip') > $archive
    if($LASTEXITCODE -or (Get-Item -LiteralPath $archive).Length -ne $pin.archiveBytes -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $pin.archiveSha256){throw 'Exact status-only archive mismatch.'}
    $out=Join-Path $folder 'selected-status-only';$null=[IO.Directory]::CreateDirectory($out)
    $entries=@{'CafeControlCenter.ps1'=@($pin.companionBytes,$pin.companionSha256);'control-center-proof.jsonl'=@($pin.proofBytes,$pin.proofSha256)}
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try{
        if($z.Entries.Count -ne 2){throw 'Unexpected status-only archive inventory.'}
        foreach($name in $entries.Keys){
            $e=@($z.Entries|Where-Object FullName -ceq $name)
            if($e.Count -ne 1 -or $e[0].Length -ne $entries[$name][0]){throw 'Unexpected status-only entry.'}
            $path=Join-Path $out $name
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e[0],$path,$false)
            if((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $entries[$name][1]){throw 'Status-only entry hash mismatch.'}
        }
    }finally{$z.Dispose()}
    Confirm-ReviewedTag $centerTag $pin.tagObjectSha $pin.sourceSha $true
}

# Exact immutable, separately released runtime from the approved plan. Never
# resolve Latest or derive the runtime version from the retained controller.
$runtimeVersion=$plan.runtime.version;$runtimeSource=$plan.runtime.sourceSha
$runtimeTag='cafe-github-home-v'+$runtimeVersion
$release=Read-Api "releases/tags/$runtimeTag";$runtimeRef=Read-Api "git/ref/tags/$runtimeTag"
Confirm-ReviewedTag $runtimeTag $plan.runtime.tagObjectSha $runtimeSource ($plan.capability -ceq 'InstalledStatusOnlySelectionV1')
if($release.id -ne $plan.runtime.releaseId -or $release.tag_name -cne $runtimeTag -or $release.immutable -isnot [bool] -or -not $release.immutable -or $release.draft -isnot [bool] -or $release.draft -or
   $release.prerelease -isnot [bool] -or -not $release.prerelease -or -not $release.published_at -or @($release.assets).Count -ne 3){throw 'Exact immutable approved runtime required.'}
$runtime=Join-Path $folder 'runtimeApproved';$null=[IO.Directory]::CreateDirectory($runtime)
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($pin in $plan.runtime.assets){
    $name=$pin.name;$asset=@($release.assets|Where-Object name -ceq $name)
    $url="https://github.com/$repo/releases/download/$runtimeTag/$name"
    if($asset.Count -ne 1 -or $asset[0].id -ne $pin.id -or $asset[0].state -cne 'uploaded' -or $asset[0].size -ne $pin.bytes -or $asset[0].digest -cne ('sha256:'+$pin.sha256) -or $asset[0].browser_download_url -cne $url){throw 'Exact runtime asset differs from approved plan.'}
    $path=Join-Path $runtime $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $pin.bytes --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $pin.bytes -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $pin.sha256){throw 'Approved runtime downloaded bytes differ.'}
}
# Recheck immutable public selection/identity after exact downloads.
$again=Read-Api "releases/tags/$runtimeTag";$refAgain=Read-Api "git/ref/tags/$runtimeTag"
if($again.id -ne $release.id -or $again.immutable -isnot [bool] -or -not $again.immutable -or $again.draft -or $again.prerelease -isnot [bool] -or -not $again.prerelease -or -not $again.published_at -or @($again.assets).Count -ne 3 -or $refAgain.ref -cne $runtimeRef.ref -or $refAgain.object.type -cne $runtimeRef.object.type -or $refAgain.object.sha -cne $plan.runtime.tagObjectSha){throw 'Approved runtime changed during preparation.'}
foreach($pin in $plan.runtime.assets){$same=@($again.assets|Where-Object name -ceq $pin.name);if($same.Count -ne 1 -or $same[0].id -ne $pin.id -or $same[0].size -ne $pin.bytes -or $same[0].state -cne 'uploaded' -or $same[0].digest -cne ('sha256:'+$pin.sha256)){throw 'Approved runtime inventory changed.'}}
'PASS: exact historical proof inputs, retained .26.6 controller artifact and approved immutable Home runtime prepared; no host or installation.'
