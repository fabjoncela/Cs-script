
# Windows PowerShell 5.1: real signed pair and cross-process file sharing,
# with all polls, app launch, GUI and pairing operations stubbed.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Join-Path $PSScriptRoot '../..'
$agent=Join-Path $repo 'home-remote/HomeRemote.ps1'
$bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$utf8=[Text.UTF8Encoding]::new($false)
$previousLocal=$env:LOCALAPPDATA
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$name='Cafe-Managed-AgentHandshake-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $base $name
$env:LOCALAPPDATA=$fixture
$store=Join-Path $fixture 'CafeLauncher/Managed'
$runtime=Join-Path $store 'runtime'
$bootstrap=Join-Path $store 'bootstrap'
$null=[IO.Directory]::CreateDirectory($runtime)
$null=[IO.Directory]::CreateDirectory($bootstrap)
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join [Environment]::NewLine)}
$offset=$bat.IndexOf(('# POWERSHELL_GUI'+[char]13+[char]10))
$batAst=[Management.Automation.Language.Parser]::ParseInput($bat.Substring($offset+17+2),[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join [Environment]::NewLine)}
$needed=@('Test-HomeManagedSafeItem','Read-HomeManagedRecord','Get-HomeManagedFileDigest','Get-HomeManagedBootstrap',
  'Test-HomeManagedRecordIdentity','Test-HomeManagedLaunch','Test-HomeManagedStop','Confirm-HomeManagedStop','New-HomeManagedContext',
  'Enter-HomeManagedActivity','Test-HomeManagedDispatch','Test-HomeGitHubAgentDispatch','Write-HomeManagedHealth','Invoke-HomeAgentWork',
  'Test-HomeAgentDispatchAllowed','Invoke-HomeAgentPoll','Get-HomeAdvertisedActions','ConvertTo-HomeWakeSummary',
  'Send-HomeAgentReceipt','Send-HomeAgentResult','Test-HomeV2JobFields','Test-HomeAdvancedJob','Test-HomeGitHubLauncherFence',
  'Get-HomeTrayOpenCafeAvailability','Invoke-HomeTrayOpenCafe',
  'Test-HomeObservedParentExit','Test-HomeObservedParentDrainComplete','Enter-HomeLocalTrayActivity','Exit-HomeLocalTrayActivity','Test-HomeLocalTrayActivity','Get-HomeManagedSettingsState','Get-HomeCenterPoll')
foreach($fn in $needed){
    $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
    if(-not $definition){throw ('Missing agent function '+$fn)}
    . ([scriptblock]::Create($definition.Extent.Text))
}
foreach($fn in @('Test-CafeHomeManagedSafeItem','Get-CafeHomeManagedFileDigest','Get-CafeHomeManagedBootstrap',
                  'Test-CafeHomeManagedWorkerLease','Test-CafeHomePlayConfiguration')){
    $definition=$batAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
    if(-not $definition){throw ('Missing BAT helper '+$fn)}
    . ([scriptblock]::Create($definition.Extent.Text))
}
function Assert-True($Value,[string]$Message){if(-not $Value){throw $Message}}
$script:fixtureState=$null
$script:fixtureCalls=@()
$script:fixtureResult=$null
$script:fixtureV2Ready=$null
$script:fixtureAllowed=@()
$script:fixtureStarts=0
$script:fixtureJob='open-steam'
$script:fixtureExitDuringPoll=$null
$script:fixtureNoJob=$false
function Test-HomeMode {$true}
function Read-HomeConfig {@{Origin='test-only';Token='never-used';Launcher='C:\DoesNotExist\renamed-old.bat';Allowed=@('open-steam','open-cafe')}}
function Test-HomeRemoteLauncherPath([string]$Path,[switch]$Advanced,[switch]$DoAll) {return ($Path -ieq $script:fixtureVerifiedLauncher)}
function Test-HomeUnlockedDesktop {return $true}
$script:fixtureVerifiedLauncher=''
function Write-HomeRemoteLog {}
function Set-CafeHomeAgentError {if($Error.Count){$script:fixtureLastError=$Error[0].ToString()}}
function Start-HomeAction($Action,$Launcher,$Managed,$ActivityFence,[string]$ClaimId) {
    Assert-True ($Action -ceq $script:fixtureJob -and $Launcher -ieq $Managed.Launcher) 'Worker did not use the verified managed launcher.'
    Assert-True ($ActivityFence -is [IO.FileStream] -and $ActivityFence.CanWrite -and $ClaimId -ceq ('x'*32)) 'Worker did not give the bridge its held fence and original claim ID.'
    $racer=Enter-CafeManagedActivityFence -Root $Managed.Root
    if($racer){$racer.Dispose();throw 'Job did not retain the activation fence.'}
    Assert-True $script:fixtureState.ManagedInFlight 'Worker failed to advertise in-flight state.'
    $script:fixtureStarts++
    return 'launch_requested'
}
function Start-HomeAdvancedAction($Job,$Launcher,$Config,$Reason,$Managed,$Steps,$ActivityFence) {
    Assert-True ($Job.action -ceq 'do-all' -and $Job.profile -ceq 'FabMode' -and $Job.revision -eq 7) 'Changed verified Do All tuple.'
    Assert-True ($Launcher -ieq $Managed.Launcher -and (Test-HomeGitHubLauncherFence $Managed $ActivityFence)) 'Do All bypassed verified launcher or lease.'
    $script:fixtureStarts++
    return 'partial'
}
function Call-Home($Origin,$Token,$Route,$Body) {
    $script:fixtureCalls+=@($Route)
    if($Route -ceq '/device/v2/poll'){
        $script:fixtureV2Ready=$Body.ready
        $script:fixtureAllowed=@($Body.allowed)
        if($script:fixtureExitDuringPoll -and -not $script:fixtureExitDuringPoll.WaitForExit(10000)){throw 'Inert observation did not exit naturally.'}
        if($script:fixtureNoJob){return @{last_wake=$null;timing_v1=$false;job=$null}}
        $job=if($script:fixtureJob -ceq 'do-all'){@{id=('x'*43);action='do-all';profile='FabMode';revision=7}}
             else{@{id=('x'*32);action=$script:fixtureJob;profile=$null;revision=$null}}
        return @{last_wake=$null;timing_v1=$false;job=$job}
    }
    if($Route -ceq '/device/v2/result'){
        $script:fixtureState.Quitting=$true
        if($script:fixtureV2Ready){
            $race=Enter-CafeManagedActivityFence -Root $store
            if($race){$race.Dispose();throw 'Worker released the activity fence before reporting the result.'}
        }
        $script:fixtureResult=$Body.result
        $script:fixtureState.Quitting=$true
        return @{ok=$true}
    }
    throw ('Unexpected fixture route '+$Route)
}
function Run-FixtureWorker($Managed,[bool]$ExpectedReady,[int]$ExpectedStart,[string]$ExpectedAllowed='open-steam') {
    $script:fixtureState=@{Paused=$false;Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting';LastWake=$null;
                          AdvancedBusy=$false;ManagedInFlight=$false;ReportableError=$null;ErrorDedupKey=$null}
    $script:fixtureCalls=@();$script:fixtureStarts=0;$script:fixtureResult=$null
    $signal=[pscustomobject]@{}
    $signal|Add-Member -MemberType ScriptMethod -Name WaitOne -Value {param($Millis) $script:fixtureState.Quitting=$true;return $true}
    $script:fixtureLastError=''
    Invoke-HomeAgentWork $script:fixtureState $signal $Managed
    Assert-True ($script:fixtureStarts -eq $ExpectedStart -and $script:fixtureV2Ready -eq $ExpectedReady) ('Wrong managed readiness/dispatch. Expected ready='+$ExpectedReady+' starts='+$ExpectedStart+'; got ready='+$script:fixtureV2Ready+' starts='+$script:fixtureStarts+'; '+$script:fixtureLastError)
    Assert-True (($script:fixtureCalls -join ',') -ceq '/device/v2/poll,/device/v2/result') ('Managed worker request mismatch: '+($script:fixtureCalls -join ',')+' '+$script:fixtureLastError)
    Assert-True ($script:fixtureState.LastPoll -gt 0 -and $script:fixtureState.Connection -ceq 'online') 'Maintenance poll did not record authenticated communication.'
    Assert-True (-not $script:fixtureState.ManagedInFlight) 'Worker leaked in-flight state after result.'
    if($ExpectedReady){Assert-True (($script:fixtureAllowed -join ',') -ceq $ExpectedAllowed) ('Wrong advertised actions: expected '+$ExpectedAllowed+'; actual '+($script:fixtureAllowed -join ','))}
    else{Assert-True ($script:fixtureAllowed.Count -eq 0) 'Maintenance poll sent allowed permissions.'}
}
$savedEnv=@{}
foreach($flag in @('CAFE_SCRIPT','CAFE_HOME_MANAGED_AGENT_PID','CAFE_HOME_MANAGED_NONCE','CAFE_HOME_MANAGED_VERSION')){
    $savedEnv[$flag]=[Environment]::GetEnvironmentVariable($flag)
}
try{
    $core=Join-Path $PSScriptRoot 'CafeManagedCore.psm1'
    $migration=Join-Path $PSScriptRoot 'CafeManagedMigration.psm1'
    $supervisor=Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1'
    foreach($path in @($core,$migration,$supervisor)){Import-Module $path -DisableNameChecking}
    Copy-Item -LiteralPath $core -Destination $bootstrap
    Copy-Item -LiteralPath $migration -Destination $bootstrap
    Assert-True ((Get-HomeManagedBootstrap $store).Count -eq 2 -and (Get-CafeHomeManagedBootstrap $store).Count -eq 2) 'Original source pins failed.'
    $copiedCore=Join-Path $bootstrap 'CafeManagedCore.psm1'
    $asLf=[IO.File]::ReadAllText($copiedCore).Replace(([string][char]13+[string][char]10),[string][char]10)
    [IO.File]::WriteAllText($copiedCore,$asLf.Replace([string][char]10,([string][char]13+[string][char]10)),$utf8)
    Assert-True ((Get-HomeManagedBootstrap $store).Count -eq 2) 'A verified CRLF bootstrap copy was rejected.'
    [IO.File]::AppendAllText($copiedCore,'# substituted')
    Assert-True (-not (Get-HomeManagedBootstrap $store) -and -not (Get-CafeHomeManagedBootstrap $store)) 'Substituted bootstrap code passed.'
    [IO.File]::WriteAllText($copiedCore,$asLf,$utf8)

    $public=Join-Path $store 'publisher-key.xml'
    $private=Join-Path $fixture 'disposable-key.xml'
    $rsa=[Security.Cryptography.RSACng]::new(2048)
    try{[IO.File]::WriteAllText($public,$rsa.ToXmlString($false));[IO.File]::WriteAllText($private,$rsa.ToXmlString($true))}
    finally{$rsa.Dispose()}
    $package=Join-Path $fixture 'package'
    $meta=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $package -SigningKeyPath $private -PublicKeyPath $public
    $paths=@{Root=$store;ManifestPath=(Join-Path $package 'cafe-home-runtime.manifest.json');
      SignaturePath=(Join-Path $package 'cafe-home-runtime.manifest.sig');PackagePath=(Join-Path $package 'cafe-home-runtime.zip')}
    Assert-True ((Stage-CafeManagedRelease @paths).Status -ceq 'Staged') 'Fixture package must verify independently.'
    $selection=Switch-CafeManagedRelease -Root $store -Version $meta.version -IdleCheck {$true}
    Assert-True ($selection.Status -ceq 'Activated') 'Could not stage maintenance fixture.'
    $proc=[Diagnostics.Process]::GetCurrentProcess()
    try{$started=$proc.StartTime.ToUniversalTime().Ticks;$session=$proc.SessionId}finally{$proc.Dispose()}
    $managed=@{Root=$store;Version=$meta.version;Nonce=('a'*64);Digest=(Get-HomeManagedFileDigest $selection.AgentPath);
        ProcessId=$PID;Started=$started;LaunchPath=(Join-Path $runtime 'agent-launch.json');
        HealthPath=(Join-Path $runtime ('agent-health.'+('a'*64)+'.json'));
        StopPath=(Join-Path $runtime ('agent-stop.'+('a'*64)+'.json'));
        Launcher=$selection.LauncherPath;LauncherSha256=$selection.LauncherSha256;Agent=$selection.AgentPath}
    $launch=@{schema=1;nonce=$managed.Nonce;buildVersion=$managed.Version;agentSha256=$managed.Digest;
              pid=$managed.ProcessId;processStartedUtcTicks=$managed.Started}
    [IO.File]::WriteAllText($managed.LaunchPath,(ConvertTo-Json -InputObject $launch -Compress),$utf8)
    if($session -ne 0 -and [Environment]::UserInteractive){
        $matching=New-HomeManagedContext $store $managed.Version $managed.Nonce $managed.Digest
        Assert-True ($matching -and $matching.ProcessId -eq $PID) 'Managed startup rejected its exact launch record.'
        Assert-True (-not (New-HomeManagedContext $store $managed.Version ('b'*64) $managed.Digest)) 'Managed startup accepted wrong nonce.'
    }
    $configPath=Join-Path $fixture 'CafeLauncher/HomeRemote/Device.json'
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($configPath))
    [IO.File]::WriteAllText($configPath,'{"launcher":"C:\\old\\cafe.bat","allowed":["open-steam","apply-profile"]}',$utf8)
    [IO.File]::WriteAllText((Join-Path $fixture 'CafeLauncher/DeviceSettings.json'),'{"Environment":"HomePC"}',$utf8)
    $actionsBasic=@('open-steam','open-nvidia','open-cafe','detect-pc')
    $actionsSession=@()
    $actionsAdvanced=@('apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all')
    $migrationMarker=Join-Path $store 'migration.json'
    $keyHash=(Get-FileHash -LiteralPath $public -Algorithm SHA256).Hash.ToLowerInvariant()
    Run-FixtureWorker $managed $false 0
    $now=[DateTime]::UtcNow.Ticks
    Write-HomeManagedHealth $managed $script:fixtureState $now
    $health=Read-HomeManagedRecord $managed.HealthPath
    Assert-True ($health.nonce -ceq $managed.Nonce -and $health.connected -and -not $health.ready -and -not $health.inFlight -and
       $health.lastSuccessfulPollUtcTicks -gt 0 -and $health.PSObject.Properties.Name.Count -eq 11) 'Maintenance heartbeat does not bind and report correctly.'
    [IO.File]::WriteAllText($migrationMarker,(ConvertTo-Json -InputObject ([ordered]@{schema=1;publisherKeySha256=$keyHash}) -Compress),$utf8)
    Run-FixtureWorker $managed $false 0
    Assert-True ((Confirm-CafeManagedRelease -Root $store -Version $managed.Version).Status -ceq 'Confirmed') 'Could not confirm fixture release.'
    $occupied=Enter-CafeManagedActivityFence -Root $store
    try{
        Assert-True ($occupied -and (Test-CafeHomeManagedWorkerLease $store)) 'BAT rejected a real held sharing lease.'
        Run-FixtureWorker $managed $false 0
    }finally{$occupied.Dispose()}
    Assert-True (-not (Test-CafeHomeManagedWorkerLease $store)) 'BAT accepted an idle lock file as a held lease.'
    Run-FixtureWorker $managed $true 1
    # A preview tray may check in, but a response containing work must
    # not start an app even when the Windows pairing has granted permission.
    $revokePending=Join-Path $fixture 'not-revoked'
    Run-FixtureWorker @{GitHubStartupOnly=$true;Root=$store} $false 0
    Assert-True ($script:fixtureResult -ceq 'not_ready') 'GitHub startup preview accepted a remote action.'
    $settingsPath=Join-Path $fixture 'CafeLauncher\DeviceSettings.json'
    [IO.File]::WriteAllText($settingsPath,'{"Environment":"HomePC"}',$utf8)
    $bootLease=[IO.FileStream]::new((Join-Path $store 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $agentLease=[IO.FileStream]::new($managed.Agent,'Open','Read','Read')
    $batLease=[IO.FileStream]::new($managed.Launcher,'Open','Read','Read')
    try{
        $verified=@{GitHubStartupOnly=$true;Root=$store;ProcessId=$PID;Version=$managed.Version
            Agent=$managed.Agent;Launcher=$managed.Launcher;Digest=(Get-HomeManagedFileDigest $managed.Agent)
            LauncherSha256=(Get-HomeManagedFileDigest $managed.Launcher)
            GitHubBoot=@{Status='BootRuntimeVerifiedHeld';HandoffLock=$bootLease
                Slot=@{Status='RetainedProofVerifiedHeld';Family='Home';Version=$managed.Version
                    AgentPath=$managed.Agent;LauncherPath=$managed.Launcher;Handles=@($agentLease,$batLease)
                    LauncherSha256=(Get-HomeManagedFileDigest $managed.Launcher)}}}
        Run-FixtureWorker $verified $true 1 'open-steam,open-cafe'
        # Exact runtime negative gate. Deliberately inject an inert observed
        # Process handle into an existing synthetic admitted boot, not a
        # production parent or mapped-image claim. The process exits normally.
        $inert=$null
        try{
            $psi=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'),
                '-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 5"')
            $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
            $inert=[Diagnostics.Process]::Start($psi);$null=$inert.Handle
            $verified['ParentExitObservation']=[hashtable]::Synchronized(@{Process=$inert;Id=$inert.Id;Started=$inert.StartTime.ToUniversalTime().Ticks;Exited=$false;Unavailable=$false})
            Assert-True (-not (Test-HomeObservedParentExit $verified)) 'An alive handle produced a negative observation.'
            $modal=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;ManagedInFlight=$false;AdvancedBusy=$false;LocalTrayActivityDepth=0})
            Assert-True (Enter-HomeLocalTrayActivity $verified $modal) 'An existing local tray operation was not admitted.'
            Assert-True (Enter-HomeLocalTrayActivity $verified $modal LocalCenterBusy) 'Nested local operation was not tracked.'
            $script:fixtureExitDuringPoll=$inert
            Run-FixtureWorker $verified $true 0 'open-steam,open-cafe'
            Assert-True ($script:fixtureResult -ceq 'not_ready' -and -not $script:fixtureState.Ready -and
                (Test-HomeObservedParentExit $verified)) 'Loss between poll and execution did not refuse the exact claim.'
            Assert-True ((Test-HomeLocalTrayActivity $modal) -and -not (Enter-HomeLocalTrayActivity $verified $modal) -and
                -not (Test-HomeObservedParentDrainComplete $verified $modal $true)) 'Known parent loss permitted new modal or teardown of running modal.'
            Assert-True ((Get-HomeManagedSettingsState $store $verified) -ceq 'GitHubManagedNeedsReview') 'Settings displayed stale positive Controller evidence.'
            Exit-HomeLocalTrayActivity $modal LocalCenterBusy
            Assert-True ((Test-HomeLocalTrayActivity $modal) -and -not (Test-HomeObservedParentDrainComplete $verified $modal $true)) 'Nested modal exit discarded the still-running outer operation.'
            Exit-HomeLocalTrayActivity $modal
            Assert-True (-not (Test-HomeLocalTrayActivity $modal) -and (Test-HomeObservedParentDrainComplete $verified $modal $true)) 'Finished modal did not release the negative drain fence.'
            $script:fixtureExitDuringPoll=$null
            Run-FixtureWorker $verified $false 0
            Assert-True ($script:fixtureResult -ceq 'not_ready') 'Latched loss admitted later work.'
            $drain=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting';LastWake=$null;
                AdvancedBusy=$false;ManagedInFlight=$false;ReportableError=$null;ErrorDedupKey=$null;
                CenterRequest=$null;CenterChecking=$null;CenterReceipt=$null;CenterRestart=$false;CenterUpdates=$null;
                ParentDrainUncertain=$false;LocalSettingsBusy=$false;LocalCenterBusy=$false;LocalTrayActivityDepth=0})
            foreach($key in @('ManagedInFlight','AdvancedBusy','CenterRequest','CenterChecking','CenterReceipt','CenterRestart','ParentDrainUncertain','LocalSettingsBusy','LocalCenterBusy','LocalTrayActivityDepth')){
                $drain[$key]=$true
                Assert-True (-not (Test-HomeObservedParentDrainComplete $verified $drain $true)) ('Unsafe auto-drain accepted '+$key)
                $drain[$key]=$false
            }
            Assert-True (-not (Test-HomeObservedParentDrainComplete $verified $drain $false)) 'Unconfirmed non-ready poll permitted drain.'
            Assert-True (Test-HomeObservedParentDrainComplete $verified $drain $true) 'Fully settled negative drain refused.'
            $cfg=Read-HomeConfig
            $drain.CenterReceipt=@{Id=('a'*32);Action='check-updates';Origin=$cfg.Origin;Token=$cfg.Token;Result='center_deferred'}
            $report=Get-HomeCenterPoll $verified $drain $cfg $null $true
            Assert-True ($report -and @($report.allowed).Count -eq 0 -and $report.receipt.id -ceq ('a'*32) -and
                $report.receipt.result -ceq 'center_deferred') 'Loss discarded the exact existing Center receipt or advertised a new claim.'
            $drain.CenterReceipt.Action='resume-agent';$drain.CenterReceipt.Result='center_confirmed'
            $report=Get-HomeCenterPoll $verified $drain $cfg $null $true
            Assert-True ($null -eq $report.receipt -and -not (Test-HomeObservedParentDrainComplete $verified $drain $true)) 'Lost parent fabricated ready evidence or discarded a pending confirm receipt.'
            $drain.CenterReceipt=$null
            $script:fixtureNoJob=$true
            $script:fixtureCalls=@()
            $neverWait=[pscustomobject]@{};$neverWait|Add-Member ScriptMethod WaitOne {param($ms) throw 'Safe idle parent loss failed to drain naturally.'}
            Invoke-HomeAgentWork $drain $neverWait $verified
            Assert-True (($script:fixtureCalls -join ',') -ceq '/device/v2/poll' -and -not $drain.Quitting -and -not $drain.Ready) 'Automatic drain did not use one accepted non-ready poll and natural worker return.'
            $drain.ParentDrainUncertain=$true;$script:fixtureCalls=@()
            $script:fixtureState=$drain
            $wait=[pscustomobject]@{};$wait|Add-Member ScriptMethod WaitOne {param($ms) $script:fixtureState.Quitting=$true;return $true}
            Invoke-HomeAgentWork $drain $wait $verified
            Assert-True ($drain.Quitting -and -not $drain.Ready) 'An unresolved receipt incorrectly caused natural auto-drain.'
        }finally{
            $script:fixtureExitDuringPoll=$null;$script:fixtureNoJob=$false
            $verified.Remove('ParentExitObservation')
            if($inert){try{if(-not $inert.HasExited){[void]$inert.WaitForExit(10000)}}finally{$inert.Dispose()}}
        }
        Run-FixtureWorker $verified $true 1 'open-steam,open-cafe'
        # Actual local tray dispatcher uses the existing real activity file
        # fence; substitute only the app launch and idle queries, never a real UI.
        & {
            $trayState=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;ManagedInFlight=$false;AdvancedBusy=$false;CenterRequest=$null;CenterChecking=$null;CenterReceipt=$null;CenterRestart=$false})
            $conditions=@{Allowed=$true;Game=$false;Unlocked=$true;Calls=0;RevokeAfterFence=$false;Reads=0;ClaimDuringAvailability=$false}
            function Test-HomeAgentCS2Session {return $conditions.Game}
            function Test-HomeUnlockedDesktop {return $conditions.Unlocked}
            function Read-HomeConfig {
                $conditions.Reads++
                if($conditions.ClaimDuringAvailability -and $conditions.Reads -eq 1){
                    [Threading.Monitor]::Enter($trayState.SyncRoot)
                    try{$trayState.CenterRequest=@{Id='fixture'}}finally{[Threading.Monitor]::Exit($trayState.SyncRoot)}
                }
                $allow=$conditions.Allowed -and -not ($conditions.RevokeAfterFence -and $conditions.Reads -gt 1)
                return @{Allowed=$(if($allow){@('open-cafe')}else{@('open-steam')})}
            }
            function Start-HomeGitHubOpenCafe($Managed,$ActivityFence){
                Assert-True (-not [Threading.Monitor]::IsEntered($trayState.SyncRoot)) 'Tray launch held the worker state monitor.'
                Assert-True (Test-HomeGitHubLauncherFence $Managed $ActivityFence) 'Tray launch lost the held verified activity fence.'
                $conditions.Calls++
                return 'launch_requested'
            }
            $tray=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeAgentTray'},$true).Extent.Text
            Assert-True ($tray.Contains('$openCafeItem=$menu.Items.Add(''Open Cafe'')') -and
                         $tray.Contains('$controlCenterItem=$menu.Items.Add(''Open Control Center'')') -and
                         $tray.Contains('Invoke-HomeTrayOpenCafe $Managed $state $settingsItem.Enabled')) 'Actual tray must wire the approved existing route, not an extra UI.'
            Assert-True ((Get-HomeTrayOpenCafeAvailability $verified $trayState $true) -ceq 'available') 'Verified tray Open Cafe unavailable.'
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'launch_requested' -and $conditions.Calls -eq 1) 'Local click did not request exactly one verified launch.'
            $held=Enter-HomeManagedActivity $verified
            Assert-True ($null -ne $held) 'Successful tray click did not release activity fence.'
            try{Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') 'Tray Open ignored held activity.'}finally{$held.Dispose()}
            $conditions.Game=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'blocked_cs2') 'Tray Open ignored CS2.'
            $conditions.Game=$false;$conditions.Unlocked=$false
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'not_ready') 'Tray Open ignored locked desktop.'
            $conditions.Unlocked=$true;$trayState.ManagedInFlight=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') 'Tray Open ignored active job.'
            $trayState.ManagedInFlight=$false;$trayState.AdvancedBusy=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') 'Tray Open ignored advanced job.'
            $trayState.AdvancedBusy=$false
            foreach($field in @('CenterRequest','CenterChecking','CenterReceipt')){
                $trayState[$field]=@{Id='fixture'}
                Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') ('Tray Open ignored pending '+$field)
                $trayState[$field]=$null
            }
            $trayState.CenterRestart=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') 'Tray Open ignored restart.'
            $trayState.CenterRestart=$false
            $conditions.Reads=0;$conditions.ClaimDuringAvailability=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') 'Tray Open ignored a newly claimed Center request before fencing.'
            $conditions.ClaimDuringAvailability=$false;$trayState.CenterRequest=$null
            $trayState.Quitting=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'busy') 'Tray Open ignored Quit.'
            $trayState.Quitting=$false;$trayState.Paused=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'paused') 'Tray Open bypassed Pause.'
            $trayState.Paused=$false
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $false) -ceq 'busy') 'Tray Open ignored active Settings.'
            $conditions.Allowed=$false
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'permission_missing') 'Tray Open bypassed local Open Cafe permission.'
            $conditions.Allowed=$true;$conditions.Reads=0;$conditions.RevokeAfterFence=$true
            Assert-True ((Invoke-HomeTrayOpenCafe $verified $trayState $true) -ceq 'permission_missing') 'Tray Open ignored changed permission after taking activity fence.'
            Assert-True ((Invoke-HomeTrayOpenCafe $null $trayState $true) -ceq 'route_unavailable') 'Portable tray fell back to raw launch.'
            Assert-True ($conditions.Calls -eq 1) 'Refused or stale local click dispatched a launch.'
        }
        $wrongPin=$verified.Clone()
        $wrongPin.LauncherSha256='0'*64
        Assert-True (-not (Test-HomeManagedDispatch $wrongPin -VerifyRelease)) 'Managed dispatch accepted a mismatched launcher pin.'
        $wrongPin.GitHubBoot=$verified.GitHubBoot.Clone()
        $wrongPin.GitHubBoot.Slot=$verified.GitHubBoot.Slot.Clone()
        $wrongPin.GitHubBoot.Slot.LauncherSha256=$wrongPin.LauncherSha256
        Assert-True (-not (Test-HomeManagedDispatch $wrongPin -VerifyRelease)) 'Managed dispatch accepted a pin differing from the held launcher bytes.'
        $script:fixtureJob='open-nvidia'
        & {
            function Read-HomeConfig {
                @{Origin='test-only';Token='never-used';Launcher='C:\DoesNotExist\renamed-old.bat';Allowed=@('open-steam','open-nvidia','open-cafe')}
            }
            Run-FixtureWorker $verified $true 1 'open-steam,open-nvidia,open-cafe'
            Assert-True ($script:fixtureResult -ceq 'launch_requested') 'Verified NVIDIA did not reach the paired worker.'
        }
        $script:fixtureJob='open-cafe'
        Run-FixtureWorker $verified $true 1 'open-steam,open-cafe'
        & {
            $script:fixtureVerifiedLauncher=$verified.Launcher
            $script:fixtureJob='do-all'
            function Read-HomeConfig {
                @{Origin='test-only';Token='never-used';Launcher='C:\DoesNotExist\renamed-old.bat';Allowed=@('open-steam','do-all','apply-profile','apply-graphics','play-exec','logfc')}
            }
            Run-FixtureWorker $verified $true 1 'open-steam,do-all,apply-profile,apply-graphics,play-exec,logfc'
            Assert-True ($script:fixtureResult -ceq 'partial') 'Verified Do All did not report its worker result.'
        }
        & {
            function Read-HomeConfig {
                @{Origin='test-only';Token='never-used';Launcher='C:\DoesNotExist\renamed-old.bat';Allowed=@('open-steam','do-all','apply-profile','apply-graphics','play-exec')}
            }
            Run-FixtureWorker $verified $true 0 'open-steam,apply-profile,apply-graphics,play-exec'
            Assert-True ($script:fixtureResult -ceq 'not_ready') 'Verified Do All ignored a missing local permission.'
        }
        # Exercise the real child handoff against a harmless payload, never the live launcher.
        & {
            $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeGitHubOpenCafe'},$true)
            $rootForChild=Join-Path $fixture 'CafeLauncher'
            $version='2026.12.22.2'
            $intake=Join-Path $rootForChild ('GitHubRuntimeIntake\Home\cafe-home-runtime-'+$version)
            $null=[IO.Directory]::CreateDirectory($intake)
            $payload=Join-Path $intake 'cafe.bat'
            $marker=Join-Path $intake 'fixture-ran'
            $pairSha=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash.ToLowerInvariant()
            $code=@('@echo off','# POWERSHELL_GUI',
                '& { $path=''sentinel''; $desktop=$null; $launcher=$null; if(-not (Test-CafeGitHubHomeSettingsLaunch)){exit 23} }',
                '$desktop=$null;$launcher=$null; if(-not (Test-CafeGitHubHomeSettingsLaunch)){exit 27}',
                'Add-Type -AssemblyName System.Windows.Forms',
                'function Test-FixtureDashboardResize {$script:FixtureDashboardResize=$true}',
                '$script:FixtureDashboardResize=$false;$panel=[Windows.Forms.Panel]::new()',
                'try{$panel.Add_SizeChanged({Test-FixtureDashboardResize}.GetNewClosure());$panel.Width+=1;if(-not $script:FixtureDashboardResize){exit 28}}finally{$panel.Dispose()}',
                ('$handed=Get-CafeGitHubHomeSettingsPair; if(-not $handed -or $handed.PairTag -cne '''+$pairSha+''' -or $handed.Origin -cne ''test-only''){exit 25}'),
                'if($env:CAFE_HOME_SETTINGS_PAIR_SHA -or $env:CAFE_HOME_SETTINGS_PAIR_ORIGIN){exit 26}',
                '$env:CAFE_MANAGED_LAUNCH=''0''; if((Test-CafeGitHubHomeSettingsLaunch) -or (Get-CafeGitHubHomeSettingsPair)){exit 24}',
                ('[IO.File]::WriteAllText('''+$marker.Replace("'","''")+''',''fixture'')'))
            [IO.File]::WriteAllText($payload,($code -join ([string][char]13+[char]10)),$utf8)
            $patched=$fn.Extent.Text.Replace("Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CafeLauncher'","'"+$rootForChild.Replace("'","''")+"'")
            $patched=$patched.Replace('$session -eq 0 -or -not [Environment]::UserInteractive','$false')
            $patched=$patched.Replace('[Environment]::UserInteractive -and [Threading.Thread]::CurrentThread.ApartmentState -eq ''STA'' -and','$true -and')
            $patched=$patched.Replace('$session -ne 0)','$true)')
            $patched=$patched.Replace('Get-Process cs2 -ErrorAction SilentlyContinue','@()')
            . ([scriptblock]::Create($patched))
            $psExe=Join-Path $PSHOME 'powershell.exe'
            $gui=@{Root=$store;Version=$version;LauncherSha256=(Get-HomeManagedFileDigest $payload)}
            $sessionState=@{Busy=$false;Probe=0;RevokeOnSecond=$false}
            function Test-HomeGitHubLauncherFence($Managed,$ActivityFence){
                $sessionState.Probe++
                return ($ActivityFence -is [IO.FileStream] -and $ActivityFence.CanWrite -and
                        -not ($sessionState.RevokeOnSecond -and $sessionState.Probe -gt 1))
            }
            function Test-HomeUnlockedDesktop {return $true}
            function Test-HomeAgentCS2Session {return $sessionState.Busy}
            $jobFence=Enter-HomeManagedActivity $verified
            try{
                $sessionState.Busy=$true
                Assert-True ((Start-HomeGitHubOpenCafe $gui $jobFence) -ceq 'blocked_cs2') 'Open Cafe ignored CS2.'
                $sessionState.Busy=$false
                $tampered=$gui.Clone();$tampered.LauncherSha256='0'*64
                Assert-True ((Start-HomeGitHubOpenCafe $tampered $jobFence) -ceq 'not_ready') 'Open Cafe accepted a wrong digest.'
                $sessionState.Probe=0;$sessionState.RevokeOnSecond=$true
                Assert-True ((Start-HomeGitHubOpenCafe $gui $jobFence) -ceq 'not_ready') 'Desktop launch ignored the revoked activity fence.'
                $clock=[Diagnostics.Stopwatch]::StartNew()
                do{
                    Start-Sleep -Milliseconds 50
                    $sessionLock=$null
                    try{$sessionLock=[IO.FileStream]::new((Join-Path $store 'desktop-session.lock'),'Open','ReadWrite','None')}catch [IO.IOException]{}
                }while(-not $sessionLock -and $clock.ElapsedMilliseconds -lt 4000)
                Assert-True ([bool]$sessionLock) 'Aborted child did not release its session lease.'
                $sessionLock.Dispose()
                Assert-True (-not [IO.File]::Exists($marker)) 'Aborted child ran the launcher.'
                $sessionState.RevokeOnSecond=$false
                Assert-True ((Start-HomeGitHubOpenCafe $gui $jobFence) -ceq 'launch_requested') 'Verified child handshake failed.'
                $clock.Restart()
                while(-not [IO.File]::Exists($marker) -and $clock.ElapsedMilliseconds -lt 5000){Start-Sleep -Milliseconds 50}
                Assert-True ([IO.File]::Exists($marker)) 'Verified child did not run exact payload.'

                # The globally invoked payload must not access wrapper lease
                # variables even through an explicit script scope qualifier.
                $clock.Restart();$sessionLock=$null
                do{try{$sessionLock=[IO.FileStream]::new((Join-Path $store 'desktop-session.lock'),'Open','ReadWrite','None')}catch [IO.IOException]{Start-Sleep -Milliseconds 50}}while(-not $sessionLock -and $clock.ElapsedMilliseconds -lt 4000)
                Assert-True ([bool]$sessionLock) 'Completed child did not release its session lease.'
                $sessionLock.Dispose()
                $reservedMarker=Join-Path $intake 'reserved-fixture-ran'
                $reserved=@('@echo off','# POWERSHELL_GUI','$script:__CafeTrayHeldDesktop=$null',('[IO.File]::WriteAllText('''+$reservedMarker.Replace("'","''")+''',''fixture'')'))
                [IO.File]::WriteAllText($payload,($reserved -join ([string][char]13+[char]10)),$utf8)
                $collision=$gui.Clone();$collision.LauncherSha256=Get-HomeManagedFileDigest $payload
                Assert-True ((Start-HomeGitHubOpenCafe $collision $jobFence) -ceq 'not_ready') 'Verified child admitted a reserved lease variable.'
                Assert-True (-not [IO.File]::Exists($reservedMarker)) 'Refused child ran the reserved payload.'

                $other=Join-Path $intake 'AdvancedFixture.bat'
                $advancedLines=@('@echo off','# CAFE_HOME_REMOTE_PLAY_V2','# POWERSHELL_GUI',
                    'if($env:CAFE_HOME_GITHUB_WORKER -ceq "1" -and $env:CAFE_HOME_GITHUB_STARTED -match "^\d+$" -and $env:CAFE_HOME_PLAY_V2_ACTION -ceq "do-all"){exit 54}',
                    'exit 36')
                [IO.File]::WriteAllText($other,($advancedLines -join ([string][char]13+[char]10)),$utf8)
                $script:fixtureVerifiedLauncher=$other
                foreach($name in @('Start-HomeAdvancedAction','Set-HomeManagedWorkerEnvironment','Read-HomeDoAllDetail')){
                    $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
                    . ([scriptblock]::Create($definition.Extent.Text))
                }
                function Call-Home($Origin,$Token,$Route,$Body) {
                    Assert-True ($Route -ceq '/device/v2/do-all-progress' -and $Body.id -ceq ('z'*43)) 'Unexpected managed Do All progress.'
                    return [pscustomobject]@{stop=$false;do_all_reason_v1=$true}
                }
                $request=@{id='z'*43;action='do-all';profile='FabMode';revision=7}
                $source=@{GitHubStartupOnly=$true;Root=$store;Version=$version;Launcher=$other;ProcessId=$PID;LauncherSha256=(Get-HomeManagedFileDigest $other)}
                $reason='';$steps=''
                $config=@{Origin='local-fixture';Token='unused'}
                $status=Start-HomeAdvancedAction $request $other $config ([ref]$reason) $source ([ref]$steps) $jobFence
                Assert-True ($status -ceq 'partial' -and $reason -ceq 'faceit_ac_not_connected') ('Verified advanced child handoff failed: '+$status)
                $source.LauncherSha256='0'*64
                $status=Start-HomeAdvancedAction $request $other $config ([ref]$reason) $source ([ref]$steps) $jobFence
                Assert-True ($status -ceq 'interrupted') 'Advanced worker executed a changed payload.'
            }finally{if($jobFence){$jobFence.Dispose()}}
        }
        # Idle update cannot stop a pending claim, an open game, or a paused tray.
        & {
            foreach($name in @('Enter-HomeIdleDesktopFence','Request-HomeGitHubIdleYield')){
                $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
                . ([scriptblock]::Create($fn.Extent.Text))
            }
            $conditions=@{Game=$true;Polls=0;Exits=0;FenceChecks=0}
            $v=@{Enabled=$true}
            $w=[Threading.AutoResetEvent]::new($false)
            $ctx=[pscustomobject]@{}
            $ctx|Add-Member -MemberType ScriptMethod -Name ExitThread -Value {$conditions.Exits++}
            $state=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$true;ManagedInFlight=$false;AdvancedBusy=$false;YieldForUpdate=$false})
            $boot=[pscustomobject]@{IdleUpdatePoll={$conditions.Polls++;$true}}
            $m=@{GitHubStartupOnly=$true;GitHubBoot=$boot;Root=$store}
            function Test-HomeUnlockedDesktop {$true}
            function Test-HomeAgentCS2Session {$conditions.Game}
            function Test-HomeGitHubLauncherFence($Managed,$ActivityFence){$conditions.FenceChecks++;return $ActivityFence.CanWrite}
            try{
                Request-HomeGitHubIdleYield $m $state $v $w $ctx
                Assert-True ($conditions.Polls -eq 0 -and -not $state.Quitting) 'A game did not suppress idle update.'
                $conditions.Game=$false;$state.ManagedInFlight=$true
                Request-HomeGitHubIdleYield $m $state $v $w $ctx
                Assert-True ($conditions.Polls -eq 0 -and -not $state.Quitting) 'An active job did not suppress idle update.'
                $state.ManagedInFlight=$false;$state.Paused=$true
                Request-HomeGitHubIdleYield $m $state $v $w $ctx
                Assert-True ($conditions.Polls -eq 0 -and -not $state.Quitting) 'A paused tray did not suppress idle update.'
                $state.Paused=$false
                $fence=Enter-HomeManagedActivity $m
                try{Request-HomeGitHubIdleYield $m $state $v $w $ctx}finally{$fence.Dispose()}
                Assert-True (-not $state.Quitting -and $conditions.FenceChecks -eq 0) 'The tray yielded without the exclusive activity lease.'
                Request-HomeGitHubIdleYield $m $state $v $w $ctx
                Assert-True ($state.YieldForUpdate -and $state.Quitting -and -not $state.Ready -and $conditions.Exits -eq 1 -and $conditions.FenceChecks -eq 1) 'A verified idle tray did not yield exactly once.'
            }finally{$w.Dispose()}
        }
        # Exercise the real in-process delegate with a harmless discovery stub.
        & {
            $actionFn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeAction'},$true)
            . ([scriptblock]::Create($actionFn.Extent.Text))
            function Invoke-HomeSteamFastPath {param($Action) if($Action -ceq 'detect-pc'){return 'detected_steam'}}
            $jobFence=Enter-HomeManagedActivity $verified
            try{
                Assert-True ((Start-HomeAction 'detect-pc' $verified.Launcher $verified $jobFence ('x'*32)) -ceq 'detected_steam') 'Verified Steam fast path did not run.'
                Assert-True ((Start-HomeAction 'open-steam' $verified.Launcher $verified $jobFence ('x'*32)) -ceq 'not_ready') 'No Steam discovery fell back to a launcher.'
                Assert-True ((Start-HomeAction 'detect-pc' $verified.Launcher $verified $null ('x'*32)) -ceq 'not_ready') 'Verified Steam dispatched without the activity fence.'
            }finally{if($jobFence){$jobFence.Dispose()}}
        }
        & {
            $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeVerifiedNvidiaPanel'},$true)
            . ([scriptblock]::Create($fn.Extent.Text))
            $appId='NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIACorp.NVIDIAControlPanel'
            $panel=@{Launches=0;Checks=0;BusyAt=0;Unlocked=$true;Ids=@($appId);DesktopInstall=$false}
            function Test-HomeAgentCS2Session { $panel.Checks++; return ($panel.BusyAt -gt 0 -and $panel.Checks -ge $panel.BusyAt) }
            function Test-HomeUnlockedDesktop { $panel.Unlocked }
            function Test-HomeManagedSafeItem($Path) {
                return ($Path -like '*\explorer.exe' -or ($panel.DesktopInstall -and $Path -like '*\Control Panel Client\nvcplui.exe'))
            }
            function Get-StartApps { foreach($name in $panel.Ids){[pscustomobject]@{Name='NVIDIA Control Panel';AppID=$name}} }
            function Start-Process($FilePath,$ArgumentList) {
                if($panel.DesktopInstall){
                    Assert-True ($FilePath -like '*\Control Panel Client\nvcplui.exe' -and -not $ArgumentList) 'Used an unexpected desktop executable.'
                }else{
                    Assert-True ($FilePath -ieq (Join-Path ([Environment]::GetFolderPath('Windows')) 'explorer.exe') -and
                        $ArgumentList -ceq ('shell:AppsFolder\'+$appId)) 'Used an unexpected Store entry.'
                }
                $panel.Launches++
            }
            Assert-True ((Start-HomeVerifiedNvidiaPanel) -ceq 'launch_requested' -and $panel.Launches -eq 1) 'Exact Store app did not launch.'
            $panel.DesktopInstall=$true
            Assert-True ((Start-HomeVerifiedNvidiaPanel) -ceq 'launch_requested' -and $panel.Launches -eq 2) 'Fixed desktop application did not launch.'
            $panel.DesktopInstall=$false
            $panel.Ids=@('Fake.ControlPanel!Example')
            Assert-True ((Start-HomeVerifiedNvidiaPanel) -ceq 'not_found') 'Accepted a similarly named Start app.'
            $panel.Ids=@($appId)
            $panel.Unlocked=$false
            Assert-True ((Start-HomeVerifiedNvidiaPanel) -ceq 'not_ready') 'Launched while desktop was locked.'
            $panel.Unlocked=$true
            $panel.BusyAt=$panel.Checks+2
            Assert-True ((Start-HomeVerifiedNvidiaPanel) -ceq 'blocked_cs2' -and $panel.Launches -eq 2) 'Lost the CS2 check after app discovery.'
        }
        # Full preview loop using a disposable request/response harness. The
        # two effectful handlers are local stubs; no game or PC is touched.
        & {
            foreach($fn in @('Test-HomeCS2SessionJob','Clear-HomeCS2ForceTarget')){
                $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
                . ([scriptblock]::Create($definition.Extent.Text))
            }
            $actionsSession=@('close-cs2','end-cs2','shutdown-pc')
            function Test-HomeUnlockedDesktop {$scenario.Unlocked}
            function Get-HomeShutdownCS2State {$scenario.CS2}
            function Read-HomeConfig {
                @{Origin='fixture';Token='unused';Launcher='C:\never-used\cafe.bat';Allowed=$scenario.Permissions}
            }
            function Start-HomeCS2SessionAction($Job,$Config,$State,$Force) {
                if($Job.action -cne 'close-cs2' -or -not $State.ManagedInFlight){throw 'Unexpected game action'}
                $scenario.Dispatched++
                'cs2_already_closed'
            }
            function Start-HomeShutdownAction($Job,$Config,$State,$Attempted) {
                if($Job.action -cne 'shutdown-pc' -or -not $State.ManagedInFlight){throw 'Unexpected PC action'}
                $scenario.Dispatched++
                'shutdown_requested'
            }
            function Call-Home($Origin,$Token,$Route,$Body) {
                switch -CaseSensitive ($Route) {
                    '/device/v2/poll' {
                        $scenario.Polls++
                        $scenario.Advertised=@($Body.allowed)
                        if($scenario.Polls -eq 1){
                            Assert-True ($scenario.Advertised.Count -eq 0) 'Session controls were advertised before negotiation.'
                            return @{last_wake=$null;job=$null;session_controls_v1=$scenario.Negotiate;shutdown_v1=$scenario.Negotiate}
                        }
                        if($scenario.RevokeAfterPoll){$scenario.Permissions=@()}
                        return @{last_wake=$null;job=@{id=('x'*43);action=$scenario.Action;profile=$null;revision=$null};
                            session_controls_v1=$scenario.Negotiate;shutdown_v1=$scenario.Negotiate;timing_v1=$false}
                    }
                    '/device/v2/result' {
                        $race=Enter-HomeManagedActivity $verified
                        if($race){$race.Dispose();throw 'PC/game action released the activity lease before result.'}
                        $scenario.Result=$Body.result
                        $state.Quitting=$true
                        return @{ok=$true}
                    }
                    default {throw 'Unexpected test endpoint.'}
                }
            }
            foreach($case in @(
                @{Action='close-cs2';Negotiate=$true;Unlocked=$true;CS2='running';Advertised='close-cs2,end-cs2';Result='cs2_already_closed'},
                @{Action='shutdown-pc';Negotiate=$true;Unlocked=$true;CS2='closed';Advertised='close-cs2,end-cs2,shutdown-pc';Result='shutdown_requested'},
                @{Action='shutdown-pc';Negotiate=$true;Unlocked=$true;CS2='unknown';Advertised='close-cs2,end-cs2';Result='not_ready'},
                @{Action='close-cs2';Negotiate=$true;Unlocked=$false;CS2='closed';Advertised='';Result='not_ready'},
                @{Action='close-cs2';Negotiate=$false;Unlocked=$true;CS2='closed';Advertised='';Result='not_ready'},
                @{Action='close-cs2';Negotiate=$true;Unlocked=$true;CS2='closed';Advertised='close-cs2,end-cs2,shutdown-pc';Result='not_ready';Revoked=$true}
            )){
                $scenario=@{Action=$case.Action;Negotiate=$case.Negotiate;Unlocked=$case.Unlocked;CS2=$case.CS2;
                    Polls=0;Dispatched=0;Advertised=@();Result='';Permissions=$actionsSession;RevokeAfterPoll=$case['Revoked']}
                $state=@{Paused=$false;Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting';LastWake=$null;
                    AdvancedBusy=$false;ManagedInFlight=$false;ReportableError=$null;ErrorDedupKey=$null}
                $signal=[pscustomobject]@{}
                $signal|Add-Member -MemberType ScriptMethod -Name WaitOne -Value {
                    param($Millis)
                    if($scenario.Polls -ge 2){$state.Quitting=$true}
                    return $true
                }
                Invoke-HomeAgentWork $state $signal $verified
                Assert-True ($scenario.Polls -eq 2 -and ($scenario.Advertised -join ',') -ceq $case.Advertised -and
                    $scenario.Result -ceq $case.Result -and $scenario.Dispatched -eq [int]($case.Result -cne 'not_ready')) (
                    "Verified session policy mismatch: $($case.Action), $($scenario.Advertised -join ','), $($scenario.Result), $script:fixtureLastError")
            }
        }
        $batLease.Dispose()
        $script:fixtureJob='open-steam'
$script:fixtureExitDuringPoll=$null
$script:fixtureNoJob=$false
        Run-FixtureWorker $verified $false 0
    }finally{$agentLease.Dispose();$batLease.Dispose();$bootLease.Dispose()}
    $script:fixtureJob='open-cafe'
    Run-FixtureWorker $managed $true 0
    Assert-True ($script:fixtureResult -ceq 'not_ready') 'Unwired GUI action was dispatched.'
    $managed.OpenCafeEnabled=$true
    Run-FixtureWorker $managed $true 1 'open-steam,open-cafe'
    Assert-True ($script:fixtureResult -ceq 'launch_requested') 'Verified optional Open Cafe did not go through the job worker.'
    $managed.OpenCafeEnabled=$false

    # BAT worker can use only a verified managed delegation; this unit fixture
    # stubs creator identity while exercising its original consent comparison.
    function Test-CafeHomeManagedWorkerBinding {$true}
    $env:CAFE_SCRIPT=$managed.Launcher
    $env:CAFE_HOME_MANAGED_VERSION=$managed.Version
    $env:CAFE_HOME_MANAGED_NONCE=$managed.Nonce
    $env:CAFE_HOME_MANAGED_AGENT_PID=[string]$managed.ProcessId
    Assert-True (Test-CafeHomePlayConfiguration 'apply-profile') 'Managed worker could not apply an opted-in profile without changing pairing.'
    Assert-True (-not (Test-CafeHomePlayConfiguration 'apply-graphics')) 'Managed worker bypassed local permissions.'
    function Test-CafeHomeManagedWorkerBinding {$false}
    Assert-True (-not (Test-CafeHomePlayConfiguration 'apply-profile')) 'Managed worker fell back to an unverified path.'
    foreach($flag in @('CAFE_HOME_MANAGED_VERSION','CAFE_HOME_MANAGED_NONCE','CAFE_HOME_MANAGED_AGENT_PID')){[Environment]::SetEnvironmentVariable($flag,$null)}

    $stop=@{};foreach($k in $launch.Keys){$stop[$k]=$launch[$k]}
    $stop.requestId='1'*64
    $stop.requestedUtcTicks=[DateTime]::UtcNow.AddMinutes(-2).Ticks
    [IO.File]::WriteAllText($managed.StopPath,(ConvertTo-Json -InputObject $stop -Compress),$utf8)
    Assert-True (-not (Test-HomeManagedStop $managed ([DateTime]::UtcNow.Ticks))) 'Stale stop record was accepted.'
    $stop.requestedUtcTicks=[DateTime]::UtcNow.Ticks
    $stop.nonce='b'*64
    [IO.File]::WriteAllText($managed.StopPath,(ConvertTo-Json -InputObject $stop -Compress),$utf8)
    Assert-True (-not (Test-HomeManagedStop $managed ([DateTime]::UtcNow.Ticks))) 'Foreign stop record was accepted.'
    $stop.nonce=$managed.Nonce
    [IO.File]::WriteAllText($managed.StopPath,(ConvertTo-Json -InputObject $stop -Compress),$utf8)
    Assert-True (Test-HomeManagedStop $managed ([DateTime]::UtcNow.Ticks)) 'Matching stop record was rejected.'
    $script:fixtureCalls=@()
    $script:fixtureState.Quitting=$false
    $script:fixtureState.Quitting=$true
    Assert-True (-not (Confirm-HomeManagedStop $managed $script:fixtureState)) 'Manual Quit accepted an update stop acknowledgment.'
    Assert-True (-not [IO.File]::Exists($managed.StopPath+'.ack')) 'Manual Quit wrote an acknowledgment.'
    $script:fixtureState.Quitting=$false
    Invoke-HomeAgentWork $script:fixtureState $null $managed
    $ack=Read-HomeManagedRecord ($managed.StopPath+'.ack')
    Assert-True ($ack.requestId -ceq $stop.requestId -and $ack.pid -eq $managed.ProcessId) 'Maintenance stop did not acknowledge the exact request.'
    Assert-True ($script:fixtureCalls.Count -eq 0) 'Maintenance stop sent an extra poll.'
    Assert-True ((Get-Content -LiteralPath $configPath -Raw).StartsWith('{"launcher":"C:\\old\\cafe.bat"')) 'Managed work changed pairing.'
    'PASS: managed heartbeat without dispatch, verified bootstrap pins, exclusive claim-to-result fence, signed confirmed path and fresh stop.'
}finally{
    $env:LOCALAPPDATA=$previousLocal
    foreach($flag in $savedEnv.Keys){[Environment]::SetEnvironmentVariable($flag,$savedEnv[$flag])}
    $path=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($path -and $path.Name -ceq $name -and $path.Parent.FullName.TrimEnd('\','/') -ieq $base -and
       ($path.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $path.FullName -Recurse -Force}
}
