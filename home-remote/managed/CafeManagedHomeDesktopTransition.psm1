#Requires -Version 5.1
# The authenticated local controller must verify this module and its complete
# dependency closure before import. This entry does not enroll or write routes.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:setup=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSetup.psm1') -DisableNameChecking -PassThru
$script:desktop=Import-Module (Join-Path $PSScriptRoot 'CafeManagedDesktop.psm1') -DisableNameChecking -PassThru

function New-CafeHomeBridgeResult([string]$Status,[string]$Route) {
    return [pscustomobject]@{Status=$Status;Route=$Route}
}
function Invoke-CafeHomeBridgeProcess($Info) {
    $process=[Diagnostics.Process]::Start($Info)
    if(-not $process){return $false}
    try{
        $process.WaitForExit()
        return ($process.HasExited -and $process.ExitCode -eq 0)
    }finally{$process.Dispose()}
}
function New-CafeHomeBridgeLegacyInfo([string]$Path) {
    # Use only the path from the verified selection, never an argument in a
    # route record. No expansions, separators or executable text are allowed.
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\\[cC][aA][fF][eE][A-Za-z0-9 ._()-]*\.[bB][aA][tT]\z'){
        throw 'Legacy launcher path is not safe for cmd.'
    }
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
    $info.Arguments='/d /v:off /s /c ""'+$Path+'""'
    $info.WorkingDirectory=[IO.Path]::GetDirectoryName($Path)
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    foreach($name in @($info.EnvironmentVariables.Keys)){if($name -like 'CAFE_*'){$info.EnvironmentVariables.Remove($name)}}
    # Suppress the legacy self-updater while the selected bytes are kept pinned
    # for the child lifetime. This hint cannot authorize a Home action.
    $info.EnvironmentVariables['CAFE_MANAGED_LAUNCH']='1'
    return $info
}
function Invoke-CafeHomeDesktopBridgeAtRoot {
    param([string]$Root,[string]$LegacyLauncherPath,[string]$LegacyLauncherSha256,
          [string]$PublisherKeySha256,[scriptblock]$IsEligible)
    try {
        $selection=& $script:setup {
            param($r,$old,$oldHash,$publisher,$check)
            Get-CafeManagedHomeDesktopTransition -Root $r -LegacyLauncherPath $old -LegacyLauncherSha256 $oldHash -PublisherKeySha256 $publisher -IsEligible $check
        } $Root $LegacyLauncherPath $LegacyLauncherSha256 $PublisherKeySha256 $IsEligible
        if($selection.Status -ceq 'LegacyReady'){
            try{
                if(-not $selection.ActivityFence.CanWrite -or -not $selection.LauncherHandle.CanRead){return (New-CafeHomeBridgeResult 'RecoveryRequired' 'Legacy')}
                $ok=$false
                try{$ok=Invoke-CafeHomeBridgeProcess (New-CafeHomeBridgeLegacyInfo $selection.LauncherPath)}catch{}
                if($ok){return (New-CafeHomeBridgeResult 'Closed' 'Legacy')}
                return (New-CafeHomeBridgeResult 'LaunchFailed' 'Legacy')
            }finally{$selection.LauncherHandle.Dispose();$selection.ActivityFence.Dispose()}
        }
        if($selection.Status -cne 'ManagedReady'){return (New-CafeHomeBridgeResult $selection.Status 'None')}

        # The selector released its own fence. Managed launch re-acquires the
        # activity and session fences and validates the confirmed release again.
        $ready=$IsEligible
        $safePath=(Get-Item Function:Test-CafeHomeBridgePath).ScriptBlock
        $check={
            $key=Join-Path $Root 'publisher-key.xml'
            if(-not (& $safePath $key) -or ([IO.FileInfo]::new($key)).Length -gt 8192 -or
               (Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PublisherKeySha256){
                return $false
            }
            return (& $ready $Root)
        }.GetNewClosure()
        $out=& $script:desktop {
            param($r,$check)
            Invoke-CafeManagedDesktopLaunch -Root $r -IsEligible $check -StartVerified {
                param($selected)
                $info=New-CafeManagedDesktopProcessInfo -LauncherPath $selected.LauncherPath -LauncherSha256 $selected.LauncherSha256
                return [Diagnostics.Process]::Start($info)
            } -WaitForExit {
                param($p)
                $p.WaitForExit()
                return ($p.HasExited -and $p.ExitCode -eq 0)
            }
        } $Root $check
        return (New-CafeHomeBridgeResult $out.Status 'Managed')
    }catch{return (New-CafeHomeBridgeResult 'RecoveryRequired' 'None')}
}

function Test-CafeHomeBridgePath([string]$Path) {
    try{
        for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $a=[IO.File]::GetAttributes($p)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($a -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path)){return $false}
        }
        return $true
    }catch{return $false}
}
function Invoke-CafeManagedHomeDesktopBridge {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][string]$LegacyLauncherPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LegacyLauncherSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256
    )
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return (New-CafeHomeBridgeResult 'NotEligible' 'None')}
        $process=[Diagnostics.Process]::GetCurrentProcess()
        try{if($process.SessionId -eq 0){return (New-CafeHomeBridgeResult 'NotEligible' 'None')}}finally{$process.Dispose()}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{
            if($identity.User.Value -cne $OwnerSid -or [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
                return (New-CafeHomeBridgeResult 'NotEligible' 'None')
            }
        }finally{$identity.Dispose()}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return (New-CafeHomeBridgeResult 'NotEligible' 'None')}
        # HOME is a protected PowerShell automatic variable, not a profile scratch name.
        $cafeProfile=Join-Path $local 'CafeLauncher'
        $root=Join-Path $cafeProfile 'Managed'
        $verify=(Get-Item Function:Test-CafeHomeBridgePath).ScriptBlock
        $eligible={
            param($store)
            if($store -ine $root){return $false}
            $settings=Join-Path $cafeProfile 'DeviceSettings.json'
            $paired=Join-Path $cafeProfile 'HomeRemote\Device.json'
            if(-not (& $verify $settings) -or -not (& $verify $paired)){return $false}
            try{$null=[IO.File]::GetAttributes((Join-Path $cafeProfile 'HomeRemote\UnpairPending'));return $false}
            catch [IO.FileNotFoundException]{}
            # Pairing is checked only for existence, never opened or rewritten.
            $file=[IO.FileStream]::new($settings,'Open','Read','Read')
            try{
                if($file.Length -lt 1 -or $file.Length -gt 1MB){return $false}
                $reader=[IO.StreamReader]::new($file,[Text.UTF8Encoding]::new($false,$true))
                try{$mode=$reader.ReadToEnd() | ConvertFrom-Json -ErrorAction Stop}finally{$reader.Dispose()}
                return [bool]($mode.Environment -ceq 'HomePC')
            }finally{$file.Dispose()}
        }.GetNewClosure()
        return (Invoke-CafeHomeDesktopBridgeAtRoot $root $LegacyLauncherPath $LegacyLauncherSha256 $PublisherKeySha256 $eligible)
    }catch{return (New-CafeHomeBridgeResult 'RecoveryRequired' 'None')}
}
Export-ModuleMember -Function Invoke-CafeManagedHomeDesktopBridge
