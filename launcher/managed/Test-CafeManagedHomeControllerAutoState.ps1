#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeControllerStateFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'entry'))
$lock=$null;$image=$null
try{
    $entry=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
    [IO.File]::WriteAllBytes($entry,[byte[]](0..255)) # inert bytes, never executed
    $image=[IO.FileStream]::new($entry,'Open','Read','Read')
    $lockPath=Join-Path $root 'github-home-handoff.lock'
    [IO.File]::WriteAllText($lockPath,'inert exclusive handoff fixture')
    $lockHash=(Get-FileHash -LiteralPath $lockPath).Hash
    $digest=(Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant()
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoState.psm1') -Force -PassThru -DisableNameChecking
    # Correct path and writable handle are not sufficient. Competing
    # read, write and delete must be denied by actual sharing violations.
    foreach($share in @([IO.FileShare]::Read,[IO.FileShare]::Write,[IO.FileShare]::ReadWrite,[IO.FileShare]::Delete,([IO.FileShare]::Read -bor [IO.FileShare]::Delete),([IO.FileShare]::Write -bor [IO.FileShare]::Delete))){
        $shared=[IO.FileStream]::new($lockPath,'Open','ReadWrite',$share)
        try{
            $denied=$false
            try{& $mod {param($r,$h) Assert-CafeControllerStateLock $r $h} $root $shared}catch{$denied=$true
                if($share -eq [IO.FileShare]::Delete -and $_.Exception.Message -cne 'Controller state handoff delete sharing unverified.'){throw 'DELETE witness did not independently reject delete sharing.'}
            }
            if(-not $denied){throw ('Shared handoff accepted: '+$share)}
            $boot=@{owner='S-1-5-21-1-2-3-1001';controller=$digest;version='2026.12.20.1'}
            $proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;ControllerSha256=$digest;Version='2026.12.24.13';SourceSha=('b'*40)}
            $denied=$false
            try{& $mod {param($r,$h,$b,$i,$p) Initialize-CafeControllerAutoSelection $r $h $b ('a'*64) $i $p {$true}} $root $shared $boot $image $proof|Out-Null}catch{$denied=$true}
            if(-not $denied -or (Test-Path -LiteralPath (Join-Path $root 'github-home-controller-selection.v1'))){throw 'Shared handoff created state.'}
        }finally{$shared.Dispose()}
    }
    # A delete-share handle can survive a rename while its Name is unchanged.
    # Deliberately replace only this disposable fixture path with a different
    # exclusive file; the old handle must not authenticate the replacement.
    $moved=Join-Path $root 'inert-moved-handoff.lock'
    $oldHandle=[IO.FileStream]::new($lockPath,'Open','ReadWrite','Delete')
    $replacementHandle=$null
    try{
        [IO.File]::Move($lockPath,$moved)
        [IO.File]::WriteAllText($lockPath,'different inert file')
        $replacementHandle=[IO.FileStream]::new($lockPath,'Open','ReadWrite','None')
        $denied=$false
        try{& $mod {param($r,$h) Assert-CafeControllerStateLock $r $h} $root $oldHandle}catch{$denied=$true
            if($_.Exception.Message -cne 'Controller state lock file identity changed.'){throw 'Renamed lock did not fail on file identity.'}
        }
        if(-not $denied){throw 'Renamed old handle authenticated a different path file.'}
    }finally{
        if($replacementHandle){$replacementHandle.Dispose()};$oldHandle.Dispose()
        if([IO.File]::Exists($moved)){if([IO.File]::Exists($lockPath)){[IO.File]::Delete($lockPath)};[IO.File]::Move($moved,$lockPath)}
    }
    if((Get-FileHash -LiteralPath $lockPath).Hash -cne $lockHash){throw 'Sharing/identity witness changed original lock bytes.'}
    $lock=[IO.FileStream]::new($lockPath,'Open','ReadWrite','None')
    & $mod {
        param($root,$lock,$image,$digest)
        $boot=@{owner='S-1-5-21-1-2-3-1001';controller=$digest;version='2026.12.20.1'}
        $pair='a'*64
        $proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;ControllerSha256=$digest;Version='2026.12.24.13';SourceSha=('b'*40)}
        function Assert-Denied($work){$blocked=$false;try{& $work|Out-Null}catch{$blocked=$true};if(-not $blocked){throw 'Unsafe operation accepted.'}}
        $bad=$proof.Clone();$bad.ControllerSha256='f'*64
        Assert-Denied {Initialize-CafeControllerAutoSelection $root $lock $boot $pair $image $bad {$true}}
        $initial=Initialize-CafeControllerAutoSelection $root $lock $boot $pair $image $proof {$true}
        if($initial.Version -cne '2026.12.24.13' -or $initial.High -cne $initial.Version){throw 'Wrong bootstrap floor.'}
        Assert-Denied {Initialize-CafeControllerAutoSelection $root $lock $boot $pair $image $proof {$true}}
        $observedRoute='fixture-exact-native-route'
        $selectionPath=Join-Path $root 'github-home-update-state.v1'
        [IO.File]::WriteAllText($selectionPath,'fixture exact sealed runtime selection')
        $routeDigest=& $script:Core {param($r) Get-CafeManagedSHA ([Text.Encoding]::UTF8.GetBytes($r))} $observedRoute
        $selectionDigest=(Get-FileHash -LiteralPath $selectionPath).Hash.ToLowerInvariant()
        $plan=@{Status='LocalHandoffPlanOnly';Schema=1;Id=[guid]::NewGuid().ToString('N');Owner=$boot.owner;Pair=$pair;CurrentSha=$digest;
            CurrentVersion=$initial.Version;CurrentHigh=$initial.High;CurrentSource=$initial.SourceSha;SessionId=[int]1;Route=$routeDigest;Selection=$selectionDigest;
            CandidateVersion='2026.12.24.14';CandidateSource=('e'*40);CandidateSha=('f'*64);Issued=[DateTime]::UtcNow.Ticks}
        # Inert process held by fixture: native handle remains exact after exit.
        # This tests archival only; no real helper or scheduled task is launched.
        $provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHelperProvision.psm1') -DisableNameChecking -PassThru
        $fixturePlan=$plan.Clone()
        $fixturePlan.Id=[guid]::NewGuid().ToString('N')
        $fixturePlan.Native=@{HelperSha=('9'*64)}
        $fixturePlan.Issued=[DateTime]::UtcNow.Ticks
        New-CafeControllerAutoIntent $root $lock $fixturePlan
        $start=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'cmd.exe'),'/d /c exit 0')
        $start.UseShellExecute=$false;$start.CreateNoWindow=$true
        $inert=[Diagnostics.Process]::Start($start)
        try{
            $null=$inert.Handle
            $started=$inert.StartTime.ToUniversalTime().Ticks
            if(-not $inert.WaitForExit(5000)){throw 'Inert process did not exit.'}
            $launch=@{Status='HelperLaunchRequestedNotAcknowledged';Id=$fixturePlan.Id;Process=$inert;HelperId=$inert.Id;
                HelperStarted=$started;HelperSha=$fixturePlan.Native.HelperSha;
                HelperPath=(Join-Path $root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe')}
            $bootView=@{Status='BootRuntimeVerifiedHeld';Record=$boot;StillOwnsRoute={$true}}
            $badLaunch=$launch.Clone();$badLaunch.HelperId++
            $archive={param($r,$l,$b,$x,$p,$g) Archive-CafeUnacknowledgedControllerIntent $r $l $b $x $p $g}
            if((& $provision $archive $root $lock $bootView $badLaunch $fixturePlan {$true}) -cne 'UnacknowledgedIntentRetained'){throw 'Changed process accepted'}
            if((& $provision $archive $root $lock $bootView $launch $fixturePlan {$false}) -cne 'UnacknowledgedIntentRetained'){throw 'Changed local gate accepted'}
            $ack=Join-Path $root ('github-home-controller-ack-'+$fixturePlan.Id+'.v1')
            [IO.File]::WriteAllText($ack,'inert blocking marker')
            if((& $provision $archive $root $lock $bootView $launch $fixturePlan {$true}) -cne 'UnacknowledgedIntentRetained'){throw 'Existing ACK ignored'}
            [IO.File]::Delete($ack)
            if((& $provision $archive $root $lock $bootView $launch $fixturePlan {$true}) -cne 'UnacknowledgedIntentArchived'){throw 'Exact exited no-ACK intent not archived'}
            if((Read-CafeControllerAutoSelection $root $lock).High -cne $initial.High){throw 'Abandoned attempt changed high water'}
            if((& $provision $archive $root $lock $bootView $launch $fixturePlan {$true}) -cne 'UnacknowledgedIntentRetained'){throw 'Abandoned intent replay accepted'}
        }finally{$inert.Dispose()}
        New-CafeControllerAutoIntent $root $lock $plan
        Assert-Denied {New-CafeControllerAutoIntent $root $lock $plan}
        $park=@{Mode='HomePC';Owner=$plan.Owner;Pair=$pair;SessionId=1;ControllerSha=$digest;ControllerVersion=$initial.Version;
            ControllerSource=$initial.SourceSha;ControllerHigh=$initial.High;RouteDigest=$plan.Route;SelectionDigest=$plan.Selection;
            CandidateVersion=$plan.CandidateVersion;CandidateSource=$plan.CandidateSource;CandidateSha=$plan.CandidateSha}
        foreach($guard in @('OriginalProcessExited','ExactTaskReady','OwnerAndPairVerified','StandingConsentVerified','RouteVerified',
            'SingleInteractiveSession','JobIdle','DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending','CandidateStillProofVerified',
            'IntentUnconsumed','ControllerSelectionStillAuthenticated')){$park[$guard]=$true}
        $bad=$park.Clone();$bad.OriginalProcessExited=$false
        Assert-Denied {Claim-CafeControllerAutoIntent $root $lock $bad ([DateTime]::UtcNow.Ticks)}
        $original=@{Id=10;Started=$plan.Issued-3;Session=1;Hash=$digest;Process=@{Id=10;HasExited=$false}}
        $worker=@{Id=11;Started=$plan.Issued-2;Session=1;Process=@{Id=11;HasExited=$false}}
        Assert-Denied {Claim-CafeControllerAutoIntentAfterExit $root $lock $park $original $worker ([DateTime]::UtcNow.Ticks)}
        if((Write-CafeControllerAutoExitAck $root $lock $plan $original $worker 'NormalQuit' $true) -cne 'MaintenanceExitNotAcknowledged'){throw 'Manual Quit issued protected approval.'}
        if((Write-CafeControllerAutoExitAck $root $lock $plan $original $worker 'ControllerMaintenance' $true) -cne 'MaintenanceExitAcknowledged'){throw 'Exact local acknowledgment missing.'}
        Assert-Denied {Write-CafeControllerAutoExitAck $root $lock $plan $original $worker 'ControllerMaintenance' $true}
        Assert-Denied {Claim-CafeControllerAutoIntentAfterExit $root $lock $park $original $worker ([DateTime]::UtcNow.Ticks)}
        $original.Process.HasExited=$true;$worker.Process.HasExited=$true
        $claimed=Claim-CafeControllerAutoIntentAfterExit $root $lock $park $original $worker ([DateTime]::UtcNow.Ticks)
        if($claimed.Id -cne $plan.Id){throw 'Wrong intent claimed.'}
        $stageArgs=@{Root=$root;Lock=$lock;Id=$plan.Id;Owner=$plan.Owner;Pair=$pair;PreviousSha=$digest;ObservedRoute=$observedRoute;
            CandidateVersion=$plan.CandidateVersion;CandidateSource=$plan.CandidateSource;CandidateSha=$plan.CandidateSha}
        if(-not(Test-CafeControllerAutoClaimForStage @stageArgs)){throw 'Exact pending claim did not authorize guarded Stage.'}
        foreach($change in @(@('ObservedRoute','changed'),@('Pair',('0'*64)),@('CandidateSha',('0'*64)),@('Owner','changed'))){
            $wrong=$stageArgs.Clone();$wrong[$change[0]]=$change[1]
            if(Test-CafeControllerAutoClaimForStage @wrong){throw ('Changed stage gate accepted: '+$change[0])}
        }
        [IO.File]::AppendAllText($selectionPath,'changed')
        if(Test-CafeControllerAutoClaimForStage @stageArgs){throw 'Changed selected runtime accepted.'}
        [IO.File]::WriteAllText($selectionPath,'fixture exact sealed runtime selection')
        if(-not(Use-CafeControllerAutoClaimForStage @stageArgs) -or (Use-CafeControllerAutoClaimForStage @stageArgs)){throw 'Exact one-use Stage replay guard failed.'}
        Assert-Denied {Claim-CafeControllerAutoIntent $root $lock $park ([DateTime]::UtcNow.Ticks)}
        $pending=Read-CafeControllerAutoSelection $root $lock
        if($pending.High -cne $plan.CandidateVersion -or $pending.Pending.Id -cne $plan.Id){throw 'Pending floor not durable.'}
        # Exact no-mutation deferral receipt does not restart the Agent or
        # clear pending state. Fresh old-controller health is a separate gate.
        foreach($leaf in @('github-home-active.v1','github-home-signin-recovery.v1')){[IO.File]::WriteAllText((Join-Path $root $leaf),'inert protected fixture')}
        $defer=@{Root=$root;Lock=$lock;Id=$plan.Id;Owner=$plan.Owner;Pair=$pair;Previous=$digest;Route=$observedRoute;
            Version=$plan.CandidateVersion;Source=$plan.CandidateSource;Candidate=$plan.CandidateSha}
        if((New-CafeControllerAutoDeferredReceipt @defer -Unchanged {$false}) -cne 'AutoDeferralNotVerified'){throw 'Unchanged proof refused incorrectly.'}
        if((New-CafeControllerAutoDeferredReceipt @defer -Unchanged {$true}) -cne 'AutoDeferralRecorded'){throw 'Exact deferred receipt not recorded.'}
        if((New-CafeControllerAutoDeferredReceipt @defer -Unchanged {$true}) -cne 'AutoDeferralNotVerified'){throw 'Deferred receipt replay accepted.'}
        if(-not(Test-CafeControllerAutoDeferredReceipt $root $lock $plan.Owner $pair $digest $observedRoute)){throw 'Exact deferred receipt verification failed.'}
        if(Test-CafeControllerAutoDeferredReceipt $root $lock $plan.Owner ('0'*64) $digest $observedRoute){throw 'Changed pair allowed deferred recovery.'}
        $leaf=Join-Path $root 'github-home-active.v1'
        [IO.File]::AppendAllText($leaf,'changed')
        if(Test-CafeControllerAutoDeferredReceipt $root $lock $plan.Owner $pair $digest $observedRoute){throw 'Changed protected bytes allowed deferred recovery.'}
        [IO.File]::WriteAllText($leaf,'inert protected fixture')
        if(-not (Read-CafeControllerAutoSelection $root $lock).Pending){throw 'Deferred receipt cleared unconfirmed pending state.'}
        if((Complete-CafeControllerAutoSelection $root $lock $plan.Id 'ControllerHealthCheckPending' $digest {$true}) -cne 'ControllerSelectionRecoveryRequired'){throw 'Uncertain trial was finalized.'}
        if((Complete-CafeControllerAutoSelection $root $lock $plan.Id 'PreviousControllerRestoredHealthy' $digest {$true}) -cne 'ControllerSelectionCommitted'){throw 'Exact restored state not finalized.'}
        $restored=Read-CafeControllerAutoSelection $root $lock
        if($restored.Pending -or $restored.Digest -cne $digest -or $restored.High -cne $plan.CandidateVersion){throw 'Rollback reset controller floor.'}
        Assert-Denied {New-CafeControllerAutoIntent $root $lock $plan}
        $plan.Id=[guid]::NewGuid().ToString('N');$plan.CurrentHigh=$restored.High;$plan.CandidateVersion='2026.12.24.15';$plan.Issued=[DateTime]::UtcNow.Ticks
        $park.ControllerHigh=$plan.CurrentHigh;$park.CandidateVersion=$plan.CandidateVersion
        New-CafeControllerAutoIntent $root $lock $plan
        $null=Claim-CafeControllerAutoIntent $root $lock $park ([DateTime]::UtcNow.Ticks)
        if((Complete-CafeControllerAutoSelection $root $lock $plan.Id 'ControllerConfirmedHealthy' $plan.CandidateSha {$true}) -cne 'ControllerSelectionCommitted'){throw 'Healthy controller not finalized.'}
        $final=Read-CafeControllerAutoSelection $root $lock
        if($final.Pending -or $final.Version -cne $plan.CandidateVersion -or $final.Digest -cne $plan.CandidateSha){throw 'Wrong committed candidate.'}
        # Protected state cannot be decoded under another purpose.
        Assert-Denied {Read-CafeControllerAutoRecord $root (Get-CafeControllerStatePath $root) 'Intent'}
        # Simulate missing selection in the fixture; retained attempt history
        # must forbid silent bootstrap and resetting the attempted floor.
        [IO.File]::Delete((Get-CafeControllerStatePath $root))
        Assert-Denied {Initialize-CafeControllerAutoSelection $root $lock $boot $pair $image $proof {$true}}
    } $root $lock $image $digest
    'PASS: native DPAPI receipt bootstrap and exact held-byte match, create-only, protected one-shot claim, uncertain recovery, failed floor and confirmed candidate. Retained inert process no-ACK archival tested; no actual helper or task launched.'
}finally{
    if($image){$image.Dispose()};if($lock){$lock.Dispose()}
    # Remove only files created in this unique fixed disposable root.
    if([IO.Directory]::Exists($root)){[IO.Directory]::Delete($root,$true)}
}
