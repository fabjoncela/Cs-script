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
    # ZIP inventory, manifest schema, version and BAT/HomeRemote pin checks.
    & $script:CoreModule {
        param($m,$p,$core,$version)
        $meta=Read-CafeManagedManifestPayload $m -CoreOnly:$core
        if($meta.Version -cne $version){throw 'Attested manifest version does not match release.'}
        $null=Read-CafeManagedPackage $p $meta
    } $Manifest $Package $Policy.core $Version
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
        $null=Hold-CafeRuntimeFile $proofPath $proofName 4MB $held
        foreach($asset in @($manifestPath,$packagePath)){
            $ok=& $script:TrustModule {
                param($exe,$policy,$asset,$root,$proof,$folder)
                Invoke-CafeAttestationVerifier $exe (Get-CafeAttestationArguments $policy $asset $root $proof) $folder
            } $VerifierPath $policy $asset $TrustedRootPath $proofPath ([IO.Path]::GetDirectoryName($VerifierPath))
            if(-not $ok){throw 'GitHub runtime artifact attestation rejected.'}
        }
        Assert-CafeRuntimeInventory (Get-CafeRuntimeBytes $manifest) (Get-CafeRuntimeBytes $package) $policy $Version
        # This receipt is informational, not a transferable authorization or an
        # executable path. Future staging must consume these same held bytes.
        [pscustomobject]@{Status='VerifiedReviewOnly';Family=$Family;Version=$Version;SourceSha=$SourceSha}
    }finally{foreach($handle in $held){$handle.Dispose()}}
}
Export-ModuleMember -Function Test-CafeGitHubRuntimeRelease
