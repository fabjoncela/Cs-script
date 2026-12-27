#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# A separate inert executable/PowerShell child in scratch. No installed Cafe,
# scheduled task, network request, actual agent, or forced termination.
$repo=Join-Path $PSScriptRoot '../../..'
$agent=Join-Path $repo 'home-remote/HomeRemote.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Home runtime source did not parse.'}
$defs=foreach($name in @('Test-HomeManagedSafeItem','Open-HomeNativeParentExitObservation','Test-HomeObservedParentExit')){
    $fn=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw 'Missing exact negative observer function.'}
    $fn.Extent.Text
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeNegativeParentRuntimeReview-'+[guid]::NewGuid().ToString('N'))
$entryDir=Join-Path $root 'entry';$null=[IO.Directory]::CreateDirectory($entryDir)
$exe=Join-Path $entryDir 'CafeManagedUpdateHost.exe';$source=Join-Path $root 'inert.cs';$probe=Join-Path $root 'probe.ps1'
$marker=Join-Path $root 'child-id.txt';$observed=Join-Path $root 'observed.txt';$result=Join-Path $root 'result.txt'
$parent=$null;$child=$null
try{
    @"
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
class Inert {
    static int Main() {
        string root=Directory.GetParent(AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar)).FullName;
        string script=Path.Combine(root,"probe.ps1");
        string ps=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        var si=new ProcessStartInfo(ps,"-NoProfile -NonInteractive -File \""+script+"\"");
        si.UseShellExecute=false;si.CreateNoWindow=true;
        using(var child=Process.Start(si)) {
            File.WriteAllText(Path.Combine(root,"child-id.txt"),child.Id.ToString());
            var clock=Stopwatch.StartNew();
            while(clock.ElapsedMilliseconds<20000 && !File.Exists(Path.Combine(root,"observed.txt"))) Thread.Sleep(50);
            return File.Exists(Path.Combine(root,"observed.txt"))?0:77;
        }
    }
}
"@ | Set-Content -LiteralPath $source -Encoding UTF8
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:winexe /platform:x64 ('/out:'+$exe) $source
    if($LASTEXITCODE){throw 'Inert parent compilation failed.'}
    $digest=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $prelude=@'
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Disposable fixture-only admission. Never use a fake verified boot in a real runtime.
function Test-HomeGitHubAgentDispatch {return $true}
'@
    $tail=@'
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$managed=@{GitHubStartupOnly=$true;Root=$PSScriptRoot;GitHubBoot=@{Record=@{owner=$owner;controller='FIXTURE_DIGEST'}}}
$managed.ParentExitObservation=$null
if(Test-HomeObservedParentExit $managed){throw 'Missing evidence produced a negative observation.'}
$watch=Open-HomeNativeParentExitObservation $managed
if(-not $watch){throw 'Exact inert native parent was not observed.'}
try{
    $managed.ParentExitObservation=$watch
    if(Test-HomeObservedParentExit $managed){throw 'Live inert parent incorrectly reported exit.'}
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'observed.txt'),'observed')
    $until=[DateTime]::UtcNow.AddSeconds(10)
    do{
        if(Test-HomeObservedParentExit $managed){break}
        Start-Sleep -Milliseconds 100
    }while([DateTime]::UtcNow -lt $until)
    if(-not (Test-HomeObservedParentExit $managed)){throw 'Inert native parent exit not observed.'}
    if(-not (Test-HomeObservedParentExit $managed)){throw 'Exact negative observation did not latch.'}
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'result.txt'),'ParentExitObserved')
}finally{$watch.Process.Dispose()}
'@
    # Only exact fixture image bytes; no production trust or credentials.
    $tail=$tail.Replace('FIXTURE_DIGEST',$digest)
    [IO.File]::WriteAllText($probe,($prelude+[Environment]::NewLine+($defs -join [Environment]::NewLine)+[Environment]::NewLine+$tail),[Text.UTF8Encoding]::new($false))
    $si=[Diagnostics.ProcessStartInfo]::new($exe);$si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $parent=[Diagnostics.Process]::Start($si);$null=$parent.Handle
    $until=[DateTime]::UtcNow.AddSeconds(10)
    do{if([IO.File]::Exists($marker)){break};Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $until)
    if(-not [IO.File]::Exists($marker)){throw 'Fixture child identity missing.'}
    $child=[Diagnostics.Process]::GetProcessById([int][IO.File]::ReadAllText($marker));$null=$child.Handle
    if(-not $parent.WaitForExit(25000) -or $parent.ExitCode -ne 0){throw 'Inert parent did not exit naturally after observation.'}
    if(-not $child.WaitForExit(15000) -or $child.ExitCode -ne 0 -or -not [IO.File]::Exists($result) -or [IO.File]::ReadAllText($result) -cne 'ParentExitObserved'){
        throw 'Exact runtime negative parent observation failed.'
    }
    'PASS: exact runtime observer, inert parent natural exit, held handle terminal negative observation; no positive authority.'
}finally{
    if($parent){try{if(-not $parent.HasExited){[void]$parent.WaitForExit(25000)}}finally{$parent.Dispose()}}
    if($child){try{if(-not $child.HasExited){[void]$child.WaitForExit(15000)}}finally{$child.Dispose()}}
    foreach($file in @($marker,$observed,$result,$probe,$exe,$source)){if([IO.File]::Exists($file)){[IO.File]::Delete($file)}}
    [IO.Directory]::Delete($entryDir,$false);[IO.Directory]::Delete($root,$false)
}
