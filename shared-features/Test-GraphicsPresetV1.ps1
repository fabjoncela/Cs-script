# Windows PowerShell 5.1. Runs Cafe's preset entry point without opening its UI or applying settings.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$lines = [IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker = [Array]::IndexOf($lines, '# POWERSHELL_GUI')
if ($marker -lt 0) { throw 'Missing CafeLauncher PowerShell marker.' }
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseInput(
    ($lines[($marker + 1)..($lines.Length - 1)] -join "`n"), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0].Message }
foreach ($name in @('Expand-CafeFeatureSource', 'ConvertTo-CafeGraphicsPreset')) {
    $definitions = @($ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true))
    if ($definitions.Count -ne 1) { throw "Expected one definition of $name." }
    . ([scriptblock]::Create($definitions[0].Extent.Text))
}

$script:GamingProfiles = @{}
$presets = @{}
foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $root 'graphics') -Filter '*.json' -File | Sort-Object Name)) {
    $preset = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json
    $script:GamingProfiles[$file.BaseName] = @{ScalingMode = $preset.ScalingMode}
    $presets[$file.BaseName] = $preset
}
if ($presets.Count -lt 6) { throw 'Expected at least the six checked-in graphics presets.' }

$cases = @(
    @{Name='Fab default resolution'; Profile='FabMode'; Edit={$preset.Settings.Width=$null; $preset.Settings.Height=$null}; Expect={ $result.Settings.Width -eq 1280 -and $result.Settings.Height -eq 960 }}
    @{Name='Brile default resolution'; Profile='BrileMode'; Edit={$preset.Settings.PSObject.Properties.Remove('Width'); $preset.Settings.PSObject.Properties.Remove('Height')}; Expect={ $result.Settings.Width -eq 1920 -and $result.Settings.Height -eq 1080 }}
    @{Name='Highest without Hz'; Edit={$preset.RefreshPolicy=$null; $preset.Settings.RefreshHz=$null}; Expect={ $result.RefreshPolicy -ceq 'Highest' -and -not $result.Settings.Contains('RefreshHz') }}
    @{Name='Exact casing preserved'; Edit={$preset.RefreshPolicy='eXaCt'}; Expect={ $result.RefreshPolicy -ceq 'eXaCt' -and $result.Settings.RefreshHz -eq 360 }}
    @{Name='Legacy numeric string'; Edit={$preset.Settings.Width=' +1280 '}; Expect={ $result.Settings.Width -is [int] -and $result.Settings.Width -eq 1280 }}
    @{Name='Dictionary and unknown field'; Edit={
        $settings = @{}
        foreach ($field in $preset.Settings.PSObject.Properties) { $settings[$field.Name.ToLowerInvariant()] = $field.Value }
        $settings['Unknown'] = 'untouched'
        $preset.Settings = $settings
    }; Expect={ $result.Settings.Width -eq 1280 -and -not $result.Settings.Contains('Unknown') }}
    @{Name='Scaling fallback'; Profile='BrileMode'; Edit={$preset.ScalingMode=$null}; Expect={ $result.ScalingMode -eq $script:GamingProfiles.BrileMode.ScalingMode }}
    @{Name='Profile mismatch'; Edit={$preset.ProfileName='fabmode'}; Error='Graphics preset profile name mismatch.'}
    @{Name='No settings'; Edit={$preset.Settings=$null}; Error='Graphics preset profile/settings are missing.'}
    @{Name='One dimension'; Edit={$preset.Settings.Height=$null}; Error='Graphics preset must specify both Width and Height, or neither.'}
    @{Name='Invalid number'; Edit={$preset.Settings.Width='1280.5'}; Error='Invalid graphics value: Width'}
    @{Name='Empty field'; Edit={$preset.Settings.Width=''}; Error='Invalid graphics value: Width'}
    @{Name='Outside range'; Edit={$preset.Settings.Width=639}; Error='Out-of-range graphics value: Width'}
    @{Name='Discrete sample count'; Edit={$preset.Settings.MSAASamples=3}; Error='Out-of-range graphics value: MSAASamples'}
    @{Name='Missing required'; Edit={$preset.Settings.ShaderQuality=$null}; Error='Graphics preset is missing ShaderQuality.'}
    @{Name='Unknown refresh policy'; Edit={$preset.RefreshPolicy='Adaptive'}; Error='RefreshPolicy must be Highest or Exact.'}
    @{Name='Exact without Hz'; Edit={$preset.Settings.RefreshHz=$null}; Error='Exact refresh policy requires RefreshHz.'}
    @{Name='Invalid scaling'; Edit={$preset.ScalingMode=4}; Error='ScalingMode must be 2, 3, or 5.'}
    @{Name='Settings error wins'; Edit={$preset.Settings.MSAASamples=3; $preset.ScalingMode='not an integer'}; Error='Out-of-range graphics value: MSAASamples'}
)

function Read-CafeFixtureResults {
    $results = [ordered]@{}
    foreach ($profile in ($presets.Keys | Sort-Object)) {
        $original = $presets[$profile]
        $result = ConvertTo-CafeGraphicsPreset $profile $original
        if ($result.Settings.Count -ne $original.Settings.PSObject.Properties.Name.Count -or
            $result.SchemaVersion -ne 1 -or $result.DisplayPolicy -cne 'ApplyPreset') {
            throw "Checked-in preset $profile was not normalized."
        }
        foreach ($field in $original.Settings.PSObject.Properties) {
            if ($result.Settings[$field.Name] -ne $field.Value) { throw "Unexpected $profile value for $($field.Name)." }
        }
        $results[$profile] = $result
    }
    foreach ($case in $cases) {
        $profile = if ($case.ContainsKey('Profile')) { $case.Profile } else { 'FabMode' }
        $preset = $presets[$profile] | ConvertTo-Json -Depth 8 | ConvertFrom-Json
        & $case.Edit
        $before = $preset | ConvertTo-Json -Depth 8 -Compress
        $result = $null
        $message = $null
        try { $result = ConvertTo-CafeGraphicsPreset $profile $preset }
        catch { $message = $_.Exception.Message }
        if ($case.ContainsKey('Error')) {
            if ($message -cne $case.Error) { throw "Expected '$($case.Error)' for $($case.Name), got '$message'." }
        } elseif ($message -or -not (& $case.Expect)) {
            throw "Unexpected graphics result for $($case.Name). $message"
        }
        if (($preset | ConvertTo-Json -Depth 8 -Compress) -cne $before) { throw "Input changed for $($case.Name)." }
        $results[$case.Name] = if ($message) { $message } else { $result }
    }
    return ($results | ConvertTo-Json -Depth 8 -Compress)
}

$script:compileAttempts = 0
function Add-Type { $script:compileAttempts++; throw 'Fixture compiler unavailable.' }
$fallback = Read-CafeFixtureResults
if ($script:compileAttempts -ne 1 -or ('Cafe.SharedFeatures.GraphicsPresetV1' -as [type])) {
    throw 'Cafe should try the compiler once and continue with the PowerShell adapter.'
}
Remove-Item -LiteralPath Function:\Add-Type
Remove-Variable -Name CafeGraphicsPresetAdapter -Scope Script
$compiled = Read-CafeFixtureResults
if (-not ('Cafe.SharedFeatures.GraphicsPresetV1' -as [type]) -or $compiled -cne $fallback) {
    throw 'Cafe did not load the C# graphics validator or its result differs from PowerShell.'
}
Write-Host "Cafe graphics validation matched for $($presets.Count) checked-in presets and $($cases.Count) boundary cases."


# Compare the exact held-in-source adapter's typed branches on a wider deterministic
# legacy matrix. No save, CFG write, transport, or actual hardware action occurs.
$matrixValues=@($null,'',0,1,2,3,4,8,16,-1,640,7680,4320,600,601,' +1280 ','1.5','1,5','2147483648','abc')
$matrixFields=@($presets.FabMode.Settings.PSObject.Properties.Name)
$comparisonCount=0
$oldCulture=[Threading.Thread]::CurrentThread.CurrentCulture
function Get-MatrixResult($candidate,[type]$validator){
    try { return 'OK:' + ((& $script:CafeGraphicsPresetAdapter 'FabMode' $candidate $validator) | ConvertTo-Json -Depth 8 -Compress) }
    catch { return 'ERR:' + $_.Exception.Message }
}
try {
    foreach($culture in @('en-US','de-DE','tr-TR')){
        [Threading.Thread]::CurrentThread.CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo($culture)
        foreach($field in $matrixFields){
            foreach($value in $matrixValues){
                $candidate=$presets.FabMode|ConvertTo-Json -Depth 8|ConvertFrom-Json
                $candidate.Settings.$field=$value
                $before=$candidate|ConvertTo-Json -Depth 8 -Compress
                $legacy=Get-MatrixResult $candidate $null
                $native=Get-MatrixResult $candidate ('Cafe.SharedFeatures.GraphicsPresetV1' -as [type])
                if(-not [string]::Equals($legacy,$native,[StringComparison]::Ordinal)){throw "Matrix mismatch $culture/$field value index $comparisonCount"}
                if(($candidate|ConvertTo-Json -Depth 8 -Compress) -cne $before){throw 'Matrix input changed.'}
                $comparisonCount++
            }
        }
    }
}finally{[Threading.Thread]::CurrentThread.CurrentCulture=$oldCulture}
if($comparisonCount -lt 1060){throw 'Legacy graphics matrix unexpectedly narrowed.'}
Write-Host "Legacy graphics matrix $comparisonCount C# versus PowerShell comparisons passed."
