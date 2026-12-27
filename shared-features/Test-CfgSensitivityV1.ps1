# Run with Windows PowerShell 5.1. Compile in memory and exercise only the extracted legacy functions.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion -lt [version]'5.1') {
    throw 'Run this fixture with Windows PowerShell 5.1.'
}

$root = Split-Path -Parent $PSScriptRoot
$lines = [IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker = [Array]::IndexOf($lines, '# POWERSHELL_GUI')
if ($marker -lt 0) { throw 'Missing CafeLauncher PowerShell marker.' }
$source = [string]::Join("`n", $lines[($marker + 1)..($lines.Length - 1)])
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0].Message }

foreach ($name in @('Expand-CafeFeatureSource', 'ConvertTo-CafeCS2Sensitivity', 'Get-CafeCS2CfgSensitivity')) {
    $definitions = @($ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true))
    if ($definitions.Count -ne 1) { throw "Expected one definition of $name." }
    . ([scriptblock]::Create($definitions[0].Extent.Text))
}

$fixtures = @(
    @{ Name = 'quoted CRLF'; Cfg = "`tSeNsItIvItY `" 1.25000 `" // keep this`r`nbind r +reload`r`n"; Value = '1.25'; Error = 'None' }
    @{ Name = 'plain LF at end'; Cfg = "// sensitivity 3`nsensitivity 20"; Value = '20'; Error = 'None' }
    @{ Name = 'rounding'; Cfg = 'sensitivity 0.12346'; Value = '0.1235'; Error = 'None' }
    @{ Name = 'tiny legacy value'; Cfg = 'sensitivity 0.00001'; Value = '0'; Error = 'None' }
    @{ Name = 'empty'; Cfg = ''; Value = $null; Error = 'MissingCommand' }
    @{ Name = 'comment only'; Cfg = '// sensitivity 1'; Value = $null; Error = 'MissingCommand' }
    @{ Name = 'duplicates'; Cfg = "sensitivity 1`nsensitivity bad`nsensitivity 2"; Value = $null; Error = 'MultipleCommands' }
    @{ Name = 'no argument'; Cfg = 'sensitivity'; Value = $null; Error = 'InvalidCommand' }
    @{ Name = 'extra argument'; Cfg = 'sensitivity 1 2'; Value = $null; Error = 'InvalidCommand' }
    @{ Name = 'zero'; Cfg = 'sensitivity 0'; Value = $null; Error = 'InvalidValue' }
    @{ Name = 'over maximum'; Cfg = 'sensitivity 20.0001'; Value = $null; Error = 'InvalidValue' }
    @{ Name = 'comma'; Cfg = 'sensitivity 1,5'; Value = $null; Error = 'InvalidValue' }
    @{ Name = 'exponent'; Cfg = 'sensitivity 1e0'; Value = $null; Error = 'InvalidValue' }
)

$golden = @{
    'arli.cfg' = '1.2'; 'arml.cfg' = '1'; 'brile.cfg' = '1.2'
    'fab.cfg' = '1.2'; 'oli.cfg' = '1.2'; 'prov.cfg' = '1.7'
}
foreach ($file in (Get-ChildItem -LiteralPath $root -Filter '*.cfg' -File)) {
    if (-not $golden.ContainsKey($file.Name)) { throw "Missing golden value for $($file.Name)." }
    $fixtures += @{
        Name = $file.Name; Cfg = [IO.File]::ReadAllText($file.FullName)
        Value = $golden[$file.Name]; Error = 'None'
    }
    $golden.Remove($file.Name)
}
if ($golden.Count) { throw "Missing profile fixture files: $($golden.Keys -join ', ')." }

$failureMessages = @{
    MissingCommand = 'CFG must contain exactly one active sensitivity command; found 0.'
    MultipleCommands = 'CFG must contain exactly one active sensitivity command; found 3.'
    InvalidCommand = 'CFG sensitivity command has an invalid format.'
    InvalidValue = 'CS2 sensitivity must be a number greater than 0 and at most 20.'
}

function Test-CafeSensitivityEntryPoint {
    param([string]$Mode)
    foreach ($culture in @('en-US', 'de-DE')) {
        [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo($culture)
        foreach ($fixture in $fixtures) {
            $value = $null
            $message = $null
            try { $value = Get-CafeCS2CfgSensitivity -Content $fixture.Cfg }
            catch { $message = $_.Exception.Message }
            if ($fixture.Name -eq 'empty') {
                if (-not $message) { throw "Cafe accepted an empty argument in $Mode." }
                continue
            }
            if ($fixture.Value -cne $value -or $failureMessages[$fixture.Error] -cne $message) {
                throw "Cafe $Mode result mismatch in $culture for $($fixture.Name)."
            }
        }
    }
}

$previousCulture = [Threading.Thread]::CurrentThread.CurrentCulture
try {
    $script:compileAttempts = 0
    function Add-Type { $script:compileAttempts++; throw 'Fixture compiler unavailable.' }
    Test-CafeSensitivityEntryPoint 'PowerShell fallback'
    if ($script:compileAttempts -ne 1 -or ('Cafe.SharedFeatures.CfgSensitivityV1' -as [type])) {
        throw 'The fallback should attempt initialization once and leave the C# parser unloaded.'
    }
    Remove-Item -LiteralPath Function:\Add-Type
    Remove-Variable -Name CafeCfgSensitivityCompilerUnavailable -Scope Script
    Test-CafeSensitivityEntryPoint 'C# parser'
    if (-not ('Cafe.SharedFeatures.CfgSensitivityV1' -as [type])) { throw 'The Cafe entry point did not compile its parser.' }

    foreach ($culture in @('en-US', 'de-DE')) {
        [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo($culture)
        foreach ($fixture in $fixtures) {
            $actual = [Cafe.SharedFeatures.CfgSensitivityV1]::Parse($fixture.Cfg)
            if ($actual.Error.ToString() -cne $fixture.Error -or $fixture.Value -cne $actual.NormalizedValue) {
                throw "C# contract mismatch in $culture for $($fixture.Name)."
            }

        }
    }

    [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    if ((Get-CafeCS2CfgSensitivity -Content 'SENSITIVITY 1.5') -cne '1.5') {
        throw 'Command matching must use invariant casing.'
    }
} finally {
    [Threading.Thread]::CurrentThread.CurrentCulture = $previousCulture
}

Write-Host "Cafe C# sensitivity and PowerShell fallback passed $($fixtures.Count) cases in en-US and de-DE. C# casing passed in tr-TR."
