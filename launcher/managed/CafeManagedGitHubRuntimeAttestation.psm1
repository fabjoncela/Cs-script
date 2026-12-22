#Requires -Version 5.1
# Review-only verification boundary. Does not install, stage into a live store,
# select a release, change trust, launch a payload, or register a task.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Repository='fabjoncela/Cs-script'
$script:Workflow='.github/workflows/cafe-managed-github-release.yml'
$script:TrustModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:CoreModule=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking

function Get-CafeGitHubRuntimePolicy {
    param([ValidateSet('Core','Home')][string]$Family,[string]$Version,[string]$MinimumVersion,[string]$SourceSha)
    $order=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $Version
    if($MinimumVersion){
        $minimum=& $script:CoreModule {param($v) Get-CafeManagedVersion $v} $MinimumVersion
        if($order -le $minimum){throw 'GitHub release is not newer than the trusted high-water version.'}
    }
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected exact release source commit.'}
    $kind=if($Family -ceq 'Core'){'core'}elseif($Family -ceq 'Home'){'home'}else{throw 'Unexpected runtime family.'}
    [pscustomobject]@{repository=$script:Repository;workflow=$script:Workflow;sourceRef=('refs/tags/cafe-github-'+$kind+'-v'+$Version);sourceSha=$SourceSha;signerSha=$SourceSha;stem=('cafe-'+$kind+'-runtime');core=($kind -ceq 'core')}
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
        $null=Read-CafeManagedPackage $p $meta
    } $Manifest $Package $Policy.core $Version
}
function Open-CafeGitHubRuntimeInputs {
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
    # SourceSha must come from the independently authenticated immutable tag,
    # and verifier/root pins from enrollment, not from the downloaded candidate.
    $policy=Get-CafeGitHubRuntimePolicy $Family $Version $MinimumVersion $SourceSha
    $held=[Collections.Generic.List[IO.FileStream]]::new()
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
        $manifest=Hold-CafeRuntimeFile $manifestPath $manifestName 8KB $held
        $package=Hold-CafeRuntimeFile $packagePath $packageName 16MB $held
        $proof=Hold-CafeRuntimeFile $proofPath $proofName 4MB $held
        foreach($asset in @($manifestPath,$packagePath)){
            $ok=& $script:TrustModule {
                param($exe,$policy,$asset,$root,$proof,$folder)
                Invoke-CafeAttestationVerifier $exe (Get-CafeAttestationArguments $policy $asset $root $proof) $folder
            } $VerifierPath $policy $asset $TrustedRootPath $proofPath ([IO.Path]::GetDirectoryName($VerifierPath))
            if(-not $ok){throw 'GitHub runtime artifact attestation rejected.'}
        }
        # The same immutable file handles remain open during verification,
        # reading and inventory validation. Never reopen candidate paths after
        # gh succeeds or use the public review receipt as an authorization.
        $manifestBytes=Get-CafeRuntimeBytes $manifest
        $packageBytes=Get-CafeRuntimeBytes $package
        $proofBytes=Get-CafeRuntimeBytes $proof
        Assert-CafeRuntimeInventory $manifestBytes $packageBytes $policy $Version
        [pscustomobject]@{Family=$Family;Version=$Version;SourceSha=$SourceSha
            ManifestBytes=$manifestBytes;PackageBytes=$packageBytes;ProofBytes=$proofBytes}
    }finally{foreach($handle in $held){$handle.Dispose()}}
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
Export-ModuleMember -Function Test-CafeGitHubRuntimeRelease
