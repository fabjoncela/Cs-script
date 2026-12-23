
#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory,
      [Parameter(Mandatory)][ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$Version,
      [switch]$Fixture)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$dir=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $dir){throw 'Use a new probe build directory.'}
[void][IO.Directory]::CreateDirectory($dir)
# Standalone probe output is not the runtime archive's exact filename.
$name=if($Fixture){'CafeHomeStartBroker.ReadinessFixture.exe'}else{'CafeHomeStartBroker.Preflight.exe'}
$exe=Join-Path $dir $name
$src=Join-Path $dir 'ProbeVersion.cs'
try{
    $code='namespace CafeLauncher.ManagedHomeStarter { internal static class ProbeVersion { internal const string Version = "'+$Version+'"; } }'
    [IO.File]::WriteAllText($src,$code,[Text.UTF8Encoding]::new($false))
    $compiler=Join-Path ([IO.Path]::GetDirectoryName([Environment]::SystemDirectory)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $opts=@('/nologo','/warnaserror','/optimize+','/target:exe','/platform:x64',('/out:'+$exe))
    if($Fixture){$opts+='/define:CAFE_MANAGED_STARTER_PROBE_FIXTURE'}
    $opts+=@((Join-Path $PSScriptRoot 'CafeHomeStarterReadinessProbe.cs'),$src)
    & $compiler @opts
    if($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)){throw 'Starter readiness probe build failed.'}
    [pscustomobject]@{Status='NativeProbeOnlyNotAReceiver';Version=$Version;Executable=$exe}
}finally{[IO.File]::Delete($src)}
