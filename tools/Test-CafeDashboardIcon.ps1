# Native WinPS 5.1 disposable form; no real Cafe or shell settings changed.
#Requires -Version 5.1
$ErrorActionPreference='Stop'
# The hosted workflow runs the timing fixture first in the same WinPS process,
# which loads an older bootstrap type. Re-run this exact fixture in a fresh
# native process so it can compile the entire current bootstrap unmodified.
if('CafeLauncherUpdateBackgroundWorker' -as [type]){
    $native=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $native -NoLogo -NoProfile -File $PSCommandPath
    if($LASTEXITCODE -ne 0){throw 'Isolated native taskbar fixture failed'}
    return
}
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

# Compile the actual existing startup Add-Type (not a duplicate implementation).
$bootstrap=@($ast.EndBlock.Statements | Where-Object {$_.Extent.Text.StartsWith('Add-Type -Language CSharp -TypeDefinition')})
if($bootstrap.Count -ne 1 -or $bootstrap[0].Extent.Text -notmatch 'class CafeBar'){throw 'Taskbar identity must reuse the existing startup compilation'}
& ([scriptblock]::Create($bootstrap[0].Extent.Text))
$hooks=@($ast.EndBlock.Statements | Where-Object {$_.Extent.Text -match '^\$form\.Add_Handle(?:Created|Destroyed)\(' -and $_.Extent.Text -match '\[CafeBar\]::Set'})
if($hooks.Count -ne 2){throw 'Exact main-form handle hooks missing'}
$witness=@($ast.EndBlock.Statements | Where-Object {$_.Extent.Text -match '^\$cafeBarWitness=@\{'})
if($witness.Count -ne 1){throw 'Exact main-form ownership witness missing'}
if($hooks.Extent.Text -match 'Start-Process|Registry|ShowDialog|WriteAllBytes|SetCurrentProcessExplicitAppUserModelID'){throw 'Unexpected shell identity side effect'}
$script:CafeLauncherTestMode=$true
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CafeTaskbarFixtureRead {
 [StructLayout(LayoutKind.Sequential)] struct Key { public Guid f; public uint i; public Key(uint i) {f=new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");this.i=i;} }
 [StructLayout(LayoutKind.Explicit,Size=24)] struct Value {[FieldOffset(0)]public ushort t;[FieldOffset(8)]public IntPtr p;[FieldOffset(8)]public short b;}
 [ComImport,Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 interface Store {[PreserveSig]int Count(out uint n);[PreserveSig]int At(uint n,out Key k);[PreserveSig]int Get(ref Key k,out Value v);[PreserveSig]int Set(ref Key k,ref Value v);}
 [DllImport("shell32.dll")]static extern int SHGetPropertyStoreForWindow(IntPtr w,ref Guid g,out Store s);
 [DllImport("shell32.dll")]static extern int GetCurrentProcessExplicitAppUserModelID(out IntPtr s);
 [DllImport("ole32.dll")]static extern int PropVariantClear(ref Value v);
 public static string ProcessId() {
   IntPtr p; int hr=GetCurrentProcessExplicitAppUserModelID(out p);
   try{return hr==0?Marshal.PtrToStringUni(p):"Absent:"+hr;}finally{if(p!=IntPtr.Zero)Marshal.FreeCoTaskMem(p);}
 }
 public static string Read(IntPtr h,uint id) {
   Guid g=typeof(Store).GUID; Store s; if(SHGetPropertyStoreForWindow(h,ref g,out s)!=0)return "Unavailable";
   Key k=new Key(id); Value v=new Value();
   try {if(s.Get(ref k,out v)!=0)return "Unavailable"; if(v.t==0)return "Empty";if(v.t==31)return Marshal.PtrToStringUni(v.p);if(v.t==11)return v.b!=0?"True":"False";return "Unexpected";}
   finally{PropVariantClear(ref v);Marshal.ReleaseComObject(s);}
 }
 public static void SetPair(IntPtr h,string id,int pin) {
  Guid g=typeof(Store).GUID; Store s;if(SHGetPropertyStoreForWindow(h,ref g,out s)!=0)throw new Exception("Store unavailable");
  Key a=new Key(5),b=new Key(9);Value empty=new Value(),identity=new Value();
  try {
   if(s.Set(ref a,ref empty)!=0||s.Set(ref b,ref empty)!=0)throw new Exception("Fixture clear refused");
   if(pin>=0){Value prevent=new Value{t=11,b=(short)(pin==0?0:-1)};if(s.Set(ref b,ref prevent)!=0)throw new Exception("Fixture pin refused");}
   if(id!=""){identity.t=31;identity.p=Marshal.StringToCoTaskMemUni(id);if(s.Set(ref a,ref identity)!=0)throw new Exception("Fixture ID refused");}
  }finally{PropVariantClear(ref identity);Marshal.ReleaseComObject(s);}
 }
 public static void SetOther(IntPtr h,bool clear) {
  Guid g=typeof(Store).GUID; Store s;if(SHGetPropertyStoreForWindow(h,ref g,out s)!=0)throw new Exception("Store unavailable");
  Key k=new Key(5);Value v=new Value();
  try{if(!clear){v.t=31;v.p=Marshal.StringToCoTaskMemUni("Cafe.Fixture.Other");}if(s.Set(ref k,ref v)!=0)throw new Exception("Fixture store refused");}
  finally{PropVariantClear(ref v);Marshal.ReleaseComObject(s);}
 }
}
"@
$beforeProcess=[CafeTaskbarFixtureRead]::ProcessId()
$baseline=[Collections.Generic.List[double]]::new();$candidate=[Collections.Generic.List[double]]::new()
$identity=[Collections.Generic.List[double]]::new()
foreach($trial in 1..3){
    foreach($changed in @($false,$true)){
        $form=[Windows.Forms.Form]::new();$f=$form
        $paint=@{Elapsed=-1.0;Cleanup=$false}
        try{
            $f.Text='Cafe taskbar disposable check';$f.ClientSize=[Drawing.Size]::new(300,160);$f.Opacity=0
            . $assign
            if($changed){
                . ([scriptblock]::Create($witness[0].Extent.Text))
                foreach($hook in $hooks){. ([scriptblock]::Create($hook.Extent.Text))}
                $f.Add_HandleDestroyed({param($o) if($o.IsHandleCreated){$paint.Cleanup=([CafeTaskbarFixtureRead]::Read($o.Handle,5) -ceq 'Empty' -and [CafeTaskbarFixtureRead]::Read($o.Handle,9) -ceq 'Empty')}})
            }
            if($f.IsHandleCreated -or $f.Visible){throw 'Taskbar hook forced early handle/visibility'}
            $watch=[Diagnostics.Stopwatch]::StartNew()
            $f.Add_Paint({if($paint.Elapsed -lt 0){$paint.Elapsed=$watch.Elapsed.TotalMilliseconds}})
            $h=$f.Handle
            $handleMs=$watch.Elapsed.TotalMilliseconds
            if([CafeIconReviewNative]::GetWindow($h,4) -ne [IntPtr]::Zero){throw 'Taskbar identity acquired an owner'}
            if($changed){
                if([CafeTaskbarFixtureRead]::Read($h,5) -cne 'Cafe.FC.Test' -or [CafeTaskbarFixtureRead]::Read($h,9) -cne 'True'){throw 'Native window AppID/PreventPinning not verified'}
                if([CafeTaskbarFixtureRead]::Read($h,2) -cne 'Empty' -or [CafeTaskbarFixtureRead]::Read($h,3) -cne 'Empty' -or [CafeTaskbarFixtureRead]::Read($h,4) -cne 'Empty'){throw 'Unexpected relaunch properties'}
            }elseif([CafeTaskbarFixtureRead]::Read($h,5) -cne 'Empty'){throw 'Other form inherited explicit window AppID'}
            $null=Assert-BrandPixels ([CafeIconReviewNative]::SendMessage($h,0x7f,[IntPtr]::Zero,[IntPtr]::Zero))
            $null=Assert-BrandPixels ([CafeIconReviewNative]::SendMessage($h,0x7f,[IntPtr]::new(1),[IntPtr]::Zero))
            if(([CafeIconReviewNative]::GetWindowLong($h,-20) -band 0x40000) -eq 0){throw 'Taskbar-eligible style lost'}
            [void][CafeIconReviewNative]::ShowWindow($h,4);$f.Refresh();[Windows.Forms.Application]::DoEvents()
            if($paint.Elapsed -lt 0){throw 'Disposable first paint absent'}
            if($changed){$candidate.Add($paint.Elapsed);$identity.Add($handleMs)}
            else{$baseline.Add($paint.Elapsed)}
            [void][CafeIconReviewNative]::ShowWindow($h,0)
        }finally{$f.Dispose()}
        if($changed -and -not $paint.Cleanup){throw 'Window-local properties were not cleared at handle destruction'}
    }
}
if([CafeBar]::Set([IntPtr]::Zero,$true,$false) -or [CafeBar]::Set([IntPtr]::Zero,$true,$true)){throw 'Invalid HWND accepted'}
$other=[Windows.Forms.Form]::new()
try{
    $h=$other.Handle
    [CafeTaskbarFixtureRead]::SetOther($h,$false)
    if([CafeBar]::Set($h,$true,$false) -or [CafeBar]::Set($h,$true,$true) -or [CafeTaskbarFixtureRead]::Read($h,5) -cne 'Cafe.Fixture.Other'){throw 'Existing other window property overwritten'}
    [CafeTaskbarFixtureRead]::SetOther($h,$true)
}finally{$other.Dispose()}
$normal=[Windows.Forms.Form]::new();$owned=[Windows.Forms.Form]::new()
try{
    $h=$normal.Handle
    if(-not [CafeBar]::Set($h,$false,$false) -or [CafeTaskbarFixtureRead]::Read($h,5) -cne 'Cafe.FC' -or [CafeTaskbarFixtureRead]::Read($h,9) -cne 'True'){throw 'Normal production ID not verified'}
    $owned.Owner=$normal
    $oh=$owned.Handle
    if([CafeIconReviewNative]::GetWindow($oh,4) -eq [IntPtr]::Zero -or [CafeBar]::Set($oh,$false,$false) -or [CafeTaskbarFixtureRead]::Read($oh,5) -cne 'Empty'){throw 'Owned window accepted'}
    if(-not [CafeBar]::Set($h,$false,$true) -or [CafeTaskbarFixtureRead]::Read($h,5) -cne 'Empty'){throw 'Normal production ID cleanup failed'}
}finally{$owned.Dispose();$normal.Dispose()}
# Invoke the actual form hooks again with pre-existing same identity and
# with changed post-set properties. Neither case may clear foreign state.
foreach($case in @('PreexistingSame','ChangedPin','ChangedId')){
    $form=[Windows.Forms.Form]::new();$observed=@{Preserved=$false}
    try{
        if($case -ceq 'PreexistingSame'){$form.Add_HandleCreated({param($o)[CafeTaskbarFixtureRead]::SetPair($o.Handle,'Cafe.FC.Test',1)})}
        . ([scriptblock]::Create($witness[0].Extent.Text))
        foreach($hook in $hooks){. ([scriptblock]::Create($hook.Extent.Text))}
        $form.Add_HandleDestroyed({param($o)
            if($o.IsHandleCreated){
                $expectedId=if($case -ceq 'ChangedId'){'Cafe.Fixture.Other'}else{'Cafe.FC.Test'}
                $expectedPin=if($case -ceq 'ChangedPin'){'False'}else{'True'}
                $observed.Preserved=([CafeTaskbarFixtureRead]::Read($o.Handle,5) -ceq $expectedId -and [CafeTaskbarFixtureRead]::Read($o.Handle,9) -ceq $expectedPin)
                [CafeTaskbarFixtureRead]::SetPair($o.Handle,'',-1)
            }
        })
        $h=$form.Handle
        if($case -ceq 'PreexistingSame'){
            if($cafeBarWitness.Handle -ne [IntPtr]::Zero){throw 'Pre-existing exact identity claimed'}
        }else{
            if($cafeBarWitness.Handle -ne $h){throw 'Authentic successful HWND witness missing'}
            if($case -ceq 'ChangedPin'){[CafeTaskbarFixtureRead]::SetPair($h,'Cafe.FC.Test',0)}
            else{[CafeTaskbarFixtureRead]::SetPair($h,'Cafe.Fixture.Other',1)}
        }
    }finally{$form.Dispose()}
    if(-not $observed.Preserved -or $cafeBarWitness.Handle -ne [IntPtr]::Zero){throw ('Foreign property cleanup refusal failed: '+$case)}
}
if([CafeTaskbarFixtureRead]::ProcessId() -cne $beforeProcess){throw 'Process-wide AppID changed'}
'PASS: actual main-window hooks, window-only AppID, PreventPinning, existing FC icons, empty relaunch, ownerless taskbar style, successful HWND ownership, foreign-property cleanup refusal, failure fallback; process-wide identity unchanged.'
'Disposable first paint baseline ms: '+(($baseline | ForEach-Object {[math]::Round($_,2)}) -join ',')
'Disposable first paint candidate ms: '+(($candidate | ForEach-Object {[math]::Round($_,2)}) -join ',')
'Disposable candidate handle+identity ms: '+(($identity | ForEach-Object {[math]::Round($_,2)}) -join ',')
'Explorer grouping/rendering and full Cafe startup remain unverified.'
