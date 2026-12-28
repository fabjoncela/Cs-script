#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='CurrentBuild')]
param(
  [Parameter(Mandatory,ParameterSetName='CurrentBuild')][string]$ReleaseDirectory,
  [Parameter(Mandatory,ParameterSetName='RetainedArtifact')][string]$ExactArtifactVersion
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne $repo -or
   $env:GITHUB_SHA -cnotmatch '\A[a-f0-9]{40}\z'){
    throw 'Home publication runs only in the repository GitHub workflow.'
}
$approved=$null
if($PSCmdlet.ParameterSetName -ceq 'RetainedArtifact'){
    if($env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-home-github-promote.yml@refs/heads/main"){
        throw 'Retained Home promotion is restricted to the main promotion workflow.'
    }
    Import-Module (Join-Path $PSScriptRoot 'CafeHomePromotionApproval.psm1') -Force -DisableNameChecking
    $approved=Get-CafeHomePromotionApproval $ExactArtifactVersion $env:APPROVED_HOME_PROMOTIONS
    $tag=$approved.tag
    $version=$ExactArtifactVersion
    $source=$approved.source
}else{
    if($env:APPROVED_PAIRED_PILOT_SHA -cne $env:GITHUB_SHA -or
       $env:GITHUB_REF -cnotmatch '\Arefs/tags/(cafe-github-home-v([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}))\z'){
        throw 'The exact Home source must match the protected paired-pilot approval.'
    }
    $tag=$Matches[1]
    $version=$Matches[2]
    $source=$env:GITHUB_SHA
}
$sourceRef="refs/tags/$tag"
if(-not $env:GH_TOKEN -or -not $env:CAFE_IMMUTABILITY_READ_TOKEN){throw 'Release and repository policy credentials are required.'}
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
Import-Module (Join-Path $PSScriptRoot 'CafePromotionParallelReads.psm1') -Force -DisableNameChecking
$names=@('cafe-home-runtime.manifest.json','cafe-home-runtime.zip','runtime-proof.jsonl')
$limits=@(8KB,16MB,4MB)
$held=[Collections.Generic.List[IO.FileStream]]::new()
$files=@{}
function Read-CafeApi([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'GitHub release or repository policy read failed.'}
    $json | ConvertFrom-Json -ErrorAction Stop
}
function Assert-CafeAssets($Release,[bool]$Draft){
    if($Release.tag_name -cne $tag -or $Release.draft -isnot [bool] -or $Release.draft -ne $Draft -or
       $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       (-not $Draft -and ($Release.immutable -isnot [bool] -or -not $Release.immutable -or -not $Release.published_at)) -or
       @($Release.assets).Count -ne $names.Count){throw 'Release state or asset count did not match.'}
    $seen=@{}
    foreach($asset in $Release.assets){
        if($asset.name -cnotin $names -or $seen.ContainsKey($asset.name)){throw 'Unexpected or duplicate Home asset.'}
        $expected=$files[$asset.name]
        if($asset.state -cne 'uploaded' -or $asset.size -ne $expected.Size -or $asset.digest -cne ('sha256:'+$expected.Hash)){
            throw 'Uploaded asset differs from the verified candidate.'
        }
        $seen[$asset.name]=$true
    }
}
function Assert-CafePublishPolicy {
    $saved=$env:GH_TOKEN
    try{
        $env:GH_TOKEN=$env:CAFE_IMMUTABILITY_READ_TOKEN
        $policy=Read-CafeApi 'immutable-releases'
        if($policy.enabled -isnot [bool] -or -not $policy.enabled){throw 'Repository release immutability is disabled.'}
    }finally{$env:GH_TOKEN=$saved}
    $ref=Read-CafeApi "git/ref/tags/$tag"
    if($ref.ref -cne "refs/tags/$tag"){throw 'Unexpected Home release tag.'}
    $target=$ref.object
    if($target.type -ceq 'tag' -and $target.sha -cmatch '\A[a-f0-9]{40}\z'){
        $annotation=Read-CafeApi "git/tags/$($target.sha)"
        if($annotation.sha -cne $target.sha -or $annotation.tag -cne $tag){throw 'Unexpected Home tag annotation.'}
        $target=$annotation.object
    }
    if($target.type -cne 'commit' -or $target.sha -cne $source){throw 'Home tag does not point to the approved source.'}
}
try{
    if($null -ne $approved){
        Assert-CafePublishPolicy
        $metadata=Invoke-CafePromotionReadBatch $gh ([ordered]@{
            Run=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approved.runId)")
            Artifact=@('api','--hostname','github.com',"repos/$repo/actions/artifacts/$($approved.artifactId)")
            Jobs=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approved.runId)/attempts/$($approved.runAttempt)/jobs")
            Listed=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approved.runId)/artifacts?name=cafe-github-runtime-review-not-for-install")
            Comparison=@('api','--hostname','github.com',"repos/$repo/compare/$source...$($env:GITHUB_SHA)")
        })
        $run=$metadata.Run | ConvertFrom-Json -ErrorAction Stop
        $artifact=$metadata.Artifact | ConvertFrom-Json -ErrorAction Stop
        $jobs=($metadata.Jobs | ConvertFrom-Json -ErrorAction Stop).jobs
        $listed=$metadata.Listed | ConvertFrom-Json -ErrorAction Stop
        Assert-CafeHomePromotionRun $approved $run $artifact $jobs $listed
        $comparison=$metadata.Comparison | ConvertFrom-Json -ErrorAction Stop
        if($comparison.status -cnotin @('ahead','identical') -or $comparison.merge_base_commit.sha -cne $source){
            throw 'Approved Home source is not an ancestor of the main promotion workflow.'
        }
        $ReleaseDirectory=Join-Path $env:RUNNER_TEMP ("CafeHomePromotion-"+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($ReleaseDirectory)
        & $gh run download $approved.runId --repo "github.com/$repo" --name cafe-github-runtime-review-not-for-install --dir $ReleaseDirectory
        if($LASTEXITCODE -ne 0){throw 'The exact retained Home artifact was not downloadable.'}
    }
    $dir=Get-Item -LiteralPath $ReleaseDirectory -ErrorAction Stop
    if(-not $dir.PSIsContainer -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
       @([IO.Directory]::EnumerateFileSystemEntries($dir.FullName)).Count -ne $names.Count){throw 'Unexpected Home publication inventory.'}
    $directory=$dir.FullName
    for($i=0;$i -lt $names.Count;$i++){
        $name=$names[$i]
        $path=Join-Path $directory $name
        $item=Get-Item -LiteralPath $path -ErrorAction Stop
        if($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Invalid Home release input.'}
        $stream=[IO.FileStream]::new($path,'Open','Read','Read')
        $held.Add($stream)
        if($stream.Length -lt 1 -or $stream.Length -gt $limits[$i]){throw 'Unexpected Home release input size.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        $files[$name]=@{Path=$path;Size=$stream.Length;Hash=$digest}
    }
    if($null -ne $approved){Assert-CafeHomePromotionFileHashes $approved $files}
    $manifest=Get-Content -LiteralPath $files[$names[0]].Path -Raw | ConvertFrom-Json -ErrorAction Stop
    if($manifest.schema -ne 1 -or @($manifest.files).Count -ne 2 -or
       'cafe.bat' -cnotin @($manifest.files.name) -or 'HomeRemote.ps1' -cnotin @($manifest.files.name) -or $manifest.version -cne $version -or $manifest.packageSha256 -cne $files[$names[1]].Hash -or
       $manifest.packageBytes -ne $files[$names[1]].Size){throw 'Home manifest does not describe the approved runtime.'}
    $proofCommands=[ordered]@{}
    foreach($name in $names[0..1]){
        $proofCommands[$name]=@('attestation','verify',$files[$name].Path,'--bundle',$files[$names[2]].Path,'--repo',$repo,
            '--signer-workflow',"$repo/.github/workflows/cafe-managed-github-release.yml",'--signer-digest',$source,
            '--source-ref',$sourceRef,'--source-digest',$source,'--cert-oidc-issuer','https://token.actions.githubusercontent.com',
            '--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
    }
    $proofResults=Invoke-CafePromotionReadBatch $gh $proofCommands
    foreach($name in $names[0..1]){$proofResults[$name]}
    Assert-CafePublishPolicy
    $create=@('api','--hostname','github.com','--method','POST',"repos/$repo/releases",'-f',"tag_name=$tag",
      '-f',"target_commitish=$source",'-f',"name=Cafe Home runtime $version",'-f','body=GitHub-verified Cafe Home Agent runtime.',
      '-F','draft=true','-F','prerelease=true','-f','make_latest=false')
    $created=& $gh @create
    if($LASTEXITCODE -ne 0){throw 'No new Home draft created; existing releases are never replaced.'}
    $draft=$created|ConvertFrom-Json -ErrorAction Stop
    if(($draft.id -isnot [int] -and $draft.id -isnot [long]) -or $draft.id -lt 1 -or $draft.tag_name -cne $tag -or
       $draft.draft -isnot [bool] -or -not $draft.draft -or @($draft.assets).Count){throw 'Unexpected Home draft.'}
    $paths=@(foreach($name in $names){$files[$name].Path})
    & $gh release upload $tag @paths --repo "github.com/$repo"
    if($LASTEXITCODE -ne 0){throw 'Home upload failed; release remains a draft.'}
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $true
    Assert-CafePublishPolicy
    $null=& $gh api --hostname github.com --method PATCH "repos/$repo/releases/$($draft.id)" -F 'draft=false' -F 'prerelease=true' -f 'make_latest=false'
    if($LASTEXITCODE -ne 0){throw 'Home publication not confirmed; inspect GitHub before retrying.'}
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $false
    "Published immutable Home release: https://github.com/$repo/releases/tag/$tag"
}finally{foreach($stream in $held){$stream.Dispose()}}
