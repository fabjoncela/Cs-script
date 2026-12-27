#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ExactArtifactVersion)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne $repo -or
   $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-control-center-github-promote.yml@refs/heads/main" -or
   $env:GITHUB_SHA -cnotmatch '\A[a-f0-9]{40}\z' -or $env:CAFE_CENTER_PROMOTION_CONFIRMATION -cne 'PUBLISH-EXACT-INDEPENDENT-NO-ACTIVATION'){
    throw 'Independent promotion restricted to explicitly approved main workflow.'
}
if(-not $env:GH_TOKEN -or -not $env:CAFE_IMMUTABILITY_READ_TOKEN -or -not $env:APPROVED_CENTER_PROMOTIONS){throw 'Protected independent promotion environment is not configured.'}
Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterPromotionApproval.psm1') -Force -DisableNameChecking
$a=Get-CafeCenterPromotionApproval $ExactArtifactVersion $env:APPROVED_CENTER_PROMOTIONS
$tag=$a.tag;$source=$a.source
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
function Read-CenterApi([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE -ne 0){throw 'Independent GitHub API read failed.'}
    return $json | ConvertFrom-Json -ErrorAction Stop
}
function Assert-CenterPolicy {
    $saved=$env:GH_TOKEN
    try{
        $env:GH_TOKEN=$env:CAFE_IMMUTABILITY_READ_TOKEN
        $environment=Read-CenterApi 'environments/cafe-control-center-production'
        $branches=Read-CenterApi 'environments/cafe-control-center-production/deployment-branch-policies'
        $immutable=Read-CenterApi 'immutable-releases'
        Assert-CafeCenterPromotionEnvironment $environment $branches $immutable
    }finally{$env:GH_TOKEN=$saved}
    # This workflow is built against an existing lightweight tag; an
    # annotated/moved/nested tag or foreign commit is not accepted here.
    $ref=Read-CenterApi "git/ref/tags/$tag"
    if($ref.ref -cne "refs/tags/$tag" -or $ref.object.type -cne 'commit' -or $ref.object.sha -cne $source){throw 'Independent tag changed.'}
    foreach($commit in @($source,$a.acceptance.source)){
        $compare=Read-CenterApi "compare/$commit...$($env:GITHUB_SHA)"
        if($compare.status -cnotin @('ahead','identical') -or $compare.merge_base_commit.sha -cne $commit){throw 'Exact accepted source is not on reviewed main.'}
    }
}
function Get-CenterExactArchive($Coordinates,[string]$Destination){
    # Use native stdout bytes (PS5.1 pipeline decoding is unsafe for ZIP).
    if([IO.File]::Exists($Destination)){throw 'Archive destination already exists.'}
    $info=[Diagnostics.ProcessStartInfo]::new($gh,("api --hostname github.com repos/$repo/actions/artifacts/"+$Coordinates.artifactId+'/zip'))
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($info);$err=$p.StandardError.ReadToEndAsync();$out=$null
    try{
        $out=[IO.FileStream]::new($Destination,'CreateNew','Write','None')
        $buffer=[byte[]]::new(8192);$total=0
        while($true){
            $task=$p.StandardOutput.BaseStream.ReadAsync($buffer,0,$buffer.Length)
            if(-not $task.Wait(15000)){throw 'Archive download stalled.'}
            $n=$task.Result;if($n -eq 0){break}
            $total+=$n
            if($total -gt $Coordinates.artifactBytes){throw 'Archive exceeds exact approval length.'}
            $out.Write($buffer,0,$n)
        }
        $out.Flush($true);$out.Dispose();$out=$null
        if(-not $p.WaitForExit(15000) -or $p.ExitCode -ne 0 -or $total -ne $Coordinates.artifactBytes -or
           (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Coordinates.artifactSha256){throw 'Exact archive download not verified.'}
    }finally{
        if($out){$out.Dispose()}
        if(-not $p.HasExited){$p.Kill();$null=$p.WaitForExit(5000)}
        $p.Dispose()
    }
}
function Expand-CenterExactArchive([string]$Archive,[string]$Directory,[hashtable]$Limits){
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead($Archive)
    try{
        if($zip.Entries.Count -ne $Limits.Count){throw 'Unexpected retained ZIP entry count.'}
        $seen=@{}
        foreach($e in $zip.Entries){
            if($e.FullName -cnotin @($Limits.Keys) -or $seen.ContainsKey($e.FullName) -or $e.Length -lt 1 -or $e.Length -gt $Limits[$e.FullName]){throw 'Unexpected retained ZIP entry.'}
            $seen[$e.FullName]=$true
        }
        foreach($e in $zip.Entries){[IO.Compression.ZipFileExtensions]::ExtractToFile($e,(Join-Path $Directory $e.FullName),$false)}
    }finally{$zip.Dispose()}
}
function Assert-CenterInventory([long]$ExpectedId=0){
    # Authenticated pagination includes private drafts hidden by the by-tag read.
    # Partial/error/ambiguous rows fail closed; never adopt or repair a draft.
    $rows=@(& $gh api --hostname github.com --paginate "repos/$repo/releases" --jq '.[] | [.tag_name, (.id|tostring)] | @tsv')
    Assert-CafeCenterDestinationInventory $tag $LASTEXITCODE $rows $ExpectedId
}
function Assert-CenterReleaseAbsent{
    # Explicit 404 only. Never upload into an existing draft/release and
    # never repair/retry uncertain writes. POST duplicate is also rejected.
        $savedPreference=$ErrorActionPreference
    try{$ErrorActionPreference='Continue';$result=@(& $gh api --hostname github.com "repos/$repo/releases/tags/$tag" 2>&1);$exitCode=$LASTEXITCODE}
    finally{$ErrorActionPreference=$savedPreference}
    if($exitCode -eq 0 -or -not (($result|Out-String) -match 'HTTP 404')){throw 'Existing or uncertain independent release; no overwrite.'}
    Assert-CenterInventory
}
Assert-CenterPolicy
$run=Read-CenterApi "actions/runs/$($a.runId)";$artifact=Read-CenterApi "actions/artifacts/$($a.artifactId)"
$jobs=(Read-CenterApi "actions/runs/$($a.runId)/attempts/$($a.runAttempt)/jobs").jobs
$listed=Read-CenterApi "actions/runs/$($a.runId)/artifacts"
Assert-CafeCenterPromotionBuild $a $run $artifact $jobs $listed
$approval=$a.acceptance
$acceptedRun=Read-CenterApi "actions/runs/$($approval.runId)";$acceptedArtifact=Read-CenterApi "actions/artifacts/$($approval.artifactId)"
$acceptedJobs=(Read-CenterApi "actions/runs/$($approval.runId)/attempts/$($approval.runAttempt)/jobs").jobs
$acceptedList=Read-CenterApi "actions/runs/$($approval.runId)/artifacts"
$dir=Join-Path $env:RUNNER_TEMP ('CafeCenterPromotion-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
$payloadDir=Join-Path $dir 'payload';$acceptanceDir=Join-Path $dir 'acceptance'
$null=[IO.Directory]::CreateDirectory($payloadDir);$null=[IO.Directory]::CreateDirectory($acceptanceDir)
$zip=Join-Path $dir 'build.zip';$evidenceZip=Join-Path $dir 'evidence.zip'
Get-CenterExactArchive $a $zip
Get-CenterExactArchive $approval $evidenceZip
Expand-CenterExactArchive $zip $payloadDir @{'CafeControlCenter.ps1'=128KB;'control-center-proof.jsonl'=4MB}
Expand-CenterExactArchive $evidenceZip $acceptanceDir @{'acceptance.json'=64KB}
$acceptancePath=Join-Path $acceptanceDir 'acceptance.json'
if((Get-FileHash -LiteralPath $acceptancePath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $approval.receiptSha256){throw 'Separate acceptance receipt changed.'}
$receipt=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($acceptancePath))|ConvertFrom-Json -ErrorAction Stop
Assert-CafeCenterPromotionAcceptance $a $acceptedRun $acceptedArtifact $acceptedJobs $acceptedList $receipt
$held=[Collections.Generic.List[IO.FileStream]]::new();$files=@{};$names=@('CafeControlCenter.ps1','control-center-proof.jsonl')
try{
    foreach($name in $names){
        $path=Join-Path $payloadDir $name
        $f=[IO.FileStream]::new($path,'Open','Read','Read');$held.Add($f)
        $h=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($h.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
        $files[$name]=@{Path=$path;Stream=$f;Size=$f.Length;Hash=$digest}
    }
    Assert-CafeCenterPromotionFiles $a $files
    $args=@('attestation','verify',$files[$names[0]].Path,'--bundle',$files[$names[1]].Path,'--repo',$repo,
        '--signer-workflow',"$repo/.github/workflows/cafe-control-center-github-release-review.yml",'--signer-digest',$source,'--source-ref',"refs/tags/$tag",
        '--source-digest',$source,'--cert-oidc-issuer','https://token.actions.githubusercontent.com','--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
    & $gh @args
    if($LASTEXITCODE -ne 0){throw 'Independent companion attestation rejected.'}
    Assert-CenterPolicy
    Assert-CenterReleaseAbsent
    $latest=Get-CafeCenterLatestIdentity (Read-CenterApi 'releases/latest')
    function Assert-CenterLatest {if((Get-CafeCenterLatestIdentity (Read-CenterApi 'releases/latest')) -cne $latest){throw 'Public Latest changed; inspect before further promotion.'}}
    Import-Module (Join-Path $PSScriptRoot 'CafeCenterExactAssetUpload.psm1') -Force
    $observedIds=@{}
    function Assert-CenterDestination([long]$Id,[bool]$IsDraft,[string[]]$ExpectedNames,[switch]$ByTag){
        Assert-CenterInventory $Id
        $endpoint=if($ByTag){'releases/tags/'+$tag}else{'releases/'+$Id}
        $release=Read-CenterApi $endpoint
        Assert-CafeCenterPromotionRelease $a $release $files $IsDraft $Id $ExpectedNames
        foreach($asset in $release.assets){
            if($observedIds.ContainsKey($asset.name) -and $observedIds[$asset.name] -ne $asset.id){throw 'Exact Center asset ID changed; inspect before further promotion.'}
            $observedIds[$asset.name]=$asset.id
        }
    }
    Assert-CenterLatest
    Assert-CenterReleaseAbsent
    # All publication work below is separately protected and initially
    # disarmed in the workflow. No implicit tag creation or clobber.
    $created=& $gh api --hostname github.com --method POST "repos/$repo/releases" -f "tag_name=$tag" -f "target_commitish=$source" -f "name=Cafe Control Center $ExactArtifactVersion" -f 'body=GitHub-verified independent Cafe Control Center companion. Local activation requires separate verified enrollment.' -F 'draft=true' -F 'prerelease=true' -f 'make_latest=false'
    if($LASTEXITCODE -ne 0){throw 'No new independent release draft created.'}
    $draft=$created|ConvertFrom-Json -ErrorAction Stop
    if(($draft.id -isnot [int] -and $draft.id -isnot [long]) -or $draft.id -lt 1 -or $draft.tag_name -cne $tag -or $draft.draft -isnot [bool] -or -not $draft.draft -or @($draft.assets).Count){throw 'Unexpected independent draft.'}
    $uploaded=@()
    Assert-CenterDestination $draft.id $true $uploaded
    foreach($name in $names){
        Assert-CenterLatest
        Assert-CenterPolicy
        Assert-CenterDestination $draft.id $true $uploaded
        Invoke-CafeCenterExactAssetUpload $draft.id $name $files[$name] $env:GH_TOKEN
        $uploaded+=@($name)
        Assert-CenterDestination $draft.id $true $uploaded
    }
    Assert-CenterPolicy
    Assert-CenterLatest
    Assert-CenterDestination $draft.id $true $names
    $null=& $gh api --hostname github.com --method PATCH "repos/$repo/releases/$($draft.id)" -F 'draft=false' -F 'prerelease=true' -f 'make_latest=false'
    if($LASTEXITCODE -ne 0){throw 'Independent publication uncertain; inspect before any further action.'}
    Assert-CenterDestination $draft.id $false $names
    Assert-CenterDestination $draft.id $false $names -ByTag
    Assert-CenterPolicy
    Assert-CenterLatest
    "Published immutable independent companion: https://github.com/$repo/releases/tag/$tag (no local activation)"
}finally{foreach($f in $held){$f.Dispose()}}
