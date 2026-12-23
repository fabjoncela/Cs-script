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
try{
    $result=& $pack -Version '2026.12.23.2' -OutputDirectory $out
    if($result.Status -cne 'NeedsGitHubStarterAttestation' -or $result.Directory -ine $out -or
       @([IO.Directory]::EnumerateFileSystemEntries($out)).Count -ne 2){throw 'Unexpected compiled package inventory.'}
    $m=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
    $bundle=& $m {param($a,$b) Read-CafeGitHubStarterCandidateInventory $a $b '2026.12.23.2'} ([IO.File]::ReadAllBytes($man)) ([IO.File]::ReadAllBytes($zip))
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
    'PASS production Starter package and exact native entry guard; wrong path, unknown opcode and unauthenticated preparation refused'
}finally{
    foreach($p in @($man,$zip,$exe)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    if([IO.Directory]::Exists($out)){[IO.Directory]::Delete($out)}
    [IO.Directory]::Delete($root)
}
