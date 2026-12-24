#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='fabjoncela/Cs-script'
$tag='cafe-github-core-enrollment-v2026.12.24.2'
$ref='refs/tags/'+$tag
$workflow='.github/workflows/cafe-core-enrollment-companion.yml'
$name='cafe-core-enrollment-companion-tested'
$title='Regular Managed Cafe setup companion 2026.12.24.2'
$notes='Independently approved regular Cafe enrollment companion. Verify the exact artifact and its GitHub proof through the separately trusted owner channel before running. No Home Agent or background task. Web Runner unchanged.'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
 $env:GITHUB_REPOSITORY -cne $repo -or $env:GITHUB_REF -cne 'refs/heads/main' -or
 $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-core-enrollment-promote.yml@refs/heads/main" -or -not $env:GH_TOKEN){throw 'Only protected main promotion.'}
$approval=$env:APPROVED_CORE_ENROLLMENT | ConvertFrom-Json
$keys=@('source','runId','artifactId','artifactSha256','subjectSha256','proofSha256')
if(@($approval.PSObject.Properties.Name).Count -ne $keys.Count){throw 'Unexpected approval shape.'}
foreach($k in $keys){if($k -cnotin @($approval.PSObject.Properties.Name)){throw 'Incomplete approval.'}}
if($approval.source -cnotmatch '\A[a-f0-9]{40}\z' -or $approval.runId -isnot [long] -and $approval.runId -isnot [int] -or
 $approval.artifactId -isnot [long] -and $approval.artifactId -isnot [int] -or $approval.runId -le 0 -or $approval.artifactId -le 0){throw 'Invalid approved source or identity.'}
foreach($leaf in @('artifactSha256','subjectSha256','proofSha256')){if($approval.$leaf -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid approved digest.'}}
$gh=(Get-Command gh.exe -CommandType Application).Source
Import-Module (Join-Path $PSScriptRoot 'CafeCoreEnrollmentPromotion.psm1') -Force -DisableNameChecking
function Read-Api([string]$Endpoint){
 $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
 if($LASTEXITCODE -ne 0){throw 'GitHub read failed.'}
 $json|ConvertFrom-Json
}
function Read-MatchingDraft{
 # Drafts may be absent from releases/tags even when the eventual tag
 # exists. Read the complete authenticated inventory, then use only the
 # exact selected release ID for state checks and publication.
 $json=& $gh api --hostname github.com --paginate --slurp "repos/$repo/releases?per_page=100"
 if($LASTEXITCODE -ne 0){throw 'GitHub release inventory read failed.'}
 $records=@(foreach($page in @($json|ConvertFrom-Json)){foreach($release in @($page)){$release}})
 Select-CafeCoreEnrollmentDraft $records $tag $title $notes $approval.source
}
function Read-ExactDraft([long]$Id){
 if((Read-MatchingDraft) -ne $Id){throw 'Draft selection changed.'}
 $release=Read-Api "releases/$Id"
 if($release.id -ne $Id){throw 'Release ID changed.'}
 Assert-CafeCoreEnrollmentReleaseIdentity $release $tag $title $notes $approval.source $true
 $release
}
function Assert-Policy{
 $at=[DateTimeOffset]::Parse($env:CAFE_REPO_IMMUTABILITY_CHECK_AT,[Globalization.CultureInfo]::InvariantCulture)
 $age=([DateTimeOffset]::UtcNow-$at).TotalSeconds
 if($age -lt 0 -or $age -gt 600){throw 'Immutable release check expired.'}
 $target=Read-Api "git/ref/tags/$tag"
 if($target.ref -cne $ref){throw 'Tag changed.'}
 $object=$target.object
 if($object.type -ceq 'tag'){$annotation=Read-Api "git/tags/$($object.sha)";if($annotation.tag -cne $tag){throw 'Unexpected tag.'};$object=$annotation.object}
 if($object.type -cne 'commit' -or $object.sha -cne $approval.source){throw 'Tag must match approved tested source.'}
 if((Read-Api 'releases/latest').tag_name -cne 'cafelauncher-web-runner-v0.7.15'){throw 'Web Runner Latest changed; re-review promotion.'}
}
Assert-Policy
$run=Read-Api "actions/runs/$($approval.runId)"
if($run.id -ne $approval.runId -or $run.head_sha -cne $approval.source -or $run.status -cne 'completed' -or
 $run.conclusion -cne 'success' -or $run.event -cne 'workflow_dispatch' -or $run.path -cnotin @($workflow,($workflow+'@'+$ref)) -or
 $run.head_branch -cne $tag -or $run.repository.full_name -cne $repo){throw 'Wrong successful build/consent smoke run.'}
$jobs=@((Read-Api "actions/runs/$($approval.runId)/jobs").jobs)
if($jobs.Count -ne 1 -or $jobs[0].name -cne 'build-proof-and-smoke' -or $jobs[0].conclusion -cne 'success' -or
 @($jobs[0].steps|Where-Object {$_.name -ceq 'Verify proof and run disposable standard-user consent and actual launch' -and $_.conclusion -ceq 'success'}).Count -ne 1){throw 'Missing proof and native smoke success.'}
$artifact=Read-Api "actions/artifacts/$($approval.artifactId)"
$listed=Read-Api "actions/runs/$($approval.runId)/artifacts?name=$name"
if($artifact.id -ne $approval.artifactId -or $artifact.workflow_run.id -ne $approval.runId -or $artifact.workflow_run.head_branch -cne $tag -or $artifact.workflow_run.head_sha -cne $approval.source -or $artifact.expired -or
 $artifact.name -cne $name -or $artifact.digest -cne ('sha256:'+$approval.artifactSha256) -or
 $listed.total_count -ne 1 -or $listed.artifacts[0].id -ne $approval.artifactId){throw 'Wrong exact retained artifact.'}
$directory=Join-Path $env:RUNNER_TEMP ('CafeCompanionPromotion-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($directory)
& $gh run download $approval.runId --repo $repo --name $name --dir $directory
if($LASTEXITCODE -ne 0){throw 'Failed exact artifact download.'}
$files=@{'Setup-Managed-Cafe.cmd'=$approval.subjectSha256;'companion-proof.jsonl'=$approval.proofSha256}
if(@([IO.Directory]::EnumerateFileSystemEntries($directory)).Count -ne $files.Count){throw 'Unexpected artifact inventory.'}
$holds=[Collections.Generic.List[IO.FileStream]]::new()
$verifiedFiles=@{}
try{
 foreach($leaf in $files.Keys){
  $path=Join-Path $directory $leaf
  if(([IO.File]::GetAttributes($path)) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)){throw 'Invalid artifact file.'}
  $stream=[IO.FileStream]::new($path,'Open','Read','Read');$holds.Add($stream)
  $limit=if($leaf -ceq 'Setup-Managed-Cafe.cmd'){64KB}else{4MB}
  if($stream.Length -lt 1 -or $stream.Length -gt $limit -or (Get-FileHash -InputStream $stream).Hash.ToLowerInvariant() -cne $files[$leaf]){throw 'Exact approved digest mismatch.'}
  $verifiedFiles[$leaf]=@{Hash=$files[$leaf];Size=$stream.Length}
 }
 $subject=Join-Path $directory 'Setup-Managed-Cafe.cmd';$proof=Join-Path $directory 'companion-proof.jsonl'
 & $gh attestation verify $subject --bundle $proof --repo $repo --signer-workflow "$repo/$workflow" --signer-digest $approval.source --source-ref $ref --source-digest $approval.source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
 if($LASTEXITCODE -ne 0){throw 'Companion attestation rejected.'}
 Assert-Policy
 # Nothing is uploaded a second time. An existing draft is recoverable
 # only after independent proof and exact inventory/size checks.
 $draftId=Read-MatchingDraft
 if($null -eq $draftId){
  & $gh release create $tag --repo $repo --verify-tag --title $title --notes $notes --draft --prerelease --latest=false
  if($LASTEXITCODE -ne 0){throw 'Refused existing release or draft.'}
  $draftId=Read-MatchingDraft
  if($null -eq $draftId){throw 'Created draft could not be identified.'}
  $fresh=Read-ExactDraft $draftId
  if(@($fresh.assets).Count -ne 0){throw 'New draft unexpectedly contains assets.'}
  & $gh release upload $tag $subject $proof --repo $repo
  if($LASTEXITCODE -ne 0){throw 'Copy to draft failed.'}
 }
 else{
  Write-Host 'Recovering only the exact already-uploaded draft; no file replacement.'
 }
 $draft=Read-ExactDraft $draftId
 Assert-CafeCoreEnrollmentAssets $draft $verifiedFiles
 Assert-Policy
 $draft=Read-ExactDraft $draftId
 Assert-CafeCoreEnrollmentAssets $draft $verifiedFiles
 # The draft's generated untagged URL is not publication authority.
 # PATCH the exact selected ID, retaining prerelease and non-Latest.
 & $gh api --hostname github.com --method PATCH "repos/$repo/releases/$draftId" -F draft=false -F prerelease=true -f make_latest=false | Out-Null
 if($LASTEXITCODE -ne 0){throw 'Publication failed.'}
 $public=Read-Api "releases/$draftId"
 if($public.id -ne $draftId){throw 'Published ID changed.'}
 Assert-CafeCoreEnrollmentReleaseIdentity $public $tag $title $notes $approval.source $false
 Assert-CafeCoreEnrollmentAssets $public $verifiedFiles
 $publicTag=Read-Api "releases/tags/$tag"
 if($publicTag.id -ne $draftId){throw 'Public tag does not resolve to exact released ID.'}
 Assert-CafeCoreEnrollmentReleaseIdentity $publicTag $tag $title $notes $approval.source $false
 Assert-CafeCoreEnrollmentAssets $publicTag $verifiedFiles
 Assert-Policy
 Write-Host 'Published exact tested companion, immutable non-Latest. Web Runner unchanged.'
}finally{foreach($hold in $holds){$hold.Dispose()}}
