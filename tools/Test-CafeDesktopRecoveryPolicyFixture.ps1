#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeDesktopRecoveryPolicyFixturePrototype.psm1') -Force
function Assert($Value,[string]$Message){if(-not $Value){throw $Message}}
function Check($E,[string]$Expected){
    $d=Get-CafeDesktopRecoveryFixtureDecision $E
    Assert ($d.Decision -ceq $Expected -and $d.LaunchAuthorized -is [bool] -and -not $d.LaunchAuthorized -and
            $d.StateChangeAuthorized -is [bool] -and -not $d.StateChangeAuthorized -and $d.Count -eq 4) ('Unexpected synthetic decision: '+$Expected)
}
foreach($family in @('Home','Core')){
    $base=@{Scope='SyntheticDesktopRecoveryReviewV1';Family=$family;CurrentOutcome='KnownPreDispatchFailure';CurrentProof='VerifiedHeld';CurrentVersion='2026.12.26.8';HighWater='2026.12.26.9';MinimumVersion='2026.12.24.8';
      PriorStatus='VerifiedHealthyHeld';PriorVersion='2026.12.26.7';PriorFamily=$family;PriorOutcome='NotAttempted';PortableStatus='VerifiedHeld';PortableVersion='2026.12.25.3';PortableFamily=$family;
      ProtectedSelectionVerified=$true;OwnerRouteVerified=$true;IdleVerified=$true;EffectsAbsent=$true;PendingOrRecovery=$false;ModeAndPairPreserved=$true;
      PriorHealthyReceiptVerified=$true;PriorIdentityVerified=$true;PriorCompatibilityVerified=$true;PortableEmergencyScopeVerified=$true;PortableCompatibilityVerified=$true;PortableNoHomeImpactVerified=$true}
    Check $base TryRetainedManaged
    foreach($s in @('Ready','ClosedNormally','AcceptedUpdate','UserQuit','FailedAfterDispatch','Unknown')){
        $x=$base.Clone();$x.CurrentOutcome=$s;Check $x NoFallback
    }
    foreach($s in @('Mismatch','Unknown')){$x=$base.Clone();$x.CurrentProof=$s;Check $x RepairRequired}
    foreach($k in @('ProtectedSelectionVerified','OwnerRouteVerified','ModeAndPairPreserved')){$x=$base.Clone();$x[$k]=$false;Check $x RepairRequired}
    foreach($k in @('IdleVerified','EffectsAbsent')){$x=$base.Clone();$x[$k]=$false;Check $x NoFallback}
    $x=$base.Clone();$x.PendingOrRecovery=$true;Check $x NoFallback
    foreach($k in @('PriorHealthyReceiptVerified','PriorIdentityVerified','PriorCompatibilityVerified')){$x=$base.Clone();$x[$k]=$false;Check $x RepairRequired}
    foreach($s in @('Mismatch','Unknown')){$x=$base.Clone();$x.PriorStatus=$s;Check $x RepairRequired}
    foreach($s in @('Ready','AcceptedUpdate','UserQuit','Unknown','FailedAfterDispatch')){$x=$base.Clone();$x.PriorOutcome=$s;Check $x NoFallback}
    $x=$base.Clone();$x.HighWater='2026.12.26.7';Check $x RepairRequired
    $x=$base.Clone();$x.PriorVersion='2026.12.24.7';Check $x RepairRequired
    $x=$base.Clone();$x.PriorVersion=$x.CurrentVersion;Check $x RepairRequired
    $x=$base.Clone();$x.PriorFamily=if($family -ceq 'Home'){'Core'}else{'Home'};Check $x RepairRequired
    $x=$base.Clone();$x.PriorOutcome='KnownPreDispatchFailure';Check $x OfferVerifiedPortableEmergency
    foreach($k in @('PortableEmergencyScopeVerified','PortableCompatibilityVerified','PortableNoHomeImpactVerified')){
        $y=$x.Clone();$y[$k]=$false;Check $y RepairRequired
    }
    foreach($s in @('Absent','Mismatch','Unknown')){$y=$x.Clone();$y.PortableStatus=$s;Check $y RepairRequired}
    $y=$x.Clone();$y.PortableVersion='2026.12.24.7';Check $y RepairRequired
    $y=$x.Clone();$y.PortableFamily=if($family -ceq 'Home'){'Core'}else{'Home'};Check $y RepairRequired
    # A genuinely absent prior may lead only to the verified emergency offer,
    # not to directory scanning, arbitrary old versions or ordinary portable.
    $x=$base.Clone();$x.PriorStatus='Absent';$x.PriorVersion='';$x.PriorFamily='';$x.PriorHealthyReceiptVerified=$false;$x.PriorIdentityVerified=$false;$x.PriorCompatibilityVerified=$false
    Check $x OfferVerifiedPortableEmergency
    $x.PortableStatus='Absent';Check $x RepairRequired
    $x=$base.Clone();$x.PriorStatus='Absent';Check $x RepairRequired
    $x=$base.Clone();$x.IdleVerified='true';Check $x RepairRequired
    $x=$base.Clone();$x.CurrentOutcome='KnownPreDispatch'+[char]0xad+'Failure';Check $x RepairRequired
    $x=$base.Clone();$x.Remove('CurrentProof');Check $x RepairRequired
    $x=$base.Clone();$x['PortableConsent']=$true;Check $x RepairRequired
}
Write-Output 'PASS: disarmed Core/Home current -> exact prior -> explicit verified emergency offer; unknown, side effects, mode/trust/rollback floor refused. No launch/state authority.'
