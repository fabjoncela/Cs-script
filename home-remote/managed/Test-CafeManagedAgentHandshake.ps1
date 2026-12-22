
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
  'Send-HomeAgentReceipt','Send-HomeAgentResult','Test-HomeV2JobFields')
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
function Test-HomeMode {$true}
function Read-HomeConfig {@{Origin='test-only';Token='never-used';Launcher='C:\DoesNotExist\renamed-old.bat';Allowed=@('open-steam','open-cafe')}}
function Test-HomeRemoteLauncherPath {throw 'This fixture should not probe advanced paths.'}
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
function Call-Home($Origin,$Token,$Route,$Body) {
    $script:fixtureCalls+=@($Route)
    if($Route -ceq '/device/v2/poll'){
        $script:fixtureV2Ready=$Body.ready
        $script:fixtureAllowed=@($Body.allowed)
        return @{last_wake=$null;timing_v1=$false;job=@{id=('x'*32);action=$script:fixtureJob;profile=$null;revision=$null}}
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
    if($ExpectedReady){Assert-True (($script:fixtureAllowed -join ',') -ceq $ExpectedAllowed) 'Unwired GUI action is advertised.'}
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
        Run-FixtureWorker $verified $true 1 'open-steam'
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
            Run-FixtureWorker $verified $true 1 'open-steam,open-nvidia'
            Assert-True ($script:fixtureResult -ceq 'launch_requested') 'Verified NVIDIA did not reach the paired worker.'
        }
        $script:fixtureJob='open-cafe'
        Run-FixtureWorker $verified $true 0 'open-steam'
        Assert-True ($script:fixtureResult -ceq 'not_ready') 'An unwired launcher-backed action bypassed the GitHub allowlist.'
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
