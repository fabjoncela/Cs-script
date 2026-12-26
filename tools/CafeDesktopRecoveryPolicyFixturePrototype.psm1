#Requires -Version 5.1
# Disarmed policy fixture. Never imported by production; no I/O, launch,
# task, state, authority or consent. Inputs are synthetic evidence only.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Exact($A,$B){
    return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))
}
function Enum($Value,[string[]]$Choices){
    return ($Value -is [string] -and @($Choices|Where-Object {Exact $_ $Value}).Count -eq 1)
}
function Keys($Value,[string[]]$Names){
    if($Value -isnot [Collections.IDictionary] -or $Value.Count -ne $Names.Count){return $false}
    foreach($n in $Names){if(@($Value.Keys|Where-Object {Exact $_ $n}).Count -ne 1){return $false}}
    return $true
}
function Version($Text){
    if($Text -isnot [string] -or $Text -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return}
    $v=$null
    if(-not [version]::TryParse($Text,[ref]$v)){return}
    try{$null=[DateTime]::new($v.Major,$v.Minor,$v.Build);return $v}catch{return}
}
function Result([string]$Decision,[string]$Reason){
    return @{Decision=$Decision;Reason=$Reason;LaunchAuthorized=$false;StateChangeAuthorized=$false}
}
function Get-CafeDesktopRecoveryFixtureDecision($Evidence){
    $text=@('Scope','Family','CurrentOutcome','CurrentProof','CurrentVersion','HighWater','MinimumVersion',
        'PriorStatus','PriorVersion','PriorFamily','PriorOutcome','PortableStatus','PortableVersion','PortableFamily')
    $bool=@('ProtectedSelectionVerified','OwnerRouteVerified','IdleVerified','EffectsAbsent','PendingOrRecovery','ModeAndPairPreserved',
        'PriorHealthyReceiptVerified','PriorIdentityVerified','PriorCompatibilityVerified',
        'PortableEmergencyScopeVerified','PortableCompatibilityVerified','PortableNoHomeImpactVerified')
    try{
        if(-not (Keys $Evidence ($text+$bool)) -or -not (Exact $Evidence.Scope 'SyntheticDesktopRecoveryReviewV1')){return Result RepairRequired InvalidEvidence}
        foreach($k in $text){if($Evidence[$k] -isnot [string]){return Result RepairRequired InvalidEvidence}}
        foreach($k in $bool){if($Evidence[$k] -isnot [bool]){return Result RepairRequired InvalidEvidence}}
        if(-not (Enum $Evidence.Family @('Core','Home')) -or
           -not (Enum $Evidence.CurrentOutcome @('Ready','ClosedNormally','AcceptedUpdate','UserQuit','KnownPreDispatchFailure','FailedAfterDispatch','Unknown')) -or
           -not (Enum $Evidence.CurrentProof @('VerifiedHeld','Mismatch','Unknown')) -or
           -not (Enum $Evidence.PriorStatus @('Absent','VerifiedHealthyHeld','Mismatch','Unknown')) -or
           -not (Enum $Evidence.PriorOutcome @('NotAttempted','Ready','KnownPreDispatchFailure','FailedAfterDispatch','Unknown','AcceptedUpdate','UserQuit')) -or
           -not (Enum $Evidence.PortableStatus @('Absent','VerifiedHeld','Mismatch','Unknown'))){return Result RepairRequired InvalidEvidence}
        if(Enum $Evidence.CurrentOutcome @('Ready','ClosedNormally','AcceptedUpdate','UserQuit')){return Result NoFallback NormalOutcome}
        if(-not (Exact $Evidence.CurrentProof 'VerifiedHeld') -or -not $Evidence.ProtectedSelectionVerified -or -not $Evidence.OwnerRouteVerified -or -not $Evidence.ModeAndPairPreserved){
            return Result RepairRequired TrustOrIdentityNotVerified
        }
        if(-not (Exact $Evidence.CurrentOutcome 'KnownPreDispatchFailure') -or -not $Evidence.EffectsAbsent -or $Evidence.PendingOrRecovery -or -not $Evidence.IdleVerified){
            return Result NoFallback ActivityOrOutcomeUnconfirmed
        }
        $current=Version $Evidence.CurrentVersion;$high=Version $Evidence.HighWater;$floor=Version $Evidence.MinimumVersion
        if(-not $current -or -not $high -or -not $floor -or $current -lt $floor -or $high -lt $current){return Result RepairRequired VersionPolicyUnverified}
        # Protected history must actually say the exact prior slot was healthy.
        # Merely retained files or an older public release are not enough.
        if(Exact $Evidence.PriorStatus 'VerifiedHealthyHeld'){
            $prior=Version $Evidence.PriorVersion
            if(-not $prior -or $prior -ge $current -or $prior -lt $floor -or -not (Exact $Evidence.PriorFamily $Evidence.Family) -or
               -not $Evidence.PriorHealthyReceiptVerified -or -not $Evidence.PriorIdentityVerified -or -not $Evidence.PriorCompatibilityVerified){
                return Result RepairRequired PriorSlotUnverified
            }
            if(Exact $Evidence.PriorOutcome 'NotAttempted'){return Result TryRetainedManaged ExactHealthyPriorSlot}
            if(Enum $Evidence.PriorOutcome @('Ready','AcceptedUpdate','UserQuit')){return Result NoFallback PriorNormalOutcome}
            if(-not (Exact $Evidence.PriorOutcome 'KnownPreDispatchFailure')){return Result NoFallback PriorOutcomeUnconfirmed}
        }elseif(Exact $Evidence.PriorStatus 'Absent'){
            if($Evidence.PriorVersion -or $Evidence.PriorFamily -or $Evidence.PriorHealthyReceiptVerified -or $Evidence.PriorIdentityVerified -or $Evidence.PriorCompatibilityVerified -or
               -not (Exact $Evidence.PriorOutcome 'NotAttempted')){return Result RepairRequired InvalidPriorAbsence}
        }else{return Result RepairRequired PriorSlotUnverified}
        # Portable is a last-resort offer only, never a silent launch. Existing
        # transition/legacy BAT proof cannot substitute for emergency scope.
        if(Exact $Evidence.PortableStatus 'VerifiedHeld'){
            $portable=Version $Evidence.PortableVersion
            if(-not $portable -or $portable -lt $floor -or -not (Exact $Evidence.PortableFamily $Evidence.Family) -or
               -not $Evidence.PortableEmergencyScopeVerified -or -not $Evidence.PortableCompatibilityVerified -or -not $Evidence.PortableNoHomeImpactVerified){
                return Result RepairRequired PortableEmergencyUnverified
            }
            return Result OfferVerifiedPortableEmergency ExplicitLocalConsentRequired
        }
        return Result RepairRequired PortableEmergencyUnavailable
    }catch{return Result RepairRequired InvalidEvidence}
}
Export-ModuleMember -Function Get-CafeDesktopRecoveryFixtureDecision
