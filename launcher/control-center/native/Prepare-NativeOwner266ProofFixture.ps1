#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-native-owner266-preflight-build.yml@refs/heads/main' -or
   $env:CAFE_CENTER_NATIVE_PREFLIGHT_BUILD -cne 'BUILD-OWNER266-PREFLIGHT-NO-PUBLISH' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or
   @(git status --porcelain).Count -or -not $env:GH_TOKEN){throw 'Exact reviewed hosted-main owner266 build only.'}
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
# Retained runtime is a separate immutable public subject, not .26.6 build.
$runtimeSource='d02cce218c6dd93d3a8d885b1a891c10ec77b261';$runtimeTag='cafe-github-home-v2026.12.26.10'
$release=Read-Api "releases/tags/$runtimeTag";$runtimeRef=Read-Api "git/ref/tags/$runtimeTag"
$runtimePins=[ordered]@{'cafe-home-runtime.manifest.json'=@(383,'fbad5290de12d67ba1c8a198d05712c1c8c06a69d8357e24c6eddf69d32016b8');'cafe-home-runtime.zip'=@(308412,'c60f1cfc8cba702792c3314187218ddb7dfe56243358020ecb3cfd391d72466f');'runtime-proof.jsonl'=@(11863,'3dae864b8438072f5a8f401eee3e3414f034ba96010ff2cb144db1ad5b276d55')}
if($release.tag_name -cne $runtimeTag -or $release.immutable -isnot [bool] -or -not $release.immutable -or $release.draft -isnot [bool] -or $release.draft -or
   $release.prerelease -isnot [bool] -or -not $release.prerelease -or -not $release.published_at -or @($release.assets).Count -ne 3 -or
   $runtimeRef.ref -cne ('refs/tags/'+$runtimeTag) -or $runtimeRef.object.type -cne 'commit' -or $runtimeRef.object.sha -cne $runtimeSource){throw 'Exact immutable retained runtime required.'}
$runtime=Join-Path $folder 'runtime2610';$null=[IO.Directory]::CreateDirectory($runtime)
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($name in $runtimePins.Keys){
    $asset=@($release.assets|Where-Object name -ceq $name)
    $pin=$runtimePins[$name];$url="https://github.com/$repo/releases/download/$runtimeTag/$name"
    if($asset.Count -ne 1 -or $asset[0].state -cne 'uploaded' -or $asset[0].size -ne $pin[0] -or $asset[0].digest -cne ('sha256:'+$pin[1]) -or $asset[0].browser_download_url -cne $url){throw 'Exact retained runtime asset differs.'}
    $path=Join-Path $runtime $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $pin[0] --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $pin[0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $pin[1]){throw 'Retained runtime downloaded bytes differ.'}
}
'PASS: exact historic proof inputs, .26.6 controller artifact, immutable .26.10 runtime inputs prepared; no publication or installation.'
