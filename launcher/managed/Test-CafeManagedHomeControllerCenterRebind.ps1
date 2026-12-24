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
        $dir=Join-Path $area 'candidate';$null=[IO.Directory]::CreateDirectory($dir)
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
            [IO.File]::WriteAllText($targets[5],'invalid consent fixture')
            if(New-CafeCenterV3Plan $r $h $c $owner $pair 'fixture route' $previous $four $cv $cc {$true}){throw 'Missing/corrupt owner consent accepted.'}
        }finally{$candidateLease.Dispose();$companionLease.Dispose();$candidateProof.Dispose();$companionProof.Dispose()}
    } $root $handoff $lock $owner $pair
    'PASS: six exact fixed file targets under actual dual locks, interrupted stage and exact rollback, changed pair/unknown consent refusal, fresh health-only archive. Exact inert held candidate resource/companion contract and derived same-capability DPAPI binding/consent proven; corrupt consent rejected. Independent proof boundary mocked; no real controller/task.'
}finally{
    if($lock){$lock.Dispose()};if($handoff){$handoff.Dispose()}
    $full=[IO.Path]::GetFullPath($area);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeCenterV3Fixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}