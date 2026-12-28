
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$review=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking -Force
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterUpdateReview-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $parent $name
$utf=[Text.UTF8Encoding]::new($false,$true)
$handles=[Collections.Generic.List[IO.FileStream]]::new()
# These private callback functions are also extracted into isolated native
# runspaces by the reviewed controller. Never shadow readonly automatic HOME.
foreach($sourceName in @('CafeManagedGitHubStarterReviewState.psm1','CafeManagedGitHubHomeSignIn.psm1')){
    $tokens=$null;$parseErrors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $sourceName),[ref]$tokens,[ref]$parseErrors)
    if($parseErrors.Count){throw 'Starter callback source does not parse.'}
    $functions=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in @('Test-CafeStarterLocalOff','Complete-CafeStarterRetirementArchive','Test-CafeCompletedStarterArchive','Invoke-CafeManagedStarterRetirementSettings')},$true))
    if($functions.Count -ne $(if($sourceName -match 'ReviewState'){3}else{1})){throw 'Starter callback inventory changed.'}
    foreach($f in $functions){
        $bad=@($f.FindAll({param($n) $n -is [Management.Automation.Language.VariableExpressionAst] -and $n.VariablePath.UserPath -ieq 'HOME'},$true))
        if($bad.Count){throw 'Starter callback references readonly automatic HOME.'}
    }
}
function Assert([bool]$Ok,[string]$Message){if(-not $Ok){throw $Message}}
function Hold([string]$Path,[bool]$Write=$false){
    $f=if($Write){[IO.FileStream]::new($Path,'CreateNew','ReadWrite','None')}else{[IO.FileStream]::new($Path,'Open','Read','Read')}
    $handles.Add($f)
    return $f
}
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
try{
    $managed=Join-Path $fixture 'Managed'
    $remote=Join-Path $fixture 'HomeRemote'
    $area=Join-Path $managed 'HomeStarter'
    [void][IO.Directory]::CreateDirectory($managed)
    [void][IO.Directory]::CreateDirectory($remote)
    $p=Join-Path $remote 'Device.json'
    [IO.File]::WriteAllText($p,'fixture-pair-a',$utf)
    $pairTag=Hash $p
    $native=Hold (Join-Path $managed 'github-home-handoff.lock') $true
    $pt=Hold $p
    $case=@{Owned=$true;Idle=$true}
    $boot=@{Status='BootRuntimeVerifiedHeld';HandoffLock=$native;Record=@{owner='S-1-5-21-1-2-3-1001';controller=('c'*64)};
        StillOwnsRoute={$case.Owned}.GetNewClosure();StarterCanChange={$case.Idle}.GetNewClosure()}
    function Operation($Receipt,$Retained,[string]$Name,$Candidate,[string]$Nonce,$Health,[IO.FileStream]$Pair=$pt){
        & $review {param($boot,$f,$pair,$rec,$old,$operation,$new,$n,$health)
            Invoke-CafeGitHubStarterSelectionReview $boot $f $pair $rec $old $operation $new $n $health
        } $boot $starterFence $Pair $Receipt $Retained $Name $Candidate $Nonce $Health
    }
    $starterFence=$null
    Assert ((Operation $null $null Inspect $null '' $null) -ceq 'NotEnrolledOrOff') 'Absent component tried to enroll.'
    Assert (-not [IO.Directory]::Exists($area)) 'Absent component directory was created.'
    [void][IO.Directory]::CreateDirectory($area)
    $starterFence=Hold (Join-Path $area 'starter-update.lock') $true
    $receiptPath=Join-Path $area 'starter-enrollment.v1'
    $oldVersion='2026.12.23.1'
    $two='2026.12.23.2'
    $three='2026.12.23.3'
    function FixtureSlot([string]$Version,[string]$Source){
        $dir=Join-Path $area ('slots\'+$Version)
        [void][IO.Directory]::CreateDirectory($dir)
        $leaf=Join-Path $dir 'CafeHomeStartBroker.exe'
        [IO.File]::WriteAllText($leaf,('Inert fixture '+$Version),$utf)
        $hash=Hash $leaf
        $stream=Hold $leaf
        return @{Status='RetainedStarterProofVerifiedHeld';Family='Starter';Protocol='VerifiedHomeStarterHostV1';Version=$Version;SourceSha=$Source;Exe=$stream;ExeSha=$hash}
    }
    $retained=FixtureSlot $oldVersion ('1'*40)
    $trial=FixtureSlot $two ('2'*40)
    $next=FixtureSlot $three ('3'*40)
    $state=Join-Path $area 'starter-update-state.v1'
    Assert ((Operation $null $retained Begin $trial ('a'*64) $null) -ceq 'NotEnrolledOrOff') 'An existing file without independently approved enrollment was adopted.'
    Assert (-not [IO.File]::Exists($state)) 'State was created without enrollment.'
    # Exact actual presence-only classifier, no mock active enrollment and no
    # native/remote calls. A scoped-only protected record is not retirement.
    $signInAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1'),[ref]$null,[ref]$null)
    $partialDefs=@($signInAst.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeStarterPartialScopedClassification'},$true))
    Assert ($partialDefs.Count -eq 1) 'Partial scoped classifier inventory changed.'
    $partialBody=$partialDefs[0].Extent.Text
    function PartialClassification {
        & $review {param($body,$path) . ([scriptblock]::Create($body));Get-CafeStarterPartialScopedClassification $path} $partialBody $area
    }
    Assert ((PartialClassification) -ceq 'NoPartialScopedMarker') 'Dormant seed falsely treated as partial scoped enrollment.'
    $scopedPath=Join-Path $area 'starter-scoped.v1'
    # Authentic DPAPI envelope in a disposable fixture, not an active receipt.
    $scopedValue=[ordered]@{schema=1;scope='CafeGitHubHomeStarterScoped';owner=$boot.Record.owner;controller=$boot.Record.controller;
        pairTag=$pairTag;origin='https://fixture.fixture-tailnet.ts.net';token=('T'*43)}
    $scopedEntropy=$utf.GetBytes(('CafeGitHubStarterScoped-v1|{0}|{1}|{2}|{3}' -f $area.ToUpperInvariant(),$boot.Record.owner,$boot.Record.controller,$pairTag))
    $rawScoped=$utf.GetBytes((ConvertTo-Json -InputObject $scopedValue -Compress))
    try{[IO.File]::WriteAllBytes($scopedPath,[Security.Cryptography.ProtectedData]::Protect($rawScoped,$scopedEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))}
    finally{[Array]::Clear($rawScoped,0,$rawScoped.Length);$scopedValue=$null}
    $scopedBefore=Hash $scopedPath
    Assert ((PartialClassification) -ceq 'PartialStarterRecoveryRequired') 'Interrupted scoped-only setup was not distinguished.'
    Assert ((Operation $null $retained Begin $trial ('a'*64) $null) -ceq 'NotEnrolledOrOff') 'Partial scope adopted as active updater authority.'
    $out=& $review {param($b,$f,$p)
        Invoke-CafeStarterRetirementReview $b $f $p $null Remove {throw 'Unexpected consent'} {throw 'Unexpected receiver change'} {throw 'Unexpected removal'}
    } $boot $starterFence $pt
    Assert ($out -ceq 'NotAuthorized') 'Normal retirement accepted a partial scoped record.'
    # Even an explicit fixture Off marker and shaped metadata cannot supply
    # the missing active receipt demanded by the existing archive.
    $offPartial=Join-Path $area 'StarterOff'
    [IO.File]::WriteAllText($offPartial,'Disabled locally.',$utf)
    $shape=@{Root=$area;Home=$remote;Receipt=@{owner=$boot.Record.owner;controller=$boot.Record.controller;pairTag=$pairTag;version=$oldVersion}}
    $archive=& $review {param($b,$p,$e) Complete-CafeStarterRetirementArchive $b $p $e {throw 'Unexpected archive release'} {$true}} $boot $pt $shape
    Assert ($archive -ceq 'Incomplete') 'Normal archive accepted absent active enrollment.'
    Assert ((Hash $scopedPath) -ceq $scopedBefore -and -not [IO.File]::Exists($receiptPath) -and -not [IO.File]::Exists($state) -and -not [IO.Directory]::Exists((Join-Path $managed 'HomeStarterRetired'))) 'Partial scope recovery mutated/archived protected evidence.'
    [IO.File]::Delete($offPartial)
    [IO.File]::Delete($scopedPath) # only the fixture-owned test record
    $null=[IO.Directory]::CreateDirectory($scopedPath)
    Assert ((PartialClassification) -ceq 'PartialStarterStateUnverified') 'Malformed scoped path was treated as absent.'
    [IO.Directory]::Delete($scopedPath,$false)
    Assert ((PartialClassification) -ceq 'NoPartialScopedMarker') 'Disposable test reset falsely reported partial state.'
    $data=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$boot.Record.owner;controller=$boot.Record.controller;
        pairTag=$pairTag;protocol='VerifiedHomeStarterHostV1';version=$oldVersion;source=$retained.SourceSha;seedSha=$retained.ExeSha}
    $entropy=& $review {param($path,$owner,$controller,$pair) ,(Get-CafeStarterEnrollmentEntropy $path $owner $controller $pair)} $area $boot.Record.owner $boot.Record.controller $pairTag
    $raw=$utf.GetBytes((ConvertTo-Json -InputObject $data -Compress))
    [IO.File]::WriteAllBytes($receiptPath,[Security.Cryptography.ProtectedData]::Protect($raw,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
    $rec=Hold $receiptPath
    $beforePair=Hash $p
    $beforeSeed=Hash $retained.Exe.Name
    $beforeReceipt=Hash $receiptPath
    Assert ((Operation $rec $retained Inspect $null '' $null).Status -ceq 'EligibleReviewOnly') 'Independently enrolled fixture refused.'
    $off=Join-Path $area 'StarterOff'
    [IO.File]::WriteAllText($off,'owner disabled',$utf)
    Assert ((Operation $rec $retained Begin $trial ('a'*64) $null) -ceq 'NotEnrolledOrOff') 'Off allowed mutation.'
    Assert ((Hash $off) -and -not [IO.File]::Exists($state)) 'Off did not remain intact.'
    [IO.File]::Delete($off)
    $marker=Join-Path $remote 'UnpairPending'
    [IO.File]::WriteAllText($marker,'fixture',$utf)
    Assert ((Operation $rec $retained Begin $trial ('a'*64) $null) -ceq 'NotEnrolledOrOff') 'Unpair pending allowed mutation.'
    [IO.File]::Delete($marker)
    $case.Idle=$false
    Assert ((Operation $rec $retained Begin $trial ('a'*64) $null) -ceq 'Deferred') 'Busy native owner attempted update.'
    $case.Idle=$true
    $case.Owned=$false
    Assert ((Operation $rec $retained Begin $trial ('a'*64) $null) -ceq 'NotEnrolledOrOff') 'Lost route attempted update.'
    $case.Owned=$true
    $bad=$trial.Clone();$bad.Family='Home'
    Assert ((Operation $rec $retained Begin $bad ('a'*64) $null) -ceq 'CandidateNotVerified') 'Home runtime treated as Starter candidate.'
    $bad=$trial.Clone();$bad.ExeSha='0'*64
    Assert ((Operation $rec $retained Begin $bad ('a'*64) $null) -ceq 'CandidateNotVerified') 'Wrong EXE hash entered trial.'
    Assert ((Operation $rec $retained Begin $trial ('a'*64) $null) -ceq 'PendingHealthReview') 'Expected staged trial journal.'
    [IO.File]::WriteAllText($off,'owner disabled after trial staged',$utf)
    Assert ((Operation $rec $retained Recover $null '' $null) -ceq 'NotEnrolledOrOff') 'Recovery re-enabled an Off Starter.'
    Assert (([IO.File]::ReadAllText($off)) -ceq 'owner disabled after trial staged') 'Recovery rewrote opt-out.'
    [IO.File]::Delete($off) # Fixture only; no updater may remove opt-out.
    Assert ((Operation $rec $retained Inspect $null '' $null).Active -ceq $oldVersion) 'Unconfirmed trial switched running selection.'
    Assert ((Operation $rec $retained Confirm $trial ('a'*64) $null) -ceq 'TrialHealthNotVerified') 'Confirmed without exact readiness.'
    Assert ((Operation $rec $retained Recover $null '' $null) -ceq 'RolledBackToRetained') 'Interrupted trial did not restore old confirmed pointer.'
    $old=Operation $rec $retained Inspect $null '' $null
    Assert ($old.Active -ceq $oldVersion -and $old.High -ceq $two -and -not $old.Pending) 'Rollback lost retained image or high-water state.'
    Assert ((Operation $rec $retained Begin $trial ('b'*64) $null) -ceq 'Unavailable') 'Bad version was tried again.'
    Assert ((Operation $rec $retained Begin $next ('c'*64) $null) -ceq 'PendingHealthReview') 'Newer version could not be tried.'
    $health=@{Status='ObservedExactStarterReady';Nonce=('c'*64);Version=$next.Version;SourceSha=$next.SourceSha;ExeSha=$next.ExeSha;
        PairTag=$data.pairTag;PreviousReleased=$false}
    Assert ((Operation $rec $retained Confirm $next ('c'*64) $health) -ceq 'TrialHealthNotVerified') 'Accepted overlapping workers.'
    $health.PreviousReleased=$true
    Assert ((Operation $rec $retained Confirm $next ('c'*64) $health) -ceq 'ConfirmedReview') 'Matching native readiness did not select candidate.'
    Assert ((Operation $rec $next Inspect $null '' $null).Active -ceq $three) 'Promoted pointer does not select exact candidate.'
    $absent=@{Status='ConfirmedExactReceiverAbsent';Version=$next.Version;ExeSha=$next.ExeSha;PairTag=('e'*64)}
    Assert ((Operation $rec $retained RestoreAfterConfirmedStartFailure $next '' $absent) -ceq 'Unconfirmed') 'Wrong pairing authorized a definite-start-failure rollback.'
    $absent.PairTag=$pairTag
    $beforeRace=Hash $state
    $plainIdle=$boot.StarterCanChange
    $boot.StarterCanChange={
        [IO.File]::WriteAllText($off,'owner disabled during rollback probe',$utf)
        return $true
    }.GetNewClosure()
    Assert ((Operation $rec $retained RestoreAfterConfirmedStartFailure $next '' $absent) -ceq 'Deferred') 'Off arriving during the final idle probe allowed rollback.'
    Assert ((Hash $state) -ceq $beforeRace -and [IO.File]::Exists($off)) 'Interrupted rollback rewrote active/high-water State or erased Off.'
    $boot.StarterCanChange=$plainIdle
    [IO.File]::Delete($off) # Disposable fixture only.
    $boot.StarterCanChange={
        [IO.File]::WriteAllText($marker,'unpair began during rollback probe',$utf)
        return $true
    }.GetNewClosure()
    Assert ((Operation $rec $retained RestoreAfterConfirmedStartFailure $next '' $absent) -ceq 'Deferred') 'Unpair arriving during the final idle probe allowed rollback.'
    Assert ((Hash $state) -ceq $beforeRace) 'Rollback modified selected state while unpair was pending.'
    $boot.StarterCanChange=$plainIdle
    [IO.File]::Delete($marker) # Disposable fixture only.
    Assert ((Operation $rec $retained RestoreAfterConfirmedStartFailure $next '' $absent) -ceq 'RolledBackToRetained') 'Definite-start-failure rollback did not restore the held prior image.'
    $again=Operation $rec $retained Inspect $null '' $null
    Assert ($again.Active -ceq $oldVersion -and $again.High -ceq $three -and -not $again.Pending) 'Definite failure cleared the attempted version high-water.'
    Assert ((Hash $p) -ceq $beforePair -and (Hash $receiptPath) -ceq $beforeReceipt -and (Hash $retained.Exe.Name) -ceq $beforeSeed) 'Pair, consent or old receiver were modified.'
    # Modern independently enrolled retirement: only the held real receipt and
    # owner pairing authorize Off/retry. Callback writers are fixture-only.
    $retireState=@{Consent=$false;Idle=$true;Fail=$false;Deletes=0}
    $confirm={param($choice) return $retireState.Consent}.GetNewClosure()
    $quiesce={param($en,$choice)
        if(-not [IO.File]::Exists((Join-Path $en.Root 'StarterOff'))){throw 'Off must precede quiescence.'}
        return $retireState.Idle
    }.GetNewClosure()
    $cleanup={param($en)
        if(-not [IO.File]::Exists((Join-Path $en.Root 'StarterOff'))){throw 'Off missing.'}
        if($retireState.Fail){throw 'Interrupted removal fixture.'}
        $retireState.Deletes++
        if($retireState.Deletes -eq 1){return 'Removed'}
        return 'AlreadyRemoved'
    }.GetNewClosure()
    function Retire([string]$choice,[IO.FileStream]$Pair=$pt){
        & $review {param($b,$f,$p,$r,$c,$a,$q,$x) Invoke-CafeStarterRetirementReview $b $f $p $r $c $a $q $x } $boot $starterFence $Pair $rec $choice $confirm $quiesce $cleanup
    }
    Assert ((Retire Remove) -ceq 'NotApproved' -and -not [IO.File]::Exists($off)) 'Declined modern retirement made changes.'
    $retireState.Consent=$true
    $retireState.Idle=$false
    Assert ((Retire Remove) -ceq 'LocalOffRemovalBusyRemoteUnconfirmed' -and [IO.File]::Exists($off)) 'Busy removal did not durably disable first.'
    $retireState.Idle=$true
    Assert ((Retire Off) -ceq 'LocalOffRemoteUnconfirmed') 'Repeat Off failed to reauthenticate the current paired receipt.'
    $retireState.Fail=$true
    Assert ((Retire Remove) -ceq 'LocalOffRemovalIncompleteRemoteUnconfirmed') 'Interrupted removal claimed success.'
    $retireState.Fail=$false
    Assert ((Retire Remove) -ceq 'LocalOffRemovedRemoteUnconfirmed') 'Modern removal could not resume.'
    Assert ((Retire Remove) -ceq 'LocalOffAlreadyRemovedRemoteUnconfirmed') 'Repeated modern removal was not idempotent.'
    Assert ((Operation $rec $retained Begin $next ('e'*64) $null) -ceq 'NotEnrolledOrOff') 'Retirement enabled automatic updates.'
    Assert ((Hash $p) -ceq $beforePair -and (Hash $receiptPath) -ceq $beforeReceipt) 'Retirement altered pairing or its durable authority.'
    [IO.File]::Delete($off) # Fixture only, to retain prior unrelated stale-pair test.
    $pt.Dispose()
    [IO.File]::WriteAllText($p,'fixture-pair-b',$utf)
    $newPt=Hold $p
    Assert ((Operation $rec $next Recover $null '' $null $newPt) -ceq 'Unavailable') 'Stale pairing receipt reauthorized an update.'
    $next.Exe.Dispose()
    Assert ((Operation $rec $next Inspect $null '' $null $newPt) -ceq 'Unavailable') 'Stale pairing stopped failing closed after helper loss.'
    # Archive after complete retirement only; a simulated earlier cleanup
    # left the exact inert slot proofs. This tests the real DPAPI receipt and
    # same-volume native directory rename.
    $newPt.Dispose()
    [IO.File]::WriteAllText($p,'fixture-pair-a',$utf)
    $archivePair=Hold $p
    $retained.Exe.Dispose()
    $trial.Exe.Dispose()
    foreach($slot in @($retained,$trial,$next)){
        $dir=Join-Path $area ('slots\'+$slot.Version)
        [IO.File]::Delete((Join-Path $dir 'CafeHomeStartBroker.exe'))
        foreach($leaf in @('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','starter-accepted.v1')){
            [IO.File]::WriteAllText((Join-Path $dir $leaf),'retained proof fixture',$utf)
        }
    }
    $used=Join-Path $area 'UsedRequests'
    $attempted=Join-Path $area 'RunAttempts'
    [void][IO.Directory]::CreateDirectory($used)
    [void][IO.Directory]::CreateDirectory($attempted)
    [IO.File]::WriteAllText((Join-Path $used (('a'*43)+'.used')),'consumed',$utf)
    [IO.File]::WriteAllBytes((Join-Path $attempted (('a'*43)+'.attempted')),[byte[]]@(1))
    [IO.File]::WriteAllBytes((Join-Path $used (('b'*43)+'.used')),[byte[]]@())
    [IO.File]::WriteAllText($off,'Disabled locally.',$utf)
    $en=& $review {param($b,$f,$p,$r) Open-CafeStarterUpdateEnrollment $b $f $p $r -ForRetirement} $boot $starterFence $archivePair $rec
    Assert ([bool]$en) 'Retirement archive authority was not recognized.'
    $remoteState=@{Calls=0;Digest=$null;Reply='Unconfirmed'}
    $exchange={param($digest)
        $remoteState.Calls++
        if($remoteState.Digest -and $remoteState.Digest -cne $digest){throw 'Retry changed proof.'}
        $remoteState.Digest=$digest
        return $remoteState.Reply
    }.GetNewClosure()
    $enrollHash=Hash $receiptPath
    $scopeHash='d'*64
    $check=& $review {param($e,$h,$s,$x) Resolve-CafeStarterRemoteRetirementReceipt $e $h $s $x} $en $enrollHash $scopeHash $exchange
    Assert ($check -ceq 'Unconfirmed' -and $remoteState.Calls -eq 1) 'Lost remote reply allowed cleanup.'
    $check=& $review {param($e,$h,$s,$x) Resolve-CafeStarterRemoteRetirementReceipt $e $h $s $x} $en $enrollHash ('f'*64) $exchange
    Assert ($check -ceq 'Unverified' -and $remoteState.Calls -eq 1) 'Changed scoped credential retried retirement.'
    $remoteState.Reply='Acknowledged'
    $check=& $review {param($e,$h,$s,$x) Resolve-CafeStarterRemoteRetirementReceipt $e $h $s $x} $en $enrollHash $scopeHash $exchange
    Assert ($check -ceq 'Acknowledged' -and $remoteState.Calls -eq 2) 'Explicit same-proof acknowledgment was not persisted.'
    $check=& $review {param($e,$h,$s,$x) Resolve-CafeStarterRemoteRetirementReceipt $e $h $s $x} $en $enrollHash '' $exchange
    Assert ($check -ceq 'Acknowledged' -and $remoteState.Calls -eq 2) 'Interrupted local cleanup replayed a confirmed remote retirement.'
    $unknown=Join-Path $area 'owner-file.txt'
    [IO.File]::WriteAllText($unknown,'foreign',$utf)
    $attempt=& $review {param($b,$p,$e) Complete-CafeStarterRetirementArchive $b $p $e {$false} {$true}} $boot $archivePair $en
    Assert ($attempt -ceq 'Incomplete' -and [IO.File]::Exists($unknown) -and -not [IO.File]::Exists((Join-Path $area 'starter-retired.v1'))) 'Unexpected data was archived or deleted.'
    [IO.File]::Delete($unknown)
    $attempt=& $review {param($b,$p,$e) Complete-CafeStarterRetirementArchive $b $p $e {$false} {$true}} $boot $archivePair $en
    Assert ($attempt -ceq 'Incomplete' -and [IO.File]::Exists((Join-Path $area 'starter-retired.v1')) -and [IO.Directory]::Exists($area)) 'Interrupted archive did not retain completion receipt and Off.'
    $changed=Join-Path $area 'slots\2026.12.23.2\runtime-proof.jsonl'
    $original=[IO.File]::ReadAllBytes($changed)
    [IO.File]::AppendAllText($changed,'tamper',$utf)
    $attempt=& $review {param($b,$p,$e) Complete-CafeStarterRetirementArchive $b $p $e {$true} {$true}} $boot $archivePair $en
    Assert ($attempt -ceq 'Incomplete' -and [IO.Directory]::Exists($area)) 'Changed retirement inventory bypassed completion receipt.'
    [IO.File]::WriteAllBytes($changed,$original)
    $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    Assert (-not (& $signIn {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $managed $boot.Record.owner)) 'Incomplete retirement permitted controller replacement.'
    $releaseArchive={$starterFence.Dispose();$rec.Dispose();return $true}.GetNewClosure()
    $attempt=& $review {param($b,$p,$e,$release) Complete-CafeStarterRetirementArchive $b $p $e $release {$true}} $boot $archivePair $en $releaseArchive
    Assert ($attempt -ceq 'Archived' -and -not [IO.Directory]::Exists($area)) ('Exact fully retired root not archived: '+$attempt)
    Assert (& $signIn {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $managed $boot.Record.owner) 'Completed archive still blocks verified controller replacement.'
    Assert (& $review {param($b,$p) Test-CafeCompletedStarterArchive $b $p} $boot $archivePair) 'Repeated removal could not authenticate its archived completion receipt.'
    Assert ((Hash $p) -ceq $beforePair) 'Archive altered the normal pairing.'
    $seedModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
    Assert (& $seedModule {param($m,$r,$o) Test-CafeStarterSeedVacant $m $r $o} $managed $remote $boot.Record.owner) 'Completed archive blocks fresh explicit setup.'
    Assert (-not (& $signIn {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $managed 'S-1-5-21-1-2-3-555')) 'Foreign owner accepted archive.'
    $archiveDir=@([IO.Directory]::EnumerateDirectories((Join-Path $managed 'HomeStarterRetired')))[0]
    $archivePair.Dispose()
    [IO.File]::WriteAllText($p,'fixture-pair-changed',$utf)
    $changedArchivePair=Hold $p
    Assert (-not (& $review {param($b,$p) Test-CafeCompletedStarterArchive $b $p} $boot $changedArchivePair)) 'Changed pairing claimed old retirement.'
    $changedArchivePair.Dispose()
    [IO.File]::WriteAllText($p,'fixture-pair-a',$utf)
    $archivePair=Hold $p
    [IO.File]::Delete((Join-Path $archiveDir 'starter-retired.v1'))
    Assert (-not (& $review {param($b,$p) Test-CafeCompletedStarterArchive $b $p} $boot $archivePair)) 'Missing retirement receipt claimed previously removed.'
    Assert (-not (& $signIn {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $managed $boot.Record.owner)) 'Missing archive proof permitted controller replacement.'
    Assert (-not (& $seedModule {param($m,$r,$o) Test-CafeStarterSeedVacant $m $r $o} $managed $remote $boot.Record.owner)) 'Missing archive proof permitted fresh enrollment.'
    'PASS: separate protected Starter enrollment, Off/unpair/busy/lost-route refusal, retained old bytes, exact synthetic readiness, monotonic rollback and stale-pair refusal. No process, task, live machine state or remote permission changed.'
}finally{
    foreach($h in $handles){$h.Dispose()}
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -ceq $name -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
