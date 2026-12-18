#requires -Version 5.1
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
$producer = Join-Path $PSScriptRoot 'Release-Package.ps1'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$root = Join-Path ([IO.Path]::GetTempPath()) ('cafe-release-tests-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$private = Join-Path $root 'test-private.xml'
$public = Join-Path $root 'test-public.xml'
$wrong = Join-Path $root 'other-public.xml'
$output = Join-Path $root 'release'
$zipName = 'cafe-home-runtime.zip'
$manifestName = 'cafe-home-runtime.manifest.json'
$sigName = 'cafe-home-runtime.manifest.sig'
$zipPath = Join-Path $output $zipName
$manifestPath = Join-Path $output $manifestName
$sigPath = Join-Path $output $sigName
$utf8 = New-Object Text.UTF8Encoding($false)
$keys = @()

function Assert-True {
    param([bool]$Value, [string]$Label)
    if (-not $Value) { throw "Assertion failed: $Label" }
}

function Assert-Fails {
    param([scriptblock]$Command, [string]$Expected)
    try { & $Command | Out-Null } catch {
        if ($_.Exception.Message -notlike "*$Expected*") { throw }
        return
    }
    throw "Unexpected success (expected $Expected)"
}

function Sign-Manifest {
    param([byte[]]$Bytes)
    [IO.File]::WriteAllBytes($manifestPath, $Bytes)
    [IO.File]::WriteAllBytes($sigPath, $keys[0].SignData($Bytes, [Security.Cryptography.HashAlgorithmName]::SHA256,
        [Security.Cryptography.RSASignaturePadding]::Pkcs1))
}

try {
    # Ephemeral fixture keys only. Never load an owner key in tests.
    $csp = New-Object Security.Cryptography.CspParameters(24)
    $csp.Flags = [Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $keys = @((New-Object Security.Cryptography.RSACryptoServiceProvider(2048, $csp)),
              (New-Object Security.Cryptography.RSACryptoServiceProvider(2048, $csp)))
    [IO.File]::WriteAllText($private, $keys[0].ToXmlString($true), $utf8)
    [IO.File]::WriteAllText($public, $keys[0].ToXmlString($false), $utf8)
    [IO.File]::WriteAllText($wrong, $keys[1].ToXmlString($false), $utf8)
    $manifest = & $producer -SourceDirectory $repo -OutputDirectory $output -SigningKeyPath $private -PublicKeyPath $public
    $tag = 'cafe-home-runtime-v' + $manifest.version
    $manifestBytes = [IO.File]::ReadAllBytes($manifestPath)
    $zipBytes = [IO.File]::ReadAllBytes($zipPath)
    $sigBytes = [IO.File]::ReadAllBytes($sigPath)
    Assert-True ($manifest.schema -eq 1 -and $manifest.version -cmatch '^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]+$') 'schema and version'
    Assert-True ($manifest.files.Count -eq 2 -and $manifest.files[0].name -ceq 'cafe.bat' -and $manifest.files[1].name -ceq 'HomeRemote.ps1') 'exact names'
    Assert-True ($manifestBytes[0] -eq [byte][char]'{' -and $sigBytes.Length -eq 256) 'UTF-8 no BOM and raw signature'
    Assert-True ((Get-ChildItem -LiteralPath $output -Force).Count -eq 3) 'no unexpected release files'
    Assert-True ((& $producer -ReleaseDirectory $output -PublicKeyPath $public -ExpectedTag $tag).packageSha256 -ceq $manifest.packageSha256) 'release round trip'
    foreach ($item in $manifest.files) {
        $sourceFile = if ($item.name -ceq 'cafe.bat') { Join-Path $repo $item.name } else { Join-Path (Join-Path $repo 'home-remote') $item.name }
        Assert-True (((Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash).ToLowerInvariant() -ceq $item.sha256) 'payload preserves repository bytes'
    }
    Assert-Fails { & $producer -SourceDirectory $repo -OutputDirectory $output -SigningKeyPath $private -PublicKeyPath $public } 'new output directory'
    Assert-Fails { & $producer -SourceDirectory $repo -OutputDirectory (Join-Path $root 'wrong') -SigningKeyPath $private -PublicKeyPath $wrong } 'does not match the expected public key'
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $wrong } 'signature rejected'
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $private } 'supplied RSA XML key'
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public -ExpectedTag 'v1' } 'tag does not match'
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public -SourceDirectory $repo } 'Parameter set cannot be resolved'

    $manifestBytes[0] = [byte][char]'['
    [IO.File]::WriteAllBytes($manifestPath, $manifestBytes)
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'signature rejected'
    $manifestBytes[0] = [byte][char]'{'
    [IO.File]::WriteAllBytes($manifestPath, $manifestBytes)
    $sigBytes[0] = $sigBytes[0] -bxor 1
    [IO.File]::WriteAllBytes($sigPath, $sigBytes)
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'signature rejected'
    $sigBytes[0] = $sigBytes[0] -bxor 1
    [IO.File]::WriteAllBytes($sigPath, $sigBytes)
    $zipBytes[0] = $zipBytes[0] -bxor 1
    [IO.File]::WriteAllBytes($zipPath, $zipBytes)
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'Package integrity check failed'
    $zipBytes[0] = $zipBytes[0] -bxor 1
    [IO.File]::WriteAllBytes($zipPath, $zipBytes)

    # Even a fixture with a valid signature must not override identity or include additional files.
    $bad = $utf8.GetString($manifestBytes) | ConvertFrom-Json
    $bad.version = '2026.01.01.999'
    Sign-Manifest ($utf8.GetBytes(($bad | ConvertTo-Json -Depth 4 -Compress)))
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'Launcher version does not match'
    $bad.version = $manifest.version
    $bad.packageBytes = [string]$bad.packageBytes
    Sign-Manifest ($utf8.GetBytes(($bad | ConvertTo-Json -Depth 4 -Compress)))
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'Invalid manifest metadata'
    $bad.files[0].name = '../cafe.bat'
    $bad.packageBytes = $manifest.packageBytes
    Sign-Manifest ($utf8.GetBytes(($bad | ConvertTo-Json -Depth 4 -Compress)))
    Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'Invalid manifest payload file'
    $bad.files[0].name = 'cafe.bat'

    foreach ($entryName in @('third.exe','../cafe.bat','CAFE.BAT','cafe.bat')) {
        [IO.File]::WriteAllBytes($zipPath, $zipBytes)
        $zipHandle = [IO.File]::Open($zipPath, [IO.FileMode]::Open)
        $archive = $null
        try {
            $archive = New-Object IO.Compression.ZipArchive($zipHandle, [IO.Compression.ZipArchiveMode]::Update)
            if ($entryName -ne 'third.exe') { $archive.GetEntry('HomeRemote.ps1').Delete() }
            $entry = $archive.CreateEntry($entryName)
            $stream = $entry.Open()
            try { $stream.WriteByte(1) } finally { $stream.Dispose() }
        } finally {
            if ($null -ne $archive) { $archive.Dispose() }
            $zipHandle.Dispose()
        }
        $bad.packageBytes = (Get-Item -LiteralPath $zipPath).Length
        $bad.packageSha256 = (Get-FileHash -LiteralPath $zipPath).Hash.ToLowerInvariant()
        Sign-Manifest ($utf8.GetBytes(($bad | ConvertTo-Json -Depth 4 -Compress)))
        Assert-Fails { & $producer -ReleaseDirectory $output -PublicKeyPath $public } 'Unexpected archive entry'
    }

    $sample = Join-Path $root 'wrong-input'
    $addonFolder = Join-Path $sample 'home-remote'
    [void][IO.Directory]::CreateDirectory($addonFolder)
    Copy-Item -LiteralPath (Join-Path $repo 'cafe.bat') -Destination (Join-Path $sample 'cafe.bat')
    [IO.File]::WriteAllText((Join-Path $addonFolder 'HomeRemote.ps1'), '# wrong add-on', $utf8)
    $badOutput = Join-Path $root 'must-not-exist'
    Assert-Fails { & $producer -SourceDirectory $sample -OutputDirectory $badOutput -SigningKeyPath $private -PublicKeyPath $public } 'does not match the launcher pin'
    Assert-True (-not (Test-Path -LiteralPath $badOutput)) 'invalid inputs never publish partial outputs'
    Write-Output 'Managed Cafe release package verification passed.'
} finally {
    foreach ($key in $keys) { $key.Dispose() }
    # Unique generated test folder only; remove specific files/folders, never the user's working tree.
    if ([IO.Directory]::Exists($output)) { foreach ($name in @($zipName,$manifestName,$sigName)) { [IO.File]::Delete((Join-Path $output $name)) } }
    if ([IO.Directory]::Exists($output)) { [IO.Directory]::Delete($output) }
    [IO.File]::Delete($private)
    [IO.File]::Delete($public)
    [IO.File]::Delete($wrong)
    $sample = Join-Path $root 'wrong-input'
    $addonFolder = Join-Path $sample 'home-remote'
    if ([IO.Directory]::Exists($addonFolder)) {
        [IO.File]::Delete((Join-Path $addonFolder 'HomeRemote.ps1'))
        [IO.Directory]::Delete($addonFolder)
    }
    if ([IO.Directory]::Exists($sample)) {
        [IO.File]::Delete((Join-Path $sample 'cafe.bat'))
        [IO.Directory]::Delete($sample)
    }
    [IO.Directory]::Delete($root)
}