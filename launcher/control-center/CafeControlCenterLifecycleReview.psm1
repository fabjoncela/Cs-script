#Requires -Version 5.1
# Disposable integration of the native installer and protected journal.
# No exported updater or installed path. Synthetic proofs only.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$script:Selection=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterSelectionReview.psm1') -PassThru -DisableNameChecking
function Get-ReviewFileHash([string]$Path,[int]$Max=4MB){
    & $script:Install {param($p) Assert-CenterInstallPath $p $false} $Path
    $f=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($f.Length -lt 1 -or $f.Length -gt $Max){throw 'Review asset length invalid.'}
        $h=[Security.Cryptography.SHA256]::Create()
        try{return [BitConverter]::ToString($h.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
    }finally{$f.Dispose()}
}
function Get-ReviewLifecycle([string]$Root){
    $journal=& $script:Selection {param($r) Get-CenterReviewContext $r} $Root
    return @{Journal=$journal;Profile=(Join-Path $Root 'profile');Programs=(Join-Path $Root 'Programs');Stage=(Join-Path $Root 'stage');Assets=(Join-Path $Root 'assets');Link=(Join-Path $Root 'Programs\Cafe Control Center.lnk');StageLink=(Join-Path $Root 'stage\Cafe Control Center.lnk');Binding=(Join-Path $Root 'profile\ControlCenter\home-control.v1')}
}
function Assert-ReviewLifecyclePath($C){
    # Reconstruct every path from the guarded temporary root, rather than
    # trusting a callback or supplied production shortcut/profile path.
    $canonical=Get-ReviewLifecycle $C.Journal.Root
    foreach($n in @('Profile','Programs','Stage','Assets','Link','StageLink','Binding')){
        if($C[$n] -cne $canonical[$n]){throw 'Foreign lifecycle destination.'}
    }
}
function Get-ReviewBinding($C,[string]$Mode){
    if($Mode -ceq 'Core'){return ''}
    if(-not [IO.File]::Exists($C.Binding)){return ''}
    return Get-ReviewFileHash $C.Binding
}
function Get-ReviewAssets($C,$Coordinates){
    Assert-ReviewLifecyclePath $C
    $id=& $script:Selection {param($o) ConvertTo-CenterReviewCoordinates $o} $Coordinates
    $dir=Join-Path $C.Assets $id.companion
    $asset=Join-Path $dir 'CafeControlCenter.ps1';$proof=Join-Path $dir 'control-center-proof.jsonl'
    if((Get-ReviewFileHash $asset 128KB) -cne $id.companion -or (Get-ReviewFileHash $proof) -cne $id.proof){throw 'Missing or changed exact review assets.'}
    # The immutable proof hashes are retained here, but no production proof
    # adjudication is delegated to the fixture. The predecessor was inert.
        $held=[IO.FileStream]::new($asset,'Open','Read','Read')
    try{$bytes=& $script:Install {param($f) ,(Read-CenterInstallHeld $f)} $held}
    finally{$held.Dispose()}
    if((& $script:Install {param($b) Get-CenterInstallDigest $b} $bytes) -cne $id.companion){throw 'Asset changed during review read.'}
    return @{Asset=$asset;Proof=$proof;Bytes=$bytes}
}
function Read-ReviewLifecycleState($C,$Lock){
    & $script:Selection {param($c,$l) Read-CenterReviewState $c $l} $C.Journal $Lock
}
function Invoke-ReviewLifecycleTransition($C,$Lock,[string]$Operation,$Evidence){
    & $script:Selection {param($c,$l,$o,$e) Invoke-CenterReviewTransition $c $l $o $e} $C.Journal $Lock $Operation $Evidence
}
function New-ReviewLifecycleCandidate($C,$Lock,$Candidate){
    Assert-ReviewLifecyclePath $C
    $s=(Read-ReviewLifecycleState $C $Lock).State
    if($s.pending){return 'RecoveryRequired'}
    $binding=Get-ReviewBinding $C $s.mode
    if($binding -cne $s.binding -or (Get-ReviewFileHash $C.Link 64KB) -cne $s.shortcut){return 'SelectionChanged'}
    $old=Get-ReviewAssets $C $s.active;$new=Get-ReviewAssets $C $Candidate
    if($Candidate.family -cne 'ControlCenter' -or [version]$Candidate.version -le [version]$s.high){return 'VersionRejected'}
    & $script:Install {param($p) Assert-CenterInstallPath $p $true} $C.Stage
    if([IO.File]::Exists($C.StageLink)){throw 'Unresolved staged shortcut.'}
    [IO.File]::Copy($C.Link,$C.StageLink,$false)
    # This existing native switch stages an actual hash-addressed slot and
    # creates an exact shortcut under isolated Programs, not the selected link.
    $outcome=& $script:Install {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $C.Profile $C.Stage $new.Bytes $Candidate.companion $old.Bytes $s.active.companion
    if($outcome -cne 'Selected'){throw 'Native disposable staging was not confirmed.'}
    $candidateShortcut=Get-ReviewFileHash $C.StageLink 64KB
    if((Get-ReviewFileHash $C.Link 64KB) -cne $s.shortcut){throw 'Selected shortcut changed during staging.'}
    $record=Invoke-ReviewLifecycleTransition $C $Lock Prepare @{binding=$binding;observedShortcut=$s.shortcut;candidateShortcut=$candidateShortcut;candidate=$Candidate}
    if($record -is [string]){throw $record}
    $backup=Join-Path $C.Stage ($record.State.pending.id+'.old.lnk')
    [IO.File]::Copy($C.Link,$backup,$false)
    if((Get-ReviewFileHash $backup 64KB) -cne $s.shortcut){throw 'Exact old shortcut not retained.'}
    return $record
}
function Set-ReviewLifecycleLink($C,$Lock,[bool]$Restore){
    Assert-ReviewLifecyclePath $C
    $s=(Read-ReviewLifecycleState $C $Lock).State
    if(-not $s.pending -or (Get-ReviewBinding $C $s.mode) -cne $s.binding){return 'RecoveryRequired'}
    $null=Get-ReviewAssets $C $s.active;$null=Get-ReviewAssets $C $s.pending.candidate
    $backup=Join-Path $C.Stage ($s.pending.id+'.old.lnk')
    if((Get-ReviewFileHash $backup 64KB) -cne $s.shortcut){return 'RecoveryRequired'}
    $current=Get-ReviewFileHash $C.Link 64KB
    if($Restore){
        if(-not $s.pending.health -or -not (Test-ReviewNativeProcessAbsent $s.pending.health)){return 'RecoveryRequired'}
        if($current -ceq $s.shortcut){return 'Restored'}
        if($current -cne $s.pending.candidateShortcut){return 'RecoveryRequired'}
        $source=$backup;$desired=$s.shortcut
    }else{
        if($s.pending.phase -cne 'HealthyReview' -or $current -cne $s.shortcut){return 'RecoveryRequired'}
        $source=$C.StageLink;$desired=$s.pending.candidateShortcut
    }
    if((Get-ReviewFileHash $source 64KB) -cne $desired){return 'RecoveryRequired'}
    $temp=Join-Path $C.Programs ('.review-'+[guid]::NewGuid().ToString('N')+'.lnk')
    try{
        [IO.File]::Copy($source,$temp,$false)
        if((Get-ReviewFileHash $temp 64KB) -cne $desired -or (Get-ReviewFileHash $C.Link 64KB) -cne $current){return 'RecoveryRequired'}
        [IO.File]::Replace($temp,$C.Link,[NullString]::Value)
        if((Get-ReviewFileHash $C.Link 64KB) -cne $desired){return 'RecoveryRequired'}
        if($Restore){return 'Restored'}else{return 'Selected'}
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function Get-ReviewNativeHealth([Diagnostics.Process]$Process,[string]$Marker,[string]$Nonce){
    # Real held child process, challenged Shown marker; not a status based on
    # path presence, process name, or an arbitrary PID supplied by caller.
    $Process.Refresh()
    if($Process.HasExited -or -not [IO.File]::Exists($Marker)){return $null}
    $f=[IO.FileStream]::new($Marker,'Open','Read','Read')
    try{
        if($f.Length -gt 1024){return $null}
        $r=[IO.StreamReader]::new($f);try{$actual=$r.ReadToEnd()}finally{$r.Dispose()}
    }finally{$f.Dispose()}
    if($actual -cne ($Nonce+'|'+$Process.Id+'|1|Managed Cafe')){return $null}
    $Process.Refresh()
    if($Process.HasExited){return $null}
    return @{pid=$Process.Id;started=$Process.StartTime.ToUniversalTime().Ticks;observed=[DateTime]::UtcNow.Ticks}
}
function Test-ReviewNativeProcessAbsent($Health){
    $p=$null
    try{
        $p=[Diagnostics.Process]::GetProcessById([int]$Health.pid)
        # A reused PID is not the process that produced the exact witness.
        return ($p.HasExited -or $p.StartTime.ToUniversalTime().Ticks -ne $Health.started)
    }catch [ArgumentException]{return $true}
    catch{return $false}
    finally{if($p){$p.Dispose()}}
}
function Complete-ReviewLifecycle($C,$Lock,[Diagnostics.Process]$Process,[string]$Marker,[bool]$Restore){
    $s=(Read-ReviewLifecycleState $C $Lock).State
    if(-not $s.pending -or (Get-ReviewBinding $C $s.mode) -cne $s.binding){return 'RecoveryRequired'}
    $null=Get-ReviewAssets $C $s.active;$null=Get-ReviewAssets $C $s.pending.candidate
    if($Restore){
        if(-not $s.pending.health -or -not (Test-ReviewNativeProcessAbsent $s.pending.health)){return 'RecoveryRequired'}
        if((Set-ReviewLifecycleLink $C $Lock $true) -cne 'Restored'){return 'RecoveryRequired'}
        $outcome=Invoke-ReviewLifecycleTransition $C $Lock Restore @{binding=$s.binding;id=$s.pending.id;observedShortcut=(Get-ReviewFileHash $C.Link 64KB);active=$s.active;candidateAbsent=$true}
    }else{
        $health=Get-ReviewNativeHealth $Process $Marker $s.pending.nonce
        if(-not $health -or $s.pending.phase -cne 'HealthyReview'){return 'RecoveryRequired'}
        $outcome=Invoke-ReviewLifecycleTransition $C $Lock Commit @{binding=$s.binding;id=$s.pending.id;observedShortcut=(Get-ReviewFileHash $C.Link 64KB);candidate=$s.pending.candidate;nonce=$s.pending.nonce;observedExactReady=$true;health=$health}
    }
    if($outcome -isnot [string] -and -not $outcome.State.pending){
        # Only remove the exact staged link after durable state is final.
        # Retain both assets and the original link backup. Unknown stage
        # bytes (including crash between final write and cleanup) defer.
        if((Get-ReviewFileHash $C.StageLink 64KB) -ceq $s.pending.candidateShortcut){[IO.File]::Delete($C.StageLink)}
    }
    return $outcome
}
Export-ModuleMember -Function @()
