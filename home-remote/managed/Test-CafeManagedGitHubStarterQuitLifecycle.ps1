#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterQuitLifecycle.psm1') -PassThru -Force
$poll=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterPoll.psm1') -PassThru -Force
$test=[IO.Path]::Combine([IO.Path]::GetTempPath(),('CafeStarterQuitTest-'+[guid]::NewGuid().ToString('N')))
$root=Join-Path $test 'HomeStarter'
$null=[IO.Directory]::CreateDirectory($root)
$stop=[Threading.ManualResetEvent]::new($false)
try{
    [IO.File]::WriteAllBytes((Join-Path $root 'starter-enrollment.v1'),[byte[]](1,2,3))
    $ctx=@{Root=$root;Owner='S-1-5-21-101-102-103-104';Controller=('a'*64);PairTag=('b'*64);Logon='S-1-5-5-1-2';Session=[int]2;Boot=('c'*16)}
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$started=$self.StartTime.ToUniversalTime().Ticks}finally{$self.Dispose()}
    $context=@{Open=$true;Exited=$false;Conditions=@{ExplicitLocalQuit=$true;WorkerDrained=$true;JobIdle=$true;OwnerGateHeld=$true;NotPaused=$true}}
    $active={$context.Open}.GetNewClosure()
    $agentGone={param($id,$s) return ($context.Exited -and $id -eq $PID -and $s -eq $started)}.GetNewClosure()
    $drain={$context.Conditions}.GetNewClosure()
    $transition=& $life {Get-Command Invoke-CafeManagedStarterLifecycleTransition}
    $epoch=& $life {Get-Command Get-CafeManagedStarterArmedEpoch}
    $r=& $transition $ctx Running $PID $started '' $active
    if(-not $r -or $r.status -cne 'Running' -or (& $epoch $ctx $active $agentGone)){throw 'Running agent exposed a remote arm.'}
    foreach($field in @('ExplicitLocalQuit','WorkerDrained','JobIdle','OwnerGateHeld','NotPaused')){
        $context.Conditions[$field]=$false
        if(& $transition $ctx ArmAfterDrainedQuit $PID $started $r.epoch $active $drain){throw "Missing $field allowed remote arm."}
        $context.Conditions[$field]=$true
    }
    if(& $transition $ctx ArmAfterDrainedQuit $PID $started ('f'*32) $active $drain){throw 'A stale tray epoch armed the listener.'}
    $context.Open=$false
    if(& $transition $ctx ArmAfterDrainedQuit $PID $started $r.epoch $active $drain){throw 'Off/removal did not win.'}
    $context.Open=$true
    $arm=& $transition $ctx ArmAfterDrainedQuit $PID $started $r.epoch $active $drain
    if(-not $arm -or $arm.status -cne 'QuitArmed' -or $arm.epoch -ceq $r.epoch -or (& $epoch $ctx $active $agentGone)){throw 'Quit did not rotate or waited for no real process exit.'}
    $context.Exited=$true
    if((& $epoch $ctx $active $agentGone) -cne $arm.epoch){throw 'Protected explicit quit was not visible after worker exit.'}
    foreach($field in @('Owner','PairTag','Controller','Logon','Boot','Session')){
        $old=$ctx[$field]
        $ctx[$field]=switch($field){Owner{'S-1-5-21-101-102-103-105'} Logon{'S-1-5-5-1-3'} Boot{'d'*16} Session{[int]3} default{'e'*64}}
        if(& $epoch $ctx $active $agentGone){throw "Old protected authorization survived wrong $field."}
        $ctx[$field]=$old
    }
    $context.Open=$false
    if(& $epoch $ctx $active $agentGone){throw 'Off did not annul an existing arm.'}
    $context.Open=$true
    $unrecorded={@{PreviousAgentExited=$true;RequestAlreadyRecorded=$false}}
    if(& $transition $ctx ReserveStartAttempt $PID $started $arm.epoch $active $unrecorded){throw 'Unrecorded request consumed the arm.'}
    $recorded={@{PreviousAgentExited=$true;RequestAlreadyRecorded=$true}}
    $attempt=& $transition $ctx ReserveStartAttempt $PID $started $arm.epoch $active $recorded
    if(-not $attempt -or $attempt.status -cne 'StartAttempted' -or
       (& $epoch $ctx $active $agentGone) -or
       (& $transition $ctx ReserveStartAttempt $PID $started $arm.epoch $active $recorded)){throw 'An uncertain attempt left a second durable allowance.'}
    $r=& $transition $ctx Running $PID $started '' $active
    $d=& $transition $ctx Disarm $PID $started $r.epoch $active
    if(-not $d -or $d.status -cne 'Disarmed' -or (& $epoch $ctx $active $agentGone)){throw 'Normal quit/disarm exposed Start.'}
    [IO.File]::WriteAllBytes((Join-Path $root 'starter-quit-lifecycle.v1'),[byte[]](3,2,1))
    if(& $epoch $ctx $active $agentGone){throw 'Tampered bytes granted Start.'}

    $tokens=$null;$errors=$null
    $agentScript=Join-Path $PSScriptRoot '../HomeRemote.ps1'
    $ast=[Management.Automation.Language.Parser]::ParseFile($agentScript,[ref]$tokens,[ref]$errors)
    if($errors){throw ($errors -join [Environment]::NewLine)}
    foreach($name in @('Get-HomeManagedStarterLifecycle','Update-HomeManagedStarterTrayReadiness','Set-HomeManagedStarterQuitIntent','Complete-HomeManagedStarterQuit')){
        $node=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not $node){throw "Missing actual tray entry point: $name"}
        . ([scriptblock]::Create($node.Extent.Text))
    }
    # The managed tray lifecycle is created at a verified boot. A newly
    # installed receiver cannot add arming to an already-open tray until
    # the explicit normal restart; no old portable path is consulted.
    $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';StarterLifecycle=$null}
    $managed=@{GitHubStartupOnly=$true;GitHubBoot=$boot}
    if(Get-HomeManagedStarterLifecycle $managed){throw 'Unenrolled boot exposed arm controls.'}
    $witness=@{Ready=$true;Calls=0;Throw=$false;NonBoolean=$false}
    $lifecycle=@{
        Start={if(-not $witness.Ready){return};$witness.Calls++;return @{epoch=('fixture-'+$witness.Calls)}}.GetNewClosure()
        Check={if($witness.Throw){throw 'inert heartbeat failure'};if($witness.NonBoolean){return 'not a boolean'};return [bool]$witness.Ready}.GetNewClosure()
        Arm={throw 'Status test must never arm the receiver'}
    }
    $boot.StarterLifecycle=$lifecycle
    if(-not (Get-HomeManagedStarterLifecycle $managed)){throw 'Verified restarted Boot could not expose Starter lifecycle.'}
    $ui=@{Ticket=$null;Ready=$false}
    if(-not (Update-HomeManagedStarterTrayReadiness $lifecycle $ui) -or $ui.Ticket.epoch -cne 'fixture-1'){throw 'First fresh Running epoch not observed.'}
    $witness.Ready=$false
    if((Update-HomeManagedStarterTrayReadiness $lifecycle $ui) -or $ui.Ticket -or $ui.Ready){throw 'Lost heartbeat retained a stale Start ticket.'}
    $witness.Ready=$true
    if(-not (Update-HomeManagedStarterTrayReadiness $lifecycle $ui) -or $ui.Ticket.epoch -cne 'fixture-2'){throw 'Recovered receiver reused old Start ticket.'}
    $witness.Throw=$true
    if((Update-HomeManagedStarterTrayReadiness $lifecycle $ui) -or $ui.Ticket -or $ui.Ready){throw 'Failed verification retained Start authority.'}
    $witness.Throw=$false;$witness.NonBoolean=$true
    if((Update-HomeManagedStarterTrayReadiness $lifecycle $ui) -or $ui.Ticket -or $ui.Ready){throw 'Non-Boolean verification granted Start authority.'}
    $setup=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'},$true).Extent.Text
    if($setup -cnotmatch "RegisteredStartRequested[^`r`n]*quit the Agent normally, then Start Home Agent locally" -or
       $setup -cnotmatch "RegisteredStartNotVerified[^`r`n]*Restart the Agent normally using local Start Home Agent"){
        throw 'First-enrollment Settings did not explain the required local normal restart.'
    }
    $trayState=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$true;StarterQuitRequested=$false;ManagedInFlight=$false;AdvancedBusy=$false;YieldForUpdate=$false})
    $sample=@{Calls=0}
    $route=@{Arm={param($t,$d) $sample.Calls++; $sample.Evidence=$d}.GetNewClosure()}
    if(-not (Set-HomeManagedStarterQuitIntent $trayState $false)){throw 'Normal tray quit failed.'}
    Complete-HomeManagedStarterQuit $route 'sample' $trayState $true $true
    if($sample.Calls){throw 'Normal tray quit armed.'}
    $trayState.Quitting=$false;$trayState.Paused=$true
    if(Set-HomeManagedStarterQuitIntent $trayState $true){throw 'Paused tray allowed armed quit.'}
    $trayState.Paused=$false;$trayState.ManagedInFlight=$true
    if(Set-HomeManagedStarterQuitIntent $trayState $true){throw 'Busy tray allowed armed quit.'}
    $trayState.ManagedInFlight=$false
    if(-not (Set-HomeManagedStarterQuitIntent $trayState $true)){throw 'Explicit tray quit did not set an arm intent.'}
    Complete-HomeManagedStarterQuit $route 'sample' $trayState $false $true
    Complete-HomeManagedStarterQuit $route 'sample' $trayState $true $false
    $trayState.YieldForUpdate=$true
    Complete-HomeManagedStarterQuit $route 'sample' $trayState $true $true
    if($sample.Calls){throw 'Undrained, unowned or maintenance tray exit armed.'}
    $trayState.YieldForUpdate=$false
    Complete-HomeManagedStarterQuit $route 'sample' $trayState $true $true
    if($sample.Calls -ne 1 -or -not $sample.Evidence.ExplicitLocalQuit){throw 'Trusted tray hook did not forward exact drainage evidence.'}

    $loop=& $poll {Get-Command Invoke-CafeManagedStarterReceiverLoopCore}
    $runs=@{Calls=0;Completed=0;Fresh=$true}
    $fresh={$runs.Fresh}.GetNewClosure()
    $complete={$runs.Completed++}.GetNewClosure()
    $observe={param($s) if($s.Count){throw 'An old barrier survived receiver restart.'};$runs.Calls++;return 'ConsumedOutcomeUnknown'}.GetNewClosure()
    if((& $loop $stop $fresh $observe $complete) -cne 'StartAttemptConsumed' -or $runs.Calls -ne 1 -or $runs.Completed -ne 1){throw 'Uncertain start was retried or left eligible.'}
    $residency=@{Polls=0;Requests=0;Beats=0}
    $stay={
        param($state)
        $residency.Polls++
        if($residency.Polls -eq 1){
            $state.BarrierEpoch='old'
            $residency.Requests++
            return 'LaunchRequestedAwaitAgent'
        }
        if($state.Count){throw 'A completed arm left its previous ready lease active.'}
        $null=$stop.Set()
        return 'NotReady'
    }.GetNewClosure()
    $beat={$residency.Beats++}.GetNewClosure()
    if((& $loop $stop $fresh $stay {$true} $beat) -cne 'StoppedLocally' -or
       $residency.Polls -ne 2 -or $residency.Requests -ne 1 -or $residency.Beats -ne 1){throw 'Persistent receiver did not retire the consumed arm and remain not ready.'}
    $null=$stop.Reset()
    $runs.Fresh=$false
    if((& $loop $stop $fresh $observe $complete) -cne 'AuthorityEnded' -or $runs.Calls -ne 1){throw 'Retired receiver kept polling.'}
    $null=$stop.Set()
    $runs.Fresh=$true
    if((& $loop $stop $fresh $observe $complete) -cne 'StoppedLocally' -or $runs.Calls -ne 1){throw 'Native stop did not end receiver polling.'}
    'PASS protected explicit tray Quit, fixed receiver lifetime, and no uncertain retry'
}finally{
    $stop.Dispose()
    # Disposable folder created above; remove only its fixed entries.
    foreach($name in @('starter-enrollment.v1','starter-quit-lifecycle.v1','starter-quit-lifecycle.lock')){[IO.File]::Delete((Join-Path $root $name))}
    [IO.Directory]::Delete($root)
    [IO.Directory]::Delete($test)
}
