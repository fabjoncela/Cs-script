#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'push' -or
   $env:GITHUB_REF -cnotin @('refs/heads/dot/home-start-broker-native-review','refs/heads/dot/home-starter-lifecycle-review','refs/heads/dot/home-starter-agent-integration-review','refs/heads/dot/home-starter-pilot-package-review') -or $env:CAFE_NATIVE_STARTER_FIXTURE -cne '1'){
    throw 'This test is for the disposable hosted Windows VM only.'
}
$nonce=[guid]::NewGuid().ToString('N')
$name='CafeNs'+$nonce.Substring(0,12)
$public=[IO.Path]::GetFullPath($env:PUBLIC).TrimEnd('\')
$root=[IO.Path]::GetFullPath((Join-Path $public ('CafeStarterNativeFixture-'+$nonce)))
if($root -cne ($public+'\CafeStarterNativeFixture-'+$nonce)){throw 'Unexpected fixture root.'}
$owner=$null
$proc=$null
try{
    $output=Join-Path $root 'output'
    $source=Join-Path $root 'source'
    $broker=Join-Path $source 'broker'
    $managed=Join-Path $source 'managed'
    $null=New-Item -ItemType Directory -Path $output,$broker,$managed
    $secret=ConvertTo-SecureString ('Fx!8-'+[guid]::NewGuid().ToString('N')) -AsPlainText -Force
    $owner=New-LocalUser -Name $name -Password $secret -Description 'Disposable Home Starter fixture' -AccountExpires (Get-Date).AddHours(1)
    $sid=$owner.SID.Value
    $icacls=Join-Path $env:SystemRoot 'System32\icacls.exe'
    & $icacls $root '/grant' ('*'+$sid+':(OI)(CI)RX') | Out-Null
    if($LASTEXITCODE){throw 'Fixture read ACL could not be granted.'}
    & $icacls $output '/grant' ('*'+$sid+':(OI)(CI)M') | Out-Null
    if($LASTEXITCODE){throw 'Fixture output ACL could not be granted.'}
    $repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
    $pilot=$env:GITHUB_REF -ceq 'refs/heads/dot/home-starter-pilot-package-review'
    if($pilot){
        $test=Join-Path $repo 'home-remote\start-broker-review\Test-CafeHomeStarterPilotPackage.ps1'
        & $test -SyntheticOwnerSid $sid -HostedVerifiedOutput (Join-Path $output 'VerifiedPilot')
        Copy-Item -LiteralPath (Join-Path $repo 'home-remote\start-broker-review\CafeHomeStartBrokerApproval.psm1') -Destination $broker
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-SyntheticStarterOwner.ps1') -Destination $source
    foreach($module in @('CafeHomeStarterNative.psm1','CafeHomeStarterLifecycle.psm1')){
        $path=Join-Path $repo ('home-remote\start-broker-review\'+$module)
        if(Test-Path -LiteralPath $path -PathType Leaf){Copy-Item -LiteralPath $path -Destination $broker}
    }
    Copy-Item -LiteralPath (Join-Path $repo 'home-remote\start-broker-review\native') -Destination $broker -Recurse
    foreach($file in @('CafeManagedCore.psm1','CafeManagedBootstrapProvision.psm1')){
        Copy-Item -LiteralPath (Join-Path $repo ('home-remote\managed\'+$file)) -Destination $managed
    }
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argsText='-NoProfile -NonInteractive -File "'+(Join-Path $source 'Invoke-SyntheticStarterOwner.ps1')+
        '" -Root "'+$root+'" -User "'+$name+'" -Sid "'+$sid+'"'
    $proc=Start-Process -FilePath $exe -ArgumentList $argsText -WorkingDirectory $source -Credential ([pscredential]::new(($env:COMPUTERNAME+'\'+$name),$secret)) -LoadUserProfile -PassThru -WindowStyle Hidden
    if(-not $proc.WaitForExit(120000)){throw 'Disposable owner did not finish.'}
    $report=Get-Content -Raw -LiteralPath (Join-Path $output 'result.json')|ConvertFrom-Json
    $report|ConvertTo-Json
    if($report.Stage -cne 'Complete' -or $report.NativeFixtureExit -ne 23 -or -not $report.RefusedArgs -or
       -not $report.InertAgentStarted -or -not $report.TamperBlocked -or
       -not $report.LifecycleReceiver -or -not $report.DifferentBootRefused -or -not $report.ScopedOffRefused -or
       ($pilot -and -not $report.PreparedExportedApproval)){throw 'Hosted Starter fixture did not complete.'}
}finally{
    if($proc){$proc.Dispose()}
    if($owner){Remove-LocalUser -SID $owner.SID}
    if($root -ceq ($public+'\CafeStarterNativeFixture-'+$nonce) -and (Test-Path -LiteralPath $root -PathType Container)){
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
