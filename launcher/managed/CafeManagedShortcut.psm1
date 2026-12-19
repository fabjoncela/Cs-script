#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$shortcutDescription='Cafe managed launcher'

function Test-CafeShortcutLocalPath([string]$Path,[bool]$Directory) {
    try {
        if($Path -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetFullPath($Path) -ine $Path){return $false}
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))
        if($drive.DriveType -ne [IO.DriveType]::Fixed){return $false}
        for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $attributes=[IO.File]::GetAttributes($p)
            if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){
                return $false
            }
        }
        return $true
    }catch{return $false}
}
function Test-CafeShortcutPathExists([string]$Path){
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}
function Release-CafeShortcutCom($Object){
    if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)
    }
}
function Test-CafeOwnedShortcut($Shell,[string]$Link,[string]$Target,[string]$EntryDirectory){
    $shortcut=$null
    try{
        if(-not (Test-CafeShortcutLocalPath $Link $false)){return $false}
        $info=[IO.FileInfo]::new($Link)
        if($info.Length -lt 1 -or $info.Length -gt 65536){return $false}
        $shortcut=$Shell.CreateShortcut($Link)
        $icon=[regex]::Match([string]$shortcut.IconLocation,'\A(.+),\s*0\z')
        return ($shortcut.TargetPath -ieq $Target -and
                $shortcut.WorkingDirectory -ieq $EntryDirectory -and
                [string]::IsNullOrEmpty($shortcut.Arguments) -and
                [string]::IsNullOrEmpty($shortcut.Hotkey) -and
                $shortcut.Description -ceq $shortcutDescription -and
                $shortcut.WindowStyle -eq 1 -and
                $icon.Success -and $icon.Groups[1].Value -ieq $Target)
    }catch{return $false}finally{Release-CafeShortcutCom $shortcut}
}
function New-CafeShortcutResult([string]$Status){
    [pscustomobject]@{Status=$Status}
}
function Publish-CafeShortcutAt([string]$Root,[string]$Desktop,[string]$PinnedEntrySha256) {
    # Private adapter for the fixed current-user Desktop. Never run the BAT or
    # load code from the shortcut. Only an independently verified installer
    # can supply the expected stable entry digest.
    if($PinnedEntrySha256 -cnotmatch '^[a-f0-9]{64}$'){
        return (New-CafeShortcutResult 'InvalidEntry')
    }
    if(-not (Test-CafeShortcutLocalPath $Desktop $true)){
        return (New-CafeShortcutResult 'UnsafeDesktop')
    }
    $entry=Join-Path $Root 'entry'
    $target=Join-Path $entry 'cafe.bat'
    $link=Join-Path $Desktop 'Cafe.lnk'
    $shell=$null;$stage=$null
    try{
        if(-not (Test-CafeShortcutLocalPath $target $false) -or
           (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PinnedEntrySha256){
            return (New-CafeShortcutResult 'InvalidEntry')
        }
        $shell=New-Object -ComObject WScript.Shell
        if(Test-CafeShortcutPathExists $link){
            if(Test-CafeOwnedShortcut $shell $link $target $entry){return (New-CafeShortcutResult 'AlreadyCurrent')}
            return (New-CafeShortcutResult 'ShortcutConflict')
        }
        $stage=Join-Path $Desktop ('.CafeShortcut-'+[guid]::NewGuid().ToString('N')+'.lnk')
        $pending=$null
        try{
            $pending=$shell.CreateShortcut($stage)
            $pending.TargetPath=$target
            $pending.WorkingDirectory=$entry
            $pending.Arguments=''
            $pending.Description=$shortcutDescription
            $pending.Hotkey=''
            $pending.WindowStyle=1
            $pending.IconLocation=$target+',0'
            $pending.Save()
        }finally{Release-CafeShortcutCom $pending}
        if(-not (Test-CafeOwnedShortcut $shell $stage $target $entry)){
            return (New-CafeShortcutResult 'PublishFailed')
        }
        try{
            # Same-directory move, fails rather than replacing a concurrent
            # Cafe.lnk created by the user or another installer.
            [IO.File]::Move($stage,$link)
        }catch [IO.IOException]{
            if(Test-CafeShortcutPathExists $link){
                if(Test-CafeOwnedShortcut $shell $link $target $entry){return (New-CafeShortcutResult 'AlreadyCurrent')}
                return (New-CafeShortcutResult 'ShortcutConflict')
            }
            return (New-CafeShortcutResult 'PublishFailed')
        }
        return (New-CafeShortcutResult 'Created')
    }catch{
        return (New-CafeShortcutResult 'PublishFailed')
    }finally{
        if($stage -and [IO.File]::Exists($stage)){try{[IO.File]::Delete($stage)}catch{}}
        Release-CafeShortcutCom $shell
    }
}
function Publish-CafeManagedDesktopShortcut {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$PinnedEntrySha256)
    if($env:OS -cne 'Windows_NT' -or -not [Environment]::UserInteractive){
        return (New-CafeShortcutResult 'Unsupported')
    }
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local){return (New-CafeShortcutResult 'InvalidRoot')}
        $expected=[IO.Path]::GetFullPath((Join-Path $local 'CafeLauncher\Managed'))
        if($Root -ine $expected){return (New-CafeShortcutResult 'InvalidRoot')}
        $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
        return (Publish-CafeShortcutAt $expected $desktop $PinnedEntrySha256)
    }catch{return (New-CafeShortcutResult 'PublishFailed')}
}
Export-ModuleMember -Function Publish-CafeManagedDesktopShortcut
