#Requires -Version 5.1
# Isolated native fixture. No real Desktop, trust-store, or Cafe installation writes.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeBridgeFixture-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $base $name
$cafe=Join-Path $root 'CafeLauncher'
[void][IO.Directory]::CreateDirectory($cafe)
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedUpdateBridge.psm1') -PassThru -Force
function Assert-Bridge($Result,[string]$Expected){if($Result.Status -cne $Expected){throw "Wanted $Expected, got $($Result.Status)."}}
$before=$env:CAFE_LAUNCHER_TEST_MODE
$managed=$env:CAFE_MANAGED_LAUNCH
$shared=$env:CAFE_SHARED_VERIFIED_PAYLOAD
try{
    $env:CAFE_LAUNCHER_TEST_MODE=$null
    $env:CAFE_MANAGED_LAUNCH=$null
    $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    $sid='S-1-5-21-1-2-3-1001'
    $fixture=@{Local=$root;Sid=$sid;Now=[DateTime]::UtcNow.Ticks;Starts=0;Busy=$false}
    & $module {
        param($state)
        $script:bridgeTest=$state
        $script:originalBridge=(Get-Command Invoke-CafeBridgeTrustedInstaller).ScriptBlock
        function script:Get-CafeBridgeProfile {[pscustomobject]@{Local=$script:bridgeTest.Local;Sid=$script:bridgeTest.Sid}}
        function script:Get-CafeBridgeClock {$script:bridgeTest.Now}
        function script:Get-Process {
            param([string]$Name,$ErrorAction)
            if($script:bridgeTest.Busy){[pscustomobject]@{Name='cs2'}}
        }
        function script:Invoke-CafeBridgeTrustedInstaller([string]$Path,[string]$Hash,[string]$Signer){
            $script:bridgeTest.Starts++
            if([IO.File]::Exists((Join-Path $script:bridgeTest.Local 'CafeLauncher\UpdateBridge\pending.json'))){
                throw 'The receipt still existed when launch began.'
            }
            'InstallerStarted'
        }
    } $fixture
    $bat=Join-Path $root 'Cafe (4).bat'
    $original=('@echo off','# CAFE_RELEASE=2026.12.19.4','# CAFE_UPDATE_MANAGED_PROMPT_V1','# CAFE_SHARED_MANAGED_V1','') -join [Environment]::NewLine
    [IO.File]::WriteAllText($bat,$original)
    $publisher=Join-Path $root 'publisher-key.xml'
    $installer=Join-Path $root 'CafeManagedSetup.exe'
    [IO.File]::WriteAllText($publisher,'fixture publisher bytes')
    [IO.File]::WriteAllText($installer,'inert unsigned fixture, not an executable')
    $other=Join-Path $root 'copy.bat'
    [IO.File]::WriteAllText($other,$original)
    $inputs=@{LauncherPath=$bat;ExpectedVersion='2026.12.19.4';
              InstalledLauncherSha256=(Get-FileHash -LiteralPath $bat).Hash.ToLowerInvariant();
              AuthenticatedInstallerSha256=(Get-FileHash -LiteralPath $installer).Hash.ToLowerInvariant();
              IndependentSignerSha256=('a'*64);
              IndependentPublisherSha256=(Get-FileHash -LiteralPath $publisher).Hash.ToLowerInvariant()}
    $record=@{}+$inputs
    $record.ManagedSetupExplicitlyAccepted=$true;$record.VerifiedUpdateReplaced=$true
    $invoke=@{}+$inputs
    $invoke.InstallerPath=$installer;$invoke.PublisherPublicKeyPath=$publisher
    $pending=Join-Path $cafe 'UpdateBridge\pending.json'

    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @inputs -VerifiedUpdateReplaced) NoEligibleConsent
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @inputs -ManagedSetupExplicitlyAccepted) NoEligibleConsent
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) NoReceipt
    $settings=Join-Path $cafe 'DeviceSettings.json'
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}')
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) NotEligible
    [IO.File]::Delete($settings)
    $pair=Join-Path $cafe 'HomeRemote'
    [void][IO.Directory]::CreateDirectory($pair)
    [IO.File]::WriteAllText((Join-Path $pair 'Device.json'),'fixture')
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) NotEligible
    [IO.File]::Delete((Join-Path $pair 'Device.json'))
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) NotEligible
    $env:CAFE_LAUNCHER_TEST_MODE=$null

    $wrong=@{}+$record
    $wrong.InstalledLauncherSha256='b'*64
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @wrong) LauncherMismatch
    # An exact old BAT is still not eligible; the old confirmation was update-only.
    $legacy=Join-Path $root 'OldCafe.bat'
    [IO.File]::WriteAllText($legacy,$original.Replace('# CAFE_UPDATE_MANAGED_PROMPT_V1',''))
    $wrong.LauncherPath=$legacy;$wrong.InstalledLauncherSha256=(Get-FileHash -LiteralPath $legacy).Hash.ToLowerInvariant()
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @wrong) LauncherMismatch

    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) Recorded
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) ReceiptAlreadyPresent
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke -UseGitHubAttestation) ReceiptMismatch
    $redirect=@{}+$invoke;$redirect.LauncherPath=$other
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @redirect) ReceiptMismatch
    $redirect=@{}+$invoke;$redirect.IndependentSignerSha256='c'*64
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @redirect) ReceiptMismatch
    $fixture.Sid='S-1-5-21-1-2-3-1002'
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) ReceiptMismatch
    $fixture.Sid=$sid
    [IO.File]::WriteAllText($bat,'tampered')
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) LauncherMismatch
    [IO.File]::WriteAllText($bat,$original)
    [IO.File]::WriteAllText($publisher,'tampered')
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) PublisherMismatch
    [IO.File]::WriteAllText($publisher,'fixture publisher bytes')
    $fixture.Busy=$true
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) DeferredBusy
    $fixture.Busy=$false
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}')
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) NotEligible
    [IO.File]::Delete($settings)
    if($fixture.Starts){throw 'An ineligible request launched the installer.'}

    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) InstallerStarted
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) NoReceipt
    if($fixture.Starts -ne 1 -or [IO.File]::Exists($pending)){throw 'Single-use behavior failed.'}
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) Recorded
    $fixture.Now+=[TimeSpan]::FromMinutes(5).Ticks
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) ReceiptExpired
    Assert-Bridge (Save-CafeManagedUpdateBridgeReceipt @record) Recorded
    # Restore the genuine Authenticode verifier. Only the unsigned refusal
    # path is exercised natively; there is no trusted installer in the fixture.
    & $module {Set-Item -Path Function:script:Invoke-CafeBridgeTrustedInstaller -Value $script:originalBridge}
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) BridgeRefused
    Assert-Bridge (Invoke-CafeManagedUpdateBridge @invoke) NoReceipt
    'PASS: old prompt, failed replacement, test/Home/pairing/busy gates, exact user/BAT/descriptor binding, expiry, single use, real unsigned rejection.'
}finally{
    $env:CAFE_LAUNCHER_TEST_MODE=$before
    $env:CAFE_MANAGED_LAUNCH=$managed
    $env:CAFE_SHARED_VERIFIED_PAYLOAD=$shared
    Remove-Module $module -ErrorAction SilentlyContinue
    $own=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($own -and $own.Name -ceq $name -and $own.Parent.FullName.TrimEnd('\') -ieq $base -and
       ($own.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
