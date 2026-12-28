#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking
$area=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeUpdateState-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $area 'Managed'
$null=[IO.Directory]::CreateDirectory($root)
$pairRoot=Join-Path $area 'HomeRemote'
$null=[IO.Directory]::CreateDirectory($pairRoot)
$pairFile=Join-Path $pairRoot 'Device.json'
[IO.File]::WriteAllText($pairFile,'{"fixture":true}')
$lock=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
$agentPath=Join-Path $root 'HomeRemote.ps1'
$launcherPath=Join-Path $root 'cafe.bat'
[IO.File]::WriteAllLines($agentPath,@(
    '# CAFE_GITHUB_MANAGED_HOME_TRAY_V1'
    '# CAFE_GITHUB_MANAGED_HOME_TRIAL_V1'
    '# CAFE_GITHUB_MANAGED_HOME_SETTINGS_HANDOFF_V1'
))
# A Cafe UI-only change leaves the controller-facing desktop entry intact.
$feature='New Cafe profile display'
[IO.File]::WriteAllLines($launcherPath,@('@echo off','# CAFE_MANAGED_LAUNCH_V1','# POWERSHELL_GUI',("'"+$feature+"'")))
$launcherSha=(Get-FileHash -LiteralPath $launcherPath).Hash.ToLowerInvariant()
$agent=[IO.FileStream]::new($agentPath,'Open','Read','Read')
$launcher=[IO.FileStream]::new($launcherPath,'Open','Read','Read')
$enrollment=@{owner='S-1-5-21-1-2-3-1001';controller='a'*64;version='2026.12.23.1';source='b'*40}
$base=@{Root=$root;Lock=$lock;Enrollment=$enrollment}
$slot=@{Status='RetainedProofVerifiedHeld';Family='Home';Version='2026.12.23.2';SourceSha='c'*40;
        AgentPath=$agentPath;LauncherPath=$launcherPath;LauncherSha256=$launcherSha;Handles=@($agent,$launcher)}
$nonce='e'*64
$pilotUsed=$null
function Reject([scriptblock]$Case){
    $thrown=$false
    try{$null=& $Case}catch{$thrown=$true}
    if(-not $thrown){throw ('An invalid update transition was accepted: '+ $Case.ToString())}
}
try{
    $seed=Update-CafeGitHubHomeSelection @base -Operation Read
    if($seed.Active -cne $enrollment.version -or $seed.Pending){throw 'Wrong initial update state.'}
    $pending=Update-CafeGitHubHomeSelection @base -Operation Begin -Slot $slot -Nonce $nonce
    if($pending.Pending -cne $slot.Version -or $pending.Active -cne $enrollment.version){throw 'An unconfirmed update became active.'}
    Reject {Update-CafeGitHubHomeSelection @base -Operation Confirm -Slot $slot -Nonce ('f'*64)}
    $old=Update-CafeGitHubHomeSelection @base -Operation Rollback
    if($old.Active -cne $enrollment.version -or $old.High -cne $slot.Version -or $old.Pending){throw 'Interrupted boot did not restore the last working choice.'}
    Reject {Update-CafeGitHubHomeSelection @base -Operation Begin -Slot $slot -Nonce $nonce}
    $slot.Version='2026.12.23.3'
    $null=Update-CafeGitHubHomeSelection @base -Operation Begin -Slot $slot -Nonce $nonce
    $wrong=$slot.Clone();$wrong.SourceSha='d'*40
    Reject {Update-CafeGitHubHomeSelection @base -Operation Confirm -Slot $wrong -Nonce $nonce}
    $rebindModule=Get-Module CafeManagedGitHubHomeUpdateState
    $newDigest='1'*64
    Reject {& $rebindModule {param($r,$l,$e,$n) New-CafeGitHubHomeUpdateControllerStatePlan $r $l $e $n} $root $lock $enrollment $newDigest}
    $next=Update-CafeGitHubHomeSelection @base -Operation Confirm -Slot $slot -Nonce $nonce
    if($next.Active -cne $slot.Version -or $next.Source -cne $slot.SourceSha -or $next.Pending){throw 'Fresh update confirmation did not promote the exact candidate.'}
    $other=$base.Clone();$other.Enrollment=$enrollment.Clone();$other.Enrollment.controller='0'*64
    Reject {Update-CafeGitHubHomeSelection @other -Operation Read}
    # Drive the real controller transaction with inert tray callbacks. No
    # Windows task, live agent, or dashboard is touched by this fixture.
    $controller=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    $fixture=[pscustomobject]@{Root=$root;Slot=$slot.Clone();Outcome='fail';Proof=$true;Polls=0;Declines=0;Calls=[Collections.Generic.List[string]]::new();Idle=$true;Payload=$null;ReceiptPath=$null}
    $fixture.Slot.Version='2026.12.23.4'
    $fixture.Slot.SourceSha='4'*40
    $fixture.Slot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {} -Force
    $parseErrors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path $PSScriptRoot) 'HomeRemote.ps1'),[ref]$null,[ref]$parseErrors)
    $health=$ast.Find({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq 'Confirm-HomeGitHubTrayUpdate'},$true)
    if($parseErrors -or -not $health){throw 'Could not read the exact tray health gate.'}
    # Invoke the exact health gate from a separate script file, as native
    # controller startup invokes its actual verified tray payload.
    $fixture.Payload=Join-Path $root 'fixture-trial-payload.ps1'
    $fixtureBody=@'
param($b,$f)
$script:UpdateFixture=$f
        function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code,$Failure){ }
        function Test-HomeGitHubAgentDispatch($Managed,[switch]$VerifyRelease){[bool]$VerifyRelease}
        function Test-HomeAgentCS2Session { -not $script:UpdateFixture.Idle }
        function Read-HomeConfig { @{Origin='mock-only';Token='fixture-only'} }
        function Call-Home($Origin,$Token,$Route,$Payload){
            if($Origin -cne 'mock-only' -or $Token -cne 'fixture-only' -or $Route -cne '/device/v2/poll' -or
               $Payload.ready -ne $false -or @($Payload.allowed).Count -ne 0){throw 'Unsafe fixture trial poll.'}
            $script:UpdateFixture.Polls++
            @{job=$null}
        }

Confirm-HomeGitHubTrayUpdate @{GitHubStartupOnly=$true;GitHubBoot=$b;Version=$b.Slot.Version} $null
'@
    $fixtureBody=$fixtureBody.Replace('param($b,$f)',('param($b,$f)'+[Environment]::NewLine+$health.Extent.Text))
    [IO.File]::WriteAllText($fixture.Payload,$fixtureBody,[Text.UTF8Encoding]::new($false))
    & $controller {
        param($f)
        $script:UpdateFixture=$f
        function script:Test-CafeManagedCS2Idle {$script:UpdateFixture.Idle}
        function script:Enter-CafeManagedActivityFence($Root) {
            [IO.FileStream]::new((Join-Path $Root 'fixture-activity.lock'),'OpenOrCreate','ReadWrite','None')
        }
        function script:Save-CafeGitHubHomeUpdateCandidate {
            param($CurrentVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256)
            if(-not $script:UpdateFixture.Proof){throw 'Rejected candidate build proof.'}
            if([version]$script:UpdateFixture.Slot.Version -le [version]$CurrentVersion){return 'UpToDate'}
            return $script:UpdateFixture.Slot
        }
        function script:Invoke-CafeGitHubHomeTrayFromVerifiedBoot($Boot) {
            $script:UpdateFixture.Calls.Add($Boot.Slot.Version)
            if($Boot.UpdateTrial){
                if($script:UpdateFixture.Outcome -ceq 'fail'){
                    # Refuse one otherwise healthy request, within this test only.
                    $Boot.UpdateTrial.Confirm={
                        param($v,$source,$nonce,$ticks,$process)
                        if($v -ceq $Boot.Slot.Version -and $source -ceq $Boot.Slot.SourceSha -and
                           $nonce -ceq $Boot.UpdateTrial.Nonce -and $ticks -gt 0 -and $process -eq $PID){
                            $script:UpdateFixture.Declines++
                        }
                        return $false
                    }
                }
                if($script:UpdateFixture.Outcome -ceq 'receipt-lost'){[IO.File]::Delete($script:UpdateFixture.ReceiptPath)}
                # Load the actual separate script health function, as in production.
                $ok=& $script:UpdateFixture.Payload $Boot $script:UpdateFixture
                if(-not $ok){return 'VerifiedTrayTrialFailed'}
            }
            return 'VerifiedTrayClosed'
        }
    } $fixture
    $record=$enrollment.Clone()
    $record.verifierPath='fixture';$record.rootPath='fixture';$record.verifier='1'*64;$record.root='2'*64
    $boot=[pscustomobject]@{Slot=$slot;HandoffLock=$lock;Record=$record;UpdateState=$next;StillOwnsRoute={$true};UpdateTrial=$null}
    foreach($incompatible in @('Proof','Digest','Mode','MissingHeldPayload')){
        $fixture.Proof=($incompatible -cne 'Proof')
        $fixture.Slot.LauncherSha256=if($incompatible -ceq 'Digest'){'0'*64}else{$launcherSha}
        $fixture.Slot.Family=if($incompatible -ceq 'Mode'){'Core'}else{'Home'}
        $fixture.Slot.Handles=if($incompatible -ceq 'MissingHeldPayload'){@($agent)}else{@($agent,$launcher)}
        $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
        $state=Update-CafeGitHubHomeSelection @base -Operation Read
        if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne $next.Active -or
           $state.Active -cne $next.Active -or $state.High -cne $next.High -or $state.Pending -or $fixture.Polls){
            throw "Rejected candidate reached trial or changed selection ($incompatible)."
        }
        $fixture.Calls.Clear()
    }
    $fixture.Slot.Handles=@($agent,$launcher)
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    $rolled=Update-CafeGitHubHomeSelection @base -Operation Read
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.4,2026.12.23.3' -or $rolled.Active -cne '2026.12.23.3'){
        throw 'A failed candidate did not leave the exact old committed tray running.'
    }
    if($fixture.Polls -ne 1 -or $fixture.Declines -ne 1){throw 'The refused candidate did not reach the paired poll/confirmation boundary.'}
    $fixture.Slot.Version='2026.12.23.5';$fixture.Slot.SourceSha='5'*40;$fixture.Outcome='success';$fixture.Calls.Clear()
    $boot.UpdateState=$rolled
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    $good=Update-CafeGitHubHomeSelection @base -Operation Read
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.5' -or $good.Active -cne '2026.12.23.5'){
        throw 'A fresh tray check-in did not commit the trial. '+$exit
    }
    $payload=& $controller {param($candidate) Read-CafeGitHubHomeDesktopPayload $candidate} $fixture.Slot
    if((& ([scriptblock]::Create($payload))) -cne $feature -or $boot.Record.controller -cne $enrollment.controller){
        throw 'The retained controller did not accept the Cafe-only feature or preserve its route binding.'
    }
    $fixture.Idle=$false;$fixture.Calls.Clear();$boot.UpdateState=$good;$boot.Slot=$fixture.Slot
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.5'){throw 'A busy session did not keep the confirmed tray.'}
    # Arm one verified candidate locally in the inert fixture. Both the
    # exact production health function and the normal controller callback
    # run; the only simulated external surface is the no-job dashboard.
    $fixture.Idle=$true
    $fixture.Calls.Clear()
    $boot.Slot=$fixture.Slot.Clone()
    $fixture.Slot.Version='2026.12.23.6';$fixture.Slot.SourceSha='6'*40
    # A newly authorized pilot may only archive a fresh receipt when it
    # describes the exact authenticated current selection, never a future
    # or substituted candidate. Exercise real DPAPI rebind history too.
    & $controller {
        param($r,$b)
        $pair=Get-CafeControllerPairDigest @{Root=$r}
        $checked=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';ControllerReview=$false;Record=$b.Record;
            HandoffLock=$b.HandoffLock;StillOwnsRoute=$b.StillOwnsRoute;Slot=$b.Slot.Clone();
            UpdateState=@{Active='2026.12.23.5';Source='5'*40;High='2026.12.23.5';Pending=''}}
        $prior=[pscustomobject]@{schema=1;id=[guid]::NewGuid().ToString('N');issued=[DateTime]::UtcNow.Ticks;
            owner=$b.Record.owner;controller=$b.Record.controller;pair=$pair;beforeVersion='2026.12.23.3';beforeSource=('3'*40);
            candidateVersion='2026.12.23.5';candidateSource=('5'*40)}
        if((Get-CafeRollbackApprovalArchiveKind $r $checked $prior $pair) -cne 'SupersededSelected'){
            throw 'Exact healthy selected receipt could not be archived.'
        }
        foreach($case in @(@('candidateSource',('0'*40)),@('candidateVersion','2026.12.23.9'),
            @('pair',('0'*64)),@('owner','S-1-5-21-1-2-3-2000'),@('schema',2))){
            $changed=$prior|ConvertTo-Json -Compress|ConvertFrom-Json
            $changed.($case[0])=$case[1]
            if(Get-CafeRollbackApprovalArchiveKind $r $checked $changed $pair){throw ('Fresh mismatch permitted archive: '+$case[0])}
        }
        foreach($case in @(@('Pending','2026.12.23.6'),@('High','2026.12.23.6'),@('Source',('0'*40)),@('Active','2026.12.23.3'))){
            $state=$checked.UpdateState.Clone()
            $checked.UpdateState[$case[0]]=$case[1]
            if(Get-CafeRollbackApprovalArchiveKind $r $checked $prior $pair){throw ('Unconfirmed selection permitted archive: '+$case[0])}
            $checked.UpdateState=$state
        }
        $expired=$prior|ConvertTo-Json -Compress|ConvertFrom-Json
        $expired.candidateSource='0'*40;$expired.issued=[DateTime]::UtcNow.AddMinutes(-31).Ticks
        if((Get-CafeRollbackApprovalArchiveKind $r $checked $expired $pair) -cne 'Expired'){throw 'Existing expiry policy was lost.'}
        $oldImage=[Text.Encoding]::ASCII.GetBytes('inert old controller fixture')
        $prior.controller=& $script:Core {param($i) Get-CafeManagedSHA $i} $oldImage
        if(Get-CafeRollbackApprovalArchiveKind $r $checked $prior $pair){throw 'Unproven prior controller permitted archive.'}
        $history=Join-Path $r ('github-home-controller-rebind-history-'+$checked.Record.controller+'.v2')
        $item=[ordered]@{before=$prior.controller;after=$checked.Record.controller;old=[Convert]::ToBase64String($oldImage)}
        $record=[ordered]@{schema=2;id=[guid]::NewGuid().ToString('N');pair=$pair;route='fixture-verified-route';items=@($item,$item,$item,$item)}
        try{
            Publish-CafeControllerRebindFile $history (Protect-CafeControllerRebindRecovery @{Root=$r} $record)
            if((Get-CafeRollbackApprovalArchiveKind $r $checked $prior $pair) -cne 'SupersededReboundController'){
                throw 'Authenticated prior-controller archive did not authorize archival only.'
            }
            [IO.File]::Delete($history)
            $record.pair='0'*64
            Publish-CafeControllerRebindFile $history (Protect-CafeControllerRebindRecovery @{Root=$r} $record)
            if(Get-CafeRollbackApprovalArchiveKind $r $checked $prior $pair){throw 'Wrong-history pair permitted archival.'}
        }finally{[IO.File]::Delete($history)}
    } $root $boot
    $pilotPath=Join-Path $root 'github-home-local-rollback-trial.v1'
    $pilotApproval=& $controller {
        param($r,$b,$candidate,$path)
        $pair=Get-CafeControllerPairDigest @{Root=$r}
        $approval=New-CafeLocalRollbackTrialApproval $b $candidate $pair ([DateTime]::UtcNow.Ticks)
        $wrong=($approval|ConvertTo-Json -Compress|ConvertFrom-Json);$wrong.pair='8'*64
        Publish-CafeControllerRebindFile $path (Protect-CafeLocalRollbackTrial $r $wrong)
        if((Get-CafeLocalRollbackTrialVerdict $r $b $b.Slot $candidate).Code -cne 'PairChanged'){throw 'Wrong pairing was not diagnosed.'}
        [IO.File]::Delete($path)
        $expired=($approval|ConvertTo-Json -Compress|ConvertFrom-Json);$expired.issued=[DateTime]::UtcNow.AddMinutes(-31).Ticks
        Publish-CafeControllerRebindFile $path (Protect-CafeLocalRollbackTrial $r $expired)
        if((Get-CafeLocalRollbackTrialVerdict $r $b $b.Slot $candidate).Code -cne 'ReceiptOutsideWindow'){throw 'Expired approval was not diagnosed.'}
        [IO.File]::Delete($path)
        Publish-CafeControllerRebindFile $path (Protect-CafeLocalRollbackTrial $r $approval)
        $other=$candidate.Clone();$other.SourceSha='9'*40
        if((Get-CafeLocalRollbackTrialVerdict $r $b $b.Slot $other).Code -cne 'CandidateSourceMismatch'){throw 'Wrong candidate was not diagnosed.'}
        $newer=$candidate.Clone();$newer.Version='2026.12.23.7'
        if((Get-CafeLocalRollbackTrialVerdict $r $b $b.Slot $newer).Code -cne 'OlderTrialNotApplicable'){throw 'A stale lower-version receipt would block a newer ordinary update.'}
        [IO.File]::Delete($path)
        Publish-CafeControllerRebindFile $path (Protect-CafeLocalRollbackTrial $r $wrong)
        return $approval
    } $root $boot $fixture.Slot $pilotPath
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    $deferred=Update-CafeGitHubHomeSelection @base -Operation Read
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.5' -or
       $deferred.High -cne '2026.12.23.5' -or $deferred.Pending -or -not [IO.File]::Exists($pilotPath)){
        throw 'Invalid armed receipt did not defer candidate before Begin.'
    }
    $fixture.Calls.Clear()
    & $controller {
        param($r,$p,$approved)
        [IO.File]::Delete($p)
        Publish-CafeControllerRebindFile $p (Protect-CafeLocalRollbackTrial $r $approved)
    } $root $pilotPath $pilotApproval
    $pilotId=$pilotApproval.id
    $pilotUsed=Join-Path $root ('github-home-local-rollback-used-'+$pilotId+'.v1')
    $beforePolls=$fixture.Polls
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    $proofResult=Update-CafeGitHubHomeSelection @base -Operation Read
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.6,2026.12.23.5' -or
       $fixture.Polls -ne ($beforePolls+1) -or $proofResult.Active -cne '2026.12.23.5' -or
       $proofResult.High -cne '2026.12.23.6' -or $proofResult.Pending -or
       [IO.File]::Exists($pilotPath) -or -not [IO.File]::Exists($pilotUsed)){
        throw 'A one-use refusal did not preserve the exact prior selected runtime.'
    }
    $boot.UpdateState=$proofResult;$fixture.Calls.Clear()
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.5'){
        throw 'Consumed local refusal replayed the tested runtime.'
    }
    $fixture.Calls.Clear();$fixture.Outcome='success'
    $fixture.Slot.Version='2026.12.23.7';$fixture.Slot.SourceSha='7'*40
    # A stale receipt from an older controller, past its window and lower
    # candidate version, must remain byte-exact while ordinary update succeeds.
    $stale=$pilotApproval|ConvertTo-Json -Compress|ConvertFrom-Json
    $stale.issued=[DateTime]::UtcNow.AddHours(-1).Ticks
    $stale.controller='9'*64
    & $controller {
        param($r,$p,$approved)
        Publish-CafeControllerRebindFile $p (Protect-CafeLocalRollbackTrial $r $approved)
    } $root $pilotPath $stale
    $staleHash=(Get-FileHash -LiteralPath $pilotPath).Hash
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    $ordinary=Update-CafeGitHubHomeSelection @base -Operation Read
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.7' -or
       $ordinary.Active -cne '2026.12.23.7' -or $ordinary.Pending -or -not [IO.File]::Exists($pilotPath) -or
       (Get-FileHash -LiteralPath $pilotPath).Hash -cne $staleHash){
        throw 'Older unrelated receipt stopped or changed an ordinary verified update.'
    }
    [IO.File]::Delete($pilotPath)
    $boot.UpdateState=$ordinary;$boot.Slot=$fixture.Slot.Clone()
    $fixture.Calls.Clear();$fixture.Outcome='receipt-lost';$fixture.ReceiptPath=$pilotPath
    $boot.Slot=$boot.Slot.Clone();$fixture.Slot.Version='2026.12.23.8';$fixture.Slot.SourceSha='8'*40
    & $controller {
        param($r,$p,$b,$candidate)
        $pair=Get-CafeControllerPairDigest @{Root=$r}
        Publish-CafeControllerRebindFile $p (Protect-CafeLocalRollbackTrial $r (New-CafeLocalRollbackTrialApproval $b $candidate $pair ([DateTime]::UtcNow.Ticks)))
    } $root $pilotPath $boot $fixture.Slot
    $exit=& $controller {param($b) Invoke-CafeGitHubHomeUpdateAtSignIn $b} $boot
    $lost=Update-CafeGitHubHomeSelection @base -Operation Read
    if($exit -cne 'VerifiedTrayClosed' -or ($fixture.Calls -join ',') -cne '2026.12.23.8,2026.12.23.7' -or
       $lost.Active -cne '2026.12.23.7' -or $lost.High -cne '2026.12.23.8' -or $lost.Pending){
        throw 'Armed receipt loss during the checked trial silently promoted the candidate.'
    }
    $loop=@{Opened=0;Closed=0;Yields=1;StartupChecks=0;Remote=$false;RestartId=$null;Handoff=$lock;Pair=''}
    & $controller {
        param($f)
        $script:IdleLoopFixture=$f
        function script:Open-CafeCommittedGitHubHomeAtSignIn {
            param($PairedUserSid,$AuthenticatedControllerSha256)
            $script:IdleLoopFixture.Opened++
            $mock=[pscustomobject]@{UpdateState=@{Active='fixture'};HandoffLock=$script:IdleLoopFixture.Handoff}
            $mock|Add-Member -MemberType ScriptMethod -Name Dispose -Value {$script:IdleLoopFixture.Closed++}
            return $mock
        }
        function script:Get-CafeHomeStartupPreferenceFromBoot {
            param($Boot,$Operation)
            if($Operation -cne 'Consume'){throw 'Unexpected startup preference operation.'}
            $script:IdleLoopFixture.StartupChecks++
            if($script:IdleLoopFixture.StartupChecks -eq 1){return 'ManualStartAuthorized'}
            return 'StartupDisabled'
        }
        function script:Invoke-CafeGitHubHomeUpdateAtSignIn {
            param($Boot)
            if($script:IdleLoopFixture.Remote){
                $Boot.RemoteCenter.Restart=@{Id='r'*32;Pair=$script:IdleLoopFixture.Pair;Result='center_deferred'}
                return 'VerifiedTrayRestartRequested'
            }
            if($script:IdleLoopFixture.Yields){
                $script:IdleLoopFixture.Yields--
                return 'VerifiedTrayYieldForUpdate'
            }
            return 'VerifiedTrayClosed'
        }
        function script:Invoke-CafeGitHubHomeTrayFromVerifiedBoot {
            param($Boot)
            $restart=$Boot.RemoteCenter.ConfirmRestart
            if($restart.Result -cne 'center_confirmed' -or $Boot.ControllerVersion -cne '2026.12.24.999'){
                throw 'Restart evidence did not reach the new verified tray.'
            }
            $script:IdleLoopFixture.RestartId=$restart.Id
            return 'VerifiedTrayClosed'
        }
    } $loop
    $exit=Invoke-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $enrollment.owner -AuthenticatedControllerSha256 $enrollment.controller
    if($exit -cne 'VerifiedTrayClosed' -or $loop.Opened -ne 2 -or $loop.Closed -ne 2 -or $loop.StartupChecks -ne 1){throw 'Idle handoff did not restart exactly once, or normal Quit restarted.'}
    $loop.Opened=0;$loop.Closed=0;$loop.StartupChecks=0;$loop.Remote=$true
    $loop.Pair=(Get-FileHash -LiteralPath $pairFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $exit=Invoke-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $enrollment.owner -AuthenticatedControllerSha256 $enrollment.controller -ControllerVersion '2026.12.24.999'
    if($exit -cne 'VerifiedTrayClosed' -or $loop.Opened -ne 2 -or $loop.Closed -ne 2 -or
       $loop.StartupChecks -ne 1 -or $loop.RestartId -cne ('r'*32)){throw 'Remote restart did not enter a fresh verified tray once.'}
    $loop.Opened=0;$loop.Closed=0;$loop.StartupChecks=0;$loop.RestartId=$null;$loop.Pair='0'*64
    $exit=Invoke-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $enrollment.owner -AuthenticatedControllerSha256 $enrollment.controller -ControllerVersion '2026.12.24.999'
    if($exit -cne 'TrayExitUnconfirmed' -or $loop.Opened -ne 2 -or $loop.Closed -ne 2 -or $loop.RestartId){
        throw 'Remote restart reached the tray after pairing changed.'
    }
    $launcher.Dispose()
    $slot.Version='2026.12.23.9'
    Reject {Update-CafeGitHubHomeSelection @base -Operation Begin -Slot $slot -Nonce $nonce}
    $saved=Update-CafeGitHubHomeSelection @base -Operation Read
    if($saved.Active -cne '2026.12.23.7'){throw 'Rejected update modified the confirmed state.'}
    $stateFile=Join-Path $root 'github-home-update-state.v1'
    # Disposable controller maintenance: preserve the exact active slot and
    # a newer rejected high-water mark when resealing to a new controller.
    $agent.Dispose()
    $agent=[IO.FileStream]::new($agentPath,'Open','Read','Read')
    $launcher=[IO.FileStream]::new($launcherPath,'Open','Read','Read')
    $slot.Handles=@($agent,$launcher)
    $null=Update-CafeGitHubHomeSelection @base -Operation Begin -Slot $slot -Nonce $nonce
    $floor=Update-CafeGitHubHomeSelection @base -Operation Rollback -Nonce $nonce
    $prior=[IO.File]::ReadAllBytes($stateFile)
    $before=(Get-FileHash -LiteralPath $stateFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $rebindModule=Get-Module CafeManagedGitHubHomeUpdateState
    # A desktop launch can examine a confirmed selection while the tray
    # owns the handoff lease, but its activity fence never grants writes.
    $desktopFence=[IO.FileStream]::new((Join-Path $root 'activity.lock'),'CreateNew','ReadWrite','None')
    try{
        $desktopState=& $rebindModule {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $root $desktopFence $enrollment
        if(($desktopState|ConvertTo-Json -Compress) -cne ($floor|ConvertTo-Json -Compress)){throw 'Desktop did not follow current confirmed selection.'}
        $wrongLock=$base.Clone();$wrongLock.Lock=$desktopFence
        Reject {Update-CafeGitHubHomeSelection @wrongLock -Operation Read}
        $slot.Version='2026.12.23.10'
        $null=Update-CafeGitHubHomeSelection @base -Operation Begin -Slot $slot -Nonce $nonce
        Reject {& $rebindModule {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $root $desktopFence $enrollment}
        $null=Update-CafeGitHubHomeSelection @base -Operation Rollback -Nonce $nonce
        [IO.File]::WriteAllBytes($stateFile,$prior)
    }finally{$slot.Version='2026.12.23.9';$desktopFence.Dispose();[IO.File]::Delete((Join-Path $root 'activity.lock'))}
    $desktopBat=Join-Path $root 'desktop-fixture.bat'
    [IO.File]::WriteAllText($desktopBat,(@('@echo off','# POWERSHELL_GUI','# CAFE_MANAGED_LAUNCH_V1',"'fixture-only'") -join ([string][char]13+[char]10)),[Text.UTF8Encoding]::new($false))
    $desktopFile=[IO.FileStream]::new($desktopBat,'Open','Read','Read')
    try{
        $desktopSlot=@{Status='RetainedProofVerifiedHeld';Family='Home';LauncherPath=$desktopBat;
            LauncherSha256=(Get-FileHash -LiteralPath $desktopBat).Hash.ToLowerInvariant();Handles=@($desktopFile)}
        $payload=& $controller {param($s) Read-CafeGitHubHomeDesktopPayload $s} $desktopSlot
        if($payload -isnot [string] -or $payload -cne ('# CAFE_MANAGED_LAUNCH_V1'+[Environment]::NewLine+"'fixture-only'")){throw 'Held desktop payload text did not match.'}
        $desktopSlot.LauncherSha256='0'*64
        Reject {& $controller {param($s) Read-CafeGitHubHomeDesktopPayload $s} $desktopSlot}
        $desktopSlot.LauncherSha256=(Get-FileHash -LiteralPath $desktopBat).Hash.ToLowerInvariant();$desktopSlot.Handles=@()
        Reject {& $controller {param($s) Read-CafeGitHubHomeDesktopPayload $s} $desktopSlot}
    }finally{$desktopFile.Dispose();[IO.File]::Delete($desktopBat)}
    $plan=& $rebindModule {param($r,$l,$e,$n) New-CafeGitHubHomeUpdateControllerStatePlan $r $l $e $n} $root $lock $enrollment $newDigest
    if($plan.BeforeSha256 -cne $before -or $plan.High -cne $floor.High -or $plan.ActiveVersion -cne $floor.Active -or
       $plan.ActiveSource -cne $floor.Source -or (Get-FileHash -LiteralPath $stateFile -Algorithm SHA256).Hash.ToLowerInvariant() -cne $before){
        throw 'Controller plan altered or misidentified the protected selection.'
    }
    $new=$base.Clone();$new.Enrollment=$enrollment.Clone();$new.Enrollment.controller=$newDigest
    [IO.File]::WriteAllBytes($stateFile,$plan.ReplacementBytes)
    Reject {Update-CafeGitHubHomeSelection @base -Operation Read}
    $resealed=Update-CafeGitHubHomeSelection @new -Operation Read
    if(($resealed|ConvertTo-Json -Compress) -cne ($floor|ConvertTo-Json -Compress)){throw 'Resealing changed the selected Home version or high-water mark.'}
    Reject {Update-CafeGitHubHomeSelection @new -Operation Begin -Slot $slot -Nonce $nonce}
    [IO.File]::WriteAllBytes($stateFile,$prior)
    $restored=Update-CafeGitHubHomeSelection @base -Operation Read
    if(($restored|ConvertTo-Json -Compress) -cne ($floor|ConvertTo-Json -Compress)){throw 'Exact old controller state was not restorable.'}
    Reject {Update-CafeGitHubHomeSelection @new -Operation Read}
    $damaged=[byte[]]@(1,2,3)
    [IO.File]::WriteAllBytes($stateFile,$damaged)
    Reject {Update-CafeGitHubHomeSelection @base -Operation Read}
    Reject {& $rebindModule {param($r,$l,$e,$n) New-CafeGitHubHomeUpdateControllerStatePlan $r $l $e $n} $root $lock $enrollment $newDigest}
}finally{
    $launcher.Dispose();$agent.Dispose();$lock.Dispose()
    if($pilotUsed){[IO.File]::Delete($pilotUsed)}
    foreach($leaf in @('HomeRemote.ps1','cafe.bat','github-home-handoff.lock','github-home-update-state.v1','fixture-activity.lock','desktop-session.lock','github-home-local-rollback-trial.v1')){
        [IO.File]::Delete((Join-Path $root $leaf))
    }
    [IO.File]::Delete((Join-Path $root 'fixture-trial-payload.ps1'))
    [IO.Directory]::Delete($root,$false)
    [IO.File]::Delete($pairFile)
    [IO.Directory]::Delete($pairRoot,$false)
    [IO.Directory]::Delete($area,$false)
}
'PASS: Windows protected Home update state, fresh promotion, interrupted rollback, replay and substitution rejection.'
