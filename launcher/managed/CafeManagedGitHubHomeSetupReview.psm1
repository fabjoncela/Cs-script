#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '..\..\home-remote\managed\CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Trust=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeHomeSetupInventory {
    # Home-only preview. Explicitly exclude trust roots, keys, and activation
    # state. The archive itself is the subject, not an unsigned internal hash.
    return @(
        'home-setup.json','CafeManagedUpdateHost.exe',
        'Install-CafeManagedHomeBaseline.ps1','CafeManagedHomeInstallPreflight.psm1',
        'CafeManagedHomeCleanEnrollment.psm1','CafeManagedCore.psm1','CafeManagedMigration.psm1',
        'CafeManagedBootstrapProvision.psm1','CafeManagedGitHub.psm1','CafeManagedSupervisor.psm1',
        'CafeManagedWindowsLifecycle.psm1','CafeManagedHomeSessionObservation.psm1',
        'CafeManagedTaskPlan.psm1','CafeManagedTaskApply.psm1','CafeManagedHomeDesktopShortcutRoute.psm1'
    )
}

function Read-CafeGitHubHomeSetupArchive([byte[]]$Bytes,[string]$Version,[string]$SourceSha){
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $Bytes.Length -gt 16MB){throw 'Invalid Home setup review identity.'}
    $names=@(Get-CafeHomeSetupInventory)
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($Bytes,$false)
    $zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($zip.Entries.Count -ne $names.Count){throw 'Unexpected Home setup file count.'}
        $contents=@{};$total=0L
        foreach($entry in $zip.Entries){
            $name=$entry.FullName
            $attributes=$entry.ExternalAttributes
            $limit=if($name -ceq 'home-setup.json'){8KB}elseif($name -ceq 'CafeManagedUpdateHost.exe'){8MB}else{512KB}
            if($name -cnotin $names -or $contents.ContainsKey($name) -or
               ($attributes -band 0xf0000000) -notin @(0,(-2147483648)) -or ($attributes -band 0x410) -ne 0 -or
               $entry.Length -lt 1 -or $entry.Length -gt $limit){throw 'Invalid or duplicate Home setup entry.'}
            $total+=$entry.Length
            if($total -gt 16MB){throw 'Uncompressed Home setup exceeds the review budget.'}
            $held=$entry.Open()
            try{$contents[$name]=& $script:Core {param($s,$n) ,(Read-CafeManagedExactStream $s $n)} $held ([int]$entry.Length)}
            finally{$held.Dispose()}
        }
        $expected=[ordered]@{schema=1;scope='CafeHomeFirstSwitchReview';version=$Version;sourceSha=$SourceSha;activationAuthorized=$false}
        $expectedText=ConvertTo-Json -InputObject $expected -Compress
        if($script:Utf8.GetString($contents['home-setup.json']) -cne $expectedText){throw 'Home setup identity or review scope differs.'}
        if($contents['CafeManagedUpdateHost.exe'].Length -lt 64 -or
           $contents['CafeManagedUpdateHost.exe'][0] -ne 77 -or $contents['CafeManagedUpdateHost.exe'][1] -ne 90){
            throw 'Missing native Home setup controller image.'
        }
        # The caller must verify the archive proof before using this parser.
        # Never execute any entry or report the legacy installer as activated.
        return $contents
    }finally{if($zip){$zip.Dispose()};$memory.Dispose()}
}

function Get-CafeGitHubHomeSetupReviewProofPolicy([string]$Version,[string]$SourceSha,[string]$WorkflowSha,[string]$PullRequestRef){
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $WorkflowSha -cnotmatch '\A[a-f0-9]{40}\z' -or
       $PullRequestRef -cnotmatch '\Arefs/pull/[1-9][0-9]{0,8}/merge\z'){throw 'Invalid Home setup review identity.'}
    [pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-proof-review.yml'
        sourceRef=$PullRequestRef;sourceSha=$SourceSha;signerSha=$WorkflowSha}
}

function Test-CafeGitHubHomeSetupReviewProof {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArchivePath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$SourceSha,
        [Parameter(Mandatory)][string]$WorkflowSha,[Parameter(Mandatory)][string]$PullRequestRef,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,[Parameter(Mandatory)][string]$IndependentRootSha256
    )
    $policy=Get-CafeGitHubHomeSetupReviewProofPolicy $Version $SourceSha $WorkflowSha $PullRequestRef
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $null=& $script:Trust {
            param($exe,$root,$ep,$rp,$held)
            $null=Hold-CafeAttestedInput $exe 'gh.exe' 128MB $ep $held
            $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $rp $held
            $sig=Get-AuthenticodeSignature -LiteralPath $exe
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){
                throw 'Trusted GitHub CLI Windows signature required.'
            }
        } $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $handles
        $files=& $script:Trust {
            param($archive,$proof)
            @((Assert-CafeAttestedInput $archive 'cafe-home-setup-review.zip'),(Assert-CafeAttestedInput $proof 'home-setup-review-proof.jsonl'))
        } $ArchivePath $ProofPath
        $archive=[IO.FileStream]::new($files[0],'Open','Read','Read');$handles.Add($archive)
        $proof=[IO.FileStream]::new($files[1],'Open','Read','Read');$handles.Add($proof)
        if($archive.Length -lt 1 -or $archive.Length -gt 16MB -or $proof.Length -lt 1 -or $proof.Length -gt 4MB){
            throw 'Unexpected Home setup review input length.'
        }
        $ok=& $script:Trust {
            param($exe,$pol,$artifact,$root,$bundle)
            Invoke-CafeAttestationVerifier $exe (Get-CafeAttestationArguments $pol $artifact $root $bundle) ([IO.Path]::GetDirectoryName($exe))
        } $VerifierPath $policy $ArchivePath $TrustedRootPath $ProofPath
        if(-not $ok){throw 'GitHub did not verify the whole Home setup review archive.'}
        $bytes=& $script:Core {param($stream) ,(Read-CafeManagedExactStream $stream ([int]$stream.Length))} $archive
        $contents=Read-CafeGitHubHomeSetupArchive $bytes $Version $SourceSha
        [pscustomobject]@{Status='HomeSetupReviewVerifiedNotInstalled';ActivationAuthorized=$false;Version=$Version;SourceSha=$SourceSha;Files=$contents.Count}
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}
Export-ModuleMember -Function Test-CafeGitHubHomeSetupReviewProof
