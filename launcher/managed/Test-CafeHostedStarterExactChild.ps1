#Requires -Version 5.1
param([Parameter(Mandatory)][string]$FixtureRoot,[Parameter(Mandatory)][string]$OwnerSid,
      [Parameter(Mandatory)][ValidateSet('Success','RejectedTrial')][string]$Scenario)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch') {throw 'Hosted fixture only.'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$local=[Environment]::GetFolderPath('LocalApplicationData')
if($identity.User.Value -cne $OwnerSid -or ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
   $local -notmatch '(?i)\\CafeStTest[a-f0-9]{8}\\AppData\\Local\z' -or -not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){throw 'Expected disposable standard owner.'}
$env:LOCALAPPDATA=$local;$env:USERPROFILE=[Environment]::GetFolderPath('UserProfile');$env:TEMP=Join-Path $local 'Temp';$env:TMP=$env:TEMP
$null=[IO.Directory]::CreateDirectory($env:TEMP)
$cafe=Join-Path $local 'CafeLauncher';if(Test-Path -LiteralPath $cafe){throw 'Nonempty disposable fixture profile.'}
$meta=Get-Content -Raw -LiteralPath (Join-Path $FixtureRoot 'inputs.json')|ConvertFrom-Json
$repo=Join-Path $FixtureRoot 'source';$m=Join-Path $repo 'home-remote\managed';$l=Join-Path $repo 'launcher\managed'
$proof=Import-Module (Join-Path $l 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$review=Import-Module (Join-Path $m 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
$supervisor=Import-Module (Join-Path $m 'CafeManagedGitHubStarterControllerTrial.psm1') -PassThru -DisableNameChecking
$probe=Import-Module (Join-Path $m 'CafeManagedGitHubStarterNativeProbe.psm1') -PassThru -DisableNameChecking
$signin=Import-Module (Join-Path $m 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$heart=Import-Module (Join-Path $m 'CafeManagedGitHubStarterHeartbeat.psm1') -PassThru -DisableNameChecking
$native=Import-Module (Join-Path $repo 'home-remote\start-broker-review\CafeHomeStarterNative.psm1') -PassThru -DisableNameChecking
$utf=[Text.UTF8Encoding]::new($false,$true);Add-Type -AssemblyName System.Security
function Assert([bool]$Condition,[string]$Reason){if(-not $Condition){throw $Reason}}
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function ProtectFixture([string]$Path,$Doc,[byte[]]$Entropy){
    $plain=$utf.GetBytes((ConvertTo-Json -InputObject $Doc -Compress))
    try{[IO.File]::WriteAllBytes($Path,[Security.Cryptography.ProtectedData]::Protect($plain,$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))}
    finally{[Array]::Clear($plain,0,$plain.Length)}
}
$managed=Join-Path $cafe 'Managed';$remote=Join-Path $cafe 'HomeRemote';$root=Join-Path $managed 'HomeStarter'
$entry=Join-Path $managed 'entry';$trust=Join-Path $cafe 'GitHubTrust\Home'
foreach($path in @($root,$remote,$entry,$trust)){[void][IO.Directory]::CreateDirectory($path)}
$pairPath=Join-Path $remote 'Device.json';[IO.File]::WriteAllText($pairPath,'inert disposable pairing fixture; no real credential',$utf);$pairTag=Hash $pairPath
# Exact retained native code reads a current-user protected boot record for its
# controller binding. This inert fixture marker is never executable; a real
# Home controller, Tailscale ownership, or enrollment is NOT claimed here.
$controllerPath=Join-Path $entry 'CafeManagedUpdateHost.exe';[IO.File]::WriteAllText($controllerPath,'inert disposable controller fixture',$utf);$controller=Hash $controllerPath
$verifier=Join-Path $trust 'gh.exe';$trustedRoot=Join-Path $trust 'trusted-root.jsonl'
Copy-Item -LiteralPath (Join-Path $FixtureRoot 'gh.exe') -Destination $verifier
Copy-Item -LiteralPath (Join-Path $FixtureRoot 'trusted-root.jsonl') -Destination $trustedRoot
Assert ((Hash $verifier) -ceq $meta.verifier -and (Hash $trustedRoot) -ceq $meta.root) 'Trust fixture digest mismatch.'
$bootRecord=[ordered]@{schema=2;owner=$OwnerSid;controller=$controller;version='2026.12.23.1';legacy=('a'*64);minimumVersion='2026.12.23.1';source=('b'*40);verifierPath=$verifier;rootPath=$trustedRoot;verifier=$meta.verifier;root=$meta.root}
$ctx=& $signin {Get-CafeHomeSignInJournalContext}
$sealed=& $signin {param($c,$r) Protect-CafeGitHubHomeBootRecord $c $r} $ctx $bootRecord
[IO.File]::WriteAllBytes((Join-Path $managed 'github-home-active.v1'),$sealed)
Import-Certificate -FilePath (Join-Path $FixtureRoot 'relay.cer') -CertStoreLocation 'Cert:\CurrentUser\Root' | Out-Null
$addresses=@([Net.Dns]::GetHostAddresses('starter-fixture.cafe-test.ts.net'))
Assert ($addresses.Count -gt 0 -and @($addresses|Where-Object {$_.ToString() -ne '127.0.0.1'}).Count -eq 0) 'Fixture DNS escaped loopback.'
Write-Output 'PHASE: standard owner and loopback-only fixture trust ready.'
$held=[Collections.Generic.List[IDisposable]]::new();$peers=[Collections.Generic.List[Diagnostics.Process]]::new();$off=Join-Path $root 'StarterOff'
function Hold([string]$Path,[bool]$Write=$false){$f=if($Write){[IO.FileStream]::new($Path,'CreateNew','ReadWrite','None')}else{[IO.FileStream]::new($Path,'Open','Read','Read')};$held.Add($f);return $f}
function Stage($Item,[string]$Label){
    $bits=$Item.coordinates -split '\|';Assert ($bits.Count -eq 5) 'Bad fixture coordinates.'
    $dir=Join-Path $FixtureRoot $Label
    Assert (@([IO.Directory]::EnumerateFileSystemEntries($dir)).Count -eq 3) 'Unclosed artifact inventory.'
    $verified=& $proof {param($b,$d,$v,$r,$vs,$rs)
        $approval=ConvertFrom-CafeStarterPilotApproval ($b -join '|')
        Open-CafeGitHubRuntimeInputs -Family Starter -Version $b[0] -MinimumVersion '2026.12.23.1' -SourceSha $b[1] -ReleaseDirectory $d -VerifierPath $v -TrustedRootPath $r -IndependentVerifierSha256 $vs -IndependentRootSha256 $rs -ApprovedStarterPilot $approval
    } $bits $dir $verifier $trustedRoot $meta.verifier $meta.root
    Assert ($verified.Family -ceq 'Starter' -and $verified.Version -ceq $bits[0] -and $verified.SourceSha -ceq $bits[1]) 'Actual proof rejected.'
    $dest=Join-Path $root ('slots\'+$verified.Version);[void][IO.Directory]::CreateDirectory($dest)
    $files=@{'cafe-starter-runtime.manifest.json'=$verified.ManifestBytes;'cafe-starter-runtime.zip'=$verified.PackageBytes;'runtime-proof.jsonl'=$verified.ProofBytes;'CafeHomeStartBroker.exe'=$verified.Payload['CafeHomeStartBroker.exe']}
    foreach($name in $files.Keys){[IO.File]::WriteAllBytes((Join-Path $dest $name),$files[$name])}
    & $proof {param($d,$r,$b,$v) Write-CafeStarterAcceptedCoordinates $d $r $b $v} $dest $root $bootRecord $verified
    $slot=& $proof {param($r,$v,$b,$s) Open-CafeCommittedStarterRuntimeSlot $r $v '2026.12.23.1' $b $s} $root $verified.Version $bootRecord $verified.SourceSha
    Assert ($slot -and $slot.Status -ceq 'RetainedStarterProofVerifiedHeld' -and $slot.Version -ceq $verified.Version -and $slot.Handles.Count -eq 5) 'Retained exact proof refused.'
    foreach($handle in $slot.Handles){$held.Add($handle)}
    return $slot
}
function StartPeer($Slot,[string]$Mode='--listen'){
    $i=[Diagnostics.ProcessStartInfo]::new($Slot.Exe.Name,$Mode);$i.UseShellExecute=$false;$i.CreateNoWindow=$true;$i.WorkingDirectory=[IO.Path]::GetDirectoryName($Slot.Exe.Name)
    $p=[Diagnostics.Process]::Start($i);$peers.Add($p);return $p
}
function CheckHeartbeat($Slot,$Peer){
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do{
        if($Peer.HasExited){throw ('Exact native listener exited: '+$Peer.ExitCode)}
        $h=& $heart {param($c,$v,$s) Read-CafeStarterHeartbeat $c $v $s} $hctx $Slot.Version $Slot.ExeSha
        if($h -and $h.pid -eq $Peer.Id){return}
        Start-Sleep -Milliseconds 300
    }while($timer.Elapsed.TotalSeconds -lt 45)
    throw 'Exact native listener heartbeat not observed.'
}
function Review([string]$Operation,$Old,$New,[string]$Nonce,$Health){& $review {param($b,$f,$p,$r,$o,$op,$n,$x,$h) Invoke-CafeGitHubStarterSelectionReview $b $f $p $r $o $op $n $x $h} $boot $fence $pair $receipt $Old $Operation $New $Nonce $Health}
try{
    $phase='exact-proof'
    $old=Stage $meta.baseline 'baseline';$new=Stage $meta.candidate 'candidate'
    Assert ([version]$old.Version -lt [version]$new.Version -and $old.ExeSha -cne $new.ExeSha) 'Candidate not distinct and newer.'
    Write-Output 'PHASE: both exact hosted build proofs and retained bytes verified.'
    $phase='pre-enrollment-native-guard'
    $unapproved=StartPeer $new;Assert ($unapproved.WaitForExit(25000) -and $unapproved.ExitCode -ne 0) 'Candidate listened without local enrollment.'
    $phase='synthetic-receipt'
    $receiptPath=Join-Path $root 'starter-enrollment.v1';$record=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$OwnerSid;controller=$controller;pairTag=$pairTag;protocol='VerifiedHomeStarterHostV1';version=$old.Version;source=$old.SourceSha;seedSha=$old.ExeSha}
    $entropy=& $review {param($r,$o,$c,$p) ,(Get-CafeStarterEnrollmentEntropy $r $o $c $p)} $root $OwnerSid $controller $pairTag
    ProtectFixture $receiptPath $record $entropy
    $scope=[ordered]@{schema=1;scope='CafeGitHubHomeStarterScoped';owner=$OwnerSid;controller=$controller;pairTag=$pairTag;origin='https://starter-fixture.cafe-test.ts.net:18443';token=('z'*43)}
    $scopePath=Join-Path $root 'starter-scoped.v1';ProtectFixture $scopePath $scope ($utf.GetBytes(('CafeGitHubStarterScoped-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$OwnerSid,$controller,$pairTag)))
    $receiptHash=Hash $receiptPath;$scopeHash=Hash $scopePath
    $handoff=Hold (Join-Path $managed 'github-home-handoff.lock') $true;$fence=Hold (Join-Path $root 'starter-update.lock') $true;$pair=Hold $pairPath;$receipt=Hold $receiptPath
    $boot=@{Status='BootRuntimeVerifiedHeld';HandoffLock=$handoff;Record=$bootRecord;StillOwnsRoute={$true};StarterCanChange={$true}}
    $id=& $native {Get-CafeStarterCurrentIdentity};$bs=& $native {param($i) Get-CafeStarterBootScope $i} $id
    $hctx=@{Root=$root;Owner=$OwnerSid;Controller=$controller;PairTag=$pairTag;Boot=$bs;Logon=$id.Logon;Session=$id.Session}
    $phase='baseline-listener'
    $guard=StartPeer $new '--unknown';Assert ($guard.WaitForExit(5000) -and $guard.ExitCode -eq 64) 'Unknown native opcode accepted.'
    $baselinePeer=StartPeer $old;CheckHeartbeat $old $baselinePeer
    $unselected=StartPeer $new;Assert ($unselected.WaitForExit(25000) -and $unselected.ExitCode -ne 0) 'Unselected candidate listened.';CheckHeartbeat $old $baselinePeer
    $duplicate=StartPeer $old;Assert ($duplicate.WaitForExit(25000) -and $duplicate.ExitCode -ne 0) 'Duplicate receiver acquired loop.';CheckHeartbeat $old $baselinePeer
    Write-Output 'PHASE: baseline heartbeat and exclusive receiver verified.'
    # Real controller trial sequencing/DPAPI selection is under test, with
    # fixture-only local authority and launch callbacks. Never impersonate a
    # production controller or create real Home/Starter scheduled tasks.
    $phase='controller-adapter-and-native-trial'
    $nativeTrial=& $probe {Get-Command Invoke-CafeHeldStarterNativeTrial}
    $startPeerCmd=$ExecutionContext.InvokeCommand.GetCommand('StartPeer',[Management.Automation.CommandTypes]::Function)
    $reject=Join-Path $FixtureRoot 'relay-control\reject';$facts=@{SpawnInitiated=$false;Terminated=$false;Ready=$null;Restored=$null;Parked=$false}
    $free={
        $lock=$null
        try{$lock=[IO.FileStream]::new((Join-Path $root 'starter-loop.lock'),'Open','ReadWrite','None');return [CafeBootstrapIdentity]::SingleRegular($lock.SafeFileHandle)}
        catch{return $false}finally{if($lock){$lock.Dispose()}}
    }.GetNewClosure()
    $check={param($b,$a,$n) if(-not [IO.File]::Exists($off)){'Eligible'}}.GetNewClosure()
    $park={param($a,$nonce) if($baselinePeer.WaitForExit(25000) -and (& $free)){$facts.Parked=$true;'ExclusiveRetainedParked'}}.GetNewClosure()
    $start={
        param($candidate,$nonce)
        if($Scenario -ceq 'RejectedTrial'){[IO.File]::WriteAllText($reject,'reject')}
        $tracking=@{SpawnInitiated=$false;Terminated=$false}
        $observed=& $nativeTrial $candidate $nonce {-not [IO.File]::Exists($off)}.GetNewClosure() $pairTag $tracking
        $facts.SpawnInitiated=$tracking.SpawnInitiated;$facts.Terminated=$tracking.Terminated;$facts.Ready=$observed
        if($observed){return @{Status='ExactTrialStarted';Ready=$observed}}
        return @{Status='ExactTrialUnavailable';ProvenNotRunning=[bool]$tracking.Terminated}
    }.GetNewClosure()
    $health={
        param($candidate,$peer,$nonce)
        if($peer.Ready -and $peer.Ready.Nonce -ceq $nonce -and $facts.Parked -and (& $free)){
            $peer.Ready.Status='ObservedExactStarterReady';$peer.Ready.PreviousReleased=$true;return $peer.Ready
        }
    }.GetNewClosure()
    $stop={param($candidate,$peer,$nonce) if($facts.Terminated -and (& $free)){'ExactTrialStopped'}}.GetNewClosure()
    $restore={param($retained) if([IO.File]::Exists($reject)){[IO.File]::Delete($reject)};$facts.Restored=& $startPeerCmd $retained}.GetNewClosure()
    $decision=& $supervisor {param($b,$f,$p,$r,$a,$c,$n) Invoke-CafeManagedStarterControllerTrial $b $f $p $r $a $c $n} $boot $fence $pair $receipt $old $new @{Check=$check;Park=$park;Start=$start;Health=$health;Stop=$stop;Restore=$restore}
    Assert ($facts.Parked -and $facts.SpawnInitiated -and $facts.Terminated) 'Candidate did not provide exact known-exit evidence.'
    if($Scenario -ceq 'RejectedTrial'){
        $phase='known-exit-rollback'
        Assert ($decision -ceq 'RetainedSelectionUnchanged' -and -not $facts.Ready -and $facts.Restored -and [IO.File]::Exists((Join-Path $FixtureRoot 'relay-control\rejected-once'))) 'Rejected real fixture relay trial did not roll back.'
        $after=Review Inspect $old $null '' $null;Assert ($after.Active -ceq $old.Version -and $after.High -ceq $new.Version -and -not $after.Pending) 'Rollback lowered version floor or left journal pending.'
        $retainedPeer=$facts.Restored;CheckHeartbeat $old $retainedPeer
        Write-Output 'PHASE: exact failed native trial rolled back and retained listener recovered.'
    }else{
        $phase='candidate-confirmed-listener'
        Assert ($decision -ceq 'StarterUpdateVerified' -and $facts.Ready -and $facts.Ready.ReadyWithoutStart -and $facts.Ready.ExeSha -ceq $new.ExeSha -and -not $facts.Restored) 'Exact native trial nonce or protected confirmation failed.'
        $after=Review Inspect $new $null '' $null;Assert ($after.Active -ceq $new.Version -and $after.High -ceq $new.Version -and -not $after.Pending) 'Confirmed exact candidate missing.'
        $retainedPeer=StartPeer $new;CheckHeartbeat $new $retainedPeer
        $duplicate2=StartPeer $new;Assert ($duplicate2.WaitForExit(25000) -and $duplicate2.ExitCode -ne 0) 'Updated duplicate acquired loop.';CheckHeartbeat $new $retainedPeer
        Write-Output 'PHASE: exact higher version nonce confirmed and fresh heartbeat verified.'
    }
    $phase='scope-and-off';Assert ((Hash $pairPath) -ceq $pairTag -and (Hash $receiptPath) -ceq $receiptHash -and (Hash $scopePath) -ceq $scopeHash) 'Fixture pairing or scoped consent changed.'
    [IO.File]::WriteAllText($off,'disposable owner stopped',$utf);Assert ($retainedPeer.WaitForExit(25000)) 'Off did not stop exact listener.'
    $blocked=StartPeer $old;Assert ($blocked.WaitForExit(15000) -and $blocked.ExitCode -ne 0) 'Off allowed a retained start.'
    Write-Output ('PASS: exact native Starter '+$Scenario+' fixture.')
}catch{
    Write-Output ('FAIL: '+$phase+' '+$_.Exception.GetType().Name)
    throw 'Disposable exact native fixture failed at its reported phase.'
}finally{
    if(-not [IO.File]::Exists($off)){[IO.File]::WriteAllText($off,'disposable cleanup',$utf)}
    foreach($p in $peers){try{if(-not $p.HasExited){$null=$p.WaitForExit(8000)};if(-not $p.HasExited){$p.Kill();$null=$p.WaitForExit(2000)}}finally{$p.Dispose()}}
    foreach($f in $held){$f.Dispose()}
}
