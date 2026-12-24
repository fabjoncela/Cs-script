#Requires -Version 5.1
# Private, disposable enrollment and launch-gate protocol. The future trusted
# host must supply real owner consent and actual held evidence; this module
# deliberately cannot access production enrollment or authorize execution.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Selection=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterSelectionReview.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
function Assert-EnrollmentFields($Object,[string[]]$Names){& $script:Selection {param($o,$n) Assert-CenterReviewFields $o $n} $Object $Names}
function Assert-EnrollmentDigest($Value,[switch]$Optional){
    if($Value -isnot [string] -or ($Value -cnotmatch '\A[a-f0-9]{64}\z' -and (-not $Optional -or $Value -cne ''))){throw 'Expected exact enrollment digest.'}
}
function ConvertTo-EnrollmentAnchor($Value){
    Assert-EnrollmentFields $Value @('mode','baseline','shortcut','verifier','root','binding','pair','controller','capabilities','host')
    if($Value.mode -isnot [string] -or $Value.mode -cnotin @('Core','Home')){throw 'Invalid enrollment mode.'}
    $base=& $script:Selection {param($v) ConvertTo-CenterReviewCoordinates $v} $Value.baseline
    if($base.family -cne $Value.mode){throw 'Enrollment requires the original applied Home/Core companion proof.'}
    foreach($n in @('shortcut','verifier','root','host')){Assert-EnrollmentDigest $Value.$n}
    foreach($n in @('binding','pair','controller','capabilities')){Assert-EnrollmentDigest $Value.$n -Optional}
    if($Value.mode -ceq 'Core'){
        foreach($n in @('binding','pair','controller','capabilities')){if($Value.$n){throw 'Core enrollment cannot contain Home authority.'}}
    }else{
        foreach($n in @('binding','pair','controller','capabilities')){if(-not $Value.$n){throw 'Home enrollment requires exact unchanged local capability authority.'}}
    }
    return [ordered]@{mode=$Value.mode;baseline=$base;shortcut=$Value.shortcut;verifier=$Value.verifier;root=$Value.root;binding=$Value.binding;pair=$Value.pair;controller=$Value.controller;capabilities=$Value.capabilities;host=$Value.host}
}
function ConvertTo-EnrollmentReview($Value,[string]$Owner){
    Assert-EnrollmentFields $Value @('schema','scope','owner','id','allowed','anchor','launch')
    if($Value.schema -isnot [int] -or $Value.schema -ne 1 -or $Value.scope -cne 'CafeIndependentCompanionEnrollmentReview' -or $Value.owner -cne $Owner -or
       $Value.id -isnot [string] -or $Value.id -cnotmatch '\A[a-f0-9]{32}\z' -or $Value.allowed -isnot [bool]){throw 'Invalid protected enrollment.'}
    $anchor=ConvertTo-EnrollmentAnchor $Value.anchor
    $launch=$null
    if($null -ne $Value.launch){
        $l=$Value.launch
        Assert-EnrollmentFields $l @('transaction','nonce','companion','phase','pid','started')
        if($l.transaction -isnot [string] -or $l.transaction -cnotmatch '\A[a-f0-9]{32}\z' -or $l.phase -cnotin @('Reserved','Claimed','Cancelled','Exited','Finalized') -or
           $l.pid -isnot [int] -or ($l.started -isnot [long] -and ($l.started -isnot [int] -or $l.started -ne 0))){throw 'Invalid launch obligation.'}
        Assert-EnrollmentDigest $l.nonce;Assert-EnrollmentDigest $l.companion
        if($l.phase -cin @('Reserved','Cancelled')){
            if($l.pid -ne 0 -or $l.started -ne 0){throw 'Unclaimed launch must not contain process identity.'}
        }elseif($l.pid -lt 1 -or $l.started -lt 1 -or $l.started -gt [DateTime]::UtcNow.Ticks){throw 'Missing exact launch identity.'}
        $launch=[ordered]@{transaction=$l.transaction;nonce=$l.nonce;companion=$l.companion;phase=$l.phase;pid=$l.pid;started=[long]$l.started}
    }
    return [ordered]@{schema=1;scope='CafeIndependentCompanionEnrollmentReview';owner=$Owner;id=$Value.id;allowed=$Value.allowed;anchor=$anchor;launch=$launch}
}
function Get-EnrollmentReviewContext([string]$Root){
    $base=& $script:Selection {param($r) Get-CenterReviewContext $r} $Root
    return @{Root=$base.Root;Owner=$base.Owner;File=(Join-Path $base.Root 'enrollment-review.v1');Lock=$base.Lock;
        Entropy=$script:Utf.GetBytes('CafeIndependentCompanionEnrollmentReview-v1|'+$base.Root.ToUpperInvariant()+'|'+$base.Owner)}
}
function Assert-EnrollmentReviewLock($Context,[IO.FileStream]$Lock){
    $actual=Get-EnrollmentReviewContext $Context.Root
    foreach($n in @('Root','Owner','File','Lock')){if($Context[$n] -cne $actual[$n]){throw 'Foreign enrollment destination.'}}
    if([Convert]::ToBase64String($Context.Entropy) -cne [Convert]::ToBase64String($actual.Entropy)){throw 'Foreign enrollment entropy.'}
    & $script:Selection {param($c,$l) Assert-CenterReviewLock $c $l} $actual $Lock
}
function Read-EnrollmentReview($Context,[IO.FileStream]$Lock){
    Assert-EnrollmentReviewLock $Context $Lock
    $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 64KB)} $Context.File
    Add-Type -AssemblyName System.Security
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf.GetString($clear)
        $record=ConvertTo-EnrollmentReview (ConvertFrom-Json $raw) $Context.Owner
        if((ConvertTo-Json $record -Compress -Depth 8) -cne $raw){throw 'Noncanonical protected enrollment.'}
        return @{State=$record;Digest=(& $script:Core {param($b) Get-CafeManagedSHA $b} $sealed)}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Write-EnrollmentReview($Context,[IO.FileStream]$Lock,$State,[string]$Prior){
    Assert-EnrollmentReviewLock $Context $Lock
    $record=ConvertTo-EnrollmentReview $State $Context.Owner
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Context.File
    if([IO.File]::Exists($Context.File)){
        if(-not $Prior -or (Read-EnrollmentReview $Context $Lock).Digest -cne $Prior){throw 'Enrollment changed.'}
    }elseif($Prior){throw 'Enrollment disappeared.'}
    Add-Type -AssemblyName System.Security
    $clear=$script:Utf.GetBytes((ConvertTo-Json $record -Compress -Depth 8))
    try{$sealed=[Security.Cryptography.ProtectedData]::Protect($clear,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}finally{[Array]::Clear($clear,0,$clear.Length)}
    $temp=Join-Path $Context.Root ('.enrollment-'+[guid]::NewGuid().ToString('N')+'.tmp')
    try{
        $f=[IO.FileStream]::new($temp,'CreateNew','Write','None')
        try{$f.Write($sealed,0,$sealed.Length);$f.Flush($true)}finally{$f.Dispose()}
        if($Prior){
            if((Read-EnrollmentReview $Context $Lock).Digest -cne $Prior){throw 'Enrollment changed before replace.'}
            [IO.File]::Replace($temp,$Context.File,[NullString]::Value)
        }else{[IO.File]::Move($temp,$Context.File)}
        return Read-EnrollmentReview $Context $Lock
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function Test-EnrollmentAnchorMatch($Anchor,$Evidence){
    # In production this evidence is composed from freshly held files,
    # protected selection history, and the verified current owner route.
    # Baseline coordinates remain immutable across independent updates.
    try{return ((ConvertTo-Json (ConvertTo-EnrollmentAnchor $Anchor) -Compress -Depth 7) -ceq (ConvertTo-Json (ConvertTo-EnrollmentAnchor $Evidence) -Compress -Depth 7))}
    catch{return $false}
}
function New-EnrollmentReview($Context,[IO.FileStream]$Lock,$Anchor,$ExplicitLocalYes){
    Assert-EnrollmentReviewLock $Context $Lock
    if($ExplicitLocalYes -isnot [bool] -or -not $ExplicitLocalYes){return 'NotAuthorized'}
    if([IO.File]::Exists($Context.File)){return 'ExistingEnrollmentNeedsReview'}
    $record=[ordered]@{schema=1;scope='CafeIndependentCompanionEnrollmentReview';owner=$Context.Owner;id=[guid]::NewGuid().ToString('N');allowed=$true;anchor=(ConvertTo-EnrollmentAnchor $Anchor);launch=$null}
    return Write-EnrollmentReview $Context $Lock $record ''
}
function Reserve-EnrollmentReviewLaunch($Context,[IO.FileStream]$Lock,$Evidence){
    $r=Read-EnrollmentReview $Context $Lock;$s=$r.State
    if(-not $s.allowed -or -not(Test-EnrollmentAnchorMatch $s.anchor $Evidence)){return 'EnrollmentNotCurrent'}
    if($s.launch -and $s.launch.phase -cnotin @('Finalized','Cancelled','Exited')){return 'RecoveryRequired'}
    $j=& $script:Selection {param($p) Get-CenterReviewContext $p} $Context.Root
    $selection=& $script:Selection {param($c,$l) Read-CenterReviewState $c $l} $j $Lock
    if($selection.State.mode -cne $s.anchor.mode -or $selection.State.binding -cne $s.anchor.binding -or
       $selection.State.verifier -cne $s.anchor.verifier -or $selection.State.root -cne $s.anchor.root){return 'EnrollmentNotCurrent'}
    if($selection.State.active.family -cne 'ControlCenter' -and
       ((ConvertTo-Json $selection.State.active -Compress) -cne (ConvertTo-Json $s.anchor.baseline -Compress) -or $selection.State.shortcut -cne $s.anchor.shortcut)){return 'EnrollmentNotCurrent'}
    $Pending=$selection.State.pending
    # reservation is tied to the already protected selection transaction
    if(-not $Pending -or $Pending.phase -cne 'Prepared' -or $Pending.candidate.family -cne 'ControlCenter'){return 'SelectionNotPrepared'}
    if($s.launch -and $s.launch.transaction -ceq $Pending.id){return 'ReplayRejected'}
    $s.launch=[ordered]@{transaction=$Pending.id;nonce=$Pending.nonce;companion=$Pending.candidate.companion;phase='Reserved';pid=0;started=[long]0}
    return Write-EnrollmentReview $Context $Lock $s $r.Digest
}
function Invoke-EnrollmentReviewGate($Context,[IO.FileStream]$Lock,[ValidateSet('Claim','Cancel','Exit','Finalize','Disable')][string]$Action,$Evidence,[string]$Transaction,[string]$Nonce,[string]$Companion,[Diagnostics.Process]$Process=$null,$ExplicitLocalYes=$false){
    $r=Read-EnrollmentReview $Context $Lock;$s=$r.State
    if(-not(Test-EnrollmentAnchorMatch $s.anchor $Evidence)){return 'EnrollmentNotCurrent'}
    if($Action -ceq 'Disable'){
        if($ExplicitLocalYes -isnot [bool] -or -not $ExplicitLocalYes){return 'NotAuthorized'}
        if($s.launch -and $s.launch.phase -cin @('Reserved','Claimed')){return 'RecoveryRequired'}
        $s.allowed=$false
        return Write-EnrollmentReview $Context $Lock $s $r.Digest
    }
    if(-not $s.launch -or $s.launch.transaction -cne $Transaction -or $s.launch.nonce -cne $Nonce -or $s.launch.companion -cne $Companion){return 'ClaimRejected'}
    $l=$s.launch
    if($Action -ceq 'Claim'){
        # The candidate host must claim under the shared lock BEFORE loading
        # its companion, so a reservation cancelled after parent crash cannot
        # launch later. Synthetic fixtures use a real process handle only.
                if(-not $s.allowed -or $l.phase -cne 'Reserved' -or -not $Process -or $Process.HasExited){return 'ClaimRejected'}
        $j=& $script:Selection {param($p) Get-CenterReviewContext $p} $Context.Root
        $selection=& $script:Selection {param($c,$l) Read-CenterReviewState $c $l} $j $Lock
        $pending=$selection.State.pending
        if(-not $pending -or $pending.phase -cne 'Prepared' -or $pending.id -cne $l.transaction -or
           $pending.nonce -cne $l.nonce -or $pending.candidate.companion -cne $l.companion){return 'ClaimRejected'}
        $l.pid=$Process.Id;$l.started=$Process.StartTime.ToUniversalTime().Ticks;$l.phase='Claimed'
    }elseif($Action -ceq 'Cancel'){
        if($l.phase -ne 'Reserved'){return 'RecoveryRequired'}
        $l.phase='Cancelled'
    }elseif($Action -ceq 'Exit'){
        if($l.phase -ne 'Claimed'){return 'ClaimRejected'}
        $p=$null;$absent=$false
        try{$p=[Diagnostics.Process]::GetProcessById($l.pid);$absent=$p.HasExited -or $p.StartTime.ToUniversalTime().Ticks -ne $l.started}
        catch [ArgumentException]{$absent=$true}
        catch{return 'RecoveryRequired'}
        finally{if($p){$p.Dispose()}}
        if(-not $absent){return 'RecoveryRequired'}
        $l.phase='Exited'
    }else{
        # Finalization must occur only after durable selection commit. The
        # review checks actual protected state, not a caller's status string.
        if($l.phase -cne 'Claimed'){return 'RecoveryRequired'}
        $j=& $script:Selection {param($p) Get-CenterReviewContext $p} $Context.Root
        $selection=& $script:Selection {param($c,$l) Read-CenterReviewState $c $l} $j $Lock
        if($selection.State.pending -or $selection.State.active.companion -cne $l.companion){return 'RecoveryRequired'}
        $l.phase='Finalized'
    }
    return Write-EnrollmentReview $Context $Lock $s $r.Digest
}
function Adopt-EnrollmentReviewSameBytes($Context,[IO.FileStream]$Lock,$ObservedAnchor,$IndependentCoordinates,[string]$ObservedShortcut,$ExplicitLocalYes){
    # This is a disposable model of first enrollment, not a publisher,
    # download authority or automatic updater. Production must independently
    # verify both held original-family and independent-family proofs.
    $r=Read-EnrollmentReview $Context $Lock;$s=$r.State
    if($ExplicitLocalYes -isnot [bool] -or -not $ExplicitLocalYes -or -not $s.allowed -or $s.launch -or
       -not(Test-EnrollmentAnchorMatch $s.anchor $ObservedAnchor) -or $ObservedShortcut -cne $s.anchor.shortcut){return 'EnrollmentNotCurrent'}
    $candidate=& $script:Selection {param($o) ConvertTo-CenterReviewCoordinates $o} $IndependentCoordinates
    $base=$s.anchor.baseline
    if($candidate.family -cne 'ControlCenter' -or $candidate.companion -cne $base.companion -or $candidate.proof -ceq $base.proof -or
       $candidate.source -ceq $base.source -or [version]$candidate.version -le [version]$base.version){return 'ExactSameBytesProofRequired'}
    $j=& $script:Selection {param($p) Get-CenterReviewContext $p} $Context.Root
    $selection=& $script:Selection {param($c,$l) Read-CenterReviewState $c $l} $j $Lock
    $state=$selection.State
    if($state.pending -or $state.previous -or $state.mode -cne $s.anchor.mode -or $state.verifier -cne $s.anchor.verifier -or
       $state.root -cne $s.anchor.root -or $state.binding -cne $s.anchor.binding -or $state.shortcut -cne $ObservedShortcut){return 'SelectionNotCurrent'}
    if((ConvertTo-Json $state.active -Compress) -ceq (ConvertTo-Json $candidate -Compress) -and $state.high -ceq $candidate.version){return 'AlreadyAdopted'}
    if((ConvertTo-Json $state.active -Compress) -cne (ConvertTo-Json $base -Compress) -or $state.high -cne $base.version){return 'SelectionNotCurrent'}
    # Exact same script/shortcut remains selected. The original family proof
    # remains in the immutable enrollment anchor; no duplicate slot or
    # previous-state rollback entry is needed because payload did not change.
    $state.active=$candidate;$state.high=$candidate.version
    return & $script:Selection {param($c,$l,$s,$d) Write-CenterReviewState $c $l $s $d} $j $Lock $state $selection.Digest
}
Export-ModuleMember -Function @()
