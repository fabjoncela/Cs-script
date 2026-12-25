#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$review=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeFirstPersistentAcceptance.psm1') -PassThru -DisableNameChecking
function Assert-Equal($actual,$expected,[string]$label){if($actual -cne $expected){throw ($label+': '+$actual+' != '+$expected)}}
function Reject([scriptblock]$action,[string]$label){$bad=$false;try{$null=& $action}catch{$bad=$true};if(-not $bad){throw ('Accepted '+$label)}}
foreach($scenario in @('Managed','Rollback','Interrupted','ClaimChanged','RetireStale','BadRequestReceipt','SlowRequest')){
    $folder=Join-Path $base ('CafeHomeFirstPersistentFixture-'+[Guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($folder)
    $lock=[IO.FileStream]::new((Join-Path $folder 'github-home-first-persistent.lock'),'CreateNew','ReadWrite','None')
    try{
        & $review {
            param($root,$lease,$scenario)
            function Equal($actual,$expected,[string]$label){if($actual -cne $expected){throw ($label+': '+$actual+' != '+$expected)}}
            function Rejected([scriptblock]$action,[string]$label){$bad=$false;try{$null=& $action}catch{$bad=$true};if(-not $bad){throw ('Accepted '+$label)}}
            $id=@{owner='S-1-5-21-1-2-3-1001';version='2026.12.24.20';source=('a'*40);pairSha256=('1'*64);controllerSha256=('2'*64);agentSha256=('3'*64)
                  legacyAgentSha256=('4'*64);legacyRouteSha256=('5'*64);managedRouteSha256=('6'*64);committedBootSha256=('7'*64);routeJournalSha256=('8'*64);acceptanceNonce=('f'*64);session=1}
            $ctx=New-CafeHomeFirstPersistentContext $root $lease $id
            $now=[DateTime]::UtcNow.Ticks;$one=[TimeSpan]::FromSeconds(1).Ticks;$late=$now+[TimeSpan]::FromSeconds(31).Ticks
            Rejected {Initialize-CafeHomeFirstPersistentJournal $ctx $now} 'missing committed anchor'
            $seed=New-CafeHomeFirstPersistentAnchorSeed $ctx
            [IO.File]::WriteAllBytes($ctx.AnchorFile,$seed)
            Initialize-CafeHomeFirstPersistentJournal $ctx $now
            $oldJournal=[IO.File]::ReadAllBytes($ctx.File)
            $oldAnchor=[IO.File]::ReadAllBytes($ctx.AnchorFile)
            $before=Read-CafeHomeFirstPersistentJournal $ctx
            Equal $before.State.phase 'Prepared' 'prepared'
            Rejected {Initialize-CafeHomeFirstPersistentJournal $ctx $now} 'second begin'
            $wrong=$id.Clone();$wrong.pairSha256=('9'*64)
            $wrongContext=New-CafeHomeFirstPersistentContext $root $lease $wrong
            Rejected {Read-CafeHomeFirstPersistentJournal $wrongContext} 'changed pair journal'
            $o=@{AcceptanceNonce=$id.acceptanceNonce;PairSha256=$id.pairSha256;OwnerSid=$id.owner;Session=1;ControllerSha256=$id.controllerSha256;RouteSha256=$id.managedRouteSha256
                ExactRouteVerified=$true;LegacyRestoreAvailable=$true;ActiveReceiptPresent=$true;RouteJournalPresent=$true;ActiveReceiptSha256=$id.committedBootSha256;RouteJournalSha256=$id.routeJournalSha256
                RetainedBootSha256='';RetainedRouteJournalSha256='';Idle=$true;ManagedCandidateAbsent=$true;LegacyWorkerAbsent=$true;Status=@{}
                AgentOwnerSid=$id.owner;AgentSession=1;AgentPid=111;AgentStarted=$now;NativeProcessVerified=$true;ManagedSlotVerified=$true;ManagedShortcutVerified=$true
                AgentSha256=$id.agentSha256;ControllerPid=100;ManagedControllerCount=1;AgentParentPid=100}
            $counts=@{Starts=0;Restores=0;LegacyStarts=0;Retires=0;FailRestore=($scenario -ceq 'Interrupted');ChangeAfterClaim=$false;ObserveCalls=0;ObserveAdvance=0}
            $clock=@{Now=[long]$now}
            $local=@{
                Observe={
                    param($fence)
                    if(-not $fence -or -not $fence.CanWrite -or $fence.Name -ine (Join-Path $root 'activity.lock')){throw 'Missing shared activity fence'}
                    try{$other=[IO.FileStream]::new($fence.Name,'Open','Read','ReadWrite');$other.Dispose();throw 'Activity fence not exclusive'}catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
                    $counts.ObserveCalls++
                    if($counts.ChangeAfterClaim -and $counts.ObserveCalls -eq 2){$o.PairSha256=('9'*64)}
                    $clock.Now+=[TimeSpan]::FromSeconds($counts.ObserveAdvance).Ticks
                    return $o
                }.GetNewClosure()
                Clock={[long]$clock.Now}.GetNewClosure()
                StartManaged={
                    param($fence,$expected,[long]$before)
                    $counts.Starts++
                    $clock.Now+=[TimeSpan]::FromSeconds($(if($scenario -ceq 'SlowRequest'){16}else{1})).Ticks
                    $requested=if($scenario -ceq 'BadRequestReceipt'){$before-1}else{[long]$clock.Now}
                    return [pscustomobject]@{Status='ManagedStartRequested';RequestedUtcTicks=[long]$requested}
                }.GetNewClosure()
                RestoreLegacyRoute={
                    $counts.Restores++
                    if($counts.FailRestore){throw 'simulated native interruption'}
                    $o.RouteSha256=$id.legacyRouteSha256
                    return 'LegacyRouteVerified'
                }.GetNewClosure()
                RequestLegacyRestart={
                    param($fence,$expected,[long]$before)
                    $counts.LegacyStarts++;$clock.Now+=[TimeSpan]::FromSeconds(1).Ticks
                    return [pscustomobject]@{Status='LegacyRestartRequested';RequestedUtcTicks=[long]$clock.Now}
                }.GetNewClosure()
                RetireExactReceipt={
                    $counts.Retires++;$clock.Now+=[TimeSpan]::FromSeconds($(if($scenario -ceq 'RetireStale'){9}else{1})).Ticks;$o.ActiveReceiptPresent=$false;$o.RouteJournalPresent=$false;$o.RetainedBootSha256=$id.committedBootSha256;$o.RetainedRouteJournalSha256=$id.routeJournalSha256
                    return 'ExactReceiptsRetained'
                }.GetNewClosure()
            }
            function Step($context,$adapter,[string]$action,[long]$at){
                $clock.Now=$at
                Invoke-CafeHomeFirstPersistentStep $context $adapter $action $at
            }
            $o.PairSha256=('9'*64)
            Equal (Step $ctx $local Start $now) 'FirstPersistentDeferred' 'changed pair'
            Equal $counts.Starts 0 'no unsafe start'
            $o.PairSha256=$id.pairSha256
            if($scenario -ceq 'ClaimChanged'){
                $counts.ChangeAfterClaim=$true;$counts.ObserveCalls=0
                Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'pair changed after durable claim'
                Equal $counts.Starts 0 'no start after pair changed'
                Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.phase 'ManagedStartClaimed' 'claim retained'
                Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'changed pair never replayed'
                return
            }
            if($scenario -ceq 'SlowRequest'){
                Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'slow native request receipt refused'
                Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.phase 'ManagedStartArmed' 'slow submission uncertainty retained'
                Equal (Step $ctx $local ObserveManaged ($now+17*$one)) 'FirstPersistentNeedsReview' 'slow submission cannot claim readiness'
                Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'slow submission cannot replay'
                return
            }
            if($scenario -ceq 'BadRequestReceipt'){
                Equal (Step $ctx $local Start $now) 'ManagedStartUnconfirmed' 'native request tick before submission refused'
                Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.phase 'ManagedStartArmed' 'unknown actual receipt retained'
                Equal (Step $ctx $local ObserveManaged ($now+$one)) 'FirstPersistentNeedsReview' 'unconfirmed actual request cannot confirm ready'
                Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'no replay after invalid receipt'
                return
            }
            Equal (Step $ctx $local Start $now) 'ManagedStartRequestedNotConfirmed' 'request not receipt'
            Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.managedRequest ($now+$one) 'actual managed request tick captured'
            Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'no repeated scheduler request'
            Equal $counts.Starts 1 'single start'
            $newJournal=[IO.File]::ReadAllBytes($ctx.File);$newAnchor=[IO.File]::ReadAllBytes($ctx.AnchorFile)
            [IO.File]::Delete($ctx.File)
            Rejected {Read-CafeHomeFirstPersistentJournal $ctx} 'deleted initialized journal'
            Rejected {Initialize-CafeHomeFirstPersistentJournal $ctx $now} 'deleted journal cannot reinitialize'
            [IO.File]::WriteAllBytes($ctx.File,$oldJournal)
            Rejected {Read-CafeHomeFirstPersistentJournal $ctx} 'old authenticated journal replay'
            [IO.File]::WriteAllBytes($ctx.File,$newJournal)
            [IO.File]::WriteAllBytes($ctx.AnchorFile,$oldAnchor)
            Rejected {Read-CafeHomeFirstPersistentJournal $ctx} 'old authenticated monotonic marker replay'
            [IO.File]::WriteAllBytes($ctx.AnchorFile,$newAnchor)
            Equal (Step $ctx $local Start $now) 'FirstPersistentNeedsReview' 'restored current receipts cannot repeat claim'
            Equal (Step $ctx $local ObserveManaged ($now+$one)) 'PersistentCheckInPending' 'missing status'
            if($scenario -ceq 'Managed'){
                $o.ManagedCandidateAbsent=$false;$o.Status=@{version=1;pid=111;started=($now-$one);lastPoll=$now;updated=$now;ready=$true;connection='online';paused=$false;advancedBusy=$false;packageBuild=$id.agentSha256.Substring(0,12)}
                $o.AgentStarted=$o.Status.started
                Equal (Step $ctx $local ObserveManaged ($now+$one)) 'PersistentCheckInPending' 'stale start'
                $o.Status.started=[long]($now+$one);$o.Status.lastPoll=$o.Status.started;$o.Status.updated=$o.Status.started;$o.AgentStarted=$o.Status.started
                $o.AgentParentPid=101
                Equal (Step $ctx $local ObserveManaged ($now+2*$one)) 'PersistentCheckInPending' 'wrong process parent'
                $o.AgentParentPid=100;$o.ManagedShortcutVerified=$false
                Equal (Step $ctx $local ObserveManaged ($now+2*$one)) 'PersistentCheckInPending' 'shortcut not verified'
                $o.ManagedShortcutVerified=$true
                $counts.ObserveAdvance=9
                Equal (Step $ctx $local ObserveManaged ($now+2*$one)) 'PersistentCheckInPending' 'observation elapsed past poll freshness'
                $counts.ObserveAdvance=0
                $o.Status.lastPoll=[long]($now+12*$one);$o.Status.updated=$o.Status.lastPoll
                Equal (Step $ctx $local ObserveManaged ($now+12*$one)) 'PersistentManagedCheckInConfirmed' 'exact fresh complete setup'
                Equal (Step $ctx $local Restore $late) 'FirstPersistentNeedsReview' 'confirmed cannot roll back'
                Equal $counts.Restores 0 'no rollback after good receipt'
            }else{
                Equal (Step $ctx $local Restore ($now+$one)) 'RecoveryDeferred' 'deadline before recovery'
                $o.ManagedCandidateAbsent=$false
                Equal (Step $ctx $local Restore $late) 'RecoveryDeferred' 'unknown candidate cannot restore'
                $o.ManagedCandidateAbsent=$true;$o.Idle=$false
                Equal (Step $ctx $local Restore $late) 'RecoveryDeferred' 'busy restore refused'
                $o.Idle=$true
                $o.RouteSha256=('9'*64)
                Equal (Step $ctx $local Restore $late) 'RecoveryDeferred' 'foreign route refused'
                $o.RouteSha256=$id.managedRouteSha256
                $clock.Now=[long]$late
                if($scenario -ceq 'Interrupted'){
                    Equal (Step $ctx $local Restore $late) 'FirstPersistentNeedsReview' 'interruption retained'
                    Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.phase 'RollbackClaimed' 'durable claim before CAS'
                    Equal (Step $ctx $local Restore $late) 'FirstPersistentNeedsReview' 'no replay of interrupted restore'
                    Equal $counts.Restores 1 'single failed route operation'
                    Equal $counts.LegacyStarts 0 'no unsafe legacy start'
                }else{
                    Equal (Step $ctx $local Restore $late) 'LegacyRouteRestoredNotHealthy' 'route restored not ready'
                    Equal (Step $ctx $local RestartLegacy ($late+$one)) 'LegacyRestartRequestedNotConfirmed' 'legacy scheduler request only'
                    Equal (Step $ctx $local RestartLegacy ($late+$one)) 'FirstPersistentNeedsReview' 'no repeated legacy request'
                    Equal (Step $ctx $local Retire ($late+$one)) 'FirstPersistentNeedsReview' 'receipt not retired before check-in'
                    $o.AgentSha256=$id.legacyAgentSha256;$o.LegacyWorkerAbsent=$false
                    $o.Status=@{version=1;pid=111;started=$now;lastPoll=$late;updated=$late;ready=$true;connection='online';packageBuild='legacy'}
                    $o.AgentStarted=$now
                    Equal (Step $ctx $local ObserveLegacy ($late+2*$one)) 'LegacyCheckInPending' 'stale old legacy process'
                    $o.Status.started=[long]($late+2*$one);$o.Status.lastPoll=$o.Status.started;$o.Status.updated=$o.Status.started;$o.AgentStarted=$o.Status.started
                    $counts.ObserveAdvance=9
                    Equal (Step $ctx $local ObserveLegacy ($late+3*$one)) 'LegacyCheckInPending' 'legacy observation elapsed past health freshness'
                    $counts.ObserveAdvance=0
                    $o.Status.lastPoll=[long]($late+12*$one);$o.Status.updated=$o.Status.lastPoll
                    Equal (Step $ctx $local ObserveLegacy ($late+12*$one)) 'LegacyCheckInConfirmedReceiptRetained' 'fresh legacy ready'
                    Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.legacyRequest ($late+2*$one) 'actual legacy request tick captured'
                    $clock.Now=[long]($late+12*$one)
                    if($scenario -ceq 'RetireStale'){
                        Equal (Step $ctx $local Retire ($late+12*$one)) 'RecoveryNeedsReview' 'retire callback elapsed beyond fresh health'
                        Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.phase 'RetireClaimed' 'uncertain retirement claim retained'
                        Equal (Step $ctx $local Retire ($late+12*$one)) 'FirstPersistentNeedsReview' 'retire never replayed'
                        return
                    }
                    Equal (Step $ctx $local Retire ($late+12*$one)) 'PreviousHomeRouteRestoredHealthy' 'verified exact archived receipts and legacy health'
                    Equal (Read-CafeHomeFirstPersistentJournal $ctx).State.phase 'LegacyRestored' 'durable recovery result'
                    Equal $counts.Restores 1 'restore once'
                    Equal $counts.LegacyStarts 1 'legacy start once'
                    Equal $counts.Retires 1 'exact retire once'
                }
            }
            # Changing encrypted receipt bytes must fail, not reset or start anew.
            $bytes=[IO.File]::ReadAllBytes($ctx.File);$bytes[0]=$bytes[0] -bxor 255
            [IO.File]::WriteAllBytes($ctx.File,$bytes)
            Rejected {Read-CafeHomeFirstPersistentJournal $ctx} 'tampered protected record'
        } $folder $lock $scenario
    }finally{
        $lock.Dispose()
        if([IO.Path]::GetDirectoryName($folder) -ieq $base -and [IO.Path]::GetFileName($folder) -cmatch '\ACafeHomeFirstPersistentFixture-[a-f0-9]{32}\z' -and ([IO.File]::GetAttributes($folder)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
            foreach($name in @('github-home-first-persistent.lock','github-home-first-persistent.v1','github-home-first-persistent.anchor.v1','activity.lock')){[IO.File]::Delete((Join-Path $folder $name))}
            [IO.Directory]::Delete($folder,$false)
        }
    }
}
'PASS: native DPAPI first-persistent journal, single scheduler claim, exact fresh managed health/shortcut, protected rollback path and no interrupted replay. Mock native adapters only; no setup, route or process changed.'
