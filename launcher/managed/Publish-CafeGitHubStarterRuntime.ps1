#Requires -Version 5.1
param([Parameter(Mandatory)][string]$ReleaseDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne $repo -or
   $env:GITHUB_SHA -cnotmatch '\A[a-f0-9]{40}\z' -or $env:APPROVED_STARTER_PAIRED_PILOT_SHA -cne $env:GITHUB_SHA -or
   $env:GITHUB_REF -cnotmatch '\Arefs/tags/(cafe-github-starter-v([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}))\z'){
    throw 'The exact Starter source must match the protected paired-pilot approval.'
}
$tag=$Matches[1]
$version=$Matches[2]
if(-not $env:GH_TOKEN -or -not $env:CAFE_IMMUTABILITY_READ_TOKEN){throw 'Release and repository policy credentials are required.'}
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop).Source
$names=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl')
$limits=@(8KB,16MB,4MB)
$directory=(Get-Item -LiteralPath $ReleaseDirectory -ErrorAction Stop).FullName
if(@([IO.Directory]::EnumerateFileSystemEntries($directory)).Count -ne $names.Count){throw 'Unexpected Starter publication inventory.'}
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
        if($asset.name -cnotin $names -or $seen.ContainsKey($asset.name)){throw 'Unexpected or duplicate Starter asset.'}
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
    if($ref.ref -cne "refs/tags/$tag"){throw 'Unexpected Starter release tag.'}
    $target=$ref.object
    if($target.type -ceq 'tag' -and $target.sha -cmatch '\A[a-f0-9]{40}\z'){
        $annotation=Read-CafeApi "git/tags/$($target.sha)"
        if($annotation.sha -cne $target.sha -or $annotation.tag -cne $tag){throw 'Unexpected Starter tag annotation.'}
        $target=$annotation.object
    }
    if($target.type -cne 'commit' -or $target.sha -cne $env:GITHUB_SHA){throw 'Starter tag does not point to the approved source.'}
}
try{
    for($i=0;$i -lt $names.Count;$i++){
        $name=$names[$i]
        $path=Join-Path $directory $name
        $item=Get-Item -LiteralPath $path -ErrorAction Stop
        if($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Invalid Starter release input.'}
        $stream=[IO.FileStream]::new($path,'Open','Read','Read')
        $held.Add($stream)
        if($stream.Length -lt 1 -or $stream.Length -gt $limits[$i]){throw 'Unexpected Starter release input size.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        $files[$name]=@{Path=$path;Size=$stream.Length;Hash=$digest}
    }
    $manifest=Get-Content -LiteralPath $files[$names[0]].Path -Raw | ConvertFrom-Json -ErrorAction Stop
    if($manifest.version -cne $version -or $manifest.packageSha256 -cne $files[$names[1]].Hash -or
       $manifest.packageBytes -ne $files[$names[1]].Size){throw 'Starter manifest does not describe the approved runtime.'}
    $inventory=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
    $manifestBytes=[IO.File]::ReadAllBytes($files[$names[0]].Path)
    $packageBytes=[IO.File]::ReadAllBytes($files[$names[1]].Path)
    $proofBytes=[IO.File]::ReadAllBytes($files[$names[2]].Path)
    $null=& $inventory {
        param($m,$p,$proof,$v,$sha,$coords)
        $approved=ConvertFrom-CafeStarterPilotApproval $coords
        Assert-CafeStarterPilotBytes $approved $v $sha $m $p $proof
        Read-CafeGitHubStarterCandidateInventory $m $p $v
    } $manifestBytes $packageBytes $proofBytes $version $env:GITHUB_SHA $env:APPROVED_PILOT_COORDINATES
    foreach($name in $names[0..1]){
        $proof=@('attestation','verify',$files[$name].Path,'--bundle',$files[$names[2]].Path,'--repo',$repo,
            '--signer-workflow',"$repo/.github/workflows/cafe-starter-github-release.yml",'--signer-digest',$env:GITHUB_SHA,
            '--source-ref',$env:GITHUB_REF,'--source-digest',$env:GITHUB_SHA,'--cert-oidc-issuer','https://token.actions.githubusercontent.com',
            '--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
        & $gh @proof
        if($LASTEXITCODE -ne 0){throw 'Starter runtime attestation rejected.'}
    }
    Assert-CafePublishPolicy
    $create=@('api','--hostname','github.com','--method','POST',"repos/$repo/releases",'-f',"tag_name=$tag",
      '-f',"target_commitish=$env:GITHUB_SHA",'-f',"name=Cafe Home Starter runtime $version",'-f','body=GitHub-verified Cafe Home Starter runtime.',
      '-F','draft=true','-F','prerelease=true','-f','make_latest=false')
    $created=& $gh @create
    if($LASTEXITCODE -ne 0){throw 'No new Starter draft created; existing releases are never replaced.'}
    $draft=$created|ConvertFrom-Json -ErrorAction Stop
    if(($draft.id -isnot [int] -and $draft.id -isnot [long]) -or $draft.id -lt 1 -or $draft.tag_name -cne $tag -or
       $draft.draft -isnot [bool] -or -not $draft.draft -or @($draft.assets).Count){throw 'Unexpected Starter draft.'}
    $paths=@(foreach($name in $names){$files[$name].Path})
    & $gh release upload $tag @paths --repo "github.com/$repo"
    if($LASTEXITCODE -ne 0){throw 'Starter upload failed; release remains a draft.'}
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $true
    Assert-CafePublishPolicy
    $null=& $gh api --hostname github.com --method PATCH "repos/$repo/releases/$($draft.id)" -F 'draft=false' -F 'prerelease=true' -f 'make_latest=false'
    if($LASTEXITCODE -ne 0){throw 'Starter publication not confirmed; inspect GitHub before retrying.'}
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $false
    "Published immutable Starter release: https://github.com/$repo/releases/tag/$tag"
}finally{foreach($stream in $held){$stream.Dispose()}}
