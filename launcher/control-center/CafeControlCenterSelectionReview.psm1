#Requires -Version 5.1
# Protected independent Control Center selection/journal model. All persistence
# is confined to an explicit disposable review root. No production selection,
# shortcut execution/replacement, binding change or update discovery is wired.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Proof=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterIndependentProof.psm1') -PassThru -DisableNameChecking
$script:Utf=[Text.UTF8Encoding]::new($false,$true)

function Get-CenterReviewDigest([byte[]]$Bytes){& $script:Core {param($b) Get-CafeManagedSHA $b} $Bytes}
function Get-CenterReviewVersion([string]$Version){& $script:Proof {param($v) Get-CafeCenterIndependentVersion $v} $Version}
function Get-CenterReviewField($Object,[string]$Name){
    if($Object -is [System.Collections.IDictionary]){return $Object[$Name]}
    if($Object -and $Object.PSObject.Properties[$Name]){return $Object.$Name}
}
function Assert-CenterReviewFields($Object,[string[]]$Names){
    if($Object -is [System.Collections.IDictionary]){$actual=@($Object.Keys)}
    elseif($Object -is [pscustomobject]){$actual=@($Object.PSObject.Properties.Name)}
    else{throw 'Expected protected Control Center record.'}
    if($actual.Count -ne $Names.Count){throw 'Unexpected Control Center record fields.'}
    foreach($n in $actual){if($n -cnotin $Names){throw 'Unexpected Control Center field.'}}
}
function ConvertTo-CenterReviewCoordinates($Value){
    Assert-CenterReviewFields $Value @('family','version','source','companion','proof')
    $family=Get-CenterReviewField $Value family;$version=Get-CenterReviewField $Value version;$source=Get-CenterReviewField $Value source
    $companion=Get-CenterReviewField $Value companion;$proof=Get-CenterReviewField $Value proof
    if($family -isnot [string] -or $family -cnotin @('Home','Core','ControlCenter') -or $version -isnot [string] -or
       $source -isnot [string] -or $source -cnotmatch '\A[a-f0-9]{40}\z' -or $companion -isnot [string] -or $companion -cnotmatch '\A[a-f0-9]{64}\z' -or
       $proof -isnot [string] -or $proof -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid exact Control Center coordinates.'}
    $null=Get-CenterReviewVersion $version
    return [ordered]@{family=$family;version=$version;source=$source;companion=$companion;proof=$proof}
}
function ConvertTo-CenterReviewHealth($Evidence){
    Assert-CenterReviewFields $Evidence @('pid','started','observed')
    $pidValue=Get-CenterReviewField $Evidence pid;$started=Get-CenterReviewField $Evidence started;$observed=Get-CenterReviewField $Evidence observed
    if($pidValue -isnot [int] -or $pidValue -lt 1 -or $started -isnot [long] -or $observed -isnot [long] -or
       $started -lt 1 -or $observed -lt $started -or $observed -gt [DateTime]::UtcNow.Ticks){throw 'Invalid exact review launch witness.'}
    return [ordered]@{pid=$pidValue;started=$started;observed=$observed}
}
function ConvertTo-CenterReviewState($Value,[string]$Owner){
    Assert-CenterReviewFields $Value @('schema','scope','owner','mode','verifier','root','active','previous','previousShortcut','high','binding','shortcut','pending')
    $schema=Get-CenterReviewField $Value schema;$scope=Get-CenterReviewField $Value scope;$user=Get-CenterReviewField $Value owner;$mode=Get-CenterReviewField $Value mode
    $verifier=Get-CenterReviewField $Value verifier;$root=Get-CenterReviewField $Value root;$high=Get-CenterReviewField $Value high
    $binding=Get-CenterReviewField $Value binding;$shortcut=Get-CenterReviewField $Value shortcut
    if($schema -isnot [int] -or $schema -ne 1 -or $scope -cne 'CafeControlCenterSelectionReview' -or $user -cne $Owner -or
       $Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $mode -cnotin @('Home','Core') -or
       $verifier -isnot [string] -or $verifier -cnotmatch '\A[a-f0-9]{64}\z' -or $root -isnot [string] -or $root -cnotmatch '\A[a-f0-9]{64}\z' -or
       $high -isnot [string] -or $binding -isnot [string] -or ($binding -and $binding -cnotmatch '\A[a-f0-9]{64}\z') -or
       ($mode -ceq 'Core' -and $binding) -or $shortcut -isnot [string] -or $shortcut -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Protected selection authority mismatch.'}
    $active=ConvertTo-CenterReviewCoordinates (Get-CenterReviewField $Value active)
    if($active.family -cnotin @($mode,'ControlCenter') -or (Get-CenterReviewVersion $high) -lt (Get-CenterReviewVersion $active.version)){throw 'Selection version or family mismatch.'}
    $previous=$null;$prior=Get-CenterReviewField $Value previous;$previousShortcut=Get-CenterReviewField $Value previousShortcut
    if($previousShortcut -isnot [string] -or ($null -eq $prior -and $previousShortcut) -or
       ($null -ne $prior -and ($previousShortcut -cnotmatch '\A[a-f0-9]{64}\z' -or $previousShortcut -ceq $shortcut))){throw 'Previous shortcut identity mismatch.'}
    if($null -ne $prior){
        $previous=ConvertTo-CenterReviewCoordinates $prior
        if($previous.family -cnotin @($mode,'ControlCenter') -or $previous.companion -ceq $active.companion -or
           (Get-CenterReviewVersion $previous.version) -gt (Get-CenterReviewVersion $high)){throw 'Previous selection mismatch.'}
    }
    $pending=$null;$inputPending=Get-CenterReviewField $Value pending
    if($null -ne $inputPending){
        Assert-CenterReviewFields $inputPending @('id','phase','candidate','candidateShortcut','nonce','health')
        $id=Get-CenterReviewField $inputPending id;$phase=Get-CenterReviewField $inputPending phase;$nonce=Get-CenterReviewField $inputPending nonce
        $candidateShortcut=Get-CenterReviewField $inputPending candidateShortcut
        $candidate=ConvertTo-CenterReviewCoordinates (Get-CenterReviewField $inputPending candidate)
        if($id -isnot [string] -or $id -cnotmatch '\A[a-f0-9]{32}\z' -or $nonce -isnot [string] -or $nonce -cnotmatch '\A[a-f0-9]{64}\z' -or
           $phase -cnotin @('Prepared','HealthyReview') -or $candidateShortcut -isnot [string] -or $candidateShortcut -cnotmatch '\A[a-f0-9]{64}\z' -or
           $candidateShortcut -ceq $shortcut -or $candidate.family -cne 'ControlCenter' -or $candidate.companion -ceq $active.companion -or
           $candidate.version -cne $high -or (Get-CenterReviewVersion $candidate.version) -le (Get-CenterReviewVersion $active.version)){throw 'Invalid pending Control Center transaction.'}
        $health=$null;$suppliedHealth=Get-CenterReviewField $inputPending health
        if($phase -ceq 'Prepared' -and $null -ne $suppliedHealth){throw 'Prepared transaction cannot contain health.'}
        if($phase -ceq 'HealthyReview'){$health=ConvertTo-CenterReviewHealth $suppliedHealth}
        $pending=[ordered]@{id=$id;phase=$phase;candidate=$candidate;candidateShortcut=$candidateShortcut;nonce=$nonce;health=$health}
    }
    return [ordered]@{schema=1;scope='CafeControlCenterSelectionReview';owner=$user;mode=$mode;verifier=$verifier;root=$root;active=$active;previous=$previous;previousShortcut=$previousShortcut;high=$high;binding=$binding;shortcut=$shortcut;pending=$pending}
}
function Get-CenterReviewContext([string]$Root){
    # Never allow this disposable model to touch installed receipts or routes.
    $canonical=& $script:Core {param($p) Get-CafeManagedRoot $p} $Root
    $parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if($canonical -ine $Root -or [IO.Path]::GetDirectoryName($canonical) -ine $parent -or [IO.Path]::GetFileName($canonical) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Use a new isolated Control Center review root.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{$owner=$identity.User.Value}finally{$identity.Dispose()}
    if($owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){throw 'Expected disposable personal Windows owner.'}
    return @{Root=$canonical;Owner=$owner;File=(Join-Path $canonical 'selection-review.v1');Lock=(Join-Path $canonical 'selection-review.lock');Entropy=$script:Utf.GetBytes('CafeControlCenterSelectionReview-v1|'+$canonical.ToUpperInvariant()+'|'+$owner)}
}
function Assert-CenterReviewLock($Context,[IO.FileStream]$Lock){
    if(-not $Lock -or -not $Lock.CanWrite -or $Lock.Name -ine $Context.Lock){throw 'Exact review transaction lock required.'}
    # A second writer must be excluded. This proves the supplied handle is
    # held with deny-share semantics rather than trusting a path string.
    $other=$null;$blocked=$false
    try{$other=[IO.FileStream]::new($Context.Lock,'Open','ReadWrite','ReadWrite')}catch [IO.IOException]{$blocked=$true}
    finally{if($other){$other.Dispose()}}
    if(-not $blocked){throw 'Review lock is not exclusive.'}
}
function Read-CenterReviewState($Context,[IO.FileStream]$Lock){
    Assert-CenterReviewLock $Context $Lock
    $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 64KB)} $Context.File
    Add-Type -AssemblyName System.Security
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf.GetString($clear)
        $record=ConvertTo-CenterReviewState (ConvertFrom-Json -InputObject $raw) $Context.Owner
        if((ConvertTo-Json -InputObject $record -Compress -Depth 8) -cne $raw){throw 'Protected selection is not canonical.'}
        return @{State=$record;Digest=(Get-CenterReviewDigest $sealed)}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Write-CenterReviewState($Context,[IO.FileStream]$Lock,$State,[string]$PreviousDigest){
    Assert-CenterReviewLock $Context $Lock
    $record=ConvertTo-CenterReviewState $State $Context.Owner
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Context.File
    if([IO.File]::Exists($Context.File)){
        if($PreviousDigest -cnotmatch '\A[a-f0-9]{64}\z' -or (Read-CenterReviewState $Context $Lock).Digest -cne $PreviousDigest){throw 'Review state changed after read.'}
    }elseif($PreviousDigest){throw 'Review state unexpectedly absent.'}
    Add-Type -AssemblyName System.Security
    $clear=$script:Utf.GetBytes((ConvertTo-Json -InputObject $record -Compress -Depth 8))
    try{$sealed=[Security.Cryptography.ProtectedData]::Protect($clear,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}finally{[Array]::Clear($clear,0,$clear.Length)}
    $temp=Join-Path $Context.Root ('.selection-'+[guid]::NewGuid().ToString('N')+'.tmp');$created=$false
    try{
        $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None');$created=$true
        try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        if($PreviousDigest){
            if((Read-CenterReviewState $Context $Lock).Digest -cne $PreviousDigest){throw 'Review state changed before replacement.'}
            [IO.File]::Replace($temp,$Context.File,[NullString]::Value);$created=$false
        }else{[IO.File]::Move($temp,$Context.File);$created=$false}
        return (Read-CenterReviewState $Context $Lock)
    }finally{if($created -and [IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function New-CenterReviewSelection($Context,[IO.FileStream]$Lock,$Baseline,[string]$Mode,[string]$Verifier,[string]$Root,[string]$Binding,[string]$Shortcut){
    # In production the baseline must be reverified under its original proof
    # policy and explicit local owner opt-in. This review primitive only
    # models the already-approved coordinate set in a disposable directory.
    $base=ConvertTo-CenterReviewCoordinates $Baseline
    $state=[ordered]@{schema=1;scope='CafeControlCenterSelectionReview';owner=$Context.Owner;mode=$Mode;verifier=$Verifier;root=$Root;
        active=$base;previous=$null;previousShortcut='';high=$base.version;binding=$Binding;shortcut=$Shortcut;pending=$null}
    return Write-CenterReviewState $Context $Lock $state ''
}
function Invoke-CenterReviewTransition($Context,[IO.FileStream]$Lock,[ValidateSet('Prepare','VerifyHealth','Commit','Restore')][string]$Operation,$Evidence){
    $read=Read-CenterReviewState $Context $Lock;$state=$read.State
    # All observations here are explicitly inert review witnesses. An actual
    # helper must substitute freshly held file/shortcut/launch observations,
    # real proof verification and a protected owner opt-in before wiring.
    $observedBinding=Get-CenterReviewField $Evidence binding
    if($null -eq $Evidence -or $observedBinding -isnot [string] -or $observedBinding -cne $state.binding){return 'BindingChanged'}
    if($Operation -ceq 'Prepare'){
        if($state.pending){return 'RecoveryRequired'}
        Assert-CenterReviewFields $Evidence @('binding','observedShortcut','candidateShortcut','candidate')
        if($Evidence.observedShortcut -cne $state.shortcut){return 'SelectionChanged'}
        $candidate=ConvertTo-CenterReviewCoordinates $Evidence.candidate
        if($candidate.family -cne 'ControlCenter' -or (Get-CenterReviewVersion $candidate.version) -le (Get-CenterReviewVersion $state.high)){return 'VersionRejected'}
        if($candidate.companion -ceq $state.active.companion -or $Evidence.candidateShortcut -cnotmatch '\A[a-f0-9]{64}\z' -or $Evidence.candidateShortcut -ceq $state.shortcut){return 'CandidateRejected'}
        $state.high=$candidate.version
        $nonceBytes=[byte[]]::new(32);$rng=[Security.Cryptography.RandomNumberGenerator]::Create()
        try{$rng.GetBytes($nonceBytes);$nonce=[BitConverter]::ToString($nonceBytes).Replace('-','').ToLowerInvariant()}finally{$rng.Dispose()}
        $state.pending=[ordered]@{id=[guid]::NewGuid().ToString('N');phase='Prepared';candidate=$candidate;candidateShortcut=$Evidence.candidateShortcut;nonce=$nonce;health=$null}
        return Write-CenterReviewState $Context $Lock $state $read.Digest
    }
    if(-not $state.pending -or (Get-CenterReviewField $Evidence id) -cne $state.pending.id){return 'RecoveryRequired'}
    if($Operation -ceq 'VerifyHealth'){
        Assert-CenterReviewFields $Evidence @('binding','id','observedShortcut','nonce','candidate','observedExactReady','health')
        if($state.pending.phase -cne 'Prepared' -or $Evidence.observedShortcut -cne $state.shortcut -or $Evidence.nonce -cne $state.pending.nonce -or
           $Evidence.observedExactReady -isnot [bool] -or -not $Evidence.observedExactReady -or
           (ConvertTo-Json -InputObject (ConvertTo-CenterReviewCoordinates $Evidence.candidate) -Compress) -cne (ConvertTo-Json -InputObject $state.pending.candidate -Compress)){return 'HealthNotVerified'}
        $witness=ConvertTo-CenterReviewHealth $Evidence.health
        if(([DateTime]::UtcNow.Ticks-$witness.observed) -gt [TimeSpan]::FromSeconds(15).Ticks){return 'HealthNotVerified'}
        $state.pending.health=$witness
        $state.pending.phase='HealthyReview'
    }elseif($Operation -ceq 'Commit'){
        Assert-CenterReviewFields $Evidence @('binding','id','observedShortcut','nonce','candidate','observedExactReady','health')
        if($state.pending.phase -cne 'HealthyReview' -or $Evidence.observedShortcut -cne $state.pending.candidateShortcut -or
           $Evidence.nonce -cne $state.pending.nonce -or $Evidence.observedExactReady -isnot [bool] -or -not $Evidence.observedExactReady -or
           (ConvertTo-Json -InputObject (ConvertTo-CenterReviewCoordinates $Evidence.candidate) -Compress) -cne (ConvertTo-Json -InputObject $state.pending.candidate -Compress)){return 'RecoveryRequired'}
        $witness=ConvertTo-CenterReviewHealth $Evidence.health
        if($witness.pid -ne $state.pending.health.pid -or $witness.started -ne $state.pending.health.started -or
           $witness.observed -lt $state.pending.health.observed -or ([DateTime]::UtcNow.Ticks-$witness.observed) -gt [TimeSpan]::FromSeconds(15).Ticks){return 'RecoveryRequired'}
        $state.previous=$state.active;$state.previousShortcut=$state.shortcut;$state.active=$state.pending.candidate;$state.shortcut=$state.pending.candidateShortcut;$state.pending=$null
    }else{
        Assert-CenterReviewFields $Evidence @('binding','id','observedShortcut','active','candidateAbsent')
        if($Evidence.observedShortcut -cne $state.shortcut -or $Evidence.candidateAbsent -isnot [bool] -or -not $Evidence.candidateAbsent -or
           (ConvertTo-Json -InputObject (ConvertTo-CenterReviewCoordinates $Evidence.active) -Compress) -cne (ConvertTo-Json -InputObject $state.active -Compress)){return 'RecoveryRequired'}
        # Preserve the attempted high water version; never replay uncertain
        # or failed selection automatically. Exact old selection remains.
        $state.pending=$null
    }
    return Write-CenterReviewState $Context $Lock $state $read.Digest
}
# No public activation command. Private primitives are exercised by the
# disposable module-scope fixture only; a later reviewed adapter must wire them.
Export-ModuleMember -Function @()