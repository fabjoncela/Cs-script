$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Run this real update only on a disposable GitHub-hosted Windows account.'
}
$runnerRoot = Join-Path $env:LOCALAPPDATA 'CafeLauncher\Runner'
$actionKey = 'HKCU:\Software\Classes\cafelauncher'
$checkKey = 'HKCU:\Software\Classes\cafelauncher-check'
if ((Test-Path -LiteralPath $runnerRoot) -or (Test-Path -LiteralPath $actionKey) -or
    (Test-Path -LiteralPath $checkKey)) {
    throw 'The disposable account is not clean; refusing to alter an existing installation or protocol.'
}

$headers = @{ 'User-Agent' = 'CafeLauncher-WebRunner-Hosted-Review'; 'Accept' = 'application/vnd.github+json' }
$assets = @{}
foreach ($version in @('0.7.16', '0.7.17')) {
    $release = Invoke-RestMethod -Headers $headers -Uri "https://api.github.com/repos/fabjoncela/Cs-script/releases/tags/cafelauncher-web-runner-v$version"
    if ($release.tag_name -cne "cafelauncher-web-runner-v$version" -or $release.immutable -cne $true -or
        $release.draft -cne $false -or $release.prerelease -cne $false) { throw "Release $version is not exact and immutable." }
    $runnerAssetCandidates = @($release.assets | Where-Object { $_.name -ceq 'CafeLauncherWebRunner.exe' })
    if ($runnerAssetCandidates.Count -ne 1 -or $runnerAssetCandidates[0].state -cne 'uploaded' -or
        $runnerAssetCandidates[0].browser_download_url -cne "https://github.com/fabjoncela/Cs-script/releases/download/cafelauncher-web-runner-v$version/CafeLauncherWebRunner.exe" -or
        $runnerAssetCandidates[0].digest -cnotmatch '^sha256:[0-9a-f]{64}$') { throw "Release $version asset is not exact." }
    $assets[$version] = $runnerAssetCandidates[0]
}
$latest = Invoke-RestMethod -Headers $headers -Uri 'https://github.com/fabjoncela/Cs-script/releases/latest/download/CafeLauncherWebRunner.release.json'
if ($latest.version -cne '0.7.17' -or $latest.sha256 -cne $assets['0.7.17'].digest.Substring(7) -or
    $latest.size -ne $assets['0.7.17'].size) { throw 'Latest no longer selects exact published 0.7.17.' }

New-Item -ItemType Directory -Path $runnerRoot | Out-Null
$oldPath = Join-Path $runnerRoot 'CafeLauncherWebRunner.exe'
$newPath = Join-Path $runnerRoot 'releases\0.7.17\CafeLauncherWebRunner.exe'
Invoke-WebRequest -Headers $headers -Uri $assets['0.7.16'].browser_download_url -OutFile $oldPath
if ((Get-Item -LiteralPath $oldPath).Length -ne $assets['0.7.16'].size -or
    (Get-FileHash -Algorithm SHA256 -LiteralPath $oldPath).Hash.ToLowerInvariant() -cne $assets['0.7.16'].digest.Substring(7) -or
    [Diagnostics.FileVersionInfo]::GetVersionInfo($oldPath).FileVersion -cne '0.7.16.0') {
    throw 'Downloaded 0.7.16 bytes/version did not match its immutable release.'
}

# The normal 0.7.16 installer writes this exact historical per-user action
# key. Reproduce only that registration, then execute its real warmup updater.
$action = New-Item -Path $actionKey -Force
$action.SetValue('', 'URL:CafeLauncher Protocol', [Microsoft.Win32.RegistryValueKind]::String)
$action.SetValue('URL Protocol', '', [Microsoft.Win32.RegistryValueKind]::String)
$command = New-Item -Path "$actionKey\shell\open\command" -Force
$command.SetValue('', ('"{0}" "%1"' -f $oldPath), [Microsoft.Win32.RegistryValueKind]::String)
$old = Start-Process -FilePath $oldPath -ArgumentList '"cafelauncher://v1/warmup"' -PassThru -Wait -WindowStyle Hidden
if ($old.ExitCode -ne 0) { throw "Published 0.7.16 warmup/updater exited $($old.ExitCode)." }

$deadline = [Diagnostics.Stopwatch]::StartNew()
do {
    Start-Sleep -Milliseconds 500
    if ((Test-Path -LiteralPath $checkKey) -and (Test-Path -LiteralPath $newPath)) { break }
} while ($deadline.Elapsed.TotalSeconds -lt 60)
if (-not (Test-Path -LiteralPath $newPath) -or
    (Get-Item -LiteralPath $newPath).Length -ne $assets['0.7.17'].size -or
    (Get-FileHash -Algorithm SHA256 -LiteralPath $newPath).Hash.ToLowerInvariant() -cne $assets['0.7.17'].digest.Substring(7) -or
    [Diagnostics.FileVersionInfo]::GetVersionInfo($newPath).FileVersion -cne '0.7.17.0') {
    throw 'Normal update did not retain the exact published 0.7.17 image.'
}
$expected = '"{0}" "%1"' -f $newPath
foreach ($view in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
    $userBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser, $view)
    $machineBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $view)
    $mergedBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::ClassesRoot, $view)
    try {
        foreach ($scheme in @('cafelauncher', 'cafelauncher-check')) {
            $path = "Software\Classes\$scheme"
            $user = $userBase.OpenSubKey($path)
            $machine = $machineBase.OpenSubKey($path)
            $merged = $mergedBase.OpenSubKey($scheme)
            try {
                if ($null -eq $user -or $null -ne $machine -or $null -eq $merged) { throw "Bad $scheme ownership in $view." }
                $localCommand = $user.OpenSubKey('shell\open\command')
                $effectiveCommand = $merged.OpenSubKey('shell\open\command')
                try {
                    if ($null -eq $localCommand -or $null -eq $effectiveCommand -or
                        $localCommand.GetValue('') -cne $expected -or $effectiveCommand.GetValue('') -cne $expected) {
                        throw "Bad $scheme command in $view."
                    }
                    if ($scheme -ceq 'cafelauncher-check' -and $user.GetValue('CafeLauncherReadinessProtocol') -cne '1') {
                        throw "Check-only ownership marker missing in $view."
                    }
                } finally { if ($localCommand) { $localCommand.Dispose() }; if ($effectiveCommand) { $effectiveCommand.Dispose() } }
            } finally { if ($user) { $user.Dispose() }; if ($machine) { $machine.Dispose() }; if ($merged) { $merged.Dispose() } }
        }
    } finally { $userBase.Dispose(); $machineBase.Dispose(); $mergedBase.Dispose() }
}
Write-Host "PASS: published 0.7.16 warmup updated to exact immutable 0.7.17; both owned schemes and 32/64-bit HKCU/HKCR views agree."

# Simulate an interruption after the action registration was switched but
# before the optional check registration was committed. Only the owned fixture
# key is removed on this ephemeral account. A later normal entry repairs it.
Remove-Item -LiteralPath $checkKey -Recurse -Force
$repair = Start-Process -FilePath $newPath -ArgumentList @('"cafelauncher://v1/warmup"', '--after-update') -PassThru -Wait -WindowStyle Hidden
if ($repair.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $checkKey) -or
    (Get-Item -LiteralPath "$checkKey\shell\open\command").GetValue('') -cne $expected) {
    throw 'Published 0.7.17 did not repair its missing owned check route.'
}
Write-Host 'PASS: an interrupted update with a missing check route was repaired on the next normal entry.'

# A changed command is no longer an owned check registration. Do not
# overwrite it merely because the ownership marker still exists.
$foreign = '"C:\ForeignFixture\Other.exe" "%1"'
$ownedCheck = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Classes\cafelauncher-check\shell\open\command', $true)
try {
    if ($null -eq $ownedCheck) { throw 'Owned disposable check command disappeared.' }
    $ownedCheck.SetValue('', $foreign, [Microsoft.Win32.RegistryValueKind]::String)
} finally { if ($ownedCheck) { $ownedCheck.Dispose() } }
$refusal = Start-Process -FilePath $newPath -ArgumentList @('"cafelauncher://v1/warmup"', '--after-update') -PassThru -Wait -WindowStyle Hidden
if ($refusal.ExitCode -ne 0 -or
    (Get-Item -LiteralPath "$checkKey\shell\open\command").GetValue('') -cne $foreign -or
    (Get-Item -LiteralPath "$actionKey\shell\open\command").GetValue('') -cne $expected) {
    throw 'Published 0.7.17 overwrote a foreign check command or changed the action route.'
}
Write-Host 'PASS: a tampered/foreign check command was preserved and the owned action route remained exact.'
