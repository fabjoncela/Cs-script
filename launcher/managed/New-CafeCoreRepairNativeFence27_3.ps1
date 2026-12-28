#Requires -Version 5.1
# Build-only fixed compiler input; no runtime compilation.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$out=[IO.Path]::GetFullPath($OutputPath)
if([IO.Path]::GetFileName($out) -cne 'CafeCoreRepairPathFence27_3.dll' -or [IO.File]::Exists($out)){throw 'Use a new exact native companion DLL filename.'}
$source=Join-Path $PSScriptRoot 'CoreRepairPathFence27_3.cs'
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$buildLog=@(& $csc /nologo /target:library /optimize+ /platform:anycpu ('/out:'+$out) $source 2>&1)
if($LASTEXITCODE -or -not [IO.File]::Exists($out)){throw 'Fixed native repair helper build failed.'}
Get-FileHash -LiteralPath $out -Algorithm SHA256
