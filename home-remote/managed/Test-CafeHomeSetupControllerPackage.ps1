$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$module = Import-Module (Join-Path $PSScriptRoot 'CafeHomeSetupControllerPackage.psm1') -Force -PassThru
$root = Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeSetupControllerFixture-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($root)
$manifestPath = $null

function Assert-HomeSetup([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Assert-HomeSetupThrows([scriptblock]$Block, [string]$Expected) {
    $caught = $null
    try { & $Block } catch { $caught = $_.Exception.Message }
    if (-not $caught -or $caught -notlike ('*' + $Expected + '*')) { throw "Expected rejection: $Expected. Got: $caught" }
}

try {
    $exe = Join-Path $root 'CafeManagedUpdateHost.exe'
    $pub = Join-Path $root 'fixture.xml'
    $out = Join-Path $root 'unsigned'
    # Inert, not a usable PE. Nothing in this fixture executes the file.
    [IO.File]::WriteAllBytes($exe, [byte[]]@(0x4d, 0x5a, 0, 0x63, 0x61, 0x66, 0x65))
    [IO.File]::WriteAllText($pub, '<fixture/>', [Text.UTF8Encoding]::new($false))
    $pin = (Get-FileHash -LiteralPath $pub -Algorithm SHA256).Hash.ToLowerInvariant()

    Assert-HomeSetupThrows { New-CafeHomeSetupControllerPackage $exe $pub '2026.12.19.7' $out } 'pinned public fingerprint'
    Assert-HomeSetup (-not (Test-Path -LiteralPath $out)) 'Rejected production input created output.'
    $result = & $module { param($e,$p,$o,$f)
        New-HomeSetupControllerPackageInternal $e $p '2026.12.19.7' $o $f
    } $exe $pub $out $pin
    $files = @(Get-ChildItem -LiteralPath $out -File | Sort-Object Name | ForEach-Object Name)
    Assert-HomeSetup (($files -join ',') -ceq 'CafeManagedUpdateHost.exe,home-setup-controller.json,home-setup-publisher.xml') 'Unexpected output file set.'
    $manifestPath = Join-Path $out 'home-setup-controller.json'
    $data = [IO.File]::ReadAllBytes($manifestPath)
    Assert-HomeSetup ($data[0] -eq 0x7b -and $data[$data.Length-1] -eq 0x7d -and $data.Length -le 4096) 'Manifest is not the expected bounded BOM-free JSON.'
    $manifest = [Text.UTF8Encoding]::new($false, $true).GetString($data) | ConvertFrom-Json
    Assert-HomeSetup ((@($manifest.PSObject.Properties.Name | Sort-Object) -join ',') -ceq 'bytes,schema,scope,sha256,version') 'Unexpected schema properties.'
    Assert-HomeSetup ($manifest.schema -eq 1 -and $manifest.scope -ceq 'CafeHomeMigrationController' -and $manifest.version -ceq '2026.12.19.7') 'Version or scope mismatch.'
    $exeHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $copiedExeHash = (Get-FileHash -LiteralPath (Join-Path $out 'CafeManagedUpdateHost.exe') -Algorithm SHA256).Hash.ToLowerInvariant()
    $copiedPubHash = (Get-FileHash -LiteralPath (Join-Path $out 'home-setup-publisher.xml') -Algorithm SHA256).Hash.ToLowerInvariant()
    Assert-HomeSetup ($manifest.sha256 -ceq $exeHash -and $copiedExeHash -ceq $exeHash -and $manifest.bytes -eq 7) 'Manifest does not bind the exact EXE bytes.'
    Assert-HomeSetup ($copiedPubHash -ceq $pin -and $result.PublisherSha256 -ceq $pin -and $result.Status -ceq 'PreparedUnsigned') 'Publisher bytes or status changed.'
    $manifestBefore = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Assert-HomeSetup ($result.ManifestSha256 -ceq $manifestBefore) 'The handoff digest does not match the manifest.'

    Assert-HomeSetupThrows { & $module { param($e,$p,$o,$f)
        New-HomeSetupControllerPackageInternal $e $p '2026.12.19.7' $o $f
    } $exe $pub $out $pin } 'directory must be new'
    Assert-HomeSetup (((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()) -ceq $manifestBefore) 'An existing manifest changed.'

    foreach ($version in @('2026.2.19.7','2026.12.19.0','2026.02.30.7','2026.12.19.0000000001')) {
        Assert-HomeSetupThrows { & $module { param($e,$p,$o,$f,$v)
            New-HomeSetupControllerPackageInternal $e $p $v $o $f
        } $exe $pub (Join-Path $root 'never-created') $pin $version } 'Version must'
    }
    [IO.File]::WriteAllBytes($pub, [byte[]]::new(8193))
    Assert-HomeSetupThrows { & $module { param($e,$p,$o,$f)
        New-HomeSetupControllerPackageInternal $e $p '2026.12.19.7' $o $f
    } $exe $pub (Join-Path $root 'never-created') $pin } 'file limits'
    Assert-HomeSetup (-not (Test-Path -LiteralPath (Join-Path $root 'never-created'))) 'Invalid input left an output directory.'
    Write-Output 'PASS: detached Home setup manifest binds exact bytes; no signature or installation.'
} finally {
    # Only remove explicitly named files from the unique fixture location.
    foreach ($f in @($exe,$pub,$manifestPath,(Join-Path $out 'CafeManagedUpdateHost.exe'),(Join-Path $out 'home-setup-publisher.xml'))) {
        if ($f) { [IO.File]::Delete($f) }
    }
    if ([IO.Directory]::Exists($out)) { [IO.Directory]::Delete($out) }
    [IO.Directory]::Delete($root)
    Remove-Module $module
}
