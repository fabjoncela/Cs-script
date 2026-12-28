param([Parameter(Mandatory)][string]$GeneratedAdapter)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$t=$null;$e=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($GeneratedAdapter,[ref]$t,[ref]$e)
if($e.Count){throw 'Generated adapter parse failed.'}
$fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Open-StatusOnlyActivityFence'})
if($fn.Count -ne 1){throw 'Exact new activity fence helper missing.'}
. ([scriptblock]::Create($fn[0].Extent.Text))
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Threading;
public static class StatusOnlyFenceFixtureRelease {
    public static void After(FileStream held, int delay){
        ThreadPool.QueueUserWorkItem(delegate(object unused){Thread.Sleep(delay); held.Dispose();});
    }
}
"@
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeStatusOnlyActivityFixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$path=Join-Path $root 'activity.lock'
$held=$null;$result=$null
try{
 [IO.File]::WriteAllText($path,'fixture')
 $held=[IO.FileStream]::new($path,'Open','ReadWrite','None')
 [StatusOnlyFenceFixtureRelease]::After($held,350)
 $clock=[Diagnostics.Stopwatch]::StartNew()
 $result=Open-StatusOnlyActivityFence $path {$true}
 if($result -isnot [IO.FileStream] -or $clock.ElapsedMilliseconds -lt 200 -or $clock.ElapsedMilliseconds -gt 3000){throw 'Actual sharing wait failed.'}
 $result.Dispose();$result=$null;$held=$null
 $held=[IO.FileStream]::new($path,'Open','ReadWrite','None')
 $clock=[Diagnostics.Stopwatch]::StartNew();$refused=$false
 try{$result=Open-StatusOnlyActivityFence $path {$true}}catch{$refused=$_.Exception.Message -match 'remained busy'}
 if(-not $refused -or $clock.ElapsedMilliseconds -lt 2350 -or $clock.ElapsedMilliseconds -gt 3300){throw 'Actual bounded sharing timeout differed.'}
 $held.Dispose();$held=$null
 $refused=$false
 try{$result=Open-StatusOnlyActivityFence $path {$false}}catch{$refused=$true}
 if(-not $refused){throw 'Unsafe desktop admitted.'}
 $miss=Join-Path $root 'absent.lock';$clock=[Diagnostics.Stopwatch]::StartNew();$refused=$false
 try{$result=Open-StatusOnlyActivityFence $miss {$true}}catch{$refused=$true}
 if(-not $refused -or [IO.File]::Exists($miss) -or $clock.ElapsedMilliseconds -gt 500){throw 'Missing lock retried or created.'}
 'PASS: generated status-only activity fence real release/timeout/refusal (disposable only).'
}finally{
 if($result){$result.Dispose()}
 if($held){$held.Dispose()}
 if([IO.File]::Exists($path)){[IO.File]::Delete($path)}
 [IO.Directory]::Delete($root,$false)
}
