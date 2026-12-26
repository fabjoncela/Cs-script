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
$cert=$null;$trust=$null;$firewall=$null
try{
    $runner=Join-Path $managedRoot 'Runner\CafeLauncherWebRunner.exe'
    & (Join-Path $repo 'web-runner\Build-WebRunner.ps1') -OutputPath $runner
    $hash=(Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash
    # Fail closed before any child network activity: this exact fixture path may
    # contact only IPv4 loopback, even if its per-process proxy configuration fails.
    if(@(Get-NetFirewallProfile|Where-Object {$_.Enabled -ne $true}).Count){throw 'Disposable outbound firewall is not enabled.'}
    $ruleName='CafeRunnerAckFixture-'+[guid]::NewGuid().ToString('N')
    $firewall=New-NetFirewallRule -Name $ruleName -DisplayName $ruleName -Direction Outbound -Action Block -Enabled True -Profile Any -Program $runner -RemoteAddress @('0.0.0.0-127.0.0.0','127.0.0.2-255.255.255.255','::/0')
    if(!$firewall -or $firewall.Name -cne $ruleName -or $firewall.Action -ne 'Block'){throw 'Cannot establish disposable native outbound containment.'}
    $cert=New-SelfSignedCertificate -DnsName $dns -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddHours(1) -Type SSLServerAuthentication
    $public=Join-Path $root 'fixture.cer'
    [void](Export-Certificate -Cert $cert -FilePath $public)
    $trust=Import-Certificate -FilePath $public -CertStoreLocation Cert:\CurrentUser\Root
    if($trust.Thumbprint -cne $cert.Thumbprint){throw 'Fixture-only certificate trust mismatch.'}
    $compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $exe=Join-Path $root 'Fixture.exe'
    & $compiler /nologo /target:exe /optimize+ "/out:$exe" /reference:System.dll /reference:System.Core.dll /reference:System.Web.Extensions.dll (Join-Path $PSScriptRoot 'WebRunnerReadinessNativeAcceptance.cs')
    if($LASTEXITCODE -ne 0){throw 'Fixture compile failed.'}
    & $exe $runner $cert.Thumbprint $authority $version
    if($LASTEXITCODE -ne 0){throw 'Exact native disposable ACK fixture failed.'}
    if((Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash -cne $hash){throw 'Exact native binary changed.'}
}finally{
    if($firewall -and $firewall.Name -ceq $ruleName){Remove-NetFirewallRule -Name $ruleName}
    if($trust -and $trust.Thumbprint -ceq $cert.Thumbprint){Remove-Item -LiteralPath ('Cert:\CurrentUser\Root\'+$trust.Thumbprint) -Force}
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
