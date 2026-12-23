#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$OutputDirectory,[Parameter(Mandatory)][switch]$ReleaseCandidate)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$managed=Split-Path -Parent $PSScriptRoot
$core=Import-Module (Join-Path $managed 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$null=& $core {param($v) Get-CafeManagedVersion $v} $Version
if(-not $ReleaseCandidate){throw 'Expected exact reviewed receiver build.'}
$out=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $out){throw 'Native output must not already exist.'}
$repo=[IO.Path]::GetFullPath((Join-Path $managed '../..'))
$inventory=@(
    'home-remote\managed\Invoke-CafeManagedStarterReceiver.ps1',
    'home-remote\managed\CafeManagedCore.psm1',
    'home-remote\managed\CafeManagedBootstrapProvision.psm1',
    'home-remote\managed\CafeManagedGitHubHomeSignIn.psm1',
    'home-remote\managed\CafeManagedHomeSignInTaskRoute.psm1',
    'home-remote\managed\CafeManagedHomeSessionObservation.psm1',
    'home-remote\managed\CafeManagedSupervisor.psm1',
    'home-remote\managed\CafeManagedGitHubStarterFixedTask.psm1',
    'home-remote\managed\CafeManagedGitHubStarterQuitLifecycle.psm1',
    'home-remote\managed\CafeManagedGitHubStarterHeartbeat.psm1',
    'home-remote\managed\CafeManagedGitHubStarterLegacyFence.psm1',
    'home-remote\managed\CafeManagedGitHubStarterReviewState.psm1',
    'home-remote\managed\CafeManagedGitHubStarterFirstEnrollment.psm1',
    'home-remote\managed\CafeManagedGitHubHomeUpdateState.psm1',
    'home-remote\managed\CafeManagedGitHubStarterPoll.psm1',
    'home-remote\start-broker-review\CafeHomeStarterNative.psm1',
    'home-remote\start-broker-review\CafeHomeStartBrokerContract.psm1',
    'home-remote\start-broker-review\CafeHomeStartBrokerIteration.psm1',
    'launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1',
    'launcher\managed\CafeManagedInstallerAttestation.psm1',
    'launcher\managed\CafeManagedGitHubReleaseLocator.psm1'
)
$paths=@{}
$rows=@(foreach($entry in $inventory){
    $path=Join-Path $repo $entry
    & $core {param($p) Assert-CafeManagedPath $p} $path
    $paths[$entry]=$path
    'new string[] { @"'+$entry+'", "'+(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()+'" }'
})
$null=[IO.Directory]::CreateDirectory($out)
$adhoc=Join-Path $out 'StarterBundle.cs'
$exe=Join-Path $out 'CafeHomeStartBroker.exe'
try{
    $source='namespace CafeLauncher.ManagedHomeStarter { internal static class StarterBundle { internal const string Version = "'+$Version+
        '"; internal static readonly string[][] Files = new string[][] { '+($rows -join ', ')+' }; } internal static class ProbeVersion { internal const string Version = StarterBundle.Version; } }'
    [IO.File]::WriteAllText($adhoc,$source,[Text.UTF8Encoding]::new($false))
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $manifest=Join-Path $repo 'home-remote/start-broker-review/native/CafeHomeStartBroker.manifest'
    $argsList=@('/nologo','/warnaserror','/optimize+','/target:winexe','/platform:x64','/main:CafeLauncher.ManagedHomeStarter.Program',('/out:'+$exe),('/win32manifest:'+$manifest))
    foreach($entry in $inventory){$argsList+=('/resource:'+$paths[$entry]+',CafeManagedStarter.'+$entry.Replace('\','.'))}
    $argsList+=@((Join-Path $PSScriptRoot 'CafeManagedStarterReceiver.cs'),(Join-Path $managed 'starter-probe/CafeHomeStarterReadinessProbe.cs'),$adhoc)
    & $csc @argsList
    if($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)){throw 'Native Starter compile failed.'}
    [pscustomobject]@{Status='VerifiedHomeStarterHostV1Candidate';Executable=$exe;Version=$Version}
}finally{if([IO.File]::Exists($adhoc)){[IO.File]::Delete($adhoc)}}
