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

    $needed=@('Get-HomeAgentArguments','Get-HomeStagedAgentArguments','Get-HomeAgentTaskIdentity','Get-HomeAgentTaskDigest','Get-HomeAgentSummary','Get-HomeAgentConnectionFreshness',
              'Test-HomeAgentDispatchAllowed','Send-HomeAgentReceipt','Send-HomeAgentResult','Invoke-HomeAgentWork',
              'ConvertTo-HomeWakeSummary','Format-HomeWakeSummary','Get-HomeAdvertisedActions','Invoke-HomeAgentPoll',
              'Test-HomeAdvancedJob','Test-HomeV2JobFields','Start-HomeAdvancedAction','Save-HomeRemoteAllowed','Set-CafeHomeAgentError')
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
        $view.Icon.Text -cne ("Cafe Home Agent: "+$view.Status.Text) -or $label -cne 'Unrelated Settings label'){
        throw 'Tray status must update only the supplied tray controls.'
    }


    # Source-only update display tests use in-memory trial witness and
    # inert controls. No controller call, process, network or tray opened.
    foreach($name in 'Test-HomeCafeUpdateWitness','Test-HomeCafeUpdateReadiness','Get-HomeCafeUpdateBusy','Get-HomeCafePendingUpdatePhase','Get-HomeCafeUpdateMenuGate','Get-HomeCafeUpdateDisplay','Update-HomeCafeUpdateTrayLabel','Set-HomeTrayOpenCafeMenuItem'){
        $fn=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not $fn){throw 'Missing local update display helper'}
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    $build='a'*12
    $confirmed=[long]($now-[TimeSpan]::FromSeconds(1).Ticks)
    $witness=@{ConfirmedAt=$confirmed;Build=$build}
    $record=@{packageBuild=$build;updated=$now;lastPoll=$now;ready=$true;paused=$false;advancedBusy=$false;connection='online'}
    if((Get-HomeCafeUpdateDisplay $null $record $now 1 $false) -or
       (Get-HomeCafeUpdateDisplay @{} $record $now 1 $false) -or
       (Get-HomeCafeUpdateDisplay $witness $record $now 300000 $false) -or
       (Get-HomeCafeUpdateDisplay $witness $record ($confirmed-1) 1 $false)){
        throw 'Ordinary, invalid, expired or clock-regressed tray displayed an update'
    }
    $display=Get-HomeCafeUpdateDisplay $witness $record $now 1 $false
    if($display.Color -cne 'DarkGreen' -or $display.Text -cne 'Cafe update complete; Agent ready'){throw 'Fresh verified update not displayed'}
    if((Get-HomeCafeUpdateDisplay $witness $record $now 1 $false 'available').Text -cne 'Cafe update complete; safe to open'){
        throw 'Existing actual Open Cafe availability did not project'
    }
    if((Get-HomeCafeUpdateDisplay $witness $record $now 1 $false 'blocked_cs2').Color -cne 'DarkGoldenrod'){
        throw 'Busy Open Cafe route must not claim safe'
    }
    if((Get-HomeCafeUpdateDisplay $witness $record $now 1 $true 'available').Color -cne 'DarkGoldenrod'){
        throw 'Busy current state must not claim safe'
    }
    foreach($case in @(@{lastPoll=($confirmed-1)},@{lastPoll=($now-[TimeSpan]::FromSeconds(13).Ticks)},
        @{updated=($now-[TimeSpan]::FromSeconds(9).Ticks)},@{ready=$false},@{paused=$true},@{advancedBusy=$true},@{connection='unreachable'})){
        $changed=$record.Clone();foreach($key in $case.Keys){$changed[$key]=$case[$key]}
        $display=Get-HomeCafeUpdateDisplay $witness $changed $now 1 $false 'available'
        if($display.Color -cne 'DarkGoldenrod' -or $display.Text -match 'safe to open|complete'){throw 'Stale/nonready status falsely completed'}
    }
    $wrong=$record.Clone();$wrong.packageBuild='b'*12
    if(Get-HomeCafeUpdateDisplay $witness $wrong $now 1 $false 'available'){throw 'Other runtime inherited completion'}
    Add-Type -AssemblyName System.Drawing
    $updateView=@{CafeUpdate=[pscustomobject]@{Visible=$false;Text='';ForeColor=[Drawing.Color]::Empty}}
    $updateTick=@{CafeUpdateWitness=$witness;CafeUpdateClock=[Diagnostics.Stopwatch]::StartNew()}
    $updateState=@{Ready=$true;Paused=$false;Quitting=$false}
    $null=Update-HomeCafeUpdateTrayLabel $updateView $updateTick $updateState $record $now 'available'
    if(-not $updateView.CafeUpdate.Visible -or $updateView.CafeUpdate.Text -cne 'Cafe update complete; safe to open' -or
        $updateView.CafeUpdate.ForeColor.Name -cne 'DarkGreen'){throw 'Update label did not project actual availability'}
    $updateState.Quitting=$true
    $null=Update-HomeCafeUpdateTrayLabel $updateView $updateTick $updateState $record $now
    if($updateView.CafeUpdate.Visible){throw 'Quitting tray retained stale update display'}
    # Actual disposable WinForms menu label, never shown to the user.
    Add-Type -AssemblyName System.Windows.Forms
    $fixtureMenu=[Windows.Forms.ContextMenuStrip]::new()
    $fixtureLabel=[Windows.Forms.ToolStripLabel]::new()
    try{
        [void]$fixtureMenu.Items.Add($fixtureLabel)
        $fixtureView=@{CafeUpdate=$fixtureLabel}
        $updateState.Quitting=$false
        $null=Update-HomeCafeUpdateTrayLabel $fixtureView $updateTick $updateState $record $now 'available'
        if(-not $fixtureLabel.Available -or $fixtureLabel.IsLink -or $fixtureLabel.ForeColor.Name -cne 'DarkGreen' -or
            $fixtureLabel.Text -cne 'Cafe update complete; safe to open'){throw 'Native passive status label differs'}
        $updateState.Quitting=$true
        $null=Update-HomeCafeUpdateTrayLabel $fixtureView $updateTick $updateState $record $now
        if($fixtureLabel.Available){throw 'Native status label remained available after quit'}
        # The real native menu item grays during an exact confirmed update
        # waiting for fresh readiness; unrelated normal actions retain their
        # original availability. No live menu or action is opened.
        $openItem=$fixtureMenu.Items.Add('Open Cafe')
        # Exact new native menu projection accepts only the current verified
        # in-process optional status, not V1 Boolean Poll, stale/wrong phase
        # or a changed pair. Use an inert local pair file and real digest.
        & {
            foreach($name in 'Test-HomeManagedSafeItem','Get-HomeManagedFileDigest'){
                $fn=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
                . ([scriptblock]::Create($fn.Extent.Text))
            }
            $configPath=Join-Path $tmp 'phase-pair.test'
            $revokePending=Join-Path $tmp 'phase-unpair.test'
            [IO.File]::WriteAllText($configPath,'inert fixture only')
            $pair=Get-HomeManagedFileDigest $configPath
            $row=@{Phase='checking';AgeMilliseconds=100L;Owner='S-1-5-21-1-2-3-1001';Controller='a'*64;
                Pair=$pair;Version='2026.12.26.9';Source='b'*40;ProcessId=[int]$PID}
            $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';HandoffLock=@{CanWrite=$true};
                Record=@{owner=$row.Owner;controller=$row.Controller};Slot=@{Status='RetainedProofVerifiedHeld';Family='Home';Version=$row.Version;SourceSha=$row.Source};
                IdleUpdatePoll={throw 'Read-only projection must never poll.'}}
            $managed=@{GitHubStartupOnly=$true;GitHubBoot=$boot;ProcessId=$PID;Version=$row.Version}
            $state=@{Quitting=$false};$tick=@{}
            if((Get-HomeCafePendingUpdatePhase $managed $state) -cne 'none'){throw 'V1 Boolean Poll projected pending update.'}
            $boot|Add-Member -Name IdleUpdateStatus -MemberType NoteProperty -Value ({$row}.GetNewClosure())
            foreach($phase in 'checking','updating'){
                $row.Phase=$phase
                $tick.CafePendingUpdatePhase=Get-HomeCafePendingUpdatePhase $managed $state
                $gate=Get-HomeCafeUpdateMenuGate $tick $state $null $now
                Set-HomeTrayOpenCafeMenuItem $openItem 'available' $gate
                $want=if($phase -ceq 'checking'){'Open Cafe (checking for update)'}else{'Open Cafe (is updating)'}
                if($gate -cne $phase -or $openItem.Enabled -or $openItem.Text -cne $want){throw 'Native pre-confirmation menu projection differs.'}
                $null=Update-HomeCafeUpdateTrayLabel $fixtureView $tick $state $null $now
                $labelText=if($phase -ceq 'checking'){'Cafe update check in progress'}else{'Cafe update pending; wait to reopen'}
                if(-not $fixtureLabel.Available -or $fixtureLabel.ForeColor.Name -cne 'DarkGoldenrod' -or $fixtureLabel.Text -cne $labelText){
                    throw 'Native pending status label is not honest or visible.'
                }
            }
            foreach($change in @(@{Phase='Starter'},@{AgeMilliseconds=300000L},@{AgeMilliseconds=-1L},@{AgeMilliseconds='0'},
                @{ProcessId=([int]$PID+1)},@{Controller='c'*64},@{Source='c'*40},@{Owner='S-1-5-21-1-2-3-1002'},@{Version='2026.12.26.8'},@{Pair='c'*64},@{extra='not a contract field'})){
                $valid=$row.Clone();foreach($key in $change.Keys){$row[$key]=$change[$key]}
                if((Get-HomeCafePendingUpdatePhase $managed $state) -cne 'none'){throw 'Invalid/wrong/expired pending evidence admitted.'}
                $row.Clear();foreach($key in $valid.Keys){$row[$key]=$valid[$key]}
            }
            [IO.File]::AppendAllText($configPath,'changed')
            if((Get-HomeCafePendingUpdatePhase $managed $state) -cne 'none'){throw 'Changed paired state projected update.'}
            $tick.CafePendingUpdatePhase=Get-HomeCafePendingUpdatePhase $managed $state
            Set-HomeTrayOpenCafeMenuItem $openItem 'available' (Get-HomeCafeUpdateMenuGate $tick $state $null $now)
            if(-not $openItem.Enabled -or $openItem.Text -cne 'Open Cafe'){throw 'Ending pending phase did not restore checked availability.'}
            Set-HomeTrayOpenCafeMenuItem $openItem 'busy' 'none'
            if($openItem.Enabled){throw 'Ending phase bypassed real availability.'}
        }
        $gateTick=@{CafeUpdateWitness=$witness;CafeUpdateClock=[pscustomobject]@{ElapsedMilliseconds=1000L}}
        $gateState=@{Ready=$false;Paused=$false;Quitting=$false}
        $notReady=$record.Clone();$notReady.ready=$false
        $gate=Get-HomeCafeUpdateMenuGate $gateTick $gateState $notReady $now
        Set-HomeTrayOpenCafeMenuItem $openItem 'available' $gate
        if($gate -cne 'updating' -or $openItem.Enabled -or $openItem.Text -cne 'Open Cafe (is updating)'){
            throw 'Actual native Open Cafe item did not gray during known update wait.'
        }
        if((Get-HomeCafeUpdateMenuGate @{} $gateState $notReady $now) -cne 'none' -or
           (Get-HomeCafeUpdateMenuGate $gateTick $gateState $null $now) -cne 'unknown' -or
           (Get-HomeCafeUpdateMenuGate $gateTick $gateState $wrong $now) -cne 'unknown' -or
           (Get-HomeCafeUpdateMenuGate $gateTick $gateState $notReady ($confirmed-1)) -cne 'unknown'){
            throw 'Ordinary, missing/wrong-build or invalid-clock evidence confused with actual update.'
        }
        foreach($badFields in @(@{connection='rejected'},@{connection='unreachable'},@{updated=($now-[TimeSpan]::FromSeconds(9).Ticks)},
            @{lastPoll=($now-[TimeSpan]::FromSeconds(13).Ticks)},@{ready='true'})){
            $badRecord=$notReady.Clone()
            foreach($key in $badFields.Keys){$badRecord[$key]=$badFields[$key]}
            if((Get-HomeCafeUpdateMenuGate $gateTick $gateState $badRecord $now) -cne 'unknown'){throw 'Failed, stale or malformed readiness claimed ongoing update.'}
        }
        if((Get-HomeCafeUpdateMenuGate @{CafeUpdateWitness=$witness} $gateState $record $now) -cne 'unknown'){
            throw 'Missing update clock removed unresolved inhibition.'
        }
        $gateTick.CafeUpdateClock.ElapsedMilliseconds=300000L
        $gate=Get-HomeCafeUpdateMenuGate $gateTick $gateState $notReady $now
        Set-HomeTrayOpenCafeMenuItem $openItem 'available' $gate
        if($gate -cne 'none' -or -not $openItem.Enabled -or $openItem.Text -cne 'Open Cafe' -or
           $gateTick['CafeUpdateSettled'] -or (Get-HomeCafeUpdateDisplay $witness $notReady $now 300000 $true 'available')){
            throw 'Expired trial either claimed completion or indefinitely inhibited the original verified local route.'
        }
        Set-HomeTrayOpenCafeMenuItem $openItem 'not_ready' $gate
        if($openItem.Enabled){throw 'Expired witness bypassed original local launch verification.'}
        # Separate fresh trial case; the real monotonic clock never resets.
        $gateTick=@{CafeUpdateWitness=$witness;CafeUpdateClock=[pscustomobject]@{ElapsedMilliseconds=1000L}}
        $gateState.Ready=$true
        $gate=Get-HomeCafeUpdateMenuGate $gateTick $gateState $record $now
        Set-HomeTrayOpenCafeMenuItem $openItem 'available' $gate
        if($gate -cne 'none' -or -not $gateTick.CafeUpdateSettled -or -not $openItem.Enabled -or $openItem.Text -cne 'Open Cafe'){
            throw 'Fresh same-build readiness did not settle update and restore original eligibility.'
        }
        $gateTick.CafeUpdateClock.ElapsedMilliseconds=1000L
        $gateState.Ready=$false;$gateState.AdvancedBusy=$true
        $gate=Get-HomeCafeUpdateMenuGate $gateTick $gateState $notReady $now
        Set-HomeTrayOpenCafeMenuItem $openItem 'busy' $gate
        if($gate -cne 'none' -or $openItem.Enabled -or $openItem.Text -cne 'Open Cafe (busy)'){
            throw 'After settled readiness, unrelated busy state was misrepresented as update.'
        }
        foreach($reason in 'permission_missing','paused','blocked_cs2','not_ready'){
            Set-HomeTrayOpenCafeMenuItem $openItem $reason 'none'
            if($openItem.Enabled -or $openItem.Text -match 'is updating'){throw 'Update settlement bypassed original route or mislabeled state.'}
        }
        Set-HomeTrayOpenCafeMenuItem $openItem 'available' 'unexpected'
        if($openItem.Enabled){throw 'Unknown update gate opened the menu.'}
        $gateState.Quitting=$true
        if((Get-HomeCafeUpdateMenuGate $gateTick $gateState $record $now) -cne 'none'){throw 'Quitting tray claimed update progress.'}
    }finally{$fixtureMenu.Dispose()}
    $trayFn=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeAgentTray'},$true)
    if($trayFn.Extent.Text -notmatch '(?s)\$cafeRuntimeTrial=.*?UpdateTrial.*?ControllerReview.*?if\(-not \(Confirm-HomeGitHubTrayUpdate .*?return ''VerifiedTrayTrialFailed''.*?if\(\$cafeRuntimeTrial.*?CafeUpdateWitness=.*?\$pending=\$worker.BeginInvoke'){
        throw 'Update witness not fenced by actual successful Home runtime confirmation'
    }
    if($trayFn.Extent.Text -notmatch '(?s)\$menu\.Add_Opening\(\{.*?Get-HomeTrayOpenCafeAvailability.*?Get-HomeCafeUpdateMenuGate.*?Set-HomeTrayOpenCafeMenuItem' -or
       $trayFn.Extent.Text -notmatch '(?s)\$openCafeItem\.Add_Click\(\{.*?Get-HomeCafeUpdateMenuGate.*?if\(\$gate -cne ''none''\).*?return.*?Enter-HomeLocalTrayActivity.*?Invoke-HomeTrayOpenCafe' -or
       $trayFn.Extent.Text -notmatch '(?s)\$timer\.Add_Tick\(\{.*?\$menu.Visible.*?CafeUpdateMenuGate.*?Get-HomeTrayOpenCafeAvailability.*?Set-HomeTrayOpenCafeMenuItem'){
        throw 'Open Cafe update inhibition must apply to menu opening, live transition and actual click without changing the normal route.'
    }

    # The actual local monitor is polled before checking the desktop lease,
    # so a verified offer can be projected while an open Cafe still blocks
    # commitment. The optional callback does not run the poll a second time.
    $idleFn=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Request-HomeGitHubIdleYield'},$true)
    if($idleFn.Extent.Text -notmatch '(?s)IdleUpdatePoll.*?\$available=& \$Managed.GitHubBoot.IdleUpdatePoll.*?Enter-HomeIdleDesktopFence' -or
       $trayFn.Extent.Text -notmatch '(?s)\$menu.Add_Opening\(\{.*?Get-HomeCafePendingUpdatePhase.*?Get-HomeCafeUpdateMenuGate' -or
       $trayFn.Extent.Text -notmatch '(?s)\$openCafeItem.Add_Click\(\{.*?Get-HomeCafePendingUpdatePhase.*?Get-HomeCafeUpdateMenuGate'){
        throw 'Fresh pending phase does not cover the actual menu/open route and deferred desktop lease.'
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
    foreach($functionName in @('Test-HomeRemoteLauncherName','Test-HomeRemoteLauncherPath','Invoke-HomeSteamFastPath')){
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
            throw 'Accept a renamed Cafe launcher, but reject unrelated local batch files.'
        }
    }
    function Test-HomeRemoteLauncherPath([string]$Path) { return (Test-Path -LiteralPath $Path -PathType Leaf) }
    function Test-HomeAgentCS2Session {$true}
    # Deliberately point the agent to the old paired launcher path. The agent guard
    # must return before booting that worker, which might not have a CS2 check.
    $script:cafeLaunchRequests=0
    function Start-Process {
        param([string]$FilePath)
        if($FilePath -cne $launcher){throw 'Open Cafe selected the wrong path.'}
        $script:cafeLaunchRequests++
    }
    if((Start-HomeAction 'open-steam' $launcher) -cne 'blocked_cs2' -or
       (Start-HomeAction 'open-nvidia' $launcher) -cne 'blocked_cs2' -or
       (Start-HomeAction 'open-cafe' $launcher) -cne 'blocked_cs2' -or $script:cafeLaunchRequests -ne 0){
        throw 'The agent did not guard focus-stealing launches during CS2.'
    }
    function Test-HomeAgentCS2Session {$false}
    if((Start-HomeAction 'open-cafe' $launcher) -cne 'launch_requested' -or $script:cafeLaunchRequests -ne 1){
        throw 'A normal Open Cafe should request exactly one launch.'
    }
    Remove-Item Function:Start-Process
    # Verify the bundled resolver is the launcher resolver, not an independently
    # drifting implementation. There is no runtime import from the paired BAT.
    foreach($name in @('Get-CafeSteamPrimaryCandidates','Test-CafeSteamFastPath')){
        $left=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        $right=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not ($left -and $right) -or ($left.Extent.Text -replace '\r\n',"`n") -cne ($right.Extent.Text -replace '\r\n',"`n")){
            throw "Bundled Steam lookup differs from launcher: $name."
        }
    }
    $script:steamCalls=0
    $script:guardCalls=0
    $script:steamFixturePath=$launcher
    $script:blockAt=2
    $script:throwStart=$false
    function Get-CafeSteamPrimaryCandidates([switch]$LocalOnly) {
        if(-not $LocalOnly){throw 'Fast path must not run the full discovery.'}
        return $script:steamFixturePath
    }
    function Test-HomeAgentCS2Session {
        (++$script:guardCalls) -ge $script:blockAt
    }
    function Start-Process {
        [CmdletBinding()]
        param([string]$FilePath)
        if($FilePath -cne $launcher){throw 'Fast path used a different executable.'}
        $script:steamCalls++
        if($script:throwStart){throw 'Simulated ambiguous launch failure.'}
    }
    if((Start-HomeAction 'detect-pc' $launcher) -cne 'detected_steam' -or $script:steamCalls -ne 0 -or $script:guardCalls -ne 0){
        throw 'Check Steam must detect without launching or checking CS2.'
    }
    if((Start-HomeAction 'open-steam' $launcher) -cne 'blocked_cs2' -or $script:guardCalls -ne 2 -or $script:steamCalls -ne 0){
        throw 'Fast launch must recheck CS2 after Steam lookup.'
    }
    $script:blockAt=99
    if((Start-HomeAction 'open-steam' $launcher) -cne 'launch_requested' -or $script:steamCalls -ne 1){
        throw 'Fast Steam launch did not make exactly one start request.'
    }
    $script:throwStart=$true
    if((Start-HomeAction 'open-steam' $launcher) -cne 'failed' -or $script:steamCalls -ne 2){
        throw 'A failed fast launch must not retry through the worker.'
    }
    $script:steamFixturePath=$null
    if($null -ne (Invoke-HomeSteamFastPath 'detect-pc')){
        throw 'A primary discovery miss must leave unusual installs to the legacy worker.'
    }
    Remove-Item Function:Start-Process
    function Test-HomeAgentCS2Session {$true}
    $trayUi=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeAgentTray'
    },$true)
    $settingsUi=$agentAst.FindAll({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'
    },$true)
    if($settingsUi.Count -ne 1 -or
       -not $trayUi.Extent.Text.Contains('Show-HomeRemoteSettings $launcher') -or
       -not $trayUi.Extent.Text.Contains('Get-HomeTraySettingsLauncher $Managed') -or
       -not $settingsUi[0].Extent.Text.Contains('Unpair PC')){
        throw 'The tray must open the same Settings dialog with its existing Unpair action.'
    }
    function Write-HomeRemoteLog {}
    function Start-HomeAction {
        $script:trayLaunches++
        return 'launch_requested'
    }
    $actionsBasic=@('open-steam','open-nvidia','open-cafe','detect-pc')
    $actionsAdvanced=@('apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all')
    $actionsHome=$actionsBasic+$actionsAdvanced
    function Call-Home($Origin,$Token,$Route,$Body) {
        if($Route -ceq '/device/v2/poll'){throw [HomeRemoteFixtureHttpError]::new(400)}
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
            return @{ok=$true}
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

    $advancedJob=@{id=('j'*43);action='play-exec';profile='FabMode';revision=12}
    if(-not (Test-HomeV2JobFields $advancedJob) -or -not (Test-HomeAdvancedJob $advancedJob)){throw 'Valid advanced envelope rejected.'}
    foreach($invalid in @(
        @{id=('j'*42);action='play-exec';profile='FabMode';revision=12},
        @{id=('j'*43);action='do-all';profile='FabMode';revision=0},
        @{id=('j'*43);action='apply-profile';profile='../FabMode';revision=12},
        @{id=('j'*43);action='apply-graphics';profile='ArliMode';revision='12'},
        @{id=('j'*43);action='logfc';profile='FabMode';revision=0},
        @{id=('j'*43);action='rdyrepeek';profile=$null;revision=12}
    )){if(Test-HomeAdvancedJob $invalid){throw 'Invalid advanced envelope accepted.'}}
    $repeekJob=@{id=('k'*43);action='rdyrepeek';profile=$null;revision=$null}
    if(-not (Test-HomeAdvancedJob $repeekJob) -or -not (Test-HomeV2JobFields $repeekJob) -or
       (Test-HomeV2JobFields @{id=$repeekJob.id;action=$repeekJob.action;profile=$null})){throw 'Repeek must send both explicit nulls.'}
    function Test-HomeRemoteLauncherPath([string]$Path,[switch]$Advanced) {$true}
    function Test-HomeUnlockedDesktop {$false}
    if((Start-HomeAdvancedAction $advancedJob $launcher) -cne 'not_ready'){throw 'Locked desktop did not block Play + Exec.'}
    function Test-HomeUnlockedDesktop {$true}
    if((Start-HomeAdvancedAction $advancedJob $launcher) -cne 'blocked_cs2'){throw 'Active CS2 did not block Play + Exec.'}

    [IO.File]::WriteAllText($configPath,'{"origin":"fixture","secret":"dpapi-stub","launcher":"saved.bat","allowed":["detect-pc"],"other":{"one":"two"}}')
    Save-HomeRemoteAllowed @('detect-pc','play-exec','do-all','not-a-command')
    $savedRecord=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if(($savedRecord.allowed -join ',') -cne 'detect-pc,play-exec,do-all' -or $savedRecord.secret -cne 'dpapi-stub' -or
       $savedRecord.origin -cne 'fixture' -or $savedRecord.launcher -cne 'saved.bat' -or $savedRecord.other.one -cne 'two'){
        throw 'Saving permissions changed pairing fields or accepted a non-allowlisted action.'
    }
    function Read-HomeConfig {@{Launcher=$configPath;Origin='test-only';Token='never-used';Allowed=$script:chosen}}
    function Test-HomeAgentCS2Session {$false}
    function Test-HomeUnlockedDesktop {-not $script:locked}
    function Start-HomeAdvancedAction($Job,$Launcher) {
        $script:advancedLaunches++
        if($Job.id -cne ('j'*43) -or $Job.action -cne 'play-exec' -or $Job.profile -cne 'FabMode' -or $Job.revision -ne 12){return 'failed'}
        return 'partial'
    }
    function Call-Home($Origin,$Token,$Route,$Body) {
        $script:routes+=@($Route)
        if($script:routes.Count -gt 9){$script:trayState.Quitting=$true}
        if($Route -ceq '/device/v2/poll'){
            if((($Body.Keys|Sort-Object) -join ',') -cne 'allowed,ready'){throw 'Unexpected V2 poll fields.'}
            if(-not $script:trayState.Quitting){
                $script:advertised=@($Body.allowed)
                if($script:revokedDuringPoll){$script:chosen=@('detect-pc')}
                return @{job=$advancedJob}
            }
        }elseif($Route -ceq '/device/v2/result'){
            if((($Body.Keys|Sort-Object) -join ',') -cne 'id,result' -or $Body.id -cne ('j'*43)){throw 'Unexpected V2 result fields.'}
            $script:resultAttempts++
            $script:v2Outcome=$Body.result
            if($script:deniedResult){
                $script:trayState.Quitting=$true
                throw [HomeRemoteFixtureHttpError]::new(404)
            }
            if($script:resultAttempts -eq 1){
                if($script:case -ceq 'before-save'){throw [HomeRemoteFixtureHttpError]::new(503)}
                $script:resultSaves++
                if($script:case -ceq 'after-save'){throw [Net.WebException]::new('Fixture lost reply')}
            }elseif($script:case -ceq 'before-save'){$script:resultSaves++}
            $script:trayState.Quitting=$true
            return @{ok=$true}
        }else{throw 'Advanced work must not touch a V1 route.'}
    }
    $signal=[Threading.AutoResetEvent]::new($false)
    try{
        foreach($case in @('off','locked','revoked','allowed','result-failed','before-save','after-save')){
            $script:case=$case
            $script:resultAttempts=0
            $script:resultSaves=0
            $script:trayState=@{Paused=$false;Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting'}
            $script:routes=@()
            $script:advancedLaunches=0
            $script:v2Outcome=$null
            $script:chosen=if($case -ceq 'off'){@('detect-pc')}else{@('detect-pc','play-exec')}
            $script:locked=$case -ceq 'locked'
            $script:revokedDuringPoll=$case -ceq 'revoked'
            $script:deniedResult=$case -ceq 'result-failed'
            Invoke-HomeAgentWork $script:trayState $signal
            $advertises=$case -cnotin @('off','locked')
            $runs=$case -cin @('allowed','result-failed','before-save','after-save')
            $retry=$case -cin @('before-save','after-save')
            $expectedRoutes=if($retry){'/device/v2/poll,/device/v2/result,/device/v2/result,/device/v2/poll'}
                            else{'/device/v2/poll,/device/v2/result,/device/v2/poll'}
            if(('play-exec' -cin $script:advertised) -ne $advertises -or $script:advancedLaunches -ne [int]$runs -or
               $script:v2Outcome -cne $(if($runs){'partial'}else{'not_ready'}) -or
               $script:resultSaves -ne [int](-not $script:deniedResult) -or
               ($script:routes -join ',') -cne $expectedRoutes){
                throw "Advanced protocol not enforced for fixture case $case."
            }
        }
    }finally{$signal.Dispose()}
    $exitFn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeHomePlayExitCode'},$true)
    . ([scriptblock]::Create($exitFn.Extent.Text))
    foreach($case in @(@('COMPLETED',$true,30),@('PARTIAL',$true,31),@('FAILED',$true,36),@('COMPLETED',$false,35),@('UNKNOWN',$true,35))){
        $output=[pscustomobject]@{schemaVersion=1;state=$case[0];result=@{summary='not exported';data=@{executionOutcomeKnown=$case[1]}}}
        if((Get-CafeHomePlayExitCode $output) -ne $case[2]){throw 'Unsafe advanced result translation.'}
    }
    $advancedGuard=$ast.Find({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and
        $n.Clauses[0].Item1.Extent.Text -ceq '$env:CAFE_HOME_PLAY_V2_ACTION'},$false)
    $advancedDispatch=$ast.Find({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and
        $n.Clauses[0].Item1.Extent.Text -ceq '$script:CafeHomePlayV2'},$false)
    $desktopGate=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $n.Name -ceq 'Test-CafeHomeUnlockedDesktop'},$true)
    $nativeDefinition=[regex]::Match($desktopGate.Extent.Text,"(?s)@'\r?\n(.*?)\r?\n'@")
    if(-not $advancedGuard -or -not $advancedDispatch -or -not $nativeDefinition.Success){throw 'Missing private BAT worker entry.'}
    Add-Type -TypeDefinition $nativeDefinition.Groups[1].Value
    foreach($name in @('Test-CafeHomePlayConfiguration','Confirm-CafeHomePlayLocalGate')){
        $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not $definition){throw "Missing private worker helper $name."}
    }
    $flags=@('CAFE_SCRIPT','CAFE_HOME_PLAY_V2_ACTION','CAFE_HOME_PLAY_V2_ID','CAFE_HOME_PLAY_V2_PROFILE',
             'CAFE_HOME_PLAY_V2_REVISION','CAFE_HOME_ACTION','CAFE_WEB_ACTION','CAFE_HOME_DO_ALL_STAGE')
    foreach($name in $flags){if(-not $saved.ContainsKey($name)){$saved[$name]=[Environment]::GetEnvironmentVariable($name)}}
    $early=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true) |
        Where-Object {$_.Name -cin @('Test-CafeHomePlayConfiguration','Confirm-CafeHomePlayLocalGate','Get-CafeHomePlayExitCode')} |
        ForEach-Object {$_.Extent.Text})
    $stubs=@'
function Test-CafeHomeUnlockedDesktop { $env:CAFE_HOME_FIXTURE_NVIDIA -ceq 'unlocked' }
function Test-CafeHomeCS2Session { $env:CAFE_HOME_FIXTURE_CS2 -ceq 'yes' }
function Invoke-CafeWebApplyProfile($ProfileName) {
    if($ProfileName -cne 'FabMode' -or $env:CAFE_HOME_PLAY_V2_REVISION -cne '17'){throw 'Unexpected profile context.'}
    [pscustomobject]@{schemaVersion=1;state='COMPLETED';result=@{data=@{executionOutcomeKnown=$true}}}
}
'@
    foreach($name in @('Write-CafeHomeDoAllOutcome','Invoke-CafeWebDoAll','New-CafeWebProfileActionEnvelope','Get-CafeDoAllFaceitBlockerText')){
        $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    function Start-CafeWebProgressStage {}
    function Complete-CafeWebProgressStage {}
    function Test-CafeHomeCS2Session { return $false }
    function Wait-CafeDoAllSteamSession {
        $user=Get-CafeWebActiveSteamUserId
        @{Status=$(if($user -gt 0){'ready'}else{'waiting-for-sign-in'});UserId=$user}
    }
    function Get-CafeWebActiveSteamUserId {
        $script:steamAccountReads++
        if($script:steamAccountReads -eq 1){$script:doAllTrace.Add('steam')}
        if($script:scenario -ceq 'no-steam'){return 0}
        if($script:scenario -ceq 'steam-changed' -and $script:steamAccountReads -gt 1){return 2}
        return 1
    }
    function Get-PCDiagnostics {
        param([switch]$AsObject)
        @{Steam=@{ActiveSessionPresent=$true;Executable='fixture steam'};CS2=@{Status='DETECTED';ConfigPath='fixture cfg'}}
    }
    function Confirm-CafeDoAllFaceit {
        param($ProfileName,$SteamUserId)
        if($ProfileName -cne 'FabMode' -or $SteamUserId -ne 1){throw 'Invalid Do All verification context.'}
        $script:doAllTrace.Add('faceit')
        @{Status=$(if($script:scenario -ceq 'wrong-account'){'faceit_wrong_account'}else{'ready'});Context=@{};Reused=$true}
    }
    function Get-CafeDoAllAntiCheatState {
        param($Context)
        $script:doAllTrace.Add('ac')
        if($script:scenario -ceq 'disconnected'){'faceit_ac_not_connected'}else{'ready'}
    }
    function Invoke-CafeWebApplyProfile($ProfileName) {
        $script:doAllTrace.Add('profile')
        New-CafeWebProfileActionEnvelope -State $(if($script:scenario -ceq 'profile-failed'){'FAILED'}else{'COMPLETED'}) -Summary '' -Steps @()
    }
    function Invoke-CafeWebApplyGraphics($ProfileName) {
        $script:doAllTrace.Add('graphics')
        New-CafeWebProfileActionEnvelope -State 'COMPLETED' -Summary '' -Steps @()
    }
    function Invoke-CafeWebPlayExec($ProfileName) {
        $script:doAllTrace.Add('play')
        New-CafeWebProfileActionEnvelope -State 'COMPLETED' -Summary '' -Steps @()
    }
    $savedHostPid=$env:CAFE_LOGFC_HOST_PID
    try{
        $script:CafeHomePlayV2=$false
        foreach($scenario in @('no-steam','wrong-account','steam-changed','profile-failed','disconnected','ok')){
            $script:scenario=$scenario
            $script:steamAccountReads=0
            $script:doAllTrace=[Collections.Generic.List[string]]::new()
            $report=Invoke-CafeWebDoAll -ProfileName 'FabMode'
            $expected=switch($scenario){
                'no-steam' {'steam'}
                'wrong-account' {'steam,faceit'}
                'steam-changed' {'steam,faceit'}
                'profile-failed' {'steam,faceit,profile'}
                'disconnected' {'steam,faceit,profile,graphics,ac'}
                'ok' {'steam,faceit,profile,graphics,ac,play'}
            }
            if(($script:doAllTrace -join ',') -cne $expected -or ($report.state -ceq 'COMPLETED') -ne ($scenario -ceq 'ok')){
                throw "Do All did not stop or order actions correctly: $scenario."
            }
        }
    }finally{$env:CAFE_LOGFC_HOST_PID=$savedHostPid}
    $entry=Join-Path $tmp 'AdvancedWorker.ps1'
    [IO.File]::WriteAllText($entry,($early+@($stubs,$advancedGuard.Extent.Text,$advancedDispatch.Extent.Text,'exit 99') -join [Environment]::NewLine))
    $windowsPs=Join-Path $PSHOME $(if($PSVersionTable.PSEdition -eq 'Desktop'){'powershell.exe'}elseif($env:OS -eq 'Windows_NT'){'pwsh.exe'}else{'pwsh'})
    $pairedFixture=Join-Path $remote 'Device.json'
    $deviceFixture=Join-Path $tmp 'CafeLauncher/DeviceSettings.json'
    [IO.File]::WriteAllText($deviceFixture,'{"Environment":"HomePC"}')
    [IO.File]::WriteAllText($pairedFixture,(ConvertTo-Json -InputObject @{launcher=$launcher;allowed=@('apply-profile')}))
    $env:CAFE_SCRIPT=$launcher
    $env:CAFE_HOME_ACTION=$null
    $env:CAFE_HOME_PLAY_V2_ACTION='apply-profile'
    $env:CAFE_HOME_PLAY_V2_ID='j'*43
    $env:CAFE_HOME_PLAY_V2_PROFILE='FabMode'
    $env:CAFE_HOME_PLAY_V2_REVISION='17'
    $env:CAFE_HOME_FIXTURE_NVIDIA='unlocked'
    foreach($case in @('opted-in','mixed envelope','locked','cs2','do all')){
        $env:CAFE_WEB_ACTION=if($case -ceq 'mixed envelope'){'apply-profile'}else{$null}
        $env:CAFE_HOME_FIXTURE_NVIDIA=if($case -ceq 'locked'){'locked'}else{'unlocked'}
        $env:CAFE_HOME_FIXTURE_CS2=if($case -ceq 'cs2'){'yes'}else{$null}
        $env:CAFE_HOME_PLAY_V2_ACTION=if($case -ceq 'do all'){'do-all'}else{'apply-profile'}
        $expected=switch($case){'opted-in'{30}'locked'{34}'cs2'{33}default{36}}
        & $windowsPs -NoProfile -File $entry
        if($LASTEXITCODE -ne $expected){throw "Private BAT fixture returned $LASTEXITCODE for $case."}
    }
    # Run the private entry and actual ordered chain against disposable mocks.
    $doAllFunctions=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true) |
        Where-Object {$_.Name -cin @('Write-CafeHomeDoAllOutcome','Invoke-CafeWebDoAll','New-CafeWebProfileActionEnvelope','Get-CafeDoAllFaceitBlockerText')} |
        ForEach-Object {$_.Extent.Text})
    $doAllStub=@'
function Start-CafeWebProgressStage {}
function Complete-CafeWebProgressStage {}
function Get-CafeWebActiveSteamUserId { return 1 }
function Wait-CafeDoAllSteamSession { @{Status='ready';UserId=1} }
function Get-PCDiagnostics { param([switch]$AsObject) @{Steam=@{ActiveSessionPresent=$true;Executable='fixture steam'};CS2=@{Status='DETECTED';ConfigPath='fixture cfg'}} }
function Confirm-CafeDoAllFaceit {
    param($ProfileName,$SteamUserId)
    if($ProfileName -cne 'FabMode' -or $SteamUserId -ne 1){throw 'Unexpected Do All session'}
    if($env:CAFE_HOME_FIXTURE_CS2 -ceq 'stop-after-logfc'){
        $script:CafeHomeDoAllChangesMayExist=$true
        [IO.File]::WriteAllText($env:CAFE_HOME_DO_ALL_STAGE+'.stop','stop')
    }
    @{Status=$(if($env:CAFE_HOME_FIXTURE_CS2 -ceq 'wrong-account'){'faceit_wrong_account'}else{'ready'});Context=@{};Reused=$false}
}
function Get-CafeDoAllAntiCheatState {
    param($Context)
    if($env:CAFE_HOME_FIXTURE_CS2 -ceq 'disconnected'){'faceit_ac_not_connected'}else{'ready'}
}
function Invoke-CafeWebApplyGraphics($ProfileName) { New-CafeWebProfileActionEnvelope -State 'COMPLETED' -Summary '' -Steps @() }
function Invoke-CafeWebPlayExec($ProfileName) { New-CafeWebProfileActionEnvelope -State 'COMPLETED' -Summary '' -Steps @() }
'@
    $doEntry=Join-Path $tmp 'DoAllWorker.ps1'
    [IO.File]::WriteAllText($doEntry,($early+$doAllFunctions+@($stubs,$doAllStub,$advancedGuard.Extent.Text,$advancedDispatch.Extent.Text,'exit 99') -join [Environment]::NewLine))
    $env:CAFE_WEB_ACTION=$null
    $env:CAFE_HOME_PLAY_V2_ACTION='do-all'
    $env:CAFE_HOME_FIXTURE_NVIDIA='unlocked'
    foreach($case in @('missing-permission','wrong-account','stop-after-logfc','disconnected','completed')){
        $allowed=@('do-all','apply-profile','apply-graphics','play-exec')
        if($case -cne 'missing-permission'){$allowed+=@('logfc')}
        [IO.File]::WriteAllText($pairedFixture,(ConvertTo-Json -InputObject @{launcher=$launcher;allowed=$allowed}))
        $env:CAFE_HOME_DO_ALL_STAGE=Join-Path $remote ('do-all-'+[guid]::NewGuid().ToString('N')+'.stage')
        $env:CAFE_HOME_FIXTURE_CS2=$case
        & $windowsPs -NoProfile -File $doEntry
        $expected=switch($case){'missing-permission'{34};'wrong-account'{42};'stop-after-logfc'{35};'disconnected'{54};'completed'{30}}
        $stage=if(Test-Path -LiteralPath $env:CAFE_HOME_DO_ALL_STAGE){[IO.File]::ReadAllText($env:CAFE_HOME_DO_ALL_STAGE)}else{''}
        $expectedStage=switch($case){'missing-permission'{''};'completed'{'4'};'disconnected'{'3'};default{'1'}}
        if($LASTEXITCODE -ne $expected -or $stage -cne $expectedStage){
            throw "Do All advanced worker fixture failed for $case (exit $LASTEXITCODE, stage $stage)."
        }
    }
    [IO.File]::Delete($pairedFixture)
    $env:CAFE_HOME_FIXTURE_NVIDIA=$null
    $env:CAFE_HOME_FIXTURE_CS2=$null
    foreach($name in $flags){[Environment]::SetEnvironmentVariable($name,$null)}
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
