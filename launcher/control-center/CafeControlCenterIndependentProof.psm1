#Requires -Version 5.1
# Independent companion release proof. Review-only: no install, launch, binding,
# task, update poll, or modification of the currently pinned host companion.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Trust=Import-Module (Join-Path $PSScriptRoot '../managed/CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Repo='fabjoncela/Cs-script'
$script:Workflow='.github/workflows/cafe-control-center-github-release-review.yml'
$script:Prefix='cafe-github-control-center-v'
$script:Limits=@{'CafeControlCenter.ps1'=128KB;'control-center-proof.jsonl'=4MB}

function Get-CafeCenterIndependentVersion([string]$Version){
    & $script:Core {param($v) Get-CafeManagedVersion $v} $Version
}
function Get-CafeCenterIndependentPolicy([string]$Version,[string]$MinimumVersion,[string]$SourceSha){
    $order=Get-CafeCenterIndependentVersion $Version
    if($MinimumVersion -and $order -le (Get-CafeCenterIndependentVersion $MinimumVersion)){throw 'Control Center release is at or below its trusted version floor.'}
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected exact Control Center source commit.'}
    return [pscustomobject]@{repository=$script:Repo;workflow=$script:Workflow;sourceRef=('refs/tags/'+$script:Prefix+$Version);sourceSha=$SourceSha;signerSha=$SourceSha}
}
function Get-CafeCenterIndependentJson([string]$Relative){
    if($Relative -cnotmatch '\A(?:releases/tags/cafe-github-control-center-v[0-9.]+|git/ref/tags/cafe-github-control-center-v[0-9.]+|git/tags/[a-f0-9]{40}|releases\?per_page=25)\z'){throw 'Unexpected Control Center metadata route.'}
    $headers=@{'User-Agent'='CafeControlCenterReview';'Accept'='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28'}
    Invoke-RestMethod -Uri ('https://api.github.com/repos/'+$script:Repo+'/'+$Relative) -Method Get -TimeoutSec 15 -MaximumRedirection 0 -Headers $headers
}
function Resolve-CafeCenterIndependentRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$MinimumVersion)
    $null=Get-CafeCenterIndependentPolicy $Version $MinimumVersion ('0'*40)
    $tag=$script:Prefix+$Version
    $release=Get-CafeCenterIndependentJson ('releases/tags/'+$tag)
    if($release.tag_name -cne $tag -or $release.immutable -isnot [bool] -or -not $release.immutable -or
       $release.draft -isnot [bool] -or $release.draft -or $release.prerelease -isnot [bool] -or -not $release.prerelease -or
       -not $release.published_at -or @($release.assets).Count -ne $script:Limits.Count){throw 'Expected an immutable non-Latest independent Control Center release.'}
    $assets=@{}
    foreach($asset in $release.assets){
        $n=$asset.name
        if($n -isnot [string] -or $n -cnotin $script:Limits.Keys -or $assets.ContainsKey($n) -or
           $asset.state -cne 'uploaded' -or $asset.digest -isnot [string] -or $asset.digest -cnotmatch '\Asha256:[a-f0-9]{64}\z' -or
           ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or $asset.size -lt 1 -or $asset.size -gt $script:Limits[$n]){throw 'Unexpected independent Control Center asset.'}
        $url='https://github.com/'+$script:Repo+'/releases/download/'+$tag+'/'+$n
        if($asset.browser_download_url -cne $url){throw 'Unexpected Control Center asset path.'}
        $assets[$n]=[pscustomobject]@{Name=$n;Uri=$url;Bytes=[long]$asset.size;Sha256=$asset.digest.Substring(7)}
    }
    $ref=Get-CafeCenterIndependentJson ('git/ref/tags/'+$tag)
    if($ref.ref -cne ('refs/tags/'+$tag) -or $ref.object.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Unexpected independent source ref.'}
    $node=$ref.object
    if($node.type -ceq 'tag'){
        $annotated=Get-CafeCenterIndependentJson ('git/tags/'+$node.sha)
        if($annotated.sha -cne $node.sha -or $annotated.tag -cne $tag){throw 'Independent annotated tag mismatch.'}
        $node=$annotated.object
    }
    if($node.type -cne 'commit' -or $node.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Independent tag must resolve to one exact commit.'}
    [pscustomobject]@{Status='ImmutableControlCenterLocatedNotVerified';Family='ControlCenter';Version=$Version;SourceSha=$node.sha;Tag=$tag;Assets=$assets}
}
function Find-CafeCenterIndependentRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HighWaterVersion)
    $high=Get-CafeCenterIndependentVersion $HighWaterVersion;$best=$high;$found=$null
    $listing=@(Get-CafeCenterIndependentJson 'releases?per_page=25')
    if($listing.Count -gt 25){throw 'Unexpected bounded independent release listing.'}
    foreach($r in $listing){
        if($null -eq $r -or -not $r.PSObject.Properties['tag_name'] -or $r.tag_name -isnot [string] -or
           $r.tag_name -cnotmatch '\Acafe-github-control-center-v(\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8})\z'){continue}
        $text=$Matches[1]
        if(-not $r.PSObject.Properties['immutable'] -or -not $r.PSObject.Properties['draft'] -or -not $r.PSObject.Properties['prerelease'] -or
           -not $r.PSObject.Properties['published_at'] -or $r.immutable -ne $true -or $r.draft -ne $false -or $r.prerelease -ne $true -or -not $r.published_at){continue}
        try{$candidate=Get-CafeCenterIndependentVersion $text}catch{continue}
        if($candidate -gt $best){$best=$candidate;$found=$text}
    }
    if($found){Resolve-CafeCenterIndependentRelease $found $HighWaterVersion}
}
function Open-CafeCenterIndependentProofInputs {
    param([string]$Version,[string]$MinimumVersion,[string]$SourceSha,[string]$CompanionPath,[string]$ProofPath,
        [string]$VerifierPath,[string]$TrustedRootPath,[string]$VerifierSha,[string]$RootSha,[string]$CompanionSha,[string]$ProofSha)
    $policy=Get-CafeCenterIndependentPolicy $Version $MinimumVersion $SourceSha
    $holds=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $inputs=& $script:Trust {
            param($exe,$root,$p,$pr,$v,$r,$h,$b,$policy,$leases)
            $null=Hold-CafeAttestedInput $exe 'gh.exe' 128MB $v $leases
            $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $r $leases
            $sig=Get-AuthenticodeSignature -LiteralPath $exe
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier Windows signature required.'}
            $payload=Hold-CafeAttestedInput $p 'CafeControlCenter.ps1' 128KB $h $leases
            $bundle=Hold-CafeAttestedInput $pr 'control-center-proof.jsonl' 4MB $b $leases
            $ok=Invoke-CafeAttestationVerifier $exe (Get-CafeAttestationArguments $policy $p $root $pr) ([IO.Path]::GetDirectoryName($exe))
            if($ok -isnot [bool] -or -not $ok){throw 'Independent Control Center GitHub proof rejected.'}
            return @{Payload=$payload;Bundle=$bundle}
        } $VerifierPath $TrustedRootPath $CompanionPath $ProofPath $VerifierSha $RootSha $CompanionSha $ProofSha $policy $holds
        $bytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $inputs.Payload
        $proofBytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $inputs.Bundle
        # Parse-only validation. Never dot-source or execute a candidate here.
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if(-not $text -or $text[0] -eq [char]0xfeff -or $text.Contains("`r")){throw 'Expected canonical UTF-8/LF Control Center companion.'}
        $tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
        if($errors.Count){throw 'Independent companion parse failed.'}
        return [pscustomobject]@{Family='ControlCenter';Version=$Version;SourceSha=$SourceSha;CompanionSha=$CompanionSha;ProofSha=$ProofSha;CompanionBytes=$bytes;ProofBytes=$proofBytes}
    }finally{foreach($file in $holds){$file.Dispose()}}
}
function Test-CafeCenterIndependentReleaseProof {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$ApprovedSourceSha,[Parameter(Mandatory)][string]$CompanionPath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,[Parameter(Mandatory)][string]$IndependentRootSha256,
        [Parameter(Mandatory)][string]$ApprovedCompanionSha256,[Parameter(Mandatory)][string]$ApprovedProofSha256)
    $verified=Open-CafeCenterIndependentProofInputs $Version $MinimumVersion $ApprovedSourceSha $CompanionPath $ProofPath $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $ApprovedCompanionSha256 $ApprovedProofSha256
    # This is intentionally not an activation authority or selection token.
    [pscustomobject]@{Status='IndependentControlCenterVerifiedReviewOnly';Family=$verified.Family;Version=$verified.Version;SourceSha=$verified.SourceSha;CompanionSha=$verified.CompanionSha;ProofSha=$verified.ProofSha}
}
function Test-CafeCenterIndependentPublishedProof {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$ApprovedSourceSha,[Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,[Parameter(Mandatory)][string]$IndependentRootSha256)
    $offer=Resolve-CafeCenterIndependentRelease $Version $MinimumVersion
    if($offer.SourceSha -cne $ApprovedSourceSha){throw 'Independent immutable tag differs from reviewed source.'}
    $payload=$offer.Assets['CafeControlCenter.ps1'];$bundle=$offer.Assets['control-center-proof.jsonl']
    $verified=Open-CafeCenterIndependentProofInputs $Version $MinimumVersion $ApprovedSourceSha (Join-Path $ReleaseDirectory $payload.Name) (Join-Path $ReleaseDirectory $bundle.Name) $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $payload.Sha256 $bundle.Sha256
    if($verified.CompanionBytes.Length -ne $payload.Bytes -or $verified.ProofBytes.Length -ne $bundle.Bytes){throw 'Independent verified byte size differs from immutable metadata.'}
    [pscustomobject]@{Status='ImmutableControlCenterVerifiedReviewOnly';Family=$verified.Family;Version=$verified.Version;SourceSha=$verified.SourceSha;CompanionSha=$verified.CompanionSha;ProofSha=$verified.ProofSha}
}
Export-ModuleMember -Function Resolve-CafeCenterIndependentRelease,Find-CafeCenterIndependentRelease,Test-CafeCenterIndependentReleaseProof,Test-CafeCenterIndependentPublishedProof