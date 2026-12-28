#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$Fixture,[switch]$ControllerPreview,[switch]$ReleaseCandidate,
    [switch]$DesktopStagingFixture,[switch]$DesktopStagingReview,
    [ValidateSet(1,2,4,8)][int]$DesktopStagingWorkers=1,
    [ValidatePattern('\A(?:[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})?\z')][string]$ControllerVersion=''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$buildKinds=@(@($Fixture,$ControllerPreview,$ReleaseCandidate)|Where-Object {$_.IsPresent})
if ($buildKinds.Count -gt 1) { throw 'Choose one build kind.' }
if ($buildKinds.Count -eq 0) {
    throw 'Production deployment has not been verified. No production executable was built.'
}
if ($DesktopStagingFixture -and -not $Fixture) {
    throw 'The Desktop staging benchmark requires the inert fixture build.'
}
if ($DesktopStagingWorkers -ne 1 -and -not $DesktopStagingFixture) {
    throw 'Parallel Desktop staging is limited to the inert benchmark.'
}

if ($DesktopStagingReview -and (-not $ReleaseCandidate -or -not $ControllerVersion)) {
    throw 'Real-entry Desktop staging review requires ReleaseCandidate and an explicit controller version.'
}

$entry = 'Invoke-CafeManagedHomeController.ps1'
$managed = Split-Path -Parent $PSScriptRoot
$source = if ($Fixture) { Join-Path $PSScriptRoot 'fixture' } else { $managed }
$dependencyNames = if ($Fixture -and -not $DesktopStagingFixture) { @('CafeHomeControllerFixture.psm1') } else {
    @('CafeManagedBootstrapProvision.psm1', 'CafeManagedCore.psm1', 'CafeManagedDesktop.psm1', 'CafeManagedGitHub.psm1',
      'CafeManagedHomeCleanEnrollment.psm1', 'CafeManagedHomeDesktopShortcutRoute.psm1', 'CafeManagedHomeDesktopTransition.psm1',
      'CafeManagedHomeInstallPreflight.psm1', 'CafeManagedHomeNativeRouteEvidence.psm1',
      'CafeManagedHomeOwnerExclusion.psm1', 'CafeManagedHomeRouteFinalization.psm1',
      'CafeManagedHomeScheduledRoute.psm1', 'CafeManagedHomeSessionObservation.psm1', 'CafeManagedHomeSetupTransaction.psm1', 'CafeManagedHomeSignInRoute.psm1', 'CafeManagedHomeSignInTaskRoute.psm1', 'CafeManagedMigration.psm1',
      'CafeManagedSetup.psm1', 'CafeManagedSupervisor.psm1', 'CafeManagedTaskApply.psm1',
      'CafeManagedTaskPlan.psm1', 'CafeManagedWindowsLifecycle.psm1')
}
# Stage the proof stack inside the controller's verified private resource
# directory. Repository-relative imports are mapped only for these exact
# edges; the runtime never reaches back into a checkout or user module path.
$releaseDependencies = @{
    'CafeManagedGitHubRuntimeAttestation.psm1' = $true
    'CafeManagedGitHubReleaseLocator.psm1' = $true
    'CafeManagedInstallerAttestation.psm1' = $true
}
$importRelocations = @{
    'CafeManagedGitHubHomeSignIn.psm1' = '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'
    'CafeManagedGitHubRuntimeAttestation.psm1' = '../../home-remote/managed/CafeManagedCore.psm1'
    'CafeManagedGitHubReleaseLocator.psm1' = '../../home-remote/managed/CafeManagedCore.psm1'
    'CafeManagedGitHubStarterFirstEnrollment.psm1' = '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'
    'CafeManagedGitHubStarterServeEnrollment.psm1' = '../start-broker-review/CafeHomeStartBrokerEnrollment.psm1'
    'CafeManagedGitHubStarterSignInTask.psm1' = '../start-broker-review/CafeHomeStarterNative.psm1'
}
if (-not $Fixture -or $DesktopStagingFixture) {
    $releaseSource = Join-Path $managed '../../launcher/managed'
    $dependencyNames += @('CafeManagedGitHubHomeSignIn.psm1','CafeManagedGitHubHomeUpdateState.psm1','CafeManagedGitHubRuntimeAttestation.psm1',
        'CafeManagedGitHubReleaseLocator.psm1','CafeManagedInstallerAttestation.psm1',
        'CafeManagedGitHubStarterQuitLifecycle.psm1','CafeManagedGitHubStarterHeartbeat.psm1','CafeHomeStarterNative.psm1',
        'CafeManagedGitHubStarterReviewState.psm1','CafeManagedGitHubStarterControllerTrial.psm1','CafeManagedGitHubStarterNativeProbe.psm1',
        'CafeManagedGitHubStarterFirstEnrollment.psm1','CafeManagedGitHubStarterActivation.psm1','CafeManagedGitHubStarterServeEnrollment.psm1',
        'CafeManagedGitHubStarterSignInTask.psm1','CafeHomeStartBrokerEnrollment.psm1','CafeManagedGitHubStarterLegacyFence.psm1')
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
        $fixedSource = $source
        if ($DesktopStagingFixture -and $name -cne $entry) {
            $fixedSource = $managed
        }
        if ($releaseDependencies.ContainsKey($name)) { $fixedSource = $releaseSource }
        if ($name -cin @('CafeHomeStarterNative.psm1','CafeHomeStartBrokerEnrollment.psm1')) {
            $fixedSource = Join-Path $managed '../start-broker-review'
        }
        $sourceName = if ($DesktopStagingFixture -and $name -ceq $entry) {
            'Invoke-CafeManagedHomeDesktopStagingFixture.ps1'
        } else { $name }
        $item = Get-Item -LiteralPath (Join-Path $fixedSource $sourceName)
        if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $item.Length -lt 1 -or $item.Length -gt 2MB) { throw "Missing or unsafe fixed controller source: $name" }
        $snapshot = Join-Path $stage $name
        $null = $stageFiles.Add($snapshot)
        [IO.File]::Copy($item.FullName, $snapshot, $false)
        if($ReleaseCandidate -and $name -ceq $entry -and $ControllerVersion){
            $original=[IO.File]::ReadAllText($snapshot)
            $anchor='CAFE_REVIEW_CONTROLLER_VERSION'
            if([regex]::Matches($original,$anchor).Count -ne 1){throw 'Expected exact controller version anchor.'}
            [IO.File]::WriteAllText($snapshot,$original.Replace($anchor,$ControllerVersion),[Text.UTF8Encoding]::new($false))
        }
        if($name -ceq 'CafeHomeStarterNative.psm1'){
            $original=[IO.File]::ReadAllText($snapshot)
            foreach($dependency in @('CafeManagedCore.psm1','CafeManagedBootstrapProvision.psm1')){
                $relativeLiteral="'..\managed\$dependency'"
                if([regex]::Matches($original,[regex]::Escape($relativeLiteral)).Count -ne 1){throw 'Expected exact native Starter dependency edge.'}
                $original=$original.Replace($relativeLiteral,("'"+$dependency+"'"))
            }
            [IO.File]::WriteAllText($snapshot,$original,[Text.UTF8Encoding]::new($false))
        }
        if ($importRelocations.ContainsKey($name)) {
            $relativeImport = $importRelocations[$name]
            $relativeLiteral = "'" + $relativeImport + "'"
            $original = [IO.File]::ReadAllText($snapshot)
            if ([regex]::Matches($original,[regex]::Escape($relativeLiteral)).Count -ne 1) {
                throw "Expected one reviewed proof dependency in $name."
            }
            $flatLiteral = "'" + [IO.Path]::GetFileName($relativeImport) + "'"
            [IO.File]::WriteAllText($snapshot,$original.Replace($relativeLiteral,$flatLiteral),[Text.UTF8Encoding]::new($false))
        }
        if($name -ceq 'CafeManagedGitHubHomeSignIn.psm1'){
            # Fixed reviewed controller-only producer. Append into the private
            # SignIn module snapshot before parser/dependency/hash admission,
            # retaining the old exact resource inventory (no extra loose module).
            $statusSource=Get-Item -LiteralPath (Join-Path $releaseSource '../control-center/CafeControlCenterHomeProofStatus.ps1')
            if($statusSource -isnot [IO.FileInfo] -or ($statusSource.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
               $statusSource.Length -lt 1 -or $statusSource.Length -gt 64KB){throw 'Invalid fixed Home status producer.'}
            $statusText=[IO.File]::ReadAllText($statusSource.FullName,[Text.UTF8Encoding]::new($false,$true))
            [IO.File]::AppendAllText($snapshot,[Environment]::NewLine+$statusText+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        }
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
    $null = $declarations.Add('};')
    if ($DesktopStagingFixture -or $DesktopStagingReview) {
        $workerCount = if ($DesktopStagingReview) { 8 } else { $DesktopStagingWorkers }
        $null = $declarations.Add(('internal static readonly int DesktopStagingWorkers = {0};' -f $workerCount))
    }
    $null = $declarations.Add('} }')
    $generated = Join-Path $stage 'ControllerBundle.g.cs'
    $null = $stageFiles.Add($generated)
    [IO.File]::WriteAllLines($generated, $declarations, [Text.UTF8Encoding]::new($false))
    $compileArgs = @('/nologo','/noconfig','/target:winexe','/platform:x64','/optimize+','/warnaserror+',
        ('/r:' + (Join-Path $framework 'System.dll')), ('/out:' + $exe),
        ('/win32manifest:' + (Join-Path $PSScriptRoot 'CafeManagedUpdateHost.manifest')))
    if ($Fixture) { $compileArgs += '/define:CAFE_FIXTURE' }
    if ($DesktopStagingFixture) { $compileArgs += '/define:CAFE_DESKTOP_STAGING_FIXTURE' }
    if ($DesktopStagingReview) { $compileArgs += '/define:CAFE_DESKTOP_STAGING_REVIEW' }
    if($ReleaseCandidate){
        # Fixed capability in the exact GitHub-attested release executable.
        $capability=Join-Path $stage 'controller-maintenance-v2'
        $stageFiles.Add($capability)
        [IO.File]::WriteAllText($capability,'CafeHomeControllerMaintenanceV2',[Text.UTF8Encoding]::new($false))
        $compileArgs += '/define:CAFE_MAINTENANCE_V2', ('/resource:{0},CafeHomeController.Maintenance.v2,public' -f $capability)
    }
    $compileArgs += @($resourceArgs) + @((Join-Path $PSScriptRoot 'CafeManagedUpdateHost.cs'), $generated)
    & $csc @compileArgs
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)) { throw 'Native Home controller compilation failed.' }
    [IO.Directory]::Move($publicStage, $output)
    [pscustomobject]@{
        Status = if ($Fixture) { 'InertFixture' }
            elseif ($DesktopStagingReview) { 'UnsignedDesktopStagingReview' }
            elseif ($ReleaseCandidate) { 'UnsignedReleaseCandidate' }
            else { 'ControllerPreviewNotInstallable' }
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
