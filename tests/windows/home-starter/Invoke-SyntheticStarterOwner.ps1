#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$User,[Parameter(Mandatory)][string]$Sid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($Root -cnotmatch '\\CafeStarterNativeFixture-[a-f0-9]{32}\z' -or $User -cnotmatch '\ACafeNs[a-f0-9]{12}\z'){throw 'Not a disposable fixture.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
try{
    if($id.User.Value -cne $Sid -or ($id.Name -split '\\')[-1] -ine $User -or
       ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not the exact ordinary fixture user.'}
}finally{$id.Dispose()}
$profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
if([IO.Path]::GetFileName($profile) -ine $User -or -not $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Not the exact synthetic profile.'}
$env:LOCALAPPDATA=$local
$report=[ordered]@{Stage='Start';NativeFixtureExit=$null;RefusedArgs=$false;InertAgentStarted=$false;TamperBlocked=$false;NoNetworkOrTask=$true;LifecycleReceiver=$false;DifferentBootRefused=$false;ScopedOffRefused=$false;PreparedExportedApproval=$false}
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
function Read-Exit([Diagnostics.ProcessStartInfo]$Info){
    $p=[Diagnostics.Process]::Start($Info)
    if(-not $p){throw 'Could not create disposable nonproduction process.'}
    try{
        Assert ($p.WaitForExit(20000)) 'The inert child did not finish.'
        return $p.ExitCode
    }finally{$p.Dispose()}
}
try{
    $source=Split-Path -Parent $PSCommandPath
    $build=Join-Path $source 'broker\native\Build-CafeHomeStartBroker.ps1'
    $built=& $build -OutputDirectory (Join-Path $local 'CafeStagedNativeFixture') -Fixture
    Assert ($built.Status -ceq 'InertFixture') 'Expected an inert executable only.'
    $pi=[Diagnostics.ProcessStartInfo]::new($built.Executable)
    $pi.UseShellExecute=$false;$pi.CreateNoWindow=$true
    $report.NativeFixtureExit=Read-Exit $pi
    Assert ($report.NativeFixtureExit -eq 23) 'Pinned native launcher did not run the inert entry.'
    $pi.Arguments='--arbitrary'
    $report.RefusedArgs=(Read-Exit $pi) -eq 64
    Assert $report.RefusedArgs 'Native launcher accepted a caller-supplied argument.'

    $report.Stage='FixedVerifiedAgent'
    Import-Module (Join-Path $source 'broker\CafeHomeStarterNative.psm1') -DisableNameChecking
    $homeRoot=Join-Path $local 'CafeLauncher\HomeRemote'
    Assert (-not (Test-Path -LiteralPath $homeRoot)) 'Disposable fixture profile already had Home Remote files.'
    $null=New-Item -ItemType Directory -Path $homeRoot
    $marker=Join-Path $homeRoot 'fixture-agent-ran.txt'
    $utf8=[Text.UTF8Encoding]::new($false)
    $seed=Join-Path $homeRoot 'inert-source.ps1'
    $text='param([string]$Mode,[string]$PackageHash)
if($Mode -cne "Agent" -or $PackageHash -cnotmatch "\A[a-f0-9]{64}\z"){exit 88}
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
[IO.File]::WriteAllText((Join-Path $local "CafeLauncher\HomeRemote\fixture-agent-ran.txt"),$PackageHash)
exit 0'
    [IO.File]::WriteAllText($seed,$text,$utf8)
    $pin=(Get-FileHash -LiteralPath $seed).Hash.ToLowerInvariant()
    $stage=Join-Path $homeRoot ('HomeRemote-'+$pin+'.ps1')
    [IO.File]::Move($seed,$stage)
    $fixed=New-CafeStarterFixedLaunchInfo $pin
    $report.InertAgentStarted=(Read-Exit $fixed) -eq 0 -and (Test-Path -LiteralPath $marker -PathType Leaf) -and
        [IO.File]::ReadAllText($marker) -ceq $pin
    Assert $report.InertAgentStarted 'Verified synthetic Home agent did not run through the fixed bootstrap.'
    [IO.File]::Delete($marker)
    [IO.File]::AppendAllText($stage,[Environment]::NewLine+'# tamper',$utf8)
    $report.TamperBlocked=(Read-Exit $fixed) -eq 65 -and -not (Test-Path -LiteralPath $marker)
    Assert $report.TamperBlocked 'Tampered synthetic Home agent was not refused.'
    $report.Stage='Lifecycle'
    # The real receiver reads this synthetic profile. No live paired data,
    # actual worker, token, or task is supplied; drainage is a fixture fact.
    Import-Module (Join-Path $source 'broker\CafeHomeStarterLifecycle.psm1') -DisableNameChecking
    $report.Stage='LifecycleIdentity'
    $localIdentity=Get-CafeStarterCurrentIdentity
    $starterVersion='2000.01.01.1'
    $localStarter=Join-Path $homeRoot 'StartBroker'
    $null=New-Item -ItemType Directory -Path $localStarter
    [IO.File]::WriteAllText((Join-Path (Split-Path -Parent $homeRoot) 'DeviceSettings.json'),'{"Environment":"HomePC"}',$utf8)
    [IO.File]::WriteAllText((Join-Path $homeRoot 'Device.json'),'{"fixture":"non-token-placeholder"}',$utf8)
    $pilot=Join-Path $Root 'output\VerifiedPilot'
    if(Test-Path -LiteralPath $pilot -PathType Container){
        $report.Stage='PreparedExportedApproval'
        $stamp=[IO.File]::ReadAllText((Join-Path $Root 'output\PilotPublicFingerprint.txt'))
        Assert ($stamp -cmatch '\A[a-f0-9]{64}2000\.01\.01\.17\z') 'Unexpected disposable approval data.'
        $pilotBroker=Join-Path $pilot 'StartBroker'
        foreach($file in @('CafeHomeStartBroker.exe','starter-publisher.xml','starter-capability.json','starter-capability.sig')){
            Copy-Item -LiteralPath (Join-Path $pilotBroker $file) -Destination $localStarter -ErrorAction Stop
        }
        Import-Module (Join-Path $source 'broker\CafeHomeStartBrokerApproval.psm1') -DisableNameChecking
        $approved=Open-CafeHomeStartBroker -AuthorizedWindowsOwnerSid $Sid -IndependentPublisherPin $stamp.Substring(0,64) -ExpectedInstalledVersion $stamp.Substring(64) -ExplicitLocalOptIn
        try{
            Assert ($approved.Scope -ceq 'CafeHomeStartBroker' -and $approved.Action -ceq 'start-home-agent' -and $approved.Lease.CanRead) 'Exported approval did not bind the exact prepared native host.'
            $report.PreparedExportedApproval=$true
        }finally{$approved.Lease.Dispose()}
    }
    $localPair=Get-CafeStarterPairTag $homeRoot
    $report.Stage='LifecycleBoot'
    $localPolicy=@{Home=$homeRoot;Root=$localStarter;Owner=$localIdentity.Owner;Logon=$localIdentity.Logon;Session=$localIdentity.Session
        PairTag=$localPair;BootScope=(Get-CafeStarterBootScope $localIdentity);Version=$starterVersion}
    $consent=[ordered]@{schema=1;scope='CafeHomeStarterConsent';ownerSid=$localIdentity.Owner;pairTag=$localPair
        origin='https://fixture.example-tail.ts.net:9443';agentSha256=$pin;enabled=$true}
    $entropy=$utf8.GetBytes('CafeHomeStarterLocal.1|consent|'+$localIdentity.Owner+'|'+$starterVersion)
    $protected=[Security.Cryptography.ProtectedData]::Protect($utf8.GetBytes(($consent|ConvertTo-Json -Compress)),$entropy,
        [Security.Cryptography.DataProtectionScope]::CurrentUser)
    [IO.File]::WriteAllBytes((Join-Path $localStarter 'starter-consent.bin'),$protected)
    $report.Stage='LifecycleStart'
    $gate=[Threading.Mutex]::new($false,('Local\CafeHomeRemote-'+$localIdentity.Owner))
    $held=$false
    try{
        $held=$gate.WaitOne(0)
        Assert $held 'Inert simulated worker could not hold its own fixture session mutex.'
        $run=Start-CafeHomeStarterLifecycle -StarterVersion $starterVersion -VerifiedAgentDigest $pin
        Assert ($null -ne $run -and (Get-CafeStarterLocalEligibility $localPolicy).workerState -ceq 'Unknown') 'Startup receipt must not arm the real receiver.'
        $report.Stage='LifecycleQuit'
        $readDrainage={
            [pscustomobject]@{ownerSid=$run.Owner;logonSid=$run.Logon;sessionId=$run.Session;processId=$run.ProcessId
                processStartUtcTicks=$run.ProcessStartUtcTicks;epoch=$run.Epoch;normalQuit=$true;workerDrained=$true
                noActiveJob=$true;sessionGateHeld=$true;currentPairing=$true}
        }.GetNewClosure()
        $common=@{StarterVersion=$starterVersion;VerifiedAgentDigest=$pin;StartupTicket=$run;ReadTrustedDrainage=$readDrainage}
        Assert ((Complete-CafeHomeStarterQuit @common) -ceq 'NotRequested') 'Ordinary Quit cannot write a start receipt.'
        Assert ((Complete-CafeHomeStarterQuit @common -ExplicitKeepRemoteStartArmed) -ceq 'QuitArmed') 'Explicit modeled drained Quit could not publish and read back.'
        Assert ((Get-CafeStarterLocalEligibility $localPolicy).workerState -ceq 'Unknown') 'Reader must not accept Quit until the actual session mutex releases.'
    }finally{if($held){$gate.ReleaseMutex()};$gate.Dispose()}
    $report.Stage='LifecycleReceiver'
    $stopped=Get-CafeStarterLocalEligibility $localPolicy
    $report.LifecycleReceiver=($stopped.workerState -ceq 'StoppedVerified' -and $stopped.epoch -cne $run.Epoch)
    Assert $report.LifecycleReceiver 'Compatible epoch did not bind the actual native receiver under the synthetic owner.'
    # Change only the injected expected boot scope, not the operating system.
    $wrongBoot=$localPolicy.Clone()
    $wrongBoot.BootScope='f'*16
    if($wrongBoot.BootScope -ceq $localPolicy.BootScope){$wrongBoot.BootScope='0'*16}
    try{$null=Get-CafeStarterLocalEligibility $wrongBoot}catch{$report.DifferentBootRefused=$true}
    Assert $report.DifferentBootRefused 'Receiver accepted an old/other boot epoch.'
    [IO.File]::WriteAllBytes((Join-Path $localStarter 'StarterOff'),[byte[]]::new(0))
    try{$null=Get-CafeStarterLocalEligibility $localPolicy}catch{$report.ScopedOffRefused=$true}
    Assert $report.ScopedOffRefused 'Receiver ignored the local opt-out.'
    $report.Stage='Complete'
    exit 0
}catch{
    $report.ErrorType=$_.Exception.GetType().Name
    $report.Reason=$_.Exception.Message
    exit 1
}finally{
    $report|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $Root 'output\result.json') -Encoding UTF8
}
