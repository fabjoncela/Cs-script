#Requires -Version 5.1
# Builds the installer for an independent release signer. Never installs,
# signs the EXE, sets production trust pins, or publishes the output.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RuntimeDirectory,
    [Parameter(Mandatory)][string]$SharedEntryDirectory,
    [Parameter(Mandatory)][string]$PublisherPublicKeyPath,
    [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$IndependentPublisherPin,
    [Parameter(Mandatory)][ValidatePattern('^\d{4}\.\d{2}\.\d{2}\.\d{1,9}$')][string]$ExpectedVersion,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$IncludeForegroundUpdate
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$output=[IO.Path]::GetFullPath($OutputDirectory)
$parent=(Resolve-Path -LiteralPath ([IO.Path]::GetDirectoryName($output))).ProviderPath
if($output -ine (Join-Path $parent ([IO.Path]::GetFileName($output))) -or
   (Test-Path -LiteralPath $output) -or
   ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($parent))).DriveType -ne [IO.DriveType]::Fixed){
    throw 'Choose a new output directory on a fixed drive.'
}
for($p=$parent;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected build destination.'}
}
$stage=Join-Path $parent ('.cafe-installer-build-'+[guid]::NewGuid().ToString('N'))
$csc=Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
if(-not [IO.File]::Exists($csc)){throw 'Windows .NET Framework compiler not found.'}
try{
    [void][IO.Directory]::CreateDirectory($stage)
    $bundle=Join-Path $stage 'bundle'
    $receipt=& (Join-Path $PSScriptRoot 'New-CafeFleetBundle.ps1') -RuntimeDirectory $RuntimeDirectory -SharedEntryDirectory $SharedEntryDirectory -PublisherPublicKeyPath $PublisherPublicKeyPath -IndependentPublisherPin $IndependentPublisherPin -ExpectedVersion $ExpectedVersion -OutputDirectory $bundle -IncludeForegroundUpdate:$IncludeForegroundUpdate
    $requiredCount=if($IncludeForegroundUpdate){19}else{16}
    if($receipt.Status -cne 'VerifiedBundle' -or $receipt.FileSha256.Count -ne $requiredCount -or
       $receipt.ForegroundUpdate -ne [bool]$IncludeForegroundUpdate){throw 'Unexpected installer payload.'}
    $paths=@($receipt.FileSha256.Keys | Sort-Object)
    $hashes=@()
    $sizes=@()
    $resources=@()
    for($i=0;$i -lt $paths.Count;$i++){
        $name=$paths[$i]
        if($name -cnotmatch '^[A-Za-z0-9./-]+$' -or $name.Contains('..')){throw 'Unexpected installer asset name.'}
        $file=Join-Path $bundle $name
        $hashes+='"'+$receipt.FileSha256[$name]+'"'
        $sizes+=[string]([IO.FileInfo]::new($file).Length)
        $resources+='/resource:'+$file+',Cafe.Bundle.'+$i
    }
    $quoted=@($paths | ForEach-Object {'@"'+$_.Replace('/','\')+'"'})
    $foreground=([string][bool]$IncludeForegroundUpdate).ToLowerInvariant()
    $body=$(@"
internal static class SetupPayload {
    internal const string Publisher = "$IndependentPublisherPin";
    internal const string Version = "$ExpectedVersion";
    internal const bool ProvisionForeground = $foreground;
    internal static readonly string[] Directories = { "launcher", @"launcher\managed", "home-remote", @"home-remote\managed", "runtime", "generation" };
    internal static readonly string[] Paths = { $($quoted -join ',') };
    internal static readonly string[] Hashes = { $($hashes -join ',') };
    internal static readonly long[] Sizes = { $($sizes -join ',') };
}
"@)
    $generated=Join-Path $stage 'SetupPayload.cs'
    [IO.File]::WriteAllText($generated,$body,[Text.UTF8Encoding]::new($false))
    $delivery=Join-Path $stage 'delivery'
    [void][IO.Directory]::CreateDirectory($delivery)
    $exe=Join-Path $delivery 'CafeManagedSetup.exe'
    $manifest=Join-Path $PSScriptRoot 'CafeManagedSetup.manifest'
    $source=Join-Path $PSScriptRoot 'CafeManagedSetup.cs'
    $compilerOutput=& $csc /nologo /target:exe "/win32manifest:$manifest" "/out:$exe" @resources $generated $source 2>&1
    if($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)){throw "Cafe installer compile failed: $compilerOutput"}
    # Final approval digest must be calculated AFTER signing.
    [IO.Directory]::Move($delivery,$output)
    [pscustomobject]@{Status='BuiltUnsigned';Version=$ExpectedVersion;Distribution='InternetCafe';ForegroundUpdate=[bool]$IncludeForegroundUpdate;Path=(Join-Path $output 'CafeManagedSetup.exe')}
}finally{
    if([IO.Directory]::Exists($stage)){
        $item=Get-Item -LiteralPath $stage -Force
        if($item.Parent.FullName -ine $parent -or $item.Name -cnotmatch '^\.cafe-installer-build-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing to clean outside the installer build stage.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
