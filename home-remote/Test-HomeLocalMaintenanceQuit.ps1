#Requires -Version 5.1
param([string]$AgentSource=(Join-Path $PSScriptRoot 'HomeRemote.ps1'),
      [ValidateSet('All','ReplacementDuringSnapshot','ReplacementDuringSend','UnexpectedSameId')][string]$ReceiptRaceCase='All')
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$path=$AgentSource
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
if($errors){throw 'HomeRemote syntax failure.'}
foreach($name in @('New-HomeLocalMaintenanceQuitSignal','Enter-HomeIdleDesktopFence','Request-HomeGitHubIdleYield',
    'Update-HomeLocalMaintenanceQuit','New-HomeLocalPauseResumeSignal','Update-HomeLocalPauseResume',
    'Invoke-HomeCenterRequest','Get-HomeCenterPoll','Test-HomeCenterJob','Test-HomeManagedSafeItem',
    'Read-HomeManagedRecord','Get-HomeManagedFileDigest','Read-HomeCenterPermissions','Save-HomeCenterPermissions','Complete-HomeControllerMaintenanceYield')){
    $def=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $def){throw "Missing $name"}
    . ([scriptblock]::Create($def.Extent.Text))
}
function Test-HomeGitHubAgentDispatch($Managed){$true}
function Test-HomeObservedParentExit($Managed){[bool]$script:fixtureParentExited}
function Test-HomeUnlockedDesktop {$true}
function Test-HomeAgentCS2Session {$script:fixtureCs2}
function Get-HomeShutdownCS2State {$script:gameState}
function Read-HomeConfig {@{Origin='https://fixture.example.ts.net';Token='fixture';Allowed=@()}}
function Test-HomeGitHubLauncherFence($Managed,$Activity){$true}
function Enter-HomeManagedActivity($Managed){if($script:fixtureActivityBusy){return};[IO.FileStream]::new((Join-Path $Managed.Root 'activity.lock'),'OpenOrCreate','ReadWrite','None')}
function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code){}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$started=[DateTime]::UtcNow.Ticks
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeLocalQuit-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$configPath=Join-Path $root 'Device.json'
$actionsCenter=@('pause-agent','resume-agent','restart-agent','check-updates')
$script:fixtureActivityBusy=$false
$script:fixtureCs2=$false
$sig=$null;$client=$null;$wake=$null;$pauseSignal=$null;$resumeSignal=$null;$pauseClient=$null;$resumeClient=$null
try{
    $m=@{Root=$root;GitHubStartupOnly=$true;GitHubBoot=[pscustomobject]@{Record=@{owner=$sid}}}
    $sig=New-HomeLocalMaintenanceQuitSignal $m $sid $started
    if(-not $sig){throw 'Verified local quit event unavailable'}
    if(New-HomeLocalMaintenanceQuitSignal $m $sid $started){throw 'Existing event accepted'}
    $client=[Threading.EventWaitHandle]::OpenExisting(('Local\CafeHomeMaintenanceQuit-'+$sid+'-'+$PID+'-'+$started),[Security.AccessControl.EventWaitHandleRights]::Modify)
    if(-not $client.Set() -or -not $sig.WaitOne(0) -or $sig.WaitOne(0)){throw 'One-shot event failed'}
    $st=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$true;ManagedInFlight=$false;AdvancedBusy=$false;YieldForUpdate=$false})
    $view=@{Enabled=$true}
    $wake=[Threading.AutoResetEvent]::new($false)
    $ctx=[pscustomobject]@{Exited=$false};$ctx|Add-Member ScriptMethod ExitThread {$this.Exited=$true}
    $script:fixtureCs2=$true
    $reason=@{Code=''}
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit -LocalQuitResult $reason
    if($st.Quitting -or $ctx.Exited -or $reason.Code -cne 'GameBusy'){throw 'CS2 blocked request not respected or diagnostic missing'}
    $script:fixtureActivityBusy=$false
$script:fixtureCs2=$false;$st.ManagedInFlight=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit -LocalQuitResult $reason
    if($st.Quitting -or $ctx.Exited -or $reason.Code -cne 'ManagedJobBusy'){throw 'Active job blocked request not respected or diagnostic missing'}
    $st.ManagedInFlight=$false;$view.Enabled=$false
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit -LocalQuitResult $reason
    if($st.Quitting -or $ctx.Exited -or $reason.Code -cne 'SettingsBusy'){throw 'Settings gate blocked request not respected or diagnostic missing'}
    $view.Enabled=$true
    $st.ManagedInFlight=$false
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if(-not $st.Quitting -or $st.Ready -or $st.YieldForUpdate -or -not $ctx.Exited -or -not $wake.WaitOne(0)){
        throw 'Normal graceful local quit failed'
    }
    # A local quit signal arriving during a short activity lock must not be lost.
    $st.Quitting=$false;$st.Ready=$true;$st.YieldForUpdate=$false;$ctx.Exited=$false
    $request=@{Pending=$false;Deadline=[long]0}
    $script:fixtureActivityBusy=$true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 1000 $true
    if(-not $request.Pending -or $st.Quitting -or $ctx.Exited){throw 'Lost/deferred local quit or unsafe quit while fence was held'}
    $script:fixtureActivityBusy=$false
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 1200 $false
    if($request.Pending -or -not $st.Quitting -or -not $ctx.Exited -or -not $wake.WaitOne(0)){throw 'Transient busy local quit was not retried'}
    $st.Quitting=$false;$st.Ready=$true;$ctx.Exited=$false
    $script:fixtureActivityBusy=$true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 2000 $true
    $script:fixtureCs2=$true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 2100 $false
    if($request.Pending -or $st.Quitting -or $ctx.Exited){throw 'Game activity must cancel the pending local quit'}
    $script:fixtureCs2=$false
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 3000 $true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 18001 $false
    if($request.Pending -or $st.Quitting -or $ctx.Exited){throw 'Local quit exceeded its bounded retry window'}

    $pauseSignal=New-HomeLocalPauseResumeSignal $m $sid $started Pause
    $resumeSignal=New-HomeLocalPauseResumeSignal $m $sid $started Resume
    if(-not $pauseSignal -or -not $resumeSignal){throw 'Fixed Pause/Resume event missing'}
    if(New-HomeLocalPauseResumeSignal $m $sid $started Pause){throw 'Duplicate Pause event admitted'}
    $pauseClient=[Threading.EventWaitHandle]::OpenExisting(('Local\CafeHomeLocalPause-'+$sid+'-'+$PID+'-'+$started),[Security.AccessControl.EventWaitHandleRights]::Modify)
    $resumeClient=[Threading.EventWaitHandle]::OpenExisting(('Local\CafeHomeLocalResume-'+$sid+'-'+$PID+'-'+$started),[Security.AccessControl.EventWaitHandleRights]::Modify)
    if(-not $pauseClient.Set() -or -not $pauseSignal.WaitOne(0) -or $pauseSignal.WaitOne(0) -or $resumeSignal.WaitOne(0)){throw 'Pause signal not isolated one-shot'}
    $script:fixtureActivityBusy=$false;$script:fixtureCs2=$false;$st.Quitting=$false;$st.ManagedInFlight=$false;$st.AdvancedBusy=$false;$st.Paused=$false;$st.Ready=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Pause) -cne 'Applied' -or -not $st.Paused -or $st.Ready -or -not $wake.WaitOne(0)){throw 'Pause did not set exact desired state'}
    if((Update-HomeLocalPauseResume $m $st $view $wake Pause) -cne 'Already' -or -not $st.Paused){throw 'Duplicate pause toggled state'}
    $script:fixtureCs2=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Refused' -or -not $st.Paused){throw 'CS2 Resume accepted'}
    $script:fixtureCs2=$false;$st.ManagedInFlight=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Refused' -or -not $st.Paused){throw 'Busy Resume accepted'}
    $st.ManagedInFlight=$false;$script:fixtureActivityBusy=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Deferred' -or -not $st.Paused){throw 'Contended Resume accepted'}
    $script:fixtureActivityBusy=$false
    if(-not $resumeClient.Set() -or -not $resumeSignal.WaitOne(0) -or $resumeSignal.WaitOne(0)){throw 'Resume signal not one-shot'}
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Applied' -or $st.Paused -or $st.Ready -or -not $wake.WaitOne(0)){throw 'Resume claimed readiness or failed target state'}
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Already' -or $st.Paused){throw 'Duplicate resume toggled state'}
    'PASS: same-owner fixed one-shot Quit/Pause/Resume signals, collision refusal, target state idempotence, CS2/job/fence gates, graceful quit without auto-update yield.'
    # Real tray transition functions with inert exact verified controller
    # callbacks. Normal event remains entirely separate from maintenance.
    $script:fixtureActivityBusy=$false
    $calls=@{Prepare=0;Commit=0}
    $ticket='a'*32
    $prepare={
        $calls.Prepare++
        # Both actual idle locks must still be held by the tray.
        foreach($name in @('activity.lock','desktop-session.lock')){
            $denied=$false
            try{$probe=[IO.FileStream]::new((Join-Path $root $name),'Open','ReadWrite','None');$probe.Dispose()}catch [IO.IOException]{$denied=$true}
            if(-not $denied){throw 'Maintenance prepare ran outside idle fence.'}
        }
        return $ticket
    }.GetNewClosure()
    $commit={
        param($id,$evidence)
        $calls.Commit++
        return ($id -ceq $ticket -and $evidence.Reason -ceq 'ControllerMaintenance' -and
            $evidence.WorkerDrained -and $evidence.OwnerGateHeld -and $evidence.JobIdle)
    }.GetNewClosure()
    $m.GitHubBoot|Add-Member NoteProperty ControllerMaintenance @{Prepare=$prepare;Commit=$commit}
    $st.ControllerMaintenanceTicket=$null;$st.StarterQuitRequested=$false
    $st.Quitting=$false;$st.Ready=$true;$st.YieldForUpdate=$false;$ctx.Exited=$false
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit -ControllerMaintenance
    if($calls.Prepare -ne 0 -or $st.Quitting){throw 'Combined ordinary and maintenance request accepted.'}
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -RemoteRestart @{Id=('b'*32)} -ControllerMaintenance
    if($calls.Prepare -ne 0 -or $st.Quitting){throw 'Combined remote restart and maintenance accepted.'}
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if($calls.Prepare -ne 0 -or $st.ControllerMaintenanceTicket){throw 'Local Quit requested maintenance.'}
    $st.Quitting=$false;$st.Ready=$true;$ctx.Exited=$false
    $script:fixtureCs2=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -ControllerMaintenance
    if($calls.Prepare -ne 0 -or $ctx.Exited){throw 'CS2 allowed maintenance preparation.'}
    $script:fixtureCs2=$false;$st.ManagedInFlight=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -ControllerMaintenance
    if($calls.Prepare -ne 0 -or $ctx.Exited){throw 'Job allowed maintenance preparation.'}
    $st.ManagedInFlight=$false
    $m.ParentExitObservation=@{Process=$null}
    $script:fixtureParentExited=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -ControllerMaintenance
    if($calls.Prepare -ne 0 -or $ctx.Exited){throw 'Exited native parent allowed maintenance preparation.'}
    $script:fixtureParentExited=$false
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -ControllerMaintenance
    if($calls.Prepare -ne 1 -or $calls.Commit -ne 0 -or $st.ControllerMaintenanceTicket -cne $ticket -or
       -not $ctx.Exited -or $st.YieldForUpdate){throw 'Maintenance did not enter its own exact quiesce path.'}
    if((Complete-HomeControllerMaintenanceYield $m $st $false $true) -cne 'VerifiedTrayControllerMaintenanceUnconfirmed'){throw 'Undrained worker was acknowledged.'}
    $st.StarterQuitRequested=$true
    if((Complete-HomeControllerMaintenanceYield $m $st $true $true) -cne 'VerifiedTrayControllerMaintenanceUnconfirmed'){throw 'Ordinary quit/off race was acknowledged.'}
    $st.StarterQuitRequested=$false
    if($calls.Commit -ne 0){throw 'Rejected transition committed.'}
    $script:fixtureParentExited=$true
    if((Complete-HomeControllerMaintenanceYield $m $st $true $true) -cne 'VerifiedTrayControllerMaintenanceUnconfirmed' -or $calls.Commit -ne 0){
        throw 'Exited native parent allowed maintenance acknowledgement.'
    }
    $script:fixtureParentExited=$false
    if((Complete-HomeControllerMaintenanceYield $m $st $true $true) -cne 'VerifiedTrayControllerMaintenanceAcknowledged' -or $calls.Commit -ne 1){
        throw 'Maintenance drain did not acknowledge exact preparation.'
    }
    if((Complete-HomeControllerMaintenanceYield $m $st $true $true) -or $calls.Commit -ne 1){throw 'Maintenance acknowledgement callback replayed.'}
    'PASS: same-owner ordinary quit, bounded retries and distinct exact controller preparation/drain acknowledgement under real idle file fences.'
    $st.Quitting=$false;$st.Ready=$true;$st.YieldForUpdate=$false;$st.ControllerMaintenanceTicket=$null;$ctx.Exited=$false

    [IO.File]::WriteAllText($configPath,'fixture pair')
    $pairBefore=Get-HomeManagedFileDigest $configPath
    if(@(Read-HomeCenterPermissions).Count){throw 'Remote controls enabled by default'}
    Save-HomeCenterPermissions $actionsCenter
    if((Get-HomeManagedFileDigest $configPath) -cne $pairBefore){throw 'Saving consent changed the pairing'}
    $st.CenterCheckReady=$true
    $st.CenterChecking=$null
    $st.CenterReceipt=$null
    $st.CenterRestart=$false
    $st.CenterUpdates=$null
    $st.Ready=$true
    $m.Version='2026.12.24.17'
    $m.GitHubBoot=[pscustomobject]@{
        RemoteCenter=@{Restart=$null;Check={param([switch]$RemoteRequest) $RemoteRequest.IsPresent}}
        ControllerVersion='2026.12.24.18';StillOwnsRoute={$true}
    }
    $script:gameState='closed'
    $cfg=Read-HomeConfig
    $report=Get-HomeCenterPoll $m $st $cfg $true $true
    if('pause-agent' -cnotin $report.allowed -or 'resume-agent' -cin $report.allowed -or
       $report.versions.controller -cne '2026.12.24.18'){throw 'Incorrect ready capabilities or credentials'}
    $claim=@{Id=('p'*32);Action='pause-agent';Origin=$cfg.Origin;Token=$cfg.Token;Clock=[Diagnostics.Stopwatch]::StartNew()}
    if(-not (Test-HomeCenterJob @{id=$claim.Id;action=$claim.Action} $report) -or
       (Test-HomeCenterJob @{id=$claim.Id;action=$claim.Action;args='anything'} $report)){throw 'Claim fields not constrained'}
    $script:gameState='unknown'
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    if($st.Paused -or $st.CenterReceipt.Result -cne 'center_deferred'){throw 'Unverified CS2 state did not block Pause'}
    $script:gameState='closed'
    $claim.Id=('q'*32);$claim.Clock.Restart()
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    $paused=Get-HomeCenterPoll $m $st $cfg $true $false
    if(-not $st.Paused -or $st.Ready -or $paused.receipt.result -cne 'center_confirmed' -or
       ($paused.allowed -join ',') -cne 'resume-agent'){throw 'Paused receipt or active capability incorrect'}
    $claim.Action='resume-agent';$claim.Id=('r'*32);$claim.Clock.Restart()
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    if($st.Paused -or (Get-HomeCenterPoll $m $st $cfg $true $false).receipt){throw 'Resume reported before readiness'}
    $st.Ready=$true
    if((Get-HomeCenterPoll $m $st $cfg $true $true).receipt.result -cne 'center_confirmed'){throw 'Missing ready Resume receipt'}
    $claim.Action='check-updates';$claim.Id=('c'*32);$claim.Clock.Restart()
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    if(-not $st.CenterChecking -or $st.CenterUpdates.Updates.cafe -cne 'checking' -or
       $st.Quitting){throw 'Check did not request discovery alone'}
    $st.CenterChecking=$null

    $claim.Action='restart-agent';$claim.Id=('s'*32);$claim.Clock.Restart()
    $ctx.Exited=$false
    [IO.File]::WriteAllText($configPath,'fixture replacement pair')
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    if($ctx.Exited -or $st.CenterReceipt.Result -cne 'center_deferred'){throw 'Stale consent survived changed pair bytes'}
    Save-HomeCenterPermissions $actionsCenter
    $st.ManagedInFlight=$true
    $claim.Id=('t'*32);$claim.Clock.Restart()
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    if($ctx.Exited){throw 'Restart accepted while busy'}
    $st.ManagedInFlight=$false
    $claim.Id=('u'*32);$claim.Clock.Restart()
    Invoke-HomeCenterRequest $m $st $view $wake $ctx $claim
    if(-not $ctx.Exited -or -not $st.CenterRestart -or -not $st.Quitting -or $st.YieldForUpdate -or
       $m.GitHubBoot.RemoteCenter.Restart.Id -cne $claim.Id){throw 'Restart did not request a verified, separate tray reentry'}
    'PASS: private Center consent, strict claims, protected lifecycle dispatch, fresh receipt and scoped discovery.'

    # Execute the actual worker's poll/receipt/next claim block with a
    # deterministic synthetic STA handoff interleaving. A successful v2 poll
    # can ignore an expired receipt and return a distinct newly claimed job;
    # this is transport evidence, not a server terminal acknowledgment.
    $worker=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-HomeAgentWork'},$true)
    $body=$worker.Extent.Text
    $begin=$body.IndexOf("            `$diagnosticStep='poll'",[StringComparison]::Ordinal)
    $end=$body.IndexOf('            }elseif($null -ne $answer.job)',[StringComparison]::Ordinal)
    if($begin -lt 0 -or $end -le $begin){throw 'Actual Center worker poll block missing.'}
    $pollBlock=[scriptblock]::Create($body.Substring($begin,$end-$begin)+'}')
    $realCenter=(Get-Command Get-HomeCenterPoll -CommandType Function).ScriptBlock
    function Get-HomeCenterPoll($Managed,$State,$Config,$Lease,[bool]$Ready){
        $wire=& $realCenter $Managed $State $Config $Lease $Ready
        if($case.ReplaceAt -ceq 'Snapshot'){$State.CenterReceipt=$replacement}
        return $wire
    }
    function Invoke-HomeAgentPoll($Config,$Ready,$RetryV2After,$Paused,$LauncherMissing,$SessionNegotiated,$ShutdownNegotiated,$Center){
        if($case.ReplaceAt -ceq 'Send'){$State.CenterReceipt=$replacement}
        if($Center.receipt.id -cne $old.Id){throw 'Actual outgoing wire receipt ID changed.'}
        return @{Version=2;CenterSent=$case.Sent;Answer=@{control_center_v1=$true;last_wake=$null;job=@{id=$case.Next;action='resume-agent'}}}
    }
    function ConvertTo-HomeWakeSummary {}
    foreach($case in @(
        @{Name='DistinctAfterTransport';ReplaceAt='';Sent=$true;Next=('b'*32);ExpectedReceipt='None';ExpectedJob=('b'*32)},
        @{Name='FallbackNoClaim';ReplaceAt='';Sent=$false;Next=('b'*32);ExpectedReceipt='Old';ExpectedJob=''},
        @{Name='ReplacementDuringSnapshot';ReplaceAt='Snapshot';Sent=$true;Next=('b'*32);ExpectedReceipt='New';ExpectedJob=''},
        @{Name='ReplacementDuringSend';ReplaceAt='Send';Sent=$true;Next=('b'*32);ExpectedReceipt='New';ExpectedJob=''},
        @{Name='UnexpectedSameId';ReplaceAt='';Sent=$true;Next=('a'*32);ExpectedReceipt='None';ExpectedJob=''}
    )){
        if($ReceiptRaceCase -cne 'All' -and $case.Name -cne $ReceiptRaceCase){continue}
        $cfg=Read-HomeConfig
        $old=@{Id=('a'*32);Action='pause-agent';Origin=$cfg.Origin;Token=$cfg.Token;Result='center_confirmed'}
        $replacement=@{Id=('n'*32);Action='check-updates';Origin=$cfg.Origin;Token=$cfg.Token;Result='center_checked'}
        $State=[hashtable]::Synchronized(@{Paused=$true;Quitting=$false;ManagedInFlight=$false;AdvancedBusy=$false;Ready=$false;CenterRequest=$null;
            CenterReceipt=$old;CenterChecking=$null;CenterUpdates=$null;CenterCheckReady=$true;LastWake=$null;LastPoll=[long]0;Connection='online'})
        $Managed=$m;$isReady=$false;$lease=[IO.MemoryStream]::new();$centerNegotiated=$true;$retryV2After=[long]0;$launcherMissing=$false;$sessionNegotiated=$false;$shutdownNegotiated=$false
        $diagnosticClock=[Diagnostics.Stopwatch]::StartNew()
        try{
            . $pollBlock
            $expectedReceipt=if($case.ExpectedReceipt -ceq 'Old'){$old}elseif($case.ExpectedReceipt -ceq 'New'){$replacement}else{$null}
            $expectedId=if($expectedReceipt){$expectedReceipt.Id}else{''}
            $actualId=if($State.CenterReceipt){$State.CenterReceipt.Id}else{''}
            $actualJob=if($State.CenterRequest){$State.CenterRequest.Id}else{''}
            if($actualId -cne $expectedId -or $actualJob -cne $case.ExpectedJob){throw "Receipt/next-claim race failed: $($case.Name)."}
        }finally{if($lease){$lease.Dispose()}}
    }
    'PASS: exact worker correlated receipt transport, distinct next claim, no old-ID replay, new completion preserved on snapshot/send race, and fallback refusal.'
}finally{
    foreach($handle in @($client,$sig,$wake,$pauseSignal,$resumeSignal,$pauseClient,$resumeClient)){if($handle){$handle.Dispose()}}
    foreach($leaf in @('activity.lock','desktop-session.lock','Device.json','ControlCenter.json')){[IO.File]::Delete((Join-Path $root $leaf))}
    [IO.Directory]::Delete($root,$false)
}
