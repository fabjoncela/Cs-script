#Requires -Version 5.1
# Runtime proof and staging boundary. The code never activates an update,
# changes enrolled trust, launches a payload, or registers a task.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Repository='fabjoncela/Cs-script'
$script:Workflow='.github/workflows/cafe-managed-github-release.yml'
$script:TrustModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:CoreModule=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
if(Test-Path -LiteralPath (Join-Path ([IO.Path]::GetDirectoryName($script:CoreModule.Path)) 'CafeManagedGitHubStarterLegacyFence.psm1') -PathType Leaf){
    Import-Module (Join-Path ([IO.Path]::GetDirectoryName($script:CoreModule.Path)) 'CafeManagedGitHubStarterLegacyFence.psm1') -DisableNameChecking
}

Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubReleaseLocator.psm1') -DisableNameChecking

function Get-CafeGitHubRuntimePolicy {
    param([ValidateSet('Core','Home','Starter')][string]$Family,[string]$Version,[string]$MinimumVersion,[string]$SourceSha)
    $order=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $Version
    if($MinimumVersion){
        $minimum=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $MinimumVersion
        if($order -le $minimum){throw 'GitHub release is not newer than the trusted high-water version.'}
    }
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected exact release source commit.'}
    $kind=if($Family -ceq 'Core'){'core'}elseif($Family -ceq 'Home'){'home'}elseif($Family -ceq 'Starter'){'starter'}else{throw 'Unexpected runtime family.'}
    $workflow=if($kind -ceq 'starter'){'.github/workflows/cafe-starter-github-release.yml'}else{$script:Workflow}
    [pscustomobject]@{repository=$script:Repository;workflow=$workflow;sourceRef=('refs/tags/cafe-github-'+$kind+'-v'+$Version);sourceSha=$SourceSha;signerSha=$SourceSha;stem=('cafe-'+$kind+'-runtime');starter=($kind -ceq 'starter');core=($kind -ceq 'core')}
}

function Hold-CafeRuntimeFile([string]$Path,[string]$Name,[long]$Maximum,$Handles) {
    $safe=& $script:TrustModule {param($p,$n) Assert-CafeAttestedInput $p $n} $Path $Name
    $stream=[IO.FileStream]::new($safe,'Open','Read','Read')
    $Handles.Add($stream)
    if($stream.Length -lt 1 -or $stream.Length -gt $Maximum){throw 'Invalid runtime attestation input size.'}
    return $stream
}
function Get-CafeRuntimeBytes($Stream) {
    & $script:CoreModule {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $Stream
}
function Assert-CafeRuntimeInventory([byte[]]$Manifest,[byte[]]$Package,$Policy,[string]$Version) {
    # Only called after successful proof verification. Reuse the existing closed
    # ZIP inventory, version and BAT/HomeRemote pin checks. The manifest
    # schema decoder mirrors the legacy parser without modifying its pinned
    # bytes or bypassing its RSA signature gate.
    & $script:CoreModule {
        param($m,$p,$core,$version)
        $Manifest=$m
        $CoreOnly=$core
        $raw=$script:Utf8.GetString($Manifest)
        $names=@(if($CoreOnly){'cafe.bat'}else{'cafe.bat';'HomeRemote.ps1'})
        $schema=if($CoreOnly){2}else{1}
        $fields=@('schema','version','packageSha256','packageBytes','files')
        $counts=@{schema=1;version=1;packageSha256=1;packageBytes=1;files=1;name=$names.Count;sha256=$names.Count;bytes=$names.Count}
        if($CoreOnly){$fields+='distribution';$counts.distribution=1}
        Assert-CafeManagedJsonKeys $raw $counts
        if(-not $raw.TrimStart().StartsWith('{')){throw 'Expected a managed manifest object.'}
        $metadata=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if(-not (Test-CafeManagedFields $metadata $fields) -or
           -not (Test-CafeManagedInteger $metadata.schema $schema $schema) -or
           ($CoreOnly -and ($metadata.distribution -isnot [string] -or $metadata.distribution -cne 'InternetCafe')) -or $metadata.version -isnot [string] -or
           $metadata.packageSha256 -isnot [string] -or $metadata.packageSha256 -cnotmatch '^[a-f0-9]{64}$' -or
           -not (Test-CafeManagedInteger $metadata.packageBytes 1 $script:PackageLimit) -or
           $metadata.files -isnot [array] -or $metadata.files.Count -ne $names.Count){throw 'Invalid managed manifest.'}
        $null=Get-CafeManagedVersion $metadata.version
        $files=@{}
        foreach($entry in $metadata.files){
            if(-not (Test-CafeManagedFields $entry @('name','sha256','bytes')) -or
               $entry.name -isnot [string] -or $entry.name -cnotin $names -or
               $files.ContainsKey($entry.name) -or $entry.sha256 -isnot [string] -or
               $entry.sha256 -cnotmatch '^[a-f0-9]{64}$' -or
               -not (Test-CafeManagedInteger $entry.bytes 1 $script:FileLimits[$entry.name])){throw 'Invalid managed file record.'}
            $files[$entry.name]=$entry
        }
        $meta=@{Version=$metadata.version;PackageBytes=$metadata.packageBytes;PackageSHA=$metadata.packageSha256;Files=$files;CoreOnly=[bool]$CoreOnly}
        if($meta.Version -cne $version){throw 'Attested manifest version does not match release.'}
        return (Read-CafeManagedPackage $p $meta)
    } $Manifest $Package $Policy.core $Version
}
function Read-CafeGitHubStarterCandidateInventory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][byte[]]$Manifest,[Parameter(Mandatory)][byte[]]$Package,[Parameter(Mandatory)][string]$Version)
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $leaf='CafeHomeStartBroker.exe'
    if($Manifest.Length -lt 1 -or $Manifest.Length -gt 8KB -or $Package.Length -lt 1 -or $Package.Length -gt 16MB){
        throw 'Invalid Starter artifact bounds.'
    }
    $raw=$utf.GetString($Manifest)
    $fields=@('schema','family','controllerProtocol','version','packageSha256','packageBytes','files')
    $meta=& $script:CoreModule {
        param($text,$fields,$version,$name,$zip)
        Assert-CafeManagedJsonKeys $text @{schema=1;family=1;controllerProtocol=1;version=1;packageSha256=1;packageBytes=1;files=1;name=1;sha256=1;bytes=1}
        if(-not $text.TrimStart().StartsWith('{')){throw 'Expected one Starter manifest object.'}
        $m=ConvertFrom-Json -InputObject $text -ErrorAction Stop
        if(-not (Test-CafeManagedFields $m $fields) -or -not (Test-CafeManagedInteger $m.schema 1 1) -or
           $m.family -isnot [string] -or $m.family -cne 'HomeStarter' -or
           $m.controllerProtocol -isnot [string] -or $m.controllerProtocol -cne 'VerifiedHomeStarterHostV1' -or
           $m.version -isnot [string] -or $m.version -cne $version -or
           -not (Test-CafeManagedInteger $m.packageBytes 1 16MB) -or $m.packageBytes -ne $zip.Length -or
           $m.packageSha256 -isnot [string] -or $m.packageSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           $m.packageSha256 -cne (Get-CafeManagedSHA $zip) -or
           $m.files -isnot [array] -or $m.files.Count -ne 1){throw 'Invalid Starter manifest metadata.'}
        $null=Get-CafeManagedVersion $m.version
        $f=$m.files[0]
        if(-not (Test-CafeManagedFields $f @('name','sha256','bytes')) -or
           $f.name -isnot [string] -or $f.name -cne $name -or
           $f.sha256 -isnot [string] -or $f.sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not (Test-CafeManagedInteger $f.bytes 128 12MB)){throw 'Invalid exact Starter payload record.'}
        return $f
    } $raw $fields $Version $leaf $Package
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($Package,$false)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$true)
        if($archive.Entries.Count -ne 1){throw 'Unexpected Starter archive inventory.'}
        $entry=$archive.Entries[0]
        $bits=$entry.ExternalAttributes
        if($entry.FullName -cne $leaf -or $entry.Length -ne $meta.bytes -or
           ($bits -band 0xf0000000) -notin @(0,(-2147483648)) -or ($bits -band 0x410) -ne 0){
            throw 'Unexpected Starter archive entry.'
        }
        $stream=$entry.Open()
        try{$bytes=& $script:CoreModule {param($s,$n) ,(Read-CafeManagedExactStream $s $n)} $stream ([int]$meta.bytes)}
        finally{$stream.Dispose()}
        $hash=& $script:CoreModule {param($v) Get-CafeManagedSHA $v} $bytes
        if($hash -cne $meta.sha256 -or $bytes[0] -ne 0x4d -or $bytes[1] -ne 0x5a){throw 'Starter executable bytes did not verify.'}
        $offset=[BitConverter]::ToInt32($bytes,0x3c)
        if($offset -lt 64 -or $offset -gt ($bytes.Length-4) -or [BitConverter]::ToUInt32($bytes,$offset) -ne 0x00004550){throw 'Invalid Starter PE container.'}
        return @{$leaf=$bytes}
    }finally{if($archive){$archive.Dispose()};$memory.Dispose()}
}

function Assert-CafeStarterImmutableBytes($Offer,[string]$Version,[string]$SourceSha,[byte[]]$Manifest,[byte[]]$Package,[byte[]]$Proof){
    # The offer comes from Resolve-CafeImmutableGitHubRuntime, not a caller
    # manifest. Compare the exact already held bytes; no second path read.
    if(-not $Offer -or $Offer.Status -cne 'ImmutableReleaseLocatedNotVerified' -or $Offer.Family -cne 'Starter' -or
       $Offer.Version -cne $Version -or $Offer.SourceSha -cne $SourceSha -or
       $Offer.Tag -cne ('cafe-github-starter-v'+$Version) -or $Offer.Assets -isnot [hashtable] -or $Offer.Assets.Count -ne 3){
        throw 'Expected independently located immutable Starter metadata.'
    }
    $actual=@{'cafe-starter-runtime.manifest.json'=$Manifest;'cafe-starter-runtime.zip'=$Package;'runtime-proof.jsonl'=$Proof}
    foreach($name in $actual.Keys){
        $m=$Offer.Assets[$name]
        if(-not $m -or $m.Name -cne $name -or $m.Bytes -ne $actual[$name].Length -or
           (& $script:CoreModule {param($bytes) Get-CafeManagedSHA $bytes} $actual[$name]) -cne $m.Sha256){
            throw 'Held Starter artifact differs from the immutable release.'
        }
    }
}

function ConvertFrom-CafeStarterPilotApproval([string]$Coordinates){
    if($Coordinates -cnotmatch '\A([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\|([a-f0-9]{40})\|([a-f0-9]{64})\|([a-f0-9]{64})\|([a-f0-9]{64})\z'){return}
    $v=$Matches[1]
    $a=@{Version=$v;SourceSha=$Matches[2];ManifestSha256=$Matches[3];PackageSha256=$Matches[4];ProofSha256=$Matches[5]}
    try{$null=& $script:CoreModule {param($x) Get-CafeManagedVersion $x} $v;return $a}catch{return}
}
function Assert-CafeStarterPilotBytes($Approval,[string]$Version,[string]$SourceSha,[byte[]]$Manifest,[byte[]]$Package,[byte[]]$Proof){
    if($Approval -isnot [hashtable] -or $Approval.Count -ne 5 -or $Approval.Version -cne $Version -or $Approval.SourceSha -cne $SourceSha){
        throw 'Expected the independently approved exact Starter pilot coordinates.'
    }
    foreach($item in @(@{Name='ManifestSha256';Data=$Manifest},@{Name='PackageSha256';Data=$Package},@{Name='ProofSha256';Data=$Proof})){
        $pin=$Approval[$item.Name]
        if($pin -isnot [string] -or $pin -cnotmatch '\A[a-f0-9]{64}\z' -or
           (& $script:CoreModule {param($b) Get-CafeManagedSHA $b} $item.Data) -cne $pin){
            throw 'Held Starter pilot bytes differ from the independent approval.'
        }
    }
}

function Open-CafeGitHubRuntimeInputs {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home','Starter')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$SourceSha,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256,
        $ImmutableOffer,
        [hashtable]$ApprovedStarterPilot,
        [Collections.Generic.List[IO.FileStream]]$RetainedProofHandles
    )
    # SourceSha must come from the independently authenticated immutable tag,
    # and verifier/root pins from enrollment, not from the downloaded candidate.
    $policy=Get-CafeGitHubRuntimePolicy $Family $Version $MinimumVersion $SourceSha
    if($ApprovedStarterPilot -and (-not $policy.starter -or $ImmutableOffer)){throw 'Starter pilot approval is only for separately staged Starter inputs.'}
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    # On the retained desktop path, transfer the exact proof file handles
    # opened for these verification invocations to the caller's lease set.
    # Staging still disposes its own proof inputs. Verifier/root leases stay
    # local through both gh invocations; never trust caller-supplied handles.
    $proofHandles=$held
    if($PSBoundParameters.ContainsKey('RetainedProofHandles')){
        if($null -eq $RetainedProofHandles -or $policy.starter){throw 'Invalid retained proof lease destination.'}
        $proofHandles=$RetainedProofHandles
    }
    try{
        $null=& $script:TrustModule {
            param($exe,$root,$exeSha,$rootSha,$handles)
            $null=Hold-CafeAttestedInput $exe 'gh.exe' 128MB $exeSha $handles
            $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $rootSha $handles
            $sig=Get-AuthenticodeSignature -LiteralPath $exe
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Trusted GitHub CLI Windows signature required.'}
        } $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $held
        $manifestName=$policy.stem+'.manifest.json'
        $packageName=$policy.stem+'.zip'
        $proofName='runtime-proof.jsonl'
        $manifestPath=Join-Path $ReleaseDirectory $manifestName
        $packagePath=Join-Path $ReleaseDirectory $packageName
        $proofPath=Join-Path $ReleaseDirectory $proofName
        $manifest=Hold-CafeRuntimeFile $manifestPath $manifestName 8KB $proofHandles
        $package=Hold-CafeRuntimeFile $packagePath $packageName 16MB $proofHandles
        $proof=Hold-CafeRuntimeFile $proofPath $proofName 4MB $proofHandles
        $ok=& $script:TrustModule {
            param($exe,$policy,$manifest,$package,$root,$proof,$folder)
            Invoke-CafeRuntimeAttestationVerifierPair $exe $policy $manifest $package $root $proof $folder
        } $VerifierPath $policy $manifestPath $packagePath $TrustedRootPath $proofPath ([IO.Path]::GetDirectoryName($VerifierPath))
        if($ok -isnot [bool] -or -not $ok){throw 'GitHub runtime artifact attestation rejected.'}
        # The same immutable file handles remain open during verification,
        # reading and inventory validation. Never reopen candidate paths after
        # gh succeeds or use the public review receipt as an authorization.
        $manifestBytes=Get-CafeRuntimeBytes $manifest
        $packageBytes=Get-CafeRuntimeBytes $package
        $proofBytes=Get-CafeRuntimeBytes $proof
        $manifest.Position=0;$package.Position=0;$proof.Position=0
        if($policy.starter){
            if($ApprovedStarterPilot){
                Assert-CafeStarterPilotBytes $ApprovedStarterPilot $Version $SourceSha $manifestBytes $packageBytes $proofBytes
            }else{
                Assert-CafeStarterImmutableBytes $ImmutableOffer $Version $SourceSha $manifestBytes $packageBytes $proofBytes
            }
        }
        $payload=if($policy.starter){
            Read-CafeGitHubStarterCandidateInventory $manifestBytes $packageBytes $Version
        }else{Assert-CafeRuntimeInventory $manifestBytes $packageBytes $policy $Version}
        [pscustomobject]@{Family=$Family;Version=$Version;SourceSha=$SourceSha
            ManifestBytes=$manifestBytes;PackageBytes=$packageBytes;ProofBytes=$proofBytes;Payload=$payload}
    }finally{foreach($handle in $held){$handle.Dispose()}}
}
function Open-CafeVerifiedImmutableStarterInputs {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    # Review only. The new Starter-native controller protocol and separate
    # protected first enrollment must exist before any executable can switch.
    $offer=Resolve-CafeImmutableGitHubRuntime -Family Starter -Version $Version -MinimumVersion $MinimumVersion
    $verified=Open-CafeGitHubRuntimeInputs -Family Starter -SourceSha $offer.SourceSha -ImmutableOffer $offer @PSBoundParameters
    return $verified
}

function Test-CafeGitHubStarterRelease {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    # Review only. The new Starter-native controller protocol and separate
    # protected first enrollment must exist before any executable can switch.
    $verified=Open-CafeVerifiedImmutableStarterInputs @PSBoundParameters
    [pscustomobject]@{Status='VerifiedStarterReviewNotActivated';Family=$verified.Family;Version=$verified.Version;SourceSha=$verified.SourceSha}
}

function Test-CafeGitHubRuntimeRelease {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$SourceSha,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    $verified=Open-CafeGitHubRuntimeInputs @PSBoundParameters
    [pscustomobject]@{Status='VerifiedReviewOnly';Family=$verified.Family;Version=$verified.Version;SourceSha=$verified.SourceSha}
}

function Save-CafeGitHubRuntimeReviewStage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$SourceSha,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256,
        [Parameter(Mandatory)][string]$ReviewDirectory
    )
    Save-CafeGitHubRuntimeStageInternal $PSBoundParameters $ReviewDirectory $false
}
function Save-CafeGitHubRuntimePilotSlot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$SourceSha,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256,
        [Parameter(Mandatory)][string]$ReviewDirectory
    )
    Save-CafeGitHubRuntimeStageInternal $PSBoundParameters $ReviewDirectory $true
}

function Test-CafeGitHubRuntimePilotSlot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$SourceSha,
        [Parameter(Mandatory)][string]$SlotDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256

    )
    $slot=Get-CafeGitHubPilotPath $SlotDirectory -Slot
    $verify=@{ReleaseDirectory=$slot}
    foreach($name in $PSBoundParameters.Keys){
        if($name -cne 'SlotDirectory'){$verify[$name]=$PSBoundParameters[$name]}
    }
    $inputs=Open-CafeGitHubRuntimeInputs @verify
    $policy=Get-CafeGitHubRuntimePolicy $Family $Version $MinimumVersion $SourceSha
    if([IO.Path]::GetFileName($slot) -cne ($policy.stem+'-'+$Version)){throw 'Wrong GitHub pilot slot path.'}
    Assert-CafeGitHubMaterializedPayload $slot $inputs $policy
    [pscustomobject]@{Status='ProofVerifiedSlotNotActivated';Family=$Family;Version=$Version;SourceSha=$SourceSha}
}
function Assert-CafeGitHubMaterializedPayload([string]$Directory,$Inputs,$Policy) {
    $expected=@(($Policy.stem+'.manifest.json'),($Policy.stem+'.zip'),'runtime-proof.jsonl')+@($Inputs.Payload.Keys)
    $entries=@([IO.Directory]::EnumerateFileSystemEntries($Directory))
    if($entries.Count -ne $expected.Count){throw 'Unexpected GitHub slot inventory.'}
    foreach($entry in $entries){
        if([IO.Path]::GetFileName($entry) -cnotin $expected){throw 'Unexpected GitHub slot entry.'}
    }
    foreach($name in $Inputs.Payload.Keys){
        $safe=& $script:TrustModule {param($p,$n) Assert-CafeAttestedInput $p $n} (Join-Path $Directory $name) $name
        $handle=[IO.FileStream]::new($safe,'Open','Read','Read')
        try {
            $expectedBytes=[byte[]]$Inputs.Payload[$name]
            if($handle.Length -ne $expectedBytes.Length){throw 'GitHub slot payload size mismatch.'}
            $actual=Get-CafeRuntimeBytes $handle
            $same=& $script:CoreModule {
                param([byte[]]$a,[byte[]]$b)
                return ((Get-CafeManagedSHA $a) -ceq (Get-CafeManagedSHA $b))
            } $actual $expectedBytes
            if(-not $same){throw 'GitHub slot payload hash mismatch.'}
        }finally{$handle.Dispose()}
    }
}

function Get-CafeGitHubPilotPath([string]$Path,[switch]$Slot) {
    $root=& $script:CoreModule {param($p) Get-CafeManagedRoot $p} $Path
    $container=if($Slot){[IO.Path]::GetDirectoryName($root)}else{$root}
    if([IO.Path]::GetFileName($container) -cnotmatch '\ACafeGitHubStage-[a-f0-9]{32}\z'){
        throw 'Use an isolated Cafe GitHub review directory.'
    }
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $profile){throw 'Cannot locate the installed Cafe profile.'}
    $live=(Join-Path $profile 'CafeLauncher').TrimEnd('\')
    if($root.Equals($live,[StringComparison]::OrdinalIgnoreCase) -or
       $root.StartsWith($live+'\',[StringComparison]::OrdinalIgnoreCase)){
        throw 'Review staging is not allowed in the installed Cafe store.'
    }
    return $root
}

function Save-CafeGitHubRuntimeStageInternal($Parameters,[string]$ReviewDirectory,[bool]$Materialize) {
    # The pilot can prepare an exact slot but cannot select an installed version or create legacy signatures.
    $root=Get-CafeGitHubPilotPath $ReviewDirectory
    $verifyArgs=@{}
    foreach($name in $Parameters.Keys){
        if($name -cne 'ReviewDirectory'){$verifyArgs[$name]=$Parameters[$name]}
    }
    $inputs=Open-CafeGitHubRuntimeInputs @verifyArgs
    Write-CafeVerifiedRuntimeStage $root $inputs $verifyArgs $Materialize
}

function Write-CafeVerifiedRuntimeStage([string]$root,$inputs,[hashtable]$verifyArgs,[bool]$Materialize) {
    $policy=Get-CafeGitHubRuntimePolicy $inputs.Family $inputs.Version $verifyArgs.MinimumVersion $inputs.SourceSha
    $target=Join-Path $root ($policy.stem+'-'+$inputs.Version)
    if(Test-Path -LiteralPath $target){throw 'The review stage already exists.'}
    $temporary=Join-Path $root ('.candidate-'+[guid]::NewGuid().ToString('N'))
    $copies=@{}
    $copies[$policy.stem+'.manifest.json']=$inputs.ManifestBytes
    $copies[$policy.stem+'.zip']=$inputs.PackageBytes
    $copies['runtime-proof.jsonl']=$inputs.ProofBytes
    if($Materialize){foreach($name in $inputs.Payload.Keys){$copies[$name]=$inputs.Payload[$name]}}
    $created=$false
    try{
        if(Test-Path -LiteralPath $temporary){throw 'Unexpected review scratch path.'}
        $null=[IO.Directory]::CreateDirectory($temporary)
        $created=$true
        foreach($name in $copies.Keys){
            $file=Join-Path $temporary $name
            $expected=[byte[]]$copies[$name]
            $stream=[IO.FileStream]::new($file,'CreateNew','Write','None')
            try{$stream.Write($expected,0,$expected.Length);$stream.Flush($true)}
            finally{$stream.Dispose()}
        }
        # Re-open the entire copied artifact set under the same independently
        # supplied policy. This catches damaged copies before atomic publication.
        $verifyArgs.ReleaseDirectory=$temporary
        $checked=Open-CafeGitHubRuntimeInputs @verifyArgs
        foreach($field in @('ManifestBytes','PackageBytes','ProofBytes')){
            $same=& $script:CoreModule {
                param([byte[]]$a,[byte[]]$b)
                return ($a.Length -eq $b.Length -and (Get-CafeManagedSHA $a) -ceq (Get-CafeManagedSHA $b))
            } $inputs.$field $checked.$field
            if(-not $same){throw 'Copied GitHub stage differs from verified inputs.'}
        }
        & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory} $temporary
        if($Materialize){Assert-CafeGitHubMaterializedPayload $temporary $checked $policy}
        [IO.Directory]::Move($temporary,$target)
        $temporary=$null
        $status=if($Materialize){'ProofVerifiedSlotNotActivated'}else{'ProofVerifiedStagedNotActivated'}
        [pscustomobject]@{Status=$status;Family=$inputs.Family;Version=$inputs.Version;SourceSha=$inputs.SourceSha;Directory=$target}
    }finally{
        if($created -and $temporary -and [IO.Directory]::Exists($temporary)){
            try{
                & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory} $temporary
                foreach($name in $copies.Keys){
                    $item=Join-Path $temporary $name
                    try{
                        & $script:CoreModule {param($p) Assert-CafeManagedPath $p -MayBeMissing} $item
                        [IO.File]::Delete($item)
                    }catch{}
                }
                [IO.Directory]::Delete($temporary,$false)
            }catch{}
        }
    }
}

function Test-CafePublishedGitHubRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    $published=Open-CafePublishedGitHubRuntimeInputs $PSBoundParameters
    $approved=$published.Inputs
    [pscustomobject]@{Status='PublishedProofVerifiedNotInstalled';Family=$Family;Version=$Version;SourceSha=$approved.SourceSha;Tag=$published.Tag}
}

function Save-CafePublishedGitHubRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    # No path, source commit or payload definition is accepted from the
    # candidate. Verification precedes any change to the user's filesystem.
    $published=Open-CafePublishedGitHubRuntimeInputs $PSBoundParameters
    $root=Get-CafePublishedRuntimeIntakeRoot $Family
    $slot=Write-CafeVerifiedRuntimeStage $root $published.Inputs $published.Verify $true
    [pscustomobject]@{Status='PublishedProofStagedNotInstalled';Family=$slot.Family;Version=$slot.Version;SourceSha=$slot.SourceSha;Directory=$slot.Directory;Tag=$published.Tag}
}

function Save-CafeGitHubHomeFirstInstallRuntime {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # Explicit first install only. Rely on the exact production-workflow
    # attestation for an independently approved source, not on PR proofs or
    # an unreviewed release listing. Normal update discovery is not changed.
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $profile -or $env:LOCALAPPDATA -ine $profile){return 'NotAuthorized'}
    $trust=Join-Path $profile 'CafeLauncher\GitHubTrust\Home'
    $verify=@{Family='Home';Version=$Version;MinimumVersion=$MinimumVersion;SourceSha=$ApprovedSourceSha;
        ReleaseDirectory=$ReleaseDirectory;VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
        IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
    $verified=Open-CafeGitHubRuntimeInputs @verify
    if(-not $PSCmdlet.ShouldProcess('Home Agent runtime','Stage the exact GitHub-verified first install without enabling updates')){return 'NotAuthorized'}
    $root=Get-CafePublishedRuntimeIntakeRoot 'Home'
    $target=Join-Path $root ('cafe-home-runtime-'+$Version)
    if([IO.Directory]::Exists($target)){
        $previous=$verify.Clone()
        $previous.ReleaseDirectory=$target
        $checked=Open-CafeGitHubRuntimeInputs @previous
        $policy=Get-CafeGitHubRuntimePolicy 'Home' $Version $MinimumVersion $ApprovedSourceSha
        Assert-CafeGitHubMaterializedPayload $target $checked $policy
        foreach($field in @('ManifestBytes','PackageBytes')){
            $same=& $script:CoreModule {
                param([byte[]]$a,[byte[]]$b)
                return ($a.Length -eq $b.Length -and (Get-CafeManagedSHA $a) -ceq (Get-CafeManagedSHA $b))
            } $verified.$field $checked.$field
            if(-not $same){throw 'The existing first-install slot is not the approved runtime. Nothing was replaced.'}
        }
    }else{
        $result=Write-CafeVerifiedRuntimeStage $root $verified $verify $true
        if($result.Status -cne 'ProofVerifiedSlotNotActivated' -or $result.Directory -ine $target){throw 'First-install runtime verification did not complete.'}
    }
    return [pscustomobject]@{Status='FirstInstallRuntimeStagedNotActivated';Version=$Version;SourceSha=$ApprovedSourceSha}
}

function Open-CafePublishedGitHubRuntimeInputs($Parameters) {
    $family=$Parameters.Family
    $published=Resolve-CafeImmutableGitHubRuntime -Family $family -Version $Parameters.Version -MinimumVersion $Parameters.MinimumVersion
    $verify=@{SourceSha=$published.SourceSha}
    foreach($name in $Parameters.Keys){$verify[$name]=$Parameters[$name]}
    $approved=Open-CafeGitHubRuntimeInputs @verify
    $stem='cafe-'+$family.ToLowerInvariant()+'-runtime'
    $items=@{'runtime-proof.jsonl'=$approved.ProofBytes}
    $items[$stem+'.manifest.json']=$approved.ManifestBytes
    $items[$stem+'.zip']=$approved.PackageBytes
    foreach($name in $items.Keys){
        $bytes=[byte[]]$items[$name]
        $asset=$published.Assets[$name]
        $digest=& $script:CoreModule {param($b) Get-CafeManagedSHA $b} $bytes
        if($bytes.Length -ne $asset.Bytes -or $digest -cne $asset.Sha256){throw 'Verified file differs from the immutable release asset.'}
    }
    [pscustomobject]@{Inputs=$approved;Tag=$published.Tag;Verify=$verify}
}


function Open-CafePublishedGitHubRuntimeSlot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    # The controller must obtain ApprovedSourceSha from its enrolled local
    # authority, never the payload, a pending slot, or task arguments.
    $policy=Get-CafeGitHubRuntimePolicy $Family $Version $MinimumVersion $ApprovedSourceSha
    $root=Get-CafePublishedRuntimeIntakeRoot $Family -ReadOnly
    $slot=& $script:CoreModule {param($p) Get-CafeManagedRoot $p} (Join-Path $root ($policy.stem+'-'+$Version))
    $verify=@{ReleaseDirectory=$slot;SourceSha=$ApprovedSourceSha}
    foreach($name in $PSBoundParameters.Keys){
        if($name -cne 'ApprovedSourceSha'){$verify[$name]=$PSBoundParameters[$name]}
    }
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    $success=$false
    try{
        # Hold the retained proofs and every executable input against writes
        # and deletion before probing. The caller owns these handles through
        # process startup/health; no approval token or unheld path is returned.

        $null=Hold-CafeRuntimeFile (Join-Path $slot 'cafe.bat') 'cafe.bat' 16MB $held
        $agent=$null
        if(-not $policy.core){
            $agent=Join-Path $slot 'HomeRemote.ps1'
            $null=Hold-CafeRuntimeFile $agent 'HomeRemote.ps1' 16MB $held
        }
        # The materialized payloads are already held before either proof runs.
        # Open the proof inputs just once, retain those exact handles, then
        # independently recheck the materialized paths against verified bytes.
        $inputs=Open-CafeGitHubRuntimeInputs @verify -RetainedProofHandles $held
        Assert-CafeGitHubMaterializedPayload $slot $inputs $policy
        # Derive the handoff pin from the authenticated archive, not a loose
        # launch-time path or a value supplied by the remote dashboard.
        $launcherSha=& $script:CoreModule {param([byte[]]$b) Get-CafeManagedSHA $b} ([byte[]]$inputs.Payload['cafe.bat'])
        $result=[pscustomobject]@{
            Status='RetainedProofVerifiedHeld'
            LauncherSha256=$launcherSha
            Family=$Family; Version=$Version; SourceSha=$ApprovedSourceSha
            AgentPath=$agent; LauncherPath=(Join-Path $slot 'cafe.bat')
            Handles=$held.AsReadOnly()
        }
        $result|Add-Member -MemberType ScriptMethod -Name Dispose -Value {
            foreach($handle in $this.Handles){$handle.Dispose()}
        }
        $success=$true
        return $result
    }finally{if(-not $success){foreach($handle in $held){$handle.Dispose()}}}
}

function Get-CafePublishedRuntimeIntakeRoot([string]$Family,[switch]$ReadOnly) {
    # A separate intake store: never overlap the active legacy installation.
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $profile){throw 'Cannot locate the installed Cafe profile.'}
    $root=& $script:CoreModule {param($p) Get-CafeManagedRoot $p} $profile
    foreach($name in @('CafeLauncher','GitHubRuntimeIntake',$Family)){
        $next=Join-Path $root $name
        & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $next
        if(-not [IO.Directory]::Exists($next)){if($ReadOnly){throw 'Published Cafe runtime intake is absent.'};$null=[IO.Directory]::CreateDirectory($next)}
        $root=& $script:CoreModule {param($p) Get-CafeManagedRoot $p} $next
    }
    return $root
}
function Read-CafeGitHubUpdateAsset([uri]$Uri,[long]$Length,[ValidateSet('Core','Home','Starter','HomeController')][string]$Family) {
    $kind=$Family.ToLowerInvariant()
    $pathPattern=if($Family -ceq 'HomeController'){
        '\A/fabjoncela/Cs-script/releases/download/cafe-github-home-controller-v\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}/(?:CafeManagedUpdateHost\.exe|controller-proof\.jsonl|CafeHomeControllerMaintenanceHelper\.exe|controller-maintenance-helper-proof\.jsonl)\z'
    }else{'\A/fabjoncela/Cs-script/releases/download/cafe-github-'+$kind+'-v[0-9.]+/(?:cafe-'+$kind+'-runtime\.(?:manifest\.json|zip)|runtime-proof\.jsonl)\z'}
    if($Length -lt 1 -or $Length -gt 16MB -or $Uri.Scheme -cne 'https' -or
       -not $Uri.IsDefaultPort -or $Uri.UserInfo -or $Uri.Host -cne 'github.com' -or $Uri.Query -or $Uri.Fragment -or
       $Uri.AbsolutePath -cnotmatch $pathPattern){
        throw 'Unexpected update download target.'
    }
    $url=$Uri
    for($hop=0;$hop -lt 3;$hop++){
        if($url.Scheme -cne 'https' -or -not $url.IsDefaultPort -or $url.UserInfo -or $url.Fragment -or
           $url.Host -cnotin @('github.com','release-assets.githubusercontent.com','objects.githubusercontent.com')){
            throw 'Update redirected outside the GitHub release service.'
        }
        if($hop -gt 0 -and $url.Host -ceq 'github.com'){throw 'Unexpected repository redirect.'}
        $request=[Net.HttpWebRequest]::Create($url)
        $request.AllowAutoRedirect=$false
        $request.UserAgent='CafeManaged'+$Family+'Update'
        $request.Timeout=12000
        $request.ReadWriteTimeout=12000
        $response=$request.GetResponse()
        try{
            $status=[int]$response.StatusCode
            if($status -cin @(301,302,303,307,308)){
                $next=[uri]$response.Headers['Location']
                if(-not $next -or -not $next.IsAbsoluteUri){throw 'Update redirect must be an absolute GitHub URL.'}
                $url=$next
                continue
            }
            if($status -ne 200 -or ($response.ContentLength -ge 0 -and $response.ContentLength -ne $Length)){throw 'Unexpected update response.'}
            $stream=$response.GetResponseStream()
            try{
                $data=[byte[]]::new([int]$Length)
                $deadline=[Diagnostics.Stopwatch]::StartNew()
                for($offset=0;$offset -lt $data.Length;$offset+=$n){
                    if($deadline.ElapsedMilliseconds -gt 30000){throw 'Update download timed out.'}
                    $n=$stream.Read($data,$offset,[Math]::Min(65536,$data.Length-$offset))
                    if($n -le 0){throw 'Truncated update asset.'}
                }
                if($stream.ReadByte() -ne -1){throw 'Unexpected bytes after update asset.'}
                return ,$data
            }finally{$stream.Dispose()}
        }finally{$response.Dispose()}
    }
    throw 'Too many release asset redirects.'
}

function Save-CafeImmutableStarterFirstInputs($Boot,[string]$Scratch,[scriptblock]$Eligible){
    # Preparation into a disposable empty scratch directory only; no enrollment or consent is created.
    $names=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl')
    & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory} $Scratch
    if(@([IO.Directory]::EnumerateFileSystemEntries($Scratch)|Select-Object -First 1).Count -or -not (& $Eligible)){return}
    $offer=Find-CafeGitHubStarterUpdate -CurrentVersion '2026.12.23.1'
    if(-not $offer -or -not (& $Eligible)){return}
    foreach($name in $names){
        $asset=$offer.Assets[$name]
        $bytes=Read-CafeGitHubUpdateAsset $asset.Uri $asset.Bytes Starter
        $sha=& $script:CoreModule {param($b) Get-CafeManagedSHA $b} $bytes
        if($sha -cne $asset.Sha256 -or -not (& $Eligible)){return}
        $stream=[IO.FileStream]::new((Join-Path $Scratch $name),'CreateNew','Write','None')
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    }
    $result=Open-CafeVerifiedImmutableStarterInputs -Version $offer.Version -MinimumVersion '2026.12.23.1' -ReleaseDirectory $Scratch -VerifierPath $Boot.verifierPath -TrustedRootPath $Boot.rootPath -IndependentVerifierSha256 $Boot.verifier -IndependentRootSha256 $Boot.root
    if($result -and $result.SourceSha -ceq $offer.SourceSha -and (& $Eligible)){
        return (& $script:CoreModule {
            param($v)
            [pscustomobject]@{Version=$v.Version;SourceSha=$v.SourceSha;ManifestSha=(Get-CafeManagedSHA $v.ManifestBytes);
                PackageSha=(Get-CafeManagedSHA $v.PackageBytes);ProofSha=(Get-CafeManagedSHA $v.ProofBytes);SeedSha=(Get-CafeManagedSHA $v.Payload['CafeHomeStartBroker.exe'])}
        } $result)
    }
}

function Get-CafeStarterAcceptedEntropy([string]$Root,$Boot,[string]$Version){
    return ,[Text.UTF8Encoding]::new($false,$true).GetBytes(('CafeStarterImmutableAccepted-v1|{0}|{1}|{2}|{3}' -f
        $Root.ToUpperInvariant(),$Boot.owner,$Boot.controller,$Version))
}

function Write-CafeStarterAcceptedCoordinates([string]$Directory,[string]$Root,$Boot,$Verified){
    if(-not $Verified -or $Verified.Family -cne 'Starter' -or $Verified.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Boot.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Boot.controller -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid Starter proof acceptance.'}
    $null=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $Verified.Version
    $row=& $script:CoreModule {
        param($b,$v)
        return [ordered]@{schema=1;scope='CafeStarterImmutableAccepted';owner=$b.owner;controller=$b.controller;version=$v.Version;source=$v.SourceSha;
            manifest=(Get-CafeManagedSHA $v.ManifestBytes);package=(Get-CafeManagedSHA $v.PackageBytes);proof=(Get-CafeManagedSHA $v.ProofBytes)}
    } $Boot $Verified
    Add-Type -AssemblyName System.Security
    $raw=[Text.UTF8Encoding]::new($false,$true).GetBytes((ConvertTo-Json -InputObject $row -Compress))
    try{$bytes=[Security.Cryptography.ProtectedData]::Protect($raw,(Get-CafeStarterAcceptedEntropy $Root $Boot $Verified.Version),[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    finally{[Array]::Clear($raw,0,$raw.Length)}
    $out=[IO.FileStream]::new((Join-Path $Directory 'starter-accepted.v1'),'CreateNew','Write','None')
    try{$out.Write($bytes,0,$bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
}

function Open-CafePreviouslyAcceptedStarterInputs([string]$Root,[string]$Version,[string]$ExpectedSource,[string]$Directory,$Boot){
    # A successful online immutable/provenance check recorded these exact
    # bytes in protected installed state. Offline boot/recovery authenticates
    # the held bytes against those coordinates, never against network data.
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $null=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $Version
        if($Directory -ine (Join-Path $Root ('slots\'+$Version)) -or $ExpectedSource -cnotmatch '\A[a-f0-9]{40}\z'){return}
        $manifest=Hold-CafeRuntimeFile (Join-Path $Directory 'cafe-starter-runtime.manifest.json') 'cafe-starter-runtime.manifest.json' 8KB $held
        $package=Hold-CafeRuntimeFile (Join-Path $Directory 'cafe-starter-runtime.zip') 'cafe-starter-runtime.zip' 16MB $held
        $proof=Hold-CafeRuntimeFile (Join-Path $Directory 'runtime-proof.jsonl') 'runtime-proof.jsonl' 4MB $held
        $receipt=Hold-CafeRuntimeFile (Join-Path $Directory 'starter-accepted.v1') 'starter-accepted.v1' 12KB $held
        Add-Type -AssemblyName System.Security
        $plain=[Security.Cryptography.ProtectedData]::Unprotect((Get-CafeRuntimeBytes $receipt),(Get-CafeStarterAcceptedEntropy $Root $Boot $Version),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $m=Get-CafeRuntimeBytes $manifest;$p=Get-CafeRuntimeBytes $package;$b=Get-CafeRuntimeBytes $proof
        try{
            $current=& $script:CoreModule {
                param($r,$v,$s,$m,$p,$b)
                [ordered]@{schema=1;scope='CafeStarterImmutableAccepted';owner=$r.owner;controller=$r.controller;version=$v;source=$s;
                    manifest=(Get-CafeManagedSHA $m);package=(Get-CafeManagedSHA $p);proof=(Get-CafeManagedSHA $b)}
            } $Boot $Version $ExpectedSource $m $p $b
            if((ConvertTo-Json -InputObject $current -Compress) -cne [Text.UTF8Encoding]::new($false,$true).GetString($plain)){return}
        }finally{[Array]::Clear($plain,0,$plain.Length)}
        return [pscustomobject]@{Family='Starter';Version=$Version;SourceSha=$ExpectedSource;ManifestBytes=$m;PackageBytes=$p;ProofBytes=$b;
            Payload=(Read-CafeGitHubStarterCandidateInventory $m $p $Version)}
    }catch{return}
    finally{foreach($h in $held){$h.Dispose()}}
}

function Open-CafeCommittedStarterRuntimeSlot([string]$Root,[string]$Version,[string]$Floor,$Boot,[string]$ExpectedSource) {
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    $keep=$false
    try{
        $fixed=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $Version
        $slot=Join-Path $Root ('slots\'+$Version)
        $names=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','starter-accepted.v1','CafeHomeStartBroker.exe')
        $entries=@([IO.Directory]::EnumerateFileSystemEntries($slot)|Select-Object -First 6|ForEach-Object {[IO.Path]::GetFileName($_)})
        if($entries.Count -ne $names.Count -or @($entries|Where-Object {$_ -cnotin $names}).Count){return}
        foreach($name in $names){
            $file=Join-Path $slot $name
            & $script:CoreModule {param($p) Assert-CafeManagedPath $p} $file
            $handles.Add([IO.FileStream]::new($file,'Open','Read','Read'))
        }
        $candidate=Open-CafePreviouslyAcceptedStarterInputs $Root $Version $ExpectedSource $slot $Boot
        if(-not $candidate -or $candidate.Version -cne $Version){return}
        $exe=$handles[$handles.Count-1]
        $digest=& $script:CoreModule {
            param($f,$b)
            if($f.Length -gt 12MB -or $f.Length -lt 128){return}
            $a=Get-CafeManagedSHA (Read-CafeManagedExactStream $f ([int]$f.Length))
            $f.Position=0
            if($a -ceq (Get-CafeManagedSHA $b)){return $a}
        } $exe $candidate.Payload['CafeHomeStartBroker.exe']
        if(-not $digest){return}
        $keep=$true
        $out=[pscustomobject]@{Status='RetainedStarterProofVerifiedHeld';Family='Starter';Protocol='VerifiedHomeStarterHostV1';Version=$Version;
            SourceSha=$candidate.SourceSha;Exe=$exe;ExeSha=$digest;Handles=$handles}
        $out|Add-Member ScriptMethod Dispose {foreach($h in $this.Handles){$h.Dispose()}}
        return $out
    }catch{return}
    finally{if(-not $keep){foreach($h in $handles){$h.Dispose()}}}
}

function Save-CafeCommittedStarterUpdateCandidate([string]$Root,[string]$High,$Boot,[scriptblock]$Eligible,[switch]$ReportNoCandidate){
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if($Root -ine (Join-Path $local 'CafeLauncher\Managed\HomeStarter') -or -not (& $Eligible)){return}
    $slots=Join-Path $Root 'slots'
    & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory} $slots
    $offer=Find-CafeGitHubStarterUpdate -CurrentVersion $High
    if(-not (& $Eligible)){return}
    if(-not $offer){
        if($ReportNoCandidate){return 'UpToDate'}
        return
    }
    $slot=Join-Path $slots $offer.Version
    & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $slot
    if(-not [IO.Directory]::Exists($slot)){
        $scratch=Join-Path $slots ('.starter-download-'+[guid]::NewGuid().ToString('N'))
        $names=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','CafeHomeStartBroker.exe','starter-accepted.v1')
        if([IO.Directory]::Exists($scratch) -or [IO.File]::Exists($scratch)){return}
        $null=[IO.Directory]::CreateDirectory($scratch)
        try{
            foreach($name in $names[0..2]){
                $asset=$offer.Assets[$name]
                $bytes=Read-CafeGitHubUpdateAsset $asset.Uri $asset.Bytes Starter
                $sha=& $script:CoreModule {param($b) Get-CafeManagedSHA $b} $bytes
                if($sha -cne $asset.Sha256 -or -not (& $Eligible)){return}
                $f=[IO.FileStream]::new((Join-Path $scratch $name),'CreateNew','Write','None')
                try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
            }
            $proof=Open-CafeVerifiedImmutableStarterInputs -Version $offer.Version -MinimumVersion $High -ReleaseDirectory $scratch -VerifierPath $Boot.verifierPath -TrustedRootPath $Boot.rootPath -IndependentVerifierSha256 $Boot.verifier -IndependentRootSha256 $Boot.root
            if(-not $proof -or $proof.SourceSha -cne $offer.SourceSha -or -not (& $Eligible)){return}
            $bytes=$proof.Payload['CafeHomeStartBroker.exe']
            $f=[IO.FileStream]::new((Join-Path $scratch $names[3]),'CreateNew','Write','None')
            try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
            Write-CafeStarterAcceptedCoordinates $scratch $Root $Boot $proof
            if(-not (& $Eligible)){return}
            [IO.Directory]::Move($scratch,$slot)
        }finally{
            if([IO.Directory]::Exists($scratch)){
                foreach($name in $names){$path=Join-Path $scratch $name;if([IO.File]::Exists($path)){[IO.File]::Delete($path)}}
                [IO.Directory]::Delete($scratch)
            }
        }
    }
    $result=Open-CafeCommittedStarterRuntimeSlot $Root $offer.Version $High $Boot $offer.SourceSha
    if($result -and ($result.SourceSha -cne $offer.SourceSha -or -not (& $Eligible))){$result.Dispose();return}
    return $result
}

function Save-CafeGitHubUpdateCandidate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
          [Parameter(Mandatory)][string]$CurrentVersion,
          [Parameter(Mandatory)][string]$VerifierPath,
          [Parameter(Mandatory)][string]$TrustedRootPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256)
    $offer=if($Family -ceq 'Core'){Find-CafeGitHubCoreUpdate -HighWaterVersion $CurrentVersion}
           else{Find-CafeGitHubHomeUpdate -CurrentVersion $CurrentVersion}
    if(-not $offer){return 'UpToDate'}
    $root=Get-CafePublishedRuntimeIntakeRoot $Family
    $kind=$Family.ToLowerInvariant()
    $stem='cafe-'+$kind+'-runtime'
    $names=@(($stem+'.manifest.json'), ($stem+'.zip'), 'runtime-proof.jsonl')
    $slot=Join-Path $root ($stem+'-'+$offer.Version)
    $trust=@{Family=$Family;Version=$offer.Version;MinimumVersion=$CurrentVersion;VerifierPath=$VerifierPath;
             TrustedRootPath=$TrustedRootPath;IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
    & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $slot
    if([IO.Directory]::Exists($slot)){
        $metadata=Test-CafePublishedGitHubRuntime @trust -ReleaseDirectory $slot
        if($metadata.Status -cne 'PublishedProofVerifiedNotInstalled' -or $metadata.SourceSha -cne $offer.SourceSha){throw 'Existing slot is not the selected immutable release.'}
    }else{
        $scratch=Join-Path $root ('.'+$kind+'-download-'+[guid]::NewGuid().ToString('N'))
        & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $scratch
        if([IO.Directory]::Exists($scratch) -or [IO.File]::Exists($scratch)){throw 'Update download directory already exists.'}
        $null=[IO.Directory]::CreateDirectory($scratch)
        try{
            foreach($name in $names){
                $asset=$offer.Assets[$name]
                $bytes=Read-CafeGitHubUpdateAsset $asset.Uri $asset.Bytes $Family
                $hash=& $script:CoreModule {param([byte[]]$b) Get-CafeManagedSHA $b} $bytes
                if($bytes.Length -ne $asset.Bytes -or $hash -cne $asset.Sha256){throw 'Download differs from the immutable release.'}
                $file=[IO.FileStream]::new((Join-Path $scratch $name),'CreateNew','Write','None')
                try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
            }
            $staged=Save-CafePublishedGitHubRuntime @trust -ReleaseDirectory $scratch
            if($staged.Status -cne 'PublishedProofStagedNotInstalled' -or $staged.SourceSha -cne $offer.SourceSha -or $staged.Directory -ine $slot){throw 'Wrong staged Cafe runtime.'}
        }finally{
            & $script:CoreModule {param($p) Assert-CafeManagedPath $p -Directory} $scratch
            foreach($name in $names){
                $leaf=Join-Path $scratch $name
                & $script:CoreModule {param($p) Assert-CafeManagedPath $p -MayBeMissing} $leaf
                [IO.File]::Delete($leaf)
            }
            [IO.Directory]::Delete($scratch,$false)
        }
    }
    Open-CafePublishedGitHubRuntimeSlot @trust -ApprovedSourceSha $offer.SourceSha
}

function Save-CafeGitHubHomeUpdateCandidate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$CurrentVersion,
          [Parameter(Mandatory)][string]$VerifierPath,
          [Parameter(Mandatory)][string]$TrustedRootPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256)
    Save-CafeGitHubUpdateCandidate -Family Home @PSBoundParameters
}

function Save-CafeGitHubCoreUpdateCandidate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HighWaterVersion,
          [Parameter(Mandatory)][string]$VerifierPath,
          [Parameter(Mandatory)][string]$TrustedRootPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256)
    # Only an independently enrolled future core controller may supply trust
    # and the version floor. Intake never launches or changes the live route.
    Save-CafeGitHubUpdateCandidate -Family Core -CurrentVersion $HighWaterVersion -VerifierPath $VerifierPath -TrustedRootPath $TrustedRootPath -IndependentVerifierSha256 $IndependentVerifierSha256 -IndependentRootSha256 $IndependentRootSha256
}

Export-ModuleMember -Function Test-CafeGitHubStarterRelease,Save-CafeGitHubCoreUpdateCandidate,Save-CafeGitHubHomeUpdateCandidate,Save-CafeGitHubHomeFirstInstallRuntime,Test-CafeGitHubRuntimeRelease,Save-CafeGitHubRuntimeReviewStage,Save-CafeGitHubRuntimePilotSlot,Test-CafeGitHubRuntimePilotSlot,Test-CafePublishedGitHubRuntime,Save-CafePublishedGitHubRuntime,Open-CafePublishedGitHubRuntimeSlot
