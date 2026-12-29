#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'CafeHomeNativeProofObserver.cs') -ErrorAction Stop
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('cafe-home-native-proof-fixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
try{
    $exe=Join-Path $scratch 'native fixture.exe'
    Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @"
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
public class NativeProofFixture {
 public static int Main(string[] a) {
  if(a.Length==0)return 98;
  switch(a[0]) {
   case "stderr": Console.Out.Write("hello"); Console.Error.Write("private"); return 0;
   case "nonzero": Console.Out.Write("hello"); Console.Error.Write("private"); return 17;
   case "empty": return 0;
   case "pipes": Console.Out.Write(new string('x',160000)); Console.Error.Write(new string('y',160000)); return 0;
   case "limit": Console.Out.Write(new string('z',500000)); Thread.Sleep(4000); return 0;
   case "slow": File.WriteAllText(a[1],Process.GetCurrentProcess().Id.ToString()); Thread.Sleep(12000); return 0;
   case "overlap":
    File.WriteAllText(a[1],"started");
    for(int i=0;i<200&&!File.Exists(a[2]);i++) Thread.Sleep(10);
    if(!File.Exists(a[2])) return 93;
    Console.Out.Write("overlap");return 0;
   case "quote":
    if(a.Length!=3 || a[1]!="C:\\fixture space\\ending\\" || a[2]!="quote\"and\\") return 92;
    Console.Out.Write("argv");return 0;
   default: return 99;
  }
 }
}
"@
    function Pair([string[]]$A,[string[]]$B,[bool]$Serial,[int]$Timeout=5000,[int]$Limit=4194304){
        $argsMatrix=New-Object 'string[][]' 2
        $argsMatrix[0]=$A;$argsMatrix[1]=$B
        [CafeHomeNativeProofObserver]::Observe($exe,$argsMatrix,$Serial,$Timeout,$Limit)
    }
    $r=Pair @('stderr') @('nonzero') $false
    if($r.Count -ne 2 -or $r[0].Status -cne 'SuccessWithStderr' -or $r[0].ExitCode -ne 0 -or $r[0].StdoutBytes -ne 5 -or $r[0].StderrBytes -ne 7 -or $r[1].Status -cne 'NativeExitNonzero' -or $r[1].ExitCode -ne 17 -or $r[1].StdoutBytes -ne 5 -or $r[1].StderrBytes -ne 7){throw 'Native exit/stderr classification failed.'}
    $r=Pair @('pipes') @('empty') $true
    if($r[0].Status -cne 'SuccessWithStderr' -or $r[0].StdoutBytes -ne 160000 -or $r[0].StderrBytes -ne 160000 -or $r[1].Status -cne 'OutputEmpty'){throw 'Concurrent pipe drain / empty output failed.'}
    $left=Join-Path $scratch 'left';$right=Join-Path $scratch 'right'
    $r=Pair @('overlap',$left,$right) @('overlap',$right,$left) $false
    if(@($r | Where-Object Status -cne 'Success').Count){throw 'Independent native processes did not overlap.'}
    $r=Pair @('quote','C:\fixture space\ending\','quote"and\') @('limit') $false 5000 8192
    if($r[0].Status -cne 'Success' -or $r[0].StdoutBytes -ne 4 -or $r[1].Status -cne 'OutputLimit'){throw 'Exact argv or output bound failed.'}
    $marker=Join-Path $scratch 'child-pid'
    $r=Pair @('slow',$marker) @('stderr') $false 1200
    if($r[0].Status -cne 'DeadlineObserved' -or $null -ne $r[0].ExitCode -or $r[1].Status -cne 'SuccessWithStderr' -or -not (Test-Path -LiteralPath $marker)){throw 'Deadline/sibling drain failed.'}
    $child=[int](Get-Content -LiteralPath $marker -Raw)
    if(Get-Process -Id $child -ErrorAction SilentlyContinue){throw 'Timed-out fake child not cleaned up.'}
    $wf=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../.github/workflows/cafe-home-promotion-read-diagnostic.yml') -Raw
    if($wf -match '(?m)^[ ]+(?:environment:|contents: write|actions: write|attestations: write)' -or $wf -match 'secrets\.|upload-artifact' -or $wf -notmatch 'diagnose-home-native-exit-52541972762-read-only'){throw 'Hosted diagnostic boundary changed.'}
    'PASS: native direct parallel proof observer exit0 stderr, nonzero, dual pipe pressure, empty output, argv quoting, overlap, output-limit and timeout child cleanup; no raw output.'
}finally{
    $resolved=(Resolve-Path -LiteralPath $scratch).Path
    if($resolved -ceq $scratch -and -not ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint) -and [IO.Path]::GetDirectoryName($resolved) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and (Split-Path $resolved -Leaf) -match '^cafe-home-native-proof-fixture-[a-f0-9]{32}$'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
