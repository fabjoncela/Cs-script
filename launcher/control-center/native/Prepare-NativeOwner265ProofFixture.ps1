#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-native-owner265-preflight-build.yml@refs/heads/main' -or
   $env:CAFE_CENTER_NATIVE_PREFLIGHT_BUILD -cne 'BUILD-OWNER265-PREFLIGHT-NO-PUBLISH' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or
   @(git status --porcelain).Count -or -not $env:GH_TOKEN){throw 'Exact reviewed hosted-main owner265 build only.'}
# Reuse exact historic .17/.19/independent20 archive preparation and pinned
# verifier/root. No legacy .20 controller download or runtime build.
& (Join-Path $PSScriptRoot '../Prepare-CafeCenterHostedSameBytesFixture.ps1')
$folder=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$gh=(Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source
$repo='fabjoncela/Cs-script'
$runId=51969682275;$artifactId=17920975683;$source='5ae421f16225de9492b42e6a99bf45e3990c3bf6';$tag='cafe-github-home-v2026.12.26.5'
$archiveHash='04f647200e03eb9d613a7b0f09c41c236b11557de0510115bb6e6b30798494b8';$archiveLength=227151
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
$archive=Join-Path $folder 'controller265.zip'
& $gh api --hostname github.com "repos/$repo/actions/artifacts/$artifactId/zip" > $archive
if($LASTEXITCODE -or (Get-Item -LiteralPath $archive).Length -ne $archiveLength -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $archiveHash){throw 'Exact controller archive mismatch.'}
$out=Join-Path $folder 'controller265';$null=[IO.Directory]::CreateDirectory($out)
$entries=@{'CafeManagedUpdateHost.exe'=@(1000960,'313daeea84e1cdadc2ffc76fb8bd6632bb0896153869dd349ef17b20246a6d0f');'controller-proof.jsonl'=@(11824,'0f913aa32c977e8e2d1b90f7ca11c0543d01842268bc3ce77323428146f3a7dd')}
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
# Retained runtime is a separate immutable public subject, not .26.5 build.
$runtimeSource='27cc506015b2625515b95ec8c9daf097b43bb4f7';$runtimeTag='cafe-github-home-v2026.12.26.2'
$release=Read-Api "releases/tags/$runtimeTag";$runtimeRef=Read-Api "git/ref/tags/$runtimeTag"
$runtimePins=[ordered]@{'cafe-home-runtime.manifest.json'=@(382,'146a4d1bee2fb269b3a608541114cff5198dd8f64190ef11d9eaa70205fc30eb');'cafe-home-runtime.zip'=@(294508,'aae79a55544dbb4adc8f1516ab14ccefe71c412cbf5309c5b3c8f927b57e3bfa');'runtime-proof.jsonl'=@(12090,'13cd096de96412814676b80cb04e331bbda2df5a3c27c563098b648151301290')}
if($release.tag_name -cne $runtimeTag -or $release.immutable -isnot [bool] -or -not $release.immutable -or $release.draft -isnot [bool] -or $release.draft -or
   $release.prerelease -isnot [bool] -or -not $release.prerelease -or -not $release.published_at -or @($release.assets).Count -ne 3 -or
   $runtimeRef.ref -cne ('refs/tags/'+$runtimeTag) -or $runtimeRef.object.type -cne 'commit' -or $runtimeRef.object.sha -cne $runtimeSource){throw 'Exact immutable retained runtime required.'}
$runtime=Join-Path $folder 'runtime262';$null=[IO.Directory]::CreateDirectory($runtime)
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($name in $runtimePins.Keys){
    $asset=@($release.assets|Where-Object name -ceq $name)
    $pin=$runtimePins[$name];$url="https://github.com/$repo/releases/download/$runtimeTag/$name"
    if($asset.Count -ne 1 -or $asset[0].state -cne 'uploaded' -or $asset[0].size -ne $pin[0] -or $asset[0].digest -cne ('sha256:'+$pin[1]) -or $asset[0].browser_download_url -cne $url){throw 'Exact retained runtime asset differs.'}
    $path=Join-Path $runtime $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $pin[0] --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $pin[0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $pin[1]){throw 'Retained runtime downloaded bytes differ.'}
}
'PASS: exact historic proof inputs, .26.5 controller artifact, immutable .26.2 runtime inputs prepared; no publication or installation.'
