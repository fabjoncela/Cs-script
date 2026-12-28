#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][byte[]]$RunnerBytes,[Parameter(Mandatory)][byte[]]$LauncherBytes)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Exact reviewed C# source is provided by the caller after its Git blob check.
# Compile only a separate fixture Main; never execute the Runner's own entry
# point, launcher, installer, ticket protocol or any Windows action.
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeWebActionCoverage-'+[guid]::NewGuid().ToString('N'))
$root=[IO.Path]::GetFullPath($root)
if([IO.Directory]::Exists($root) -or [IO.File]::Exists($root)){throw 'Unexpected fixture path.'}
$null=[IO.Directory]::CreateDirectory($root)
$runner=Join-Path $root 'Runner.cs';$fixture=Join-Path $root 'Coverage.cs';$payload=Join-Path $root 'cafe.bat';$exe=Join-Path $root 'Coverage.exe'
try{
    [IO.File]::WriteAllBytes($runner,$RunnerBytes)
    [IO.File]::WriteAllBytes($payload,$LauncherBytes)
    [IO.File]::WriteAllText($fixture,@"
using System;
using System.IO;
internal static class Coverage {
    public static int Main(string[] args) {
        if(args.Length!=1)return 2;
        var bytes=File.ReadAllBytes(args[0]);
        foreach(var action in new[]{"detect-pc","play-exec","apply-profile","apply-graphics","do-all","logfc","rdyrepeek"}) {
            if(!CafeLauncherWebRunner.LauncherSupportsAction(bytes,action)) {
                Console.WriteLine("Unsupported required action: "+action); return 3;
            }
        }
        Console.WriteLine("All seven fixed Web Runner action markers verified.");
        return 0;
    }
}
"@,[Text.UTF8Encoding]::new($false))
    $compiler=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if(-not [IO.File]::Exists($compiler)){throw 'Fixed Windows compiler unavailable.'}
    & $compiler /nologo /target:exe /optimize+ /main:Coverage "/out:$exe" /reference:System.dll /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll $runner $fixture
    if($LASTEXITCODE -ne 0){throw 'Could not compile the exact inert action checker.'}
    & $exe $payload
    if($LASTEXITCODE -ne 0){throw 'The exact launcher does not provide all required Web Runner actions.'}
}finally{
    # Only the four fixed files created here, never recurse.
    foreach($file in @($runner,$fixture,$payload,$exe)){if([IO.File]::Exists($file)){[IO.File]::Delete($file)}}
    [IO.Directory]::Delete($root,$false)
}
