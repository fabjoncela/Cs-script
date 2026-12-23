#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne $repo -or
   $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-core-github-promote.yml@refs/heads/main"){
    throw 'The exact Core source and files must match protected standard-user pilot approval on the main promotion workflow.'
}
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
$approved=Get-CafeCorePromotionApproval $Version $env:APPROVED_CORE_PROMOTIONS
$tag=$approved.tag
$sourceRef="refs/tags/$tag"
if(-not $env:GH_TOKEN){throw 'A Core release credential is required.'}
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop).Source
$names=@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl')
$limits=@(8KB,16MB,4MB)
$held=[Collections.Generic.List[IO.FileStream]]::new()
$files=@{}
function Read-CafeApi([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'GitHub release, artifact or repository policy read failed.'}
    $json | ConvertFrom-Json -ErrorAction Stop
}
function Assert-CafeAssets($Release,[bool]$Draft){
    if($Release.tag_name -cne $tag -or $Release.draft -isnot [bool] -or $Release.draft -ne $Draft -or
       $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       (-not $Draft -and ($Release.immutable -isnot [bool] -or -not $Release.immutable -or -not $Release.published_at)) -or
       @($Release.assets).Count -ne $names.Count){throw 'Release state or asset count did not match.'}
    $seen=@{}
    foreach($asset in $Release.assets){
        if($asset.name -cnotin $names -or $seen.ContainsKey($asset.name)){throw 'Unexpected or duplicate Core asset.'}
        $expected=$files[$asset.name]
        if($asset.state -cne 'uploaded' -or $asset.size -ne $expected.Size -or $asset.digest -cne ('sha256:'+$expected.Hash)){
            throw 'Uploaded asset differs from the verified candidate.'
        }
        $seen[$asset.name]=$true
    }
}
function Assert-CafePublishPolicy {
    Assert-CafeCoreRecentImmutabilityRead $env:CAFE_REPO_IMMUTABILITY_CHECK_AT ([DateTimeOffset]::UtcNow)
    $ref=Read-CafeApi "git/ref/tags/$tag"
    if($ref.ref -cne "refs/tags/$tag"){throw 'Unexpected Core release tag.'}
    $target=$ref.object
    if($target.type -ceq 'tag' -and $target.sha -cmatch '\A[a-f0-9]{40}\z'){
        $annotation=Read-CafeApi "git/tags/$($target.sha)"
        if($annotation.sha -cne $target.sha -or $annotation.tag -cne $tag){throw 'Unexpected Core tag annotation.'}
        $target=$annotation.object
    }
    if($target.type -cne 'commit' -or $target.sha -cne $approved.source){throw 'Core tag does not point to the approved source.'}
}
try{
    Assert-CafePublishPolicy
    $run=Read-CafeApi "actions/runs/$($approved.runId)"
    $artifact=Read-CafeApi "actions/artifacts/$($approved.artifactId)"
    $jobs=(Read-CafeApi "actions/runs/$($approved.runId)/jobs").jobs
    Assert-CafeCorePromotionRun $approved $run $artifact $jobs
    $listed=Read-CafeApi "actions/runs/$($approved.runId)/artifacts?name=cafe-github-runtime-review-not-for-install"
    if($listed.total_count -ne 1 -or @($listed.artifacts).Count -ne 1 -or $listed.artifacts[0].id -ne $approved.artifactId){
        throw 'The approved artifact must be the single named runtime in the original run.'
    }
    $directory=Join-Path $env:RUNNER_TEMP ("CafeCorePromotion-"+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($directory)
    & $gh run download $approved.runId --repo "github.com/$repo" --name 'cafe-github-runtime-review-not-for-install' --dir $directory
    if($LASTEXITCODE -ne 0 -or @([IO.Directory]::EnumerateFileSystemEntries($directory)).Count -ne $names.Count){
        throw 'Unexpected or missing inventory in the retained Core artifact.'
    }
    for($i=0;$i -lt $names.Count;$i++){
        $name=$names[$i]
        $path=Join-Path $directory $name
        $item=Get-Item -LiteralPath $path -ErrorAction Stop
        if($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Invalid Core release input.'}
        $stream=[IO.FileStream]::new($path,'Open','Read','Read')
        $held.Add($stream)
        if($stream.Length -lt 1 -or $stream.Length -gt $limits[$i]){throw 'Unexpected Core release input size.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        $files[$name]=@{Path=$path;Size=$stream.Length;Hash=$digest}
    }
    Assert-CafeCorePromotionFileHashes $approved $files
    $manifest=Get-Content -LiteralPath $files[$names[0]].Path -Raw | ConvertFrom-Json -ErrorAction Stop
    if($manifest.schema -ne 2 -or $manifest.distribution -cne 'InternetCafe' -or
       @($manifest.files).Count -ne 1 -or $manifest.files[0].name -cne 'cafe.bat' -or
       $manifest.version -cne $version -or $manifest.packageSha256 -cne $files[$names[1]].Hash -or
       $manifest.packageBytes -ne $files[$names[1]].Size){throw 'Core manifest does not describe the approved runtime.'}
    foreach($name in $names[0..1]){
        $proof=@('attestation','verify',$files[$name].Path,'--bundle',$files[$names[2]].Path,'--repo',$repo,
            '--signer-workflow',"$repo/.github/workflows/cafe-managed-github-release.yml",'--signer-digest',$approved.source,
            '--source-ref',$sourceRef,'--source-digest',$approved.source,'--cert-oidc-issuer','https://token.actions.githubusercontent.com',
            '--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
        & $gh @proof
        if($LASTEXITCODE -ne 0){throw 'Internet Cafe core runtime attestation rejected.'}
    }
    Assert-CafePublishPolicy
    $create=@('api','--hostname','github.com','--method','POST',"repos/$repo/releases",'-f',"tag_name=$tag",
      '-f',"target_commitish=$($approved.source)",'-f',"name=Cafe Internet Cafe core runtime $version",'-f','body=GitHub-verified Cafe Internet Cafe core runtime.',
      '-F','draft=true','-F','prerelease=true','-f','make_latest=false')
    $created=& $gh @create
    if($LASTEXITCODE -ne 0){throw 'No new Core draft created; existing releases are never replaced.'}
    $draft=$created|ConvertFrom-Json -ErrorAction Stop
    if(($draft.id -isnot [int] -and $draft.id -isnot [long]) -or $draft.id -lt 1 -or $draft.tag_name -cne $tag -or
       $draft.draft -isnot [bool] -or -not $draft.draft -or @($draft.assets).Count){throw 'Unexpected Core draft.'}
    $paths=@(foreach($name in $names){$files[$name].Path})
    & $gh release upload $tag @paths --repo "github.com/$repo"
    if($LASTEXITCODE -ne 0){throw 'Core upload failed; release remains a draft.'}
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $true
    Assert-CafePublishPolicy
    $null=& $gh api --hostname github.com --method PATCH "repos/$repo/releases/$($draft.id)" -F 'draft=false' -F 'prerelease=true' -f 'make_latest=false'
    if($LASTEXITCODE -ne 0){throw 'Core publication not confirmed; inspect GitHub before retrying.'}
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $false
    "Published immutable Core release: https://github.com/$repo/releases/tag/$tag"
}finally{foreach($stream in $held){$stream.Dispose()}}
