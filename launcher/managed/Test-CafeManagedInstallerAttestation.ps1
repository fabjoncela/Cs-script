#Requires -Version 5.1
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -Force -PassThru -DisableNameChecking
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeProofFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
try{
    $assets=@{'CafeManagedSetup.exe'='inert candidate';'gh.exe'='inert verifier';'trusted-root.jsonl'='trusted root fixture';'setup-proof.jsonl'='proof fixture'}
    $hash=@{}
    foreach($name in $assets.Keys){
        $path=Join-Path $root $name
        [IO.File]::WriteAllText($path,$assets[$name])
        $hash[$name]=(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant()
    }
    $setup=Join-Path $root 'CafeManagedSetup.exe'
    $policyPath=Join-Path $root 'setup-policy.json'
    $p=[ordered]@{
        version='2026.12.19.99';repository='fabjoncela/Cs-script'
        workflow='.github/workflows/cafe-managed-setup-release.yml';sourceRef='refs/tags/cafe-managed-setup-v2026.12.19.99'
        sourceSha=('1'*40);signerSha=('2'*40);installerSha=$hash['CafeManagedSetup.exe'];publisherSha=('3'*64)
        verifierSha=$hash['gh.exe'];rootSha=$hash['trusted-root.jsonl'];proofSha=$hash['setup-proof.jsonl']
    }
    function Save-FixturePolicy {
        [IO.File]::WriteAllText($policyPath,($p|ConvertTo-Json -Compress))
        return (Get-FileHash -LiteralPath $policyPath).Hash.ToLowerInvariant()
    }
    function Invoke-Fixture([string]$PolicyPin) {
        Invoke-CafeAttestedInstaller -InstallerPath $setup -ExpectedVersion '2026.12.19.99' -AuthenticatedArtifactSha256 $p.installerSha -IndependentPolicySha256 $PolicyPin -IndependentPublisherSha256 ('3'*64) -Confirm:$false
    }
    function Assert-Refused([string]$Pin) {
        $failed=$false
        try{$null=Invoke-Fixture $Pin}catch{$failed=$true}
        if(-not $failed){throw 'An unapproved installer passed verification.'}
    }
    $pin=Save-FixturePolicy
    Assert-Refused $pin  # Real Windows must reject unsigned gh.exe.
    & $m {
        function script:Get-AuthenticodeSignature {param($LiteralPath) @{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}}
        function script:Start-CafeAttestedSetup {param($Path) 'InstallerStarted'}
        function script:Invoke-CafeAttestationVerifier {
            param($Verifier,$Arguments,$Folder)
            if($Arguments -cnotcontains '--deny-self-hosted-runners' -or
               $Arguments -cnotcontains 'fabjoncela/Cs-script/.github/workflows/cafe-managed-setup-release.yml' -or
               $Arguments -cnotcontains 'refs/tags/cafe-managed-setup-v2026.12.19.99' -or
               $Arguments -cnotcontains ('1'*40) -or $Arguments -cnotcontains ('2'*40) -or
               $Arguments -cnotcontains 'https://token.actions.githubusercontent.com' -or
               $Arguments -cnotcontains 'https://slsa.dev/provenance/v1'){throw 'Required GitHub identity arguments missing.'}
            return $true
        }
    }
    if((Invoke-Fixture $pin) -cne 'InstallerStarted'){throw 'Exact approved release did not reach the mocked start.'}
    Assert-Refused ('9'*64)
    $workflow=$p.workflow
    $p.workflow='.github/workflows/cafe-managed-attested-preview.yml'
    Assert-Refused (Save-FixturePolicy)
    $p.workflow=$workflow
    $pin=Save-FixturePolicy
    foreach($name in $assets.Keys){
        $path=Join-Path $root $name
        [IO.File]::AppendAllText($path,'tampered')
        Assert-Refused $pin
        [IO.File]::WriteAllText($path,$assets[$name])
    }
    & $m {function script:Invoke-CafeAttestationVerifier {return $false}}
    Assert-Refused $pin
    'PASS: native verifier signature rejection, pinned policy, all asset tampering, preview refusal, approved argument binding, and proof failure.'
}finally{
    $own=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($own -and $own.Name -cmatch '^CafeProofFixture-[a-f0-9]{32}$' -and
       $own.Parent.FullName.TrimEnd('\') -ieq [IO.Path]::GetTempPath().TrimEnd('\') -and
       ($own.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $own.FullName -Recurse -Force}
}
