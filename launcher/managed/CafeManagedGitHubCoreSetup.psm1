#Requires -Version 5.1
# The verifier is part of the independently delivered bootstrap, not a file
# from the setup archive. The setup artifact and its runtime are verified
# separately. The archive never includes its own trust authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Trust=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeGitHubCoreSetupNames {
    @('core-setup.json',
      'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1',
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1',
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1',
      'launcher/managed/CafeManagedInstallerAttestation.psm1',
      'launcher/managed/CafeManagedShortcut.psm1',
      'home-remote/managed/CafeManagedCore.psm1')
}
function New-CafeGitHubCoreSetupPolicy([string]$Version,[string]$SourceSha) {
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected independently approved setup source SHA.'}
    [pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
        sourceRef=('refs/tags/cafe-github-core-v'+$Version);sourceSha=$SourceSha;signerSha=$SourceSha}
}
function Get-CafeGitHubCoreSetupIdentity([string]$Version,[string]$SourceSha) {
    return (ConvertTo-Json -Compress -InputObject ([ordered]@{
        schema=1;scope='CafeInternetCafeCoreSetup';version=$Version;sourceSha=$SourceSha
    }))
}
function Read-CafeGitHubCoreSetupArchive([byte[]]$Bytes,[string]$Version,[string]$SourceSha) {
    $null=New-CafeGitHubCoreSetupPolicy $Version $SourceSha
    if($Bytes.Length -lt 1 -or $Bytes.Length -gt 2MB){throw 'Unexpected Core setup archive length.'}
    $allowed=@(Get-CafeGitHubCoreSetupNames)
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($Bytes,$false)
    $zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($zip.Entries.Count -ne $allowed.Count){throw 'Unexpected Core setup file count.'}
        $files=@{};$total=0L
        foreach($entry in $zip.Entries){
            $name=$entry.FullName
            $attrs=$entry.ExternalAttributes
            $max=if($name -ceq 'core-setup.json'){1KB}else{256KB}
            if($name -cnotin $allowed -or $files.ContainsKey($name) -or
               ($attrs -band 0xf0000000) -notin @(0,(-2147483648)) -or ($attrs -band 0x410) -ne 0 -or
               $entry.Length -lt 1 -or $entry.Length -gt $max){throw 'Invalid or duplicate Core setup member.'}
            $total+=$entry.Length
            if($total -gt 2MB){throw 'Core setup exceeds its extraction budget.'}
            $f=$entry.Open()
            try{$files[$name]=& $script:Core {param($s,$n) ,(Read-CafeManagedExactStream $s $n)} $f ([int]$entry.Length)}
            finally{$f.Dispose()}
        }
        if($script:Utf8.GetString($files['core-setup.json']) -cne (Get-CafeGitHubCoreSetupIdentity $Version $SourceSha)){
            throw 'Core setup family, version or source identity differs.'
        }
        return $files
    }finally{if($zip){$zip.Dispose()};$memory.Dispose()}
}

function Get-CafeVerifiedCoreSetupFiles($Inputs) {
    $policy=New-CafeGitHubCoreSetupPolicy $Inputs.Version $Inputs.ApprovedSourceSha
    $leases=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $archive=& $script:Trust {
            param($i,$p,$handles)
            $null=Hold-CafeAttestedInput $i.VerifierPath 'gh.exe' 128MB $i.IndependentVerifierSha256 $handles
            $null=Hold-CafeAttestedInput $i.TrustedRootPath 'trusted-root.jsonl' 2MB $i.IndependentRootSha256 $handles
            $sig=Get-AuthenticodeSignature -LiteralPath $i.VerifierPath
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){
                throw 'An independently pinned, Windows-signed GitHub CLI is required.'
            }
            $file=[IO.FileStream]::new((Assert-CafeAttestedInput $i.ArchivePath 'cafe-core-setup.zip'),'Open','Read','Read')
            $handles.Add($file)
            $proof=[IO.FileStream]::new((Assert-CafeAttestedInput $i.ProofPath 'core-setup-proof.jsonl'),'Open','Read','Read')
            $handles.Add($proof)
            if($file.Length -lt 1 -or $file.Length -gt 2MB -or $proof.Length -lt 1 -or $proof.Length -gt 4MB){
                throw 'Unexpected Core setup archive or proof length.'
            }
            $args=Get-CafeAttestationArguments $p $i.ArchivePath $i.TrustedRootPath $i.ProofPath
            if(-not (Invoke-CafeAttestationVerifier $i.VerifierPath $args ([IO.Path]::GetDirectoryName($i.VerifierPath)))){
                throw 'The exact Internet Cafe setup build proof did not verify.'
            }
            return $file
        } $Inputs $policy $leases
        $bytes=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $archive
        # Execute/extract only these already verified bytes, never reread the
        # archive path after releasing the held files.
        Read-CafeGitHubCoreSetupArchive $bytes $Inputs.Version $Inputs.ApprovedSourceSha
    }finally{foreach($lease in $leases){$lease.Dispose()}}
}

function Invoke-CafeTrustedCoreSetupUpdate {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$ArchivePath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
        [string]$ReleaseDirectory,[string]$MinimumVersion,
        [switch]$Install,[switch]$ApprovedUnpublishedPilot
    )
    # Verify-only is the default. No first-install authority is inferred from a
    # successful legacy BAT update, filenames, mutable metadata or setup proof.
    if($ApprovedUnpublishedPilot -and -not $Install){throw 'The pilot flag is for explicit local installation only.'}
    $files=Get-CafeVerifiedCoreSetupFiles $PSBoundParameters
    if(-not $Install){
        return [pscustomobject]@{Status='CoreSetupProofVerifiedNotInstalled';Version=$Version;SourceSha=$ApprovedSourceSha;Files=$files.Count}
    }
    if(-not $ReleaseDirectory -or -not $MinimumVersion){throw 'A separate approved Core runtime and version floor are required.'}
    if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return 'NotAuthorized'}
    if(-not $PSCmdlet.ShouldProcess('This Windows account','Update Cafe and set up the official copy and Desktop shortcut')){return 'NotApproved'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotAuthorized'}
    $base=& $script:Core {param($p) Get-CafeManagedRoot $p} $local
    $scratch=Join-Path $base ('.cafe-core-trusted-setup-'+[guid]::NewGuid().ToString('N'))
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $scratch
    if([IO.Directory]::Exists($scratch)){throw 'Core installation scratch already exists.'}
    $null=[IO.Directory]::CreateDirectory($scratch)
    $paths=[Collections.Generic.List[string]]::new()
    $dirs=[Collections.Generic.List[string]]::new();$dirs.Add($scratch)
    $holds=[Collections.Generic.List[IO.FileStream]]::new()
    $m=$null
    try{
        foreach($name in @(Get-CafeGitHubCoreSetupNames)){
            if($name -ceq 'core-setup.json'){continue}
            $path=Join-Path $scratch $name.Replace('/','\')
            $parent=[IO.Path]::GetDirectoryName($path)
            $new=[Collections.Generic.List[string]]::new()
            for($d=$parent;-not [IO.Directory]::Exists($d);$d=[IO.Path]::GetDirectoryName($d)){$new.Add($d)}
            for($i=$new.Count-1;$i -ge 0;$i--){
                $null=[IO.Directory]::CreateDirectory($new[$i]);$dirs.Add($new[$i])
            }
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $parent
            $writer=[IO.FileStream]::new($path,'CreateNew','Write','None')
            $paths.Add($path)
            $bytes=[byte[]]$files[$name]
            try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
            $held=[IO.FileStream]::new($path,'Open','Read','Read');$holds.Add($held)
            $readback=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $held
            if((& $script:Core {param($b) Get-CafeManagedSHA $b} $readback) -cne
               (& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes)){throw 'Core setup file changed.'}
        }
        $m=Import-Module (Join-Path $scratch 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking
        $options=@{Version=$Version;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$ApprovedSourceSha;ApprovedUnpublishedPilot=[bool]$ApprovedUnpublishedPilot;
            ReleaseDirectory=$ReleaseDirectory;VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;
            IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        & $m {param($p) Install-CafeGitHubCoreFirst @p -ExplicitConsent -Confirm:$false} $options
    }finally{
        if($m){Remove-Module $m}
        foreach($held in $holds){$held.Dispose()}
        for($i=$paths.Count-1;$i -ge 0;$i--){
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $paths[$i]
            [IO.File]::Delete($paths[$i])
        }
        for($i=$dirs.Count-1;$i -ge 0;$i--){
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $dirs[$i]
            [IO.Directory]::Delete($dirs[$i],$false)
        }
    }
}
Export-ModuleMember -Function Invoke-CafeTrustedCoreSetupUpdate
