#Requires -Version 5.1
# Native source-only inert projection, never an owner/genesis/installation fixture.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$path=Join-Path $PSScriptRoot 'CafeCenterIndependentActiveSelectionReview.psm1'
$tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Independent selection reader parse failed.'}
$m=Import-Module $path -PassThru -DisableNameChecking
if($m.ExportedFunctions.Count){throw 'Independent selection reader exported authority.'}
$now=[DateTime]::UtcNow.Ticks
$controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
$agent='5a32403eaaf3e6742221d7971f4412e7c1d8822bdc66bf45ef3620db11f96835'
$launcher='f36acb2c99f9100b6028092d9f52c6f9290ff11a4da0983432ebb3e417382fdd'
$negative='{"schema":1,"status":"HomeStatusUnavailable"}'
function Observe($old,$start,$observed,$scope=$true,$selected='ActiveSelectionVerifiedReviewOnly'){
    & $m {param($a,$b,$c,$d,$e,$f,$g,$h,$i,$j,$k) Get-IndependentInstalledSelectionReceipt $a $b $c $d $e $f $g $h $i $j $k} $selected $old $controller '2026.12.26.6' '2026.12.27.4' $agent $launcher $scope $start $observed $now
}
function Project($wire,$time){& $m {param($a,$b) Get-IndependentInstalledSelectionDisplayReview $a '2026.12.27.4' '2026.12.26.6' $b} $wire $time}
try{
    $closed=Observe $negative ($now-20) $now
    $p=Project $closed $now
    if($p.InstalledProofState -cne 'ActiveSelectionReceiptShapeReviewOnly' -or $p.InstalledCafe -cne '2026.12.27.4' -or $p.InstalledController -cne '2026.12.26.6' -or $p.NativeControllerStatus -cne 'Unknown' -or $p.AgentHealth -cne 'Unknown' -or $p.LiveLease -cne 'Unknown' -or $p.Starter -cne 'Unknown' -or $p.ControlsEnabled -or $p.OperationAuthority -cne 'None'){throw 'Installed receipt conflated independent proof with readiness.'}
    foreach($bad in @('HomeRecoveryRequired','HomeRouteChanged','HomeStateChanged','Unknown','ready')){
        if((Observe ('{"schema":1,"status":"'+$bad+'"}') ($now-20) $now) -cne 'InstalledSelectionUnavailable'){throw 'Explicit recovery/changed/malformed receipt accepted.'}
    }
    $positive='{"schema":1,"status":"HomeRuntimeVerified","version":"2026.12.27.4","agentDigest":"'+$agent+'","launcherDigest":"'+$launcher+'","controllerDigest":"'+$controller+'"}'
    if((Project (Observe $positive ($now-20) $now) $now).NativeControllerStatus -cne 'HomeRuntimeVerified'){throw 'Matching native observation lost.'}
    foreach($bad in @($positive.Replace('2026.12.27.4','2026.12.27.1'),$positive.Replace($agent,('e'*64)),$positive.Replace($controller,('f'*64)))){
        if((Observe $bad ($now-20) $now) -cne 'InstalledSelectionUnavailable'){throw 'Contradictory native positive accepted.'}
    }
    if((Observe $negative ($now-[timespan]::FromSeconds(16).Ticks) $now) -cne 'InstalledSelectionUnavailable' -or (Observe $negative ($now+1) $now) -cne 'InstalledSelectionUnavailable' -or (Observe $negative ($now-20) $now $false) -cne 'InstalledSelectionUnavailable' -or (Observe $negative ($now-20) $now $true 'ActiveSelectionUnavailable') -cne 'InstalledSelectionUnavailable'){throw 'Stale, changed scope or missing independent selection accepted.'}
    foreach($bad in @($closed.Replace('"schema":1','"schema":1,"ready":true'),$closed.Replace('2026.12.27.4','2026.12.27.1'),$closed.Replace('"nativeStatus":"Unknown"','"nativeStatus":"Ready"'))){
        if((Project $bad $now).InstalledProofState -cne 'Unknown'){throw 'Incorrect closed UI shape accepted.'}
    }
    if((Project $closed ($now+[timespan]::FromSeconds(16).Ticks)).InstalledProofState -cne 'Unknown'){throw 'Expired UI receipt accepted.'}
    # Real same-account native share accounting on disposable ancestors.
    # An AccessDenied-only result is inconclusive, not proof of sharing.
    $null=Add-Type -Path (Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs')
    $null=Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class InstalledSelectionFenceFixtureNative {
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr sec,uint disposition,uint flags,IntPtr template);
    public static SafeFileHandle Open(string path,uint access,bool directory,out int error){
        var h=CreateFile(path,access,7,IntPtr.Zero,3,directory?0x02200000u:0x00200000u,IntPtr.Zero);
        error=h.IsInvalid?Marshal.GetLastWin32Error():0;
        return h;
    }
}
'@
    $scratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeSelectionFenceInert-'+[guid]::NewGuid().ToString('N'))
    $ancestor=Join-Path $scratch 'parent';$modules=Join-Path $ancestor 'modules';$leaf=Join-Path $modules 'CafeInert.psm1'
    $moved=Join-Path $scratch 'renamed';$created=Join-Path $modules 'created';$child=Join-Path $created 'child.txt';$held=$null;$existing=$null;$file=$null;$probe=$null
    try{
        $null=[IO.Directory]::CreateDirectory($modules)
        [IO.File]::WriteAllText($leaf,'# inert')
        $reason=0
        $existing=[InstalledSelectionFenceFixtureNative]::Open($ancestor,0x40000000,$true,[ref]$reason)
        if($existing.IsInvalid -or $reason -ne 0){throw 'Inert preexisting writer unavailable; sharing characterization inconclusive.'}
        $refused=$false
        try{$held=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($modules)}catch{$refused=$true}
        if($held -or -not $refused){throw 'Preexisting ancestor writer admitted.'}
        $existing.Dispose();$existing=$null
        $held=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($modules)
        # Real child creation under a held read-only parent must be viable
        # for the actual exact module extraction; no broad directory writes.
        $null=[IO.Directory]::CreateDirectory($created)
        $createdFile=[IO.FileStream]::new($child,'CreateNew','Write','None')
        try{$createdFile.WriteByte(65);$createdFile.Flush($true)}finally{$createdFile.Dispose()}
        if([IO.File]::ReadAllText($child) -cne 'A' -or -not $held.Matches()){throw 'Exact child materialization under path fence unavailable.'}
        $file=[IO.FileStream]::new($leaf,'Open','Read','Read')
        if(-not $held.Matches() -or -not $held.ExactFile($file,$leaf)){throw 'Exact native held fixture unavailable.'}
        foreach($target in @(@{Path=$ancestor;Dir=$true},@{Path=$modules;Dir=$true},@{Path=$leaf;Dir=$false})){
            foreach($access in @([uint32]0x40000000,[uint32]0x00010000)){
                $probe=[InstalledSelectionFenceFixtureNative]::Open($target.Path,$access,$target.Dir,[ref]$reason)
                if(-not $probe.IsInvalid -or $reason -ne 32){throw 'Same-account competing writer/delete sharing refusal not proven.'}
                $probe.Dispose();$probe=$null
            }
        }
        $renameRefused=$false
        try{[IO.Directory]::Move($ancestor,$moved)}catch [IO.IOException]{$renameRefused=$true}catch [UnauthorizedAccessException]{$renameRefused=$true}
        if(-not $renameRefused -or [IO.Directory]::Exists($moved) -or -not $held.Matches() -or -not $held.ExactFile($file,$leaf) -or [IO.File]::ReadAllText($leaf) -cne '# inert'){throw 'Ancestor replacement or exact poststate not refused.'}
        $file.Dispose();$file=$null;$held.Dispose();$held=$null
        # Prove the fixture is actually writable after releasing the guard.
        $existing=[InstalledSelectionFenceFixtureNative]::Open($ancestor,0x40000000,$true,[ref]$reason)
        if($existing.IsInvalid -or $reason -ne 0){throw 'Ancestor writer did not reopen after native release.'}
        $existing.Dispose();$existing=$null
        [IO.Directory]::Move($ancestor,$moved);[IO.Directory]::Move($moved,$ancestor)
        if([IO.File]::ReadAllText($leaf) -cne '# inert'){throw 'Released fixture bytes changed.'}
    }finally{
        foreach($h in @($probe,$existing,$file,$held)){if($h){$h.Dispose()}}
        if([IO.File]::Exists($child) -and [IO.File]::ReadAllText($child) -ceq 'A'){[IO.File]::Delete($child)}
        if([IO.Directory]::Exists($created) -and @([IO.Directory]::EnumerateFileSystemEntries($created)).Count -eq 0){[IO.Directory]::Delete($created,$false)}
        if([IO.File]::Exists($leaf) -and [IO.File]::ReadAllText($leaf) -ceq '# inert'){[IO.File]::Delete($leaf)}
        foreach($d in @($modules,$ancestor,$scratch)){if([IO.Directory]::Exists($d) -and @([IO.Directory]::EnumerateFileSystemEntries($d)).Count -eq 0){[IO.Directory]::Delete($d,$false)}}
    }
    'PASS: distinct installed-only projection; old native negative remains Unknown; no actual installed owner proof.'
}finally{Remove-Module $m}
