# Windows PowerShell 5.1: every checked-in profile CFG must define one valid sensitivity.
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
foreach($name in @('Expand-CafeFeatureSource','ConvertTo-CafeCS2Sensitivity','Get-CafeCS2CfgSensitivity')){
    $functions=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object {$_.Name -eq $name})
    if($functions.Count -ne 1){throw ('Missing or duplicate CFG sensitivity function: '+$name)}
    Invoke-Expression $functions[0].Extent.Text
}
foreach($feature in @(
    @{Function='ConvertTo-CafeGraphicsPreset'; Sources=@('Invoke-GraphicsPresetValidation.ps1','GraphicsPresetV1.cs')}
    @{Function='Initialize-CafeGraphicsHistoryValidation'; Sources=@('Invoke-GraphicsHistoryValidation.ps1','Get-PinnedProfileRevision.ps1','GraphicsHistoryV1.cs')}
    @{Function='Get-CafeCS2CfgSensitivity'; Sources=@('CfgSensitivityV1.cs')}
    @{Function='New-CafeGraphicsHistoryWorker'; Sources=@('GraphicsHistoryBackgroundWorker.cs')}
    @{Function='New-CafeProfileHistoryWorker'; Sources=@('ProfileHistoryBackgroundWorker.cs')}
)){
    $factory=$ast.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $feature.Function},$true)
    if(-not $factory){throw ('Missing embedded source factory: '+$feature.Function)}
    $embedded=[regex]::Matches($factory.Extent.Text,"Expand-CafeFeatureSource '([A-Za-z0-9+/=]+)'")
    if($embedded.Count -ne 1){throw ('Expected one embedded source payload: '+$feature.Function)}
    $canonical=$(foreach($filename in $feature.Sources){
        $file=[IO.File]::ReadAllText((Join-Path (Join-Path $root 'shared-features') $filename))
        ($file -replace '\r\n',"`n").TrimEnd()
    }) -join [char]0
    $decoded=Expand-CafeFeatureSource $embedded[0].Groups[1].Value
    if($decoded -cne $canonical){
        throw ('Refresh the embedded sources with shared-features/pack_sources.py: '+$feature.Function)
    }
}
function Assert-True {param([bool]$Value,[string]$Message);if(-not $Value){throw $Message}}

$cfgFiles=@(Get-ChildItem -LiteralPath $root -Filter '*.cfg' -File | Sort-Object Name)
if($cfgFiles.Count -eq 0){throw 'No checked-in profile CFG files were found.'}
foreach($cfgFile in $cfgFiles){
    $content=[IO.File]::ReadAllText($cfgFile.FullName)
    $sensitivity=Get-CafeCS2CfgSensitivity -Content $content
    Assert-True (-not [string]::IsNullOrWhiteSpace($sensitivity)) ($cfgFile.Name+' has no valid sensitivity.')
}
if(-not ('Cafe.SharedFeatures.CfgSensitivityV1' -as [type])){throw 'The embedded C# parser did not load in this test host.'}
foreach($invalid in @('', ('bind "r" "+reload"'+"`n"), ('sensitivity "1"'+"`n"+'sensitivity "2"'+"`n"), ('sensitivity "0"'+"`n"), ('sensitivity "20.1"'+"`n"), ('sensitivity'+"`n"), ('sensitivity nope'+"`n"))){
    $failed=$false
    try{[void](Get-CafeCS2CfgSensitivity -Content $invalid)}catch{$failed=$true}
    Assert-True $failed ('Invalid profile CFG sensitivity was accepted: '+$invalid)
}

$export=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Export-ProfileValues'},$true)|Select-Object -First 1)
$import=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Import-ProfileValues'},$true)|Select-Object -First 1)
$install=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Install-ProfileCfg'},$true)|Select-Object -First 1)
if($export.Count -ne 1 -or $export[0].Extent.Text -match 'CS2Sensitivity'){throw 'Profile export must not write the retired JSON sensitivity field.'}
if($import.Count -ne 1 -or $import[0].Extent.Text -match "'CS2Sensitivity'"){throw 'Profile import must ignore the retired JSON sensitivity field.'}
if($install.Count -ne 1 -or $install[0].Extent.Text -notmatch 'Get-CafeCS2CfgSensitivity' -or $install[0].Extent.Text -match '\$CS2Sensitivity'){
    throw 'Profile CFG install must validate and use its own sensitivity without a JSON override.'
}
if($source -match 'Install-ProfileCfg[^\r\n]*-CS2Sensitivity'){throw 'A profile Apply call still passes a JSON sensitivity override to Install-ProfileCfg.'}
foreach($profileJson in @(Get-ChildItem -LiteralPath (Join-Path $root 'profiles') -Filter '*.json' -File)){
    $profile=Get-Content -LiteralPath $profileJson.FullName -Raw|ConvertFrom-Json -ErrorAction Stop
    if($profile.PSObject.Properties['CS2Sensitivity']){throw ($profileJson.Name+' still contains legacy CS2Sensitivity.')}
}
Write-Host 'Profile CFG sensitivity tests passed.'
