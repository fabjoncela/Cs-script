#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$pack=(Join-Path $repo 'launcher/managed/New-CafeGitHubStarterRuntime.ps1')
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeStarterNativePack-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$out=Join-Path $root 'Package'
$exe=Join-Path $root 'CafeHomeStartBroker.exe'
$man=Join-Path $out 'cafe-starter-runtime.manifest.json'
$zip=Join-Path $out 'cafe-starter-runtime.zip'
$offlineRoot=Join-Path $root 'HomeStarter'
$slots=Join-Path $offlineRoot 'slots'
$offline=Join-Path $slots '2026.12.23.2'
$offlineNames=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','starter-accepted.v1')
try{
    $result=& $pack -Version '2026.12.23.2' -OutputDirectory $out
    if($result.Status -cne 'NeedsGitHubStarterAttestation' -or $result.Directory -ine $out -or
       @([IO.Directory]::EnumerateFileSystemEntries($out)).Count -ne 2){throw 'Unexpected compiled package inventory.'}
    $m=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
    $bundle=& $m {param($a,$b) Read-CafeGitHubStarterCandidateInventory $a $b '2026.12.23.2'} ([IO.File]::ReadAllBytes($man)) ([IO.File]::ReadAllBytes($zip))
    $null=[IO.Directory]::CreateDirectory($offline)
    $boot=@{owner='S-1-5-21-1-2-3-1020';controller=('a'*64)}
    $fixtureOffline=@{Family='Starter';Version='2026.12.23.2';SourceSha=('b'*40);
        ManifestBytes=[IO.File]::ReadAllBytes($man);PackageBytes=[IO.File]::ReadAllBytes($zip);ProofBytes=[byte[]](5,7,9)}
    [IO.File]::WriteAllBytes((Join-Path $offline $offlineNames[0]),$fixtureOffline.ManifestBytes)
    [IO.File]::WriteAllBytes((Join-Path $offline $offlineNames[1]),$fixtureOffline.PackageBytes)
    [IO.File]::WriteAllBytes((Join-Path $offline $offlineNames[2]),$fixtureOffline.ProofBytes)
    & $m {
        param($s,$r,$b,$f)
        function script:Resolve-CafeImmutableGitHubRuntime {throw 'Network discovery called during retained offline boot.'}
        Write-CafeStarterAcceptedCoordinates $s $r $b $f
        if(-not (Open-CafePreviouslyAcceptedStarterInputs $r $f.Version $f.SourceSha $s $b)){throw 'Retained proof could not boot offline.'}
        if(Open-CafePreviouslyAcceptedStarterInputs $r $f.Version ('f'*40) $s $b){throw 'Offline proof accepted the wrong approved source.'}
        [IO.File]::WriteAllBytes((Join-Path $s 'runtime-proof.jsonl'),[byte[]](4,3,2))
        if(Open-CafePreviouslyAcceptedStarterInputs $r $f.Version $f.SourceSha $s $b){throw 'Modified retained proof was accepted offline.'}
    } $offline $offlineRoot $boot $fixtureOffline
    [IO.File]::WriteAllBytes($exe,$bundle['CafeHomeStartBroker.exe'])
    foreach($case in @(@{Arg='--unknown';Exit=64},@{Arg='--prepare-check';Exit=65},@{Arg='--trial-check';Exit=65},@{Arg='--listen';Exit=65})){
        $s=[Diagnostics.ProcessStartInfo]::new()
        $s.FileName=$exe;$s.Arguments=$case.Arg;$s.UseShellExecute=$false;$s.CreateNoWindow=$true
        $child=[Diagnostics.Process]::Start($s)
        try{
            if(-not $child.WaitForExit(5000)){$child.Kill();throw 'Unsafe packaged entry did not finish.'}
            if($child.ExitCode -ne $case.Exit){throw ('Packaged entry accepted '+$case.Arg+' outside the enrolled path. Exit '+$child.ExitCode)}
        }finally{$child.Dispose()}
    }
    $tokens=$null;$errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Invoke-CafeManagedStarterReceiver.ps1'),[ref]$tokens,[ref]$errors)
    if($errors){throw ($errors -join '; ')}
    $signin=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    $exit=& $signin {Get-Command Test-CafeStarterCreatedProcessExited}
    $absent=& $signin {Get-Command Test-CafeStarterLaunchDefinitelyAbsent}
    if(-not (& $absent @{SpawnInitiated=$false;DefinitePreflightFailure=$true} $null $exe ('c'*64))){
        throw 'Definite failure before CreateProcess did not allow retained recovery.'
    }
    if(& $absent @{SpawnInitiated=$true;DefinitePreflightFailure=$false} $null $exe ('c'*64)){
        throw 'Uncertain launch without an exact witness allowed rollback.'
    }
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $slow=[Diagnostics.ProcessStartInfo]::new($ps,'-NoProfile -NonInteractive -Command "Start-Sleep -Milliseconds 800"')
    $slow.UseShellExecute=$false;$slow.CreateNoWindow=$true
    $child=[Diagnostics.Process]::Start($slow)
    try{
        $null=$child.Handle
        $witness=@{Path=$exe;ExeSha=('c'*64);Process=$child;ProcessId=$child.Id}
        if(& $exit $witness $exe ('c'*64)){throw 'Slow native startup was mistaken for process exit.'}
        if(-not $child.WaitForExit(5000) -or -not (& $exit $witness $exe ('c'*64))){throw 'Exact created process exit was not verified.'}
        if(& $exit $witness $exe ('d'*64)){throw 'Another release could claim an exit witness.'}
    }finally{$child.Dispose()}
    'PASS native Starter package and exact entry guards, offline retained proof/tamper binding, and slow-start vs exact exit'
}finally{
    foreach($p in @($man,$zip,$exe)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    if([IO.Directory]::Exists($out)){[IO.Directory]::Delete($out)}
    foreach($name in $offlineNames){$item=Join-Path $offline $name;if([IO.File]::Exists($item)){[IO.File]::Delete($item)}}
    foreach($dir in @($offline,$slots,$offlineRoot)){if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete($dir)}}
    [IO.Directory]::Delete($root)
}
