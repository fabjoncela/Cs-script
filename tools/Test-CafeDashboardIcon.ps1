# Native WinPS 5.1 disposable form; no real Cafe or shell settings changed.
#Requires -Version 5.1
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$root=Split-Path -Parent $PSScriptRoot
$raw=[IO.File]::ReadAllText((Join-Path $root 'cafe.bat'))
$marker="# POWERSHELL_GUI"+[Environment]::NewLine
$payload=$raw.Substring($raw.IndexOf($marker,[StringComparison]::Ordinal)+$marker.Length)
$t=$null;$e=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$t,[ref]$e)
if($e.Count){throw 'Payload syntax failed'}
$found=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.TryStatementAst] -and $_.Extent.Text.StartsWith('try{$form.Icon=[Drawing.Icon]::new(')})
if($found.Count -ne 1){throw 'Exact dashboard icon assignment missing'}
$encoded=[regex]::Match($found[0].Extent.Text,"FromBase64String\('([A-Za-z0-9+/=]+)'\)")
if(-not $encoded.Success){throw 'Embedded icon missing'}
if([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $root 'launcher/branding/Cafe-FC.ico'))) -cne $encoded.Groups[1].Value){throw 'Source icon differs from embedded bytes'}
if($payload -notmatch '\$form=New-Object System.Windows.Forms.Form\r?\ntry\{\$form.Icon=.*?\}catch\{\}\r?\n\$form.Text='){throw 'Icon is not set before main form construction'}
if($found[0].Extent.Text -match 'Start-Process|\.Show\(|ShowDialog|Add-Type|AppUserModelID|Registry|WriteAllBytes'){throw 'Unexpected icon side effect'}
$assign=[scriptblock]::Create($found[0].Extent.Text)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CafeIconReviewNative {
 [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr window, uint msg, IntPtr w, IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
 [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr window,uint relation);
 [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr window,int index);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window,int mode);
}
"@
function Assert-BrandPixels([IntPtr]$NativeIcon){
    if($NativeIcon -eq [IntPtr]::Zero){throw 'Window icon missing'}
    $i=[Drawing.Icon]::FromHandle($NativeIcon);$b=$null
    try{
        $b=$i.ToBitmap();$w=$b.Width;$h=$b.Height
        if($w -lt 16 -or $h -lt 16 -or $b.GetPixel(0,0).A -ne 0){throw 'Native icon shape differs'}
        $bright=0;$dark=0
        for($x=0;$x -lt $w;$x++){for($y=0;$y -lt $h;$y++){$pixel=$b.GetPixel($x,$y);if($pixel.A -gt 128){if($pixel.R -gt 160 -and $pixel.B -gt 160){$bright++}elseif($pixel.R -lt 90 -and $pixel.B -lt 100){$dark++}}}}
        if($bright -lt 10 -or $dark -lt 10){throw 'Native icon branding pixels missing'}
        return "$w x $h"
    }finally{if($b){$b.Dispose()};$i.Dispose()}
}
$form=[Windows.Forms.Form]::new();$f=$form
try{
    $f.Text='Cafe FC icon disposable check';$f.ClientSize=[Drawing.Size]::new(300,160)
    $f.Opacity=0;$timer=[Diagnostics.Stopwatch]::StartNew();. $assign;$timer.Stop()
    if($f.IsHandleCreated -or $f.Visible -or $f.OwnedForms.Count -ne 0 -or -not $f.ShowIcon -or -not $f.ShowInTaskbar){throw 'Brand assignment changed window lifecycle'}
    $h=$f.Handle
    if([CafeIconReviewNative]::GetWindow($h,4) -ne [IntPtr]::Zero){throw 'Window acquired an owner'}
    $small=Assert-BrandPixels ([CafeIconReviewNative]::SendMessage($h,0x7f,[IntPtr]::Zero,[IntPtr]::Zero))
    $large=Assert-BrandPixels ([CafeIconReviewNative]::SendMessage($h,0x7f,[IntPtr]::new(1),[IntPtr]::Zero))
    if(([CafeIconReviewNative]::GetWindowLong($h,-20) -band 0x40000) -eq 0){throw 'Taskbar-eligible window style not present'}
    # Real nonactivating show on the native HWND, zero opacity to avoid user interruption.
    [void][CafeIconReviewNative]::ShowWindow($h,4)
    if(-not [CafeIconReviewNative]::IsWindowVisible($h)){throw 'Native visible style missing'}
    $null=Assert-BrandPixels ([CafeIconReviewNative]::SendMessage($h,0x7f,[IntPtr]::Zero,[IntPtr]::Zero))
    $null=Assert-BrandPixels ([CafeIconReviewNative]::SendMessage($h,0x7f,[IntPtr]::new(1),[IntPtr]::Zero))
    [void][CafeIconReviewNative]::ShowWindow($h,0)
}finally{$f.Dispose()}
"PASS: exact embedded FC icon, native small ($small) and large ($large) window icons, taskbar-eligible unowned HWND and nonactivating native show. Icon assignment $($timer.ElapsedMilliseconds) ms; Explorer grouping/rendering is not asserted."
