Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

$root=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'Missing CafeLauncher PowerShell marker.'}
$source=[string]::Join([Environment]::NewLine,[string[]]$lines[($marker+1)..($lines.Length-1)])
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw ('Launcher syntax failed: '+$errors[0].Message)}
foreach($name in @('Expand-CafeFeatureSource','Get-CafeCfgFileSha256','ConvertTo-CafeCS2Sensitivity','Get-CafeCS2CfgSensitivity','Install-ProfileCfg')){
    $functions=@($ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true))
    if($functions.Count -ne 1){throw ('Missing or duplicate production function: '+$name)}
    Invoke-Expression $functions[0].Extent.Text
}

$testRoot=Join-Path $env:TEMP ('CafeLauncher-ProfileCfgInstall-'+[Guid]::NewGuid().ToString('N'))
$cfgDirectory=Join-Path $testRoot 'steamapps\common\Counter-Strike Global Offensive\game\csgo\cfg'
$oldLocalAppData=$env:LOCALAPPDATA
try{
    [void](New-Item -ItemType Directory -Path $cfgDirectory -Force)
    $env:LOCALAPPDATA=Join-Path $testRoot 'local'
    $script:TestCfgDirectory=$cfgDirectory
    $script:TestCfgContent="// selected profile fixture`r`nsensitivity `"2.25`"`r`ncl_crosshairsize `"3`"`r`n"
    $destination=Join-Path $cfgDirectory 'arli.cfg'
    $previousContent="sensitivity `"1.00`"`r`n"
    [IO.File]::WriteAllText($destination,$previousContent,(New-Object Text.UTF8Encoding($false)))

    function Write-Log {param([string]$Message,[string]$Level)}
    function Get-ProfileCfgSource {
        param([string]$CfgName,[string]$DownloadUrl,[switch]$CloudPreferred,$CloudSnapshot,[switch]$UseSnapshotOnly)
        return [pscustomobject]@{Type='Content';Value=$script:TestCfgContent;RememberUrl=$false}
    }
    function Find-CS2ConfigFolder {param([switch]$NoPrompt);return $script:TestCfgDirectory}

    function Get-FileHash {throw 'Get-FileHash deliberately unavailable in the worker fixture.'}
    $installed=Install-ProfileCfg -Silent -CfgName 'arli.cfg' -CfgDirectory $cfgDirectory
    if($installed -ne $true){throw 'Production CFG installer did not report success.'}
    $expectedHash=(Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath (Join-Path $env:LOCALAPPDATA 'CafeLauncher\cfg-cache\arli.cfg') -Algorithm SHA256).Hash
    $actualHash=(Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    if($actualHash -cne $expectedHash){throw 'Installed CFG hash differs from the selected profile source.'}
    $backups=@(Get-ChildItem -LiteralPath $cfgDirectory -Filter 'arli.cfg.backup-*' -File)
    if($backups.Count -ne 1 -or [IO.File]::ReadAllText($backups[0].FullName) -cne $previousContent){
        throw 'The previous CFG was not preserved before replacing it.'
    }

    $script:TestCfgDirectory=Join-Path $testRoot 'wrong-target\game\csgo\cfg'
    $unchanged=[IO.File]::ReadAllText($destination)
    if(Install-ProfileCfg -Silent -CfgName 'arli.cfg' -CfgDirectory $cfgDirectory){
        throw 'The installer accepted a CFG target that differed from the currently detected CS2 folder.'
    }
    if([IO.File]::ReadAllText($destination) -cne $unchanged){throw 'A changed CFG target modified the installed file.'}
    Write-Host 'PASS: production CFG installer copied and SHA-256-verified the selected file, backed up the previous CFG, and refused a changed target.'
}finally{
    $env:LOCALAPPDATA=$oldLocalAppData
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $tempRoot=[IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')+'\'
    if(-not $resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase)){
        throw 'Refusing to remove a CFG test fixture outside the TEMP directory.'
    }
    Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue
}
