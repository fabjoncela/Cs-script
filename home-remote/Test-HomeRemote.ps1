# Portable parser and worker tests. Does not change registry, start a real app,
# contact a dashboard, or require a Windows desktop.
$ErrorActionPreference='Stop'
class HomeRemoteFixtureHttpError : Exception {
    [object]$Response
    HomeRemoteFixtureHttpError([int]$code) : base('fixture response') {
        $this.Response=@{StatusCode=$code}
    }
}
$base=Split-Path -Parent $PSScriptRoot
$launcher=Join-Path $base 'cafe.bat'
$raw=[IO.File]::ReadAllText($launcher)
$source=($raw -split '(?m)^# POWERSHELL_GUI\r?\n',2)[1]
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join "`n")}
$agent=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$agentAst=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join "`n")}
$worker=$ast.Find({param($n)
    $n -is [Management.Automation.Language.IfStatementAst] -and
    $n.Clauses[0].Item1.Extent.Text -ceq '$env:CAFE_HOME_ACTION'
},$false)
if(-not $worker){throw 'Missing Home worker.'}
$hash=(Get-FileHash -LiteralPath $agent -Algorithm SHA256).Hash
if(-not $raw.Contains($hash.ToLowerInvariant())){throw 'Package hash mismatch.'}

$tmp=Join-Path ([IO.Path]::GetTempPath()) ('cafe-home-test-'+[guid]::NewGuid().ToString('N'))
$saved=@{}
foreach($key in @('LOCALAPPDATA','CAFE_HOME_ACTION','CAFE_WEB_ACTION','CAFE_HOME_FIXTURE_CS2','CAFE_HOME_FIXTURE_NVIDIA')){$saved[$key]=[Environment]::GetEnvironmentVariable($key)}
function Assert-Result($Expected,[string]$Action) {
    $env:CAFE_HOME_ACTION=$Action
    & (Join-Path $PSHOME $(if($PSVersionTable.PSEdition -eq 'Desktop'){'powershell.exe'}elseif($env:OS -eq 'Windows_NT'){'pwsh.exe'}else{'pwsh'})) -NoProfile -File (Join-Path $tmp 'Worker.ps1')
    if($LASTEXITCODE -ne $Expected){throw "Expected $Expected, got $LASTEXITCODE for $Action."}
}
try{
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $remote=Join-Path $tmp 'CafeLauncher/HomeRemote'
    New-Item -ItemType Directory -Path $remote -Force | Out-Null
    $agentAst=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
    $logFn=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Write-HomeRemoteLog'
    },$true)
    if(-not $logFn){throw 'Missing Home Remote action logger.'}
    . ([ScriptBlock]::Create($logFn.Extent.Text))
    $savedTemp=@{TEMP=$env:TEMP;TMP=$env:TMP;TMPDIR=$env:TMPDIR}
    $env:TEMP=$tmp; $env:TMP=$tmp; $env:TMPDIR=$tmp
    try{
        Write-HomeRemoteLog 'open-steam' 'launch_requested' 42
        Write-HomeRemoteLog 'detect-pc' 'detected_steam' 123
        Write-HomeRemoteLog "unexpected`nunsafe" 'failed' 0
        Write-HomeRemoteLog 'open-nvidia' 'unexpected-response' 0
        $logged=@(Get-Content -LiteralPath (Join-Path $tmp 'CafeLauncher.log'))
        if($logged.Count -ne 2 -or $logged[0] -cnotmatch '\[remote\] Open Steam: launch requested \(42 ms\)$' -or
           $logged[1] -cnotmatch '\[remote\] Detect PC: Steam detected \(123 ms\)$'){throw 'Unexpected local Home Remote log.'}
    }finally{
        foreach($key in $savedTemp.Keys){[Environment]::SetEnvironmentVariable($key,$savedTemp[$key])}
    }
    $env:LOCALAPPDATA=$tmp
    $env:CAFE_WEB_ACTION=$null
    $env:CAFE_HOME_FIXTURE_CS2=$null
    $env:CAFE_HOME_FIXTURE_NVIDIA=$null
    # Tray tests run the actual worker with local stubs: no Windows desktop,
    # credentials, network, scheduled task, or real process is used.
    # File.Replace needs a true null backup path under Windows PowerShell.
    $snapshotFn=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Write-HomeAgentSnapshot'
    },$true)
    if(-not $snapshotFn){throw 'Missing tray status writer.'}
    . ([scriptblock]::Create($snapshotFn.Extent.Text))
    $agentStatusPath=Join-Path $remote 'AgentStatus.test.json'
    Write-HomeAgentSnapshot @{connection='starting';lastPoll=0}
    Write-HomeAgentSnapshot @{connection='connected';lastPoll=123}
    $snapshot=Get-Content -LiteralPath $agentStatusPath -Raw | ConvertFrom-Json
    if($snapshot.connection -cne 'connected' -or $snapshot.lastPoll -ne 123){
        throw 'The tray status snapshot must update after its first write.'
    }

    $needed=@('Get-HomeAgentArguments','Get-HomeAgentTaskDigest','Get-HomeAgentSummary',
              'Test-HomeAgentDispatchAllowed','Send-HomeAgentResult','Invoke-HomeAgentWork',
              'ConvertTo-HomeWakeSummary','Format-HomeWakeSummary')
    foreach($name in $needed){
        $fn=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not $fn){throw "Missing tray function $name."}
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    $wakeUnix=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $wireWake=@{at=($wakeUnix-5);status='reachable';peer='private-fixture';secret='never-copy-fixture'}
    $summary=ConvertTo-HomeWakeSummary $wireWake $wakeUnix
    if((-not $summary) -or ($summary.status -cne 'reachable') -or
       (($summary.PSObject.Properties.Name | Sort-Object) -join ',') -cne 'at,status'){
        throw 'Only the fixed wake history fields can be copied from a poll.'
    }
    foreach($bad in @(
        @{at=($wakeUnix+301);status='reachable'},
        @{at=1000;status='reachable'},
        @{at=([string]$wakeUnix);status='reachable'},
        @{at=$wakeUnix;status='Windows signed in'},
        @{at=$wakeUnix;status=@('reachable','unknown')}
    )){
        if(ConvertTo-HomeWakeSummary $bad $wakeUnix){throw 'Invalid wake summary accepted.'}
    }
    $wakeText=Format-HomeWakeSummary $wireWake $wakeUnix
    if($wakeText -cnotlike 'Last power-on check: *Tailscale reachability confirmed (not Windows sign-in).' -or
       (Format-HomeWakeSummary $null $wakeUnix) -cne 'Last power-on check: not reported by the agent yet.'){
        throw 'Wake history must stay separate from live Windows sign-in status.'
    }

    $hashValue='a'*64
    $startupArgs=Get-HomeAgentArguments $hashValue
    $legacyArgs=Get-HomeAgentArguments $hashValue -Legacy
    if((Get-HomeAgentTaskDigest $startupArgs) -cne $hashValue -or
       (Get-HomeAgentTaskDigest $legacyArgs) -cne $hashValue -or
       (Get-HomeAgentTaskDigest ($startupArgs+' extra'))){throw 'Startup verifier did not distinguish the canonical command.'}
    if($startupArgs -cnotmatch ' -STA ' -or $legacyArgs -cmatch ' -STA '){throw 'Agent startup must select STA only in the tray version.'}
    $startFn=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeAgent'},$true)
    if(-not $startFn -or $startFn.Extent.Text -match 'device/(enroll|revoke)|Call-Home'){
        throw 'Explicit Start must not pair, unpair, or call the dashboard.'
    }
    $now=[DateTime]::UtcNow.Ticks
    $status=@{updated=$now;lastPoll=$now;paused=$true;connection='online';ready=$false}
    # A tray timer may tick inside the modal Settings scope, whose labels are unrelated.
    $refreshFn=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Update-HomeRemoteTrayStatus'
    },$true)
    if(-not $refreshFn){throw 'Missing explicit tray status refresh.'}
    . ([scriptblock]::Create($refreshFn.Extent.Text))
    $label='Unrelated Settings label'
    $view=@{Status=[pscustomobject]@{Text=''};Pause=[pscustomobject]@{Text=''};Icon=[pscustomobject]@{Text=''}}
    $current=[DateTime]::UtcNow.Ticks
    $tick=@{LastText='';LastWrite=[long]0;LastWakeKey=''}
    Update-HomeRemoteTrayStatus $view @{LastPoll=$current;Paused=$true;Connection='online';Ready=$false;LastWake=$wireWake} $current $tick
    $written=Get-Content -LiteralPath $agentStatusPath -Raw | ConvertFrom-Json
    if(($written.lastWake.status -cne 'reachable') -or
       (($written.lastWake.PSObject.Properties.Name | Sort-Object) -join ',') -cne 'at,status'){
        throw 'The local snapshot must contain only the validated wake history.'
    }
    if($view.Status.Text -cne 'Agent paused; dashboard connected' -or $view.Pause.Text -cne 'Resume' -or
        $view.Icon.Text -cne ("Caf$([char]0x00e9) Home Agent: "+$view.Status.Text) -or $label -cne 'Unrelated Settings label'){
        throw 'Tray status must update only the supplied tray controls.'
    }

    if((Get-HomeAgentSummary $status $true $now) -cne 'Agent paused; dashboard connected' -or
       (Get-HomeAgentSummary $status $false $now) -cne 'Agent not running'){
        throw 'Live paused and stopped statuses must remain distinct.'
    }
    $status.paused=$false
    $status.ready=$true
    $status.lastPoll=$now-[TimeSpan]::FromSeconds(15).Ticks
    if((Get-HomeAgentSummary $status $true $now) -cne 'Agent running; no recent dashboard check-in'){
        throw 'An old check-in must not be reported as connected.'
    }
    $status.updated=$now-[TimeSpan]::FromSeconds(10).Ticks
    if((Get-HomeAgentSummary $status $true $now) -cne 'Agent running; local status is stale'){
        throw 'A stale local snapshot must not present old readiness as current.'
    }

    $configPath=Join-Path $remote 'TrayFixture.json'
    New-Item -ItemType File -Path $configPath | Out-Null
    function Test-HomeMode {$true}
    function Read-HomeConfig {@{Launcher=$configPath;Origin='test-only';Token='never-used';Allowed=@('open-steam')}}
    $agentActionFn=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeAction'
    },$true)
    . ([scriptblock]::Create($agentActionFn.Extent.Text))
    foreach($functionName in @('Test-HomeRemoteLauncherName','Test-HomeRemoteLauncherPath')){
        $matcher=$agentAst.Find({param($n)
            $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $functionName
        },$true)
        if(-not $matcher){throw "Missing launcher path validator: $functionName"}
        . ([scriptblock]::Create($matcher.Extent.Text))
    }
    if(-not (Test-HomeRemoteLauncherName 'C:\Users\Example\Desktop\cafev16.bat') -or
       (Test-HomeRemoteLauncherName '\\server\apps\cafe.bat') -or
       (Test-HomeRemoteLauncherName 'C:\Apps\untrusted&command.bat') -or
       (Test-HomeRemoteLauncherName 'C:\Apps\other.exe')){
        throw 'Renamed launchers must still use a safe local batch path.'
    }
    if([IO.Path]::DirectorySeparatorChar -eq '\'){
        $renamed=Join-Path $tmp 'cafev16.bat'
        $unrelated=Join-Path $tmp 'unrelated.bat'
        Copy-Item -LiteralPath $launcher -Destination $renamed
        [IO.File]::WriteAllText($unrelated,'@echo off')
        if(-not (Test-HomeRemoteLauncherPath $renamed) -or (Test-HomeRemoteLauncherPath $unrelated)){
            throw 'Accept a renamed Café launcher, but reject unrelated local batch files.'
        }
    }
    function Test-HomeRemoteLauncherPath([string]$Path) { return (Test-Path -LiteralPath $Path -PathType Leaf) }
    function Test-HomeAgentCS2Session {$true}
    # Deliberately point the agent to the old paired launcher path. The agent guard
    # must return before booting that worker, which might not have a CS2 check.
    if((Start-HomeAction 'open-steam' $launcher) -cne 'blocked_cs2' -or
       (Start-HomeAction 'open-nvidia' $launcher) -cne 'blocked_cs2'){
        throw 'The agent did not guard a paired legacy launcher during CS2.'
    }
    $trayUi=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeAgentTray'
    },$true)
    $settingsUi=$agentAst.FindAll({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'
    },$true)
    if($settingsUi.Count -ne 1 -or
       -not $trayUi.Extent.Text.Contains('Show-HomeRemoteSettings $launcher') -or
       -not $trayUi.Extent.Text.Contains('Get-HomeRemoteConfiguredLauncher') -or
       -not $settingsUi[0].Extent.Text.Contains('Unpair PC')){
        throw 'The tray must open the same Settings dialog with its existing Unpair action.'
    }
    function Write-HomeRemoteLog {}
    function Start-HomeAction {
        $script:trayLaunches++
        return 'launch_requested'
    }
    function Call-Home($Origin,$Token,$Route,$Body) {
        if($Route -ceq '/device/poll'){
            $script:trayPollCount++
            if($script:trayPollCount -eq 1){
                $script:trayReady=$Body.ready
                if($script:trayPauseInFlight){$script:trayState.Paused=$true}
                $reply=@{job=@{id=('x'*32);action='open-steam'}}
                if($script:trayWakeFromDashboard){$reply.last_wake=$script:trayWakeFromDashboard}
                return $reply
            }
            $script:trayQuitReady=$Body.ready
        }elseif($Route -ceq '/device/result'){
            $script:trayResult=$Body.result
            if($script:fixtureProtocolTest){
                $script:fixtureResults+=@($Body.result)
                $script:fixtureIds+=@($Body.id)
                if($Body.result -ceq 'blocked_cs2' -and $script:fixtureFailure){
                    throw [HomeRemoteFixtureHttpError]::new($script:fixtureFailure)
                }
            }else{$script:trayState.Quitting=$true}
        }else{throw "Unexpected tray route: $Route"}
    }
    $script:fixtureProtocolTest=$true
    $fixtureConfig=@{Origin='test-only';Token='never-used'}
    $fixtureId='z'*32
    foreach($code in @(0,400,401)){
        $script:fixtureFailure=$code
        $script:fixtureResults=@()
        $script:fixtureIds=@()
        $thrown=$false
        try{Send-HomeAgentResult $fixtureConfig $fixtureId 'blocked_cs2'}
        catch{$thrown=$true}
        $expected=if($code -eq 400){'blocked_cs2,not_ready'}else{'blocked_cs2'}
        if(($script:fixtureResults -join ',') -cne $expected -or $thrown -ne ($code -eq 401) -or
           @($script:fixtureIds | Where-Object {$_ -cne $fixtureId}).Count -ne 0){
            throw "Invalid blocked-CS2 compatibility reply for HTTP $code."
        }
    }
    $script:fixtureProtocolTest=$false
    $signal=[Threading.AutoResetEvent]::new($false)
    try{
        foreach($case in @('paused','resumed','pause-while-waiting')){
            $script:trayState=@{Paused=$case -ceq 'paused';Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting'}
            $script:trayPauseInFlight=($case -ceq 'pause-while-waiting')
            $script:trayPollCount=0
            $script:trayLaunches=0
            $script:trayReady=$null
            $script:trayQuitReady=$null
            $script:trayResult=$null
            $script:trayWakeFromDashboard=if($case -ceq 'resumed'){$wireWake}else{$null}
            Invoke-HomeAgentWork $script:trayState $signal
            if($case -ceq 'resumed'){
                if($script:trayState.LastWake.status -cne 'reachable' -or
                   (($script:trayState.LastWake.PSObject.Properties.Name | Sort-Object) -join ',') -cne 'at,status'){
                    throw 'The agent did not carry only the safe poll history into its state.'
                }
            }elseif($null -ne $script:trayState.LastWake){throw 'An old server must not invent wake history.'}
            if($script:trayPollCount -ne 2 -or $script:trayQuitReady -ne $false){throw "Quit status failed ($case)."}
            if($case -ceq 'resumed'){
                if($script:trayLaunches -ne 1 -or $script:trayResult -cne 'launch_requested' -or $script:trayReady -ne $true){
                    throw 'Resume must restore the allowlisted launch.'
                }
            }elseif($script:trayLaunches -ne 0 -or $script:trayResult -cne 'not_ready'){
                throw "A paused asset was launched ($case)."
            }
            if($case -ceq 'paused' -and $script:trayReady -ne $false){throw 'Paused heartbeat must not advertise readiness.'}
        }
    }finally{$signal.Dispose()}
    $fixture=@'
function Get-SteamExecutable { 'fake steam' }
function Get-PCDiagnostics { param([switch]$AsObject); @{Steam=@{Status='DETECTED'}} }
function Test-CafeHomeCS2Session { $env:CAFE_HOME_FIXTURE_CS2 -eq 'yes' }
function Open-NvidiaControlPanel {
    param([switch]$ReturnStatus,[switch]$HomeRemoteGamingGuard)
    if($HomeRemoteGamingGuard -and $env:CAFE_HOME_FIXTURE_CS2 -eq 'starts-during-launch'){return 'blocked_cs2'}
    return ($env:CAFE_HOME_FIXTURE_NVIDIA -eq 'yes')
}
function Start-Process { param($FilePath); if($FilePath -cne 'fake steam'){throw 'Unexpected launch'} }
'@
    Set-Content -LiteralPath (Join-Path $tmp 'Worker.ps1') -Value ($fixture+"`n"+$worker.Extent.Text)
    $device=Join-Path $tmp 'CafeLauncher/DeviceSettings.json'
    Set-Content -LiteralPath $device -Value '{"Environment":"HomePC"}'
    Assert-Result 25 'open-steam' # not paired
    Set-Content -LiteralPath (Join-Path $remote 'Device.json') -Value '{}'
    Set-Content -LiteralPath $device -Value '{"Environment":"InternetCafe"}'
    Assert-Result 25 'open-steam'
    Set-Content -LiteralPath $device -Value '{"Environment":"HomePC"}'
    Assert-Result 20 'open-steam'
    Assert-Result 21 'open-nvidia'
    $env:CAFE_HOME_FIXTURE_NVIDIA='yes'
    Assert-Result 20 'open-nvidia'
    Assert-Result 22 'detect-pc'
    $env:CAFE_HOME_FIXTURE_CS2='yes'
    Assert-Result 26 'open-steam'
    Assert-Result 26 'open-nvidia'
    Assert-Result 22 'detect-pc'
    $env:CAFE_HOME_FIXTURE_CS2='starts-during-launch'
    Assert-Result 26 'open-nvidia'
    $env:CAFE_HOME_FIXTURE_CS2=$null
    Assert-Result 24 'other-action'
    $env:CAFE_WEB_ACTION='detect-pc'
    Assert-Result 24 'open-steam'
}finally{
    foreach($key in $saved.Keys){[Environment]::SetEnvironmentVariable($key,$saved[$key])}
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host 'Home Remote PowerShell checks passed.'
exit 0
