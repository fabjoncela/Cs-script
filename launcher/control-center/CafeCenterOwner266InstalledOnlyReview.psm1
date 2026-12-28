#Requires -Version 5.1
# Pure display-only review seam. This module is not an admitted native host or
# action gateway; it has no IO, launch, owner-consent or installation route.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:ScopeReview=Import-Module (Join-Path $PSScriptRoot 'CafeCenterOwner26_6NativeObservationReview.psm1') -PassThru -DisableNameChecking

function Get-CafeCenterOwner266InstalledOnlyReview(
    [string]$ClosedReceipt,[long]$CaptureStartedUtcTicks,[long]$ObservedUtcTicks,
    [System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After,
    $IdleScopeConfirmed
){
    # Future independently attested caller must establish current mode, owner,
    # actual held proof, no active action and bounded before/after scope.
    # This structural projection is never such evidence or an authorization.
    $display=[ordered]@{
        Schema=1;Status='InstalledHomeProofUnavailableStatusOnly';InstalledProofState='Unknown';
        InstalledCafe='Unknown';InstalledAgent='Unknown';InstalledController='Unknown';
        Starter='Unknown';LiveLease='Unknown';AgentHealth='Unknown';Updates='Not checked';
        ControlsEnabled=$false;OperationAuthority='None';ObservedUtcTicks=0L
    }
    if($IdleScopeConfirmed -isnot [bool] -or -not $IdleScopeConfirmed){return [pscustomobject]$display}
    $result=& $script:ScopeReview {
        param($r,$s,$o,$a,$b)
        Get-CafeCenterOwner26_6NativeObservationReview $r $s $o $a $b
    } $ClosedReceipt $CaptureStartedUtcTicks $ObservedUtcTicks $Before $After
    if($result -cne 'ExactDistinctNativeReceiptAndScopeReviewOnly'){return [pscustomobject]$display}
    # The original pure seam checks exact .26.10 runtime, subject digests, and
    # independently pinned .26.6 Controller digest. A standalone status receipt
    # cannot prove the live controller holds its lifetime handoff lock.
    $display.Status='InstalledHomeProofVerifiedStatusOnly'
    $display.InstalledProofState='VerifiedInstalledOnly'
    $display.InstalledCafe='2026.12.26.10'
    $display.InstalledAgent='2026.12.26.10'
    $display.InstalledController='2026.12.26.6'
    $display.ObservedUtcTicks=$ObservedUtcTicks
    return [pscustomobject]$display
}

# No caller can import a production status or authority entry point.
Export-ModuleMember -Function @()
