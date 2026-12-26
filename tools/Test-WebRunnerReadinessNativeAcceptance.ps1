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
$cert=$null;$trust=$null;$firewall=$null;$retainFirewall=$false;$trustWasAbsent=$false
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
    $activeProfiles=@(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
    if($activeProfiles.Count -ne 3 -or @($activeProfiles|Where-Object {$_.Enabled -ne $true}).Count){throw 'Disposable outbound firewall is not enabled.'}
    $ruleName='CafeRunnerAckFixture-'+[guid]::NewGuid().ToString('N')
    $firewall=New-NetFirewallRule -Name $ruleName -DisplayName $ruleName -Direction Outbound -Action Block -Enabled True -Profile Any -Program $runner -RemoteAddress Any
    if(!$firewall -or $firewall.Name -cne $ruleName -or $firewall.Action -ne 'Block'){throw 'Cannot establish disposable native outbound containment.'}
    $effective=@(Get-NetFirewallRule -PolicyStore ActiveStore -Name $ruleName -ErrorAction Stop)
    if($effective.Count -ne 1 -or $effective[0].Name -cne $ruleName -or $effective[0].Enabled -ne 'True' -or
       $effective[0].Direction -ne 'Outbound' -or $effective[0].Action -ne 'Block' -or $effective[0].Profile -ne 'Any'){
        throw 'Disposable native outbound rule is not effective in the active policy.'
    }
    $app=@(Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $effective[0] -ErrorAction Stop)
    $address=@(Get-NetFirewallAddressFilter -AssociatedNetFirewallRule $effective[0] -ErrorAction Stop)
    if($app.Count -ne 1 -or $app[0].Program -ine $runner -or $address.Count -ne 1 -or
       @($address[0].RemoteAddress).Count -ne 1 -or @($address[0].RemoteAddress)[0] -ne 'Any'){
        throw 'Disposable active outbound rule does not cover the exact executable and all remote addresses.'
    }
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
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    # Any uncertain start/handle/timeout/nonzero failure retains the active
    # outbound guard until this disposable hosted VM is destroyed.
    $retainFirewall=$true
    $process=[Diagnostics.Process]::Start($start)
    if(!$process){throw 'Disposable native harness process did not start.'}
    try{
        $heldHandle=$process.Handle
        $stdout=$process.StandardOutput.ReadToEndAsync()
        $stderr=$process.StandardError.ReadToEndAsync()
        if(!$process.WaitForExit(45000)){$process.Kill();throw 'Disposable native harness timed out; firewall retained until hosted VM disposal.'}
        if(!$process.HasExited -or !$stdout.Wait(2000) -or !$stderr.Wait(2000)){throw 'Disposable native harness completion is uncertain.'}
        $exitCode=$process.ExitCode
        if($null -eq $exitCode){throw 'Disposable native harness exit code unavailable.'}
        Write-Output ('Fixture native harness exit code: '+[int]$exitCode)
        if($exitCode -ne 0){throw 'Exact native disposable ACK fixture failed.'}
        # Exit zero is necessary, never just a PASS string. The native harness
        # emits this exact ordered evidence only after its three ShellExecute
        # children actually exit and the two TLS observations complete.
        $expected=@('Fixture native registration returned.','Fixture starting first OS protocol launch.','Fixture first ACK observed.','Fixture second ACK rejected.',
            'PASS: exact native registration, Windows ShellExecute, fixed TLS POST/closed ACK body, 204 success, rejected ACK and malformed URI fail closed.')
        $lines=@($stdout.Result -split '\r?\n'|Where-Object {$_ -ne ''})
        if($stderr.Result.Length -ne 0 -or $stdout.Result.Length -gt 4096 -or ($lines -join "`n") -cne ($expected -join "`n")){
            throw 'Disposable native harness exit zero did not include exact completion evidence.'
        }
        $lines|Write-Output
        $retainFirewall=$false
    }finally{$process.Dispose()}
    if((Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash -cne $hash){throw 'Exact native binary changed.'}
}finally{
    if($trustWasAbsent -and $cert -and (Test-Path -LiteralPath $rootCertPath)){
        Remove-Item -LiteralPath $rootCertPath -Force -ErrorAction Stop
        if(Test-Path -LiteralPath $rootCertPath){throw 'Temporary exact root cleanup failed.'}
    }
    if($cert){
        $myCertPath='Cert:\CurrentUser\My\'+$cert.Thumbprint
        if(Test-Path -LiteralPath $myCertPath){Remove-Item -LiteralPath $myCertPath -DeleteKey -Force -ErrorAction Stop}
        if(Test-Path -LiteralPath $myCertPath){throw 'Temporary exact certificate/key cleanup failed.'}
    }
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
    if(!$retainFirewall -and $firewall -and $firewall.Name -ceq $ruleName){Remove-NetFirewallRule -Name $ruleName -ErrorAction Stop}
}
