#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -ErrorAction Stop

function Get-CafeManagedDesktopRoot {
    [CmdletBinding()]
    param()
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $profile){throw 'Local application data is unavailable.'}
    return (Join-Path $profile 'CafeLauncher\Managed')
}

function New-DesktopResult([string]$Status,$Selection) {
    return [pscustomobject]@{
        Status=$Status
        Version=if($Selection){$Selection.Version}else{$null}
        LauncherPath=if($Selection){$Selection.LauncherPath}else{$null}
        LauncherSha256=if($Selection){$Selection.LauncherSha256}else{$null}
    }
}

function Test-ManagedDesktopBAT([string]$Path) {
    try{
        # CMD must only see an exact, fixed-drive BAT path with no shell expansion.
        if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\\cafe\.bat\z'){return $false}
        $header=@(Get-Content -LiteralPath $Path -TotalCount 32 -ErrorAction Stop)
        return ($header -ccontains '@echo off' -and $header -ccontains '# POWERSHELL_GUI' -and
                $header -ccontains '# CAFE_HOME_REMOTE_V1' -and $header -ccontains '# CAFE_MANAGED_LAUNCH_V1')
    }catch{return $false}
}

function Get-CafeManagedPairedLauncher {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][IO.FileStream]$ActivityFence)
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return (New-DesktopResult 'TestMode' $null)}
        # A trusted caller must pass the real exclusive handle returned by the supervisor.
        $expected=[IO.Path]::GetFullPath((Join-Path $Root 'activity.lock'))
        if(-not $ActivityFence.CanWrite -or $ActivityFence.SafeFileHandle.IsClosed -or $ActivityFence.Name -ine $expected){
            return (New-DesktopResult 'FenceRequired' $null)
        }
        $probe=Enter-CafeManagedActivityFence -Root $Root
        if($null -ne $probe){
            $probe.Dispose()
            return (New-DesktopResult 'FenceRequired' $null)
        }
        $selected=Get-CafeManagedLaunchSelection -Root $Root -RequireManaged
        if($selected.Status -cne 'Managed'){return (New-DesktopResult 'ManagedUnavailable' $null)}
        if(-not (Test-ManagedDesktopBAT $selected.LauncherPath)){return (New-DesktopResult 'UnsupportedBuild' $null)}
        return (New-DesktopResult 'Ready' $selected)
    }catch{return (New-DesktopResult 'ManagedUnavailable' $null)}
}

function Enter-CafeManagedDesktopSession {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    if(-not (Test-CafeManagedMigrationEnabled -Root $Root)){return}
    $path=Join-Path $Root 'desktop-session.lock'
    try{
        $attributes=[IO.File]::GetAttributes($path)
        if($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)){return}
    }catch [IO.FileNotFoundException] {}
    $lease=$null
    try{
        $lease=[IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        # A crashed remote shim may have started CMD before acknowledging it.
        # Unknown durable state blocks both launch paths and the updater's idle probe.
        foreach($guard in @('desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            try{
                $null=[IO.File]::GetAttributes((Join-Path $Root $guard))
                $lease.Dispose()
                return
            }catch [IO.FileNotFoundException]{}
        }
        return $lease
    }catch{if($lease){$lease.Dispose()};return}
}

function Test-CafeManagedDesktopSessionIdle {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    $lease=$null
    try{$lease=Enter-CafeManagedDesktopSession -Root $Root;return ($null -ne $lease)}
    catch{return $false}
    finally{if($null -ne $lease){$lease.Dispose()}}
}

function Invoke-CafeManagedDesktopLaunch {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][scriptblock]$IsEligible,
        [Parameter(Mandatory)][scriptblock]$StartVerified,
        [Parameter(Mandatory)][scriptblock]$WaitForExit
    )
    # The scriptblocks come from the trusted installed shim, never from arguments in a job/manifest.
    $activity=$null
    $session=$null
    $started=$null
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return (New-DesktopResult 'TestMode' $null)}
        $eligible=& $IsEligible
        if($eligible -isnot [bool] -or -not $eligible){return (New-DesktopResult 'NotEligible' $null)}
        if(-not (Test-CafeManagedMigrationEnabled -Root $Root)){return (New-DesktopResult 'ManagedUnavailable' $null)}
        $activity=Enter-CafeManagedActivityFence -Root $Root
        if($null -eq $activity){return (New-DesktopResult 'Busy' $null)}
        $eligible=& $IsEligible
        if($eligible -isnot [bool] -or -not $eligible){return (New-DesktopResult 'NotEligible' $null)}
        $selected=Get-CafeManagedPairedLauncher -Root $Root -ActivityFence $activity
        if($selected.Status -cne 'Ready'){return $selected}
        $session=Enter-CafeManagedDesktopSession -Root $Root
        if($null -eq $session){return (New-DesktopResult 'DesktopBusy' $null)}
        # Write before entering process creation. Losing the wrapper must not
        # make an uncertain child look idle when Windows releases its leases.
        $guardPath=Join-Path $Root 'desktop-local-in-doubt.lock'
        try{
            $guard=[IO.FileStream]::new($guardPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try{$guard.WriteByte(1);$guard.Flush($true)}finally{$guard.Dispose()}
        }catch{return (New-DesktopResult 'SessionUnknown' $null)}
        try{$started=& $StartVerified $selected}
        catch{return (New-DesktopResult 'SessionUnknown' $null)}
        if($started -isnot [IDisposable]){return (New-DesktopResult 'SessionUnknown' $null)}
        # Do not block other remote jobs merely because the desktop is open. Retain the
        # separate session lease until CMD (including its synchronous restart loop) exits.
        $activity.Dispose()
        $activity=$null
        try{
            $exited=& $WaitForExit $started
            if($exited -isnot [bool] -or -not $exited){return (New-DesktopResult 'SessionUnknown' $null)}
            [IO.File]::Delete($guardPath)
        }catch{return (New-DesktopResult 'SessionUnknown' $null)}
        return (New-DesktopResult 'Closed' $null)
    }catch{return (New-DesktopResult 'StartFailed' $null)}
    finally{
        if($started -is [IDisposable]){$started.Dispose()}
        if($null -ne $session){$session.Dispose()}
        if($null -ne $activity){$activity.Dispose()}
    }
}

function New-CafeManagedDesktopProcessInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$LauncherPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LauncherSha256)
    if(-not (Test-ManagedDesktopBAT $LauncherPath)){throw 'Unsupported managed launcher.'}
    $info=[Diagnostics.ProcessStartInfo]::new()
    # Parent owns the desktop session lease. Run only the signed BAT's PowerShell
    # payload in the child; running CMD/BAT again would try to take the same lease.
    # Even if the local pathname changes after selection, execute the bytes
    # checked against the signed manifest, not a later reopen of that pathname.
        $runner=@'
$ErrorActionPreference='Stop'
try{
    $path='MANAGED_PATH'
    $expected='MANAGED_SHA256'
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(([IO.File]::GetAttributes($p)) -band [IO.FileAttributes]::ReparsePoint){throw 'Invalid launcher path.'}
    }
    $f=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        if($f.Length -lt 1 -or $f.Length -gt 4MB){throw 'Invalid launcher size.'}
        $bytes=[byte[]]::new([int]$f.Length)
        for($offset=0;$offset -lt $bytes.Length;){
            $n=$f.Read($bytes,$offset,$bytes.Length-$offset)
            if($n -le 0){throw 'Truncated launcher.'}
            $offset+=$n
        }
        if($f.ReadByte() -ne -1){throw 'Launcher size changed.'}
    }finally{$f.Dispose()}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    if($actual -cne $expected){throw 'Launcher digest changed.'}
    $lines=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) -split '\r\n'
    $i=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
    if($i -lt 0 -or $i -ge 32 -or $i -ge $lines.Length-1){throw 'Invalid launcher payload.'}
    $code=$lines[($i+1)..($lines.Length-1)] -join [Environment]::NewLine
    $env:CAFE_SCRIPT=$path
    Invoke-Expression $code
}catch{exit 2}
'@
        $runner=$runner.Replace('MANAGED_SHA256',$LauncherSha256).Replace('MANAGED_PATH',$LauncherPath.Replace("'","''"))
        $info.FileName=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $info.Arguments='-NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($runner))
    $info.WorkingDirectory=[IO.Path]::GetDirectoryName($LauncherPath)
    $info.CreateNoWindow=$true
    $info.UseShellExecute=$false
    foreach($name in @($info.EnvironmentVariables.Keys)){
        if($name -match '\ACAFE_'){ $info.EnvironmentVariables.Remove($name) }
    }
    # Advisory suppression signal only. It must never confer remote permissions.
    $info.EnvironmentVariables['CAFE_MANAGED_LAUNCH']='1'
    return $info
}

Export-ModuleMember -Function Get-CafeManagedDesktopRoot,Get-CafeManagedPairedLauncher,Enter-CafeManagedDesktopSession,Test-CafeManagedDesktopSessionIdle,Invoke-CafeManagedDesktopLaunch,New-CafeManagedDesktopProcessInfo
