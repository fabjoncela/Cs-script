#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeNativePairFixture-'+[guid]::NewGuid().ToString('N'))
$entryDir=Join-Path $root 'entry'
$null=[IO.Directory]::CreateDirectory($entryDir)
$cs=Join-Path $root 'inert.cs'
$entry=Join-Path $entryDir 'CafeManagedUpdateHost.exe'
$receipt=Join-Path $entryDir 'fixture-child.txt'
$proc=$null;$pair=$null;$helperProcess=$null
$helperDir=Join-Path $root 'controller-maintenance'
$helperPath=Join-Path $helperDir 'CafeHomeControllerMaintenanceHelper.exe'
$helperCs=Join-Path $root 'helper-inert.cs'
$null=[IO.Directory]::CreateDirectory($helperDir)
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
    # An independently created inert helper process at the fixture's own
    # canonical path proves actual process-handle and protected ready behavior.
    [IO.File]::WriteAllText($helperCs,'using System.Threading; class InertHelper { static void Main() { Thread.Sleep(6000); } }')
    & $csc /nologo /target:winexe /platform:x64 ('/out:'+$helperPath) $helperCs
    if($LASTEXITCODE){throw 'Inert helper compilation failed.'}
    $helperPsi=[Diagnostics.ProcessStartInfo]::new($helperPath)
    $helperPsi.UseShellExecute=$false;$helperPsi.CreateNoWindow=$true
    $helperProcess=[Diagnostics.Process]::Start($helperPsi)
    $null=$helperProcess.Handle
    $helperSha=(Get-FileHash -LiteralPath $helperPath).Hash.ToLowerInvariant()
    $plan=@{Status='LocalHandoffPlanOnly';Id=[guid]::NewGuid().ToString('N');Owner=$owner;Pair=('a'*64);CurrentSha=$hash;
        CandidateSha=('b'*64);SessionId=$session;Issued=[DateTime]::UtcNow.Ticks;
        Native=@{HelperSha=$helperSha;OriginalId=$pair.Original.Id;OriginalStarted=$pair.Original.Started;
            WorkerId=$pair.Worker.Id;WorkerStarted=$pair.Worker.Started}}
    $launch=@{Status='HelperLaunchRequestedNotAcknowledged';Id=$plan.Id;HelperSha=$helperSha;Process=$helperProcess}
    $core=Import-Module (Join-Path (Split-Path $PSScriptRoot) 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
    $commands=& $core {@{Read=(Get-Command Read-CafeManagedBytes -CommandType Function);Hash=(Get-Command Get-CafeManagedSHA -CommandType Function);Assert=(Get-Command Assert-CafeManagedPath -CommandType Function)}}
    $adapter=Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceNativeAdapter.psm1') -Force -PassThru
    $ready=& $adapter {
        param($r,$p,$launch,$pair,$helper,$sha,$commands)
        if(Test-CafeControllerHelperReady $r $p $launch ([DateTime]::UtcNow.Ticks) $commands){throw 'Missing ready ack accepted.'}
        if(-not(Publish-CafeControllerHelperReady $r $p $pair $helper $sha $commands)){throw 'Exact inert helper ready refused.'}
        if(Publish-CafeControllerHelperReady $r $p $pair $helper $sha $commands){throw 'Duplicate ready ack overwritten.'}
        if(-not(Test-CafeControllerHelperReady $r $p $launch ([DateTime]::UtcNow.Ticks) $commands)){throw 'Exact helper process ready refused.'}
        if(Test-CafeControllerHelperReady $r $p $launch ([DateTime]::UtcNow.AddMinutes(6).Ticks) $commands){throw 'Stale helper ready accepted.'}
        return $true
    } $root $plan $launch $pair $helperProcess $helperSha $commands
    if(-not $ready){throw 'Ready test did not complete.'}
    if(-not $pair.Worker.Process.WaitForExit(12000) -or -not $pair.Original.Process.WaitForExit(12000)){throw 'Inert process exit not observed.'}
    if(-not $pair.Worker.Process.HasExited -or -not $pair.Original.Process.HasExited){throw 'Exact original exit refused.'}
    if(-not $helperProcess.WaitForExit(12000)){throw 'Inert helper exit unconfirmed.'}
    if((& $adapter {param($r,$p,$l,$c) Test-CafeControllerHelperReady $r $p $l ([DateTime]::UtcNow.Ticks) $c} $root $plan $launch $commands)){throw 'Exited helper ready accepted.'}
    [IO.File]::Delete((Join-Path $root ('github-home-controller-helper-ready-'+$plan.Id+'.v1')))
    'PASS: genuine Windows native parent/PowerShell child relationship, exact held image, protected one-use helper ready bound to actual process lifetime; inert natural exit. No task.'
}finally{
    if($pair){$pair.Dispose()}
    if($proc){$null=$proc.WaitForExit(13000);$proc.Dispose()}
    if($helperProcess){$null=$helperProcess.WaitForExit(12000);$helperProcess.Dispose()}
    foreach($f in @($receipt,$entry,$cs,$helperPath,$helperCs)){[IO.File]::Delete($f)}
    [IO.Directory]::Delete($helperDir,$false)
    [IO.Directory]::Delete($entryDir,$false);[IO.Directory]::Delete($root,$false)
}
