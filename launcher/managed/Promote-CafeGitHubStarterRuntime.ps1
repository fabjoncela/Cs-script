#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
   $env:GITHUB_REPOSITORY -cne $repo -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-starter-github-promote.yml@refs/heads/main" -or -not $env:GH_TOKEN){throw 'Only protected main Starter promotion.'}
Import-Module (Join-Path $PSScriptRoot 'CafeStarterPromotionApproval.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
$policy=Get-CafeStarterPromotionApproval $Version $env:APPROVED_STARTER_PROMOTIONS
$approved=$policy.Selected;$baseline=$policy.Baseline
$tag=$approved.tag;$sourceRef='refs/tags/'+$tag
$title="Cafe Home Starter runtime $Version";$notes='GitHub-verified Cafe Home Starter runtime.'
$wanted=Get-CafeStarterApprovalFiles $approved
$names=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl')
$limits=@(8KB,16MB,4MB)
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop).Source
function Read-CafeApi([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'GitHub read failed.'}
    $json|ConvertFrom-Json -ErrorAction Stop
}
function Assert-Tag($Approval){
    $ref=Read-CafeApi "git/ref/tags/$($Approval.tag)"
    if($ref.ref -cne "refs/tags/$($Approval.tag)"){throw 'Wrong Starter tag.'}
    $object=$ref.object
    if($object.type -ceq 'tag'){
        $annotation=Read-CafeApi "git/tags/$($object.sha)"
        if($annotation.sha -cne $object.sha -or $annotation.tag -cne $Approval.tag){throw 'Wrong tag annotation.'}
        $object=$annotation.object
    }
    if($object.type -cne 'commit' -or $object.sha -cne $Approval.source){throw 'Starter tag moved from approved source.'}
}
$latest=Read-CafeApi 'releases/latest'
if($latest.tag_name -cnotmatch '\Acafelauncher-web-runner-v[0-9.]+\z'){throw 'Latest is not Web Runner.'}
function Assert-PublishPolicy{
    Assert-CafeCoreRecentImmutabilityRead $env:CAFE_REPO_IMMUTABILITY_CHECK_AT ([DateTimeOffset]::UtcNow)
    Assert-Tag $approved
    if($baseline){
        Assert-Tag $baseline
        $record=Read-CafeApi "releases/tags/$($baseline.tag)"
        Assert-CafeStarterPromotionAssets $record $baseline $false $null
    }
    $currentLatest=Read-CafeApi 'releases/latest'
    if($currentLatest.id -ne $latest.id -or $currentLatest.tag_name -cne $latest.tag_name){throw 'Web Runner Latest changed during promotion.'}
}
function Assert-DraftIdentity($Release,[long]$Id){
    if($Release.id -ne $Id -or $Id -lt 1 -or $Release.tag_name -cne $tag -or
       $Release.name -cne $title -or $Release.body -cne $notes -or
       $Release.target_commitish -cnotin @($approved.source,'main') -or
       $Release.draft -isnot [bool] -or -not $Release.draft -or
       $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       $Release.immutable -isnot [bool] -or $Release.immutable -or $Release.published_at){throw 'Unexpected Starter draft identity.'}
}
function Read-MatchingDraft{
    $json=& $gh api --hostname github.com --paginate --slurp "repos/$repo/releases?per_page=100"
    if($LASTEXITCODE -ne 0){throw 'GitHub release inventory read failed.'}
    $records=@(foreach($page in @($json|ConvertFrom-Json)){foreach($release in @($page)){$release}})
    $matches=@($records|Where-Object {$_.tag_name -ceq $tag -or $_.name -ceq $title})
    if($matches.Count -gt 1){throw 'Multiple Starter release candidates.'}
    if($matches.Count -eq 0){return $null}
    Assert-DraftIdentity $matches[0] $matches[0].id
    [long]$matches[0].id
}
function Read-ExactDraft([long]$Id){
    if((Read-MatchingDraft) -ne $Id){throw 'Starter draft selection changed.'}
    $r=Read-CafeApi "releases/$Id"
    Assert-DraftIdentity $r $Id
    $r
}
Assert-PublishPolicy
$run=Read-CafeApi "actions/runs/$($approved.runId)"
$artifact=Read-CafeApi "actions/artifacts/$($approved.artifactId)"
$jobs=@((Read-CafeApi "actions/runs/$($approved.runId)/jobs").jobs)
Assert-CafeStarterPromotionRun $approved $run $artifact $jobs
$listing=Read-CafeApi "actions/runs/$($approved.runId)/artifacts?name=cafe-github-starter-pilot-inputs"
if($listing.total_count -ne 1 -or @($listing.artifacts).Count -ne 1 -or $listing.artifacts[0].id -ne $approved.artifactId){throw 'Expected one retained exact Starter package.'}
$dir=Join-Path $env:RUNNER_TEMP ('CafeStarterPromotion-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
& $gh run download $approved.runId --repo $repo --name cafe-github-starter-pilot-inputs --dir $dir
if($LASTEXITCODE -ne 0 -or @([IO.Directory]::EnumerateFileSystemEntries($dir)).Count -ne $wanted.Count){throw 'Closed retained Starter artifact download failed.'}
$holds=[Collections.Generic.List[IO.FileStream]]::new();$files=@{}
try{
    for($i=0;$i -lt $names.Count;$i++){
        $name=$names[$i];$path=Join-Path $dir $name
        if(([IO.File]::GetAttributes($path)) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)){throw 'Invalid Starter asset.'}
        $stream=[IO.FileStream]::new($path,'Open','Read','Read');$holds.Add($stream)
        if($stream.Length -lt 1 -or $stream.Length -gt $limits[$i] -or (Get-FileHash -InputStream $stream).Hash.ToLowerInvariant() -cne $wanted[$name]){throw 'Starter byte digest mismatch.'}
        $files[$name]=@{Path=$path;Size=$stream.Length;Hash=$wanted[$name]}
    }
    $rt=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
    $coords=@($Version,$approved.source,$approved.manifestSha256,$approved.runtimeSha256,$approved.proofSha256) -join '|'
    $null=& $rt {
        param($m,$p,$proof,$v,$sha,$coords)
        $approval=ConvertFrom-CafeStarterPilotApproval $coords
        Assert-CafeStarterPilotBytes $approval $v $sha $m $p $proof
        Read-CafeGitHubStarterCandidateInventory $m $p $v
    } ([IO.File]::ReadAllBytes($files[$names[0]].Path)) ([IO.File]::ReadAllBytes($files[$names[1]].Path)) ([IO.File]::ReadAllBytes($files[$names[2]].Path)) $Version $approved.source $coords
    foreach($name in $names[0..1]){
        $subject=$files[$name].Path;$proof=$files[$names[2]].Path
        & $gh attestation verify $subject --bundle $proof --repo $repo --signer-workflow "$repo/.github/workflows/cafe-starter-github-release.yml" --signer-digest $approved.source --source-ref $sourceRef --source-digest $approved.source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
        if($LASTEXITCODE -ne 0){throw 'Starter attestation rejected.'}
    }
    Assert-PublishPolicy
    $id=Read-MatchingDraft
    if($null -eq $id){
        $create=@('api','--hostname','github.com','--method','POST',"repos/$repo/releases",'-f',"tag_name=$tag",'-f',"target_commitish=$($approved.source)",'-f',"name=$title",'-f',"body=$notes",'-F','draft=true','-F','prerelease=true','-f','make_latest=false')
        $result=& $gh @create
        if($LASTEXITCODE -ne 0){throw 'New Starter draft refused.'}
        $created=$result|ConvertFrom-Json
        $id=$created.id
        Assert-DraftIdentity $created $id
        $new=Read-ExactDraft $id
        if(@($new.assets).Count -ne 0){throw 'New draft already contains assets.'}
        $paths=@(foreach($name in $names){$files[$name].Path})
        & $gh release upload $tag @paths --repo $repo
        if($LASTEXITCODE -ne 0){throw 'Upload failed; do not replace partial draft.'}
    }else{Write-Host 'Resuming only a complete, exact previously uploaded Starter draft.'}
    Assert-CafeStarterPromotionAssets (Read-ExactDraft $id) $approved $true $files
    Assert-PublishPolicy
    Assert-CafeStarterPromotionAssets (Read-ExactDraft $id) $approved $true $files
    & $gh api --hostname github.com --method PATCH "repos/$repo/releases/$id" -F draft=false -F prerelease=true -f make_latest=false|Out-Null
    if($LASTEXITCODE -ne 0){throw 'Starter publication not confirmed.'}
    $public=Read-CafeApi "releases/$id"
    if($public.id -ne $id){throw 'Public release ID changed.'}
    Assert-CafeStarterPromotionAssets $public $approved $false $files
    $tagRecord=Read-CafeApi "releases/tags/$tag"
    if($tagRecord.id -ne $id){throw 'Public Starter tag refers to a different release.'}
    Assert-CafeStarterPromotionAssets $tagRecord $approved $false $files
    Assert-PublishPolicy
    Write-Host "Published immutable non-Latest Starter runtime $tag from exact retained bytes."
}finally{foreach($stream in $holds){$stream.Dispose()}}
