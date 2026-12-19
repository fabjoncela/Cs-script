#Requires -Version 5.1
<#
.SYNOPSIS
Verifies the immutable Cafe Managed Setup .10 pilot; -Install opts in on an unpaired Cafe account.
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact='High')]
param(
    [string]$BundleDirectory,
    [switch]$Install
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$version='2026.12.19.10'
$tag='cafe-managed-setup-v'+$version
$reviewedCommit='df67fdd2be5ee9004d66c97c57190b099897134e'
$assets=[ordered]@{
    'CafeManagedSetup.exe'=@('a7d23579e4e9735c8f5ddb80cf4ec36dce369f72cf6bf5f1b1c6e7895d2f476d',363008)
    'CafeManagedInstallerAttestation.psm1'=@('95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73',7756)
    'setup-policy.json'=@('d71f7efc276fe5ddf1ff244ff177a29349773f9bdfa22c85f925e86c80a5a567',693)
    'gh.exe'=@('0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',42445624)
    'trusted-root.jsonl'=@('5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',39441)
    'setup-proof.jsonl'=@('81ae53e80f2d36b84685b30ef7a02144697c29c8b9ab4c82895f693ae9e3bd59',11822)
}
function Assert-PilotPath([string]$Path,[bool]$Directory){
    $full=[IO.Path]::GetFullPath($Path)
    if($full -notmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or
        ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Cafe pilot needs a fixed local Windows path.'
    }
    for($p=$full;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
            [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ne $full)){
            throw 'Cafe pilot refuses redirected files.'
        }
    }
    return $full
}
function Assert-PilotInstallAccount {
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $proc=[Diagnostics.Process]::GetCurrentProcess()
    try {
        if(-not [Environment]::UserInteractive -or $proc.SessionId -eq 0 -or $id.IsSystem -or
            ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Open PowerShell normally in the Windows account getting Cafe. Do not run as administrator.'
        }
    }finally{$proc.Dispose();$id.Dispose()}
    $local=Assert-PilotPath ([Environment]::GetFolderPath('LocalApplicationData')) $true
    if($env:LOCALAPPDATA -ine $local -or $env:CAFE_LAUNCHER_TEST_MODE -eq '1' -or
        $env:CAFE_MANAGED_LAUNCH -eq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -eq '1'){
        throw 'Cafe pilot refuses a test, managed, or redirected session.'
    }
    $cafe=Join-Path $local 'CafeLauncher'
    if(Test-Path -LiteralPath $cafe){
        $null=Assert-PilotPath $cafe $true
        $remote=Join-Path $cafe 'HomeRemote'
        if(Test-Path -LiteralPath $remote){
            $null=Assert-PilotPath $remote $true
            if(Test-Path -LiteralPath (Join-Path $remote 'Device.json')){
                throw 'This pilot is only for Internet Cafe mode. The existing Home Mode pairing was not changed.'
            }
        }
        $settings=Join-Path $cafe 'DeviceSettings.json'
        if(Test-Path -LiteralPath $settings){
            $settings=Assert-PilotPath $settings $false
            if(([IO.FileInfo]::new($settings)).Length -gt 1MB){throw 'Unexpected Cafe settings size.'}
            $mode=[IO.File]::ReadAllText($settings)|ConvertFrom-Json
            if($mode.Environment -cne 'InternetCafe'){throw 'This pilot is only for Internet Cafe mode.'}
        }
        if(Test-Path -LiteralPath (Join-Path $cafe 'Managed')){throw 'This first-install pilot will not replace an existing managed Cafe.'}
    }
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Close CS2 before setup.'}
}
if($Install){
    Assert-PilotInstallAccount
    if(-not $PSCmdlet.ShouldProcess('This Windows account','Install the verified Cafe pilot and create its Desktop shortcut')){return}
}
$created=$false
$held=[Collections.Generic.List[IO.FileStream]]::new()
$files=[Collections.Generic.List[string]]::new()
$folder=$null
try{
    if($BundleDirectory){
        $folder=Assert-PilotPath $BundleDirectory $true
    }else{
        $temp=Assert-PilotPath ([IO.Path]::GetTempPath().TrimEnd('\')) $true
        $folder=Join-Path $temp ('CafeVerifiedSetup-'+[guid]::NewGuid().ToString('N'))
        if(Test-Path -LiteralPath $folder){throw 'Pilot staging already exists.'}
        [void][IO.Directory]::CreateDirectory($folder)
        $created=$true
        $folder=Assert-PilotPath $folder $true
    }
    foreach($name in $assets.Keys){
        $spec=$assets[$name]
        $path=Join-Path $folder $name
        if($created){
            $files.Add($path)
            $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$tag+'/'+$name
            & (Join-Path ([Environment]::SystemDirectory) 'curl.exe') --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 --max-filesize ([long]$spec[1]) --output $path $url
            if($LASTEXITCODE -ne 0){throw 'Cafe pilot download failed.'}
        }
        $handle=[IO.FileStream]::new((Assert-PilotPath $path $false),'Open','Read','Read')
        $held.Add($handle)
        if($handle.Length -ne $spec[1]){throw 'Unexpected Cafe pilot asset size.'}
        $hash=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($hash.ComputeHash($handle)).Replace('-','').ToLowerInvariant()}
        finally{$hash.Dispose()}
        if($actual -cne $spec[0]){throw 'Cafe pilot asset does not match the reviewed release.'}
    }
    $v=Import-Module (Join-Path $folder 'CafeManagedInstallerAttestation.psm1') -Force -PassThru
    # Use only the exact reviewed, locked release verifier. Hold every pin from
    # verification through process creation. No inherited GitHub credentials.
    $verified=& $v {
        param($Dir,$Policy)
        $args=Get-CafeAttestationArguments $Policy (Join-Path $Dir 'CafeManagedSetup.exe') (Join-Path $Dir 'trusted-root.jsonl') (Join-Path $Dir 'setup-proof.jsonl')
        $gh=Join-Path $Dir 'gh.exe'
        $auth=Get-AuthenticodeSignature -LiteralPath $gh
        if($auth.Status -ne 'Valid' -or $auth.SignatureType -ne 'Authenticode' -or -not $auth.SignerCertificate -or
            $auth.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -ne 'GitHub, Inc.'){return $false}
        return (Invoke-CafeAttestationVerifier $gh $args $Dir)
    } $folder ([pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-setup-release.yml';
        sourceRef=('refs/tags/'+$tag);sourceSha=$reviewedCommit;signerSha=$reviewedCommit})
    if(-not $verified){throw 'Could not verify the exact Cafe GitHub build proof.'}
    if(-not $Install){return [pscustomobject]@{Status='VerifiedOnly';Version=$version;Installed=$false}}
    Assert-PilotInstallAccount
    $exe=Join-Path $folder 'CafeManagedSetup.exe'
    $start=[Diagnostics.ProcessStartInfo]::new($exe)
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.WorkingDirectory=$folder
    $p=[Diagnostics.Process]::Start($start)
    if(-not $p){throw 'The verified installer did not start.'}
    try{
        if(-not $p.WaitForExit(90000)){throw 'Setup did not finish in time. Do not retry until its result can be checked.'}
        if($p.ExitCode -eq 2){return [pscustomobject]@{Status='InstalledWithoutShortcut';Version=$version;Installed=$true}}
        if($p.ExitCode -ne 0){throw ('Cafe pilot did not install. Exit: '+$p.ExitCode)}
        return [pscustomobject]@{Status='Installed';Version=$version;Installed=$true}
    }finally{$p.Dispose()}
}finally{
    foreach($handle in $held){$handle.Dispose()}
    if($created -and $folder){
        foreach($file in $files){[IO.File]::Delete($file)}
        try{[IO.Directory]::Delete($folder,$false)}catch{}
    }
}
