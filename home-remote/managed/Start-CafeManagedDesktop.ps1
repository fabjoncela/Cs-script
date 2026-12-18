#Requires -Version 5.1
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Assert-InstalledBootstrapPath([string]$Path,[bool]$Directory) {
    for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
        $attributes=[IO.File]::GetAttributes($cursor)
        if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory -or $cursor -ine $Path)){
            throw 'Invalid installed bootstrap location.'
        }
    }
}

function Show-ManagedLaunchNotice([string]$Message) {
    try{
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($Message,'CafeLauncher','OK','Information')
    }catch{}
}

try{
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){exit 2}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){throw 'Local application data is unavailable.'}
    $root=Join-Path $local 'CafeLauncher\Managed'
    $bootstrap=Join-Path $root 'bootstrap'
    if([IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\') -ine $bootstrap){throw 'Use the installed Cafe shortcut.'}
    Assert-InstalledBootstrapPath $PSCommandPath $false
    foreach($module in @('CafeManagedDesktop.psm1','CafeManagedMigration.psm1','CafeManagedSupervisor.psm1','CafeManagedCore.psm1','CafeManagedGitHub.psm1')){
        Assert-InstalledBootstrapPath (Join-Path $bootstrap $module) $false
    }
    Import-Module (Join-Path $bootstrap 'CafeManagedDesktop.psm1') -DisableNameChecking -ErrorAction Stop
    $verifiedRoot=Get-CafeManagedDesktopRoot
    if($verifiedRoot -ine $root){throw 'Invalid managed store.'}

    $settings=Join-Path $local 'CafeLauncher\DeviceSettings.json'
    $pairing=Join-Path $local 'CafeLauncher\HomeRemote\Device.json'
    $unpair=Join-Path $local 'CafeLauncher\HomeRemote\UnpairPending'
    $validatePath=${function:Assert-InstalledBootstrapPath}
    $result=Invoke-CafeManagedDesktopLaunch -Root $root -IsEligible ({
        try{
            $process=[Diagnostics.Process]::GetCurrentProcess()
            try{if(-not [Environment]::UserInteractive -or $process.SessionId -eq 0){return $false}}
            finally{$process.Dispose()}
            & $validatePath $settings $false
            & $validatePath $pairing $false
            if((Get-Item -LiteralPath $settings).Length -gt 1MB -or (Test-Path -LiteralPath $unpair)){return $false}
            $mode=Get-Content -LiteralPath $settings -Raw | ConvertFrom-Json
            return ($mode.Environment -is [string] -and $mode.Environment -ceq 'HomePC')
        }catch{return $false}
    }.GetNewClosure()) -StartVerified {
        param($selected)
        $info=New-CafeManagedDesktopProcessInfo -LauncherPath $selected.LauncherPath -LauncherSha256 $selected.LauncherSha256
        return [Diagnostics.Process]::Start($info)
    } -WaitForExit {
        param($process)
        $process.WaitForExit()
        return $process.HasExited -and $process.ExitCode -eq 0
    }
    $notice=switch -CaseSensitive ($result.Status){
        'Closed' {exit 0}
        'Busy' {'Cafe is handling another action or update. Try again shortly.'}
        'DesktopBusy' {'Cafe is already open.'}
        'NotEligible' {'The managed shortcut needs your paired Home PC settings.'}
        'UnsupportedBuild' {'This verified Cafe build does not support the managed shortcut. Keep the current setup and check for a compatible release.'}
        default {'The managed Cafe launcher is not ready. No portable or test build was started.'}
    }
    Show-ManagedLaunchNotice $notice
    exit 2
}catch{
    Show-ManagedLaunchNotice 'The installed Cafe shortcut could not be verified. No launcher was started.'
    exit 2
}
