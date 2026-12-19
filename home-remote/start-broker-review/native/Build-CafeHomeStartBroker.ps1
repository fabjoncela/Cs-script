#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
    [ValidatePattern('\A[a-f0-9]{64}\z')][string]$ReviewedAgentDigest,
    [ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$StarterVersion,
    [switch]$Fixture
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$review=Split-Path -Parent $PSScriptRoot
if($Fixture){
    if($IndependentPublisherPin -or $ReviewedAgentDigest -or $StarterVersion){throw 'Do not give the inert fixture production values.'}
    $IndependentPublisherPin='0'*64
    $ReviewedAgentDigest='1'*64
    $StarterVersion='2000.01.01.1'
    $name='CafeHomeStartBroker.Fixture.exe'
    $inputs=[ordered]@{'broker\Invoke-CafeHomeStartBroker.ps1'=(Join-Path $PSScriptRoot 'Invoke-InertStarterFixture.ps1')}
}else{
    if(-not $IndependentPublisherPin -or -not $ReviewedAgentDigest -or -not $StarterVersion){throw 'An exact independent publisher, agent pin and version are required for unsigned review output.'}
    $name='CafeHomeStartBroker.exe'
    $inputs=[ordered]@{'broker\Invoke-CafeHomeStartBroker.ps1'=(Join-Path $review 'Invoke-CafeHomeStartBroker.ps1')}
    foreach($file in @('CafeHomeStartBrokerApproval.psm1','CafeHomeStartBrokerContract.psm1','CafeHomeStartBrokerIteration.psm1','CafeHomeStarterNative.psm1')){
        $inputs['broker\'+$file]=Join-Path $review $file
    }
    foreach($file in @('CafeManagedCore.psm1','CafeManagedBootstrapProvision.psm1')){
        $inputs['managed\'+$file]=Join-Path (Split-Path -Parent $review) ('managed\'+$file)
    }
}
$output=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $output){throw 'Choose a new output directory; existing items are never overwritten.'}
$null=New-Item -ItemType Directory -Path $output
$adhoc=Join-Path $output 'StarterBundle.cs'
$exe=Join-Path $output $name
try{
    $rows=@(foreach($entry in $inputs.GetEnumerator()){
        $digest=(Get-FileHash -LiteralPath $entry.Value -Algorithm SHA256).Hash.ToLowerInvariant()
        'new string[] { @"'+$entry.Key+'", "'+$digest+'" }'
    })
    $source='namespace CafeLauncher.HomeStarter { internal static class StarterBundle { internal const string PublisherPin = "'+
        $IndependentPublisherPin+'", AgentDigest = "'+$ReviewedAgentDigest+'", Version = "'+$StarterVersion+
        '"; internal static readonly string[][] Files = new string[][] { '+($rows -join ', ')+' }; }}'
    [IO.File]::WriteAllText($adhoc,$source,[Text.UTF8Encoding]::new($false))
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $argsList=@('/nologo','/warnaserror','/optimize+','/target:winexe','/platform:x64',('/out:'+$exe),('/win32manifest:'+(Join-Path $PSScriptRoot 'CafeHomeStartBroker.manifest')))
    if($Fixture){$argsList+=@('/define:CAFE_STARTER_FIXTURE')}
    foreach($entry in $inputs.GetEnumerator()){
        $argsList+=('/resource:'+$entry.Value+',CafeHomeStarter.'+$entry.Key.Replace('\','.'))
    }
    $argsList+=@((Join-Path $PSScriptRoot 'CafeHomeStartBroker.cs'),$adhoc)
    & $csc @argsList
    if($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)){throw 'Native starter compile failed.'}
    [pscustomobject]@{Status=$(if($Fixture){'InertFixture'}else{'UnsignedReview'});Executable=$exe;ModuleCount=$inputs.Count}
}finally{if([IO.File]::Exists($adhoc)){[IO.File]::Delete($adhoc)}}
