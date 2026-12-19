#Requires -Version 5.1
# Test detached output with a throwaway signer; never install or publish.
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).ProviderPath
$dir=Join-Path ([IO.Path]::GetTempPath()) ('CafeDetachedFixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$key=[Security.Cryptography.RSA]::Create(2048)
function Expect-Rejected($Test){
    $rejected=$false
    try{$null=& $Test}catch{$rejected=$true}
    if(-not $rejected){throw 'Unsigned or altered candidate was accepted.'}
}
try{
    $pub=Join-Path $dir 'publisher-key.xml'
    [IO.File]::WriteAllText($pub,$key.ToXmlString($false),[Text.UTF8Encoding]::new($false))
    $pin=(Get-FileHash -LiteralPath $pub).Hash.ToLowerInvariant()
    $pack=Join-Path $PSScriptRoot 'Release-Package.ps1'
    Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force
    foreach($core in @($true,$false)){
        $stem=if($core){'cafe-core-runtime'}else{'cafe-home-runtime'}
        $output=Join-Path $dir $stem
        $ready=& $pack -SourceDirectory $repo -OutputDirectory $output -PublicKeyPath $pub -CoreOnly:$core -PrepareDetached
        $manifest=Join-Path $output ($stem+'.manifest.json')
        $sig=Join-Path $output ($stem+'.manifest.sig')
        if($ready.Status -cne 'UnsignedNeedsSignature' -or (Test-Path -LiteralPath $sig) -or
           (Get-FileHash -LiteralPath $manifest).Hash.ToLowerInvariant() -cne $ready.ManifestSha256){throw 'Runtime prep was not strictly unsigned.'}
        Expect-Rejected { & $pack -ReleaseDirectory $output -PublicKeyPath $pub -CoreOnly:$core -ExpectedTag $ready.Tag }
        [IO.File]::WriteAllBytes($sig,$key.SignData([IO.File]::ReadAllBytes($manifest),
            [Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
        $checked=& $pack -ReleaseDirectory $output -PublicKeyPath $pub -CoreOnly:$core -ExpectedTag $ready.Tag
        if($checked.version -cne $ready.Version){throw 'Runtime detached verification lost release identity.'}
        $archive=Join-Path $output ($stem+'.zip')
        [IO.File]::AppendAllText($archive,'altered')
        Expect-Rejected { & $pack -ReleaseDirectory $output -PublicKeyPath $pub -CoreOnly:$core -ExpectedTag $ready.Tag }
    }
    foreach($shared in @($true,$false)){
        $output=Join-Path $dir ("generation-"+$shared)
        $ready=New-CafeManagedBootstrapBundle -SourceDirectory $repo -OutputDirectory $output -PublicKeyPath $pub -SharedEntry:$shared -PrepareDetached
        $manifest=Join-Path $output 'cafe-bootstrap.manifest.json'
        $sig=Join-Path $output 'cafe-bootstrap.manifest.sig'
        if($ready.Status -cne 'UnsignedNeedsSignature' -or (Test-Path -LiteralPath $sig) -or
           (Get-FileHash -LiteralPath $manifest).Hash.ToLowerInvariant() -cne $ready.ManifestSha256){throw 'Bootstrap prep was not strictly unsigned.'}
        Expect-Rejected {Test-CafeManagedBootstrapBundle -BundleDirectory $output -PublicKeyPath $pub -PublisherKeySha256 $pin}
        [IO.File]::WriteAllBytes($sig,$key.SignData([IO.File]::ReadAllBytes($manifest),
            [Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
        $verified=Test-CafeManagedBootstrapBundle -BundleDirectory $output -PublicKeyPath $pub -PublisherKeySha256 $pin
        if(($shared -and $verified.profile -cne 'shared-entry') -or (-not $shared -and $verified.profile -cnotin @('base','open-cafe'))){
            throw 'Bootstrap detached verification lost profile identity.'
        }
        [IO.File]::AppendAllText($manifest,' ')
        Expect-Rejected {Test-CafeManagedBootstrapBundle -BundleDirectory $output -PublicKeyPath $pub -PublisherKeySha256 $pin}
    }
    'PASS: four unsigned package types refuse activation, accept exact detached signatures, and refuse tampering.'
}finally{
    $key.Dispose()
    $item=Get-Item -LiteralPath $dir -Force
    if($item.Parent.FullName -ine ([IO.Path]::GetTempPath().TrimEnd('\')) -or
       $item.Name -cnotmatch '^CafeDetachedFixture-[a-f0-9]{32}$' -or
       ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe fixture cleanup.'}
    Remove-Item -LiteralPath $item.FullName -Recurse -Force
}
