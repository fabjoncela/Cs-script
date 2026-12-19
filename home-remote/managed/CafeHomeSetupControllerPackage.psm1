Set-StrictMode -Version Latest

$script:HomeSetupPublisherFingerprint = '150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'

function Get-HomeSetupSha256([byte[]]$Bytes) {
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($algorithm.ComputeHash($Bytes)).Replace('-', '').ToLowerInvariant() }
    finally { $algorithm.Dispose() }
}

function Read-HomeSetupInput([string]$Path, [int]$MaxBytes) {
    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Use a regular local file in the offline staging workspace.'
    }
    $stream = [IO.File]::Open($item.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $length = $stream.Length
        if ($length -lt 1 -or $length -gt $MaxBytes) { throw 'Input exceeds the Home setup file limits.' }
        $bytes = [byte[]]::new([int]$length)
        for ($offset = 0; $offset -lt $bytes.Length;) {
            $read = $stream.Read($bytes, $offset, $bytes.Length - $offset)
            if ($read -eq 0) { throw 'Input changed during preparation.' }
            $offset += $read
        }
        if ($stream.ReadByte() -ne -1) { throw 'Input changed during preparation.' }
        return ,$bytes
    } finally { $stream.Dispose() }
}

# The exported command pins the real publisher. The internal parameter exists
# so the disposable fixture can prove byte preservation without production artifacts.
function New-HomeSetupControllerPackageInternal {
    param([string]$ControllerPath, [string]$PublisherPath, [string]$Version,
          [string]$OutputDirectory, [string]$RequiredPublisherFingerprint)
    if ($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z') {
        throw 'Version must be YYYY.MM.DD.N with a positive release number.'
    }
    $date = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($Version.Substring(0, 10), 'yyyy.MM.dd', [Globalization.CultureInfo]::InvariantCulture,
                                     [Globalization.DateTimeStyles]::None, [ref]$date)) {
        throw 'Version must contain a valid calendar date.'
    }
    if ([IO.Path]::GetFileName($ControllerPath) -cne 'CafeManagedUpdateHost.exe') {
        throw 'The reviewed executable must be named CafeManagedUpdateHost.exe.'
    }

    [byte[]]$exe = Read-HomeSetupInput $ControllerPath (32MB)
    if ($exe.Length -lt 2 -or $exe[0] -ne 0x4d -or $exe[1] -ne 0x5a) {
        throw 'The controller is not an MZ executable file.'
    }
    [byte[]]$publisher = Read-HomeSetupInput $PublisherPath 8192
    $publisherDigest = Get-HomeSetupSha256 $publisher
    if ($publisherDigest -cne $RequiredPublisherFingerprint) {
        throw 'The publisher file does not match the pinned public fingerprint.'
    }
    $exeDigest = Get-HomeSetupSha256 $exe
    $names = @('CafeManagedUpdateHost.exe', 'home-setup-publisher.xml', 'home-setup-controller.json')
    $manifest = [ordered]@{
        schema = 1
        scope = 'CafeHomeMigrationController'
        version = $Version
        sha256 = $exeDigest
        bytes = $exe.Length
    }
    [byte[]]$manifestBytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $manifest -Compress))
    if ($manifestBytes.Length -gt 4096) { throw 'Manifest exceeds the Home setup metadata limit.' }

    $provider = $null
    $drive = $null
    $output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { throw 'OutputDirectory must be a file-system path.' }
    $output = [IO.Path]::GetFullPath($output).TrimEnd([char[]]@('\', '/'))
    $parent = [IO.Path]::GetDirectoryName($output)
    if (-not $parent -or -not [IO.Directory]::Exists($parent)) { throw 'The output parent must already exist.' }
    if (Test-Path -LiteralPath $output -ErrorAction Stop) { throw 'The output directory must be new; existing files are never changed.' }

    $stage = [IO.Path]::Combine($parent, '.cafe-home-setup-' + [guid]::NewGuid().ToString('N'))
    $published = $false
    try {
        $null = [IO.Directory]::CreateDirectory($stage)
        [IO.File]::WriteAllBytes([IO.Path]::Combine($stage, $names[0]), $exe)
        [IO.File]::WriteAllBytes([IO.Path]::Combine($stage, $names[1]), $publisher)
        [IO.File]::WriteAllBytes([IO.Path]::Combine($stage, $names[2]), $manifestBytes)
        # Move refuses to replace a directory even if one appeared after Test-Path.
        [IO.Directory]::Move($stage, $output)
        $published = $true
    } finally {
        if (-not $published -and [IO.Directory]::Exists($stage)) {
            foreach ($name in $names) { [IO.File]::Delete([IO.Path]::Combine($stage, $name)) }
            [IO.Directory]::Delete($stage)
        }
    }
    [pscustomobject]@{
        Status = 'PreparedUnsigned'
        Version = $Version
        ControllerSha256 = $exeDigest
        ControllerBytes = $exe.Length
        PublisherSha256 = $publisherDigest
        ManifestSha256 = Get-HomeSetupSha256 $manifestBytes
        Directory = $output
    }
}

function New-CafeHomeSetupControllerPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ControllerPath,
        [Parameter(Mandatory)][string]$PublisherPath,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$OutputDirectory
    )
    New-HomeSetupControllerPackageInternal -ControllerPath $ControllerPath -PublisherPath $PublisherPath -Version $Version -OutputDirectory $OutputDirectory -RequiredPublisherFingerprint $script:HomeSetupPublisherFingerprint
}

Export-ModuleMember -Function New-CafeHomeSetupControllerPackage
