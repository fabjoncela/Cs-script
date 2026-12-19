#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if($env:OS -cne 'Windows_NT'){throw 'Native Windows required for the shortcut fixture.'}
function Assert-ShortcutStatus($Expected,$Actual){
    if($Actual.Status -cne $Expected){throw "Expected $Expected, got $($Actual.Status)."}
}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeShortcutFixture '+[guid]::NewGuid().ToString('N'))
$desktop=Join-Path $temp 'Desktop'
$root=Join-Path $temp 'CafeLauncher\Managed'
$entry=Join-Path $root 'entry'
$launcher=Join-Path $entry 'cafe.bat'
$link=Join-Path $desktop 'Cafe.lnk'
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedShortcut.psm1') -Force -PassThru
try{
    $null=[IO.Directory]::CreateDirectory($entry)
    $null=[IO.Directory]::CreateDirectory($desktop)
    [IO.File]::WriteAllText($launcher,'@echo off')
    $digest=(Get-FileHash -LiteralPath $launcher -Algorithm SHA256).Hash.ToLowerInvariant()
    if([Environment]::UserInteractive){
        Assert-ShortcutStatus InvalidRoot (Publish-CafeManagedDesktopShortcut -Root $root -PinnedEntrySha256 $digest)
    }
    Assert-ShortcutStatus InvalidEntry (& $mod {param($r,$d) Publish-CafeShortcutAt $r $d ('b'*64)} $root $desktop)
    Assert-ShortcutStatus UnsafeDesktop (& $mod {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $root (Join-Path $temp 'absent desktop') $digest)
    if([IO.File]::Exists($link)){throw 'Invalid entry created a shortcut.'}

    # An unrelated or malformed file is never overwritten.
    [IO.File]::WriteAllText($link,'unrelated')
    $before=(Get-FileHash -LiteralPath $link).Hash
    Assert-ShortcutStatus ShortcutConflict (& $mod {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $root $desktop $digest)
    if((Get-FileHash -LiteralPath $link).Hash -cne $before){throw 'Unrelated shortcut changed.'}
    [IO.File]::Delete($link)

    Assert-ShortcutStatus Created (& $mod {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $root $desktop $digest)
    $before=(Get-FileHash -LiteralPath $link).Hash
    Assert-ShortcutStatus AlreadyCurrent (& $mod {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $root $desktop $digest)
    if((Get-FileHash -LiteralPath $link).Hash -cne $before){throw 'Idempotent repair rewrote the shortcut.'}

    $shell=New-Object -ComObject WScript.Shell
    $shortcut=$null
    try{
        $shortcut=$shell.CreateShortcut($link)
        if($shortcut.TargetPath -ine $launcher -or [string]$shortcut.Arguments -ne ''){
            throw 'Shortcut target or arguments are incorrect.'
        }
        $shortcut.Arguments='custom'
        $shortcut.Save()
    }finally{
        if($shortcut){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut)}
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
    $before=(Get-FileHash -LiteralPath $link).Hash
    Assert-ShortcutStatus ShortcutConflict (& $mod {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $root $desktop $digest)
    if((Get-FileHash -LiteralPath $link).Hash -cne $before){throw 'User-modified shortcut changed.'}
    if(@(Get-ChildItem -LiteralPath $desktop -Force).Count -ne 1){throw 'Staged shortcut was left behind.'}
    Write-Output 'Native Cafe shortcut checks passed in the disposable Desktop.'
}finally{
    Remove-Module $mod -ErrorAction SilentlyContinue
    if([IO.Directory]::Exists($temp)){
        $resolved=[IO.Path]::GetFullPath((Get-Item -LiteralPath $temp).FullName)
        $parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
        if([IO.Path]::GetDirectoryName($resolved) -ine $parent -or [IO.Path]::GetFileName($resolved) -cnotmatch '^CafeShortcutFixture [0-9a-f]{32}$'){
            throw 'Refusing to clean up outside the disposable shortcut fixture.'
        }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
