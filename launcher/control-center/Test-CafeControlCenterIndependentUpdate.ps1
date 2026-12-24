#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$proof=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterIndependentProof.psm1') -PassThru -DisableNameChecking
$state=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterSelectionReview.psm1') -PassThru -DisableNameChecking
function Reject([scriptblock]$Action,[string]$Label){$failed=$false;try{$null=& $Action}catch{$failed=$true};if(-not $failed){throw ('Accepted invalid fixture: '+$Label)}}
$folder=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUpdateReview-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($folder)
$lock=$null
try{
    $version='2026.12.25.2';$floor='2026.12.25.1';$sha='a'*40;$tag='cafe-github-control-center-v'+$version
    $policy=& $proof {param($v,$f,$s) Get-CafeCenterIndependentPolicy $v $f $s} $version $floor $sha
    if($policy.workflow -cne '.github/workflows/cafe-control-center-github-release-review.yml' -or $policy.sourceRef -cne ('refs/tags/'+$tag)){throw 'Independent proof family mismatch.'}
    Reject {& $proof {param($v,$s) Get-CafeCenterIndependentPolicy $v $v $s} $version $sha} 'equal version'
    # Inert metadata transport. The resolver must check the actual fixed tag,
    # exact asset set, immutable prerelease, exact commit and canonical URLs.
    & $proof {
        param($tag,$sha)
        $script:FixtureRelease=[pscustomobject]@{tag_name=$tag;immutable=$true;draft=$false;prerelease=$true;published_at='fixture';assets=@(
            [pscustomobject]@{name='CafeControlCenter.ps1';state='uploaded';digest=('sha256:'+('b'*64));size=64;browser_download_url=('https://github.com/fabjoncela/Cs-script/releases/download/'+$tag+'/CafeControlCenter.ps1')},
            [pscustomobject]@{name='control-center-proof.jsonl';state='uploaded';digest=('sha256:'+('c'*64));size=16;browser_download_url=('https://github.com/fabjoncela/Cs-script/releases/download/'+$tag+'/control-center-proof.jsonl')})}
        $script:FixtureRef=[pscustomobject]@{ref=('refs/tags/'+$tag);object=[pscustomobject]@{type='commit';sha=$sha}}
        function script:Get-CafeCenterIndependentJson([string]$Relative){
            if($Relative -ceq ('releases/tags/'+$script:FixtureRelease.tag_name)){return $script:FixtureRelease}
            if($Relative -ceq ('git/ref/tags/'+$script:FixtureRelease.tag_name)){return $script:FixtureRef}
            if($Relative -ceq 'releases?per_page=25'){return @($script:FixtureRelease,[pscustomobject]@{tag_name='cafe-github-home-v2099.01.01.1';immutable=$true;draft=$false;prerelease=$true;published_at='fixture'})}
            throw 'Unexpected metadata path.'
        }
    } $tag $sha
    $offer=Find-CafeCenterIndependentRelease $floor
    if($offer.Status -cne 'ImmutableControlCenterLocatedNotVerified' -or $offer.SourceSha -cne $sha -or $offer.Tag -cne $tag -or $offer.Assets.Count -ne 2){throw 'Wrong independent offer.'}
    foreach($field in @('immutable','prerelease')){
        & $proof {param($f) $script:FixtureRelease.$f=$false} $field
        Reject {Resolve-CafeCenterIndependentRelease $version $floor} ('unsafe '+$field)
        & $proof {param($f) $script:FixtureRelease.$f=$true} $field
    }
    & $proof {$script:FixtureRelease.draft=$true};Reject {Resolve-CafeCenterIndependentRelease $version $floor} 'draft';& $proof {$script:FixtureRelease.draft=$false}
    & $proof {$script:FixtureRelease.assets[0].browser_download_url='https://example.invalid/CafeControlCenter.ps1'}
    Reject {Resolve-CafeCenterIndependentRelease $version $floor} 'foreign download'
    & $proof {$script:FixtureRelease.assets[0].browser_download_url='https://github.com/fabjoncela/Cs-script/releases/download/'+$script:FixtureRelease.tag_name+'/CafeControlCenter.ps1';$script:FixtureRelease.assets[1].name='runtime-proof.jsonl'}
    Reject {Resolve-CafeCenterIndependentRelease $version $floor} 'runtime proof substitution'
    & $proof {$script:FixtureRelease.assets[1].name='control-center-proof.jsonl';$script:FixtureRef.object.type='tree'}
    Reject {Resolve-CafeCenterIndependentRelease $version $floor} 'not a commit'
    # Native held-input boundary, with mock attestation only. No untrusted
    # executable is started; actual independent proof remains build-only.
    $trust=Join-Path $folder 'trust';$null=[IO.Directory]::CreateDirectory($trust)
    $gh=Join-Path $trust 'gh.exe';$root=Join-Path $trust 'trusted-root.jsonl';$asset=Join-Path $folder 'CafeControlCenter.ps1';$bundle=Join-Path $folder 'control-center-proof.jsonl'
    [IO.File]::WriteAllText($gh,'inert fixture');[IO.File]::WriteAllText($root,'inert root');[IO.File]::WriteAllText($asset,'throw ''Never execute candidate''',[Text.UTF8Encoding]::new($false));[IO.File]::WriteAllText($bundle,'inert proof')
    $args=@{Version=$version;MinimumVersion=$floor;ApprovedSourceSha=$sha;CompanionPath=$asset;ProofPath=$bundle;VerifierPath=$gh;TrustedRootPath=$root;
        IndependentVerifierSha256=(Get-FileHash $gh).Hash.ToLowerInvariant();IndependentRootSha256=(Get-FileHash $root).Hash.ToLowerInvariant();
        ApprovedCompanionSha256=(Get-FileHash $asset).Hash.ToLowerInvariant();ApprovedProofSha256=(Get-FileHash $bundle).Hash.ToLowerInvariant()}
    Reject {Test-CafeCenterIndependentReleaseProof @args} 'unsigned verifier'
    $native=& $proof {$script:Trust}
    & $native {
        function script:Get-AuthenticodeSignature {param($LiteralPath) @{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}}
        function script:Invoke-CafeAttestationVerifier([string]$Verifier,[string[]]$Arguments,[string]$Folder){
            foreach($n in @('fabjoncela/Cs-script/.github/workflows/cafe-control-center-github-release-review.yml','--source-digest','--signer-digest','--deny-self-hosted-runners','https://slsa.dev/provenance/v1')){if($Arguments -cnotcontains $n){throw 'Missing exact proof constraint.'}}
            $script:ProofCalls++
            return $script:ProofAllowed
        }
        $script:ProofCalls=0;$script:ProofAllowed=$true
    }
    $review=Test-CafeCenterIndependentReleaseProof @args
    if($review.Status -cne 'IndependentControlCenterVerifiedReviewOnly' -or $review.PSObject.Properties.Name -contains 'CompanionBytes'){throw 'Review leaked executable authorization.'}
    $args2=$args.Clone();$args2.ApprovedProofSha256=('d'*64);Reject {Test-CafeCenterIndependentReleaseProof @args2} 'changed bundle digest'
    $args2=$args.Clone();$args2.ApprovedCompanionSha256=('d'*64);Reject {Test-CafeCenterIndependentReleaseProof @args2} 'changed payload digest'
    & $native {$script:ProofAllowed=$false};Reject {Test-CafeCenterIndependentReleaseProof @args} 'failed independent attestation';& $native {$script:ProofAllowed=$true}
    & $proof {
        param($payloadHash,$payloadBytes,$bundleHash,$bundleBytes)
        $script:FixtureRef.object.type='commit'
        $script:FixtureRelease.assets[0].digest='sha256:'+$payloadHash;$script:FixtureRelease.assets[0].size=$payloadBytes
        $script:FixtureRelease.assets[1].digest='sha256:'+$bundleHash;$script:FixtureRelease.assets[1].size=$bundleBytes
    } $args.ApprovedCompanionSha256 (Get-Item $asset).Length $args.ApprovedProofSha256 (Get-Item $bundle).Length
    $published=@{Version=$version;MinimumVersion=$floor;ApprovedSourceSha=$sha;ReleaseDirectory=$folder;VerifierPath=$gh;TrustedRootPath=$root;
        IndependentVerifierSha256=$args.IndependentVerifierSha256;IndependentRootSha256=$args.IndependentRootSha256}
    if((Test-CafeCenterIndependentPublishedProof @published).Status -cne 'ImmutableControlCenterVerifiedReviewOnly'){throw 'Immutable metadata and exact proof did not agree.'}
    $wrong=$published.Clone();$wrong.ApprovedSourceSha=('d'*40);Reject {Test-CafeCenterIndependentPublishedProof @wrong} 'wrong reviewed tag source'
    & $proof {$script:FixtureRelease.assets[0].size++};Reject {Test-CafeCenterIndependentPublishedProof @published} 'metadata size mismatch'
    & $proof {$script:FixtureRelease.assets[0].size--}
    # Protected selection review with one exact exclusive lock. The baseline
    # represents the previously approved .17 Home-family companion, which is
    # not a public independent release. All transitions are synthetic.
    $context=& $state {param($p) Get-CenterReviewContext $p} $folder
    $lock=[IO.FileStream]::new($context.Lock,'CreateNew','ReadWrite','None')
    $base=[ordered]@{family='Home';version=$floor;source=('1'*40);companion=('2'*64);proof=('3'*64)}
    $candidate=[ordered]@{family='ControlCenter';version=$version;source=$sha;companion=$review.CompanionSha;proof=$review.ProofSha}
    $initial=& $state {param($c,$l,$base) New-CenterReviewSelection $c $l $base Home ('4'*64) ('5'*64) ('6'*64) ('7'*64)} $context $lock $base
    if($initial.State.active.companion -cne $base.companion -or $initial.State.pending){throw 'Unexpected baseline selection.'}
    function Transition([string]$Op,$Ev){& $state {param($c,$l,$op,$e) Invoke-CenterReviewTransition $c $l $op $e} $context $lock $Op $Ev}
    $prepare=@{binding=('6'*64);observedShortcut=('7'*64);candidateShortcut=('8'*64);candidate=$candidate}
    $bad=$prepare.Clone();$bad.binding=('9'*64);if((Transition Prepare $bad) -cne 'BindingChanged'){throw 'Stale binding allowed.'}
    $bad=$prepare.Clone();$bad.observedShortcut=('9'*64);if((Transition Prepare $bad) -cne 'SelectionChanged'){throw 'Foreign shortcut allowed.'}
    $bad=$prepare.Clone();$bad.candidate=$base;if((Transition Prepare $bad) -cne 'VersionRejected'){throw 'Cross-family/old candidate allowed.'}
    $pending=Transition Prepare $prepare
    if($pending.State.active.companion -cne $base.companion -or $pending.State.high -cne $version -or $pending.State.pending.phase -cne 'Prepared'){throw 'Prepared changed working selection.'}
    if((Transition Prepare $prepare) -cne 'RecoveryRequired'){throw 'Concurrent selection accepted.'}
    $id=$pending.State.pending.id;$nonce=$pending.State.pending.nonce
    $started=[DateTime]::UtcNow.AddSeconds(-1).Ticks
    $health=@{pid=77;started=$started;observed=[DateTime]::UtcNow.Ticks}
    $commit=@{binding=('6'*64);id=$id;observedShortcut=('8'*64);candidate=$candidate;nonce=$nonce;observedExactReady=$true;health=$health}
    if((Transition Commit $commit) -cne 'RecoveryRequired'){throw 'Committed before exact launch evidence.'}
    $healthy=@{binding=('6'*64);id=$id;observedShortcut=('7'*64);nonce=$nonce;candidate=$candidate;observedExactReady=$true;health=$health}
    $bad=$healthy.Clone();$bad.nonce=('9'*64);if((Transition VerifyHealth $bad) -cne 'HealthNotVerified'){throw 'Wrong health nonce accepted.'}
    $bad=$healthy.Clone();$bad.observedExactReady='true';if((Transition VerifyHealth $bad) -cne 'HealthNotVerified'){throw 'Non-Boolean health accepted.'}
    $healed=Transition VerifyHealth $healthy
    if($healed.State.pending.phase -cne 'HealthyReview' -or $healed.State.active.companion -cne $base.companion){throw 'Health evidence changed selection prematurely.'}
    $rollback=@{binding=('6'*64);id=$id;observedShortcut=('7'*64);active=$base;candidateAbsent=$true}
    $bad=$rollback.Clone();$bad.candidateAbsent=$false;if((Transition Restore $bad) -cne 'RecoveryRequired'){throw 'Uncertain candidate exit accepted.'}
    $restored=Transition Restore $rollback
    if($restored.State.pending -or $restored.State.active.companion -cne $base.companion -or $restored.State.high -cne $version){throw 'Restore lost old proof or high water.'}
    if((Transition Prepare $prepare) -cne 'VersionRejected'){throw 'Failed version was replayed.'}
    $candidate2=[ordered]@{family='ControlCenter';version='2026.12.25.3';source=('a'*40);companion=('b'*64);proof=('c'*64)}
    $prepare.candidate=$candidate2;$pending2=Transition Prepare $prepare;$id2=$pending2.State.pending.id
    $healthy.candidate=$candidate2;$healthy.id=$id2;$healthy.nonce=$pending2.State.pending.nonce;$null=Transition VerifyHealth $healthy
    $commit.candidate=$candidate2;$commit.id=$id2;$commit.nonce=$pending2.State.pending.nonce
    $wrong=$commit.Clone();$wrong.health=@{pid=78;started=$started;observed=[DateTime]::UtcNow.Ticks};if((Transition Commit $wrong) -cne 'RecoveryRequired'){throw 'Changed launch witness committed.'}
    $commit.health=@{pid=77;started=$started;observed=[DateTime]::UtcNow.Ticks};$selected=Transition Commit $commit
    if($selected.State.pending -or $selected.State.active.companion -cne $candidate2.companion -or $selected.State.previous.companion -cne $base.companion -or $selected.State.previousShortcut -cne ('7'*64) -or $selected.State.binding -cne ('6'*64)){throw 'Final reviewed selection mismatch.'}
    # Native protected state refuses corruption, stale writes and another root.
    Reject {& $state {param($c,$l,$s,$d) Write-CenterReviewState $c $l $s $d} $context $lock $initial.State $initial.Digest} 'stale atomic replacement'
    $original=[IO.File]::ReadAllBytes($context.File);[IO.File]::WriteAllBytes($context.File,[byte[]]@(1,2,3))
    try{Reject {& $state {param($c,$l) Read-CenterReviewState $c $l} $context $lock} 'corrupt protected state'}finally{[IO.File]::WriteAllBytes($context.File,$original)}
    Reject {& $state {param($p) Get-CenterReviewContext $p} $trust} 'non-review destination'
    $wrongContext=$context.Clone();$wrongContext.Owner='S-1-5-21-1-2-3-555';Reject {& $state {param($c,$l) Read-CenterReviewState $c $l} $wrongContext $lock} 'foreign protected owner'
    $lock.Dispose();$lock=$null
    $shared=[IO.FileStream]::new($context.Lock,'Open','ReadWrite','ReadWrite')
    try{Reject {& $state {param($c,$l) Read-CenterReviewState $c $l} $context $shared} 'nonexclusive state writer'}finally{$shared.Dispose()}
    $lock=[IO.FileStream]::new($context.Lock,'Open','ReadWrite','None')
    $otherRoot=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUpdateReview-'+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($otherRoot)
    $other=$null
    try{
        $otherContext=& $state {param($p) Get-CenterReviewContext $p} $otherRoot
        $other=[IO.FileStream]::new($otherContext.Lock,'CreateNew','ReadWrite','None')
        $coreBaseline=[ordered]@{family='Core';version=$floor;source=('1'*40);companion=('2'*64);proof=('3'*64)}
        Reject {& $state {param($c,$l,$b) New-CenterReviewSelection $c $l $b Core ('4'*64) ('5'*64) ('6'*64) ('7'*64)} $otherContext $other $coreBaseline} 'Core imported Home binding'
        $coreState=& $state {param($c,$l,$b) New-CenterReviewSelection $c $l $b Core ('4'*64) ('5'*64) '' ('7'*64)} $otherContext $other $coreBaseline
        if($coreState.State.mode -cne 'Core' -or $coreState.State.binding){throw 'Core review did not remain isolated.'}
    }finally{
        if($other){$other.Dispose()}
        $resolvedOther=(Resolve-Path -LiteralPath $otherRoot).ProviderPath
        if([IO.Path]::GetDirectoryName($resolvedOther) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($resolvedOther) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Refusing unrelated Core fixture cleanup.'}
        Remove-Item -LiteralPath $resolvedOther -Recurse -Force
    }
    'PASS: separate immutable companion proof family, strict held-input proof policy, exact protected review selection, interruption/rollback/high-water, and changed authority rejection. No live installation or real proof simulated.'
}finally{
    if($lock){$lock.Dispose()}
    $resolved=(Resolve-Path -LiteralPath $folder).ProviderPath
    if([IO.Path]::GetDirectoryName($resolved) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Refusing unexpected fixture cleanup.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}