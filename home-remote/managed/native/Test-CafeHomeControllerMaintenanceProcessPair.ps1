#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeNativePairFixture-'+[guid]::NewGuid().ToString('N'))
$entryDir=Join-Path $root 'entry'
$null=[IO.Directory]::CreateDirectory($entryDir)
$cs=Join-Path $root 'inert.cs'
$entry=Join-Path $entryDir 'CafeManagedUpdateHost.exe'
$receipt=Join-Path $entryDir 'fixture-child.txt'
$proc=$null;$pair=$null
try{
    @"
using System;
using System.Diagnostics;
using System.IO;
class Inert {
    static int Main() {
        var ps=Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var si=new ProcessStartInfo(ps,"-NoProfile -NonInteractive -Command \"Start-Sleep -Seconds 8\"");
        si.UseShellExecute=false;si.CreateNoWindow=true;
        using(var child=Process.Start(si)) {
            string marker=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"fixture-child.txt");
            File.WriteAllText(marker,child.Id.ToString()+"|"+child.StartTime.ToUniversalTime().Ticks.ToString());
            return child.WaitForExit(12000)?0:77;
        }
    }
}
"@ | Set-Content -LiteralPath $cs -Encoding UTF8
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:winexe /platform:x64 ('/out:'+$entry) $cs
    if($LASTEXITCODE -ne 0){throw 'Inert parent compilation failed.'}
    $psi=[Diagnostics.ProcessStartInfo]::new($entry)
    $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $proc=[Diagnostics.Process]::Start($psi)
    $null=$proc.Handle
    $deadline=[DateTime]::UtcNow.AddSeconds(4)
    do{if([IO.File]::Exists($receipt)){break};Start-Sleep -Milliseconds 50}while([DateTime]::UtcNow -lt $deadline)
    $coordinates=[IO.File]::ReadAllText($receipt).Split('|')
    if($coordinates.Count -ne 2){throw 'Fixture child did not report identity.'}
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $hash=(Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant()
    $start=$proc.StartTime.ToUniversalTime().Ticks
    $session=$proc.SessionId
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceWitness.psm1') -Force -PassThru
    $pair=& $mod {param($r,$o,$s,$p,$t,$c,$ct,$h) Open-CafeControllerMaintenanceProcessPair $r $o $s $p $t $c $ct $h} $root $owner $session $proc.Id $start ([int]$coordinates[0]) ([long]$coordinates[1]) $hash
    if(-not $pair -or $pair.Original.Id -ne $proc.Id -or $pair.Worker.Id -ne [int]$coordinates[0]){throw 'Exact native parent/child identity refused.'}
    $bad=& $mod {param($r,$o,$s,$p,$t,$c,$ct,$h) Open-CafeControllerMaintenanceProcessPair $r $o $s $p ($t+1) $c $ct $h} $root $owner $session $proc.Id $start ([int]$coordinates[0]) ([long]$coordinates[1]) $hash
    if($bad){$bad.Dispose();throw 'Changed parent start accepted.'}
    $bad=& $mod {param($r,$o,$s,$p,$t,$c,$ct,$h) Open-CafeControllerMaintenanceProcessPair $r $o $s $p $t $c $ct $h} $root 'S-1-5-21-1-2-3-1001' $session $proc.Id $start ([int]$coordinates[0]) ([long]$coordinates[1]) $hash
    if($bad){$bad.Dispose();throw 'Wrong owner accepted.'}
    $blocked=$false
    try{$h=[IO.FileStream]::new($entry,'Open','Write','None');$h.Dispose()}catch [IO.IOException]{$blocked=$true}
    if(-not $blocked){throw 'Running current controller file not pinned.'}
    if(-not $pair.Worker.Process.WaitForExit(12000) -or -not $pair.Original.Process.WaitForExit(12000)){throw 'Inert process exit not observed.'}
    if(-not $pair.Worker.Process.HasExited -or -not $pair.Original.Process.HasExited){throw 'Exact original exit refused.'}
    'PASS: genuine Windows native parent/PowerShell child relationship, same owner/session, exact start times and held image; inert natural exit. No task.'
}finally{
    if($pair){$pair.Dispose()}
    if($proc){$null=$proc.WaitForExit(13000);$proc.Dispose()}
    foreach($f in @($receipt,$entry,$cs)){[IO.File]::Delete($f)}
    [IO.Directory]::Delete($entryDir,$false);[IO.Directory]::Delete($root,$false)
}
