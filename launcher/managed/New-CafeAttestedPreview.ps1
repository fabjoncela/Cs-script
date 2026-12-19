#Requires -Version 5.1
# Produce the review artifact only. The throwaway signer is not an enrollment
# key, and this script never installs, launches, or publishes Cafe.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).ProviderPath
$managed=Join-Path $repo 'home-remote/managed'
$output=[IO.Path]::GetFullPath($OutputDirectory)
$parent=(Resolve-Path -LiteralPath ([IO.Path]::GetDirectoryName($output))).ProviderPath
if($output -ine (Join-Path $parent ([IO.Path]::GetFileName($output))) -or
   (Test-Path -LiteralPath $output) -or
   ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($parent))).DriveType -ne [IO.DriveType]::Fixed){
    throw 'Use a new preview-only output directory on a fixed drive.'
}
for($p=$parent;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){
        throw 'Redirected preview output is not allowed.'
    }
}
$stage=Join-Path $parent ('.cafe-preview-'+[guid]::NewGuid().ToString('N'))
$utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.IO.Compression.FileSystem
try{
    [void][IO.Directory]::CreateDirectory($stage)
    $secret=Join-Path $stage 'throwaway-private.xml'
    $pub=Join-Path $stage 'preview-public.xml'
    $key=[Security.Cryptography.RSA]::Create(2048)
    try{
        [IO.File]::WriteAllText($secret,$key.ToXmlString($true),$utf8)
        [IO.File]::WriteAllText($pub,$key.ToXmlString($false),$utf8)
    }finally{$key.Dispose()}
    $pin=(Get-FileHash -Algorithm SHA256 -LiteralPath $pub).Hash.ToLowerInvariant()
    $runtime=Join-Path $stage 'runtime'
    $generation=Join-Path $stage 'generation'
    $bundle=Join-Path $stage 'bundle'
    try{
        $release=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $repo -OutputDirectory $runtime -SigningKeyPath $secret -PublicKeyPath $pub
        Import-Module -Name (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force
        $null=New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $repo -OutputDirectory $generation -SigningKeyPath $secret -PublicKeyPath $pub
    }finally{[IO.File]::Delete($secret)}
    $packed=& (Join-Path $PSScriptRoot 'New-CafeFleetBundle.ps1') -RuntimeDirectory $runtime -SharedEntryDirectory $generation -PublisherPublicKeyPath $pub -IndependentPublisherPin $pin -ExpectedVersion $release.version -OutputDirectory $bundle
    if($packed.Status -cne 'VerifiedBundle' -or $packed.Distribution -cne 'InternetCafe' -or $packed.FileSha256.Count -ne 16){
        throw 'Unexpected preview bundle inventory.'
    }
    $marker='PREVIEW-ONLY.txt'
    [IO.File]::WriteAllText((Join-Path $bundle $marker), "Test-only Cafe package. Do not install or use its disposable publisher key for trust enrollment.`r`n", $utf8)
    $result=Join-Path $stage 'delivery'
    [void][IO.Directory]::CreateDirectory($result)
    $archive=Join-Path $result 'cafe-managed-preview.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($bundle,$archive,[IO.Compression.CompressionLevel]::Optimal,$false)
    $zip=[IO.Compression.ZipFile]::OpenRead($archive)
    try{
        $expected=@($packed.FileSha256.Keys)+@($marker)
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($entry in $zip.Entries){
            $name=$entry.FullName.Replace('\','/')
            if($name -cnotin $expected -or -not $seen.Add($name)){
                throw 'Archive contains an unexpected or duplicate preview entry.'
            }
            if($name -ceq $marker){continue}
            $stream=$entry.Open()
            $hash=[Security.Cryptography.SHA256]::Create()
            try{ $digest=[BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-','').ToLowerInvariant() }
            finally{ $hash.Dispose();$stream.Dispose() }
            if($digest -cne $packed.FileSha256[$name]){throw 'Archive contents do not match the checked bundle.'}
        }
        if($seen.Count -ne $expected.Count){throw 'Incomplete preview archive.'}
    }finally{$zip.Dispose()}
    [IO.Directory]::Move($result,$output)
    Write-Output ('Built disposable Internet Cafe preview for '+$release.version+'. No installer ran.')
}finally{
    if([IO.Directory]::Exists($stage)){
        $item=Get-Item -LiteralPath $stage -Force
        if($item.Parent.FullName -ine $parent -or $item.Name -cnotmatch '^\.cafe-preview-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            throw 'Refusing to clean outside the preview stage.'
        }
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
