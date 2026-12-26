#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$area=Join-Path ([IO.Path]::GetTempPath()) ('CafeHelperProvisionFixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $area 'Managed'
$entryDir=Join-Path $root 'entry'
$null=[IO.Directory]::CreateDirectory($entryDir)
$entry=Join-Path $entryDir 'CafeManagedUpdateHost.exe'
$lock=$null;$image=$null;$helper=$null
try{
    [IO.File]::WriteAllBytes($entry,[byte[]](1..128))
    $lock=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $image=[IO.FileStream]::new($entry,'Open','Read','Read')
    $digest=(Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant()
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $pair='a'*64
    $builder=Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/native/Build-CafeHomeControllerMaintenanceHelper.ps1'
    $build=& $builder -OutputDirectory (Join-Path $area 'review') -ReviewCandidate
    $helper=[IO.FileStream]::new($build.Executable,'Open','Read','Read')
    $bytes=[IO.File]::ReadAllBytes($build.Executable)
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHelperProvision.psm1') -Force -PassThru -DisableNameChecking
    # Actual reflection-only native resource contracts, inert unique fixture images.
    $contract=Import-Module (Join-Path $PSScriptRoot 'CafeCenterResourceContractReview.psm1') -PassThru -DisableNameChecking
    $inventory=@(& $contract {Get-CafeCenterReviewedControllerResources Auto49})
    $legacy=@(& $contract {Get-CafeCenterReviewedControllerResources Legacy41})
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $dummy=Join-Path $area 'inert.txt';[IO.File]::WriteAllText($dummy,'inert')
    $marker=Join-Path $area 'marker.txt';$badMarker=Join-Path $area 'bad-marker.txt'
    [IO.File]::WriteAllText($marker,'CafeHomeControllerMaintenanceV2');[IO.File]::WriteAllText($badMarker,'CafeHomeControllerMaintenanceV1')
    $fixtureCs=Join-Path $area 'Inert.cs';[IO.File]::WriteAllText($fixtureCs,'public static class Inert { public static int Main(){return 97;} }')
    foreach($case in 'Auto49','Legacy41','WrongMarker','Extra','Missing'){
        $names=if($case -ceq 'Legacy41'){$legacy}elseif($case -ceq 'Extra'){@($inventory)+@('unexpected.resource')}elseif($case -ceq 'Missing'){@($inventory|Select-Object -Skip 1)}else{$inventory}
        $caseRoot=Join-Path $area $case;$null=[IO.Directory]::CreateDirectory($caseRoot)
        $fixtureExe=Join-Path $caseRoot 'InertController.exe'
        $resources=@(foreach($name in $names){$f=if($name -ceq 'CafeHomeController.Maintenance.v2'){if($case -ceq 'WrongMarker'){$badMarker}else{$marker}}else{$dummy};'/resource:'+$f+','+$name})
        $null=& $csc /nologo /target:exe ("/out:"+$fixtureExe) @resources $fixtureCs
        if($LASTEXITCODE){throw 'Inert controller inventory compile failed'}
        $fixtureBytes=[IO.File]::ReadAllBytes($fixtureExe)
        $accepted=& $mod {param($b) Test-CafeControllerCandidateAuto49Capability $b} $fixtureBytes
        if($accepted -ne ($case -ceq 'Auto49')){throw ('Unexpected candidate capability: '+$case)}
    }
    & $mod {
        param($r,$lock,$image,$helper,$digest,$owner,$pair,$bytes,$helperSha)
        if(Test-CafeControllerMaintenanceHelperActivationCapability $bytes){throw 'Review-only helper gained activation authority.'}
        $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';ControllerReview=$false;UpdateTrial=$null;
            HandoffLock=$lock;Record=@{owner=$owner;controller=$digest};StillOwnsRoute={$true}}
        $proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;ControllerSha256=$digest;Version='2026.12.24.16';SourceSha=('b'*40)}
        $null=& $script:State {param($r,$l,$b,$p,$im,$proof) Initialize-CafeControllerAutoSelection $r $l $b $p $im $proof {$true}} $r $lock $boot.Record $pair $image $proof
        # Deliberately fabricate a success result at the private boundary; the
        # exact review helper still must be rejected by actual byte capability.
        $review=@{Status='CurrentControllerHelperProofVerifiedHeld';Owner=$owner;Pair=$pair;Version=$proof.Version;SourceSha=$proof.SourceSha;
            ControllerSha256=$digest;HelperDigest=$helperSha;HelperProofDigest=('c'*64);HelperLease=$helper;ControllerLease=$image}
        $result=Publish-CafeCurrentControllerHelperBinding $r $lock $boot $review {$true}
        if($result -cne 'HelperBindingNotAuthorized' -or [IO.Directory]::Exists((Join-Path $r 'controller-maintenance')) -or
           [IO.File]::Exists((Join-Path $r 'github-home-controller-helper-binding.v1'))){
            throw 'Review-only or altered helper modified managed provisioning.'
        }
        $result=Start-CafeCurrentControllerMaintenanceHelper $r $lock $boot $review @{} @{} {$true}
        if($result -isnot [string] -or $result -ceq 'HelperLaunchRequestedNotAcknowledged' -or
           [IO.File]::Exists((Join-Path $r 'github-home-controller-intent.v1'))){throw 'Unbound helper launch requested.'}
        # Exact worker's discovery guard must refuse the review marker
        # before any network operation, despite a fabricated selected binding.
        $dir=Join-Path $r 'controller-maintenance'
        $null=[IO.Directory]::CreateDirectory($dir)
        $path=Join-Path $dir 'CafeHomeControllerMaintenanceHelper.exe'
        [IO.File]::WriteAllBytes($path,$bytes)
        function Save-CafeControllerMaintenanceCandidateReview { throw 'Review-only helper initiated network discovery.' }
        $result=Find-CafeScheduledControllerReview @{Root=$r;Current=@{HelperDigest=$helperSha};Paths=@{}}
        if($result){throw 'Review-only helper generated scheduled offer.'}
        # Exact protected post-confirm promotion receipt: no trust derives
        # from the archived bytes alone, or from an unrelated/manual rebind.
        $previous=@{Schema=1;Owner=$owner;Pair=$pair;Version='2026.12.24.16';SourceSha=('b'*40);ControllerSha=$digest;
            HelperSha=$helperSha;HelperProofSha=('c'*64)}
        $nextVersion='2026.12.24.17';$nextSha='d'*64;$nextSource='e'*40
        $next=@{Schema=1;Owner=$owner;Pair=$pair;Version=$nextVersion;SourceSha=$nextSource;Digest=$nextSha;High=$nextVersion;Pending=$null}
        $id=[guid]::NewGuid().ToString('N');$issued=[DateTime]::UtcNow.Ticks
        $candidate=@{Schema=1;Status='LocalHandoffPlanOnly';Id=$id;Owner=$owner;Pair=$pair;CurrentSha=$digest;
            CurrentVersion=$previous.Version;CurrentSource=$previous.SourceSha;CandidateSha=$nextSha;
            CandidateVersion=$nextVersion;CandidateSource=$nextSource;Issued=$issued;
            Native=@{Schema=1;HelperSha=$helperSha;HelperProofSha=$previous.HelperProofSha;CandidateAssets=@{}}}
        $ack=@{Schema=1;Id=$id;Owner=$owner;Pair=$pair;Controller=$digest;Candidate=$nextSha;Reason='ControllerMaintenance';Accepted=$issued+1}
        $used=@{Schema=1;Id=$id;Owner=$owner;Pair=$pair;Previous=$digest;Candidate=$nextSha;Started=$issued+2}
        & $script:State {
            param($r,$prev,$next,$candidate,$ack,$used,$id)
            Publish-CafeControllerAutoRecord $r (Join-Path $r 'github-home-controller-helper-binding.v1') HelperBinding $prev
            Publish-CafeControllerAutoRecord $r (Get-CafeControllerStatePath $r) Selection $next -Replace
            Publish-CafeControllerAutoRecord $r (Join-Path $r ('github-home-controller-attempt-'+$id+'.v1')) Intent $candidate
            Publish-CafeControllerAutoRecord $r (Join-Path $r ('github-home-controller-ack-'+$id+'.v1')) MaintenanceAck $ack
            Publish-CafeControllerAutoRecord $r (Join-Path $r ('github-home-controller-stage-used-'+$id+'.v1')) StageUsed $used
        } $r $previous $next $candidate $ack $used $id
        $boot.Record.controller=$nextSha
        if(Get-CafeConfirmedControllerHelperPromotion $r $lock $boot {$false}){throw 'Changed gate admitted promotion.'}
        $result=Get-CafeConfirmedControllerHelperPromotion $r $lock $boot {$true}
        if(-not $result -or $result.Status -cne 'ExactConfirmedAttemptLocated' -or $result.Claim.Id -cne $id){throw 'Exact protected promotion attempt not found.'}
        $boot.Record.controller=$digest
        if(Get-CafeConfirmedControllerHelperPromotion $r $lock $boot {$true}){throw 'Restored controller admitted promotion.'}
        $boot.Record.controller=$nextSha
        # Even exact confirmed metadata with no independently matching assets
        # must not create a current proof inventory or swap helper bytes.
        if((Copy-CafeConfirmedControllerHelperProofInventory $r $lock $boot {$true}) -cne 'ConfirmedHelperPromotionUnavailable' -or
           [IO.Directory]::Exists((Join-Path $r 'controller-maintenance-current'))){throw 'Unverified assets staged as current proof.'}
        # The actual migration journal/file swap uses inert fixture bytes and
        # a mocked *already verified* proof/capability boundary. No operational
        # marker exists and no helper is launched.
        $nextPath=Join-Path $r 'fixture-next.bin'
        [IO.File]::WriteAllBytes($nextPath,[byte[]](10..137))
        $nextHash=(Get-FileHash -LiteralPath $nextPath).Hash.ToLowerInvariant()
        $nextLease=[IO.FileStream]::new($nextPath,'Open','Read','Read')
        try{
            $nextProofHash='4'*64
            $candidate.Native.CandidateAssets=@{'CafeHomeControllerMaintenanceHelper.exe'=@{Sha256=$nextHash;Bytes=128};
                'controller-maintenance-helper-proof.jsonl'=@{Sha256=$nextProofHash;Bytes=10}}
            & $script:State {param($r,$id,$c) Publish-CafeControllerAutoRecord $r (Join-Path $r ('github-home-controller-attempt-'+$id+'.v1')) Intent $c -Replace} $r $id $candidate
            $verified=@{Status='CurrentControllerHelperProofVerifiedHeld';Owner=$owner;Pair=$pair;ControllerSha256=$nextSha;
                Version=$nextVersion;SourceSha=$nextSource;HelperDigest=$nextHash;HelperProofDigest=$nextProofHash;HelperLease=$nextLease}
            # Mock only capability (the synthetic bytes aren't an executable).
            function Test-CafeControllerMaintenanceHelperActivationCapability {return $true}
            $journal=Join-Path $r 'github-home-controller-helper-migration.v1'
            $archive=Join-Path $r ('controller-maintenance-previous-'+$id+'.exe')
            $history=Join-Path $r ('github-home-controller-helper-migration-history-'+$id+'.v1')
            if((Complete-CafeConfirmedControllerHelperBinding $r $lock $boot $verified {$false}) -cne 'HelperBindingRecoveryRequired' -or
               [IO.File]::Exists($journal)){throw 'Changed gate altered migration state.'}
            $result=Complete-CafeConfirmedControllerHelperBinding $r $lock $boot $verified {$true}
            if($result -cne 'CurrentHelperBindingCommitted' -or [IO.File]::Exists($journal) -or -not [IO.File]::Exists($history) -or
               (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $nextHash -or
               (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $helperSha){throw 'Exact journaled helper swap failed.'}
            if((Complete-CafeConfirmedControllerHelperBinding $r $lock $boot $verified {$true}) -cne 'CurrentHelperBindingCommitted'){throw 'Committed migration not idempotent.'}
            # Recreate only the precise crash point in the disposable fixture:
            # image already replaced, old protected binding remains, journal.
            [IO.File]::Move($history,$journal)
            & $script:State {param($r,$b) Publish-CafeControllerAutoRecord $r (Join-Path $r 'github-home-controller-helper-binding.v1') HelperBinding $b -Replace} $r $previous
            if((Complete-CafeConfirmedControllerHelperBinding $r $lock $boot $verified {$true}) -cne 'CurrentHelperBindingCommitted' -or
               [IO.File]::Exists($journal) -or -not [IO.File]::Exists($history)){throw 'Interrupted exact image swap not recovered.'}
        }finally{$nextLease.Dispose()}
    } $root $lock $image $helper $digest $owner $pair $bytes $build.Sha256
    # The actual first-enrollment entry refuses a review-only helper
    # before any installed local state lookup, despite exact helper digest.
    $installer=Join-Path $PSScriptRoot 'Install-CafeCurrentControllerHelperEnrollment.ps1'
    $args=@{PairedUserSid=$owner;IndependentControllerSha256=$digest;ControllerVersion='2026.12.24.16';ApprovedControllerSource=('b'*40);
        IndependentProofDirectory=(Split-Path $build.Executable);ControllerProofSha256=('c'*64);HelperSha256=$build.Sha256;HelperProofSha256=('d'*64);
        ExplicitConsent=$true;VerifyOnly=$true;Confirm=$false}
    if((& $installer @args) -cne 'HelperActivationCapabilityMissing'){throw 'Actual enrollment entry did not reject review-only helper before installed state lookup.'}
    # Actual cross-scope supplier with an empty worker offer refuses without
    # touching task/process/network. Control Center's exact local binding
    # blocks automatic replacement until its rebind transaction is audited.
    $signIn=Import-Module (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    $fixtureBoot=@{HandoffLock=$lock}
    $supplier=& $signIn {param($b) New-CafeControllerIdleMaintenanceSupplier $b @{ControllerOffer={$null}}} $fixtureBoot
    try{
        if((& $supplier.Route.Prepare) -or (& $supplier.Route.Commit ('a'*32) @{}) -or
           (& $supplier.Complete 'VerifiedTrayClosed') -cne 'MaintenanceExitNotAcknowledged'){throw 'Empty offer or ordinary Quit created maintenance approval.'}
    }finally{& $supplier.Close}
    if(-not (& $signIn {param($r) Test-CafeControllerAutoPreservesControlCenter $r} $root)){throw 'Absent Control Center binding not recognized.'}
    $center=Join-Path $area 'ControlCenter'
    $null=[IO.Directory]::CreateDirectory($center)
    [IO.File]::WriteAllText((Join-Path $center 'home-control.v1'),'inert binding fixture')
    if(& $signIn {param($r) Test-CafeControllerAutoPreservesControlCenter $r} $root){throw 'Existing Control Center binding accepted automatic controller rebind.'}
    $dormant=Join-Path $root 'HomeStarter';$null=[IO.Directory]::CreateDirectory($dormant)
    [IO.File]::WriteAllText((Join-Path $dormant 'starter-first-pending.v1'),'inert dormant receipt bytes')
    if(& $signIn {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $root $owner){throw 'Dormant Starter incorrectly allowed controller replacement.'}
    if(-not [IO.File]::Exists((Join-Path $dormant 'starter-first-pending.v1'))){throw 'Dormant Starter was modified by review.'}

    $badMigration=@{Root=$root;Paths=@{(Join-Path $root 'entry\CafeManagedUpdateHost.exe')=('0'*64)}}
    if(& $mod {param($p) Find-CafeScheduledControllerMigrationReview $p} $badMigration){throw 'Changed protected digest admitted background migration proof.'}
    # FileStreams transferred through an actual asynchronous PowerShell
    # worker remain valid and read-held after worker disposal.
    $worker=[PowerShell]::Create()
    try{
        $null=$worker.AddScript('param($p) @{Review=@{Handle=[IO.FileStream]::new($p,"Open","Read","Read")}}').AddArgument($entry)
        $pending=$worker.BeginInvoke();$offer=@($worker.EndInvoke($pending))[0]
    }finally{$worker.Dispose()}
    try{if(-not $offer.Review.Handle.CanRead -or $offer.Review.Handle.CanWrite){throw 'Worker review handle transfer unavailable.'}}
    finally{$offer.Review.Handle.Dispose()}
    'PASS: native review-only helper has no activation capability; forged success cannot provision files or create launch intent. Scheduled network discovery refused before any request; exact protected post-confirm attempt found, changed gate/restored selection and missing assets rejected. Inert migration journal swaps exact bytes, is idempotent and recovers image-replaced/receipt-old crash point. Actual empty-offer supplier/ordinary Quit refused, existing Control Center binding blocks auto rebind, cross-worker held native stream survives disposal. Actual first-enrollment entry fails closed with review-only helper before installed state lookup. No real helper run.'
}finally{
    if($helper){$helper.Dispose()};if($image){$image.Dispose()};if($lock){$lock.Dispose()}
    $full=[IO.Path]::GetFullPath($area);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeHelperProvisionFixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}
