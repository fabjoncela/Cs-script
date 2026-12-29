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
# Fixed independently verified immutable release pins. Future versions
# require new reviewed pins; never accept an unknown Latest or reuse .17
# evidence as .18 acceptance.
$releasePins = @{
    '0.7.16' = @{ Id=498711724L; ExeId=947895803L; Size=67584L; Hash='aae14d467116e01f6dedfae169763c1f05b6bb7ce23acc73eb6a4648bcbfbfa3' }
    '0.7.17' = @{ Id=498859513L; ExeId=948624211L; Size=73216L; Hash='ff826c1f3b2fe65e3f4e62078d46e2226115a787f5155c585c745e15ec06bc6c' }
    '0.7.18' = @{ Id=501645908L; ExeId=965534986L; Size=74240L; Hash='3d20915a60553d23e3f6256d09ed367d3f69c4d7c420c19db3ea78020db6cdd7' }
}
function Get-CafeRunnerPublishedFixtureAsset($Release,[string]$Version,$Pin) {
    if (($Release.id -isnot [long] -and $Release.id -isnot [int]) -or $Release.id -ne $Pin.Id -or $Release.tag_name -cne "cafelauncher-web-runner-v$Version" -or
        $Release.immutable -isnot [bool] -or $Release.immutable -cne $true -or $Release.draft -isnot [bool] -or $Release.draft -cne $false -or
        $Release.prerelease -isnot [bool] -or $Release.prerelease -cne $false) {
        throw "Release $Version is not the exact approved immutable release."
    }
    $runnerAssetCandidates = @($Release.assets | Where-Object { $_.name -ceq 'CafeLauncherWebRunner.exe' })
    if ($runnerAssetCandidates.Count -ne 1 -or ($runnerAssetCandidates[0].id -isnot [long] -and $runnerAssetCandidates[0].id -isnot [int]) -or
        $runnerAssetCandidates[0].id -ne $Pin.ExeId -or
        $runnerAssetCandidates[0].state -cne 'uploaded' -or
        $runnerAssetCandidates[0].browser_download_url -cne "https://github.com/fabjoncela/Cs-script/releases/download/cafelauncher-web-runner-v$Version/CafeLauncherWebRunner.exe" -or
        $runnerAssetCandidates[0].digest -cne ('sha256:'+$Pin.Hash) -or
        ($runnerAssetCandidates[0].size -isnot [long] -and $runnerAssetCandidates[0].size -isnot [int]) -or $runnerAssetCandidates[0].size -ne $Pin.Size) {
        throw "Release $Version asset is not the exact approved image."
    }
    return $runnerAssetCandidates[0]
}
function Get-CafeRunnerPublishedFixtureLatest($Latest,$Manifest,$Pins) {
    if (@('0.7.17','0.7.18') -cnotcontains $Manifest.version) { throw 'Latest is not an exactly approved Runner destination.' }
    $v=[string]$Manifest.version
    $pin=$Pins[$v]
    $asset=Get-CafeRunnerPublishedFixtureAsset $Latest $v $pin
    if ($Manifest.sha256 -cne $pin.Hash -or ($Manifest.size -isnot [long] -and $Manifest.size -isnot [int]) -or $Manifest.size -ne $pin.Size) { throw 'Latest manifest differs from the exact approved immutable release.' }
    return $v
}
# Independently retain the historical .16 and .17 immutable proof, even
# after Latest moves. Then exercise the real updater to CURRENT approved
# Latest without changing release discovery or skipping runtime assertions.
$assets = @{}
foreach ($version in @('0.7.16','0.7.17')) {
    $release = Invoke-RestMethod -Headers $headers -Uri "https://api.github.com/repos/fabjoncela/Cs-script/releases/tags/cafelauncher-web-runner-v$version"
    $assets[$version] = Get-CafeRunnerPublishedFixtureAsset $release $version $releasePins[$version]
}
$latest = Invoke-RestMethod -Headers $headers -Uri 'https://github.com/fabjoncela/Cs-script/releases/latest/download/CafeLauncherWebRunner.release.json'
$latestRelease = Invoke-RestMethod -Headers $headers -Uri 'https://api.github.com/repos/fabjoncela/Cs-script/releases/latest'
$targetVersion = Get-CafeRunnerPublishedFixtureLatest $latestRelease $latest $releasePins
$targetRelease = Invoke-RestMethod -Headers $headers -Uri "https://api.github.com/repos/fabjoncela/Cs-script/releases/tags/cafelauncher-web-runner-v$targetVersion"
$assets[$targetVersion] = Get-CafeRunnerPublishedFixtureAsset $targetRelease $targetVersion $releasePins[$targetVersion]
$historicPath = Join-Path $env:RUNNER_TEMP ('CafeRunner017Historical-'+[guid]::NewGuid().ToString('N')+'.exe')
Invoke-WebRequest -Headers $headers -Uri $assets['0.7.17'].browser_download_url -OutFile $historicPath
if ((Get-Item -LiteralPath $historicPath).Length -ne $releasePins['0.7.17'].Size -or
    (Get-FileHash -Algorithm SHA256 -LiteralPath $historicPath).Hash.ToLowerInvariant() -cne $releasePins['0.7.17'].Hash -or
    [Diagnostics.FileVersionInfo]::GetVersionInfo($historicPath).FileVersion -cne '0.7.17.0') { throw 'Historical 0.7.17 immutable bytes differ.' }
Write-Host 'PASS: historical exact immutable 0.7.17 image independently read; not a new 0.7.16 to 0.7.17 runtime test.'
function Assert-ApprovedLatest {
    $freshManifest=Invoke-RestMethod -Headers $headers -Uri 'https://github.com/fabjoncela/Cs-script/releases/latest/download/CafeLauncherWebRunner.release.json'
    $freshRelease=Invoke-RestMethod -Headers $headers -Uri 'https://api.github.com/repos/fabjoncela/Cs-script/releases/latest'
    if((Get-CafeRunnerPublishedFixtureLatest $freshRelease $freshManifest $releasePins) -cne $targetVersion){throw 'Approved Latest changed during test.'}
}

New-Item -ItemType Directory -Path $runnerRoot | Out-Null
$oldPath = Join-Path $runnerRoot 'CafeLauncherWebRunner.exe'
$newPath = Join-Path $runnerRoot ("releases\$targetVersion\CafeLauncherWebRunner.exe")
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
Assert-ApprovedLatest
$old = Start-Process -FilePath $oldPath -ArgumentList '"cafelauncher://v1/warmup"' -PassThru -Wait -WindowStyle Hidden
if ($old.ExitCode -ne 0) { throw "Published 0.7.16 warmup/updater exited $($old.ExitCode)." }

$deadline = [Diagnostics.Stopwatch]::StartNew()
do {
    Start-Sleep -Milliseconds 500
    if ((Test-Path -LiteralPath $checkKey) -and (Test-Path -LiteralPath $newPath)) { break }
} while ($deadline.Elapsed.TotalSeconds -lt 60)
if (-not (Test-Path -LiteralPath $newPath) -or
    (Get-Item -LiteralPath $newPath).Length -ne $assets[$targetVersion].size -or
    (Get-FileHash -Algorithm SHA256 -LiteralPath $newPath).Hash.ToLowerInvariant() -cne $assets[$targetVersion].digest.Substring(7) -or
    [Diagnostics.FileVersionInfo]::GetVersionInfo($newPath).FileVersion -cne ($targetVersion+'.0')) {
    throw "Normal update did not retain the exact published $targetVersion image."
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
Write-Host "PASS: published 0.7.16 warmup updated to exact immutable $targetVersion; both owned schemes and 32/64-bit HKCU/HKCR views agree."

# Simulate an interruption after the action registration was switched but
# before the optional check registration was committed. Only the owned fixture
# key is removed on this ephemeral account. A later normal entry repairs it.
Remove-Item -LiteralPath $checkKey -Recurse -Force
$repair = Start-Process -FilePath $newPath -ArgumentList @('"cafelauncher://v1/warmup"', '--after-update') -PassThru -Wait -WindowStyle Hidden
if ($repair.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $checkKey) -or
    (Get-Item -LiteralPath "$checkKey\shell\open\command").GetValue('') -cne $expected) {
    throw "Published $targetVersion did not repair its missing owned check route."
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
    throw "Published $targetVersion overwrote a foreign check command or changed the action route."
}
Write-Host 'PASS: a tampered/foreign check command was preserved and the owned action route remained exact.'

Assert-ApprovedLatest
