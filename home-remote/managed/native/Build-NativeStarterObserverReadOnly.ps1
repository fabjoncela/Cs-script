#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-starter-preservation-native-observer-build.yml@refs/heads/main' -or $env:CAFE_STARTER_OBSERVER_BUILD -cne 'BUILD-STARTER-PREFLIGHT-NO-PUBLISH' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or @(git status --porcelain).Count){throw 'Exact reviewed hosted-main Starter observer build only.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'));$inputs=Join-Path $env:RUNNER_TEMP 'CafeStarterObserverExactInputs'
$verifier=Join-Path $inputs 'trust\gh.exe';$root=Join-Path $inputs 'trust\trusted-root.jsonl'
$verifierPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$attest=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedInstallerAttestation.psm1') -DisableNameChecking -PassThru
$runtime=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking -PassThru
$leases=[Collections.Generic.List[IO.FileStream]]::new()
function Hold-Exact([string]$Path,[long]$Length,[string]$Hash){
    $f=& $attest {param($p,$l,$h,$files) Hold-CafeAttestedInput $p ([IO.Path]::GetFileName($p)) $l $h $files} $Path $Length $Hash $leases
    if($f.Length -ne $Length){throw 'Exact input length mismatch.'}
}
# Called only AFTER independent genuine subject signature verification, on the
# same held pinned proof. A signed run/attempt does not prove a provider upload ID.
function Assert-ReviewedStarterHistoricalInvocation([string]$Proof){
    $lines=[IO.File]::ReadAllLines($Proof)
    if($lines.Length -ne 1){throw 'Exact historical signed invocation proof differs.'}
    $bundle=$lines[0]|ConvertFrom-Json
    $envelope=$bundle.dsseEnvelope
    if($envelope.payloadType -cne 'application/vnd.in-toto+json'){throw 'Exact historical signed invocation proof differs.'}
    $stmt=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($envelope.payload))|ConvertFrom-Json
    $tag='refs/tags/cafe-github-starter-v2026.12.23.3';$src='a01fc4b92ea37dda5bf5324fbcc933d8219d64e5'
    $wf=$stmt.predicate.buildDefinition.externalParameters.workflow
    $deps=@($stmt.predicate.buildDefinition.resolvedDependencies)
    $subjects=@($stmt.subject)
    if($stmt._type -cne 'https://in-toto.io/Statement/v1' -or $stmt.predicateType -cne 'https://slsa.dev/provenance/v1' -or
       $stmt.predicate.buildDefinition.buildType -cne 'https://actions.github.io/buildtypes/workflow/v1' -or
       $wf.repository -cne 'https://github.com/fabjoncela/Cs-script' -or $wf.path -cne '.github/workflows/cafe-starter-github-release.yml' -or $wf.ref -cne $tag -or
       $deps.Count -ne 1 -or $deps[0].uri -cne ('git+https://github.com/fabjoncela/Cs-script@'+$tag) -or $deps[0].digest.gitCommit -cne $src -or
       $stmt.predicate.runDetails.builder.id -cne ('https://github.com/fabjoncela/Cs-script/.github/workflows/cafe-starter-github-release.yml@'+$tag) -or
       $stmt.predicate.runDetails.metadata.invocationId -cne 'https://github.com/fabjoncela/Cs-script/actions/runs/51301180534/attempts/1' -or $subjects.Count -ne 2){throw 'Exact historical signed invocation proof differs.'}
    $pins=@{'cafe-starter-runtime.manifest.json'='bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20';'cafe-starter-runtime.zip'='f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b'}
    foreach($n in $pins.Keys){$m=@($subjects|Where-Object name -ceq $n);if($m.Count -ne 1 -or $m[0].digest.sha256 -cne $pins[$n]){throw 'Exact historical signed subjects differ.'}}
}
function Verify-Subject([string]$Asset,[string]$Proof,[string]$Workflow,[string]$Tag,[string]$Source){
    $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow=$Workflow;sourceRef=('refs/tags/'+$Tag);sourceSha=$Source;signerSha=$Source}
    $verified=& $attest {param($v,$p,$a,$r,$b,$folder) Invoke-CafeAttestationVerifier $v (Get-CafeAttestationArguments $p $a $r $b) $folder} $verifier $policy $Asset $root $Proof $inputs
    if($verified -isnot [bool] -or -not $verified){throw 'Exact historical offline proof rejected.'}
}
try{
    Hold-Exact $verifier 42445624 $verifierPin;Hold-Exact $root 39441 $rootPin
    $signature=Get-AuthenticodeSignature -LiteralPath $verifier
    if($signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode' -or -not $signature.SignerCertificate){throw 'Independent verifier Windows signature rejected.'}
    $controller=Join-Path $inputs 'controller266\CafeManagedUpdateHost.exe';$controllerProof=Join-Path $inputs 'controller266\controller-proof.jsonl'
    Hold-Exact $controller 1005568 '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894';Hold-Exact $controllerProof 11683 '2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1'
    Verify-Subject $controller $controllerProof '.github/workflows/cafe-managed-github-release.yml' 'cafe-github-home-v2026.12.26.6' '555e0cb0227683f16892f19279eb5c94f964e2f0'
    $starter=Join-Path $inputs 'starter233';$manifest=Join-Path $starter 'cafe-starter-runtime.manifest.json';$zip=Join-Path $starter 'cafe-starter-runtime.zip';$proof=Join-Path $starter 'runtime-proof.jsonl';$archive=Join-Path $inputs 'starter233.zip'
    Hold-Exact $archive 112622 'ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737';Hold-Exact $manifest 350 'bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20';Hold-Exact $zip 104672 'f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b';Hold-Exact $proof 11899 '0c9f38cb10f9390a211c25b3275116f501063039cf777e3c29e836011ea07d8e'
    foreach($subject in @($manifest,$zip)){Verify-Subject $subject $proof '.github/workflows/cafe-starter-github-release.yml' 'cafe-github-starter-v2026.12.23.3' 'a01fc4b92ea37dda5bf5324fbcc933d8219d64e5'}
    if($env:RETAINED_STARTER_RECOVERY){
        if($env:RETAINED_STARTER_RECOVERY -cne 'RECOVER-EXACT-UNPUBLISHED-STARTER233-NO-AUTHORITY'){throw 'Exact reviewed historical recovery required.'}
        Assert-ReviewedStarterHistoricalInvocation $proof
        'ArtifactIdLookupUnavailable: independently verified signed original invocation and both subjects; no upload identity or operation authority.'
    }
    # Exact existing closed inventory fixture verifies the archived public
    # Starter broker and fresh disposable DPAPI evidence, never owner files.
    & (Join-Path $repo 'home-remote/managed/Test-CafeStarterPreservationPreflightReview.ps1') -PublicArchive $archive
    $homeSpecs=@(
        @{Version='2026.12.29.3';Source='9449bd0b6ad65732d6f50f78c50e031477f6afef';Id=502612996;Directory='home293';Pins=[ordered]@{'cafe-home-runtime.manifest.json'=@(382,'f5ac5d60de50880be3385a48924ff997e788846d6e961d8bcdf745309850206a');'cafe-home-runtime.zip'=@(327448,'33791d00ccf3fc8bf300faad232ccedb6bf4327d91cef08393881787e2eda032');'runtime-proof.jsonl'=@(11757,'eca811c325b31cc896c29b84101d31100d277949b6814f5fccdb61d57425af17')}}
        @{Version='2026.12.29.4';Source='44864d4b460ce5b573ac320661ef494c49543733';Id=503037799;Directory='home294';Pins=[ordered]@{'cafe-home-runtime.manifest.json'=@(382,'afd8b9f957c0a889715524271599a18bf29447ced7684fbf459ddad3620d4044');'cafe-home-runtime.zip'=@(335532,'a3d0edf45db162acc3bf531687ef009f29e35e35e27f8585514a53ddbd8727ec');'runtime-proof.jsonl'=@(11902,'aad26f48561c6b6f3992e939504729d70d0cc52d05f4f3a783b2b36d8d01f569')}}
    )
    $review=Import-Module (Join-Path $repo 'home-remote/managed/CafeStarterPreservationPreflightReview.psm1') -DisableNameChecking -PassThru
    if(-not (& $review {param($specs) Test-CafeDormantReviewedHomeBuildCoverage $specs} $homeSpecs)){throw 'Observer policy and complete build proof inventory differ.'}
    foreach($spec in $homeSpecs){
        $homeRuntimeDir=Join-Path $inputs $spec.Directory;$pins=$spec.Pins
        foreach($name in $pins.Keys){Hold-Exact (Join-Path $homeRuntimeDir $name) $pins[$name][0] $pins[$name][1]}
        $verified=Test-CafeGitHubRuntimeRelease -Family Home -Version $spec.Version -MinimumVersion '2026.12.29.2' -SourceSha $spec.Source -ReleaseDirectory $homeRuntimeDir -VerifierPath $verifier -TrustedRootPath $root -IndependentVerifierSha256 $verifierPin -IndependentRootSha256 $rootPin
        if($verified.Status -cne 'VerifiedReviewOnly' -or $verified.Version -cne $spec.Version -or $verified.SourceSha -cne $spec.Source){throw 'Exact immutable Home runtime proof rejected.'}
    }
    # Reuse actual tested resource compile and retain its exact bytes once all
    # fixed closure/forbidden command/missing-proof fixtures have passed.
    & (Join-Path $PSScriptRoot 'Test-NativeStarterPreservationSource.ps1') -ControllerProof $controllerProof -RetainHostedBuild
    'PASS: exact independently verified historic public subjects, immutable Home29.3 and Home29.4 proofs, fixed native build-only observer; no owner operation.'
}finally{foreach($f in $leases){$f.Dispose()}}
