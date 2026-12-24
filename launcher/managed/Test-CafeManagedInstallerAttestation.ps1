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
    # Actual inert Windows subprocesses, not a fake cryptographic acceptance.
    # This proves both independent verifier invocations overlap and that
    # either subject's failure or a timeout refuses the entire pair.
    $testExe=Join-Path $root 'parallel-verifier-fixture.exe'
    Add-Type -OutputAssembly $testExe -OutputType ConsoleApplication -TypeDefinition @"
using System;
using System.IO;
using System.Threading;
public static class CafeParallelVerifierFixture {
    public static int Main(string[] args) {
        if (args.Length < 3 || args[0] != "attestation" || args[1] != "verify") return 90;
        string path = args[2], leaf = Path.GetFileName(path);
        string config = Environment.GetEnvironmentVariable("GH_CONFIG_DIR");
        if (String.IsNullOrEmpty(config)) return 91;
        File.WriteAllText(path + ".started", DateTime.UtcNow.Ticks + "|" + config);
        Thread.Sleep(leaf.Contains("fail") ? 150 : 1200);
        if (leaf.Contains("fail")) return 7;
        File.WriteAllText(path + ".finished", DateTime.UtcNow.Ticks.ToString());
        return 0;
    }
}
"@
    & $m {
        param($exe,$folder)
        $policy=@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
            sourceRef='refs/tags/cafe-github-home-v2026.12.24.99';sourceSha=('1'*40);signerSha=('1'*40)}
        $manifest=Join-Path $folder 'parallel-manifest'
        $package=Join-Path $folder 'parallel-package'
        $trustRoot=Join-Path $folder 'trusted-root.jsonl'
        $bundle=Join-Path $folder 'runtime-proof.jsonl'
        if((Invoke-CafeRuntimeAttestationVerifierPair $exe $policy $manifest $package $trustRoot $bundle $folder) -ne $true){throw 'Both inert verifier processes did not succeed.'}
        $first=([IO.File]::ReadAllText($manifest+'.started')).Split('|',2)
        $second=([IO.File]::ReadAllText($package+'.started')).Split('|',2)
        $firstEnd=[long][IO.File]::ReadAllText($manifest+'.finished')
        $secondEnd=[long][IO.File]::ReadAllText($package+'.finished')
        if([Math]::Max([long]$first[0],[long]$second[0]) -ge [Math]::Min($firstEnd,$secondEnd) -or $first[1] -ceq $second[1]){
            throw 'Verifier processes ran sequentially or shared a config directory.'
        }
        $badManifest=Join-Path $folder 'fail-manifest'
        $slowCompanion=Join-Path $folder 'slow-companion'
        if(Invoke-CafeRuntimeAttestationVerifierPair $exe $policy $badManifest $slowCompanion $trustRoot $bundle $folder){throw 'Failed manifest was accepted.'}
        Start-Sleep -Milliseconds 1300
        if([IO.File]::Exists($slowCompanion+'.finished')){throw 'Companion verifier outlived failed pair.'}
        $badPackage=Join-Path $folder 'fail-package'
        if(Invoke-CafeRuntimeAttestationVerifierPair $exe $policy (Join-Path $folder 'good-manifest') $badPackage $trustRoot $bundle $folder){throw 'Failed package was accepted.'}
        $timedPath=Join-Path $folder 'timeout-fixture'
        $running=Start-CafeAttestationVerifierProcess $exe (Get-CafeAttestationArguments $policy $timedPath $trustRoot $bundle) $folder
        try{if(Wait-CafeAttestationVerifierProcess $running 100){throw 'Verifier timeout was accepted.'}}
        finally{Stop-CafeAttestationVerifierProcess $running}
        Start-Sleep -Milliseconds 1300
        if([IO.File]::Exists($timedPath+'.finished')){throw 'Timed-out verifier outlived cleanup.'}
        'PASS: actual concurrent separate verifier processes, distinct configuration, both subjects required, timeout and failed peer cleanup.'
    } $testExe $root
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
