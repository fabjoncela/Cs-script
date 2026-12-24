#Requires -Version 5.1
param([switch]$RestoreFixture,[switch]$DeferralFixture,[switch]$CenterFixture)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$area=Join-Path ([IO.Path]::GetTempPath()) ('CafeAutoConfirmFixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $area 'Managed'
$remote=Join-Path $area 'HomeRemote'
foreach($d in @((Join-Path $root 'entry'),$remote)){$null=[IO.Directory]::CreateDirectory($d)}
$entry=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
$boot=Join-Path $root 'github-home-active.v1'
$journal=Join-Path $root 'github-home-signin-recovery.v1'
$selection=Join-Path $root 'github-home-update-state.v1'
$pairFile=Join-Path $remote 'Device.json'
$lock=$null;$lease=$null
try{
    $targets=@($entry,$boot,$journal,$selection)
    for($i=0;$i -lt $targets.Count;$i++){[IO.File]::WriteAllBytes($targets[$i],[byte[]](($i+1)..($i+128)))}
    [IO.File]::WriteAllText($pairFile,'{"fixture":true}')
    $pair=(Get-FileHash -LiteralPath $pairFile).Hash.ToLowerInvariant()
    $old=(Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant()
    $newBytes=[byte[]](30..157)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$new=[BitConverter]::ToString($sha.ComputeHash($newBytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $lock=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $lease=[IO.FileStream]::new($entry,'Open','Read','Read')
    $route='fixture-exact-route';$routeDigest=(Get-FileHash -InputStream ([IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($route)))).Hash.ToLowerInvariant()
    $previousState=(Get-FileHash -LiteralPath $selection).Hash.ToLowerInvariant()
    $auto=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoState.psm1') -Force -PassThru -DisableNameChecking
    $plan=& $auto {
        param($r,$l,$lease,$owner,$pair,$old,$new,$routeDigest,$previousState)
        $b=@{owner=$owner;controller=$old}
        $proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;ControllerSha256=$old;Version='2026.12.24.13';SourceSha=('a'*40)}
        $initial=Initialize-CafeControllerAutoSelection $r $l $b $pair $lease $proof {$true}
        $intent=@{Status='LocalHandoffPlanOnly';Schema=1;Id=[guid]::NewGuid().ToString('N');Owner=$owner;Pair=$pair;CurrentSha=$old;
            CurrentVersion=$initial.Version;CurrentHigh=$initial.High;CurrentSource=$initial.SourceSha;SessionId=[int]1;
            Route=$routeDigest;Selection=$previousState;CandidateVersion='2026.12.24.14';CandidateSource=('b'*40);CandidateSha=$new;Issued=[DateTime]::UtcNow.Ticks}
        New-CafeControllerAutoIntent $r $l $intent
        $original=@{Id=10;Started=$intent.Issued-3;Session=1;Hash=$old;Process=@{Id=10;HasExited=$true}}
        $worker=@{Id=11;Started=$intent.Issued-2;Session=1;Process=@{Id=11;HasExited=$true}}
        if((Write-CafeControllerAutoExitAck $r $l $intent $original $worker ControllerMaintenance $true) -cne 'MaintenanceExitAcknowledged'){throw 'Fixture ACK failed.'}
        $park=@{Mode='HomePC';Owner=$owner;Pair=$pair;SessionId=1;ControllerSha=$old;ControllerVersion=$initial.Version;
            ControllerSource=$initial.SourceSha;ControllerHigh=$initial.High;RouteDigest=$intent.Route;SelectionDigest=$intent.Selection;
            CandidateVersion=$intent.CandidateVersion;CandidateSource=$intent.CandidateSource;CandidateSha=$new}
        foreach($guard in @('OriginalProcessExited','ExactTaskReady','OwnerAndPairVerified','StandingConsentVerified','RouteVerified',
            'SingleInteractiveSession','JobIdle','DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending','CandidateStillProofVerified',
            'IntentUnconsumed','ControllerSelectionStillAuthenticated')){$park[$guard]=$true}
        $null=Claim-CafeControllerAutoIntentAfterExit $r $l $park $original $worker ([DateTime]::UtcNow.Ticks)
        return $intent
    } $root $lock $lease $owner $pair $old $new $routeDigest $previousState
    $stage=& $auto {param($r,$l,$p,$route) Use-CafeControllerAutoClaimForStage $r $l $p.Id $p.Owner $p.Pair $p.CurrentSha $route $p.CandidateVersion $p.CandidateSource $p.CandidateSha} $root $lock $plan $route
    if(-not $stage){throw 'Fixture exact Stage claim failed.'}
    if($CenterFixture){
        $centerDir=Join-Path $area 'ControlCenter'
        $null=[IO.Directory]::CreateDirectory($centerDir)
        foreach($file in @('CafeControlCenter.ps1','home-control.v1','home-auto-rebind-consent.v1')){[IO.File]::WriteAllText((Join-Path $centerDir $file),'inert center fixture')}
        $centerLock=[IO.FileStream]::new((Join-Path $centerDir 'install.lock'),'CreateNew','ReadWrite','None')
        $lease.Dispose();$lease=$null
        $v3=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
        try{
            $staged=& $v3 {
                param($r,$h,$c,$o,$pair,$route,$image)
                $files=Get-CafeCenterRebindV3Targets $r
                $plan=@{Status='ExactSameCapabilityRebindPlan';Owner=$o;Pair=$pair;Route=$route;Before=@();Replacement=@();
                    Capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate';
                    CompanionDigest=(Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path ([IO.Path]::GetDirectoryName($r)) 'ControlCenter\CafeControlCenter.ps1') 128KB))}
                for($i=0;$i -lt $files.Count;$i++){
                    $plan.Before+=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $files[$i] 8MB)
                    if($i -eq 0){$plan.Replacement+=,([byte[]]$image)}else{$plan.Replacement+=,([byte[]](($i+60)..($i+187)))}
                }
                Stage-CafeCenterRebindV3 $r $h $c $plan {$true}
            } $root $lock $centerLock $owner $pair $route $newBytes
            if($staged -cne 'V3ControllerStagedForHealthCheck'){throw ('V3 exact stage fixture failed: '+$staged)}
        }finally{$centerLock.Dispose()}
        if($RestoreFixture){
            $restoreLock=[IO.FileStream]::new((Join-Path $centerDir 'install.lock'),'Open','ReadWrite','None')
            try{
                $restored=& $v3 {param($r,$h,$c,$o,$p,$route,$old) Restore-CafeCenterRebindV3 $r $h $c $o $p $route $old {$true}} $root $lock $restoreLock $owner $pair $route $old
                if($restored -cne 'V3PreviousControllerRestored'){throw 'Exact V3 restore fixture failed.'}
            }finally{$restoreLock.Dispose()}
            $controller=Import-Module (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -Force -PassThru -DisableNameChecking
            $context=@{Root=$root;File=$journal}
            $trial=& $controller {param($c,$l,$r,$old) New-CafeControllerAutoRestorationTrial $c $l $r $old '2026.12.24.11' ('c'*40) {$true}} $context $lock $route $old
            if(-not $trial){throw 'V3 retained previous health callback unavailable.'}
            $payload=Join-Path $root 'fixture-health.ps1'
            [IO.File]::WriteAllText($payload,'param($t) & $t.Confirm ''2026.12.24.11'' (''c''*40) $t.Nonce ([DateTime]::UtcNow.Ticks) $PID')
            if(-not (& $payload $trial) -or $trial.MaintenanceDiagnostic.AutoSelection -cne 'AutoRestorationCommitted'){throw ('V3 restoration health failed: '+$trial.MaintenanceDiagnostic.AutoSelection)}
            $state=& $auto {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $lock
            if($state.Pending -or $state.Digest -cne $old -or $state.High -cne $plan.CandidateVersion){throw 'V3 restore floor changed.'}
            'PASS: exact six-file v3 previous bytes restored and separate-file fresh old health finalizes claim without resetting attempted floor.'
            return
        }
        $review=& $v3 {param($r,$h,$o,$p,$route,$id) Open-CafeCenterV3BootReview $r $h $o $p $route $id {$true}} $root $lock $owner $pair $route $new
        if(-not $review){throw 'V3 candidate boot review could not open canonical lock.'}
        try{
            $context=@{Root=$root;File=$journal}
            $controller=Import-Module (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -Force -PassThru -DisableNameChecking
            $trial=& $controller {param($c,$v,$h) New-CafeControllerCenterV3MaintenanceTrial $c $v '2026.12.24.11' ('c'*40) {$true} $h} $context $review $lock
            if(-not $trial){throw 'Exact V3 health callback unavailable.'}
            $payload=Join-Path $root 'fixture-health.ps1'
            [IO.File]::WriteAllText($payload,'param($t) & $t.Confirm ''2026.12.24.11'' (''c''*40) $t.Nonce ([DateTime]::UtcNow.Ticks) $PID')
            if((& $trial.Confirm '2026.12.24.11' ('c'*40) ('a'*64) ([DateTime]::UtcNow.Ticks) $PID)){throw 'Wrong v3 health nonce accepted.'}
            if(-not (& $payload $trial) -or $trial.MaintenanceDiagnostic.AutoSelection -cne 'AutoConfirmationCommitted'){throw ('V3 actual separate-file health failed: '+$trial.MaintenanceDiagnostic.AutoSelection)}
            $state=& $auto {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $lock
            if($state.Pending -or $state.Digest -cne $new -or $state.High -cne $plan.CandidateVersion){throw 'V3 candidate selection not committed.'}
            # Exact state committed/claim archive interrupted, then recover
            # the same v3 archive without advancing the floor or changing binding.
            $claim=Join-Path $root 'github-home-controller-claim.v1'
            $attempt=Join-Path $root ('github-home-controller-attempt-'+$plan.Id+'.v1')
            [IO.File]::Move($attempt,$claim)
            $stateHash=(Get-FileHash -LiteralPath (Join-Path $root 'github-home-controller-selection.v1')).Hash
            $recovered=& $controller {param($c,$l,$r,$d) Repair-CafeControllerAutoConfirmedArchive $c $l $r $d {$true}} $context $lock $route $new
            if($recovered -cne 'AutoConfirmationCommitted' -or [IO.File]::Exists($claim) -or -not [IO.File]::Exists($attempt) -or
               (Get-FileHash -LiteralPath (Join-Path $root 'github-home-controller-selection.v1')).Hash -cne $stateHash){throw 'V3 archive recovery failed.'}
            'PASS: exact six-file v3 candidate review and separate-file fresh health archive commits automatic controller selection. No native task or actual helper.'
        }finally{$review.CenterLock.Dispose()}
        return
    }
    if($DeferralFixture){
        $recorded=& $auto {param($r,$l,$p,$route)
            New-CafeControllerAutoDeferredReceipt $r $l $p.Id $p.Owner $p.Pair $p.CurrentSha $route $p.CandidateVersion $p.CandidateSource $p.CandidateSha {$true}
        } $root $lock $plan $route
        if($recorded -cne 'AutoDeferralRecorded'){throw 'Exact deferred receipt fixture failed.'}
        $context=@{Root=$root;File=$journal}
        $controller=Import-Module (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -Force -PassThru -DisableNameChecking
        $trial=& $controller {param($c,$l,$r,$o,$owner) New-CafeControllerAutoDeferralTrial $c $l $r $o '2026.12.24.11' ('c'*40) {$true} $owner} $context $lock $route $old $owner
        if(-not $trial){throw 'Exact deferred health trial unavailable.'}
        $payload=Join-Path $root 'fixture-health.ps1'
        [IO.File]::WriteAllText($payload,'param($t) & $t.Confirm ''2026.12.24.11'' (''c''*40) $t.Nonce ([DateTime]::UtcNow.Ticks) $PID')
        if((& $trial.Confirm '2026.12.24.11' ('c'*40) ('a'*64) ([DateTime]::UtcNow.Ticks) $PID)){throw 'Wrong health nonce accepted.'}
        if(-not (& $payload $trial) -or $trial.MaintenanceDiagnostic.AutoSelection -cne 'AutoDeferralCommitted'){throw ('Exact deferred health did not commit: '+$trial.MaintenanceDiagnostic.AutoSelection)}
        $state=& $auto {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $lock
        $claim=Join-Path $root 'github-home-controller-claim.v1'
        $attempt=Join-Path $root ('github-home-controller-attempt-deferred-'+$plan.Id+'.v1')
        if($state.Pending -or $state.Digest -cne $old -or $state.High -cne $plan.CandidateVersion -or [IO.File]::Exists($claim) -or
           -not [IO.File]::Exists($attempt) -or (& $payload $trial)){throw 'Wrong deferred state or replay.'}
        [IO.File]::Move($attempt,$claim)
        $again=& $controller {param($c,$l,$r,$o,$owner) New-CafeControllerAutoDeferralTrial $c $l $r $o '2026.12.24.11' ('c'*40) {$true} $owner} $context $lock $route $old $owner
        if(-not $again -or -not (& $payload $again) -or $again.MaintenanceDiagnostic.AutoSelection -cne 'AutoDeferralCommitted' -or
           [IO.File]::Exists($claim) -or -not [IO.File]::Exists($attempt)){throw 'Exact interrupted deferral archival not recovered.'}
        'PASS: exact independent file callback confirms retained old runtime following no-mutation deferral; wrong nonce/replay rejected, no floor reset, interrupted claim archive recovered. No task.'
        return
    }
    $lease.Dispose();$lease=$null
    $items=@(for($i=0;$i -lt $targets.Count;$i++){
        $bytes=[IO.File]::ReadAllBytes($targets[$i])
        $before=(Get-FileHash -LiteralPath $targets[$i]).Hash.ToLowerInvariant()
        $afterBytes=if($i -eq 0){$newBytes}else{[byte[]](($i+60)..($i+187))}
        [IO.File]::WriteAllBytes($targets[$i],[byte[]]$afterBytes)
        @{old=[Convert]::ToBase64String($bytes);before=$before;after=(Get-FileHash -LiteralPath $targets[$i]).Hash.ToLowerInvariant()}
    })
    $context=@{Root=$root;File=$journal}
    $review=[ordered]@{schema=2;id=[guid]::NewGuid().ToString('N');route=$route;pair=$pair;items=$items}
    $reviewPath=Join-Path $root 'github-home-controller-rebind.v2'
    $controller=Import-Module (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -Force -PassThru -DisableNameChecking
    $trial=& $controller {
        param($c,$l,$review,$file,$route,$new,$old,$restore)
        Publish-CafeControllerRebindFile $file (Protect-CafeControllerRebindRecovery $c $review)
        if($restore){
            if((Restore-CafeControllerRebindFileSet $c {$true} $route $old) -cne 'PreviousControllerRestored'){throw 'Exact fixture restoration failed.'}
            New-CafeControllerAutoRestorationTrial $c $l $route $old '2026.12.24.11' ('c'*40) {$true}
        }else{
            New-CafeControllerMaintenanceTrial $c $review $route $new '2026.12.24.11' ('c'*40) {$true} $l
        }
    } $context $lock $review $reviewPath $route $new $old ([bool]$RestoreFixture)
    if(-not $trial){throw 'Exact fresh health callback unavailable.'}
    # Actual cross-file callback with exact retained-runtime identity.
    $payload=Join-Path $root 'fixture-health.ps1'
    [IO.File]::WriteAllText($payload,'param($t) & $t.Confirm ''2026.12.24.11'' (''c''*40) $t.Nonce ([DateTime]::UtcNow.Ticks) $PID')
    $expectedResult=if($RestoreFixture){'AutoRestorationCommitted'}else{'AutoConfirmationCommitted'}
    if(-not (& $payload $trial) -or $trial.MaintenanceDiagnostic.AutoSelection -cne $expectedResult){
        throw ('Exact controller health did not commit auto selection: '+$trial.MaintenanceDiagnostic.AutoSelection)
    }
    $state=& $auto {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $lock
    $claim=Join-Path $root 'github-home-controller-claim.v1'
    $attempt=Join-Path $root ('github-home-controller-attempt-'+$plan.Id+'.v1')
    $expectedDigest=if($RestoreFixture){$old}else{$new}
    if($state.Pending -or $state.Digest -cne $expectedDigest -or $state.High -cne $plan.CandidateVersion -or
       [IO.File]::Exists($claim) -or -not [IO.File]::Exists($attempt)){throw 'Wrong committed selection or claim.'}
    # Interruption after selection replacement before claim archival: restore
    # only fixture claim file from exact archived bytes, then re-authenticate.
    [IO.File]::Move($attempt,$claim)
    $stateHash=(Get-FileHash -LiteralPath (Join-Path $root 'github-home-controller-selection.v1')).Hash
    $wrong=& $controller {param($c,$l,$r,$d) Repair-CafeControllerAutoConfirmedArchive $c $l $r $d {$true}} $context $lock 'different-route' $expectedDigest
    if($wrong -ceq 'AutoConfirmationCommitted' -or -not [IO.File]::Exists($claim) -or
       (Get-FileHash -LiteralPath (Join-Path $root 'github-home-controller-selection.v1')).Hash -cne $stateHash){throw 'Changed route recovery changed protected state.'}
    if($RestoreFixture){
        $again=& $controller {param($c,$l,$r,$old) New-CafeControllerAutoRestorationTrial $c $l $r $old '2026.12.24.11' ('c'*40) {$true}} $context $lock $route $old
        if(-not $again -or -not (& $payload $again)){throw 'Restored recovery callback unavailable.'}
        $recovered=$again.MaintenanceDiagnostic.AutoSelection
        if((Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant() -cne $old){throw 'Previous controller image changed during recovery.'}
    }else{
        $recovered=& $controller {param($c,$l,$r,$d) Repair-CafeControllerAutoConfirmedArchive $c $l $r $d {$true}} $context $lock $route $new
    }
    if($recovered -cne $expectedResult -or [IO.File]::Exists($claim) -or -not [IO.File]::Exists($attempt) -or
       (Get-FileHash -LiteralPath (Join-Path $root 'github-home-controller-selection.v1')).Hash -cne $stateHash){throw 'Exact interruption recovery failed.'}
    if($RestoreFixture){'PASS: exact restored controller bytes, real protected restoration archive and separate-file fresh health; attempted floor preserved and interrupted archival recovers. No task.'}
    else{'PASS: real protected auto controller archive confirmation from separate script callback; exact interrupted claim archival recovers without changing committed selection. No task.'}
}finally{
    if($lease){$lease.Dispose()};if($lock){$lock.Dispose()}
    $full=[IO.Path]::GetFullPath($area);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeAutoConfirmFixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}
