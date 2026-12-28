#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -Force -DisableNameChecking
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$tmp=Join-Path $base ('CafeSignInJournal-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($tmp)
$file=Join-Path $tmp 'github-home-signin-recovery.v1'
try{
    & $m {
        param($folder,$file)
        # Real disposable FileShare.None contention: only acquisition waits;
        # no command can be replayed because this helper accepts no signal.
        $stateFile=Join-Path $folder 'github-home-update-state.v1'
        if((Get-CafeLocalQuitUpdateStateIdentity $folder) -cne 'Absent'){throw 'Absent selection witness differs.'}
        [IO.File]::WriteAllBytes($stateFile,[byte[]](1,2,3))
        $witness=Get-CafeLocalQuitUpdateStateIdentity $folder
        [IO.File]::WriteAllBytes($stateFile,[byte[]](1,2,4))
        if($witness -ceq (Get-CafeLocalQuitUpdateStateIdentity $folder)){throw 'Changed protected selection bytes missed.'}
        [IO.File]::Delete($stateFile)
        $lockFile=Join-Path $folder 'quit-presignal-fixture.lock'
        $state=@{Held=[IO.FileStream]::new($lockFile,'CreateNew','ReadWrite','None');Attempts=0}
        $open={ $state.Attempts++;try{[IO.FileStream]::new($lockFile,'Open','ReadWrite','None')}catch [IO.IOException]{return} }.GetNewClosure()
        try{
            $acquired=Wait-CafeLocalQuitActivityFence $open {$true} ({$state.Held.Dispose()}.GetNewClosure())
            if(-not $acquired -or $state.Attempts -ne 2){throw 'Bounded acquisition did not wait for real exclusive lease release.'}
            $acquired.Dispose()
            $state.Attempts=0;$g=@{Count=0}
            $acquired=Wait-CafeLocalQuitActivityFence $open ({$g.Count++;$g.Count -eq 1}.GetNewClosure()) {}
            if($acquired -or $state.Attempts -ne 1){throw 'Changed pre-signal guard admitted lease.'}
            $probe=[IO.FileStream]::new($lockFile,'Open','ReadWrite','None');$probe.Dispose()
            $state.Attempts=0;$state.Held=[IO.FileStream]::new($lockFile,'Open','ReadWrite','None')
            $acquired=Wait-CafeLocalQuitActivityFence $open {$true} {}
            if($acquired -or $state.Attempts -ne 21){throw 'Busy acquisition is not attempt bounded.'}
        }finally{if($state.Held){$state.Held.Dispose()};[IO.File]::Delete($lockFile)}
        $context=@{Root=$folder;File=$file;Entropy=$script:Utf8.GetBytes('CafeGitHubHomeSignIn-v1|'+$folder)}
        $policy=@{Owner='S-1-5-21-111-222-333-1001';Version='2026.12.22.2';Controller=('1'*64);Legacy=('2'*64)}
        # A predecessor is accepted only from the exact authenticated
        # completed controller-rebind archive for the same pair and route.
        $priorBytes=$script:Utf8.GetBytes('inert controller predecessor')
        $oldHash=& $script:Core {param($b) Get-CafeManagedSHA $b} $priorBytes
        $nextHash='a'*64;$historyPair='b'*64;$historyRoute='fixture-route'
        $history=[pscustomobject]@{schema=2;id=('1'*32);pair=$historyPair;route=$historyRoute;items=@(for($i=0;$i -lt 4;$i++){[pscustomobject]@{old=[Convert]::ToBase64String($priorBytes);before=$oldHash;after=$nextHash}})}
        if((Get-CafeStarterHistoricalControllerFromRebind $history $nextHash $historyPair $historyRoute) -cne $oldHash){throw 'Valid authenticated predecessor identity lost.'}
        foreach($case in @(@{Controller=('c'*64);Pair=$historyPair;Route=$historyRoute},@{Controller=$nextHash;Pair=('d'*64);Route=$historyRoute},@{Controller=$nextHash;Pair=$historyPair;Route='changed-route'})){
            if(Get-CafeStarterHistoricalControllerFromRebind $history $case.Controller $case.Pair $case.Route){throw 'Foreign controller, pair or route accepted.'}
        }
        $history.items[0].old=[Convert]::ToBase64String($script:Utf8.GetBytes('tampered inert bytes'))
        if(Get-CafeStarterHistoricalControllerFromRebind $history $nextHash $historyPair $historyRoute){throw 'Tampered predecessor bytes accepted.'}
        # Reproduce the actual deferred gate while using disposable session
        # and task adapters. A private function name must survive closure scope.
        $sessions=New-Module -ScriptBlock {function Get-CafeObservedInteractiveSession {'SingleObservedInteractiveSession'}}
        $life=New-Module -ScriptBlock {function Test-CafeInitialOwnerAgentGates($sid){$true}}
        $route=@{ReadRoute={'fixture-route'}}
        $why=@{Reason='NotChecked';Failure=$null}
        $gate=New-CafeHomeControllerRebindIdleGate $context $route 'fixture-route' $sessions $life $policy.Owner $why
        $lockPath=Join-Path $folder 'desktop-session.lock'
        try{
            if(-not (& $gate) -or $why.Reason -cne 'Ready'){throw 'Idle closure lost the private desktop command.'}
            $held=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
            try{if((& $gate) -or $why.Reason -cne 'DesktopBusyOrRecoveryPending'){throw 'Desktop lock did not report its exact blocker.'}}
            finally{$held.Dispose()}
            $route.ReadRoute={'changed-route'}
            if((& $gate) -or $why.Reason -cne 'SignInRouteChanged'){throw 'Changed route did not report its exact blocker.'}
            $failure=$null;try{throw 'PRIVATE_PAIRING_SECRET_FIXTURE'}catch{$failure=$_}
            $report=(Write-CafeHomeControllerMaintenanceDiagnostic $context Stage IdleGate GateException $failure 6>&1 | Out-String)
            if($report -notmatch 'Stage IdleGate GateException' -or $report -match 'PRIVATE_PAIRING_SECRET_FIXTURE' -or
               [IO.File]::Exists((Join-Path $folder 'controller-maintenance.log'))){throw 'Unsafe or missing maintenance diagnostic.'}
        }finally{[IO.File]::Delete($lockPath)}

        # A real agent/desktop shared activity file can be occupied briefly.
        # Hold a disposable test handle, then release it asynchronously without
        # introducing a PowerShell runspace or an actual agent/job.
        if(-not ('CafeDesktopFenceFixture' -as [type])){
            Add-Type -TypeDefinition 'using System.IO; using System.Threading.Tasks; public static class CafeDesktopFenceFixture { public static Task Release(FileStream f) { return Task.Run(async () => { await Task.Delay(350); f.Dispose(); }); } }'
        }
        $activityPath=Join-Path $folder 'activity.lock'
        $busy=[IO.FileStream]::new($activityPath,'OpenOrCreate','ReadWrite','None')
        try{
            $release=[CafeDesktopFenceFixture]::Release($busy)
            $fence=Enter-CafeDesktopActivityFence $folder 2500
            try{if(-not $fence -or -not $fence.CanWrite){throw 'Temporary activity lock was not retried.'}}
            finally{if($fence){$fence.Dispose()}}
            $release.Wait()
        }finally{$busy.Dispose()}
        $busy=[IO.FileStream]::new($activityPath,'Open','ReadWrite','None')
        try{if(Enter-CafeDesktopActivityFence $folder 200){throw 'Activity timeout bypassed the held fence.'}}
        finally{$busy.Dispose();[IO.File]::Delete($activityPath)}

        $journal=[ordered]@{schema=1;owner=$policy.Owner;version=$policy.Version;controller=$policy.Controller;
            legacy=$policy.Legacy;before='exact original task';after='exact replacement task'}
        Write-CafeHomeSignInJournal $context $journal
        if([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($file)).Contains($journal.before)){throw 'Task XML stored without protection.'}
        $actual=Read-CafeHomeSignInJournal $context $policy
        if($actual.before -cne $journal.before -or $actual.after -cne $journal.after){throw 'Protected recovery data changed.'}
        if((Get-CafeHomeSignInPosition @{ReadRoute={'exact original task'}} $actual) -cne 'Legacy' -or
           (Get-CafeHomeSignInPosition @{ReadRoute={'exact replacement task'}} $actual) -cne 'Managed' -or
           (Get-CafeHomeSignInPosition @{ReadRoute={'unrelated task change'}} $actual) -cne 'Unknown'){throw 'Wrong sign-in recovery position.'}

        $agent=Join-Path $folder 'HomeRemote.ps1'
        [IO.File]::WriteAllText($agent,'fixture - not launched')
        $script:FixtureAgent=$agent
        $script:FixtureProof=$false
        $script:FixtureRouteCalls=0
        function script:Open-CafePublishedGitHubRuntimeSlot {
            if(-not $script:FixtureProof){throw 'Rejected proof'}
            $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';AgentPath=$script:FixtureAgent;Version='2026.12.22.2'}
            $slot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
            return $slot
        }
        function script:Invoke-CafeGitHubHomeSignInRoute {
            param($Operation,$PairedUserSid,$ExpectedVersion,$ApprovedLegacyArgumentsSha256,$AuthenticatedControllerSha256,
                $IsIdleAndOwnsRoutes,$VerifyCandidateAndFreshCheckIn,$ExplicitConsent,$Confirm)
            $script:FixtureRouteCalls++
            if(& $VerifyCandidateAndFreshCheckIn){return 'ManagedRouteVerified'}
            return 'FreshCheckInRequired'
        }
        $started=[DateTime]::UtcNow.AddSeconds(-1).Ticks
        $sha=(Get-FileHash -LiteralPath $agent -Algorithm SHA256).Hash.ToLowerInvariant()
        $signal=@{BuildVersion='2026.12.22.2';AgentSha256=$sha;Connected=$true;ProcessId=101
            ProcessStartedUtcTicks=$started;LastSuccessfulPollUtcTicks=$started}
        $link=@{PairedUserSid=$policy.Owner;Version=$policy.Version;MinimumVersion='2026.12.22.1';ApprovedSourceSha=('1'*40);
            VerifierPath='unused';TrustedRootPath='unused';IndependentVerifierSha256=('2'*64);IndependentRootSha256=('3'*64);
            ApprovedLegacyArgumentsSha256=$policy.Legacy;AuthenticatedControllerSha256=$policy.Controller;
            IsIdleAndOwnsRoutes={$true};ReadPairedHealth=({$signal}.GetNewClosure());CandidateProcessId=101;
            CandidateStartUtcTicks=$started;SwitchRequestedUtcTicks=$started;ExplicitConsent=$true;Confirm=$false}
        if((Connect-CafePublishedHomeSignIn @link) -cne 'RuntimeNotVerified' -or $script:FixtureRouteCalls -ne 0){
            throw 'Proof rejection reached the startup switch.'
        }
        $script:FixtureProof=$true
        $signal.ProcessId=102
        if((Connect-CafePublishedHomeSignIn @link) -cne 'FreshCheckInRequired'){throw 'Another process authorized the switch.'}
        $signal.ProcessId=101
        if((Connect-CafePublishedHomeSignIn @link) -cne 'ManagedRouteVerified'){throw 'Exact fresh check-in did not reach the switch.'}
        [IO.File]::Delete($agent)

        $launcher=Join-Path $folder 'cafe.bat'
        [IO.File]::WriteAllText($launcher,'fixture - not launched')
        [IO.File]::WriteAllText($agent,'# signed but probe-only fixture')
        try{
            $slot=@{Status='RetainedProofVerifiedHeld';Family='Home';Version=$policy.Version
                AgentPath=$agent;LauncherPath=$launcher;Handles=@()}
            foreach($supported in @($false,$true)){
                if($supported){[IO.File]::WriteAllText($agent,'# CAFE_GITHUB_MANAGED_HOME_TRAY_V1')}
                $slot.Handles=@([IO.File]::OpenRead($agent),[IO.File]::OpenRead($launcher))
                try{
                    $selection=Read-CafeVerifiedGitHubHomeTray $slot $folder
                    if($supported){
                        $digest=(Get-FileHash -LiteralPath $agent -Algorithm SHA256).Hash.ToLowerInvariant()
                        if($selection.Status -cne 'VerifiedPersistentTray' -or $selection.AgentSha256 -cne $digest){throw 'Persistent tray entry was not bound to exact held bytes.'}
                    }elseif($selection -cne 'PersistentTrayProtocolMissing'){throw 'Verified probe-only bytes passed persistent tray preflight.'}
                    if((Read-CafeVerifiedGitHubHomeTray $slot (Join-Path $folder 'wrong')) -cne 'RuntimeNotVerified'){throw 'Wrong runtime path passed.'}
                }finally{
                    foreach($handle in $slot.Handles){$handle.Dispose()}
                    $slot.Handles=@()
                }
            }
            if((Read-CafeVerifiedGitHubHomeTray $slot $folder) -cne 'RuntimeNotVerified'){throw 'Runtime with no retained release handles passed.'}
        }finally{[IO.File]::Delete($agent);[IO.File]::Delete($launcher)}
        & {
            $enrollment=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\GitHubTrust\Home'
            $candidate=@{Version=$policy.Version;SourceSha=('3'*40)}
            $install=@{Version=$policy.Version;ApprovedSourceSha=$candidate.SourceSha;
                VerifierPath=(Join-Path $enrollment 'gh.exe');TrustedRootPath=(Join-Path $enrollment 'trusted-root.jsonl')
                PairedUserSid=$policy.Owner;ApprovedLegacyArgumentsSha256=$policy.Legacy;AuthenticatedControllerSha256=$policy.Controller}
            $native=@{Status='VerifiedPersistentTray';Reads=0;Plans=0;Drift=$false;ValidController=$true}
            $script:NativeFixture=$native; $script:NativePolicy=$policy
            function script:Read-CafeVerifiedGitHubHomeTray($runtime,$directory) {return [pscustomobject]@{Status=$script:NativeFixture.Status}}
            function script:New-CafeManagedHomeSignInTaskRoute {
                param($PairedUserSid,$ApprovedLegacyArgumentsSha256,$AuthenticatedControllerSha256,[switch]$ExplicitConsent)
                $native=$script:NativeFixture; $policy=$script:NativePolicy
                if($PairedUserSid -cne $policy.Owner -or $ApprovedLegacyArgumentsSha256 -cne $policy.Legacy -or
                   $AuthenticatedControllerSha256 -cne $policy.Controller -or -not $ExplicitConsent){throw 'Lost startup policy.'}
                return @{
                    ReadRoute={param($name) $native.Reads++; if($native.Drift -and $native.Reads -gt 1){return 'changed'}; return 'original'}.GetNewClosure()
                    PlanRoute={param($name,$before) $native.Plans++; if($before -cne 'original' -or -not $native.ValidController){throw 'Unapproved controller'};return 'planned'}.GetNewClosure()
                    CompareAndSetRoute={throw 'Preflight changed the task.'}
                }
            }
            $observed=Test-CafeGitHubHomeInstallerPreflight $install $candidate
            if($observed -cne 'PreflightVerified' -or
               $native.Reads -ne 2 -or $native.Plans -ne 1){throw "Read-only preflight did not check the exact task twice: $observed reads=$($native.Reads) plans=$($native.Plans)."}
            $native.Reads=0;$native.Drift=$true
            if((Test-CafeGitHubHomeInstallerPreflight $install $candidate) -cne 'RouteConflict'){throw 'Changed task passed preflight.'}
            $native.Drift=$false;$native.ValidController=$false
            if((Test-CafeGitHubHomeInstallerPreflight $install $candidate) -cne 'RouteConflict'){throw 'Unapproved controller passed preflight.'}
            $before=$native.Reads
            $install.VerifierPath=Join-Path $folder 'gh.exe'
            if((Test-CafeGitHubHomeInstallerPreflight $install $candidate) -cne 'IndependentTrustRequired' -or $native.Reads -ne $before){
                throw 'Installer let the candidate choose verification trust.'
            }
        }
        function script:Test-CafeManagedCS2Idle { $true }

        [IO.File]::WriteAllText($agent,'fixture - not launched')
        $script:FixtureContext=@{Root=$folder;File=(Join-Path $folder 'fake-route-record');Entropy=[Text.Encoding]::UTF8.GetBytes('fixture-only first-switch policy')}
        function script:Get-CafeHomeSignInJournalContext {return $script:FixtureContext}
        function script:Test-CafeHomeHandoffOwner([string]$Sid){return $true}
        $script:NativeFixture.Reads=0
        $script:NativeFixture.Drift=$false
        function script:Connect-CafePublishedHomeSignIn {
            [CmdletBinding(SupportsShouldProcess)]
            param($PairedUserSid,$Version,$MinimumVersion,$ApprovedSourceSha,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256,$ApprovedLegacyArgumentsSha256,$AuthenticatedControllerSha256,$IsIdleAndOwnsRoutes,$ReadPairedHealth,$CandidateProcessId,$CandidateStartUtcTicks,$SwitchRequestedUtcTicks,[switch]$ExplicitConsent)
            # Real route command has no receipt-only automatic-update parameter.
            # Advanced binding rejects unknown keys instead of ignoring them.
            $script:FixtureRouteCalls++
            $expect=$script:NativePolicy
            Write-CafeHomeSignInJournal $script:FixtureContext ([ordered]@{
                schema=1;owner=$expect.Owner;version=$expect.Version;controller=$expect.Controller;legacy=$expect.Legacy;
                before='original';after='planned'
            })
            return 'RouteNeedsRecovery'
        }
        function script:Invoke-CafeGitHubHomeSignInRoute {return 'LegacyRouteVerified'}
        $handoff=$link.Clone()
        foreach($k in @('IsIdleAndOwnsRoutes','ReadPairedHealth','CandidateProcessId','CandidateStartUtcTicks','SwitchRequestedUtcTicks','ExplicitConsent','Confirm')){$handoff.Remove($k)}
        $script:FixtureRouteCalls=0
        $script:FixturePreflight='PersistentTrayProtocolMissing'
        function script:Test-CafeGitHubHomeInstallerPreflight {return $script:FixturePreflight}
        $counts=@{Restored=0;Parks=0;AllowStop=$true}
        $adapter=@{IsIdleAndOwnsRoutes={$true};CaptureLegacy={@{Snapshot='old'}};ParkLegacy={$counts.Parks++;return $true}.GetNewClosure()
            StartVerified={param($s,$at);$signal.ProcessStartedUtcTicks=$at;$signal.LastSuccessfulPollUtcTicks=$at;return @{ProcessId=101;ProcessStartedUtcTicks=$at}}.GetNewClosure()
            ReadPairedHealth={$signal}.GetNewClosure()
            StopCandidate={$counts.AllowStop}.GetNewClosure()
            RestoreLegacy={$counts.Restored++;return $true}.GetNewClosure()}
        try{
            # Closing/declining the future setup approval must never enter
            # the transaction. WhatIf also must not park/start or write a route.
            $beforeRouteCalls=$script:FixtureRouteCalls
            if((Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $adapter -ExplicitConsent:$false -Confirm:$false) -cne 'NotAuthorized' -or
               (Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $adapter -ExplicitConsent -WhatIf) -cne 'NotAuthorized' -or
               $counts.Parks -ne 0 -or $counts.Restored -ne 0 -or $script:FixtureRouteCalls -ne $beforeRouteCalls -or
               [IO.File]::Exists((Join-Path $folder 'github-home-handoff.pending')) -or [IO.File]::Exists($script:FixtureContext.File)){
                throw 'Declined setup or preview reached the Home first-switch transaction.'
            }
            foreach($flag in @($false,$true)){
                $withFlag=$handoff.Clone();$withFlag.AllowAutomaticHomeUpdates=$flag
                $routeOnly=Get-CafeHomeFirstSwitchRoutePolicy $withFlag
                if($routeOnly.Count -ne 10 -or $routeOnly.ContainsKey('AllowAutomaticHomeUpdates') -or $withFlag.AllowAutomaticHomeUpdates -ne $flag){throw 'Receipt-only bool leaked into task policy.'}
                if((Invoke-CafePublishedHomeFirstSwitch -Policy $withFlag -Local $adapter -ExplicitConsent -Confirm:$false) -cne 'PersistentTrayProtocolMissing' -or $counts.Parks){throw 'Valid automatic update bool failed first-switch schema or parked legacy.'}
            }
            foreach($bad in @(@{AllowAutomaticHomeUpdates='True'},@{Unexpected=$true},@{AllowAutomaticHomeUpdates=1})){
                $wrong=$handoff.Clone();foreach($key in $bad.Keys){$wrong[$key]=$bad[$key]}
                $denied=$false;try{$null=Invoke-CafePublishedHomeFirstSwitch -Policy $wrong -Local $adapter -ExplicitConsent -Confirm:$false}catch{$denied=$true}
                if(-not $denied -or $counts.Parks){throw 'Invalid first-switch policy was not rejected before parking.'}
            }
            if((Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $adapter -ExplicitConsent -Confirm:$false) -cne 'PersistentTrayProtocolMissing' -or
               $counts.Parks -ne 0 -or [IO.File]::Exists((Join-Path $folder 'github-home-handoff.pending'))){
                throw 'Rejected installer preflight interrupted the existing Home Agent.'
            }
            $script:FixturePreflight='PreflightVerified'
            $handoff.AllowAutomaticHomeUpdates=$true
            if((Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $adapter -ExplicitConsent -Confirm:$false) -cne 'LegacyRestored' -or $counts.Restored -ne 1 -or $script:FixtureRouteCalls -ne 1 -or [IO.File]::Exists($script:FixtureContext.File)){
                throw 'Verified rollback did not restart the old agent and clear the recovery record.'
            }
            # Exercise the actual held-probe branch used by the public first
            # switch operator. Only the candidate process/transport is inert.
            function script:Invoke-CafeVerifiedHomeCheckInProbe {
                param($HomeTrust,$PairedUserSid,$ConfirmExclusiveHandoff,$WhileCheckedIn,[switch]$ExplicitConsent,[switch]$Confirm)
                if($HomeTrust.ContainsKey('AllowAutomaticHomeUpdates')){throw 'Receipt consent leaked into runtime proof parameters.'}
                $p=[Diagnostics.Process]::GetCurrentProcess()
                try{
                    $held=[pscustomobject]@{Version=$HomeTrust.Version;SourceSha=$HomeTrust.ApprovedSourceSha}
                    $pulse=@{ProcessId=$p.Id;ProcessStartedUtcTicks=$p.StartTime.ToUniversalTime().Ticks}
                    $null=& $WhileCheckedIn $held $pulse $p
                    return 'ProbeRejected'
                }finally{$p.Dispose()}
            }
            $heldAdapter=@{IsIdleAndOwnsRoutes=$adapter.IsIdleAndOwnsRoutes;CaptureLegacy=$adapter.CaptureLegacy;ParkLegacy=$adapter.ParkLegacy;RestoreLegacy=$adapter.RestoreLegacy}
            $heldResult=Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $heldAdapter -UseHeldCheckIn -ExplicitConsent -Confirm:$false
            if($heldResult -cne 'LegacyRestored' -or
               $counts.Restored -ne 2 -or $script:FixtureRouteCalls -ne 2 -or [IO.File]::Exists($script:FixtureContext.File)){throw ('Held-probe route: '+$heldResult+' restored='+$counts.Restored+' route='+$script:FixtureRouteCalls)}
            $counts.AllowStop=$false
            if((Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $adapter -ExplicitConsent -Confirm:$false) -cne 'RecoveryRequired' -or $counts.Restored -ne 2){
                throw 'Uncertain candidate exit started the old agent.'
            }
            if((Invoke-CafePublishedHomeFirstSwitch -Policy $handoff -Local $adapter -ExplicitConsent -Confirm:$false) -cne 'ExistingHandoffNeedsReview'){
                throw 'Interrupted handoff was replayed automatically.'
            }
        }finally{
            [IO.File]::Delete($agent)
            [IO.File]::Delete((Join-Path $folder 'github-home-handoff.lock'))
            [IO.File]::Delete((Join-Path $folder 'github-home-handoff.pending'))
            [IO.File]::Delete($script:FixtureContext.File)
            [IO.File]::Delete((Join-Path $folder 'activity.lock'))
        }

        $db=@{Current=$actual.after;Writes=0}
        $routeMock=@{
            ReadRoute={param($name) $db.Current}.GetNewClosure()
            CompareAndSetRoute={
                param($name,$expected,$replacement)
                if($name -cne 'SignIn' -or $db.Current -cne $expected){return $false}
                $db.Current=$replacement
                $db.Writes++
                return $true
            }.GetNewClosure()
        }
        if((Restore-CafeGitHubHomeSignInAfterFailedHealth $routeMock $actual {$false}) -cne 'RouteNeedsRecovery' -or $db.Writes){throw 'Busy restore touched a task.'}
        if((Restore-CafeGitHubHomeSignInAfterFailedHealth $routeMock $actual {$true}) -cne 'LegacyRouteRestoredAfterFailedHealth' -or $db.Current -cne $actual.before -or $db.Writes -ne 1){throw 'Failed health did not restore the original action.'}
        $db.Current='third party change'
        if((Restore-CafeGitHubHomeSignInAfterFailedHealth $routeMock $actual {$true}) -cne 'RouteNeedsRecovery' -or $db.Writes -ne 1){throw 'Restore overwrote an unrelated task change.'}
        $caught=$false
        try{Write-CafeHomeSignInJournal $context $journal}catch{$caught=$true}
        if(-not $caught){throw 'Existing recovery record was overwritten.'}
        $caught=$false
        $policy.Version='2026.12.22.3'
        try{$null=Read-CafeHomeSignInJournal $context $policy}catch{$caught=$true}
        if(-not $caught){throw 'Wrong version accepted a recovery record.'}
        $policy.Version=$journal.version

        $boot=Join-Path $folder 'github-home-active.v1'
        $trust=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\GitHubTrust\Home'
        $approve=@{Version=$policy.Version;MinimumVersion='2026.12.22.1';ApprovedSourceSha=('3'*40);PairedUserSid=$policy.Owner
            AuthenticatedControllerSha256=$policy.Controller;VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl')
            ApprovedLegacyArgumentsSha256=$policy.Legacy;IndependentVerifierSha256=('4'*64);IndependentRootSha256=('5'*64)}
        $slot=@{Status='RetainedProofVerifiedHeld';Version=$approve.Version;SourceSha=$approve.ApprovedSourceSha}
        try{
            Write-CafeGitHubHomeBootReceipt $context $approve $slot
            $saved=Read-CafeGitHubHomeBootReceipt $context $policy.Owner $policy.Controller
            if($saved.source -cne $approve.ApprovedSourceSha -or $saved.version -cne $approve.Version -or $saved.legacy -cne $policy.Legacy){throw 'Changed boot binding.'}
            $rejected=$false
            try{$null=Read-CafeGitHubHomeBootReceipt $context $policy.Owner ('6'*64)}catch{$rejected=$true}
            if(-not $rejected){throw 'Unexpected controller got the Home boot receipt.'}
            $rejected=$false
            try{Write-CafeGitHubHomeBootReceipt $context $approve $slot}catch{$rejected=$true}
            if(-not $rejected){throw 'Existing Home boot receipt was overwritten.'}
        }finally{[IO.File]::Delete($boot)}

        foreach($flag in @($false,$true)){
            $withFlag=$approve.Clone();$withFlag.AllowAutomaticHomeUpdates=$flag
            try{
                Write-CafeGitHubHomeBootReceipt $context $withFlag $slot
                $saved=Read-CafeGitHubHomeBootReceipt $context $policy.Owner $policy.Controller
                if($flag){if($saved.schema -ne 3 -or -not $saved.autoUpdates){throw 'Explicit automatic-update opt-in not retained.'}}
                elseif($saved.schema -ne 2 -or $saved.Contains('autoUpdates')){throw 'False automatic-update consent enabled updates.'}
            }finally{[IO.File]::Delete($boot)}
        }

        $rebindContext=$context.Clone()
        $rebindContext.File=Join-Path $folder 'controller-rebind-test.v1'
        $argument='-NoProfile -STA -WindowStyle Hidden -EncodedCommand QQ=='
        $before=& $script:Route {
            param($a)
            ConvertTo-CafeRouteSnapshot ('<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><Actions><Exec><Arguments>'+$a+'</Arguments></Exec></Actions></Task>') 'D:'
        } $argument
        $approve.ApprovedLegacyArgumentsSha256=& $script:Route {
            param($snapshot) Get-CafeApprovedLegacyArgumentsDigest $snapshot
        } $before
        $newDigest='6'*64
        $oldRow=[ordered]@{schema=1;owner=$policy.Owner;version=$policy.Version;controller=$policy.Controller
            legacy=$approve.ApprovedLegacyArgumentsSha256;before=$before;after='exact committed managed task'}
        try{
            Write-CafeGitHubHomeBootReceipt $rebindContext $approve $slot
            Write-CafeHomeSignInJournal $rebindContext $oldRow
            foreach($observed in @('unrelated task change',$oldRow.before)){
                $rejected=$false
                try{$null=New-CafeGitHubHomeControllerRebindPlan $rebindContext $policy.Owner $policy.Controller $newDigest $observed}catch{$rejected=$true}
                if(-not $rejected){throw 'Unexpected route authorized a rebind.'}
            }
            $oldBootHash=(Get-FileHash -LiteralPath $boot).Hash
            $oldJournalHash=(Get-FileHash -LiteralPath $rebindContext.File).Hash
            $plan=New-CafeGitHubHomeControllerRebindPlan $rebindContext $policy.Owner $policy.Controller $newDigest $oldRow.after
            if((Get-FileHash -LiteralPath $boot).Hash -cne $oldBootHash -or (Get-FileHash -LiteralPath $rebindContext.File).Hash -cne $oldJournalHash){
                throw 'Planning changed the current enrollment.'
            }
            $entry=Join-Path $folder 'entry'
            $null=[IO.Directory]::CreateDirectory($entry)
            $fixtureExe=Join-Path $entry 'CafeManagedUpdateHost.exe'
            $fixtureOld=$script:Utf8.GetBytes('old fixture controller, not executable')
            $fixtureNew=$script:Utf8.GetBytes('new fixture controller, not executable')
            [IO.File]::WriteAllBytes($fixtureExe,$fixtureOld)
            $previous=& $script:Core {param($b) Get-CafeManagedSHA $b} $fixtureOld
            $next=& $script:Core {param($b) Get-CafeManagedSHA $b} $fixtureNew
            try{
                $calls=@{Value=0}
                $gate={$calls.Value++;return ($calls.Value -lt 4)}.GetNewClosure()
                if((Invoke-CafeControllerRebindFileSet $rebindContext $plan $fixtureNew $previous $next $gate) -cne 'RecoveryRequired'){
                    throw 'Interrupted replacement did not retain recovery.'
                }
                if((Get-FileHash -LiteralPath $fixtureExe).Hash.ToLowerInvariant() -cne $next -or
                   (Get-FileHash -LiteralPath $boot).Hash -cne $oldBootHash){throw 'Fixture did not reach the intended interruption.'}
                if((Restore-CafeControllerRebindFileSet $rebindContext {$true}) -cne 'PreviousControllerRestored'){
                    throw 'Protected recovery could not undo a partial replacement.'
                }
                if((Invoke-CafeControllerRebindFileSet $rebindContext $plan $fixtureNew $previous $next {$true}) -cne 'ControllerStagedForHealthCheck'){
                    throw 'Verified file set could not be staged.'
                }
                if((Restore-CafeControllerRebindFileSet $rebindContext {$true}) -cne 'PreviousControllerRestored' -or
                   (Get-FileHash -LiteralPath $fixtureExe).Hash.ToLowerInvariant() -cne $previous -or
                   (Get-FileHash -LiteralPath $boot).Hash -cne $oldBootHash -or
                   (Get-FileHash -LiteralPath $rebindContext.File).Hash -cne $oldJournalHash){throw 'Full replacement did not roll back exactly.'}
            }finally{
                [IO.File]::Delete($fixtureExe)
                [IO.File]::Delete((Join-Path $folder 'github-home-handoff.pending'))
                [IO.File]::Delete((Join-Path $folder 'github-home-controller-rebind.v1'))
                [IO.Directory]::Delete($entry)
            }
            [IO.File]::WriteAllBytes($boot,$plan.ActiveBytes)
            [IO.File]::WriteAllBytes($rebindContext.File,$plan.JournalBytes)
            $newBinding=Read-CafeGitHubHomeBootReceipt $rebindContext $policy.Owner $newDigest
            $newJournal=Read-CafeHomeSignInJournal $rebindContext @{Owner=$policy.Owner;Version=$policy.Version;Controller=$newDigest;Legacy=$oldRow.legacy}
            if($newBinding.schema -ne 3 -or -not $newBinding.autoUpdates -or $newBinding.version -cne $approve.Version -or
               $newBinding.source -cne $approve.ApprovedSourceSha -or $newBinding.verifier -cne $approve.IndependentVerifierSha256 -or
               $newBinding.root -cne $approve.IndependentRootSha256 -or $newJournal.before -cne $oldRow.before -or $newJournal.after -cne $oldRow.after){
                throw 'Rebind changed the original runtime, trust or startup route.'
            }
            $rejected=$false
            try{$null=Read-CafeGitHubHomeBootReceipt $rebindContext $policy.Owner $policy.Controller}catch{$rejected=$true}
            if(-not $rejected){throw 'Old controller accepted the new boot receipt.'}
            # An updating installation has four protected counterparts.
            # Keep a completed v1 recovery record throughout interrupted v2.
            $entry=Join-Path $folder 'entry'
            $null=[IO.Directory]::CreateDirectory($entry)
            $exe=Join-Path $entry 'CafeManagedUpdateHost.exe'
            $v1=Join-Path $folder 'github-home-controller-rebind.v1'
            $v2=Join-Path $folder 'github-home-controller-rebind.v2'
            $stateFile=Join-Path $folder 'github-home-update-state.v1'
            $lockFile=Join-Path $folder 'github-home-handoff.lock'
            # A controller replacement must never strand a separately
            # enrolled, controller-bound Home Starter.
            if(-not (Test-CafeControllerReplacementPreservesStarter $folder)){throw 'Absent Starter blocked maintenance.'}
            $starterFixture=Join-Path $folder 'HomeStarter'
            $null=[IO.Directory]::CreateDirectory($starterFixture)
            try{
                foreach($leaf in @('starter-enrollment.v1','starter-update-state.v1','starter-scoped.v1',
                    'starter-first-pending.v1','StarterOff','starter-retirement-scope.v1','unrecognized.pending')){
                    $item=Join-Path $starterFixture $leaf
                    [IO.File]::WriteAllText($item,'inert')
                    try{
                        if(Test-CafeControllerReplacementPreservesStarter $folder){throw 'Controller replacement would strand Starter.'}
                        if([IO.File]::ReadAllText($item) -cne 'inert'){throw 'Guard modified retained Starter receipt.'}
                    }finally{[IO.File]::Delete($item)}
                    $null=[IO.Directory]::CreateDirectory($item)
                    try{
                        if(Test-CafeControllerReplacementPreservesStarter $folder){throw 'Malformed Starter record permitted controller replacement.'}
                        if(-not [IO.Directory]::Exists($item)){throw 'Guard modified malformed Starter record.'}
                    }finally{[IO.Directory]::Delete($item,$false)}
                }
                $slotRoot=Join-Path $starterFixture 'slots'
                $slot=Join-Path $slotRoot '2026.12.23.3'
                $null=[IO.Directory]::CreateDirectory($slot)
                $accepted=Join-Path $slot 'starter-accepted.v1'
                [IO.File]::WriteAllText($accepted,'orphan-proof')
                try{
                    if(Test-CafeControllerReplacementPreservesStarter $folder){throw 'Orphan accepted slot permitted controller replacement.'}
                    if([IO.File]::ReadAllText($accepted) -cne 'orphan-proof'){throw 'Guard modified orphan receipt.'}
                }finally{[IO.File]::Delete($accepted);[IO.Directory]::Delete($slot,$false)}
                try{if(Test-CafeControllerReplacementPreservesStarter $folder){throw 'Empty slots directory treated as vacant Starter.'}}finally{[IO.Directory]::Delete($slotRoot,$false)}
                foreach($leaf in @('slots','StarterOff','unknown-file')){
                    $unknown=Join-Path $starterFixture $leaf
                    [IO.File]::WriteAllText($unknown,'untouched')
                    try{
                        if(Test-CafeControllerReplacementPreservesStarter $folder){throw 'Unknown/partial Starter inventory permitted controller replacement.'}
                        if([IO.File]::ReadAllText($unknown) -cne 'untouched'){throw 'Guard modified partial Starter inventory.'}
                    }finally{[IO.File]::Delete($unknown)}
                }
                foreach($leaf in @('slots','UsedRequests','unknown-recovery-directory')){
                    $item=Join-Path $starterFixture $leaf
                    $null=[IO.Directory]::CreateDirectory($item)
                    try{
                        if(Test-CafeControllerReplacementPreservesStarter $folder){throw 'Controller replacement accepted unretired or unknown Starter directory.'}
                    }finally{[IO.Directory]::Delete($item,$false)}
                }
                if(-not (Test-CafeControllerReplacementPreservesStarter $folder)){throw 'Empty Starter fixture blocked maintenance.'}
            }finally{[IO.Directory]::Delete($starterFixture,$false)}
            # Verify the actual pair digest reader and revocation barrier
            # using synthetic data, never an installed pair or secret.
            $pairFixture=Join-Path $folder 'pair-reader-fixture'
            $pairHome=Join-Path $pairFixture 'Managed'
            $pairRemote=Join-Path $pairFixture 'HomeRemote'
            $null=[IO.Directory]::CreateDirectory($pairHome)
            $null=[IO.Directory]::CreateDirectory($pairRemote)
            $pairFile=Join-Path $pairRemote 'Device.json'
            $revocation=Join-Path $pairRemote 'UnpairPending'
            try{
                [IO.File]::WriteAllText($pairFile,'{"fixture":true}')
                $commands=Get-CafeControllerReviewCommands
                $expectedPair=(Get-FileHash -LiteralPath $pairFile).Hash.ToLowerInvariant()
                $ambientCore=$script:Core
                try{
                    $script:Core=$null
                    if((& $commands.PairDigest @{Root=$pairHome} $commands) -cne $expectedPair){throw 'Pinned pair reader mismatch.'}
                    [IO.File]::WriteAllText($revocation,'inert')
                    $blocked=$false
                    try{$null=& $commands.PairDigest @{Root=$pairHome} $commands}catch{$blocked=$true}
                    if(-not $blocked){throw 'Revocation barrier skipped.'}
                }finally{$script:Core=$ambientCore}
            }finally{
                [IO.File]::Delete($revocation)
                [IO.File]::Delete($pairFile)
                [IO.Directory]::Delete($pairRemote,$false)
                [IO.Directory]::Delete($pairHome,$false)
                [IO.Directory]::Delete($pairFixture,$false)
            }
            $fixturePair=@{Value=('8'*64)}
            Set-Item Function:script:Get-CafeControllerPairDigest -Value ({$fixturePair.Value}.GetNewClosure())
            $lease=[IO.FileStream]::new($lockFile,'CreateNew','ReadWrite','None')
            try{
                $priorImage=$script:Utf8.GetBytes('installed fixture image')
                $nextImage=$script:Utf8.GetBytes('candidate fixture image')
                $installed=& $script:Core {param($b) Get-CafeManagedSHA $b} $priorImage
                $new=& $script:Core {param($b) Get-CafeManagedSHA $b} $nextImage
                [IO.File]::WriteAllBytes($exe,$priorImage)
                $newBinding.controller=$installed
                $newJournal.controller=$installed
                [IO.File]::WriteAllBytes($boot,(Protect-CafeGitHubHomeBootRecord $rebindContext $newBinding))
                [IO.File]::Delete($rebindContext.File)
                Write-CafeHomeSignInJournal $rebindContext $newJournal
                $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -DisableNameChecking -PassThru
                & $stateModule {
                    param($root,$handle,$rec)
                    $ctx=New-UpdateContext $root $handle $rec
                    $sel=Read-UpdateState $ctx
                    $sel.Active='2026.12.23.4';$sel.Source='4'*40;$sel.High='2026.12.23.5'
                    Write-UpdateState $ctx $sel
                } $folder $lease $newBinding
                $targets=Get-CafeControllerRebindTargets $rebindContext 2
                $oldHashes=@(foreach($target in $targets){(Get-FileHash -LiteralPath $target).Hash.ToLowerInvariant()})
                $items=@(foreach($digest in $oldHashes[0..2]){
                    $inert=$script:Utf8.GetBytes('historical fixture data')
                    $hash=& $script:Core {param($b) Get-CafeManagedSHA $b} $inert
                    [ordered]@{old=[Convert]::ToBase64String($inert);before=$hash;after=$digest}
                })
                $history=[ordered]@{schema=1;id=('7'*32);route=$oldRow.after;items=$items}
                [IO.File]::WriteAllBytes($v1,(Protect-CafeControllerRebindRecovery $rebindContext $history))
                $historyHash=(Get-FileHash -LiteralPath $v1).Hash
                $plan2=New-CafeGitHubHomeControllerRebindPlan $rebindContext $policy.Owner $installed $new $oldRow.after $lease
                $plan2.PairDigest=$fixturePair.Value
                if($plan2.Selection.ActiveVersion -cne '2026.12.23.4' -or $plan2.Selection.High -cne '2026.12.23.5'){
                    throw 'Controller upgrade selected baseline or replayed an attempted version.'
                }
                $calls=@{Value=0}
                $gate={$calls.Value++;return ($calls.Value -lt 6)}.GetNewClosure()
                if((Invoke-CafeControllerRebindFileSet $rebindContext $plan2 $nextImage $installed $new $gate $oldRow.after) -cne 'RecoveryRequired' -or
                   (Get-FileHash -LiteralPath $stateFile).Hash.ToLowerInvariant() -cne $oldHashes[3]){
                    throw 'Interrupted controller maintenance did not retain recoverable state.'
                }
                $intended=[IO.File]::ReadAllBytes($boot)
                [IO.File]::WriteAllText($boot,'unexpected trial file')
                if((Restore-CafeControllerRebindFileSet $rebindContext {$true} $oldRow.after $installed) -cne 'RecoveryRequired'){
                    throw 'Recovery accepted a substituted file.'
                }
                [IO.File]::WriteAllBytes($boot,$intended)
                if((Restore-CafeControllerRebindFileSet $rebindContext {$true} $oldRow.after $installed) -cne 'PreviousControllerRestored'){
                    throw 'Interrupted v2 did not restore the old controller.'
                }
                if((Invoke-CafeControllerRebindFileSet $rebindContext $plan2 $nextImage $installed $new {$true} $oldRow.after) -cne 'ControllerStagedForHealthCheck'){
                    throw 'v2 controller review did not stage.'
                }
                $bound=Read-CafeGitHubHomeBootReceipt $rebindContext $policy.Owner $new
                $moved=& $stateModule {param($root,$handle,$rec) Update-CafeGitHubHomeSelection -Root $root -Lock $handle -Enrollment $rec -Operation Read} $folder $lease $bound
                if($moved.Active -cne '2026.12.23.4' -or $moved.High -cne '2026.12.23.5'){throw 'Verified review moved runtime selection.'}
                if((Restore-CafeControllerRebindFileSet $rebindContext {$true} $oldRow.after $installed) -cne 'PreviousControllerRestored'){
                    throw 'Staged v2 did not restore.'
                }
                $after=@(foreach($target in $targets){(Get-FileHash -LiteralPath $target).Hash.ToLowerInvariant()})
                if(($after -join ',') -cne ($oldHashes -join ',') -or (Get-FileHash -LiteralPath $v1).Hash -cne $historyHash){
                    throw 'Recovery did not restore the four exact files or modified old history.'
                }
                if((Invoke-CafeControllerRebindFileSet $rebindContext $plan2 $nextImage $installed $new {$true} $oldRow.after) -cne 'ControllerStagedForHealthCheck'){
                    throw 'v2 health fixture did not stage.'
                }
                $archive=Join-Path $folder ('github-home-controller-rebind-history-'+$new+'.v2')
                $review=Read-CafeControllerRebindRecovery $rebindContext $v2
                $reviewHash=(Get-FileHash -LiteralPath $v2).Hash
                $trial=New-CafeControllerMaintenanceTrial $rebindContext $review $oldRow.after $new '2026.12.23.4' ('4'*40) {$true} $lease
                if($trial.MaintenanceDiagnostic.Code -cne 'CallbackNotInvoked'){throw 'Unexpected initial maintenance diagnostic.'}
                $fixturePair.Value='9'*64
                if((& $trial.Confirm '2026.12.23.4' ('4'*40) $trial.Nonce ([DateTime]::UtcNow.Ticks) $PID) -or [IO.File]::Exists($archive)){
                    throw 'Changed pairing incorrectly finalized controller maintenance.'
                }
                if($trial.MaintenanceDiagnostic.Code -cne 'FinalizationRejected' -or $trial.MaintenanceDiagnostic.Phase -cne 'ReviewedFilesOrPairChanged'){throw 'Changed pair diagnostic was lost.'}
                $fixturePair.Value=$plan2.PairDigest
                if((& $trial.Confirm '2026.12.23.4' ('4'*40) $trial.Nonce 1 $PID) -or
                   (& $trial.Confirm '2026.12.23.4' ('4'*40) ('d'*64) ([DateTime]::UtcNow.Ticks) $PID) -or
                   (& $trial.Confirm '2026.12.23.4' ('4'*40) $trial.Nonce ([DateTime]::UtcNow.Ticks) ($PID+1)) -or
                   (& $trial.Confirm '2026.12.23.4' ('d'*40) $trial.Nonce ([DateTime]::UtcNow.Ticks) $PID) -or [IO.File]::Exists($archive)){
                    throw 'Unrelated or stale health evidence finalized controller maintenance.'
                }
                if($trial.MaintenanceDiagnostic.Code -cne 'TrialEvidenceMismatch' -or $trial.MaintenanceDiagnostic.Phase -cne 'TrialEvidence'){throw 'Invalid health evidence diagnostic was lost.'}
                # Exercise a real archive conflict and preserve the pending record.
                [IO.File]::WriteAllText($archive,'occupied archive fixture')
                try{
                    $rejected=& $trial.Confirm '2026.12.23.4' ('4'*40) $trial.Nonce ([DateTime]::UtcNow.Ticks) $PID
                    if($rejected -isnot [bool] -or $rejected -or
                       $trial.MaintenanceDiagnostic.Code -cne 'ConfirmationException' -or
                       $trial.MaintenanceDiagnostic.Phase -cne 'ArchiveMove' -or
                       $trial.MaintenanceDiagnostic.ExceptionType -ceq 'None' -or
                       -not [IO.File]::Exists($v2) -or [IO.File]::ReadAllText($archive) -cne 'occupied archive fixture'){
                        throw 'Archive conflict lost precise diagnostics or modified reviewed files.'
                    }
                }finally{[IO.File]::Delete($archive)}
                $errors=$null
                $agentAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '../HomeRemote.ps1'),[ref]$null,[ref]$errors)
                $health=$agentAst.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Confirm-HomeGitHubTrayUpdate'},$true)
                if($errors -or -not $health){throw 'Cannot load the exact tray confirmation test entry.'}
                # Invoke the real tray confirmation from a distinct module like
                # HomeRemote.ps1 rather than from the controller's test scope.
                $trayScope=New-Module -ArgumentList @($health.Extent.Text) -ScriptBlock {
                    param($healthSource)
                    . ([scriptblock]::Create($healthSource))
                    $script:trialCodes=[Collections.Generic.List[string]]::new()
                    $script:MaintenanceFixtureJob=[pscustomobject]@{id='never-dispatch'}
                    function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code,$Failure){$script:trialCodes.Add($Step+'/'+$Code)}
                    function Test-HomeGitHubAgentDispatch($Managed,[switch]$VerifyRelease){[bool]$VerifyRelease}
                    function Test-HomeAgentCS2Session {$false}
                    function Read-HomeConfig {@{Origin='simulated-dashboard';Token='inert'}}
                    function Call-Home($Origin,$Token,$Route,$Payload){
                        if($Origin -cne 'simulated-dashboard' -or $Token -cne 'inert' -or $Route -cne '/device/v2/poll' -or
                            $Payload.ready -ne $false -or @($Payload.allowed).Count -ne 0){throw 'Invalid maintenance poll.'}
                        @{job=$script:MaintenanceFixtureJob}
                    }
                }
                $bootMock=[pscustomobject]@{UpdateTrial=$trial;Slot=@{SourceSha='4'*40}}
                $managedMock=@{GitHubStartupOnly=$true;GitHubBoot=$bootMock;Version='2026.12.23.4'}
                $busy=& $trayScope {param($mock) Confirm-HomeGitHubTrayUpdate $mock $null} $managedMock
                if($busy -or [IO.File]::Exists($archive)){
                    throw 'A busy mock dashboard finalized maintenance.'
                }
                if('Poll/UnexpectedJob' -cnotin (& $trayScope {$script:trialCodes})){throw 'Missing fixed busy health reason.'}
                # Run the extracted health function in a real script file,
                # not only another module within the controller fixture scope.
                $trayFile=Join-Path $folder 'ControllerHealthFixture.ps1'
                $fixturePrelude=@'
param($Mock)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code,$Failure){$Managed.FixtureCodes.Add($Step+'/'+$Code)}
function Test-HomeGitHubAgentDispatch($Managed,[switch]$VerifyRelease){[bool]$VerifyRelease}
function Test-HomeAgentCS2Session {$false}
function Read-HomeConfig {@{Origin='simulated-dashboard';Token='inert'}}
function Call-Home($Origin,$Token,$Route,$Payload){
    if($Origin -cne 'simulated-dashboard' -or $Token -cne 'inert' -or $Route -cne '/device/v2/poll' -or
       $Payload.ready -ne $false -or @($Payload.allowed).Count -ne 0){throw 'Invalid maintenance poll.'}
    @{job=$null}
}
'@
                $managedMock.FixtureCodes=[Collections.Generic.List[string]]::new()
                $originalCore=$script:Core
                $originalUtf8=$script:Utf8
                try{
                    [IO.File]::WriteAllText($trayFile,($fixturePrelude+[Environment]::NewLine+$health.Extent.Text+[Environment]::NewLine+'Confirm-HomeGitHubTrayUpdate $Mock $null'))
                    $script:Core=$null
                    $script:Utf8=$null
                    $healthy=& $trayFile $managedMock
                }finally{
                    $script:Core=$originalCore
                    $script:Utf8=$originalUtf8
                    [IO.File]::Delete($trayFile)
                }

                if($healthy -isnot [bool] -or -not $healthy -or $trial.MaintenanceDiagnostic.Code -cne 'Confirmed' -or $trial.MaintenanceDiagnostic.Phase -cne 'ArchiveCommitted' -or
                   [IO.File]::Exists($v2) -or (Get-FileHash -LiteralPath $archive).Hash -cne $reviewHash -or
                   (& $trial.Confirm '2026.12.23.4' ('4'*40) $trial.Nonce ([DateTime]::UtcNow.Ticks) $PID)){
                    throw 'Valid paired trial did not finalize exactly once across module scope.'
                }
                if('Confirm/Confirmed' -cnotin $managedMock.FixtureCodes){throw 'Missing fixed successful health reason.'}
                [IO.File]::Delete($archive)
            }finally{
                $lease.Dispose()
                foreach($testFile in @($exe,$v1,$v2,$stateFile,$lockFile,(Join-Path $folder 'github-home-handoff.pending'))){[IO.File]::Delete($testFile)}
                [IO.Directory]::Delete($entry,$false)
            }
        }finally{[IO.File]::Delete($boot);[IO.File]::Delete($rebindContext.File)}

        # Real isolated STA runspace + WinForms callback regression. The
        # desktop launcher has top-level functions even though the controller
        # itself was imported as a private module. No real UI is displayed.
        $fakeLauncher=Join-Path $folder 'desktop-held-fixture.bat'
        $fakeLease=Join-Path $folder 'desktop-held-fixture.lock'
        [IO.File]::WriteAllText($fakeLauncher,'inert')
        $heldLauncher=$null;$heldDesktop=$null
        $savedScript=$env:CAFE_SCRIPT;$savedManaged=$env:CAFE_MANAGED_LAUNCH
        try{
            $heldLauncher=[IO.FileStream]::new($fakeLauncher,'Open','Read','Read')
            $heldDesktop=[IO.FileStream]::new($fakeLease,'CreateNew','ReadWrite','None')
            $payload={
                $ErrorActionPreference='Stop'
                Add-Type -AssemblyName System.Windows.Forms
                if(-not (Test-CafeGitHubHomeSettingsLaunch) -or (Get-CafeGitHubHomeSettingsPair).PairTag -cne ('c'*64)){
                    throw 'Verified settings bridge unavailable.'
                }
                function Update-DesktopFixtureRounded {param($Control) $Control.Tag='callback-ok'}
                $b=New-Object Windows.Forms.Button
                try{
                    $rounded=$b
                    $b.Add_SizeChanged({Update-DesktopFixtureRounded -Control $rounded}.GetNewClosure())
                    $b.Width=42
                    if($b.Tag -cne 'callback-ok'){throw 'Desktop event lost its launcher function.'}
                }finally{$b.Dispose()}
            }
            if((Invoke-CafeVerifiedDesktopRunspace ($payload.ToString()) $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=('c'*64);Origin='inert'}) -cne 'Closed' -or
               -not $heldLauncher.CanRead -or -not $heldDesktop.CanWrite -or
               $env:CAFE_SCRIPT -cne $savedScript -or $env:CAFE_MANAGED_LAUNCH -cne $savedManaged){
                throw 'Verified desktop did not preserve its held leases or restore its environment.'
            }
            # Handled PowerShell errors leave HadErrors set even when the
            # stream is empty and the invocation completed. The same native
            # verified runspace must not turn a normal window close into an
            # ArgumentOutOfRangeException by indexing the empty collection.
            $raw=[PowerShell]::Create()
            try{
                $null=$raw.AddScript('try{throw "fixture-caught"}catch{};Write-Error "fixture-suppressed" -ErrorAction SilentlyContinue')
                $null=$raw.Invoke()
                if(-not $raw.HadErrors -or $raw.Streams.Error.Count -ne 0 -or $raw.InvocationStateInfo.State -ne [Management.Automation.PSInvocationState]::Completed){
                    throw 'Expected native handled-error/empty-stream condition was not reproduced.'
                }
            }finally{$raw.Dispose()}
            $noWindow='try{throw "fixture-caught"}catch{};Write-Error "fixture-suppressed" -ErrorAction SilentlyContinue'
            $rejected=$false
            try{$null=Invoke-CafeVerifiedDesktopRunspace $noWindow $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=('c'*64);Origin='inert'}}
            catch{$rejected=$_.Exception.Message -match 'without a fresh window-entry witness' -and $_.Exception -isnot [ArgumentOutOfRangeException]}
            if(-not $rejected){throw 'Handled error with no real window-entry witness was accepted or misdiagnosed.'}
            # Reuse the real launcher timing type and actual Shown marker,
            # not a fake readiness property or an external test callback.
            $stock=[IO.File]::ReadAllText([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\cafe.bat')))
            $typeCode=[regex]::Match($stock,"(?s)Add-Type -Language CSharp -TypeDefinition @'\r?\n.*?\r?\n'@")
            if(-not $typeCode.Success -or $typeCode.Value -notmatch 'class CafeTimingTrace'){throw 'Actual dashboard timing type not found.'}
            $closeBody={
                try{throw 'fixture-caught'}catch{}
                Write-Error 'fixture-suppressed' -ErrorAction SilentlyContinue
                $form=[Windows.Forms.Form]::new()
                # Actual native ShowDialog/Shown/Close, fully transparent and
                # offscreen; no Cafe actions or real user-visible window.
                $form.ShowInTaskbar=$false
                $form.StartPosition=[Windows.Forms.FormStartPosition]::Manual
                $form.Location=[Drawing.Point]::new(-20000,-20000)
                $form.Opacity=0
                $form.Add_Shown({[CafeTimingTrace]::MarkDashboardReady();$form.Close()})
                [void]$form.ShowDialog()
                $form.Dispose()
            }
            $closePayload='Add-Type -AssemblyName System.Windows.Forms,System.Drawing'+[Environment]::NewLine+$typeCode.Value+[Environment]::NewLine+$closeBody.ToString()
            if((Invoke-CafeVerifiedDesktopRunspace $closePayload $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=('c'*64);Origin='inert'}) -cne 'Closed'){
                throw 'A real shown/closed verified window with only handled errors was rejected.'
            }
            foreach($failurePayload in @('Write-Error "fixture-unhandled" -ErrorAction Continue','throw "fixture-terminating"')){
                $rejected=$false
                try{$null=Invoke-CafeVerifiedDesktopRunspace $failurePayload $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=('c'*64);Origin='inert'}}
                catch{$rejected=$_.Exception.Message -match 'fixture-(unhandled|terminating)' -and $_.Exception -isnot [ArgumentOutOfRangeException]}
                if(-not $rejected){throw 'A genuine error was lost or replaced with an empty-stream exception.'}
            }
            $stalePayload='Add-Type -AssemblyName System.Windows.Forms; $form=[Windows.Forms.Form]::new(); $form.Dispose(); '+$noWindow
            $rejected=$false
            try{$null=Invoke-CafeVerifiedDesktopRunspace $stalePayload $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=('c'*64);Origin='inert'}}
            catch{$rejected=$_.Exception.Message -match 'without a fresh window-entry witness'}
            if(-not $rejected){throw 'A stale timing type from a previous invocation was accepted as a new window.'}
            # Real owner-protected, session-local event with unique fixture
            # identity. It neither touches a paired PC nor queues any work.
            $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
            try{$owner=$identity.User.Value}finally{$identity.Dispose()}
            $unique=[guid]::NewGuid().ToString('N')
            $binding=@{owner=$owner;controller=($unique+$unique)}
            $fixtureSlot=@{Version='2026.12.24.99';SourceSha=('a'*40);Family='Home';Status='RetainedProofVerifiedHeld'}
            $pair=('b'*64)
            $signal=New-CafeGitHubHomeManualUpdateSignal $binding $pair $fixtureSlot
            if(-not $signal){throw 'Owner-only manual update fixture event unavailable.'}
            try{
                $name=Get-CafeGitHubHomeManualUpdateName $binding $pair $fixtureSlot
                if(New-CafeGitHubHomeManualUpdateSignal $binding $pair $fixtureSlot){throw 'Duplicate monitor accepted pre-existing event.'}
                if(Open-CafeGitHubHomeManualUpdateSignal $name 'S-1-5-21-1-2-3-1001'){throw 'Wrong owner could open manual update event.'}
                $different=Get-CafeGitHubHomeManualUpdateName $binding ('d'*64) $fixtureSlot
                if(Open-CafeGitHubHomeManualUpdateSignal $different $owner){throw 'Changed pairing could reach stale event.'}
                $manual=@{Next=14400000L;Pending=$null;Offered=''}
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 1 $signal) -cne 'Wait'){throw 'Unexpected early background check.'}
                # Run the actual Settings action in a held Home desktop runspace.
                $marker='# POWERSHELL_GUI'+[Environment]::NewLine
                $tokens=$null;$parseErrors=$null
                $ast=[Management.Automation.Language.Parser]::ParseInput($stock.Substring($stock.IndexOf($marker)+$marker.Length),[ref]$tokens,[ref]$parseErrors)
                if($parseErrors.Count){throw 'Actual launcher GUI failed parsing.'}
                $fn=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Request-CafeManagedUpdateNow'},$true))
                if($fn.Count -ne 1 -or -not $stock.Contains('$managedUpdateButton.Add_Click({Request-CafeManagedUpdateNow $form})')){throw 'Actual Settings callback changed.'}
                $callback=$fn[0].Extent.Text
                if(([regex]::Matches($callback,'\[Windows\.Forms\.MessageBox\]::Show')).Count -ne 4){throw 'Dialog call boundary changed.'}
                $callback=$callback.Replace('[Windows.Forms.MessageBox]','[CafeHomeManualFixtureDialog]')
                $fixtureHeader=@'
Add-Type -AssemblyName System.Windows.Forms
class CafeHomeManualFixtureDialog {
    static [string] $Answer='Yes'
    static [int] $Prompts=0
    static [string] Show([object]$form,[string]$msg,[string]$title,[string]$buttons,[string]$icon,[string]$default) {
        if($title -cne 'Update Managed Cafe' -or $default -cne 'Button2' -or $msg -notmatch 'verified Home update'){throw 'Wrong Home consent dialog.'}
        [CafeHomeManualFixtureDialog]::Prompts++
        return [CafeHomeManualFixtureDialog]::Answer
    }
    static [string] Show([string]$msg,[string]$title) {return 'OK'}
}
function Get-Process {param($Name,$ErrorAction) if($Name -cne 'cs2'){throw 'Unexpected process lookup.'};if($script:FixtureCS2){return $true}}
function Write-Log {param($message)}
$script:CafeLauncherTestMode=$false
$script:FaceitDeviceSettings=@{Environment='HomePC'}
$script:FixtureCS2=$false
'@
                $fixtureFooter=@'
$form=[pscustomobject]@{IsDisposed=$false;CloseCount=0}
$form|Add-Member ScriptMethod Close {$this.CloseCount++}
$b=[Windows.Forms.Button]::new()
try{
    $b.Add_SizeChanged({Request-CafeManagedUpdateNow $form})
    $b.Width=$b.Width+9
}finally{$b.Dispose()}
if($form.CloseCount -ne $script:FixtureExpectedClose -or [CafeHomeManualFixtureDialog]::Prompts -ne $script:FixtureExpectedPrompts){throw 'Actual Home Settings action did not respect gate/consent/close.'}
'@
                $fixtureCases=@(
                    @{Setup='$script:FixtureExpectedClose=1;$script:FixtureExpectedPrompts=1';Name=$name;Accepted=$true},
                    @{Setup='[CafeHomeManualFixtureDialog]::Answer="No";$script:FixtureExpectedClose=0;$script:FixtureExpectedPrompts=1';Name=$name;Accepted=$false},
                    @{Setup='$script:FixtureCS2=$true;$script:FixtureExpectedClose=0;$script:FixtureExpectedPrompts=0';Name=$name;Accepted=$false},
                    @{Setup='$script:FixtureExpectedClose=0;$script:FixtureExpectedPrompts=1';Name=$different;Accepted=$false},
                    @{Setup='function Request-CafeGitHubCoreUpdateNow {throw "Home must never dispatch Core"};$script:FixtureExpectedClose=0;$script:FixtureExpectedPrompts=0';Name=$name;Accepted=$false}
                )
                foreach($case in $fixtureCases){
                    $fixturePayload=@($fixtureHeader,$callback,$case.Setup,$fixtureFooter) -join [Environment]::NewLine
                    if((Invoke-CafeVerifiedDesktopRunspace $fixturePayload $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=$pair;Origin='inert'} -UpdateName $case.Name -UpdateOwner $owner) -cne 'Closed' -or
                       $signal.WaitOne(0) -ne $case.Accepted -or $signal.WaitOne(0)){
                        throw 'Actual Home Settings callback dispatched an unexpected or duplicate signal.'
                    }
                }
                $payloadSignal={
                    $ErrorActionPreference='Stop'
                    Add-Type -AssemblyName System.Windows.Forms
                    $b=New-Object Windows.Forms.Button
                    try {
                        $b.Add_SizeChanged({if(-not (Request-CafeGitHubHomeUpdateNow)){throw 'Manual update was not accepted.'}}.GetNewClosure())
                        $b.Width=43
                    }finally{$b.Dispose()}
                }
                if((Invoke-CafeVerifiedDesktopRunspace $payloadSignal.ToString() $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=$pair;Origin='inert'} -UpdateName $name -UpdateOwner $owner) -cne 'Closed'){throw 'Verified Settings callback did not dispatch signal.'}
                $manual.Pending=$true
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 2 $signal) -cne 'Wait'){throw 'An in-progress worker was interrupted.'}
                $manual.Pending=$null
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 3 $signal) -cne 'Manual' -or
                   (Get-CafeGitHubHomeUpdateCheckDisposition $manual 4 $signal) -cne 'Wait' -or
                   (Get-CafeGitHubHomeUpdateCheckDisposition $manual 14400000 $signal) -cne 'Scheduled'){throw 'Manual signal replayed or changed scheduled cadence.'}
                # Exact provider quota cannot turn repeated local checks into
                # another network request before the bounded reset window.
                $manual.QuotaUntil=300L;$manual.Next=200L
                $null=$signal.Set()
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 250 $signal) -cne 'Wait' -or
                   (Get-CafeGitHubHomeUpdateCheckDisposition $manual 301 $signal) -cne 'Scheduled'){
                    throw 'Known quota did not defer an already-due discovery.'
                }
                $manual.Next=14400000L
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 302 $signal) -cne 'Wait'){throw 'Quota-deferred signal replayed.'}
                # A request arriving before its next scheduled discovery must
                # survive the entire backoff as one coalesced request. This
                # real owner-protected event is consumed only at eligibility.
                $manual.QuotaUntil=600L
                $null=$signal.Set()
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 400 $signal) -cne 'Wait'){throw 'Quota allowed an early manual discovery.'}
                $null=$signal.Set()
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 599 $signal) -cne 'Wait' -or
                   (Get-CafeGitHubHomeUpdateCheckDisposition $manual 600 $signal) -cne 'Manual' -or
                   (Get-CafeGitHubHomeUpdateCheckDisposition $manual 601 $signal) -cne 'Wait'){throw 'Quota-deferred manual request was lost, accelerated or replayed.'}
                $null=$signal.Set()
                if((Get-CafeGitHubHomeUpdateCheckDisposition $manual 602 $signal) -cne 'Manual'){throw 'Manual discovery did not recover after quota expired.'}
                $headers=@{'X-RateLimit-Remaining'='0';'X-RateLimit-Reset'='2000'}
                $inner=[pscustomobject]@{Response=[pscustomobject]@{StatusCode=403;Headers=$headers};Message='fixture-private-info'}
                $failure=[pscustomobject]@{Exception=[pscustomobject]@{InnerException=$inner}}
                if((Get-CafeHomeUpdateFailureCode $failure) -cne 'GitHubApiRateLimited' -or
                   (Get-CafeHomeUpdateQuotaDelayMilliseconds $failure 1000) -ne 1005000L){
                    throw 'Exact wrapped GitHub primary quota or reset was not recognized.'
                }
                if((Get-CafeHomeUpdateQuotaDelayMilliseconds $failure 2100) -ne 60000L -or
                   (Get-CafeHomeUpdateQuotaDelayMilliseconds $failure -10000) -ne 3600000L){
                    throw 'Provider reset delay was not bounded.'
                }
                $headers['X-RateLimit-Reset']='999999999999'
                if((Get-CafeHomeUpdateQuotaDelayMilliseconds $failure 1000) -ne 3600000L){throw 'Large numeric provider reset overran bounded delay.'}
                $headers['X-RateLimit-Reset']='2000'
                $headers['X-RateLimit-Remaining']='1'
                if((Get-CafeHomeUpdateFailureCode $failure) -cne 'GitHubApiForbidden'){throw 'Unrelated 403 was mislabeled quota.'}
                $inner.Response.StatusCode=429
                $headers.Remove('X-RateLimit-Reset')
                $headers['Retry-After']='120'
                if((Get-CafeHomeUpdateFailureCode $failure) -cne 'GitHubApiRateLimited' -or
                   (Get-CafeHomeUpdateQuotaDelayMilliseconds $failure 1000) -ne 125000L){throw 'Numeric server retry delay was not respected.'}
                $headers.Remove('Retry-After')
                if((Get-CafeHomeUpdateQuotaDelayMilliseconds $failure 1000) -ne 900000L){throw 'Missing provider reset did not use bounded fallback.'}

            }finally{$signal.Dispose()}
            $noListener='if(Request-CafeGitHubHomeUpdateNow){throw "A stopped monitor accepted an update request."}'
            if((Invoke-CafeVerifiedDesktopRunspace $noListener $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=$pair;Origin='inert'} -UpdateName $name -UpdateOwner $owner) -cne 'Closed'){throw 'Missing monitor produced an unsafe request.'}
            $trace=New-CafeHomeDesktopStartupTiming 25 '10,20,30'
            Add-CafeHomeDesktopStartupStage $trace OwnerAndContext
            Add-CafeHomeDesktopStartupStage $trace RuntimeProof
            $trace.Values['NeverLogThisSecret']='https://private.example.invalid/token'
            $trace.Values['Pairing']=-1
            $line=Format-CafeHomeDesktopStartupTiming $trace PayloadDispatch
            if($line -notmatch 'NativePreflight=10ms NativeResources=20ms NativeStage=30ms ControllerBootstrap=25ms' -or
               $line -notmatch 'OwnerAndContext=[0-9]+ms' -or $line -match 'NeverLog|private|Pairing='){
                throw 'Desktop timing exposed non-stage data or omitted safe stages.'
            }
            $trace=New-CafeHomeDesktopStartupTiming 2 '123,456,99999'
            if((Format-CafeHomeDesktopStartupTiming $trace Aborted) -match 'NativePreflight'){
                throw 'Unbounded native telemetry was admitted.'
            }
            $syntaxMarker=Join-Path $folder 'desktop-parse-must-not-run.txt'
            $bad="[IO.File]::WriteAllText('"+$syntaxMarker.Replace("'","''")+"','wrong'); ("
            $rejected=$false
            try{$null=Invoke-CafeVerifiedDesktopRunspace $bad $heldLauncher $fakeLauncher $heldDesktop $fakeLease @{PairTag=('c'*64);Origin='inert'}}
            catch{$rejected=$true}
            if(-not $rejected -or [IO.File]::Exists($syntaxMarker)){throw 'Malformed exact payload was executed or silently accepted.'}
        }finally{
            if($heldLauncher){$heldLauncher.Dispose()}
            if($heldDesktop){$heldDesktop.Dispose()}
            [IO.File]::Delete($fakeLauncher)
            [IO.File]::Delete($fakeLease)
        }
        # The fixed startup route is not permitted to invoke the old agent
        # on a rejected receipt, nor keep runtime leases after clean quit.
        $script:FixtureBootStatus='RecoveryRequired'
        $script:FixtureTrayCalls=0
        $script:FixtureTrayStatus='VerifiedTrayClosed'
        $released=@{Count=0}
        $script:FixtureBoot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';Fixture=$released}
        $script:FixtureBoot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {$this.Fixture.Count++}

        # Protected durable preference + single-use manual grant native file
        # fixture, never Task Scheduler. Starter conflict leaves no change.
        $preferenceOwner=$policy.Owner;$preferencePair='a'*64;$preferenceController='b'*64;$clock=[DateTime]::UtcNow.Ticks
        try{
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Read $clock) -cne 'Enabled'){throw 'Default startup should remain enabled.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Disable $clock $true) -cne 'StarterSeparate'){throw 'Starter conflict did not refuse Off.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Disable $clock) -cne 'Disabled'){throw 'Protected Off failed.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Consume $clock) -cne 'StartupDisabled'){throw 'Disabled normal scheduler boot accepted.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Grant $clock) -cne 'ManualStartGranted'){throw 'Manual grant failed.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Grant $clock) -cne 'ManualStartPending'){throw 'Duplicate grant accepted.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair ('c'*64) Consume $clock) -cne 'StartupDisabled'){throw 'Wrong controller consumed grant.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Consume ($clock+1)) -cne 'ManualStartAuthorized'){throw 'Single exact manual boot rejected.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Consume ($clock+2)) -cne 'StartupDisabled'){throw 'Consumed grant replayed.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Grant ($clock+3)) -cne 'ManualStartGranted'){throw 'Second explicit grant failed.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner $preferencePair $preferenceController Consume ($clock+[TimeSpan]::FromSeconds(46).Ticks)) -cne 'StartupDisabled'){throw 'Expired grant accepted.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner ('d'*64) $preferenceController Read $clock) -cne 'StartupChoicePairChanged'){throw 'Changed pair reused permission.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner ('d'*64) $preferenceController Enable $clock) -cne 'Enabled'){throw 'Explicit new-pair enable failed.'}
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner ('d'*64) $preferenceController Consume $clock) -cne 'Enabled'){throw 'Enable did not restore normal boot.'}
            $choice=Join-Path $context.Root 'github-home-startup-preference.v1'
            $bad=[IO.File]::ReadAllBytes($choice); $bad[[int]($bad.Length/2)]=$bad[[int]($bad.Length/2)] -bxor 1; [IO.File]::WriteAllBytes($choice,$bad)
            if((Invoke-CafeHomeStartupPreferenceTransition $context.Root $preferenceOwner ('d'*64) $preferenceController Consume $clock) -cne 'StartupChoiceNotVerified'){throw 'Corrupt preference authorized boot.'}
        }finally{
            foreach($leaf in @('github-home-startup-preference.v1','github-home-startup-preference.lock')){[IO.File]::Delete((Join-Path $context.Root $leaf))}
        }
        $script:FixtureStartupChoice='Enabled'
        function script:Get-CafeHomeStartupPreferenceFromBoot($Boot,$Operation){return $script:FixtureStartupChoice}
        function script:Open-CafeCommittedGitHubHomeAtSignIn {
            param($PairedUserSid,$AuthenticatedControllerSha256)
            if($script:FixtureBootStatus -ceq 'BootRuntimeVerifiedHeld'){return $script:FixtureBoot}
            return $script:FixtureBootStatus
        }
        function script:Invoke-CafeGitHubHomeTrayFromVerifiedBoot($boot) {
            if($boot -ne $script:FixtureBoot -or $boot.Fixture.Count -ne ($script:FixtureTrayCalls)){throw 'Wrong boot lease.'}
            $script:FixtureTrayCalls++
            if($script:FixtureTrayStatus -ceq 'throw'){throw 'Fixture tray error'}
            return $script:FixtureTrayStatus
        }
        $startup=@{PairedUserSid=$policy.Owner;AuthenticatedControllerSha256=$policy.Controller}
        if((Invoke-CafeCommittedGitHubHomeAtSignIn @startup) -cne 'RecoveryRequired' -or $script:FixtureTrayCalls -ne 0){throw 'Unverified boot reached the tray.'}
        $script:FixtureBootStatus='BootRuntimeVerifiedHeld'
        $script:FixtureStartupChoice='StartupDisabled'
        if((Invoke-CafeCommittedGitHubHomeAtSignIn @startup) -cne 'StartupDisabled' -or $script:FixtureTrayCalls -ne 0 -or $released.Count -ne 1){throw 'Disabled verified boot dispatched tray.'}
        $released.Clear()
        $script:FixtureStartupChoice='Enabled'
        if((Invoke-CafeCommittedGitHubHomeAtSignIn @startup) -cne 'VerifiedTrayClosed' -or $released.Count -ne 1){throw 'Verified boot was not held through tray exit.'}
        $script:FixtureTrayStatus='throw'
        if((Invoke-CafeCommittedGitHubHomeAtSignIn @startup) -cne 'TrayFailed' -or $released.Count -ne 2){throw 'Failed tray launch forgot to release the verified slot.'}

        $bytes=[IO.File]::ReadAllBytes($file)
        $bytes[$bytes.Length-1]=$bytes[$bytes.Length-1] -bxor 1
        [IO.File]::WriteAllBytes($file,$bytes)
        $caught=$false
        try{$null=Read-CafeHomeSignInJournal $context $policy}catch{$caught=$true}
        if(-not $caught){throw 'Altered recovery record was accepted.'}
    } $tmp $file
    $priorMode=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if((Request-CafeCommittedGitHubHomeLocalStart -PairedUserSid $owner -AuthenticatedControllerSha256 ('0'*64) -ExplicitConsent -Confirm:$false) -cne 'ManagedStartNotAuthorized'){throw 'Control Center startup fixture reached native route.'}
        if((Request-CafeCommittedGitHubHomeLocalQuit -PairedUserSid $owner -AuthenticatedControllerSha256 ('0'*64) -ExplicitConsent -Confirm:$false) -cne 'LocalQuitNotAuthorized'){throw 'Control Center quit fixture reached native route.'}
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$priorMode}
    'PASS: protected Windows sign-in recovery record and exact-route conflict detection; no task changed.'
}finally{
    [IO.File]::Delete($file)
    [IO.Directory]::Delete($tmp,$false)
}
