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
$null=[IO.Directory]::CreateDirectory($out)
$adhoc=Join-Path $out 'StarterBundle.cs'
$exe=Join-Path $out 'CafeHomeStartBroker.exe'
$transportSnapshot=Join-Path $out 'ManagedStarterPollResource.psm1'
try{
    $rows=@(foreach($entry in $inventory){
        $path=Join-Path $repo $entry
        & $core {param($p) Assert-CafeManagedPath $p} $path
        if($entry -ceq 'home-remote\start-broker-review\CafeHomeStartBrokerIteration.psm1'){
            # Historical Starter Settings pins the original source bytes. Add
            # the optional version header only to this managed native resource.
            $transport=[IO.File]::ReadAllText($path)
            $signature='function Send-CafeStarterPoll([string]$ApprovedOrigin,[Security.SecureString]$ScopedToken,[bool]$Ready){'
            $authorization='$request.Headers[''Authorization'']=''Bearer ''+$bearer'
            foreach($anchor in @($signature,$authorization)){
                if([regex]::Matches($transport,[regex]::Escape($anchor)).Count -ne 1){throw 'Managed Starter transport anchor changed.'}
            }
            $transport=$transport.Replace($signature,($signature.Substring(0,$signature.Length-2)+',[string]$VerifiedVersion){'))
            $header=@'
        if($VerifiedVersion -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){
            $request.Headers['X-Cafe-Starter-Version']=$VerifiedVersion
        }
'@
            $transport=$transport.Replace($authorization,($authorization+[Environment]::NewLine+$header))
            [IO.File]::WriteAllText($transportSnapshot,$transport,[Text.UTF8Encoding]::new($false))
            $path=$transportSnapshot
        }
        $paths[$entry]=$path
        'new string[] { @"'+$entry+'", "'+(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()+'" }'
    })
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
}finally{
    if([IO.File]::Exists($adhoc)){[IO.File]::Delete($adhoc)}
    if([IO.File]::Exists($transportSnapshot)){[IO.File]::Delete($transportSnapshot)}
}
