#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).ProviderPath
$producer=Join-Path $repo 'home-remote/managed/Release-Package.ps1'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -Force -PassThru -DisableNameChecking
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeGitHubRuntimeFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($temp)
function Reject([scriptblock]$Action,[string]$Label){
    $failed=$false
    try{$null=& $Action}catch{$failed=$true}
    if(-not $failed){throw "Accepted invalid fixture: $Label"}
}
try{
    $fixtures=@{}
    foreach($family in @('Core','Home')){
        $path=Join-Path $temp $family
        $output=& $producer -SourceDirectory $repo -OutputDirectory $path -PrepareAttestation -CoreOnly:($family -ceq 'Core')
        if($output.Status -cne 'NeedsGitHubAttestation' -or @(Get-ChildItem -LiteralPath $path -Force).Count -ne 2){throw 'Unexpected unsigned preparation output.'}
        $actual=$output.Version
        $policy=& $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v '2025.01.01.1' ('1'*40)} $family $actual
        if($policy.sourceRef -cne ('refs/tags/'+$output.Tag) -or $policy.repository -cne 'fabjoncela/Cs-script' -or
           $policy.workflow -cne '.github/workflows/cafe-managed-github-release.yml' -or $policy.signerSha -cne ('1'*40)){throw 'Policy identity mismatch.'}
        $manifest=[IO.File]::ReadAllBytes((Join-Path $path ($policy.stem+'.manifest.json')))
        $package=[IO.File]::ReadAllBytes((Join-Path $path ($policy.stem+'.zip')))
        $null=& $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $manifest $package $policy $actual
        $fixtures[$family]=@{Manifest=$manifest;Package=$package;Policy=$policy;Version=$actual}
        Reject { & $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v $v ('1'*40)} $family $actual } 'equal version'
        Reject { & $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v '2099.01.01.1' ('1'*40)} $family $actual } 'older version'
        Reject { & $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v '' 'invalid'} $family $actual } 'invalid source SHA'
        Reject { & $m {param($a,$b,$p) Assert-CafeRuntimeInventory $a $b $p '2099.01.01.1'} $manifest $package $policy } 'wrong release version'
        $tampered=[byte[]]$package.Clone()
        $tampered[0]=$tampered[0] -bxor 1
        Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $manifest $tampered $policy $actual } 'tampered ZIP'
        $bad=[byte[]]$manifest.Clone()
        $bad[0]=[byte][char]'['
        Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $bad $package $policy $actual } 'tampered manifest'
    }
    foreach($family in @('Core','Home')){
        $actual=$fixtures[$family]
        $wrong=if($family -ceq 'Core'){$fixtures.Home.Policy}else{$fixtures.Core.Policy}
        Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $actual.Manifest $actual.Package $wrong $actual.Version } 'cross-family substitution'
    }
    # Regression: the old signing route must still require an authentic RSA
    # signature and reject an attestation-preparation directory.
    $key=[Security.Cryptography.RSA]::Create(2048)
    try{
        $private=Join-Path $temp 'fixture-private.xml'
        $public=Join-Path $temp 'fixture-public.xml'
        [IO.File]::WriteAllText($private,$key.ToXmlString($true))
        [IO.File]::WriteAllText($public,$key.ToXmlString($false))
        foreach($family in @('Core','Home')){
            $core=$family -ceq 'Core'
            Reject {& $producer -ReleaseDirectory (Join-Path $temp $family) -PublicKeyPath $public -CoreOnly:$core} 'old route accepted unattested preparation'
            $signed=Join-Path $temp ('signed-'+$family)
            $result=& $producer -SourceDirectory $repo -OutputDirectory $signed -SigningKeyPath $private -PublicKeyPath $public -CoreOnly:$core
            $verified=& $producer -ReleaseDirectory $signed -PublicKeyPath $public -CoreOnly:$core
            if($verified.version -cne $result.version){throw 'Legacy signer lost version identity.'}
        }
    }finally{$key.Dispose()}
    # Confirm the native verifier reads the exact held byte stream.
    $bytes=[byte[]]@(0,1,2,255)
    $stream=[IO.MemoryStream]::new($bytes,$false)
    try{
        $got=& $m {param($s) Get-CafeRuntimeBytes $s} $stream
        if($got.Length -ne 4 -or $got[3] -ne 255){throw 'Held stream was not read accurately.'}
    }finally{$stream.Dispose()}
    'PASS: both exact runtime package inventories, independent tag identities, invalid commit, downgrade/equal version, tampered/cross-family payload rejection and legacy RSA route regression. No cryptographic GitHub proof or installation simulated.'
    if($env:OS -ceq 'Windows_NT'){
        $trust=Join-Path $temp 'trust'
        $null=[IO.Directory]::CreateDirectory($trust)
        $exe=Join-Path $trust 'gh.exe'
        $root=Join-Path $trust 'trusted-root.jsonl'
        [IO.File]::WriteAllText($exe,'inert unsigned fixture')
        [IO.File]::WriteAllText($root,'fixture root')
        $dir=Join-Path $temp 'Core'
        $proof=Join-Path $dir 'runtime-proof.jsonl'
        [IO.File]::WriteAllText($proof,'fixture proof')
        $args=@{Family='Core';Version=$fixtures.Core.Version;MinimumVersion='2025.01.01.1';SourceSha=('1'*40);
            ReleaseDirectory=$dir;VerifierPath=$exe;TrustedRootPath=$root;
            IndependentVerifierSha256=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant();
            IndependentRootSha256=(Get-FileHash -LiteralPath $root).Hash.ToLowerInvariant()}
        Reject {Test-CafeGitHubRuntimeRelease @args} 'unsigned verifier'
        $trustModule=& $m {$script:TrustModule}
        & $trustModule {
            function script:Get-AuthenticodeSignature {param($LiteralPath) @{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}}
            function script:Invoke-CafeAttestationVerifier {
                param($Verifier,$Arguments,$Folder)
                foreach($required in @('fabjoncela/Cs-script','fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml','--signer-digest','--source-digest','--deny-self-hosted-runners','https://token.actions.githubusercontent.com','https://slsa.dev/provenance/v1')){
                    if($Arguments -cnotcontains $required){throw 'Missing proof argument.'}
                }
                return $true
            }
        }
        if((Test-CafeGitHubRuntimeRelease @args).Status -cne 'VerifiedReviewOnly'){throw 'Mocked proof did not reach inventory check.'}
        $accepted=& $m {param($inputs) Open-CafeGitHubRuntimeInputs @inputs} $args
        if($accepted.ManifestBytes -isnot [byte[]] -or $accepted.PackageBytes -isnot [byte[]] -or $accepted.ProofBytes -isnot [byte[]] -or
           [Convert]::ToBase64String($accepted.ManifestBytes) -cne [Convert]::ToBase64String($fixtures.Core.Manifest) -or
           [Convert]::ToBase64String($accepted.PackageBytes) -cne [Convert]::ToBase64String($fixtures.Core.Package) -or
           [Text.Encoding]::UTF8.GetString($accepted.ProofBytes) -cne 'fixture proof'){
            throw 'The internal verifier did not return the exact held package, manifest, and proof bytes.'
        }
        if((Get-Command Open-CafeGitHubRuntimeInputs -ErrorAction SilentlyContinue) -or
           (Test-CafeGitHubRuntimeRelease @args).PSObject.Properties.Name -contains 'PackageBytes'){
            throw 'The internal verified-input reader must not be exposed as a public installer or receipt.'
        }

        # Persistence never activates an update. The copied artifacts must
        # still pass policy independently; a prior receipt or folder is no proof.
        $stageRoot=Join-Path $temp ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($stageRoot)
        $stage=Save-CafeGitHubRuntimeReviewStage @args -ReviewDirectory $stageRoot
        if($stage.Status -cne 'ProofVerifiedStagedNotActivated' -or
           (Test-Path -LiteralPath (Join-Path $stageRoot 'current.json')) -or
           (Test-Path -LiteralPath (Join-Path $stage.Directory 'cafe.bat')) -or
           (Test-Path -LiteralPath (Join-Path $stage.Directory 'HomeRemote.ps1')) -or
           @(Get-ChildItem -LiteralPath $stage.Directory -Force).Count -ne 3){throw 'Stage is not an inert exact package inventory.'}
        Reject {Save-CafeGitHubRuntimeReviewStage @args -ReviewDirectory $stageRoot} 'attempt to overwrite an existing verified stage'
        Reject {Save-CafeGitHubRuntimeReviewStage @args -ReviewDirectory $temp} 'non-review destination'
        $readArgs=$args.Clone()
        $readArgs.ReleaseDirectory=$stage.Directory
        if((Test-CafeGitHubRuntimeRelease @readArgs).Status -cne 'VerifiedReviewOnly'){throw 'Could not reverify a persisted stage.'}
        [IO.File]::AppendAllText((Join-Path $stage.Directory 'cafe-core-runtime.zip'),'tamper')
        Reject {Test-CafeGitHubRuntimeRelease @readArgs} 'modified persisted stage'
        $readyCount=@(Get-ChildItem -LiteralPath $stageRoot -Force).Count
        if($readyCount -ne 1){throw 'Collision or refusal left unexpected staging files.'}
        $stageRoot=Join-Path $temp ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($stageRoot)
        foreach($family in @('Core','Home')){
            $familyArgs=$args.Clone()
            $familyArgs.Family=$family
            $familyArgs.Version=$fixtures[$family].Version
            $familyArgs.ReleaseDirectory=Join-Path $temp $family
            [IO.File]::WriteAllText((Join-Path $familyArgs.ReleaseDirectory 'runtime-proof.jsonl'),'fixture proof')
            $slot=Save-CafeGitHubRuntimePilotSlot @familyArgs -ReviewDirectory $stageRoot
            $check=$familyArgs.Clone()
            $check.Remove('ReleaseDirectory')
            $check.SlotDirectory=$slot.Directory
            if((Test-CafeGitHubRuntimePilotSlot @check).Status -cne 'ProofVerifiedSlotNotActivated' -or
               (Test-Path -LiteralPath (Join-Path $slot.Directory 'HomeRemote.ps1')) -ne ($family -ceq 'Home') -or
               (Test-Path -LiteralPath (Join-Path $stageRoot 'current.json'))){throw 'Wrong isolated runtime slot family or state.'}
            Reject {Save-CafeGitHubRuntimePilotSlot @familyArgs -ReviewDirectory $stageRoot} 'existing materialized slot'
            $exeFile=Join-Path $slot.Directory 'cafe.bat'
            $bytes=[IO.File]::ReadAllBytes($exeFile)
            $original=$bytes[0]
            $bytes[0]=$bytes[0] -bxor 1
            [IO.File]::WriteAllBytes($exeFile,$bytes)
            Reject {Test-CafeGitHubRuntimePilotSlot @check} 'changed extracted bytes with unchanged proof'
            $bytes[0]=$original
            [IO.File]::WriteAllBytes($exeFile,$bytes)
            [IO.File]::WriteAllText((Join-Path $slot.Directory 'extra.ps1'),'inert fixture')
            Reject {Test-CafeGitHubRuntimePilotSlot @check} 'extra unapproved extracted file'
        }
        [IO.File]::AppendAllText($exe,'modified')
        Reject {Test-CafeGitHubRuntimeRelease @args} 'modified verifier'
        [IO.File]::WriteAllText($exe,'inert unsigned fixture')
        & $trustModule {function script:Invoke-CafeAttestationVerifier {return $false}}
        Reject {Test-CafeGitHubRuntimeRelease @args} 'invalid proof'
        'PASS: Windows native file/pin boundary with mocked proof success and failure (not a cryptographic proof).'
    }
}finally{
    $own=Get-Item -LiteralPath $temp -ErrorAction SilentlyContinue
    if($own -and $own.Name -cmatch '^CafeGitHubRuntimeFixture-[a-f0-9]{32}$' -and
       $own.Parent.FullName.TrimEnd('\','/') -ieq ([IO.Path]::GetTempPath().TrimEnd('\','/')) -and
       ($own.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $own.FullName -Recurse -Force}
}
