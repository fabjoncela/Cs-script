#Requires -Version 5.1
# Offline fixture. Assembles a signed core bundle; does not install or run Cafe.
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$tool=Join-Path $PSScriptRoot 'New-CafeFleetBundle.ps1'
$managed=Join-Path $repo 'home-remote/managed'
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeFleetBundleFixture-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $temp $name
[void][IO.Directory]::CreateDirectory($root)
$utf8=[Text.UTF8Encoding]::new($false)
function Assert($test,[string]$failureMessage){if(-not $test){throw $failureMessage}}
try{
    $secret=Join-Path $root 'fixture-signing.xml'
    $public=Join-Path $root 'fixture-publisher.xml'
    $key=[Security.Cryptography.RSA]::Create(2048)
    try{
        [IO.File]::WriteAllText($secret,$key.ToXmlString($true),$utf8)
        [IO.File]::WriteAllText($public,$key.ToXmlString($false),$utf8)
    }finally{$key.Dispose()}
    $pin=(Get-FileHash -LiteralPath $public -Algorithm SHA256).Hash.ToLowerInvariant()
    $runtime=Join-Path $root 'signed-runtime'
    $generation=Join-Path $root 'signed-generation'
    $release=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $repo -OutputDirectory $runtime `
        -SigningKeyPath $secret -PublicKeyPath $public
    Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force
    $null=New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $repo -OutputDirectory $generation `
        -SigningKeyPath $secret -PublicKeyPath $public
    $deploy=Join-Path $root 'deploy'
    $params=@{RuntimeDirectory=$runtime;SharedEntryDirectory=$generation;PublisherPublicKeyPath=$public;
              IndependentPublisherPin=$pin;ExpectedVersion=$release.version;OutputDirectory=$deploy}
    $wrong=$params.Clone()
    $wrong.IndependentPublisherPin='0'*64
    $rejected=$false
    try{$null=& $tool @wrong}catch{$rejected=$_.Exception.Message -like '*does not match the independent pin*'}
    Assert ($rejected -and -not [IO.Directory]::Exists($deploy)) 'Wrong publisher published an output folder.'
    $wrong=$params.Clone()
    $wrong.ExpectedVersion='2026.12.19.99'
    $rejected=$false
    try{$null=& $tool @wrong}catch{$rejected=$true}
    Assert ($rejected -and -not [IO.Directory]::Exists($deploy)) 'Wrong version published an output folder.'
    $bundle=& $tool @params
    Assert ($bundle.Status -ceq 'VerifiedBundle' -and $bundle.Distribution -ceq 'InternetCafe' -and $bundle.FileSha256.Count -eq 16) 'Incorrect verified bundle inventory.'
    foreach($p in $bundle.FileSha256.Keys){
        Assert ((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $deploy $p)).Hash.ToLowerInvariant() -ceq $bundle.FileSha256[$p]) 'Out-of-band receipt did not match exact package bytes.'
    }
    $children=@(Get-ChildItem -LiteralPath $deploy -Recurse -File -Force)
    Assert ($children.Count -eq $bundle.FileSha256.Count -and -not ($children.Name -contains 'HomeRemote.ps1') -and -not ($children.Name -contains 'fixture-signing.xml')) 'Unexpected Home agent or private signing material in bundle.'
    $rejected=$false
    try{$null=& $tool @params}catch{$rejected=$_.Exception.Message -like '*fresh deployment output*'}
    Assert $rejected 'Packager replaced the existing deployment bundle.'
    'PASS: native core-only deployment bundle, pinned signer, matching version, exact receipt, no private key, and no overwrite.'
}finally{
    $dir=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($dir -and $dir.Name -ceq $name -and $dir.Parent.FullName.TrimEnd('\') -ieq $temp -and
       ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
