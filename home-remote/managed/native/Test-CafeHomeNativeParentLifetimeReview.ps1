#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Disposable native child fixture: no Cafe installation/task/remote route,
# no actual agent, no action, no termination or force-stop.
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeHomeNativeParentLifetimeReview.psm1') -Force -PassThru
if((& $mod {Get-CafeHomeNativeParentLifetimeReview $null}) -cne 'Unknown'){throw 'Missing proof accepted.'}
foreach($ready in @($false,$true)){
foreach($busy in @($false,$true)){
    foreach($claim in @($false,$true)){
        foreach($receipt in @($false,$true)){
            foreach($state in @('VerifiedAlive','ParentExited','Unknown')){
                $r=& $mod {param($s,$ready,$b,$c,$r) Get-CafeHomeNativeParentFenceReview $s $ready $b $c $r} $state $ready $busy $claim $receipt
                $admit=$ready -and $state -ceq 'VerifiedAlive' -and -not ($busy -or $claim -or $receipt)
                if($r.AdmitNewWork -ne $admit -or
                   $r.AdvertiseReady -ne $admit -or
                   $r.PreserveExistingWork -ne ($busy -or $claim -or $receipt) -or
                   $r.RequestGracefulOrdinaryExit -ne ($state -ceq 'ParentExited' -and -not ($busy -or $claim -or $receipt))){
                    throw 'Parent lifetime fence matrix mismatch.'
                }
            }
        }
    }
}
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeParentLifetimeFixture-'+[guid]::NewGuid().ToString('N'))
$entryDir=Join-Path $root 'entry';$null=[IO.Directory]::CreateDirectory($entryDir)
$src=Join-Path $root 'inert.cs';$exe=Join-Path $entryDir 'CafeManagedUpdateHost.exe'
$marker=Join-Path $entryDir 'child.txt';$allow=Join-Path $entryDir 'exit-parent';$p=$null;$w=$null
try{
    @"
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
class Inert {
    static int Main() {
        var ps=Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var si=new ProcessStartInfo(ps,"-NoProfile -NonInteractive -Command \"Start-Sleep -Seconds 45\"");
        si.UseShellExecute=false;si.CreateNoWindow=true;
        using(var child=Process.Start(si)) {
            File.WriteAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"child.txt"),child.Id.ToString());
            var clock=Stopwatch.StartNew();
            while(clock.ElapsedMilliseconds<20000 && !File.Exists(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"exit-parent"))) Thread.Sleep(50);
            // Normal parent exit while the inert worker is still sleeping.
            return 0;
        }
    }
}
"@ | Set-Content -LiteralPath $src -Encoding UTF8
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:winexe /platform:x64 ('/out:'+$exe) $src
    if($LASTEXITCODE){throw 'Inert parent compilation failed.'}
    $si=[Diagnostics.ProcessStartInfo]::new($exe);$si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $p=[Diagnostics.Process]::Start($si);$null=$p.Handle
    $deadline=[DateTime]::UtcNow.AddSeconds(8)
    do{if([IO.File]::Exists($marker)){break};Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $deadline)
    if(-not [IO.File]::Exists($marker)){throw 'Inert marker missing.'}
    $child=[int][IO.File]::ReadAllText($marker);$digest=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $bad=& $mod {param($r,$d,$c) Open-CafeHomeNativeParentLifetimeReview $r $d $c} $root ('a'*64) $child
    if($bad){$bad.Dispose();throw 'Wrong parent hash accepted.'}
    $w=& $mod {param($r,$d,$c) Open-CafeHomeNativeParentLifetimeReview $r $d $c} $root $digest $child
    if(-not $w -or $w.ParentId -ne $p.Id -or $w.WorkerId -ne $child){throw 'Exact native parent or child refused.'}
    if((& $mod {param($x) Get-CafeHomeNativeParentLifetimeReview $x} $w) -cne 'VerifiedAlive'){throw 'Verified parent missing.'}
    [IO.File]::WriteAllText($allow,'normal exit')
    if(-not $p.WaitForExit(5000) -or $p.ExitCode -ne 0 -or $w.Worker.HasExited){throw 'Expected natural parent exit with live inert child.'}
    if((& $mod {param($x) Get-CafeHomeNativeParentLifetimeReview $x} $w) -cne 'ParentExited'){throw 'Detached parent loss not detected.'}
    if((& $mod {param($x) Get-CafeHomeNativeParentLifetimeReview $x} $w) -cne 'ParentExited'){throw 'Loss not latched.'}
    $bad=& $mod {param($r,$d,$c) Open-CafeHomeNativeParentLifetimeReview $r $d $c} $root $digest $child
    if($bad){$bad.Dispose();throw 'Detached worker incorrectly reconstructed.'}
    if(-not $w.Worker.WaitForExit(50000)){throw 'Inert worker did not exit naturally.'}
    'PASS: genuine exact held native parent, ordinary parent exit with live inert child, terminal loss, closed fence matrix.'
}finally{
    if($p -and -not $p.HasExited){
        try{[IO.File]::WriteAllText($allow,'normal exit');[void]$p.WaitForExit(25000)}catch{}
    }
    if($w){try{if(-not $w.Worker.HasExited){[void]$w.Worker.WaitForExit(50000)}}finally{$w.Dispose()}}
    if($p){$p.Dispose()}
    # Only the exact fixture-owned files, no recursive deletion.
    foreach($f in @($marker,$allow,$exe,$src)){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
    [IO.Directory]::Delete($entryDir,$false);[IO.Directory]::Delete($root,$false)
}
