# Native Windows PowerShell 5.1, disposable offscreen only. Never show Cafe.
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
foreach($name in 'New-CafeSplash','Close-CafeSplash'){
 $found=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
 if($found.Count -ne 1){throw "Missing exact top-level $name"}
 . ([scriptblock]::Create($found[0].Extent.Text))
}
$sw=[Diagnostics.Stopwatch]::StartNew()
$script:CafeSplash=New-CafeSplash
$b=[Drawing.Bitmap]::new(120,120)
try{
 if($script:CafeSplash.Visible -or $script:CafeSplash.ShowInTaskbar -or $script:CafeSplash.Enabled -or $script:CafeSplash.TopMost){throw 'Unexpected splash UI mode'}
 $script:CafeSplash.DrawToBitmap($b,[Drawing.Rectangle]::new(0,0,120,120))
 $sw.Stop()
 if($b.GetPixel(0,0).ToArgb() -ne [Drawing.Color]::FromArgb(24,29,38).ToArgb()){throw 'Dark surface missing'}
 foreach($xy in @(@(60,15),@(105,60),@(60,105),@(15,60))){
   $c=$b.GetPixel($xy[0],$xy[1]);if($c.R -lt 100 -or $c.G -lt 100 -or $c.B -lt 100){throw 'Thin white ring missing'}
 }
 $bright=0;for($x=35;$x -lt 85;$x++){for($y=40;$y -lt 80;$y++){if($b.GetPixel($x,$y).R -gt 170){$bright++}}}
 if($bright -lt 100){throw 'FC centre lettering missing'}
 foreach($xy in @(@(43,59),@(52,47),@(52,60),@(66,60))){
   if($b.GetPixel($xy[0],$xy[1]).R -lt 170){throw 'Geometric FC stroke missing'}
 }
 if($b.GetPixel(84,60).ToArgb() -ne [Drawing.Color]::FromArgb(24,29,38).ToArgb()){throw 'C opening not preserved'}
}finally{$b.Dispose();$old=$script:CafeSplash;Close-CafeSplash}
if($script:CafeSplash -or -not $old.IsDisposed){throw 'Splash not disposed'}
Close-CafeSplash
if($payload -notmatch [regex]::Escape('[CafeTimingTrace]::MarkDashboardReady();Close-CafeSplash;$startupTimer.Start()')){throw 'First paint lifecycle differs'}
foreach($gate in 'CAFE_LAUNCHER_TEST_MODE','CAFE_WEB_ACTION','CAFE_HOME_ACTION','CAFE_HOME_PLAY_V2_ACTION'){
 if($payload -notmatch ('(?s)\$script:CafeSplash=\$null.*?if\(\[Environment\]::UserInteractive.*?\$env:'+ $gate +'.*?New-CafeSplash;')){throw "Splash gate missing $gate"}
}
if($raw -notmatch [regex]::Escape('catch { if($script:CafeSplash){try{$script:CafeSplash.Dispose()}catch{}}; $msg=')){throw 'BAT error cleanup absent'}
# Actual Home desktop uses a dedicated STA ReuseThread runspace. Prove the
# parent-style runspace disposal destroys a hidden native Form handle even
# when startup aborts before the main Paint/finally. No window is shown.
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class CafeSplashReviewNative{[DllImport("user32.dll")]public static extern bool IsWindow(IntPtr p);}'
$runspace=[RunspaceFactory]::CreateRunspace()
$runspace.ApartmentState='STA';$runspace.ThreadOptions='ReuseThread';$runspace.Open()
$power=[PowerShell]::Create();$power.Runspace=$runspace
$h=[IntPtr]::Zero
try{
 $body=($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-CafeSplash'}).Extent.Text
 $null=$power.AddScript($body+";"+'$script:ReviewOnlyForm=New-CafeSplash; $script:ReviewOnlyForm.Handle',$false)
 $out=@($power.Invoke())
 if($out.Count -ne 1 -or $power.HadErrors){throw 'Hidden form construction failed'}
 $h=[IntPtr]$out[0]
 if(-not [CafeSplashReviewNative]::IsWindow($h)){throw 'Hidden native handle not created'}
 $power.Commands.Clear();$null=$power.AddScript('throw "synthetic early startup failure"',$false)
 $failed=$false;try{$null=$power.Invoke()}catch{$failed=$true}
 if(-not $failed -and -not $power.HadErrors){throw 'Synthetic failure was not preserved'}
}finally{$power.Dispose();$runspace.Dispose()}
if([CafeSplashReviewNative]::IsWindow($h)){throw 'STA disposal retained a hidden window'}
'PASS: native offscreen FC visual and close; first artwork ' + $sw.ElapsedMilliseconds + 'ms, not a startup benchmark'
