#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$process = [Diagnostics.Process]::GetCurrentProcess()
try {
    if (-not [Environment]::UserInteractive -or $process.SessionId -eq 0 -or $identity.IsSystem -or
        ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run the inert fixture in an ordinary, interactive non-elevated Windows session.'
    }
} finally { $identity.Dispose(); $process.Dispose() }
$root = Join-Path ([IO.Path]::GetTempPath()) ('CafeNativeControllerFixture-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($root)
$unsigned = Join-Path $root 'not-produced'
$fixture = Join-Path $root 'fixture'
$tampered = Join-Path $root 'CafeManagedUpdateHost.TamperedFixture.exe'
$builder = Join-Path $PSScriptRoot 'Build-CafeManagedUpdateHost.ps1'
$previousGuard = [Environment]::GetEnvironmentVariable('CAFE_FIXTURE_CALLER_GUARD', 'Process')
function Invoke-Fixture([string]$Exe, [string]$Arguments) {
    if ($Arguments) {
        $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -WindowStyle Hidden -Wait -PassThru
    } else {
        $p = Start-Process -FilePath $Exe -WindowStyle Hidden -Wait -PassThru
    }
    try { return $p.ExitCode }
    finally { $p.Dispose() }
}
try {
    # Production must not substitute the fixture.
    if (-not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'Invoke-CafeManagedHomeController.ps1'))) {
        $failure = $null
        try { & $builder -OutputDirectory $unsigned } catch { $failure = $_.Exception.Message }
        if ($failure -notlike '*implementation is missing*' -or (Test-Path -LiteralPath $unsigned)) {
            throw 'An absent production entry did not fail closed.'
        }
    }
    # Inject a transitive sibling import into a private copy of the inert
    # fixture. The actual builder must reject it before producing any EXE.
    $probeSource = Join-Path $root 'closure-probe'
    $probeFixture = Join-Path $probeSource 'fixture'
    $null = [IO.Directory]::CreateDirectory($probeFixture)
    $probeBuilder = Join-Path $probeSource 'Build-CafeManagedUpdateHost.ps1'
    $probeEntry = Join-Path $probeFixture 'Invoke-CafeManagedHomeController.ps1'
    $probeModule = Join-Path $probeFixture 'CafeHomeControllerFixture.psm1'
    $probeOutput = Join-Path $root 'must-not-build'
    try {
        [IO.File]::Copy($builder, $probeBuilder, $false)
        [IO.File]::Copy((Join-Path $PSScriptRoot 'fixture\Invoke-CafeManagedHomeController.ps1'), $probeEntry, $false)
        [IO.File]::WriteAllText($probeModule, 'Import-Module (Join-Path $PSScriptRoot ''CafeUnbundledFixture.psm1'')')
        $failure = $null
        try { & $probeBuilder -OutputDirectory $probeOutput -Fixture } catch { $failure = $_.Exception.Message }
        if ($failure -notlike '*Unbundled sibling module dependency in CafeHomeControllerFixture.psm1*' -or
            (Test-Path -LiteralPath $probeOutput)) {
            throw 'The builder accepted a missing transitive sibling import or emitted an output.'
        }
    } finally {
        [IO.File]::Delete($probeModule)
        [IO.File]::Delete($probeEntry)
        [IO.File]::Delete($probeBuilder)
        [IO.Directory]::Delete($probeFixture, $false)
        [IO.Directory]::Delete($probeSource, $false)
    }
    $build = & $builder -OutputDirectory $fixture -Fixture
    if ($build.Status -cne 'InertFixture' -or [IO.Path]::GetFileName($build.Executable) -cne 'CafeManagedUpdateHost.Fixture.exe') {
        throw 'Fixture was not labelled inert and distinct from production.'
    }
    $env:CAFE_FIXTURE_CALLER_GUARD = 'This caller variable must not reach the fixture entry.'
    foreach ($case in @(
        @('--home-migrate',21), @('--home-sign-in',22), @('--home-desktop',23), @('--scheduled',24),
        @('',64), @('--startup',64), @('--HOME-MIGRATE',64), @('--home-desktop extra',64),
        @('--home-migrate --home-sign-in',64), @('--home-desktop C:\unexpected.ps1',64)
    )) {
        $code = Invoke-Fixture $build.Executable $case[0]
        if ($code -ne $case[1]) { throw "Unexpected result for '$($case[0])': $code; expected $($case[1])." }
    }

    # Mutate one inert resource byte without changing PE size or the recorded digest.
    $bytes = [IO.File]::ReadAllBytes($build.Executable)
    $contents = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
    $marker = 'CAFEFIXTURE_INERT_PAYLOAD_EXACT_BYTES'
    $index = $contents.IndexOf($marker, [StringComparison]::Ordinal)
    if ($index -lt 0 -or $index -ne $contents.LastIndexOf($marker,[StringComparison]::Ordinal)) {
        throw 'Could not identify exactly one inert dependency marker.'
    }
    $bytes[$index] = $bytes[$index] -bxor 1
    [IO.File]::WriteAllBytes($tampered, $bytes)
    if ((Invoke-Fixture $tampered '--home-desktop') -ne 66) { throw 'Damaged embedded dependency was not rejected.' }
    Write-Output 'PASS: fixed native Home operation dispatch, clean child environment, and embedded digest rejection.'
} finally {
    [Environment]::SetEnvironmentVariable('CAFE_FIXTURE_CALLER_GUARD', $previousGuard, 'Process')
    [IO.File]::Delete($tampered)
    if ([IO.Directory]::Exists($fixture)) {
        [IO.File]::Delete((Join-Path $fixture 'CafeManagedUpdateHost.Fixture.exe'))
        [IO.Directory]::Delete($fixture, $false)
    }
    [IO.Directory]::Delete($root, $false)
}
