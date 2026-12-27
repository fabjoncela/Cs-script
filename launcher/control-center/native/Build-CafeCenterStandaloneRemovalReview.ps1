#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-standalone-removal-build-review.yml@refs/heads/main' -or
   $env:CAFE_STANDALONE_REMOVAL_BUILD -cne 'BUILD-STANDALONE-REMOVAL-NO-INSTALL' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or
   @(git status --porcelain).Count){throw 'Exact reviewed hosted-main standalone removal build only.'}
$inputs=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$trust=Join-Path $inputs 'trust';$verifier=Join-Path $trust 'gh.exe';$root=Join-Path $trust 'trusted-root.jsonl'
$holds=[Collections.Generic.List[IO.FileStream]]::new()
function Hold([string]$Path,[long]$Length,[string]$Hash){
    if([IO.Path]::GetFullPath($Path) -cne $Path -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne 'Fixed'){throw 'Unsafe build proof path.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $attr=[IO.File]::GetAttributes($p)
        if(($attr -band [IO.FileAttributes]::ReparsePoint) -or [bool]($attr -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path)){throw 'Redirected build proof path.'}
    }
    $f=[IO.FileStream]::new($Path,'Open','Read','Read');$holds.Add($f)
    if($f.Length -ne $Length){throw 'Exact held proof length differs.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$f.Position=0}
    if($actual -cne $Hash){throw 'Exact held proof digest differs.'}
}
try{
    Hold $verifier 42445624 '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
    Hold $root 39441 '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
    $sig=Get-AuthenticodeSignature -LiteralPath $verifier
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature rejected.'}
    # Current reviewed historical .19 selected companion and independent .20
    # same-byte proof; held source verifications do not assert actual installed selection.
    $specs=@(
      @{dir='home19';tag='cafe-github-home-v2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';workflow='.github/workflows/cafe-managed-github-release.yml';proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db';proofBytes=11828},
      @{dir='independent20';tag='cafe-github-control-center-v2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';workflow='.github/workflows/cafe-control-center-github-release-review.yml';proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d';proofBytes=12402}
    )
    foreach($s in $specs){
        $dir=Join-Path $inputs $s.dir;$asset=Join-Path $dir 'CafeControlCenter.ps1';$proof=Join-Path $dir 'control-center-proof.jsonl'
        Hold $asset 89357 '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
        Hold $proof $s.proofBytes $s.proof
        & $verifier attestation verify $asset --bundle $proof --custom-trusted-root $root --repo 'fabjoncela/Cs-script' --signer-workflow ('fabjoncela/Cs-script/'+$s.workflow) --signer-digest $s.source --source-ref ('refs/tags/'+$s.tag) --source-digest $s.source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
        if($LASTEXITCODE){throw 'Exact independently attested companion rejected.'}
    }
    $dest=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterStandaloneRemovalBuild-'+[guid]::NewGuid().ToString('N'))
    # No fixture registry actions during actual build-only candidate.
    $r=& (Join-Path $PSScriptRoot 'New-StandaloneRemovalReviewBuild.ps1') -Destination $dest
    if(-not $r -or $r.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $r.ManifestSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Build-only exact result absent.'}
    Hold $r.Executable ((Get-Item -LiteralPath $r.Executable).Length) $r.Sha256
    Hold $r.Manifest ((Get-Item -LiteralPath $r.Manifest).Length) $r.ManifestSha256
    $manifest=Get-Content -LiteralPath $r.Manifest -Raw|ConvertFrom-Json
    if($manifest.capability -cne 'StandaloneCenterRemovalReviewOnly' -or $manifest.productionAdmission -isnot [bool] -or $manifest.productionAdmission -or $manifest.retainedGenesisBinding -cne 'Unavailable' -or $manifest.operationAuthority -cne 'None'){throw 'Disarmed build source changed.'}
    $out=Join-Path $env:RUNNER_TEMP 'CafeCenterStandaloneRemovalBuildReview'
    if(Test-Path -LiteralPath $out){throw 'Build-only output exists.'};$null=[IO.Directory]::CreateDirectory($out)
    $asset=Join-Path $out 'CafeCenterStandaloneRemoval.exe';$policy=Join-Path $out 'standalone-removal-policy.json'
    [IO.File]::Copy($r.Executable,$asset,$false);[IO.File]::Copy($r.Manifest,$policy,$false)
    if((Get-FileHash -LiteralPath $asset).Hash.ToLowerInvariant() -cne $r.Sha256 -or (Get-FileHash -LiteralPath $policy).Hash.ToLowerInvariant() -cne $r.ManifestSha256 -or @(Get-ChildItem -LiteralPath $out).Count -ne 2){throw 'Retained exact build-only output mismatch.'}
    [IO.File]::AppendAllText($env:GITHUB_OUTPUT,('sha256='+$r.Sha256+[char]10+'manifest_sha256='+$r.ManifestSha256+[char]10),[Text.UTF8Encoding]::new($false))
    'PASS: exact two independent companion proofs and disarmed standalone helper build only; no current owner/registry/removal admission.'
}finally{foreach($f in $holds){$f.Dispose()}}
