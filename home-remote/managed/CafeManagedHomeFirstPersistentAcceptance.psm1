#Requires -Version 5.1
# Source-only first-setup persistent acceptance journal. Not connected to
# any production installer, controller, dashboard or activation authority.
# The independently authenticated setup must eventually supply native,
# owner-bound observations and the existing exact route/start adapters.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -PassThru -DisableNameChecking

function New-CafeHomeFirstPersistentContext([string]$Root,[IO.FileStream]$Lock,[Collections.IDictionary]$Identity){
    $r=& $script:Core {param($p) Get-CafeManagedRoot $p} $Root
    $lockPath=Join-Path $r 'github-home-first-persistent.lock'
    & $script:Core {param($p) Assert-CafeManagedPath $p} $lockPath
    if(-not $Lock.CanWrite -or $Lock.SafeFileHandle.IsClosed -or $Lock.Name -ine $lockPath){throw 'Missing exact first-persistent journal lock.'}
    try{
        $other=[IO.FileStream]::new($lockPath,'Open','Read','ReadWrite')
        $other.Dispose();throw 'First-persistent journal lock is not exclusive.'
    }catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
    $fields=@('owner','version','source','pairSha256','controllerSha256','agentSha256','legacyAgentSha256','legacyRouteSha256','managedRouteSha256','committedBootSha256','routeJournalSha256','acceptanceNonce','session')
    if($Identity.Count -ne $fields.Count){throw 'Unknown first-persistent identity fields.'}
    foreach($field in $fields){if($field -cnotin @($Identity.Keys)){throw 'Incomplete first-persistent identity.'}}
    if($Identity.owner -isnot [string] -or $Identity.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Identity.source -isnot [string] -or $Identity.source -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Identity.acceptanceNonce -isnot [string] -or $Identity.acceptanceNonce -cnotmatch '\A[a-f0-9]{64}\z' -or $Identity.version -isnot [string] -or $Identity.session -isnot [int] -or $Identity.session -le 0){throw 'Invalid owner/version/session identity.'}
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Identity.version
    foreach($field in @($fields|Where-Object {$_ -clike '*Sha256'})){
        if($Identity[$field] -isnot [string] -or $Identity[$field] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing exact first-persistent identity digest.'}
    }
    if($Identity.legacyRouteSha256 -ceq $Identity.managedRouteSha256){throw 'Expected distinct managed and legacy route.'}
    $canonical=[ordered]@{};foreach($field in $fields){$canonical[$field]=$Identity[$field]}
    $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} ($script:Utf8.GetBytes((ConvertTo-Json -InputObject $canonical -Compress)))
    $file=Join-Path $r 'github-home-first-persistent.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $file
    $anchorFile=Join-Path $r 'github-home-first-persistent.anchor.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $anchorFile
    @{Root=$r;File=$file;AnchorFile=$anchorFile;AnchorEntropy=$script:Utf8.GetBytes('CafeHomeFirstPersistentAnchor-v1|'+$r.ToUpperInvariant()+'|'+$digest);Lock=$Lock;Identity=$canonical;IdentityDigest=$digest;Entropy=$script:Utf8.GetBytes('CafeHomeFirstPersistent-v1|'+$r.ToUpperInvariant()+'|'+$digest)}
}
function New-CafeHomeFirstPersistentAnchorSeed($Context){
    # Only the future independently authenticated first-switch commit may
    # materialize this one-time seed alongside its exact committed boot receipt.
    # Ordinary initialization never creates or recreates it.
    if([IO.File]::Exists($Context.AnchorFile) -or [IO.File]::Exists($Context.File)){throw 'First-persistent seed is create-only.'}
    $s=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAnchor';identity=$Context.IdentityDigest;nonce=$Context.Identity.acceptanceNonce;sequence=0;journalDigest=''}
    return ,(Protect-CafeHomeFirstPersistentAnchor $Context $s)
}
function Protect-CafeHomeFirstPersistentAnchor($Context,$State){
    Add-Type -AssemblyName System.Security
    $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $State -Compress))
    try{return ,([Security.Cryptography.ProtectedData]::Protect($clear,$Context.AnchorEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))}
    finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Read-CafeHomeFirstPersistentAnchor($Context){
    if(-not $Context.Lock.CanWrite -or $Context.Lock.SafeFileHandle.IsClosed){throw 'Lost first-persistent journal lease.'}
    if(-not [IO.File]::Exists($Context.AnchorFile)){throw 'Committed boot acceptance marker is missing; explicit recovery required.'}
    Add-Type -AssemblyName System.Security
    $bytes=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $Context.AnchorFile
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$Context.AnchorEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf8.GetString($clear);$d=$raw|ConvertFrom-Json
        $s=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAnchor';identity=[string]$d.identity;nonce=[string]$d.nonce;sequence=[int]$d.sequence;journalDigest=[string]$d.journalDigest}
        if((ConvertTo-Json -InputObject $s -Compress) -cne $raw -or $s.identity -cne $Context.IdentityDigest -or $s.nonce -cne $Context.Identity.acceptanceNonce -or $s.sequence -lt 0 -or
           ($s.sequence -eq 0 -and $s.journalDigest) -or ($s.sequence -gt 0 -and $s.journalDigest -cnotmatch '\A[a-f0-9]{64}\z')){throw 'Invalid committed first-persistent monotonic marker.'}
        [pscustomobject]@{State=$s;Digest=(& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes)}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Advance-CafeHomeFirstPersistentAnchor($Context,$Prior,[int]$Sequence,[string]$Digest){
    if($Sequence -ne $Prior.State.sequence+1 -or $Digest -cnotmatch '\A[a-f0-9]{64}\z'){throw 'First-persistent sequence is not monotonic.'}
    $after=Read-CafeHomeFirstPersistentAnchor $Context
    if($after.Digest -cne $Prior.Digest){throw 'Monotonic marker changed.'}
    $next=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAnchor';identity=$Context.IdentityDigest;nonce=$Context.Identity.acceptanceNonce;sequence=$Sequence;journalDigest=$Digest}
    $sealed=Protect-CafeHomeFirstPersistentAnchor $Context $next
    $path=Join-Path $Context.Root ('.home-first-anchor-'+[Guid]::NewGuid().ToString('N'))
    $f=[IO.FileStream]::new($path,'CreateNew','Write','None')
    try{
        try{$f.Write($sealed,0,$sealed.Length);$f.Flush($true)}finally{$f.Dispose()}
        & $script:Core {param($p) Assert-CafeManagedPath $p} $Context.AnchorFile
        if((Read-CafeHomeFirstPersistentAnchor $Context).Digest -cne $Prior.Digest){throw 'Monotonic marker CAS failed.'}
        [IO.File]::Replace($path,$Context.AnchorFile,[NullString]::Value)
    }finally{if([IO.File]::Exists($path)){[IO.File]::Delete($path)}}
}
function Assert-CafeHomeFirstPersistentState($Context,$State){
    $sequenceByPhase=@{Prepared=@(1);ManagedStartClaimed=@(2);ManagedStartArmed=@(3);ManagedStartSubmitted=@(4);ManagedConfirmed=@(5);RollbackClaimed=@(4,5);LegacyRouteRestored=@(5,6);LegacyStartClaimed=@(6,7);LegacyStartArmed=@(7,8);LegacyStartSubmitted=@(8,9);LegacyConfirmed=@(9,10);RetireClaimed=@(10,11);LegacyRestored=@(11,12)}
    $phases=@('Prepared','ManagedStartClaimed','ManagedStartArmed','ManagedStartSubmitted','ManagedConfirmed','RollbackClaimed','LegacyRouteRestored','LegacyStartClaimed','LegacyStartArmed','LegacyStartSubmitted','LegacyConfirmed','RetireClaimed','LegacyRestored')
    if($State.schema -isnot [int] -or $State.schema -ne 1 -or $State.scope -cne 'CafeHomeFirstPersistentAcceptance' -or
       $State.identity -cne $Context.IdentityDigest -or $State.nonce -cne $Context.Identity.acceptanceNonce -or $State.sequence -isnot [int] -or $State.sequence -lt 1 -or $State.phase -cnotin $phases -or $State.sequence -notin $sequenceByPhase[$State.phase]){throw 'Invalid first-persistent journal identity or phase.'}
    foreach($name in @('created','changed','managedRequest','legacyRequest')){if($State[$name] -isnot [long] -or $State[$name] -lt 0){throw 'Invalid first-persistent timestamp.'}}
    if($State.created -le 0 -or $State.changed -lt $State.created -or
       ($State.phase -cin @('Prepared','ManagedStartClaimed') -and ($State.managedRequest -ne 0 -or $State.legacyRequest -ne 0)) -or
       ($State.phase -cnotin @('Prepared','ManagedStartClaimed') -and ($State.managedRequest -lt $State.created -or $State.managedRequest -gt $State.changed)) -or
       ($State.phase -cin @('LegacyStartArmed','LegacyStartSubmitted','LegacyConfirmed','RetireClaimed','LegacyRestored') -and ($State.legacyRequest -lt $State.managedRequest -or $State.legacyRequest -gt $State.changed)) -or
       ($State.phase -cnotin @('LegacyStartArmed','LegacyStartSubmitted','LegacyConfirmed','RetireClaimed','LegacyRestored') -and $State.legacyRequest -ne 0)){throw 'Inconsistent first-persistent journal chronology.'}
}
function Read-CafeHomeFirstPersistentJournal($Context){
    if(-not $Context.Lock.CanWrite -or $Context.Lock.SafeFileHandle.IsClosed){throw 'Lost first-persistent journal lease.'}
    $anchor=Read-CafeHomeFirstPersistentAnchor $Context
    if(-not [IO.File]::Exists($Context.File)){
        if($anchor.State.sequence -ne 0){throw 'Initialized first-persistent journal missing; explicit recovery required.'}
        return
    }
    Add-Type -AssemblyName System.Security
    $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $Context.File
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf8.GetString($clear);$d=$raw|ConvertFrom-Json
        $s=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAcceptance';identity=[string]$d.identity;nonce=[string]$d.nonce;phase=[string]$d.phase;sequence=[int]$d.sequence
          created=[long]$d.created;changed=[long]$d.changed;managedRequest=[long]$d.managedRequest;legacyRequest=[long]$d.legacyRequest}
        if((ConvertTo-Json -InputObject $s -Compress) -cne $raw){throw 'Noncanonical first-persistent journal.'}
        Assert-CafeHomeFirstPersistentState $Context $s
        $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} $sealed
        if($anchor.State.sequence -ne $s.sequence -or $anchor.State.journalDigest -cne $digest){throw 'First-persistent journal and committed monotonic marker disagree; explicit recovery required.'}
        [pscustomobject]@{State=$s;Digest=$digest}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Write-CafeHomeFirstPersistentJournal($Context,$State,[string]$ExpectedBeforeDigest){
    if(-not $Context.Lock.CanWrite -or $Context.Lock.SafeFileHandle.IsClosed){throw 'Lost first-persistent journal lease.'}
    Assert-CafeHomeFirstPersistentState $Context $State
    Add-Type -AssemblyName System.Security
    $current=Read-CafeHomeFirstPersistentJournal $Context
    $priorAnchor=Read-CafeHomeFirstPersistentAnchor $Context
    if($State.sequence -ne $priorAnchor.State.sequence+1){throw 'First-persistent transition is not monotonic.'}
    if(($current -and $current.Digest -cne $ExpectedBeforeDigest) -or (-not $current -and $ExpectedBeforeDigest)){throw 'First-persistent journal changed; refuse replay.'}
    $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $State -Compress))
    try{$sealed=[Security.Cryptography.ProtectedData]::Protect($clear,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    finally{[Array]::Clear($clear,0,$clear.Length)}
    $temp=Join-Path $Context.Root ('.home-first-persistent-'+[Guid]::NewGuid().ToString('N'))
    $f=[IO.FileStream]::new($temp,'CreateNew','Write','None')
    try{
        try{$f.Write($sealed,0,$sealed.Length);$f.Flush($true)}finally{$f.Dispose()}
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Context.File
        # The exclusive first-persistent lease serializes cooperative writers.
        # Recheck exact prior encrypted bytes immediately before replacement.
        $again=Read-CafeHomeFirstPersistentJournal $Context
        if(($again -and $again.Digest -cne $ExpectedBeforeDigest) -or (-not $again -and $ExpectedBeforeDigest)){throw 'Journal compare-and-set failed.'}
        if($ExpectedBeforeDigest){[IO.File]::Replace($temp,$Context.File,[NullString]::Value)}
        else{[IO.File]::Move($temp,$Context.File)}
        $newDigest=& $script:Core {param($b) Get-CafeManagedSHA $b} $sealed
        Advance-CafeHomeFirstPersistentAnchor $Context $priorAnchor $State.sequence $newDigest
        $null=Read-CafeHomeFirstPersistentJournal $Context
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function Initialize-CafeHomeFirstPersistentJournal($Context,[long]$Now){
    if($Now -le 0 -or (Read-CafeHomeFirstPersistentJournal $Context)){throw 'Existing first-persistent acceptance needs review; never retry blindly.'}
    $s=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAcceptance';identity=$Context.IdentityDigest;nonce=$Context.Identity.acceptanceNonce;phase='Prepared';sequence=1
        created=[long]$Now;changed=[long]$Now;managedRequest=[long]0;legacyRequest=[long]0}
    Write-CafeHomeFirstPersistentJournal $Context $s ''
}
function Test-CafeHomeFirstPersistentRoute($Context,$Observed,[ValidateSet('Managed','Legacy')][string]$Mode,[switch]$Retired){
    try{
        $id=$Context.Identity
        if($Observed.AcceptanceNonce -cne $id.acceptanceNonce -or $Observed.PairSha256 -cne $id.pairSha256 -or $Observed.OwnerSid -cne $id.owner -or $Observed.Session -isnot [int] -or $Observed.Session -ne $id.session -or
           $Observed.ControllerSha256 -cne $id.controllerSha256 -or $Observed.RouteSha256 -cne $(if($Mode -ceq 'Managed'){$id.managedRouteSha256}else{$id.legacyRouteSha256}) -or
           $Observed.ExactRouteVerified -isnot [bool] -or -not $Observed.ExactRouteVerified -or
           $Observed.LegacyRestoreAvailable -isnot [bool] -or -not $Observed.LegacyRestoreAvailable){return $false}
        if($Retired){
            return ($Observed.ActiveReceiptPresent -is [bool] -and -not $Observed.ActiveReceiptPresent -and $Observed.RouteJournalPresent -is [bool] -and -not $Observed.RouteJournalPresent -and
               $Observed.RetainedBootSha256 -ceq $id.committedBootSha256 -and $Observed.RetainedRouteJournalSha256 -ceq $id.routeJournalSha256)
        }
        return ($Observed.ActiveReceiptPresent -is [bool] -and $Observed.ActiveReceiptPresent -and $Observed.RouteJournalPresent -is [bool] -and $Observed.RouteJournalPresent -and $Observed.ActiveReceiptSha256 -ceq $id.committedBootSha256 -and
            $Observed.RouteJournalSha256 -ceq $id.routeJournalSha256)
    }catch{return $false}
}
function Test-CafeHomeFirstPersistentService($Context,$Observed,[ValidateSet('Managed','Legacy')][string]$Mode,[long]$Requested,[long]$Now,[switch]$Retired){
    try{
        $id=$Context.Identity;$s=$Observed.Status
        if(-not (Test-CafeHomeFirstPersistentRoute $Context $Observed $Mode -Retired:$Retired) -or
           $Requested -le 0 -or $Now -lt $Requested -or $s.version -ne 1 -or $s.ready -isnot [bool] -or -not $s.ready -or $s.connection -cne 'online' -or
           $s.pid -isnot [int] -or $s.pid -le 0 -or $s.started -isnot [long] -or $s.lastPoll -isnot [long] -or $s.updated -isnot [long] -or
           $s.started -lt $Requested -or $s.lastPoll -lt $s.started -or $s.updated -lt $s.lastPoll -or $s.updated -gt $Now -or
           $s.lastPoll -lt ($Now-[TimeSpan]::FromSeconds(12).Ticks) -or $s.updated -lt ($Now-[TimeSpan]::FromSeconds(8).Ticks) -or
           $Observed.AgentOwnerSid -cne $id.owner -or $Observed.AgentSession -isnot [int] -or $Observed.AgentSession -ne $id.session -or $Observed.AgentPid -isnot [int] -or $Observed.AgentPid -ne $s.pid -or $Observed.AgentStarted -isnot [long] -or $Observed.AgentStarted -ne $s.started -or
           $Observed.NativeProcessVerified -isnot [bool] -or -not $Observed.NativeProcessVerified){return $false}
        if($Mode -ceq 'Managed'){
            return ($Observed.ManagedSlotVerified -is [bool] -and $Observed.ManagedSlotVerified -and $Observed.ManagedShortcutVerified -is [bool] -and $Observed.ManagedShortcutVerified -and $Observed.AgentSha256 -ceq $id.agentSha256 -and
                    $s.packageBuild -ceq $id.agentSha256.Substring(0,12) -and $s.paused -is [bool] -and -not $s.paused -and $s.advancedBusy -is [bool] -and -not $s.advancedBusy -and $Observed.ControllerPid -is [int] -and $Observed.ControllerPid -gt 0 -and
                    $Observed.ManagedControllerCount -is [int] -and $Observed.ManagedControllerCount -eq 1 -and $Observed.AgentParentPid -is [int] -and $Observed.AgentParentPid -eq $Observed.ControllerPid)
        }
        return ($Observed.AgentSha256 -ceq $id.legacyAgentSha256 -and $Observed.ManagedCandidateAbsent -is [bool] -and $Observed.ManagedCandidateAbsent)
    }catch{return $false}
}
function Test-CafeHomeFirstPersistentIdleAbsent($Context,$Observed,[ValidateSet('Managed','Legacy')][string]$Mode){
    return ((Test-CafeHomeFirstPersistentRoute $Context $Observed $Mode) -and $Observed.Idle -is [bool] -and $Observed.Idle -and
         $Observed.ManagedCandidateAbsent -is [bool] -and $Observed.ManagedCandidateAbsent -and $Observed.LegacyWorkerAbsent -is [bool] -and $Observed.LegacyWorkerAbsent)
}
function Set-CafeHomeFirstPersistentPhase($Context,$Current,[string]$Phase,[long]$Now,[long]$ActualRequest=0){
    if($Now -lt $Current.State.changed){throw 'First-persistent clock moved backward.'}
    $s=[ordered]@{};foreach($key in $Current.State.Keys){$s[$key]=$Current.State[$key]}
    $s.phase=$Phase;$s.changed=[long]$Now;$s.sequence=[int]($s.sequence+1)
    if($Phase -ceq 'ManagedStartArmed'){$s.managedRequest=[long]$Now}
    if($Phase -ceq 'LegacyStartArmed'){$s.legacyRequest=[long]$Now}
    if($Phase -ceq 'ManagedStartSubmitted'){
        if($ActualRequest -lt $s.managedRequest -or $ActualRequest -gt $Now){throw 'Invalid actual managed scheduler request timestamp.'}
        $s.managedRequest=$ActualRequest
    }
    if($Phase -ceq 'LegacyStartSubmitted'){
        if($ActualRequest -lt $s.legacyRequest -or $ActualRequest -gt $Now){throw 'Invalid actual legacy scheduler request timestamp.'}
        $s.legacyRequest=$ActualRequest
    }
    Write-CafeHomeFirstPersistentJournal $Context $s $Current.Digest
}
function Confirm-CafeHomeFirstPersistentClaim($Context,$Original,[string]$ExpectedPhase){
    $claimed=Read-CafeHomeFirstPersistentJournal $Context
    if(-not $claimed -or $claimed.State.phase -cne $ExpectedPhase -or $claimed.State.nonce -cne $Original.State.nonce -or $claimed.State.managedRequest -ne $Original.State.managedRequest -or $claimed.State.legacyRequest -ne $Original.State.legacyRequest){throw 'First-persistent claim changed during native action.'}
    return $claimed
}
function Get-CafeFirstPersistentFreshClock($Local,[long]$Before){
    $fresh=& $Local.Clock
    if($fresh -isnot [long] -or $fresh -lt $Before){throw 'Persistent acceptance clock was not fresh.'}
    return $fresh
}
function Read-CafeFirstPersistentTimedObservation($Local,[IO.FileStream]$Fence,[long]$Floor){
    $before=Get-CafeFirstPersistentFreshClock $Local $Floor
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $value=& $Local.Observe $Fence
    $after=Get-CafeFirstPersistentFreshClock $Local $before
    if($timer.Elapsed.TotalSeconds -gt 10 -or $after-$before -gt [TimeSpan]::FromSeconds(10).Ticks){throw 'Native observation exceeded its bound.'}
    return [pscustomobject]@{Value=$value;Now=$after}
}
function Invoke-CafeFirstPersistentTimedSubmission($Local,[scriptblock]$Submit,[IO.FileStream]$Fence,$Identity,[long]$Floor){
    # Native adapter is responsible for its own bounded request and reports
    # the actual UTC tick at the scheduler submission (not a ready claim).
    $before=Get-CafeFirstPersistentFreshClock $Local $Floor
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $result=& $Submit $Fence $Identity $before
    $after=Get-CafeFirstPersistentFreshClock $Local $before
    if($timer.Elapsed.TotalSeconds -gt 15 -or $after-$before -gt [TimeSpan]::FromSeconds(15).Ticks){throw 'Native submission exceeded its bound.'}
    return [pscustomobject]@{Result=$result;Before=$before;Now=$after}
}
function Test-CafeFirstPersistentRequestReceipt($Submission,[string]$ExpectedStatus){
    try{
        $r=$Submission.Result
        return ($r.Status -ceq $ExpectedStatus -and $r.RequestedUtcTicks -is [long] -and
                $r.RequestedUtcTicks -ge $Submission.Before -and $r.RequestedUtcTicks -le $Submission.Now)
    }catch{return $false}
}
function Invoke-CafeHomeFirstPersistentStep($Context,[hashtable]$Local,[ValidateSet('Start','ObserveManaged','Restore','RestartLegacy','ObserveLegacy','Retire')][string]$Action,[long]$Now){
    # Separate first-persistent lease serializes journal writers. All actual
    # observations, claims, rechecks and submissions use the common Cafe fence.
    $fence=& $script:Supervisor {param($r) Enter-CafeManagedActivityFence -Root $r} $Context.Root
    if(-not $fence){return 'FirstPersistentDeferred'}
    try{return Invoke-CafeHomeFirstPersistentHeldStep $Context $Local $Action $Now $fence}
    finally{$fence.Dispose()}
}
function Invoke-CafeHomeFirstPersistentHeldStep($Context,[hashtable]$Local,[string]$Action,[long]$Now,[IO.FileStream]$Fence){
    # Private trusted-adapter contract only. No network/download-provided
    # callbacks, process evidence or claims. Durable claim PRECEDES each native
    # side effect; interrupted/uncertain claims are not replayable.
    $keys=@('Observe','Clock','StartManaged','RestoreLegacyRoute','RequestLegacyRestart','RetireExactReceipt')
    if($Local.Count -ne $keys.Count){throw 'Invalid first-persistent native adapter.'}
    foreach($key in $keys){if($key -cnotin @($Local.Keys) -or $Local[$key] -isnot [scriptblock]){throw 'Incomplete native adapter.'}}
    $current=Read-CafeHomeFirstPersistentJournal $Context
    if(-not $current){return 'FirstPersistentJournalRequired'}
    $phase=$current.State.phase
    $required=@{Start=@('Prepared');ObserveManaged=@('ManagedStartSubmitted');Restore=@('ManagedStartArmed','ManagedStartSubmitted');RestartLegacy=@('LegacyRouteRestored');ObserveLegacy=@('LegacyStartSubmitted');Retire=@('LegacyConfirmed')}
    if($phase -cnotin $required[$Action]){return 'FirstPersistentNeedsReview'}
    try{
        # Never use a timestamp from before the activity fence or from before
        # the health observation when checking a polling freshness or deadline.
        $heldNow=Get-CafeFirstPersistentFreshClock $Local $Now
        if($heldNow -lt $current.State.changed){return 'FirstPersistentNeedsReview'}
        $sample=Read-CafeFirstPersistentTimedObservation $Local $Fence $heldNow
        $obs=$sample.Value;$Now=$sample.Now
    }catch{return 'FirstPersistentDeferred'}
    try{
        switch -CaseSensitive ($Action){
            'Start' {
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $obs Managed)){return 'FirstPersistentDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'ManagedStartClaimed' $Now
                $again=Read-CafeFirstPersistentTimedObservation $Local $Fence $Now
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $again.Value Managed)){return 'FirstPersistentNeedsReview'}
                $claim=Confirm-CafeHomeFirstPersistentClaim $Context $current 'ManagedStartClaimed'
                Set-CafeHomeFirstPersistentPhase $Context $claim 'ManagedStartArmed' $again.Now
                $armed=Read-CafeHomeFirstPersistentJournal $Context
                if($armed.State.phase -cne 'ManagedStartArmed' -or $armed.State.nonce -cne $current.State.nonce -or $armed.State.sequence -ne $claim.State.sequence+1){return 'FirstPersistentNeedsReview'}
                $last=Read-CafeFirstPersistentTimedObservation $Local $Fence $again.Now
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $last.Value Managed)){return 'FirstPersistentNeedsReview'}
                $null=Confirm-CafeHomeFirstPersistentClaim $Context $armed 'ManagedStartArmed'
                $submitted=Invoke-CafeFirstPersistentTimedSubmission $Local $Local.StartManaged $Fence $Context.Identity $last.Now
                if(-not (Test-CafeFirstPersistentRequestReceipt $submitted 'ManagedStartRequested')){return 'ManagedStartUnconfirmed'}
                Set-CafeHomeFirstPersistentPhase $Context (Confirm-CafeHomeFirstPersistentClaim $Context $armed 'ManagedStartArmed') 'ManagedStartSubmitted' $submitted.Now $submitted.Result.RequestedUtcTicks
                return 'ManagedStartRequestedNotConfirmed'
            }
            'ObserveManaged' {
                if(-not (Test-CafeHomeFirstPersistentService $Context $obs Managed $current.State.managedRequest $Now)){return 'PersistentCheckInPending'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'ManagedConfirmed' $Now
                return 'PersistentManagedCheckInConfirmed'
            }
            'Restore' {
                if($Now -lt ($current.State.managedRequest+[TimeSpan]::FromSeconds(30).Ticks) -or
                  -not (Test-CafeHomeFirstPersistentIdleAbsent $Context $obs Managed)){return 'RecoveryDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'RollbackClaimed' $Now
                $again=Read-CafeFirstPersistentTimedObservation $Local $Fence $Now
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $again.Value Managed)){return 'RecoveryNeedsReview'}
                $null=Confirm-CafeHomeFirstPersistentClaim $Context $current 'RollbackClaimed'
                $submitted=Invoke-CafeFirstPersistentTimedSubmission $Local $Local.RestoreLegacyRoute $Fence $Context.Identity $again.Now
                if($submitted.Result -cne 'LegacyRouteVerified'){return 'RecoveryNeedsReview'}
                $after=Read-CafeFirstPersistentTimedObservation $Local $Fence $submitted.Now
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $after.Value Legacy)){return 'RecoveryNeedsReview'}
                Set-CafeHomeFirstPersistentPhase $Context (Confirm-CafeHomeFirstPersistentClaim $Context $current 'RollbackClaimed') 'LegacyRouteRestored' $after.Now
                return 'LegacyRouteRestoredNotHealthy'
            }
            'RestartLegacy' {
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $obs Legacy)){return 'RecoveryDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'LegacyStartClaimed' $Now
                $again=Read-CafeFirstPersistentTimedObservation $Local $Fence $Now
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $again.Value Legacy)){return 'RecoveryNeedsReview'}
                $claim=Confirm-CafeHomeFirstPersistentClaim $Context $current 'LegacyStartClaimed'
                Set-CafeHomeFirstPersistentPhase $Context $claim 'LegacyStartArmed' $again.Now
                $armed=Read-CafeHomeFirstPersistentJournal $Context
                if($armed.State.phase -cne 'LegacyStartArmed' -or $armed.State.nonce -cne $current.State.nonce -or $armed.State.sequence -ne $claim.State.sequence+1){return 'FirstPersistentNeedsReview'}
                $last=Read-CafeFirstPersistentTimedObservation $Local $Fence $again.Now
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $last.Value Legacy)){return 'RecoveryNeedsReview'}
                $null=Confirm-CafeHomeFirstPersistentClaim $Context $armed 'LegacyStartArmed'
                $submitted=Invoke-CafeFirstPersistentTimedSubmission $Local $Local.RequestLegacyRestart $Fence $Context.Identity $last.Now
                if(-not (Test-CafeFirstPersistentRequestReceipt $submitted 'LegacyRestartRequested')){return 'LegacyRestartUnconfirmed'}
                Set-CafeHomeFirstPersistentPhase $Context (Confirm-CafeHomeFirstPersistentClaim $Context $armed 'LegacyStartArmed') 'LegacyStartSubmitted' $submitted.Now $submitted.Result.RequestedUtcTicks
                return 'LegacyRestartRequestedNotConfirmed'
            }
            'ObserveLegacy' {
                if(-not (Test-CafeHomeFirstPersistentService $Context $obs Legacy $current.State.legacyRequest $Now)){return 'LegacyCheckInPending'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'LegacyConfirmed' $Now
                return 'LegacyCheckInConfirmedReceiptRetained'
            }
            'Retire' {
                if($obs.Idle -isnot [bool] -or -not $obs.Idle -or -not (Test-CafeHomeFirstPersistentService $Context $obs Legacy $current.State.legacyRequest $Now)){return 'RecoveryDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'RetireClaimed' $Now
                # Archive only exact held authenticated receipts, never unknown files.
                $again=Read-CafeFirstPersistentTimedObservation $Local $Fence $Now
                if($again.Value.Idle -isnot [bool] -or -not $again.Value.Idle -or -not (Test-CafeHomeFirstPersistentService $Context $again.Value Legacy $current.State.legacyRequest $again.Now)){return 'RecoveryNeedsReview'}
                $null=Confirm-CafeHomeFirstPersistentClaim $Context $current 'RetireClaimed'
                $submitted=Invoke-CafeFirstPersistentTimedSubmission $Local $Local.RetireExactReceipt $Fence $Context.Identity $again.Now
                if($submitted.Result -cne 'ExactReceiptsRetained'){return 'RecoveryNeedsReview'}
                $after=Read-CafeFirstPersistentTimedObservation $Local $Fence $submitted.Now
                if(-not (Test-CafeHomeFirstPersistentService $Context $after.Value Legacy $current.State.legacyRequest $after.Now -Retired)){return 'RecoveryNeedsReview'}
                Set-CafeHomeFirstPersistentPhase $Context (Confirm-CafeHomeFirstPersistentClaim $Context $current 'RetireClaimed') 'LegacyRestored' $after.Now
                return 'PreviousHomeRouteRestoredHealthy'
            }
        }
    }catch{return 'FirstPersistentNeedsReview'}
}
# Deliberately no exported or native entry point. The independent production
# setup acceptance must first provide authenticated native adapters and proof.
Export-ModuleMember -Function @()
