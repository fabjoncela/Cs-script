#Requires -Version 5.1
# Source-only first-setup persistent acceptance journal. Not connected to
# any production installer, controller, dashboard or activation authority.
# The independently authenticated setup must eventually supply native,
# owner-bound observations and the existing exact route/start adapters.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function New-CafeHomeFirstPersistentContext([string]$Root,[IO.FileStream]$Lock,[Collections.IDictionary]$Identity){
    $r=& $script:Core {param($p) Get-CafeManagedRoot $p} $Root
    $lockPath=Join-Path $r 'github-home-first-persistent.lock'
    & $script:Core {param($p) Assert-CafeManagedPath $p} $lockPath
    if(-not $Lock.CanWrite -or $Lock.SafeFileHandle.IsClosed -or $Lock.Name -ine $lockPath){throw 'Missing exact first-persistent journal lock.'}
    try{
        $other=[IO.FileStream]::new($lockPath,'Open','Read','ReadWrite')
        $other.Dispose();throw 'First-persistent journal lock is not exclusive.'
    }catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
    $fields=@('owner','version','source','pairSha256','controllerSha256','agentSha256','legacyAgentSha256','legacyRouteSha256','managedRouteSha256','committedBootSha256','routeJournalSha256','session')
    if($Identity.Count -ne $fields.Count){throw 'Unknown first-persistent identity fields.'}
    foreach($field in $fields){if($field -cnotin @($Identity.Keys)){throw 'Incomplete first-persistent identity.'}}
    if($Identity.owner -isnot [string] -or $Identity.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Identity.source -isnot [string] -or $Identity.source -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Identity.version -isnot [string] -or $Identity.session -isnot [int] -or $Identity.session -le 0){throw 'Invalid owner/version/session identity.'}
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Identity.version
    foreach($field in @($fields|Where-Object {$_ -clike '*Sha256'})){
        if($Identity[$field] -isnot [string] -or $Identity[$field] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing exact first-persistent identity digest.'}
    }
    if($Identity.legacyRouteSha256 -ceq $Identity.managedRouteSha256){throw 'Expected distinct managed and legacy route.'}
    $canonical=[ordered]@{};foreach($field in $fields){$canonical[$field]=$Identity[$field]}
    $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} ($script:Utf8.GetBytes((ConvertTo-Json -InputObject $canonical -Compress)))
    $file=Join-Path $r 'github-home-first-persistent.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $file
    @{Root=$r;File=$file;Lock=$Lock;Identity=$canonical;IdentityDigest=$digest;Entropy=$script:Utf8.GetBytes('CafeHomeFirstPersistent-v1|'+$r.ToUpperInvariant()+'|'+$digest)}
}
function Assert-CafeHomeFirstPersistentState($Context,$State){
    $phases=@('Prepared','ManagedStartClaimed','ManagedConfirmed','RollbackClaimed','LegacyRouteRestored','LegacyStartClaimed','LegacyConfirmed','RetireClaimed','LegacyRestored')
    if($State.schema -isnot [int] -or $State.schema -ne 1 -or $State.scope -cne 'CafeHomeFirstPersistentAcceptance' -or
       $State.identity -cne $Context.IdentityDigest -or $State.nonce -cnotmatch '\A[a-f0-9]{64}\z' -or $State.phase -cnotin $phases){throw 'Invalid first-persistent journal identity or phase.'}
    foreach($name in @('created','changed','managedRequest','legacyRequest')){if($State[$name] -isnot [long] -or $State[$name] -lt 0){throw 'Invalid first-persistent timestamp.'}}
    if($State.created -le 0 -or $State.changed -lt $State.created -or
       ($State.phase -ceq 'Prepared' -and ($State.managedRequest -ne 0 -or $State.legacyRequest -ne 0)) -or
       ($State.phase -cne 'Prepared' -and ($State.managedRequest -lt $State.created -or $State.managedRequest -gt $State.changed)) -or
       ($State.phase -cin @('LegacyStartClaimed','LegacyConfirmed','RetireClaimed','LegacyRestored') -and ($State.legacyRequest -lt $State.managedRequest -or $State.legacyRequest -gt $State.changed)) -or
       ($State.phase -cnotin @('LegacyStartClaimed','LegacyConfirmed','RetireClaimed','LegacyRestored') -and $State.legacyRequest -ne 0)){throw 'Inconsistent first-persistent journal chronology.'}
}
function Read-CafeHomeFirstPersistentJournal($Context){
    if(-not $Context.Lock.CanWrite -or $Context.Lock.SafeFileHandle.IsClosed){throw 'Lost first-persistent journal lease.'}
    if(-not [IO.File]::Exists($Context.File)){return}
    Add-Type -AssemblyName System.Security
    $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $Context.File
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf8.GetString($clear);$d=$raw|ConvertFrom-Json
        $s=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAcceptance';identity=[string]$d.identity;nonce=[string]$d.nonce;phase=[string]$d.phase
          created=[long]$d.created;changed=[long]$d.changed;managedRequest=[long]$d.managedRequest;legacyRequest=[long]$d.legacyRequest}
        if((ConvertTo-Json -InputObject $s -Compress) -cne $raw){throw 'Noncanonical first-persistent journal.'}
        Assert-CafeHomeFirstPersistentState $Context $s
        [pscustomobject]@{State=$s;Digest=(& $script:Core {param($b) Get-CafeManagedSHA $b} $sealed)}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Write-CafeHomeFirstPersistentJournal($Context,$State,[string]$ExpectedBeforeDigest){
    if(-not $Context.Lock.CanWrite -or $Context.Lock.SafeFileHandle.IsClosed){throw 'Lost first-persistent journal lease.'}
    Assert-CafeHomeFirstPersistentState $Context $State
    Add-Type -AssemblyName System.Security
    $current=Read-CafeHomeFirstPersistentJournal $Context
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
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function Initialize-CafeHomeFirstPersistentJournal($Context,[long]$Now){
    if($Now -le 0 -or (Read-CafeHomeFirstPersistentJournal $Context)){throw 'Existing first-persistent acceptance needs review; never retry blindly.'}
    $s=[ordered]@{schema=1;scope='CafeHomeFirstPersistentAcceptance';identity=$Context.IdentityDigest;nonce=([Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N'));phase='Prepared'
        created=[long]$Now;changed=[long]$Now;managedRequest=[long]0;legacyRequest=[long]0}
    Write-CafeHomeFirstPersistentJournal $Context $s ''
}
function Test-CafeHomeFirstPersistentRoute($Context,$Observed,[ValidateSet('Managed','Legacy')][string]$Mode,[switch]$Retired){
    try{
        $id=$Context.Identity
        if($Observed.PairSha256 -cne $id.pairSha256 -or $Observed.OwnerSid -cne $id.owner -or $Observed.Session -isnot [int] -or $Observed.Session -ne $id.session -or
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
function Set-CafeHomeFirstPersistentPhase($Context,$Current,[string]$Phase,[long]$Now){
    if($Now -lt $Current.State.changed){throw 'First-persistent clock moved backward.'}
    $s=[ordered]@{};foreach($key in $Current.State.Keys){$s[$key]=$Current.State[$key]}
    $s.phase=$Phase;$s.changed=[long]$Now
    if($Phase -ceq 'ManagedStartClaimed'){$s.managedRequest=[long]$Now}
    if($Phase -ceq 'LegacyStartClaimed'){$s.legacyRequest=[long]$Now}
    Write-CafeHomeFirstPersistentJournal $Context $s $Current.Digest
}
function Confirm-CafeHomeFirstPersistentClaim($Context,$Original,[string]$ExpectedPhase){
    $claimed=Read-CafeHomeFirstPersistentJournal $Context
    if(-not $claimed -or $claimed.State.phase -cne $ExpectedPhase -or $claimed.State.nonce -cne $Original.State.nonce -or $claimed.State.managedRequest -ne $Original.State.managedRequest -or $claimed.State.legacyRequest -ne $Original.State.legacyRequest){throw 'First-persistent claim changed during native action.'}
    return $claimed
}
function Invoke-CafeHomeFirstPersistentStep($Context,[hashtable]$Local,[ValidateSet('Start','ObserveManaged','Restore','RestartLegacy','ObserveLegacy','Retire')][string]$Action,[long]$Now){
    # Private trusted-adapter contract only. No network/download-provided
    # callbacks, process evidence or claims. Durable claim PRECEDES each native
    # side effect; interrupted/uncertain claims are not replayable.
    $keys=@('Observe','StartManaged','RestoreLegacyRoute','RequestLegacyRestart','RetireExactReceipt')
    if($Local.Count -ne $keys.Count){throw 'Invalid first-persistent native adapter.'}
    foreach($key in $keys){if($key -cnotin @($Local.Keys) -or $Local[$key] -isnot [scriptblock]){throw 'Incomplete native adapter.'}}
    $current=Read-CafeHomeFirstPersistentJournal $Context
    if(-not $current){return 'FirstPersistentJournalRequired'}
    $phase=$current.State.phase
    $required=@{Start='Prepared';ObserveManaged='ManagedStartClaimed';Restore='ManagedStartClaimed';RestartLegacy='LegacyRouteRestored';ObserveLegacy='LegacyStartClaimed';Retire='LegacyConfirmed'}
    if($phase -cne $required[$Action] -or $Now -lt $current.State.changed){return 'FirstPersistentNeedsReview'}
    try{$obs=& $Local.Observe}catch{return 'FirstPersistentDeferred'}
    try{
        switch -CaseSensitive ($Action){
            'Start' {
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $obs Managed)){return 'FirstPersistentDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'ManagedStartClaimed' $Now
                if((& $Local.StartManaged) -ceq 'ManagedStartRequested'){return 'ManagedStartRequestedNotConfirmed'}
                return 'ManagedStartUnconfirmed'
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
                if((& $Local.RestoreLegacyRoute) -cne 'LegacyRouteVerified'){return 'RecoveryNeedsReview'}
                $after=& $Local.Observe
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $after Legacy)){return 'RecoveryNeedsReview'}
                Set-CafeHomeFirstPersistentPhase $Context (Confirm-CafeHomeFirstPersistentClaim $Context $current 'RollbackClaimed') 'LegacyRouteRestored' $Now
                return 'LegacyRouteRestoredNotHealthy'
            }
            'RestartLegacy' {
                if(-not (Test-CafeHomeFirstPersistentIdleAbsent $Context $obs Legacy)){return 'RecoveryDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'LegacyStartClaimed' $Now
                if((& $Local.RequestLegacyRestart) -ceq 'LegacyRestartRequested'){return 'LegacyRestartRequestedNotConfirmed'}
                return 'LegacyRestartUnconfirmed'
            }
            'ObserveLegacy' {
                if(-not (Test-CafeHomeFirstPersistentService $Context $obs Legacy $current.State.legacyRequest $Now)){return 'LegacyCheckInPending'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'LegacyConfirmed' $Now
                return 'LegacyCheckInConfirmedReceiptRetained'
            }
            'Retire' {
                if($obs.Idle -isnot [bool] -or -not $obs.Idle -or -not (Test-CafeHomeFirstPersistentService $Context $obs Legacy $current.State.legacyRequest $Now)){return 'RecoveryDeferred'}
                Set-CafeHomeFirstPersistentPhase $Context $current 'RetireClaimed' $Now
                # Native adapter must move only authenticated active receipt
                # and route journal into an independently verified retained
                # recovery record; never erase or overwrite unknown files.
                if((& $Local.RetireExactReceipt) -cne 'ExactReceiptsRetained'){return 'RecoveryNeedsReview'}
                $after=& $Local.Observe
                if(-not (Test-CafeHomeFirstPersistentService $Context $after Legacy $current.State.legacyRequest $Now -Retired)){return 'RecoveryNeedsReview'}
                Set-CafeHomeFirstPersistentPhase $Context (Confirm-CafeHomeFirstPersistentClaim $Context $current 'RetireClaimed') 'LegacyRestored' $Now
                return 'PreviousHomeRouteRestoredHealthy'
            }
        }
    }catch{return 'FirstPersistentNeedsReview'}
}
# Deliberately no exported or native entry point. The independent production
# setup acceptance must first provide authenticated native adapters and proof.
Export-ModuleMember -Function @()
