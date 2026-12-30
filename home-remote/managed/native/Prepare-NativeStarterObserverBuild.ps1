#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-starter-preservation-native-observer-build.yml@refs/heads/main' -or
   $env:CAFE_STARTER_OBSERVER_BUILD -cne 'BUILD-STARTER-PREFLIGHT-NO-PUBLISH' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or
   @(git status --porcelain).Count -or -not $env:GH_TOKEN){throw 'Exact reviewed hosted-main Starter observer build only.'}
$repo='fabjoncela/Cs-script';$root=Join-Path $env:RUNNER_TEMP 'CafeStarterObserverExactInputs'
if(Test-Path -LiteralPath $root){throw 'Exact input path already exists.'};[void][IO.Directory]::CreateDirectory($root)
$gh=(Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source
function Read-Api([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE){throw 'Exact hosted metadata unavailable.'};return ($json|ConvertFrom-Json)
}
function Exact-File([string]$Path,[long]$Length,[string]$Digest){
    if(-not [IO.File]::Exists($Path) -or (Get-Item -LiteralPath $Path).Length -ne $Length -or (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() -cne $Digest){throw 'Exact historical bytes differ.'}
}
# No retained evidence commit exists yet. Exact approved transport is opt-in,
# names only the original Starter archive, and never executes downloaded bytes.
function Read-RetainedStarterArchive([string]$Commit,[string]$Archive){
    if($Commit -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Exact reviewed retained archive commit required.'}
    $path='review-evidence/starter233/approved-baseline-2026.12.23.3.zip'
    $blob='b29f047732f7a83a08858ca3734d6d8af9416f0c'
    $length=112622;$digest='ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737'
    $item=Read-Api ('contents/'+$path+'?ref='+$Commit)
    if($item.type -cne 'file' -or $item.path -cne $path -or $item.sha -cne $blob -or $item.size -ne $length -or $item.encoding -cne 'base64' -or $item.content -isnot [string] -or $item.content.Length -gt 160000){throw 'Exact retained archive identity differs.'}
    $encoded=$item.content.Replace("`r",'').Replace("`n",'')
    $bytes=[Convert]::FromBase64String($encoded)
    if($bytes.Length -ne $length -or [Convert]::ToBase64String($bytes) -cne $encoded){throw 'Exact retained archive encoding differs.'}
    $header=[Text.Encoding]::ASCII.GetBytes("blob $length"+[char]0)
    $objectBytes=[byte[]]::new($header.Length+$bytes.Length)
    [Array]::Copy($header,0,$objectBytes,0,$header.Length);[Array]::Copy($bytes,0,$objectBytes,$header.Length,$bytes.Length)
    $actualBlob=[Convert]::ToHexString([Security.Cryptography.SHA1]::HashData($objectBytes)).ToLowerInvariant()
    $actualDigest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    if($actualBlob -cne $blob -or $actualDigest -cne $digest){throw 'Exact retained archive bytes differ.'}
    $stream=[IO.FileStream]::new($Archive,'CreateNew','Write','None')
    try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
}
# Historical recovery is a separate reviewed policy, never a fallback from the
# ordinary acquisition. A missing original provider artifact ID remains
# missing: cryptographic proof establishes original subjects, not upload ID.
function Assert-OriginalStarterArtifactIdUnavailable([int]$ExitCode,[object[]]$Raw){
    $status=@($Raw|ForEach-Object{([string]$_).Trim()}|Where-Object{$_ -cmatch '\AHTTP/\S+ [0-9]{3}(?: .*)?\z'})
    if($ExitCode -eq 0 -or $status.Count -ne 1 -or ([string]$Raw[0]).Trim() -cne $status[0] -or $status[0] -cnotmatch '\AHTTP/(?:1\.1|2(?:\.0)?) 404(?: Not Found)?\z'){throw 'Original artifact ID lookup is not authenticated unavailable evidence.'}
}
function Test-OriginalStarterArtifactIdUnavailable {
    # Same authenticated GH_TOKEN, fixed repository/ID, exact status; no
    # exception text, credentials, response bodies or headers leave this check.
    $PSNativeCommandUseErrorActionPreference=$false
    $raw=@(& $gh api --hostname github.com --include "repos/$repo/actions/artifacts/17648364868" 2>&1)
    Assert-OriginalStarterArtifactIdUnavailable $LASTEXITCODE $raw
}
function Read-ReviewedHistoricalStarterArchive($s,[string]$Commit){
    if($env:RETAINED_STARTER_RECOVERY -cne 'RECOVER-EXACT-UNPUBLISHED-STARTER233-NO-AUTHORITY' -or $Commit -cnotmatch '\A[a-f0-9]{40}\z' -or $s.Artifact -ne 17648364868 -or $s.Run -ne 51301180534 -or $s.Tag -cne 'cafe-github-starter-v2026.12.23.3' -or $s.Source -cne 'a01fc4b92ea37dda5bf5324fbcc933d8219d64e5' -or $s.Name -cne 'cafe-github-starter-pilot-inputs' -or $s.Directory -cne 'starter233' -or $s.Hash -cne 'ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737' -or $s.Length -ne 112622){throw 'Exact separately approved historical Starter recovery required.'}
    $run=Read-Api "actions/runs/$($s.Run)";$ref=Read-Api "git/ref/tags/$($s.Tag)"
    $listed=Read-Api "actions/runs/$($s.Run)/artifacts"
    if($run.id -ne $s.Run -or $run.run_attempt -ne 1 -or $run.head_branch -cne $s.Tag -or $run.head_sha -cne $s.Source -or
       $run.event -cne 'workflow_dispatch' -or $run.actor.login -cne 'fabjoncela' -or $run.triggering_actor.login -cne 'fabjoncela' -or $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or
       $run.path -cnotin @($s.Workflow,($s.Workflow+'@refs/tags/'+$s.Tag)) -or $run.repository.full_name -cne $repo -or $run.head_repository.full_name -cne $repo -or $run.repository.id -ne $run.head_repository.id -or
       $ref.ref -cne ('refs/tags/'+$s.Tag) -or $ref.object.type -cne 'commit' -or $ref.object.sha -cne $s.Source -or
       $listed.total_count -ne 0 -or @($listed.artifacts).Count -ne 0){throw 'Exact original run/tag or missing artifact inventory differs.'}
    Test-OriginalStarterArtifactIdUnavailable
    $jobs=Read-Api "actions/runs/$($s.Run)/jobs?per_page=100"
    if(@($jobs.jobs).Count -ne $s.Jobs.Count){throw 'Exact historical job inventory differs.'}
    $ids=@{fixtures=158476384916L;candidate=158476794171L;publish=158476797415L}
    foreach($name in $s.Jobs.Keys){$j=@($jobs.jobs|Where-Object name -ceq $name);if($j.Count -ne 1 -or $j[0].id -ne $ids[$name] -or $j[0].run_attempt -ne 1 -or $j[0].status -cne 'completed' -or $j[0].conclusion -cne $s.Jobs[$name]){throw 'Exact historical build-only job evidence differs.'}}
    $archive=Join-Path $root 'starter233.zip'
    Read-RetainedStarterArchive $Commit $archive
    Exact-File $archive $s.Length $s.Hash
    $out=Join-Path $root $s.Directory;[void][IO.Directory]::CreateDirectory($out)
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try{
        if($z.Entries.Count -ne $s.Entries.Count){throw 'Unexpected historical archive inventory.'}
        foreach($name in $s.Entries.Keys){$e=@($z.Entries|Where-Object FullName -ceq $name);$pin=$s.Entries[$name];if($e.Count -ne 1 -or $e[0].Length -ne $pin[0]){throw 'Unexpected historical archive leaf.'};$path=Join-Path $out $name;[IO.Compression.ZipFileExtensions]::ExtractToFile($e[0],$path,$false);Exact-File $path $pin[0] $pin[1]}
    }finally{$z.Dispose()}
    'Historical Starter evidence input acquired: ArtifactIdLookupUnavailable; original subject provenance verification pending.'
}
function Read-ExactArchivedBuild($s){
    $run=Read-Api "actions/runs/$($s.Run)";$a=Read-Api "actions/artifacts/$($s.Artifact)";$ref=Read-Api "git/ref/tags/$($s.Tag)"
    $listed=Read-Api "actions/runs/$($s.Run)/artifacts";$match=@($listed.artifacts|Where-Object name -ceq $s.Name)
    if($run.id -ne $s.Run -or $run.run_attempt -ne 1 -or $run.head_branch -cne $s.Tag -or $run.head_sha -cne $s.Source -or
       $run.event -cne 'workflow_dispatch' -or $run.actor.login -cne 'fabjoncela' -or $run.triggering_actor.login -cne 'fabjoncela' -or $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or
       $run.path -cnotin @($s.Workflow,($s.Workflow+'@refs/tags/'+$s.Tag)) -or $run.repository.full_name -cne $repo -or $run.head_repository.full_name -cne $repo -or
       $ref.ref -cne ('refs/tags/'+$s.Tag) -or $ref.object.type -cne 'commit' -or $ref.object.sha -cne $s.Source -or
       $a.id -ne $s.Artifact -or $a.name -cne $s.Name -or $a.expired -isnot [bool] -or $a.expired -or $a.size_in_bytes -ne $s.Length -or $a.digest -cne ('sha256:'+$s.Hash) -or
       $a.workflow_run.id -ne $s.Run -or $a.workflow_run.head_sha -cne $s.Source -or $a.workflow_run.head_branch -cne $s.Tag -or
       $a.workflow_run.repository_id -ne $run.repository.id -or $a.workflow_run.head_repository_id -ne $run.head_repository.id -or $match.Count -ne 1 -or $match[0].id -ne $s.Artifact){throw 'Exact historical build/tag/artifact metadata mismatch.'}
    $jobs=Read-Api "actions/runs/$($s.Run)/jobs?per_page=100"
    if(@($jobs.jobs).Count -ne $s.Jobs.Count){throw 'Exact historical job inventory differs.'}
    foreach($name in $s.Jobs.Keys){$j=@($jobs.jobs|Where-Object name -ceq $name);if($j.Count -ne 1 -or $j[0].run_attempt -ne 1 -or $j[0].conclusion -cne $s.Jobs[$name]){throw 'Exact historical build-only job evidence differs.'}}
    $archive=Join-Path $root ($s.Directory+'.zip')
    & $gh api --hostname github.com "repos/$repo/actions/artifacts/$($s.Artifact)/zip" > $archive
    if($LASTEXITCODE){throw 'Historical archive unavailable.'};Exact-File $archive $s.Length $s.Hash
    $out=Join-Path $root $s.Directory;[void][IO.Directory]::CreateDirectory($out)
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try{
        if($z.Entries.Count -ne $s.Entries.Count){throw 'Unexpected historical archive inventory.'}
        foreach($name in $s.Entries.Keys){$e=@($z.Entries|Where-Object FullName -ceq $name);$pin=$s.Entries[$name];if($e.Count -ne 1 -or $e[0].Length -ne $pin[0]){throw 'Unexpected historical archive leaf.'};$path=Join-Path $out $name;[IO.Compression.ZipFileExtensions]::ExtractToFile($e[0],$path,$false);Exact-File $path $pin[0] $pin[1]}
    }finally{$z.Dispose()}
}
$controller=@{Directory='controller266';Run=51978252869;Artifact=17924325385;Tag='cafe-github-home-v2026.12.26.6';Source='555e0cb0227683f16892f19279eb5c94f964e2f0';Workflow='.github/workflows/cafe-managed-github-release.yml';Name='cafe-github-home-controller-not-activated';Length=228022;Hash='f51b3e58d755fd68a4bb45d61900f368bfb8fb765dc2afef2ec270661ccf0951';Jobs=@{fixtures='success';candidate='success';'publish-home'='skipped';'continue-routine'='skipped'};Entries=@{'CafeManagedUpdateHost.exe'=@(1005568,'93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894');'controller-proof.jsonl'=@(11683,'2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1')}}
$starter=@{Directory='starter233';Run=51301180534;Artifact=17648364868;Tag='cafe-github-starter-v2026.12.23.3';Source='a01fc4b92ea37dda5bf5324fbcc933d8219d64e5';Workflow='.github/workflows/cafe-starter-github-release.yml';Name='cafe-github-starter-pilot-inputs';Length=112622;Hash='ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737';Jobs=@{fixtures='success';candidate='success';publish='skipped'};Entries=@{'cafe-starter-runtime.manifest.json'=@(350,'bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20');'cafe-starter-runtime.zip'=@(104672,'f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b');'runtime-proof.jsonl'=@(11899,'0c9f38cb10f9390a211c25b3275116f501063039cf777e3c29e836011ea07d8e')}}
Read-ExactArchivedBuild $controller
if($env:RETAINED_STARTER_RECOVERY -or $env:RETAINED_STARTER_ARCHIVE_COMMIT){
    Read-ReviewedHistoricalStarterArchive $starter $env:RETAINED_STARTER_ARCHIVE_COMMIT
}else{
    Read-ExactArchivedBuild $starter
}
# Previously and currently admitted immutable Home releases.
$homeSpecs=@(
    @{Version='2026.12.29.3';Source='9449bd0b6ad65732d6f50f78c50e031477f6afef';Id=502612996;Directory='home293';Pins=[ordered]@{'cafe-home-runtime.manifest.json'=@(382,'f5ac5d60de50880be3385a48924ff997e788846d6e961d8bcdf745309850206a');'cafe-home-runtime.zip'=@(327448,'33791d00ccf3fc8bf300faad232ccedb6bf4327d91cef08393881787e2eda032');'runtime-proof.jsonl'=@(11757,'eca811c325b31cc896c29b84101d31100d277949b6814f5fccdb61d57425af17')}}
    @{Version='2026.12.29.4';Source='44864d4b460ce5b573ac320661ef494c49543733';Id=503037799;Directory='home294';Pins=[ordered]@{'cafe-home-runtime.manifest.json'=@(382,'afd8b9f957c0a889715524271599a18bf29447ced7684fbf459ddad3620d4044');'cafe-home-runtime.zip'=@(335532,'a3d0edf45db162acc3bf531687ef009f29e35e35e27f8585514a53ddbd8727ec');'runtime-proof.jsonl'=@(11902,'aad26f48561c6b6f3992e939504729d70d0cc52d05f4f3a783b2b36d8d01f569')}}
)
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
function Download-Exact([string]$Url,[string]$Path,$Pin){
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $Pin[0] --output $Path $Url
    if($LASTEXITCODE){throw 'Exact public input unavailable.'};Exact-File $Path $Pin[0] $Pin[1]
}
foreach($spec in $homeSpecs){
    $tag='cafe-github-home-v'+$spec.Version;$source=$spec.Source;$pins=$spec.Pins
    $release=Read-Api "releases/tags/$tag";$ref=Read-Api "git/ref/tags/$tag"
    if($release.id -ne $spec.Id -or $release.tag_name -cne $tag -or $release.immutable -isnot [bool] -or -not $release.immutable -or $release.draft -isnot [bool] -or $release.draft -or $release.prerelease -isnot [bool] -or -not $release.prerelease -or -not $release.published_at -or @($release.assets).Count -ne 3 -or $ref.ref -cne ('refs/tags/'+$tag) -or $ref.object.type -cne 'commit' -or $ref.object.sha -cne $source){throw 'Exact reviewed immutable Home release required.'}
    $homeRuntimeDir=Join-Path $root $spec.Directory;[void][IO.Directory]::CreateDirectory($homeRuntimeDir)
    foreach($name in $pins.Keys){$asset=@($release.assets|Where-Object name -ceq $name);$pin=$pins[$name];$url="https://github.com/$repo/releases/download/$tag/$name";if($asset.Count -ne 1 -or $asset[0].state -cne 'uploaded' -or $asset[0].size -ne $pin[0] -or $asset[0].digest -cne ('sha256:'+$pin[1]) -or $asset[0].browser_download_url -cne $url){throw 'Reviewed immutable Home asset differs.'};Download-Exact $url (Join-Path $homeRuntimeDir $name) $pin}
}
$trust=Join-Path $root 'trust';[void][IO.Directory]::CreateDirectory($trust)
$known=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
foreach($name in $known.Keys){Download-Exact "https://github.com/$repo/releases/download/cafe-managed-setup-v2026.12.19.15/$name" (Join-Path $trust $name) $known[$name]}
$sig=Get-AuthenticodeSignature -LiteralPath (Join-Path $trust 'gh.exe')
if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier Windows signature rejected.'}
'PASS: exact retained historical Controller and Starter archives, separately immutable Home29.3 and Home29.4 and public pinned verifier/root; no publication or activation.'
