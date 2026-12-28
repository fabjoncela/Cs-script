# Native Windows PowerShell 5.1 disposable hidden control fixture. No window shown.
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
$found=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Set-CafeInlineLoadingMark'})
if($found.Count -ne 1){throw 'Missing exact inline mark'}
if($found[0].Extent.Text -match 'Win32Window|Form\]\s*::|\.Show\(|\.ShowDialog\(|Timer|Start-Sleep|DoEvents'){throw 'Inline mark creates unrelated UI or wait'}
. ([scriptblock]::Create($found[0].Extent.Text))
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class CafeInlineReviewNative{[DllImport("user32.dll")]public static extern IntPtr GetWindow(IntPtr p,uint mode);[DllImport("user32.dll")]public static extern IntPtr GetParent(IntPtr p);}'
$f=[Windows.Forms.Form]::new();$label=[Windows.Forms.Label]::new();$b=$null
try{
 $label.Size=[Drawing.Size]::new(440,30);$label.Text='  CAFE | Checking profile and updates...';$label.BackColor=[Drawing.Color]::FromArgb(24,29,38);$label.ForeColor=[Drawing.Color]::White
 $f.Controls.Add($label)
 $h=$f.Handle;$lh=$label.Handle
 Set-CafeInlineLoadingMark $label
 if($label.Padding.Left -ne 28 -or $f.Visible -or $f.OwnedForms.Count -ne 0 -or [CafeInlineReviewNative]::GetWindow($h,4) -ne [IntPtr]::Zero -or [CafeInlineReviewNative]::GetParent($lh) -ne $h){throw 'Footer ownership/layout changed'}
 $b=[Drawing.Bitmap]::new(440,30);$label.DrawToBitmap($b,[Drawing.Rectangle]::new(0,0,440,30))
 if(-not [Windows.Forms.SystemInformation]::HighContrast){
   foreach($xy in @(@(14,4),@(3,15),@(25,15),@(14,26))){if($b.GetPixel($xy[0],$xy[1]).R -lt 75){throw 'Inline ring missing'}}
   $bright=0;for($x=8;$x -lt 22;$x++){for($y=10;$y -lt 21;$y++){if($b.GetPixel($x,$y).R -gt 100){$bright++}}};if($bright -lt 12){throw 'FC strokes missing'}
 }
 $label.Text='  CAFE | Checks finished | %TEMP%\CafeLauncher.log'
 if($label.Padding.Left -ne 0){throw 'Readiness did not remove reserved padding'}
 $label.DrawToBitmap($b,[Drawing.Rectangle]::new(0,0,440,30))
 if($b.GetPixel(14,4).ToArgb() -ne $label.BackColor.ToArgb()){throw 'Readiness did not remove mark'}
 if($f.Visible -or $f.OwnedForms.Count -or [CafeInlineReviewNative]::GetWindow($h,4) -ne [IntPtr]::Zero){throw 'Native main ownership changed'}
}finally{if($b){$b.Dispose()};$f.Dispose()}
if($payload -match 'New-CafeSplash|Close-CafeSplash|CafeSplash\.Show'){throw 'Unsafe separate splash retained'}
if($payload -notmatch [regex]::Escape('[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()')){throw 'Existing first Paint changed'}
foreach($gate in 'CAFE_LAUNCHER_TEST_MODE','CAFE_WEB_ACTION','CAFE_HOME_ACTION','CAFE_HOME_PLAY_V2_ACTION'){
 if($payload -notmatch ('(?s)\$footer.ForeColor=.*?\$env:'+ $gate +'.*?Set-CafeInlineLoadingMark \$footer')){throw "Desktop guard missing $gate"}
}
'PASS: native hidden main HWND has no owner or new owned form; existing footer draws and removes inline FC mark, actual first Paint source unchanged'
