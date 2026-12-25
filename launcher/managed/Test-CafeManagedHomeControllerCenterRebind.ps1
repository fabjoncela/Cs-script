#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$area=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterV3Fixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $area 'Managed';$center=Join-Path $area 'ControlCenter';$remote=Join-Path $area 'HomeRemote'
foreach($d in @((Join-Path $root 'entry'),$center,$remote)){$null=[IO.Directory]::CreateDirectory($d)}
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$pairPath=Join-Path $remote 'Device.json';[IO.File]::WriteAllText($pairPath,'opaque fixture pair')
$pair=(Get-FileHash -LiteralPath $pairPath).Hash.ToLowerInvariant()
$handoff=$null;$lock=$null
try{
    $handoff=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $lock=[IO.FileStream]::new((Join-Path $center 'install.lock'),'CreateNew','ReadWrite','None')
    $m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
    & $m {
        param($r,$h,$c,$owner,$pair)
        $targets=Get-CafeCenterRebindV3Targets $r
        $initialCenter=Join-Path ([IO.Path]::GetDirectoryName($r)) 'ControlCenter\CafeControlCenter.ps1'
        [IO.File]::WriteAllText($initialCenter,'inert fixture companion')
        $plan=@{Status='ExactSameCapabilityRebindPlan';Owner=$owner;Pair=$pair;Route='fixture route';Before=@();Replacement=@();CompanionDigest=(Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $initialCenter 128KB));
            Capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'}
        for($i=0;$i -lt 6;$i++){
            $old=[byte[]](($i+1)..($i+128))
            [IO.File]::WriteAllBytes($targets[$i],$old)
            $plan.Before+=Get-CafeCenterV3Digest $old
            $plan.Replacement+=,([byte[]](($i+40)..($i+167)))
        }
        if((Stage-CafeCenterRebindV3 $r $h $c $plan {$false}) -cne 'V3Deferred'){throw 'Closed gate accepted'}
        $calls=@{Count=0}
        $gate={$calls.Count++;return ($calls.Count -le 4)}.GetNewClosure()
        $staged=Stage-CafeCenterRebindV3 $r $h $c $plan $gate
        if($staged -cne 'V3RecoveryRequired'){throw ('Expected interrupted stage: '+$staged)}
        $journal=Join-Path $r 'github-home-controller-rebind.v3'
        $review=Read-CafeCenterV3Record $r $journal
        if((Get-CafeCenterV3Position $r $review) -cne 'MixedKnown'){throw 'Partial exact stage not distinguishable.'}
        if((Restore-CafeCenterRebindV3 $r $h $c $owner ('0'*64) $plan.Route $plan.Before[0] {$true}) -cne 'V3RecoveryRequired'){throw 'Changed pair restored.'}
        if((Restore-CafeCenterRebindV3 $r $h $c $owner $pair $plan.Route $plan.Before[0] {$true}) -cne 'V3PreviousControllerRestored'){throw 'Exact partial stage did not restore.'}
        for($i=0;$i -lt 6;$i++){if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[$i] 8MB)) -cne $plan.Before[$i]){throw 'Old file not restored.'}}
        # Exact fully staged six files can be confirmed only on fresh-health
        # gate. No generic command or Windows task is called.
        $staged=Stage-CafeCenterRebindV3 $r $h $c $plan {$true}
        if($staged -cne 'V3ControllerStagedForHealthCheck'){throw ('Full candidate stage failed: '+$staged)}
        $candidate=Get-CafeCenterV3Digest $plan.Replacement[0]
        if((Confirm-CafeCenterRebindV3 $r $h $c $owner $pair $plan.Route $candidate {$false}) -cne 'V3RecoveryRequired'){throw 'Unconfirmed candidate promoted.'}
        [IO.File]::WriteAllText($targets[5],'tampered fixture consent')
        if((Confirm-CafeCenterRebindV3 $r $h $c $owner $pair $plan.Route $candidate {$true}) -cne 'V3RecoveryRequired'){throw 'Changed Center consent confirmed.'}
        if((Restore-CafeCenterRebindV3 $r $h $c $owner $pair $plan.Route $plan.Before[0] {$true}) -cne 'V3RecoveryRequired'){throw 'Unknown consent bytes overwritten.'}
        [IO.File]::WriteAllBytes($targets[5],$plan.Replacement[5])
        if((Confirm-CafeCenterRebindV3 $r $h $c $owner $pair $plan.Route $candidate {$true}) -cne 'V3ControllerConfirmed'){throw 'Exact full candidate not confirmed.'}
        if([IO.File]::Exists($journal) -or -not [IO.File]::Exists((Join-Path $r ('github-home-controller-rebind-history-'+$candidate+'.v3')))){throw 'Review archive not committed.'}
        # Ensure both future source consumers share byte-identical closed inventory logic.
        $begin='# BEGIN SHARED CONTROLLER INVENTORY CONTRACT';$end='# END SHARED CONTROLLER INVENTORY CONTRACT'
        $parts=@(foreach($src in @((Join-Path $PSScriptRoot 'CafeManagedHomeControllerCenterRebind.psm1'),(Join-Path $PSScriptRoot '../control-center/CafeCenterResourceContractFutureReview.ps1'))){
            $raw=[IO.File]::ReadAllText($src);$i=$raw.IndexOf($begin);$j=$raw.IndexOf($end,$i)+$end.Length
            if($i -lt 0 -or $j -le $i){throw 'Expected exact shared contract missing'}
            $raw.Substring($i,$j-$i).Replace("`r`n","`n")
        })
        if($parts.Count -ne 2 -or $parts[0] -cne $parts[1]){throw 'Reviewed controller/companion contracts diverge.'}
        # Actual held inert native resource and DPAPI consent fixture.
        $area=[IO.Path]::GetDirectoryName($r)
        $dir=Join-Path $r 'controller-maintenance-review\2026.12.24.99';$null=[IO.Directory]::CreateDirectory($dir)
        $source=Join-Path $dir 'Fixture.cs'
        $module=Join-Path $dir 'CafeManagedGitHubHomeSignIn.psm1'
        $markerFile=Join-Path $dir 'marker.txt'
        [IO.File]::WriteAllText($source,'public static class Fixture { public static void Main(){throw new System.Exception("Never execute fixture");} }')
        [IO.File]::WriteAllText($markerFile,'CafeHomeControllerMaintenanceV2')
        $functions=@('Open-CafeCommittedGitHubHomeAtSignIn','Invoke-CafeCommittedGitHubHomeDesktop','Request-CafeCommittedGitHubHomeLocalStart',
            'Request-CafeCommittedGitHubHomeLocalQuit','Set-CafeLocalControllerMaintenanceConsent','Set-CafeCommittedGitHubHomeStartupPreference','Read-CafeVerifiedGitHubHomeTray')
        $body=($functions|ForEach-Object {"function $_ {}"}) -join [Environment]::NewLine
        $body += [Environment]::NewLine + 'function Request-CafeCommittedGitHubHomeLocalControl {param([ValidateSet(''Pause'',''Resume'',''CheckUpdate'')][string]$Action)}'
        [IO.File]::WriteAllText($module,$body)
        $exe=Join-Path $dir 'CafeManagedUpdateHost.exe'
        $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
        $dummy=Join-Path $dir 'dummy.txt';[IO.File]::WriteAllText($dummy,'inert resource fixture')
        $resourceArgs=@(foreach($name in @(Get-CafeCenterReviewedControllerResources 'Auto49')){
            $file=if($name -ceq 'CafeHomeController.CafeManagedGitHubHomeSignIn.psm1'){$module}elseif($name -ceq 'CafeHomeController.Maintenance.v2'){$markerFile}else{$dummy}
            '/resource:'+ $file+','+$name
        })
        $null=& $csc /nologo /target:exe ("/out:"+$exe) @resourceArgs $source
        if($LASTEXITCODE){throw 'Inert fixture controller build failed.'}
        # Keep the existing legacy base unchanged; future independent input
        # is a distinct digest slot with a matching held proof.
        $future=[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot '../control-center/CafeCenterResourceContractFutureReview.ps1'))
        $companionDigest=Get-CafeCenterV3Digest $future
        $slot=Join-Path $area ('ControlCenter\Slots\'+$companionDigest)
        $null=[IO.Directory]::CreateDirectory($slot)
        $companion=Join-Path $slot 'CafeControlCenter.ps1'
        [IO.File]::WriteAllBytes($companion,$future)
        $companionProofPath=Join-Path $slot 'control-center-proof.jsonl'
        $candidateProofPath=Join-Path $dir 'controller-proof.jsonl'
        [IO.File]::WriteAllText($companionProofPath,'inert independently held companion proof fixture')
        [IO.File]::WriteAllText($candidateProofPath,'inert independently held controller proof fixture')
        $previous=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[0] 8MB)
        $bindingEntropy=$script:Utf8.GetBytes('CafeControlCenterHomeBinding-v1|'+$area.ToUpperInvariant())
        $consentEntropy=$script:Utf8.GetBytes('CafeControlCenterAutoRebindConsent-v1|'+$area.ToUpperInvariant())
        $caps=$plan.Capabilities
        $binding=[ordered]@{schema=5;owner=$owner;scope='verified-local-home-controls';controller=$previous;pair=$pair;capabilities=$caps}
        $bindingBytes=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $binding -Compress)),$bindingEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $consent=[ordered]@{schema=1;owner=$owner;pair=$pair;controller=$previous;binding=(Get-CafeCenterV3Digest $bindingBytes);
            scope='same-capability-verified-controller-rebind';capabilities=$caps}
        $consentBytes=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $consent -Compress)),$consentEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes($targets[4],$bindingBytes);[IO.File]::WriteAllBytes($targets[5],$consentBytes)
        $candidateLease=[IO.FileStream]::new($exe,'Open','Read','Read')
        $companionLease=[IO.FileStream]::new($companion,'Open','Read','Read')
        $companionProof=[IO.FileStream]::new($companionProofPath,'Open','Read','Read')
        $candidateProof=[IO.FileStream]::new($candidateProofPath,'Open','Read','Read')
        try{
            $nextImage=Read-CafeCenterV3Bytes $exe 8MB
            $nextHash=Get-CafeCenterV3Digest $nextImage
            $four=@{Before=@();Replacement=@()}
            for($i=0;$i -lt 4;$i++){
                $four.Before+=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[$i] 8MB)
                if($i -eq 0){$four.Replacement+=,([byte[]]$nextImage)}else{$four.Replacement+=,([byte[]](($i+90)..($i+217)))}
            }
            $cv=@{Status='ControllerMaintenanceInputsVerifiedHeld';Version='2026.12.24.99';SourceSha='a'*40;ControllerSha=$nextHash;
                ControllerProofSha256=(Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $candidateProofPath 4MB));Directory=$dir;Handles=@($candidateLease,$candidateProof)}
            $cc=@{Status='IndependentCompanionProofVerifiedHeld';Version='2026.12.24.98';SourceSha='b'*40;Lease=$companionLease;ProofLease=$companionProof;
                Digest=$companionDigest;ProofSha256=(Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $companionProofPath 4MB))}
            $approval=@{Status='IndependentControllerCompanionCompatibilityVerifiedHeld';Schema=2;owner=$owner;pair=$pair;previousController=$previous;
                binding=(Get-CafeCenterV3Digest $bindingBytes);capabilities=$caps;
                controllerIdentity=@{version=$cv.Version;source=$cv.SourceSha;sha256=$cv.ControllerSha;proofSha256=$cv.ControllerProofSha256;
                    inventoryProfile='Auto49';inventorySha256=(Get-CafeCenterReviewedInventoryDigest 'Auto49')};
                selectedCompanion=@{family='ControlCenter';version=$cc.Version;source=$cc.SourceSha;sha256=$cc.Digest;proofSha256=$cc.ProofSha256}}
            # No proof producer/approval exists in this isolated inert fixture.
            # Exercise explicit fail-closed comparison; no operational marker.
            $cc.Compatibility=$approval
            $approval.controllerIdentity.inventoryProfile='Legacy41'
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Wrong profile accepted by count.'}
            $approval.controllerIdentity.inventoryProfile='Auto49'
            $approval.controllerIdentity.inventorySha256='d'*64
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Wrong inventory digest accepted.'}
            $approval.controllerIdentity.inventorySha256=Get-CafeCenterReviewedInventoryDigest 'Auto49'
            $approval.selectedCompanion.proofSha256='f'*64
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Wrong companion proof accepted.'}
            $approval.selectedCompanion.proofSha256=$cc.ProofSha256
            $savedProof=$cc.ProofSha256
            $cc.ProofSha256='f'*64;$approval.selectedCompanion.proofSha256=$cc.ProofSha256
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Matching fake proof metadata accepted despite held bytes.'}
            $cc.ProofSha256=$savedProof;$approval.selectedCompanion.proofSha256=$savedProof
            $approval.controllerIdentity.source='f'*40
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Changed controller source accepted.'}
            $approval.controllerIdentity.source=$cv.SourceSha
            $approval.owner='S-1-5-21-1-2-3-4'
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Changed owner accepted.'}
            $approval.owner=$owner
            $approval.binding='f'*64
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Changed binding accepted.'}
            $approval.binding=Get-CafeCenterV3Digest $bindingBytes
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$false}){throw 'Changed gate accepted plan.'}
            $next=New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}
            if(-not $next -or $next.Status -cne 'ExactSameCapabilityRebindPlan' -or @($next.Replacement).Count -ne 6){throw 'Expected exact compatible same-capability plan unavailable.'}
            if((Stage-CafeCenterRebindV3 $r $h $c $next {$true}) -cne 'V3CompatibilityPersistenceRequired'){throw 'Review-only plan accepted for actual staging.'}
            if(-not(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true})){throw 'Exact same held controller was not reusable in the review process.'}
            $newBinding=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($next.Replacement[4],$bindingEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
            $newConsent=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($next.Replacement[5],$consentEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
            if($newBinding.controller -cne $nextHash -or $newBinding.owner -cne $owner -or $newBinding.pair -cne $pair -or $newBinding.capabilities -cne $caps -or
               $newConsent.binding -cne (Get-CafeCenterV3Digest $next.Replacement[4]) -or $newConsent.capabilities -cne $caps){throw 'New binding changed approved scope.'}
            # V4's independent selected companion and one-use compatibility
            # approval are distinct protected targets (not live enrollment).
            $v4Targets=Get-CafeCenterV4Targets $r
            $legacy=Join-Path $area 'ControlCenter\CafeControlCenter.ps1'
            $legacyDigest=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $legacy 128KB)
            $selection=[ordered]@{schema=1;scope='CafeControlCenterIndependentSelection';owner=$owner;mode='Home';verifier='e'*64;root='d'*64;
                active=[ordered]@{family='ControlCenter';version=$cc.Version;source=$cc.SourceSha;companion=$cc.Digest;proof=$cc.ProofSha256};
                previous=$null;previousShortcut='';high=$cc.Version;binding=(Get-CafeCenterV3Digest $bindingBytes);shortcut='a'*64;pending=$null}
            # Actual file leases and DPAPI record, inert proof payloads and
            # fixture-only shortcut path seam. No actual Programs shortcut.
            if(-not(Test-CafeCenterV4Selection $r $selection $approval $owner $selection.binding)){throw 'Existing distinct selection rejected.'}
            $shortcutFixture=Join-Path $area 'fixture-Cafe Control Center.lnk'
            [IO.File]::WriteAllText($shortcutFixture,'inert exact same shortcut')
            function script:Get-CafeCenterV4ShortcutPath([string]$Root){return (Join-Path ([IO.Path]::GetDirectoryName($Root)) 'fixture-Cafe Control Center.lnk')}
            $priorVersion='2026.12.24.19';$priorDir=Join-Path $slot ('HomeBaseline\'+$priorVersion)
            $null=[IO.Directory]::CreateDirectory($priorDir)
            $priorProof=Join-Path $priorDir 'control-center-proof.jsonl'
            [IO.File]::WriteAllText($priorProof,'inert retained Home-family proof fixture')
            $selection.shortcut=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $shortcutFixture 128KB)
            $selection.previousShortcut=$selection.shortcut
            $selection.previous=[ordered]@{family='Home';version=$priorVersion;source='f'*40;companion=$cc.Digest;proof=(Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $priorProof 4MB))}
            if(-not(Test-CafeCenterV4Selection $r $selection $approval $owner $selection.binding)){throw 'Same-byte Home provenance adoption rejected.'}
            foreach($case in @('family','version','source','companion','proof')){
                $saved=$selection.previous[$case]
                $selection.previous[$case]=switch($case){'family'{'ControlCenter'};'version'{$selection.active.version};'source'{$selection.active.source};'companion'{'e'*64};'proof'{$selection.active.proof}}
                if(Test-CafeCenterV4Selection $r $selection $approval $owner $selection.binding){throw ('Same shortcut accepted invalid prior '+$case)}
                $selection.previous[$case]=$saved
            }
            if(Test-CafeCenterV4Selection $r $selection $approval 'S-1-5-21-1-2-3-4' $selection.binding){throw 'Wrong owner accepted same-byte shortcut.'}
            $priorBytes=Read-CafeCenterV3Bytes $priorProof 4MB
            [IO.File]::WriteAllText($priorProof,'changed retained proof')
            if(Test-CafeCenterV4Selection $r $selection $approval $owner $selection.binding){throw 'Changed prior proof accepted.'}
            [IO.File]::WriteAllBytes($priorProof,$priorBytes)
            $shortcutBytes=Read-CafeCenterV3Bytes $shortcutFixture 128KB
            [IO.File]::WriteAllText($shortcutFixture,'changed actual shortcut')
            if(Test-CafeCenterV4Selection $r $selection $approval $owner $selection.binding){throw 'Changed actual shortcut accepted.'}
            [IO.File]::WriteAllBytes($shortcutFixture,$shortcutBytes)
            if(-not(Test-CafeCenterV4Selection $r $selection $approval $owner $selection.binding)){throw 'Exact restored same-byte evidence refused.'}
            $selectedBytes=Protect-CafeCenterV4 $r $owner Selection $selection
            [IO.File]::WriteAllBytes($v4Targets[6],$selectedBytes)
            $approval.selectionSha256=Get-CafeCenterV3Digest $selectedBytes;$approval.legacyCanonicalSha256=$legacyDigest;$approval.routeSha256=Get-CafeCenterV3Digest ($script:Utf8.GetBytes('fixture route'))
            $approvalBytes=Protect-CafeCenterV4 $r $owner Approval $approval
            [IO.File]::WriteAllBytes($v4Targets[7],$approvalBytes)
            $cc.CompatibilityReceiptSha256=Get-CafeCenterV3Digest $approvalBytes;$cc.SelectionReceiptSha256=$approval.selectionSha256
            $v4=New-CafeCenterV4Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}
            if(-not $v4 -or @($v4.Replacement).Count -ne 8){throw 'Expected strict atomic review plan with eight fixed targets.'}
            if(New-CafeCenterV4Plan $r $h $c $owner $pair 'changed fixture route' $previous $four $cv $cc {$true}){throw 'Exact owner approval reused with changed route.'}
            $enrollmentMarker=Join-Path (Join-Path $area 'ControlCenter') 'independent-enrollment.pending.v1'
            [IO.File]::WriteAllText($enrollmentMarker,'inert enrollment marker')
            if(New-CafeCenterV4Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Concurrent independent enrollment accepted plan.'}
            if((Stage-CafeCenterV4Review $r $h $c $v4 {$true}) -cne 'V4Deferred'){throw 'Concurrent independent enrollment accepted stage.'}
            [IO.File]::Delete($enrollmentMarker)
            $v4Archive=Join-Path $r ('github-home-controller-restored-'+$nextHash+'.v4')
            # Every known interruption point, including before first and
            # after last write, restores exact prior eight records. Move
            # only synthetic archive between fresh fixture attempts.
            for($boundary=0;$boundary -le 8;$boundary++){
                $counter=@{Calls=0;Stop=$boundary+2}
                $gate={ $counter.Calls++;return [bool]($counter.Calls -lt $counter.Stop) }.GetNewClosure()
                if((Stage-CafeCenterV4Review $r $h $c $v4 $gate) -cne 'V4RecoveryRequired'){throw ('Unexpected strict interruption: '+$boundary)}
                if((Restore-CafeCenterV4Review $r $h $c $owner $pair 'fixture route' $previous {$true}) -cne 'V4PreviousControllerRestoredReviewOnly'){throw ('Strict restore failed: '+$boundary)}
                for($j=0;$j -lt 8;$j++){if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $v4Targets[$j] 8MB)) -cne $v4.Before[$j]){throw 'Strict restore changed exact old bytes.'}}
                [IO.File]::Move($v4Archive,(Join-Path $r ('fixture-v4-restored-'+$boundary+'.v4')))
            }
            if((Stage-CafeCenterV4Review $r $h $c $v4 {$true}) -cne 'V4StagedAwaitingVerifiedTrial'){throw 'Strict full staging failed.'}
            [IO.File]::WriteAllText($enrollmentMarker,'inert concurrent enrollment')
            if((Restore-CafeCenterV4Review $r $h $c $owner $pair 'fixture route' $previous {$true}) -cne 'V4RecoveryRequired'){throw 'Foreign pending enrollment modified by restore.'}
            if(Test-CafeCenterV4BootReview $r $h $c $owner $pair 'fixture route' $nextHash {$true}){throw 'Concurrent independent enrollment allowed trial.'}
            [IO.File]::Delete($enrollmentMarker)
            if(-not(Test-CafeCenterV4BootReview $r $h $c $owner $pair 'fixture route' $nextHash {$true})){throw 'Strict candidate boot review failed.'}
            $newSelection=Read-CafeCenterV4 $r $owner Selection (Read-CafeCenterV3Bytes $v4Targets[6] 64KB)
            $consumed=Read-CafeCenterV4 $r $owner Approval (Read-CafeCenterV3Bytes $v4Targets[7] 64KB)
            if($newSelection.active.companion -cne $cc.Digest -or $newSelection.binding -cne (Get-CafeCenterV3Digest $v4.Replacement[4]) -or
               $consumed.Status -cne 'ConsumedControllerCompanionCompatibility' -or $consumed.resultSelection -cne (Get-CafeCenterV3Digest $v4.Replacement[6])){throw 'Strict state was silently repinned or not consumed.'}
            if((Confirm-CafeCenterV4Review $r $h $c $owner $pair 'fixture route' $nextHash {$false}) -cne 'V4RecoveryRequired'){throw 'Unconfirmed strict health committed.'}
            # Existing fixture holds proof handles. Change a metadata field
            # represented by actual slot bytes only after closing that lease.
            $proofBackup=Read-CafeCenterV3Bytes $companionProofPath 4MB
            $companionProof.Dispose()
            [IO.File]::WriteAllText($companionProofPath,'changed candidate-only proof fixture')
            if(Test-CafeCenterV4BootReview $r $h $c $owner $pair 'fixture route' $nextHash {$true}){throw 'Changed slot proof accepted at boot.'}
            if((Restore-CafeCenterV4Review $r $h $c $owner $pair 'fixture route' $previous {$true}) -cne 'V4PreviousControllerRestoredReviewOnly'){throw 'Old eight-target recovery blocked solely by changed candidate proof.'}
            [IO.File]::WriteAllBytes($companionProofPath,$proofBackup)
            [IO.File]::Move($v4Archive,(Join-Path $r 'fixture-v4-restored-proof.v4'))
            if((Stage-CafeCenterV4Review $r $h $c $v4 {$true}) -cne 'V4StagedAwaitingVerifiedTrial' -or
               (Confirm-CafeCenterV4Review $r $h $c $owner $pair 'fixture route' $nextHash {$true}) -cne 'V4ControllerConfirmedReviewOnly'){throw 'Strict mock fresh health archive failed.'}
            # Recreate only the exact synthetic interrupted-archive marker,
            # not a native launch. Stale/absent health cannot finalize it.
            $confirmedPath=Join-Path $r ('github-home-controller-rebind-history-'+$nextHash+'.v4')
            $confirmed=Read-CafeCenterV4Journal $r $owner $confirmedPath
            $pending=Join-Path $r 'github-home-handoff.pending'
            Write-CafeCenterV3File $pending ($script:Utf8.GetBytes('controller-rebind-v4:'+$confirmed.id))
            if((Complete-CafeCenterV4InterruptedArchive $r $h $c $owner $pair 'fixture route' $nextHash $nextHash {$false}) -cne 'V4RecoveryRequired' -or -not [IO.File]::Exists($pending)){throw 'Strict archive finalized without fresh witness.'}
            if((Complete-CafeCenterV4InterruptedArchive $r $h $c $owner $pair 'fixture route' $nextHash $nextHash {$true}) -cne 'V4ExactArchiveFinalizedReviewOnly' -or [IO.File]::Exists($pending)){throw 'Strict interrupted archive did not recover from exact fresh evidence.'}
            if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $legacy 128KB)) -cne $legacyDigest){throw 'Legacy canonical companion changed.'}
            # The original synthetic V3 binding is now stale after the
            # strict fixture. Unknown/invalid consent must still refuse.
            [IO.File]::WriteAllText($targets[5],'invalid consent fixture')
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Missing/corrupt owner consent accepted.'}
        }finally{$candidateLease.Dispose();$companionLease.Dispose();$candidateProof.Dispose();$companionProof.Dispose()}
    } $root $handoff $lock $owner $pair
    'PASS: six exact fixed file targets under actual dual locks, interrupted stage and exact rollback, changed pair/unknown consent refusal, fresh health-only archive. Exact inert held candidate resource/companion contract and derived same-capability DPAPI binding/consent proven; corrupt consent rejected. V4 strict eight fixed targets, every interrupted boundary, exact protected selection and consumed approval, changed slot proof and old restore, fresh health archive and interrupted marker recovery. Independent proof/health boundary mocked; no real controller/task.'
}finally{
    if($lock){$lock.Dispose()};if($handoff){$handoff.Dispose()}
    $full=[IO.Path]::GetFullPath($area);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeCenterV3Fixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}