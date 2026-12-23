#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterActivation.psm1') -PassThru -Force
$write=& $m {Get-Command Initialize-CafeManagedStarterProofEnrollment}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeActivation-'+[guid]::NewGuid().ToString('N'))
$starter=Join-Path $root 'HomeStarter'
$slots=Join-Path $starter 'slots'
$slot=Join-Path $slots '2026.12.23.2'
$null=[IO.Directory]::CreateDirectory($slot)
$exe=Join-Path $slot 'CafeHomeStartBroker.exe'
[IO.File]::WriteAllBytes($exe,[byte[]](1,2,3))
$h=[IO.FileStream]::new($exe,'Open','Read','Read')
$token=[Security.SecureString]::new()
foreach($c in ('T'*43).ToCharArray()){$token.AppendChar($c)}
$token.MakeReadOnly()
try{
    $core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -PassThru -DisableNameChecking
    $remote=Join-Path $root 'HomeRemote'
    $legacy=Join-Path $remote 'StartBroker'
    $null=[IO.Directory]::CreateDirectory($legacy)
    $tombstone=Join-Path $legacy 'StarterOff'
    $pilot=Join-Path $legacy 'CafeHomeStartBroker.exe'
    [IO.File]::WriteAllText($tombstone,'Disabled locally.')
    [IO.File]::WriteAllText($pilot,'Disposable original')
    $original=(Get-FileHash -LiteralPath $pilot).Hash
    if(-not (& $core {param($r) Test-CafeLegacyStarterBlocksNewSetup $r} $remote)){throw 'Off-but-installed legacy Starter did not block fresh setup.'}
    if(-not [IO.File]::Exists($pilot) -or (Get-FileHash -LiteralPath $pilot).Hash -cne $original){throw 'Eligibility deleted legacy Starter.'}
    [IO.File]::Delete($pilot) # Simulate separate deliberate retirement, fixture only.
    if(& $core {param($r) Test-CafeLegacyStarterBlocksNewSetup $r} $remote){throw 'Retired fixed legacy inventory still blocked distinct setup.'}
    if([IO.File]::ReadAllText($tombstone) -cne 'Disabled locally.'){throw 'Legacy Off barrier was rewritten.'}
    $a=@{Status='VerifiedLocalStarterEnrollmentAuthorized';Root=$starter;Owner='S-1-5-21-1-2-3-1001';Controller=('a'*64);PairTag=('b'*64);Origin='https://fixture.fixture-tailnet.ts.net'}
    $candidate=@{Status='DormantSeedProofVerifiedHeld';Family='Starter';SourceSha=('c'*40);Version='2026.12.23.2';ExeSha=('d'*64);Exe=$h}
    $allow=@{Yes=$false}
    $fresh={$allow.Yes}.GetNewClosure()
    $preflight={param($s,$n) @{Status='NativePrepareVerified'}}
    $live={
        param($s,$n)
        @{Status='ObservedExactStarterReceiverReady';Version=$s.Version;SourceSha=$s.SourceSha;ExeSha=$s.ExeSha;PairTag=$a.PairTag;Nonce=$n;ReadyWithoutStart=$true}
    }.GetNewClosure()
    if((& $write $a $candidate $token $fresh $live) -cne 'NotAuthorized'){throw 'No local consent allowed enrollment.'}
    $allow.Yes=$true
    if((& $write $a $candidate $token $fresh $preflight) -cne 'LiveReceiverNotVerified'){throw 'Preflight authorized real startup.'}
    if(-not [IO.File]::Exists((Join-Path $starter 'starter-scoped.v1')) -or [IO.File]::Exists((Join-Path $starter 'starter-enrollment.v1'))){throw 'Rejected trial did not leave only an inert scoped receipt.'}
    if((& $write $a $candidate $token $fresh $live) -cne 'AlreadyExistsOrOff'){throw 'Uncertain scoped enrollment retried.'}
    # Isolated fixture reset only. Production must recover an uncertain
    # credential through explicit authorized cleanup; never overwrite it.
    [IO.File]::Delete((Join-Path $starter 'starter-scoped.v1'))
    if((& $write $a $candidate $token $fresh $live) -cne 'ProtectedStarterEnrollmentCommitted'){throw 'Exact fixture health could not write active record.'}
    if(-not [IO.Directory]::Exists((Join-Path $starter 'UsedRequests')) -or -not [IO.Directory]::Exists((Join-Path $starter 'RunAttempts'))){throw 'Scoped enrollment did not create the fixed one-use ledgers.'}
    if((& $write $a $candidate $token $fresh $live) -cne 'AlreadyExistsOrOff'){throw 'Existing independent enrollment was overwritten.'}
    'PASS create-only protected Starter enrollment, no consent or preflight activation, and no existing overwrite'
}finally{
    $h.Dispose();$token.Dispose()
    foreach($p in @($exe,(Join-Path $starter 'starter-scoped.v1'),(Join-Path $starter 'starter-enrollment.v1'),(Join-Path $starter 'starter-activation.lock'))){
        if([IO.File]::Exists($p)){[IO.File]::Delete($p)}
    }
    if($tombstone -and [IO.File]::Exists($tombstone)){[IO.File]::Delete($tombstone)}
    if($pilot -and [IO.File]::Exists($pilot)){[IO.File]::Delete($pilot)}
    foreach($d in @($slot,$slots,(Join-Path $starter 'UsedRequests'),(Join-Path $starter 'RunAttempts'),$starter,$legacy,$remote,$root)){
        if([IO.Directory]::Exists($d)){[IO.Directory]::Delete($d)}
    }
}
