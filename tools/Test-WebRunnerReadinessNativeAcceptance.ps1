$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted'){
    throw 'The exact native ShellExecute/TLS fixture is disposable hosted Windows only.'
}
$repo=Split-Path -Parent $PSScriptRoot
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeRunnerAckFixture-'+[guid]::NewGuid().ToString('N'))
$managedRoot=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
$registered=@('HKCU:\Software\Classes\cafelauncher','HKCU:\Software\Classes\cafelauncher-check','HKLM:\Software\Classes\cafelauncher','HKLM:\Software\Classes\cafelauncher-check','Registry::HKEY_CLASSES_ROOT\cafelauncher','Registry::HKEY_CLASSES_ROOT\cafelauncher-check')
if((Test-Path -LiteralPath $managedRoot) -or @($registered|Where-Object {Test-Path -LiteralPath $_}).Count){throw 'Disposable profile was not clean; refusing registration.'}
$source=Join-Path $repo 'web-runner\CafeLauncherWebRunner.cs'
$code=[IO.File]::ReadAllText($source)
$hostMatch=[regex]::Match($code,'private const string BackendOrigin = "https://([a-z0-9.-]+):([0-9]+)";')
if(!$hostMatch.Success){throw 'Exact fixed HTTPS origin not found.'}
$dns=$hostMatch.Groups[1].Value
$authority=$dns+':'+$hostMatch.Groups[2].Value
$version=[regex]::Match($code,'private const string RunnerVersion = "([0-9.]+)";').Groups[1].Value
if($version -cne '0.7.16'){throw 'Fixture admits the approved Runner 0.7.16 source only.'}
[void](New-Item -ItemType Directory -Path $root)
$cert=$null;$trust=$null;$firewall=$null;$fixtureTimedOut=$false;$trustWasAbsent=$false
try{
    $runner=Join-Path $managedRoot 'Runner\CafeLauncherWebRunner.exe'
    [void](New-Item -ItemType Directory -Path (Split-Path -Parent $runner))
    $releaseUrl='https://github.com/fabjoncela/Cs-script/releases/download/cafelauncher-web-runner-v0.7.16/CafeLauncherWebRunner.exe'
    Invoke-WebRequest -Uri $releaseUrl -UseBasicParsing -OutFile $runner -TimeoutSec 30
    if((Get-Item -LiteralPath $runner).Length -ne 67584 -or (Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash -cne 'AAE14D467116E01F6DEDFAE169763C1F05B6BB7CE23ACC73EB6A4648BCBFBFA3' -or (Get-Item -LiteralPath $runner).VersionInfo.FileVersion -ne '0.7.16.0'){throw 'Immutable released binary identity failed.'}
    Write-Output 'Fixture artifact pinned.'
    $hash=(Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash
    # Fail closed before any child network activity: this exact fixture path
    # cannot contact a remote IP even if its per-process proxy configuration fails. Windows local loopback remains the fixture path.
    if(@(Get-NetFirewallProfile|Where-Object {$_.Enabled -ne $true}).Count){throw 'Disposable outbound firewall is not enabled.'}
    $ruleName='CafeRunnerAckFixture-'+[guid]::NewGuid().ToString('N')
    $firewall=New-NetFirewallRule -Name $ruleName -DisplayName $ruleName -Direction Outbound -Action Block -Enabled True -Profile Any -Program $runner -RemoteAddress Any
    if(!$firewall -or $firewall.Name -cne $ruleName -or $firewall.Action -ne 'Block'){throw 'Cannot establish disposable native outbound containment.'}
    Write-Output 'Fixture outbound firewall active.'
    $cert=New-SelfSignedCertificate -DnsName $dns -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddHours(1) -Type SSLServerAuthentication
    $public=Join-Path $root 'fixture.cer'
    [void](Export-Certificate -Cert $cert -FilePath $public)
    Write-Output 'Fixture certificate issued.'
    # The hosted VM's CurrentUser root import requires an interactive confirmation
    # unavailable to CI. Its disposable admin-controlled LocalMachine trust store
    # admits this exact temporary certificate only, while production TLS validation
    # remains enabled. Never run on an owner PC.
    $rootCertPath='Cert:\LocalMachine\Root\'+$cert.Thumbprint
    if(Test-Path -LiteralPath $rootCertPath){throw 'Unexpected preexisting fixture thumbprint.'}
    $trustWasAbsent=$true
    $trust=Import-Certificate -FilePath $public -CertStoreLocation Cert:\LocalMachine\Root
    if($trust.Thumbprint -cne $cert.Thumbprint){throw 'Fixture-only certificate trust mismatch.'}
    Write-Output 'Fixture root trust accepted.'
    $compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $exe=Join-Path $root 'Fixture.exe'
    & $compiler /nologo /target:exe /optimize+ "/out:$exe" /reference:System.dll /reference:System.Core.dll /reference:System.Web.Extensions.dll (Join-Path $PSScriptRoot 'WebRunnerReadinessNativeAcceptance.cs')
    if($LASTEXITCODE -ne 0){throw 'Fixture compile failed.'}
    Write-Output 'Fixture native harness compiled.'
    # Retain the actual native process object/handle rather than PowerShell
    # Start-Process -PassThru, whose ExitCode was not reliably observed after
    # the short-lived harness printed its PASS and exited.
    $start=New-Object Diagnostics.ProcessStartInfo
    $start.FileName=$exe
    $start.Arguments=('"'+$runner+'" '+$cert.Thumbprint+' '+$authority+' '+$version)
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $process=[Diagnostics.Process]::Start($start)
    if(!$process){throw 'Disposable native harness process did not start.'}
    try{
        $heldHandle=$process.Handle
        if(!$process.WaitForExit(45000)){$fixtureTimedOut=$true;$process.Kill();throw 'Disposable native harness timed out; firewall retained until hosted VM disposal.'}
        $process.WaitForExit()
        $exitCode=$process.ExitCode
        if($null -eq $exitCode){throw 'Disposable native harness exit code unavailable.'}
        Write-Output ('Fixture native harness exit code: '+[int]$exitCode)
        if($exitCode -ne 0){throw 'Exact native disposable ACK fixture failed.'}
    }finally{$process.Dispose()}
    if((Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash -cne $hash){throw 'Exact native binary changed.'}
}finally{
    if(!$fixtureTimedOut -and $firewall -and $firewall.Name -ceq $ruleName){Remove-NetFirewallRule -Name $ruleName}
    if($trustWasAbsent -and $cert -and (Test-Path -LiteralPath $rootCertPath)){Remove-Item -LiteralPath $rootCertPath -Force}
    if($cert){Remove-Item -LiteralPath ('Cert:\CurrentUser\My\'+$cert.Thumbprint) -Force}
    # Only the exact initially absent keys may have been created by this fixture.
    foreach($name in @('cafelauncher-check','cafelauncher')){
        $key='HKCU:\Software\Classes\'+$name
        if(Test-Path -LiteralPath $key){
            $command=(Get-Item -LiteralPath ($key+'\shell\open\command')).GetValue('')
            if($command -ceq ('"'+$runner+'" "%1"')){Remove-Item -LiteralPath $key -Recurse -Force}
            else{throw 'Unexpected fixture registration; refusing to delete.'}
        }
    }
    if(Test-Path -LiteralPath $managedRoot){
        $expected=[IO.Path]::GetFullPath((Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'))
        if([IO.Path]::GetFullPath($managedRoot) -ceq $expected){Remove-Item -LiteralPath $managedRoot -Recurse -Force}
    }
    if([IO.Path]::GetFullPath($root).StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()),[StringComparison]::OrdinalIgnoreCase)){Remove-Item -LiteralPath $root -Recurse -Force}
}
