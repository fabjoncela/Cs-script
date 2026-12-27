#Requires -Version 5.1
# Private, source-only exact observation seam for the separately verified
# .26.3 controller and retained .26.2 runtime. Never import on a live host:
# a future independently attested native host must embed the reviewed closed
# consumer/transport and hold/revalidate the actual scope before calling.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusConsumerReview.ps1')
# No transport launch/import here. The source fixture supplies only inert
# canonical receipt text matching the already-closed bounded transport.
function Test-CafeCenterOwner26_3ScopeReview([System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After){
    # Structural snapshot comparison only; not a grant. Native host is solely
    # responsible for authenticating the exact current owner and held files.
    $keys=@('Owner','Mode','Controller','Pair','Binding','Route','Shortcut','Capabilities','Pending')
    foreach($row in @($Before,$After)){
        if(-not $row -or $row.Count -ne $keys.Count){return $false}
        foreach($key in $keys){if($key -cnotin @($row.Keys)){return $false}}
        if($row.Owner -isnot [string] -or $row.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $row.Mode -isnot [string] -or $row.Mode -cne 'Home' -or
           $row.Controller -isnot [string] -or $row.Controller -cne 'ee496d54748296aaf55105c086ead79b3b7cad27e50abe0306cb70857c9fc539' -or
           $row.Capabilities -isnot [string] -or $row.Capabilities -cne 'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate' -or
           $row.Pending -isnot [bool] -or $row.Pending){return $false}
        foreach($key in 'Pair','Binding','Route','Shortcut'){if($row[$key] -isnot [string] -or $row[$key] -cnotmatch '\A[a-f0-9]{64}\z'){return $false}}
    }
    foreach($key in $keys){if($Before[$key] -cne $After[$key]){return $false}}
    return $true
}
function Get-CafeCenterOwner26_3NativeObservationReview(
    [string]$ClosedReceipt,[long]$CaptureStartedUtcTicks,[long]$ObservedUtcTicks,
    [System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After
){
    # Existing transport closes stdout before parsing. No status projection
    # alone may authorize a controller version or an Owner review receipt.
    $now=[DateTime]::UtcNow.Ticks
    if($ObservedUtcTicks -le 0 -or $ObservedUtcTicks -gt $now -or $now-$ObservedUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks -or
       $CaptureStartedUtcTicks -le 0 -or $ObservedUtcTicks -lt $CaptureStartedUtcTicks -or
       $ObservedUtcTicks-$CaptureStartedUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks -or
       -not(Test-CafeCenterOwner26_3ScopeReview $Before $After)){return 'OwnerScopeOrFreshnessUnavailableReviewOnly'}
    $status=ConvertFrom-CafeCenterHomeStatusReceipt $ClosedReceipt 'ee496d54748296aaf55105c086ead79b3b7cad27e50abe0306cb70857c9fc539'
    if(-not $status -or $status.Status -cne 'HomeRuntimeVerified'){return 'NativeReceiptUnavailableReviewOnly'}
    # The receipt version is the retained runtime version, never the new
    # controller version. Check exact Agent and launcher subject digests too.
    if($status.Version -cne '2026.12.26.2' -or
       $status.AgentDigest -cne '030f257bbc4f9cd33520690912ac42bec27d6d2d58a9abfa0c75111848338744' -or
       $status.LauncherDigest -cne '034a595e00bcf2183d29a752581db7d988d42d3ea36ed4bf5917dcde68d6018b'){
        return 'DistinctRuntimeIdentityMismatchReviewOnly'
    }
    # This exact structural observation is not a proof, consent, health
    # witness, acceptance, journal record or production activation token.
    return 'ExactDistinctNativeReceiptAndScopeReviewOnly'
}
Export-ModuleMember -Function @()
