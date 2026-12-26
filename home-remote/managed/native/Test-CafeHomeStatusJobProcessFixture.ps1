#Requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$FixtureExe,
    [ValidateSet('Supervisor','Tree','Branch','Leaf','HeldStatus')][string]$Mode='Supervisor',
    [ValidateSet('Normal','Killed','NestedNormal','NestedKilled')][string]$ExitMode='Normal',[switch]$NestedOnly,[switch]$HeldStatusOnly
)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
# Test-only descendant chain. The native installed controller cannot invoke
# this script/operation. It never reads real Home installation state.
if([IO.Path]::GetFileName($FixtureExe) -cne 'CafeManagedUpdateHost.Fixture.exe' -or -not [IO.File]::Exists($FixtureExe)){
    throw 'Exact inert native fixture required.'
}
function Start-Child([string]$Operation){
    $engine=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $policy=if($Operation -ceq 'HeldStatus'){''}else{' -ExecutionPolicy Bypass'}
    $argument='-NoProfile -NonInteractive'+$policy+' -File "'+$PSCommandPath+'" -FixtureExe "'+$FixtureExe+'" -Mode '+$Operation+' -ExitMode '+$ExitMode
    $info=[Diagnostics.ProcessStartInfo]::new($engine,$argument)
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    return [Diagnostics.Process]::Start($info)
}
function Read-Line($Process){
    $task=$Process.StandardOutput.ReadLineAsync()
    if(-not $task.Wait(8000)){throw 'Inert child did not report.'}
    if($null -eq $task.Result -or $task.Result.Length -gt 128){throw 'Inert child receipt invalid.'}
    return $task.Result
}
function Identity($Process){return ([string]$Process.Id+':'+[string]$Process.StartTime.ToUniversalTime().Ticks)}
function Exact-Child([string]$Value){
    if($Value -cnotmatch '\A([1-9][0-9]{0,9}):([1-9][0-9]{0,18})\z'){throw 'Invalid test-created process identity.'}
    $id=[int]$Matches[1];$time=[long]$Matches[2]
    $p=[Diagnostics.Process]::GetProcessById($id)
    if($p.ProcessName -ine 'powershell' -or $p.StartTime.ToUniversalTime().Ticks -ne $time){$p.Dispose();throw 'Test-created process identity changed.'}
    return $p
}
if($Mode -ceq 'HeldStatus'){
    # Isolate the same C# job/read method, exact held fixture resources,
    # owner-only ACL and environment without running the installed controller.
    $clock=[Diagnostics.Stopwatch]::StartNew();$hostAssembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($FixtureExe))
    $class=$hostAssembly.GetType('CafeLauncher.HomeController.HomeStatusProcessTree',$true)
    if(-not $class.GetMethod('TryEnter',[Reflection.BindingFlags]'NonPublic,Static').Invoke($null,@())){throw 'Held diagnostic job admission unavailable.'}
    $stage=$null;$resources=[Collections.Generic.List[IO.FileStream]]::new();$files=[Collections.Generic.List[string]]::new();$child=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $stage=Join-Path $local ('.cafe-home-controller-diagnostic-'+[guid]::NewGuid().ToString('N'))
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{$acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetAccessRuleProtection($true,$false);$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($owner.User,'FullControl','ContainerInherit,ObjectInherit','None','Allow'));$null=[IO.Directory]::CreateDirectory($stage,$acl)}finally{$owner.Dispose()}
        foreach($name in 'Invoke-CafeManagedHomeController.ps1','CafeHomeControllerFixture.psm1'){
            $file=Join-Path $stage $name;$stream=$hostAssembly.GetManifestResourceStream('CafeHomeController.'+$name)
            try{$memory=[IO.MemoryStream]::new();$stream.CopyTo($memory);$data=$memory.ToArray()}finally{$stream.Dispose();if($memory){$memory.Dispose()}}
            $write=[IO.FileStream]::new($file,'CreateNew','Write','None');$files.Add($file)
            try{$write.Write($data,0,$data.Length)}finally{$write.Dispose()}
            $resources.Add([IO.FileStream]::new($file,'Open','Read','Read'))
        }
        $system=[Environment]::SystemDirectory;$ps=Join-Path $system 'WindowsPowerShell\v1.0\powershell.exe'
        $info=[Diagnostics.ProcessStartInfo]::new($ps,('-NoLogo -NoProfile -NonInteractive -STA -File "'+(Join-Path $stage 'Invoke-CafeManagedHomeController.ps1')+'" -Operation HomeStatus'))
        $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true;$info.WorkingDirectory=$stage
        foreach($key in @($info.EnvironmentVariables.Keys)){if($key.StartsWith('CAFE_',[StringComparison]::OrdinalIgnoreCase)){$info.EnvironmentVariables.Remove($key)}}
        $info.EnvironmentVariables['LOCALAPPDATA']=$local;$info.EnvironmentVariables['PSModulePath']=Join-Path (Split-Path $ps -Parent) 'Modules';$info.EnvironmentVariables['PATH']=$system+';'+(Split-Path $ps -Parent)
        $child=[Diagnostics.Process]::Start($info)
        $reader=$hostAssembly.GetType('CafeLauncher.HomeController.Program',$true).GetMethod('ReadStatusChild',[Reflection.BindingFlags]'NonPublic,Static')
        if($reader.Invoke($null,@($child,$clock)) -ne 0){throw 'Held native diagnostic did not pass.'}
        [Console]::Out.WriteLine('HeldStatusDiagnosticReady');[Console]::Out.Flush()
    }finally{if($child){$child.Dispose()};foreach($h in $resources){$h.Dispose()};foreach($f in $files){[IO.File]::Delete($f)};if($stage){[IO.Directory]::Delete($stage,$false)}}
    exit 0
}
if($HeldStatusOnly){
    $probe=Start-Child 'HeldStatus'
    try{
        $receipt=Read-Line $probe;$ready=Read-Line $probe
        if(-not $probe.WaitForExit(12000) -or $probe.ExitCode -ne 0 -or $receipt -cne '{"schema":1,"status":"HomeStatusUnavailable"}' -or $ready -cne 'HeldStatusDiagnosticReady' -or $probe.StandardError.ReadToEnd()){throw 'Held status diagnostic failed.'}
    }finally{if(-not $probe.HasExited){$probe.Kill();$null=$probe.WaitForExit(1000)};$probe.Dispose()}
    'PASS: exact held owner-only inert status job diagnostic.';exit 0
}
if($Mode -ceq 'Leaf'){
    [Threading.Thread]::Sleep(30000)
    exit 0
}
if($Mode -ceq 'Branch'){
    if($ExitMode -cin @('NestedNormal','NestedKilled')){
        # The branch already inherits the outer job. Enter a second unnamed
        # contained job before creating its own test-only grandchild.
        $innerAssembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($FixtureExe))
        $inner=$innerAssembly.GetType('CafeLauncher.HomeController.HomeStatusProcessTree',$true).GetMethod('TryEnter',[Reflection.BindingFlags]'NonPublic,Static')
        if(-not $inner.Invoke($null,@())){throw 'Nested process-tree admission unavailable; no inner child started.'}
    }
    $leaf=Start-Child 'Leaf'
    try{
        [Console]::Out.WriteLine((Identity $leaf));[Console]::Out.Flush()
        [Threading.Thread]::Sleep(30000)
    }finally{$leaf.Dispose()}
    exit 0
}
if($Mode -ceq 'Tree'){
    $assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($FixtureExe))
    $enter=$assembly.GetType('CafeLauncher.HomeController.HomeStatusProcessTree',$true).GetMethod('TryEnter',[Reflection.BindingFlags]'NonPublic,Static')
    if(-not $enter.Invoke($null,@())){throw 'Native process-tree admission unavailable; no child started.'}
    $branch=Start-Child 'Branch'
    try{
        $leafIdentity=Read-Line $branch
        [Console]::Out.WriteLine((Identity $branch)+','+$leafIdentity);[Console]::Out.Flush()
        if($ExitMode -cin @('Normal','NestedNormal')){[Threading.Thread]::Sleep(3000)}else{[Threading.Thread]::Sleep(30000)}
    }finally{$branch.Dispose()}
    exit 0
}
foreach($case in $(if($NestedOnly){@('NestedNormal','NestedKilled')}else{@('Normal','Killed')})){
    $ExitMode=$case
    $root=$null;$branch=$null;$leaf=$null
    try{
        $root=Start-Child 'Tree'
        $parts=(Read-Line $root).Split(',')
        if($parts.Count -ne 2){throw 'Expected exact branch and grandchild test identities.'}
        $branch=Exact-Child $parts[0];$leaf=Exact-Child $parts[1]
        if($root.HasExited -or $branch.HasExited -or $leaf.HasExited){throw 'Inert process tree not alive before exit.'}
        if($case -cin @('Killed','NestedKilled')){$root.Kill()}
        if(-not $root.WaitForExit(5000)){throw 'Test root did not exit.'}
        if($case -cin @('Normal','NestedNormal') -and $root.ExitCode -ne 0){throw 'Normal wrapper exit code changed.'}
        if(-not $branch.WaitForExit(5000) -or -not $leaf.WaitForExit(5000)){throw 'Read-only job left a descendant running.'}
    }finally{
        # Only these exact test-created process objects, never a name-based
        # operation or an arbitrary caller-supplied production process.
        foreach($p in @($root,$branch,$leaf)){
            if($p){try{if(-not $p.HasExited){$p.Kill();$null=$p.WaitForExit(1000)}}catch{}finally{$p.Dispose()}}
        }
    }
}
if($NestedOnly){'PASS: inert nested native process tree exits on normal completion and exact wrapper termination.'}else{'PASS: inert native process tree exits on normal completion and exact wrapper termination; child and grandchild both confirmed gone.'}
