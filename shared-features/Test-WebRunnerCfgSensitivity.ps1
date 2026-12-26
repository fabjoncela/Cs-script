# Run with Windows PowerShell 5.1. The runner uses its real headless handoff with a disposable profile fixture.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$lines = [IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker = [Array]::IndexOf($lines, '# POWERSHELL_GUI')
if ($marker -lt 0) { throw 'Missing CafeLauncher PowerShell marker.' }
$source = [string]::Join("`n", $lines[($marker + 1)..($lines.Length - 1)])
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0].Message }

$names = @(
    'Expand-CafeFeatureSource', 'ConvertTo-CafeCS2Sensitivity', 'Get-CafeCS2CfgSensitivity', 'ConvertTo-CafeGraphicsPreset',
    'ConvertFrom-CafeCloudJson', 'Assert-CafeCloudSnapshot', 'Initialize-CafeGraphicsHistoryValidation', 'Get-CafeBackendProfileHistoryRevision',
    'Get-CafeWebActionSnapshot', 'New-CafeWebProfileActionEnvelope', 'Invoke-CafeWebApplyProfile', 'Invoke-CafeWebApplyGraphics'
)
$functions = foreach ($name in $names) {
    $definitions = @($ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true))
    if ($definitions.Count -ne 1) { throw "Expected one definition of $name." }
    $definitions[0].Extent.Text
}
$dispatch = @($ast.FindAll({
    param($node)
    $node -is [Management.Automation.Language.IfStatementAst] -and
        $node.Clauses[0].Item1.Extent.Text.StartsWith('$env:CAFE_WEB_ACTION -in @(''apply-profile'',''apply-graphics'',''do-all'')')
}, $true))
if ($dispatch.Count -ne 1) { throw 'Expected one headless profile dispatch.' }

$workerFixture = @'
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script:CafeHomePlayV2 = $false
$script:GamingProfiles = @{FabMode = @{ConfigFile = 'fab.cfg'; ScalingMode = 2}}
$script:BackendRevisions = @{}
$script:StepResults = @()
$script:RunOutcomes = @()
$script:BackendBaseUrl = 'https://fixture.invalid'
$script:compileAttempts = 0
if ($testMode -in @('Fallback', 'InvalidGraphicsFallback', 'InvalidHistoryDateFallback')) {
    function Add-Type { $script:compileAttempts++; throw 'Fixture compiler unavailable.' }
}
if ($testMode -in @('InvalidGraphics', 'InvalidGraphicsFallback')) { $graphics.Settings.MSAASamples = 3 }

function Get-CafeHttpBytes {
    param([string]$Uri, [int]$MaxBytes)
    if ($Uri -cne 'https://fixture.invalid/v1/profiles/FabMode/history/27' -or $MaxBytes -ne 4194304) {
        throw 'The web action did not use the expected pinned profile revision.'
    }
    $revision = if ($testMode -eq 'InvalidPinnedRevision') { 26 } else { 27 }
    $created = if ($testMode -like 'InvalidHistoryDate*') { 'invalid timestamp' } else { '2026-12-26T02:30:00+02:30' }
    $bundle = @{
        revision = $revision; createdUtc = $created
        profile = @{ProfileName = 'FabMode'; SchemaVersion = 1; CfgDownloadUrl = '/v1/cfg/fab.cfg'}
        graphics = $graphics; cfg = $cfg
    }
    return @{Bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $bundle -Depth 8 -Compress))}
}

function Set-CafeWebActionSnapshot {
    param([string]$ProfileName, $Snapshot)
    if ($testMode -like 'Invalid*') { throw 'An invalid bundle reached the cache boundary.' }
    if ($ProfileName -cne 'FabMode' -or $Snapshot.Cfg -cne $cfg -or $Snapshot.CfgSensitivity -cne '1.25' -or
        $Snapshot.Revision -ne 27 -or $Snapshot.CreatedUtc -cne '2026-12-26T00:00:00.0000000+00:00') {
        throw 'The web action did not receive the expected CFG and normalized sensitivity.'
    }
    $preset = $Snapshot.Graphics
    if ($preset.Settings.Width -ne 1280 -or $preset.Settings.Height -ne 960 -or
        $preset.Settings.RefreshHz -ne 360 -or $preset.RefreshPolicy -cne 'Exact' -or $preset.ScalingMode -ne 2) {
        throw 'The web action did not receive the normalized graphics preset.'
    }
    foreach ($type in @('Cafe.SharedFeatures.CfgSensitivityV1', 'Cafe.SharedFeatures.GraphicsPresetV1', 'Cafe.SharedFeatures.GraphicsHistoryV1')) {
        if ([bool]($type -as [type]) -ne ($testMode -eq 'Compiled')) { throw "The web action used the wrong path for $type." }
    }
    $expectedAttempts = if ($testMode -eq 'Fallback') { 3 } else { 0 }
    if ($script:compileAttempts -ne $expectedAttempts) {
        throw 'The web action did not attempt each optional C# feature exactly once.'
    }
    $script:reachedCacheBoundary = $true
}

function Reset-CafeWebPendingEditsAfterRunnerUpdate {}
function Get-CafeWebPendingReason { return '' }
function Write-CafeWebProgress {}
function Start-CafeWebProgressStage {}
function Complete-CafeWebProgressStage {}
function Get-CafeWebActiveSteamUserId { return 0 }
function Get-PCDiagnostics {
    if (-not $script:reachedCacheBoundary) { throw 'Steam preflight ran before snapshot validation.' }
    return @{Steam = @{Executable = ''}; CS2 = @{Status = 'NOT_DETECTED'; ConfigPath = ''}}
}
function Invoke-GamingProfile { throw 'The fixture must stop before applying settings.' }
function Get-CafeVerifiedGraphicsModulePath {
    if (-not $script:reachedCacheBoundary) { throw 'The graphics module was requested before snapshot validation.' }
    return 'inert-graphics-module'
}
function Invoke-CafeGraphicsPresetCore {
    param([string]$ModeName, $Preset, [switch]$WebAction, [string]$ModulePath)
    if (-not $WebAction -or $ModeName -cne 'FabMode' -or $ModulePath -cne 'inert-graphics-module' -or
        $Preset.Settings.Width -ne 1280 -or $Preset.Settings.MSAASamples -ne 2) {
        throw 'The graphics operation did not receive the validated preset.'
    }
    return @{
        state = 'SKIPPED'; summary = 'Reached the inert graphics adapter.'
        steps = @(@{name = 'Graphics adapter'; status = 'SKIPPED'; detail = 'Fixture did not apply settings.'})
        data = @{executionOutcomeKnown = $true}
    }
}
'@

$runnerSource = [IO.File]::ReadAllText((Join-Path $root 'web-runner/CafeLauncherWebRunner.cs'))
$logPath = 'Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CafeLauncher", "Runner", "logs")'
if ([regex]::Matches($runnerSource, [regex]::Escape($logPath)).Count -ne 1) { throw 'Expected one runner log directory.' }
$runnerSource = $runnerSource.Replace($logPath, 'Environment.GetEnvironmentVariable("CAFE_CFG_TEST_LOG_DIR")')
$runnerSource += @'

public sealed class CafeCfgFixtureTransport : IWebRequestCreate
{
    public static void ValidateLauncher(string path)
    {
        byte[] bytes = File.ReadAllBytes(path);
        var metadata = new Dictionary<string, object> {
            { "path", "cafe.bat" }, { "encoding", "base64" }, { "size", bytes.Length },
            { "sha", CafeLauncherWebRunner.GitBlobSha(bytes) }, { "content", Convert.ToBase64String(bytes) }
        };
        byte[] verified = CafeLauncherWebRunner.ValidateGithubLauncherPayload(metadata);
        if (!CafeLauncherWebRunner.LauncherSupportsAction(verified, "apply-profile") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(verified, "apply-graphics"))
            throw new InvalidOperationException("The runner did not accept the actual launcher payload.");
    }

    public static void BlockNetwork()
    {
        FieldInfo origin = typeof(CafeLauncherWebRunner).GetField("BackendOrigin", BindingFlags.Static | BindingFlags.NonPublic);
        if (!WebRequest.RegisterPrefix((string)origin.GetRawConstantValue() + "/", new CafeCfgFixtureTransport()))
            throw new InvalidOperationException("Could not block live runner requests for this fixture.");
    }

    public static object RunAction(string fixtureBat, string action)
    {
        MethodInfo handoff = typeof(CafeLauncherWebRunner).GetMethod("RunLauncherAction", BindingFlags.Static | BindingFlags.NonPublic);
        return handoff.Invoke(null, new object[] { fixtureBat, new String('a', 43), action, "FabMode", 27, false, "fixture" });
    }

    public WebRequest Create(Uri uri)
    {
        throw new InvalidOperationException("The CFG fixture has no network transport.");
    }
}
'@
Add-Type -TypeDefinition $runnerSource -ReferencedAssemblies System.dll, System.Core.dll, System.Web.Extensions.dll, System.Windows.Forms.dll
[CafeCfgFixtureTransport]::BlockNetwork()
[CafeCfgFixtureTransport]::ValidateLauncher((Join-Path $root 'cafe.bat'))

$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('Cafe-CfgRunner-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixtureRoot)
$fixtureBat = Join-Path $fixtureRoot 'fixture.bat'
$previousLogDir = $env:CAFE_CFG_TEST_LOG_DIR
$graphics = [IO.File]::ReadAllText((Join-Path $root 'graphics/FabMode.json'))
try {
    $env:CAFE_CFG_TEST_LOG_DIR = $fixtureRoot
    $cases = @(
        @{Mode='Compiled'; Action='apply-profile'; Step='Steam/CS2 preflight'}
        @{Mode='Fallback'; Action='apply-profile'; Step='Steam/CS2 preflight'}
        @{Mode='Compiled'; Action='apply-graphics'; Step='Graphics adapter'}
        @{Mode='Fallback'; Action='apply-graphics'; Step='Graphics adapter'}
        @{Mode='InvalidCfg'; Action='apply-profile'; Error='CS2 sensitivity must be a number greater than 0'}
        @{Mode='InvalidGraphics'; Action='apply-graphics'; Error='Out-of-range graphics value: MSAASamples'}
        @{Mode='InvalidGraphicsFallback'; Action='apply-graphics'; Error='Out-of-range graphics value: MSAASamples'}
        @{Mode='InvalidPinnedRevision'; Action='apply-graphics'; Error='Backend returned a different profile history revision.'}
        @{Mode='InvalidHistoryDate'; Action='apply-graphics'; Error='Profile history date is invalid.'}
        @{Mode='InvalidHistoryDateFallback'; Action='apply-graphics'; Error='Profile history date is invalid.'}
    )
    foreach ($case in $cases) {
        $mode = $case.Mode
        $value = if ($mode -eq 'InvalidCfg') { '0' } else { '1.25000' }
        $fixture = @(
            '# POWERSHELL_GUI'
            "`$testMode = '$mode'"
            "`$cfg = 'sensitivity `"$value`" // fixture'"
            "`$graphics = @'`n$graphics`n'@ | ConvertFrom-Json"
            $workerFixture
            $functions
            '$webLogfcRequested = $false'
            $dispatch[0].Extent.Text
        ) -join "`n"
        [IO.File]::WriteAllText($fixtureBat, $fixture)
        $result = [CafeCfgFixtureTransport]::RunAction($fixtureBat, $case.Action)
        if ($case.ContainsKey('Error')) {
            if ($result['state'] -cne 'FAILED' -or -not $result['result']['data']['executionOutcomeKnown'] -or
                -not $result['result']['summary'].Contains($case.Error)) {
                throw "The runner did not reject $mode before applying settings. $($result['result']['summary'])"
            }
        } elseif ($result['state'] -cne 'SKIPPED' -or $result['result']['steps'][0]['name'] -cne $case.Step) {
            throw "The runner did not reach $($case.Step) for $mode. $($result['result']['summary'])"
        }
    }
} finally {
    $env:CAFE_CFG_TEST_LOG_DIR = $previousLogDir
    [IO.File]::Delete($fixtureBat)
    [IO.File]::Delete((Join-Path $fixtureRoot 'runner.log'))
    [IO.File]::Delete((Join-Path $fixtureRoot 'runner.previous.log'))
    [IO.Directory]::Delete($fixtureRoot)
}

Write-Host 'Web Runner Apply Profile and Apply Graphics passed C# validation, compiler fallback, and rejection before settings changes.'
