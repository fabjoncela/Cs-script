#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version,[ValidateSet('Runtime','Setup')][string]$Package='Runtime',[string]$RoutinePilotRunId='',[switch]$VerifyOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne $repo -or
   $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-core-github-promote.yml@refs/heads/main"){
    throw 'The exact Core source and files must match protected standard-user pilot approval on the main promotion workflow.'
}
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
$paired=$env:REQUESTED_CORE_PACKAGE -cin @('Both','RoutineBoth')
if($env:REQUESTED_CORE_PACKAGE -ceq 'RoutineBoth' -and
   ($RoutinePilotRunId -or $env:CAFE_ROUTINE_RELEASES_ENABLED -cne 'true' -or $env:CAFE_CORE_ROUTINE_BOTH_ENABLED -cne 'true' -or
    $env:CAFE_CORE_PAIRED_PROMOTION_ENABLED -cne 'true' -or ($env:CAFE_CORE_ROUTINE_PROMOTION_ENABLED -cnotin @($null,'','false')) -or
    $env:GITHUB_ACTOR -cne 'github-actions[bot]' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'github-actions[bot]' -or
    $env:GITHUB_RUN_ATTEMPT -cne '1')){
    throw 'Distinct protected routine pair lane required.'
}
$receipt=$env:APPROVED_CORE_PROMOTIONS
if($RoutinePilotRunId){
    if($RoutinePilotRunId -cnotmatch '\A[1-9][0-9]{0,18}\z'){throw 'Invalid routine Core pilot run ID.'}
    Import-Module (Join-Path $PSScriptRoot 'CafeCoreRoutinePilotApproval.psm1') -Force -DisableNameChecking
    $receipt=Get-CafeCoreRoutinePilotReceipt $Version ([long]$RoutinePilotRunId) $env:GITHUB_SHA
}
$approved=Get-CafeCorePromotionApproval $Version $receipt $Package
$setup=$Package -ceq 'Setup'
if($paired){Import-Module (Join-Path $PSScriptRoot 'CafeCoreExactAssetUpload.psm1') -Force -DisableNameChecking}
$sourceRef="refs/tags/$($approved.tag)"
$tag=if($setup){"cafe-github-core-setup-v$Version"}else{$approved.tag}
if(-not $env:GH_TOKEN){throw 'A Core release credential is required.'}
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop).Source
Import-Module (Join-Path $PSScriptRoot 'CafePromotionParallelReads.psm1') -Force -DisableNameChecking
$names=if($setup){@('cafe-core-setup.zip','core-setup-proof.jsonl')}else{@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl')}
$limits=if($setup){@(2MB,4MB)}else{@(8KB,16MB,4MB)}
$held=[Collections.Generic.List[IO.FileStream]]::new()
$files=@{}
function Read-CafeApi([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'GitHub release, artifact or repository policy read failed.'}
    $json | ConvertFrom-Json -ErrorAction Stop
}
function Assert-CafeAssets($Release,[bool]$Draft,[string[]]$ExpectedNames=$names){
    if($Release.tag_name -cne $tag -or $Release.draft -isnot [bool] -or $Release.draft -ne $Draft -or
       $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       (-not $Draft -and ($Release.immutable -isnot [bool] -or -not $Release.immutable -or -not $Release.published_at)) -or
       @($Release.assets).Count -ne $ExpectedNames.Count){throw 'Release state or asset count did not match.'}
    $seen=@{}
    foreach($asset in $Release.assets){
        if($asset.name -cnotin $ExpectedNames -or $seen.ContainsKey($asset.name)){throw 'Unexpected or duplicate Core asset.'}
        $expected=$files[$asset.name]
        if($asset.state -cne 'uploaded' -or $asset.size -ne $expected.Size -or $asset.digest -cne ('sha256:'+$expected.Hash)){
            throw 'Uploaded asset differs from the verified candidate.'
        }
        $seen[$asset.name]=$true
    }
}
function Assert-CafeTag([string]$ExpectedTag) {
    $ref=Read-CafeApi "git/ref/tags/$ExpectedTag"
    if($ref.ref -cne "refs/tags/$ExpectedTag"){throw 'Unexpected Core release tag.'}
    $target=$ref.object
    if($target.type -ceq 'tag' -and $target.sha -cmatch '\A[a-f0-9]{40}\z'){
        $annotation=Read-CafeApi "git/tags/$($target.sha)"
        if($annotation.sha -cne $target.sha -or $annotation.tag -cne $ExpectedTag){throw 'Unexpected Core tag annotation.'}
        $target=$annotation.object
    }
    if($target.type -cne 'commit' -or $target.sha -cne $approved.source){throw 'Core tag does not point to the approved source.'}
}
function Read-CafeDestinationInventory {
    # Authenticated paginated inventory includes drafts even if the tag
    # endpoint excludes them. A partial/ambiguous read cannot grant writes.
    $rows=@(& $gh api --hostname github.com --paginate "repos/$repo/releases" --jq '.[] | [.tag_name, (.id|tostring)] | @tsv')
    return [pscustomobject]@{ExitCode=$LASTEXITCODE;Rows=$rows}
}
function Assert-CafeDestinationInventory([long]$ExpectedId=0){
    $read=Read-CafeDestinationInventory
    Assert-CafeCoreReleaseInventory $tag $read.ExitCode $read.Rows $ExpectedId
}
function Assert-CafeDestinationAbsent {
    $destination=& {
        $ErrorActionPreference='Continue'
        $reply=@(& $gh api --hostname github.com --include "repos/$repo/releases/tags/$tag" 2>&1)
        Get-CafeCoreSetupDestinationProbe $LASTEXITCODE $reply
    }
    if($destination -cne 'Missing'){throw 'A Core release destination already exists; inspect before promotion.'}
    Assert-CafeDestinationInventory
}
function Assert-CafePristineCreatedDraftById([long]$Id){
    $r=Read-CafeApi "releases/$Id"
    if(($r.id -isnot [int] -and $r.id -isnot [long]) -or $r.id -ne $Id -or
       $r.tag_name -isnot [string] -or $r.tag_name -cne $tag -or
       $r.target_commitish -isnot [string] -or $r.target_commitish -cne $approved.source -or
       $r.draft -isnot [bool] -or -not $r.draft -or $r.prerelease -isnot [bool] -or -not $r.prerelease -or
       $r.immutable -isnot [bool] -or $r.immutable -or $null -ne $r.published_at -or $r.assets -isnot [array] -or @($r.assets).Count){
        throw 'Exact newly created Core draft is not pristine.'
    }
}
function Assert-CafeCreatedDraft([long]$Id,[bool]$Empty,[string[]]$ExpectedNames=$names,[switch]$InitialInventoryWait){
    if($InitialInventoryWait){
        if(-not $Empty){throw 'Initial inventory wait requires a pristine own Core draft.'}
        Wait-CafeCoreCreatedDraftInventory $tag $Id {Read-CafeDestinationInventory} {param($exactId) Assert-CafePristineCreatedDraftById $exactId}
    }else{Assert-CafeDestinationInventory $Id}
    $draftById=Read-CafeApi "releases/$Id"
    if($draftById.id -ne $Id -or $draftById.tag_name -cne $tag -or
       $draftById.draft -isnot [bool] -or -not $draftById.draft -or
       $draftById.prerelease -isnot [bool] -or -not $draftById.prerelease){throw 'Exact created Core draft changed.'}
    if($Empty -and @($draftById.assets).Count){throw 'New Core draft is no longer empty.'}
    if(-not $Empty){Assert-CafeAssets $draftById $true $ExpectedNames}
    # gh release upload resolves by tag. Independently resolve it with the
    # same CLI immediately before use and require the exact newly created ID.
    $view=& $gh release view $tag --repo "github.com/$repo" --json databaseId,isDraft,isPrerelease,tagName
    if($LASTEXITCODE -ne 0){throw 'Core draft tag resolution is uncertain.'}
    $resolved=$view|ConvertFrom-Json -ErrorAction Stop
    if($resolved.databaseId -ne $Id -or $resolved.tagName -cne $tag -or
       $resolved.isDraft -isnot [bool] -or -not $resolved.isDraft -or
       $resolved.isPrerelease -isnot [bool] -or -not $resolved.isPrerelease){throw 'Core draft tag does not resolve to the exact created release.'}
}
function Read-CafeLatestIdentity {
    $r=Read-CafeApi 'releases/latest'
    if(($r.id -isnot [int] -and $r.id -isnot [long]) -or $r.id -lt 1 -or
       $r.tag_name -isnot [string] -or -not $r.tag_name -or $r.draft -isnot [bool] -or $r.draft -or
       $r.prerelease -isnot [bool] -or $r.prerelease -or $r.immutable -isnot [bool] -or -not $r.immutable -or
       -not $r.published_at -or @($r.assets).Count -lt 1){throw 'Latest immutable release identity is uncertain.'}
    $seen=@{}; $ids=@{}
    $rows=@(foreach($a in ($r.assets | Sort-Object -Property name)){
        if(($a.id -isnot [int] -and $a.id -isnot [long]) -or $a.id -lt 1 -or
           ($a.size -isnot [int] -and $a.size -isnot [long]) -or $a.size -lt 1 -or
           $a.name -isnot [string] -or -not $a.name -or $a.digest -cnotmatch '\Asha256:[a-f0-9]{64}\z' -or
           $a.state -cne 'uploaded' -or $seen.ContainsKey($a.name) -or $ids.ContainsKey($a.id)){
            throw 'Latest immutable asset identity is uncertain.'
        }
        $seen[$a.name]=$true;$ids[$a.id]=$true
        [ordered]@{id=$a.id;name=$a.name;size=$a.size;digest=$a.digest}
    })
    $canonical=[ordered]@{id=$r.id;tag=$r.tag_name;immutable=$true;assets=$rows}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $canonical -Depth 5 -Compress)))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Assert-CafePairLatest {
    if(-not $paired){return}
    $baseline=$env:CAFE_CORE_PAIRED_LATEST
    if($baseline -cnotmatch '\A[a-f0-9]{64}\z' -or (Read-CafeLatestIdentity) -cne $baseline){
        throw 'Latest immutable release changed; inspect pair before proceeding.'
    }
}
function Send-CafeExactDraftAsset([long]$Id,[string]$Name){
    if($Id -lt 1 -or $Name -cnotin $names){throw 'Invalid exact Core upload destination.'}
    # The original verified read handle stays held through the complete pair publication.
    Invoke-CafeCoreExactAssetUpload $Id $Name $files[$Name] $env:GH_TOKEN
}
function Assert-CafePublishPolicy {
    Assert-CafeCoreRecentImmutabilityRead $env:CAFE_REPO_IMMUTABILITY_CHECK_AT ([DateTimeOffset]::UtcNow)
    Assert-CafeTag $approved.tag
    if($setup -and -not $VerifyOnly) {
        $runtime=Read-CafeApi "releases/tags/$($approved.tag)"
        if($runtime.tag_name -cne $approved.tag -or $runtime.draft -isnot [bool] -or $runtime.draft -or
           $runtime.immutable -isnot [bool] -or -not $runtime.immutable -or -not $runtime.published_at){
            throw 'The matching immutable Core runtime must be public before publishing its setup.'
        }
        $wanted=@{'cafe-core-runtime.manifest.json'=$approved.manifestSha256;'cafe-core-runtime.zip'=$approved.runtimeSha256;'runtime-proof.jsonl'=$approved.proofSha256}
        $used=@{}
        if(@($runtime.assets).Count -ne $wanted.Count){throw 'Matching runtime asset inventory differs.'}
        foreach($asset in $runtime.assets){
            if($asset.name -cnotin @($wanted.Keys) -or $used.ContainsKey($asset.name) -or
               $asset.state -cne 'uploaded' -or $asset.digest -cne ('sha256:'+$wanted[$asset.name])){throw 'Matching runtime is not the approved Core pilot release.'}
            $used[$asset.name]=$true
        }
    }
}
try{
    if($paired){
        # One immutable baseline shared by both preflights and both actual writes.
        if($Package -ceq 'Runtime' -and $VerifyOnly){
            if($env:CAFE_CORE_PAIRED_LATEST){throw 'Unexpected inherited pair Latest baseline.'}
            $env:CAFE_CORE_PAIRED_LATEST=Read-CafeLatestIdentity
        }
        Assert-CafePairLatest
    }
    Assert-CafePublishPolicy
    $metadata=Invoke-CafePromotionReadBatch $gh ([ordered]@{
        Run=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approved.runId)")
        Artifact=@('api','--hostname','github.com',"repos/$repo/actions/artifacts/$($approved.SelectedArtifactId)")
        Jobs=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approved.runId)/jobs")
        Listed=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approved.runId)/artifacts?name=$($approved.SelectedArtifactName)")
    })
    $run=$metadata.Run | ConvertFrom-Json -ErrorAction Stop
    $artifact=$metadata.Artifact | ConvertFrom-Json -ErrorAction Stop
    $jobs=($metadata.Jobs | ConvertFrom-Json -ErrorAction Stop).jobs
    Assert-CafeCorePromotionRun $approved $run $artifact $jobs
    $listed=$metadata.Listed | ConvertFrom-Json -ErrorAction Stop
    if($listed.total_count -ne 1 -or @($listed.artifacts).Count -ne 1 -or $listed.artifacts[0].id -ne $approved.SelectedArtifactId){
        throw 'The approved artifact must be the single named package in the original run.'
    }
    $directory=Join-Path $env:RUNNER_TEMP ("CafeCorePromotion-"+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($directory)
    & $gh run download $approved.runId --repo "github.com/$repo" --name $approved.SelectedArtifactName --dir $directory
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
        $files[$name]=@{Path=$path;Size=$stream.Length;Hash=$digest;Stream=$stream}
    }
    Assert-CafeCorePromotionFileHashes $approved $files
    if(-not $setup){
        $manifest=Get-Content -LiteralPath $files[$names[0]].Path -Raw | ConvertFrom-Json -ErrorAction Stop
        if($manifest.schema -ne 2 -or $manifest.distribution -cne 'InternetCafe' -or
           @($manifest.files).Count -ne 1 -or $manifest.files[0].name -cne 'cafe.bat' -or
           $manifest.version -cne $version -or $manifest.packageSha256 -cne $files[$names[1]].Hash -or
           $manifest.packageBytes -ne $files[$names[1]].Size){throw 'Core manifest does not describe the approved runtime.'}
    }
    $subjects=if($setup){@($names[0])}else{@($names[0],$names[1])}
    $proofName=if($setup){$names[1]}else{$names[2]}
    # Hosted diagnostics reproduced a real nonzero native ZIP verification
    # exit during parallel attestation. Keep metadata parallel, but use the
    # proven direct serial proof route; no policy or held-file change.
    foreach($name in $subjects){
        $proof=@('attestation','verify',$files[$name].Path,'--bundle',$files[$proofName].Path,'--repo',$repo,
            '--signer-workflow',"$repo/.github/workflows/cafe-managed-github-release.yml",'--signer-digest',$approved.source,
            '--source-ref',$sourceRef,'--source-digest',$approved.source,'--cert-oidc-issuer','https://token.actions.githubusercontent.com',
            '--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
        Write-Host ('Core read: exact attestation '+$name)
        & $gh @proof
        if($LASTEXITCODE -ne 0){throw 'Core attestation rejected.'}
    }
    Assert-CafePublishPolicy
    Assert-CafeDestinationAbsent
    if($VerifyOnly){
        # Verify both archives before the first release is created. No writes
        # are permitted on this path, including tag creation. The real Setup
        # publication rechecks the exact immutable runtime before any writes.
        if($setup){
            $tagState=& {
                $ErrorActionPreference='Continue'
                $reply=@(& $gh api --hostname github.com --include "repos/$repo/git/ref/tags/$tag" 2>&1)
                Get-CafeCoreSetupDestinationProbe $LASTEXITCODE $reply
            }
            if($tagState -ceq 'Present'){Assert-CafeTag $tag}
        }
        "Verified exact Core $Package candidate without publishing."
        return
    }
    if($setup){
        # No replacement or shared tag namespace. Create this exact setup tag
        # if absent; a prior tag is accepted only if it already matches.
        $probe=& {
            # Windows PowerShell 5.1 can treat native stderr as a terminating
            # error, even with redirection. Only this read collects stderr;
            # its exit code and structured HTTP status are checked outside.
            $ErrorActionPreference='Continue'
            $reply=@(& $gh api --hostname github.com --include "repos/$repo/git/ref/tags/$tag" 2>&1)
            Get-CafeCoreSetupDestinationProbe $LASTEXITCODE $reply
        }
        if($probe -ceq 'Missing'){
            Assert-CafeDestinationAbsent
            $null=& $gh api --hostname github.com --method POST "repos/$repo/git/refs" -f "ref=refs/tags/$tag" -f "sha=$($approved.source)"
            if($LASTEXITCODE -ne 0){throw 'Could not validate or create the exact Core setup tag.'}
        }
        Assert-CafeTag $tag
    }
    $kind=if($setup){'setup'}else{'runtime'}
    $create=@('api','--hostname','github.com','--method','POST',"repos/$repo/releases",'-f',"tag_name=$tag",
      '-f',"target_commitish=$($approved.source)",'-f',"name=Cafe Internet Cafe core $kind $version",'-f',"body=GitHub-verified Cafe Internet Cafe core $kind. First enrollment guide: https://github.com/fabjoncela/Cs-script/blob/main/launcher/managed/CORE-FIRST-ENROLLMENT.md",
      '-F','draft=true','-F','prerelease=true','-f','make_latest=false')
    Assert-CafePublishPolicy
    Assert-CafeDestinationAbsent
    Assert-CafeTag $tag
    Assert-CafePairLatest
    $created=& $gh @create
    if($LASTEXITCODE -ne 0){throw 'No new Core draft created; existing releases are never replaced.'}
    $draft=$created|ConvertFrom-Json -ErrorAction Stop
    if(($draft.id -isnot [int] -and $draft.id -isnot [long]) -or $draft.id -lt 1 -or $draft.tag_name -cne $tag -or
       $draft.draft -isnot [bool] -or -not $draft.draft -or @($draft.assets).Count){throw 'Unexpected Core draft.'}
    $paths=@(foreach($name in $names){$files[$name].Path})
    Assert-CafePublishPolicy
    Assert-CafeTag $tag
    Assert-CafeCreatedDraft $draft.id $true -InitialInventoryWait
    if($paired){
        $uploaded=@()
        foreach($name in $names){
            Assert-CafePublishPolicy
            Assert-CafeTag $tag
            Assert-CafeCreatedDraft $draft.id ($uploaded.Count -eq 0) $uploaded
            Send-CafeExactDraftAsset $draft.id $name
            $uploaded+= $name
            Assert-CafeCreatedDraft $draft.id $false $uploaded
        }
    }else{
        & $gh release upload $tag @paths --repo "github.com/$repo"
        if($LASTEXITCODE -ne 0){throw 'Core upload failed; release remains a draft.'}
    }
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $true
    Assert-CafePublishPolicy
    Assert-CafeTag $tag
    Assert-CafePairLatest
    Assert-CafeCreatedDraft $draft.id $false
    $null=& $gh api --hostname github.com --method PATCH "repos/$repo/releases/$($draft.id)" -F 'draft=false' -F 'prerelease=true' -f 'make_latest=false'
    if($LASTEXITCODE -ne 0){throw 'Core publication not confirmed; inspect GitHub before retrying.'}
    Assert-CafeTag $tag
    Assert-CafePairLatest
    Assert-CafeAssets (Read-CafeApi "releases/$($draft.id)") $false
    Assert-CafePairLatest
    "Published immutable Core release: https://github.com/$repo/releases/tag/$tag"
}finally{foreach($stream in $held){$stream.Dispose()}}
