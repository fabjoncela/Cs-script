#Requires -Version 5.1
# Private, source-only exact observation seam for the separately verified
# .26.6 controller and retained .26.10 runtime. Never import on a live host:
# a future independently attested native host must embed the reviewed closed
# consumer/transport and hold/revalidate the actual scope before calling.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusConsumerReview.ps1')
# No transport launch/import here. The source fixture supplies only inert
# canonical receipt text matching the already-closed bounded transport.
function Test-CafeCenterOwner26_6ScopeReview([System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After){
    # Structural snapshot comparison only; not a grant. Native host is solely
    # responsible for authenticating the exact current owner and held files.
    $keys=@('Owner','Mode','Controller','Pair','Binding','Route','Shortcut','Capabilities','Pending')
    foreach($row in @($Before,$After)){
        if(-not $row -or $row.Count -ne $keys.Count){return $false}
        foreach($key in $keys){if($key -cnotin @($row.Keys)){return $false}}
        if($row.Owner -isnot [string] -or $row.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $row.Mode -isnot [string] -or -not [string]::Equals($row.Mode,'Home',[StringComparison]::Ordinal) -or
           $row.Controller -isnot [string] -or $row.Controller -cne '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894' -or
           $row.Capabilities -isnot [string] -or -not [string]::Equals($row.Capabilities,'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate',[StringComparison]::Ordinal) -or
           $row.Pending -isnot [bool] -or $row.Pending){return $false}
        foreach($key in 'Pair','Binding','Route','Shortcut'){if($row[$key] -isnot [string] -or $row[$key] -cnotmatch '\A[a-f0-9]{64}\z'){return $false}}
    }
    foreach($key in $keys){if($key -ceq 'Pending'){if($Before[$key] -ne $After[$key]){return $false}}elseif(-not [string]::Equals($Before[$key],$After[$key],[StringComparison]::Ordinal)){return $false}}
    return $true
}
function Get-CafeCenterOwner26_6NativeObservationReview(
    [string]$ClosedReceipt,[long]$CaptureStartedUtcTicks,[long]$ObservedUtcTicks,
    [System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After
){
    # Existing transport closes stdout before parsing. No status projection
    # alone may authorize a controller version or an Owner review receipt.
    $now=[DateTime]::UtcNow.Ticks
    if($ObservedUtcTicks -le 0 -or $ObservedUtcTicks -gt $now -or $now-$ObservedUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks -or
       $CaptureStartedUtcTicks -le 0 -or $now-$CaptureStartedUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks -or $ObservedUtcTicks -lt $CaptureStartedUtcTicks -or
       $ObservedUtcTicks-$CaptureStartedUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks -or
       -not(Test-CafeCenterOwner26_6ScopeReview $Before $After)){return 'OwnerScopeOrFreshnessUnavailableReviewOnly'}
    $status=ConvertFrom-CafeCenterHomeStatusReceipt $ClosedReceipt '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
    if(-not $status -or $status.Status -cne 'HomeRuntimeVerified'){return 'NativeReceiptUnavailableReviewOnly'}
    # The receipt version is the retained runtime version, never the new
    # controller version. Check exact Agent and launcher subject digests too.
    if($status.Version -cne '2026.12.26.10' -or
       $status.AgentDigest -cne 'ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98' -or
       $status.LauncherDigest -cne '887bb2600dc0e2835ca17746bf83eecc07b7f0885cced21026fb95be90c467da'){
        return 'DistinctRuntimeIdentityMismatchReviewOnly'
    }
    # This exact structural observation is not a proof, consent, health
    # witness, acceptance, journal record or production activation token.
    return 'ExactDistinctNativeReceiptAndScopeReviewOnly'
}
Export-ModuleMember -Function @()
