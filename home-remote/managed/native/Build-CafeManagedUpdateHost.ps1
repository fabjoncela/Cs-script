#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$Fixture,[switch]$ControllerPreview,[switch]$ReleaseCandidate
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$buildKinds=@(@($Fixture,$ControllerPreview,$ReleaseCandidate)|Where-Object {$_.IsPresent})
if ($buildKinds.Count -gt 1) { throw 'Choose one build kind.' }
if ($buildKinds.Count -eq 0) {
    throw 'Production deployment has not been verified. No production executable was built.'
}
$entry = 'Invoke-CafeManagedHomeController.ps1'
$managed = Split-Path -Parent $PSScriptRoot
$source = if ($Fixture) { Join-Path $PSScriptRoot 'fixture' } else { $managed }
$dependencyNames = if ($Fixture) { @('CafeHomeControllerFixture.psm1') } else {
    @('CafeManagedBootstrapProvision.psm1', 'CafeManagedCore.psm1', 'CafeManagedDesktop.psm1', 'CafeManagedGitHub.psm1',
      'CafeManagedHomeCleanEnrollment.psm1', 'CafeManagedHomeDesktopShortcutRoute.psm1', 'CafeManagedHomeDesktopTransition.psm1',
      'CafeManagedHomeInstallPreflight.psm1', 'CafeManagedHomeNativeRouteEvidence.psm1',
      'CafeManagedHomeOwnerExclusion.psm1', 'CafeManagedHomeRouteFinalization.psm1',
      'CafeManagedHomeScheduledRoute.psm1', 'CafeManagedHomeSessionObservation.psm1', 'CafeManagedHomeSetupTransaction.psm1', 'CafeManagedHomeSignInRoute.psm1', 'CafeManagedHomeSignInTaskRoute.psm1', 'CafeManagedMigration.psm1',
      'CafeManagedSetup.psm1', 'CafeManagedSupervisor.psm1', 'CafeManagedTaskApply.psm1',
      'CafeManagedTaskPlan.psm1', 'CafeManagedWindowsLifecycle.psm1')
}
if (-not (Test-Path -LiteralPath (Join-Path $source $entry) -PathType Leaf)) {
    if ($Fixture) { throw 'The fixed inert Home controller fixture entry is missing.' }
    throw 'Home controller implementation is missing: the reviewed managed/Invoke-CafeManagedHomeController.ps1 must exist. No production executable was built.'
}

$provider = $null
$drive = $null
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory, [ref]$provider, [ref]$drive)
if ($provider.Name -ne 'FileSystem') { throw 'OutputDirectory must be a file-system path.' }
$output = [IO.Path]::GetFullPath($output)
$parent = [IO.Path]::GetDirectoryName($output)
if (-not $parent -or -not [IO.Directory]::Exists($parent) -or (Test-Path -LiteralPath $output)) {
    throw 'Use a new output directory with an existing parent.'
}
$windows = [Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
$framework = Join-Path $windows 'Microsoft.NET\Framework64\v4.0.30319'
$csc = Join-Path $framework 'csc.exe'
if (-not (Test-Path -LiteralPath $csc -PathType Leaf)) { throw 'The fixed x64 Windows .NET Framework compiler is unavailable.' }
$stage = Join-Path $parent ('.cafe-home-native-build-' + [guid]::NewGuid().ToString('N'))
$stageFiles = [Collections.Generic.List[string]]::new()
$publicStage = Join-Path $stage 'output'
$exeName = if ($Fixture) { 'CafeManagedUpdateHost.Fixture.exe' } elseif ($ReleaseCandidate) { 'CafeManagedUpdateHost.exe' } else { 'CafeManagedUpdateHost.Preview.exe' }
$exe = Join-Path $publicStage $exeName
try {
    $null = [IO.Directory]::CreateDirectory($publicStage)
    $declarations = [Collections.Generic.List[string]]::new()
    $resourceArgs = [Collections.Generic.List[string]]::new()
    $total = 0L
    $null = $declarations.Add('namespace CafeLauncher.HomeController { internal static class ControllerBundle {')
    $null = $declarations.Add('internal static readonly string[][] Files = new string[][] {')
    foreach ($name in (@($entry) + @($dependencyNames))) {
        $item = Get-Item -LiteralPath (Join-Path $source $name)
        if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $item.Length -lt 1 -or $item.Length -gt 2MB) { throw "Missing or unsafe fixed controller source: $name" }
        $snapshot = Join-Path $stage $name
        $null = $stageFiles.Add($snapshot)
        [IO.File]::Copy($item.FullName, $snapshot, $false)
        $size = ([IO.FileInfo]::new($snapshot)).Length
        $total += $size
        if ($size -lt 1 -or $size -gt 2MB -or $total -gt 8MB) { throw 'Controller source bundle exceeds the fixed input limits.' }
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($snapshot, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count -gt 0) { throw "Fixed source did not parse in Windows PowerShell: $name" }
        # Each sibling import must be present in the reviewed private resources.
        # Check the closed list against every build snapshot before compiling.
        # Imports rooted in the separately verified bootstrap are not siblings.
        $imports = $ast.FindAll({
            param($node)
            $node -is [Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -in @('Import-Module', 'Microsoft.PowerShell.Core\Import-Module')
        }, $true)
        foreach ($import in $imports) {
            foreach ($arg in $import.CommandElements) {
                if ($arg -isnot [Management.Automation.Language.ParenExpressionAst]) { continue }
                $elements = @($arg.Pipeline.PipelineElements)
                if ($elements.Count -ne 1 -or $elements[0] -isnot [Management.Automation.Language.CommandAst] -or
                    $elements[0].GetCommandName() -ne 'Join-Path') { continue }
                $join = $elements[0].CommandElements
                if ($join.Count -ne 3 -or $join[1] -isnot [Management.Automation.Language.VariableExpressionAst] -or
                    $join[1].VariablePath.UserPath -ne 'PSScriptRoot') { continue }
                if ($join[2] -isnot [Management.Automation.Language.StringConstantExpressionAst] -or
                    $join[2].Value -cnotin $dependencyNames) {
                    throw "Unbundled sibling module dependency in $name. Review the closed controller dependency list."
                }
            }
        }
        $hash = (Get-FileHash -LiteralPath $snapshot -Algorithm SHA256).Hash.ToLowerInvariant()
        $null = $declarations.Add(('new string[] {{ "{0}", "{1}" }},' -f $name,$hash))
        $null = $resourceArgs.Add(('/resource:{0},CafeHomeController.{1},private' -f $snapshot,$name))
    }
    $null = $declarations.Add('}; } }')
    $generated = Join-Path $stage 'ControllerBundle.g.cs'
    $null = $stageFiles.Add($generated)
    [IO.File]::WriteAllLines($generated, $declarations, [Text.UTF8Encoding]::new($false))
    $compileArgs = @('/nologo','/noconfig','/target:winexe','/platform:x64','/optimize+','/warnaserror+',
        ('/r:' + (Join-Path $framework 'System.dll')), ('/out:' + $exe),
        ('/win32manifest:' + (Join-Path $PSScriptRoot 'CafeManagedUpdateHost.manifest')))
    if ($Fixture) { $compileArgs += '/define:CAFE_FIXTURE' }
    $compileArgs += @($resourceArgs) + @((Join-Path $PSScriptRoot 'CafeManagedUpdateHost.cs'), $generated)
    & $csc @compileArgs
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)) { throw 'Native Home controller compilation failed.' }
    [IO.Directory]::Move($publicStage, $output)
    [pscustomobject]@{
        Status = if ($Fixture) { 'InertFixture' } elseif ($ReleaseCandidate) { 'UnsignedReleaseCandidate' } else { 'ControllerPreviewNotInstallable' }
        Executable = Join-Path $output $exeName
        Sha256 = (Get-FileHash -LiteralPath (Join-Path $output $exeName) -Algorithm SHA256).Hash.ToLowerInvariant()
    }
} finally {
    foreach ($file in $stageFiles) { [IO.File]::Delete($file) }
    if ([IO.Directory]::Exists($publicStage)) {
        [IO.File]::Delete($exe)
        [IO.Directory]::Delete($publicStage)
    }
    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage) }
}
