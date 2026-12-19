#Requires -Version 5.1
# Bridge-side verifier. It intentionally has no default pins, download
# destination, trust-store writer or production invocation from cafe.bat.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Get-CafeInstallerDigest($Source) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Source)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}

function Test-CafeInstallerSignature($Signature,[string]$ExpectedSignerSha256) {
    if(-not $Signature -or $Signature.Status -ne 'Valid' -or
       $Signature.SignatureType -ne 'Authenticode' -or -not $Signature.SignerCertificate){
        return $false
    }
    return ((Get-CafeInstallerDigest ([byte[]]$Signature.SignerCertificate.RawData)) -ceq $ExpectedSignerSha256)
}

function Invoke-CafeVerifiedInstaller {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$InstallerPath,
          [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$IndependentSignerSha256,
          [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$AuthenticatedArtifactSha256)
    if($InstallerPath -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+\.exe$'){throw 'Expected a local .exe installer.'}
    $path=[IO.Path]::GetFullPath($InstallerPath)
    if($path -ine $InstallerPath -or [IO.Path]::GetFileName($path) -cne 'CafeManagedSetup.exe' -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Invalid Cafe installer location.'
    }
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $at=[IO.File]::GetAttributes($p)
        if(($at -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($at -band [IO.FileAttributes]::Directory) -ne ($p -ine $path)){
            throw 'Redirected Cafe installer path is not permitted.'
        }
    }
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return 'NotEligible'}
    if(-not $PSCmdlet.ShouldProcess('The current Windows account','Run the verified Cafe setup')){return 'NotApproved'}

    # No write/delete sharing: hold the exact file across validation and process
    # creation. The bootstrap is a reviewed, self-contained, asInvoker EXE.
    $held=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        if($held.Length -lt 1 -or $held.Length -gt 32MB -or
           (Get-CafeInstallerDigest $held) -cne $AuthenticatedArtifactSha256){
            throw 'Installer bytes did not match the authenticated artifact.'
        }
        $signature=Get-AuthenticodeSignature -LiteralPath $path
        if(-not (Test-CafeInstallerSignature $signature $IndependentSignerSha256)){
            throw 'Installer does not have the independently approved Windows publisher signature.'
        }
        $start=[Diagnostics.ProcessStartInfo]::new()
        $start.FileName=$path
        $start.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
        $start.UseShellExecute=$false
        $process=[Diagnostics.Process]::Start($start)
        # Publication/managed activation is the checked installer's transaction,
        # not inferred by this bridge just because Windows accepted the launch.
        try{return 'InstallerStarted'}finally{$process.Dispose()}
    }finally{$held.Dispose()}
}

Export-ModuleMember -Function Invoke-CafeVerifiedInstaller
