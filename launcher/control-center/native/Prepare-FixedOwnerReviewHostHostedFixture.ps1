#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:CAFE_CENTER_HOSTED_ACCEPTANCE -cne 'DISPOSABLE-ONLY-NO-ACTIVATION' -or $env:CAFE_CENTER_NATIVE_FIXED_HOST_TEST -cne 'FIXED-HOST-JOURNAL-ONLY' -or -not $env:GH_TOKEN){throw 'Hosted fixed-host disposable preparation only.'}
& (Join-Path $PSScriptRoot '../Prepare-CafeCenterHostedSameBytesFixture.ps1')
$folder=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$gh=(Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source
$repo='fabjoncela/Cs-script'
$runId=51674327369;$artifactId=17804750647;$source='d908da6dbeb9c962c2d1527775086029d020bd01';$tag='cafe-github-home-v2026.12.24.20'
$archiveHash='71c03ec84d9656a28a49136f4578d6bcc6940a1a240fb577072d961a7a1a94bd';$archiveLength=217733
$artifactName='cafe-github-home-controller-not-activated'
function Read-Api([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'Exact hosted controller metadata unavailable.'}
    $json|ConvertFrom-Json
}
$run=Read-Api "actions/runs/$runId";$a=Read-Api "actions/artifacts/$artifactId";$ref=Read-Api "git/ref/tags/$tag"
$listed=Read-Api "actions/runs/$runId/artifacts";$match=@($listed.artifacts|Where-Object {$_.name -ceq $artifactName})
if($run.id -ne $runId -or $run.run_attempt -ne 1 -or $run.head_branch -cne $tag -or $run.head_sha -cne $source -or
   $run.event -cne 'workflow_dispatch' -or $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or
   $run.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$tag)) -or
   $run.repository.full_name -cne $repo -or $run.head_repository.full_name -cne $repo -or
   $ref.ref -cne ('refs/tags/'+$tag) -or $ref.object.type -cne 'commit' -or $ref.object.sha -cne $source -or
   $a.id -ne $artifactId -or $a.name -cne $artifactName -or $a.expired -isnot [bool] -or $a.expired -or
   $a.size_in_bytes -ne $archiveLength -or $a.digest -cne ('sha256:'+$archiveHash) -or
   $a.workflow_run.id -ne $runId -or $a.workflow_run.head_sha -cne $source -or $a.workflow_run.head_branch -cne $tag -or
   $a.workflow_run.repository_id -ne $run.repository.id -or $a.workflow_run.head_repository_id -ne $run.head_repository.id -or
   $match.Count -ne 1 -or $match[0].id -ne $artifactId){throw 'Exact controller build/tag/artifact metadata mismatch.'}
$archive=Join-Path $folder 'controller20.zip'
& $gh api --hostname github.com "repos/$repo/actions/artifacts/$artifactId/zip" > $archive
if($LASTEXITCODE -or (Get-Item -LiteralPath $archive).Length -ne $archiveLength -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $archiveHash){throw 'Exact controller archive mismatch.'}
$out=Join-Path $folder 'controller20'
if(Test-Path -LiteralPath $out){throw 'Unexpected controller fixture directory.'}
$null=[IO.Directory]::CreateDirectory($out)
$entries=@{'CafeManagedUpdateHost.exe'=@(962048,'22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb');'controller-proof.jsonl'=@(11805,'ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc')}
$z=[IO.Compression.ZipFile]::OpenRead($archive)
try{
    if($z.Entries.Count -ne 2){throw 'Unexpected exact controller archive inventory.'}
    foreach($name in $entries.Keys){
        $match=@($z.Entries|Where-Object FullName -ceq $name)
        if($match.Count -ne 1 -or $match[0].Length -ne $entries[$name][0]){throw 'Unexpected controller entry.'}
        $path=Join-Path $out $name
        [IO.Compression.ZipFileExtensions]::ExtractToFile($match[0],$path,$false)
        if((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $entries[$name][1]){throw 'Exact controller entry hash mismatch.'}
    }
}finally{$z.Dispose()}
'PASS: exact four retained build archives prepared for fixed native host disposable proof only.'
