#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterInstalledProofManifestReview.psm1') -PassThru -DisableNameChecking
try{
    if($m.ExportedFunctions.Count){throw 'Unexpected exported admission.'}
    function Hash([string]$Text){
        $sha=[Security.Cryptography.SHA256]::Create()
        try{return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    }
    # Inert historical fixture coordinates, never real artifacts or proof.
    $h='1'*64;$s='2'*40
    $manifest='{"schema":1,"capability":"InstalledProofOnlyV1","operationAuthority":"None","controlsEnabled":false,"repository":"fabjoncela/Cs-script","workflow":".github/workflows/cafe-managed-github-release.yml","controllerVersion":"2000.01.01.1","controllerRef":"refs/tags/cafe-github-home-v2000.01.01.1","controllerSource":"'+$s+'","controllerExeSha256":"'+$h+'","controllerProofSha256":"'+$h+'","runtimeVersion":"2000.01.02.1","runtimeRef":"refs/tags/cafe-github-home-v2000.01.02.1","runtimeSource":"'+$s+'","runtimeManifestSha256":"'+$h+'","runtimeZipSha256":"'+$h+'","runtimeProofSha256":"'+$h+'","agentSha256":"'+$h+'","launcherSha256":"'+$h+'","verifierSha256":"'+$h+'","trustedRootSha256":"'+$h+'","hostClosureSha256":"'+$h+'"}'
    function Check([string]$Raw,[string]$Digest,[bool]$Valid){
        $r=& $m {param($x,$d) Test-CafeCenterInstalledProofManifestReview $x $d} $Raw $Digest
        $expect=if($Valid){'InstalledProofManifestShapeAndDigestReviewOnly'}else{'InstalledProofManifestRefusedReviewOnly'}
        if($r -cne $expect){throw "Unexpected structural result: $r"}
        if($r -cmatch 'VerifiedInstalledOnly|EligibleNotActivated|VerifiedRuntime|ActivationAuthorized'){throw 'False authorization'}
    }
    Check $manifest (Hash $manifest) $true
    Check $manifest ('0'*64) $false
    # Even supplying the matching digest of altered JSON cannot expand shape.
    foreach($bad in @(
        $manifest.Replace('"controlsEnabled":false','"controlsEnabled":true'),
        $manifest.Replace('"operationAuthority":"None"','"operationAuthority":"Open"'),
        $manifest.Replace('InstalledProofOnlyV1','HeldReadOnlyHomeStatusContainedV1'),
        $manifest.Replace('"schema":1','"schema":1,"schema":1'),
        $manifest.Replace('"schema":1','"schema":1,"selfReport":true'),
        $manifest.Replace('"schema":1','"schema":1,"handoffLockOverride":true'),
        $manifest.Replace('"schema":1','"schema":1,"hostArg":"--verify-owner"'),
        $manifest.Replace('fabjoncela/Cs-script','other/project'),
        $manifest.Replace('cafe-managed-github-release.yml','cafe-control-center-github-release-review.yml'),
        $manifest.Replace('controllerRef":"refs/tags/cafe-github-home-v2000.01.01.1','controllerRef":"refs/tags/cafe-github-home-v2000.01.03.1'),
        $manifest.Replace('2000.01.02.1','2000.02.31.1'),
        $manifest.Replace('2000.01.02.1','2000.01.02.0'),
        $manifest.Replace('runtimeSource','RuntimeSource'),
        $manifest.Replace('"agentSha256":"'+$h+'"','"agentSha256":"abc"'),
        ($manifest+' '),('x'*8193)
    )){Check $bad (Hash $bad) $false}
    'PASS: closed version-independent installed-only manifest shape, independent digest boundary, no authority even with matching synthetic coordinates.'
}finally{Remove-Module $m}
