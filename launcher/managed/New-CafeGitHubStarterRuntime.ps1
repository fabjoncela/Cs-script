#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$null=& $core {param($v) Get-CafeManagedVersion $v} $Version
$native=Join-Path $PSScriptRoot '../../home-remote/managed/starter-native/Build-CafeManagedStarterReceiver.ps1'
if(-not [IO.File]::Exists($native)){throw 'The independently enrolled native Starter receiver is not available to package.'}
$out=[IO.Path]::GetFullPath($OutputDirectory)
if([IO.File]::Exists($out) -or [IO.Directory]::Exists($out)){throw 'Expected a new Starter output directory.'}
$parent=[IO.Path]::GetDirectoryName($out)
& $core {param($p) Assert-CafeManagedPath $p -Directory} $parent
$scratch=Join-Path $parent ('.starter-package-'+[guid]::NewGuid().ToString('N'))
$payload=Join-Path $scratch 'receiver'
$stage=Join-Path $scratch 'package'
$null=[IO.Directory]::CreateDirectory($scratch)
$null=[IO.Directory]::CreateDirectory($stage)
$exe=Join-Path $payload 'CafeHomeStartBroker.exe'
$manifest=Join-Path $stage 'cafe-starter-runtime.manifest.json'
$zip=Join-Path $stage 'cafe-starter-runtime.zip'
try{
    $build=& $native -Version $Version -OutputDirectory $payload -ReleaseCandidate
    if(-not $build -or $build.Status -cne 'VerifiedHomeStarterHostV1Candidate' -or $build.Version -cne $Version -or
       $build.Executable -ine $exe -or @([IO.Directory]::EnumerateFileSystemEntries($payload)).Count -ne 1){
        throw 'Unexpected production Starter receiver inventory.'
    }
    $bytes=& $core {param($p) ,(Read-CafeManagedBytes $p 12MB)} $exe
    Add-Type -AssemblyName System.IO.Compression
    $handle=[IO.FileStream]::new($zip,'CreateNew','ReadWrite','None')
    try{
        $archive=[IO.Compression.ZipArchive]::new($handle,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            $entry=$archive.CreateEntry('CafeHomeStartBroker.exe',[IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime=[DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $stream=$entry.Open()
            try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
        }finally{$archive.Dispose()}
        $handle.Flush($true)
    }finally{$handle.Dispose()}
    $z=& $core {param($p) ,(Read-CafeManagedBytes $p 16MB)} $zip
    $hash=& $core {param($a,$b) @{Bundle=(Get-CafeManagedSHA $a);Exe=(Get-CafeManagedSHA $b)}} $z $bytes
    $body=[ordered]@{schema=1;family='HomeStarter';controllerProtocol='VerifiedHomeStarterHostV1';version=$Version;
        packageSha256=$hash.Bundle;packageBytes=$z.Length;files=@([ordered]@{name='CafeHomeStartBroker.exe';sha256=$hash.Exe;bytes=$bytes.Length})}
    $m=[Text.UTF8Encoding]::new($false,$true).GetBytes((ConvertTo-Json -InputObject $body -Depth 4 -Compress))
    $runtime=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
    $null=& $runtime {param($m,$z,$v) Read-CafeGitHubStarterCandidateInventory $m $z $v} $m $z $Version
    $file=[IO.FileStream]::new($manifest,'CreateNew','Write','None')
    try{$file.Write($m,0,$m.Length);$file.Flush($true)}finally{$file.Dispose()}
    [IO.Directory]::Move($stage,$out)
    [pscustomobject]@{Status='NeedsGitHubStarterAttestation';Version=$Version;Directory=$out}
}finally{
    foreach($item in @($exe,$manifest,$zip)){if([IO.File]::Exists($item)){[IO.File]::Delete($item)}}
    foreach($dir in @($payload,$stage,$scratch)){if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete($dir)}}
}
