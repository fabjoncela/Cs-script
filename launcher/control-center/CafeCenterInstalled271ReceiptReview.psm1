#Requires -Version 5.1
# Private installed-only source review. This projection is consumed only by
# the separately attested, fixed installed-only host after held proof checks.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusConsumerReview.ps1')
# No transport launch/import here. The source fixture supplies only inert
# canonical receipt text matching the already-closed bounded transport.
function Test-CafeCenterInstalled271ScopeReview([System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After){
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

function Get-CafeCenterInstalled271ReceiptReview(
    [string]$Receipt,[long]$Started,[long]$Observed,
    [System.Collections.IDictionary]$Before,[System.Collections.IDictionary]$After
){
    $unavailable='InstalledProofUnavailable'
    $now=[DateTime]::UtcNow.Ticks;$budget=[TimeSpan]::FromSeconds(15).Ticks
    if($Started -le 0 -or $Observed -lt $Started -or $Observed -gt $now -or
       $now-$Started -gt $budget -or $now-$Observed -gt $budget -or
       -not(Test-CafeCenterInstalled271ScopeReview $Before $After)){return $unavailable}
    $status=ConvertFrom-CafeCenterHomeStatusReceipt $Receipt '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
    if(-not $status -or $status.Status -cne 'HomeRuntimeVerified' -or $status.Version -cne '2026.12.27.1' -or
       $status.AgentDigest -cne 'ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98' -or
       $status.LauncherDigest -cne '67dfefce74b47d5277435ab5bc376ef0bdb1f4c1956006782398dfc0a0938754'){return $unavailable}
    return ('{"schema":1,"status":"InstalledProofOnlyV1","runtime":"2026.12.27.1","agent":"2026.12.27.1","controller":"2026.12.26.6","observedUtcTicks":'+$Observed.ToString([Globalization.CultureInfo]::InvariantCulture)+'}')
}
# Parse the outer host output only as a structural display candidate. There
# is deliberately no accepted native host identity or production UI route.
# The future consumer must independently hold and attest an exact host before
# invoking this function, never pass a local/server/self-reported version.
function Get-CafeCenterInstalled271DisplayReview([string]$ClosedReceipt,[long]$NowUtcTicks){
    $row=[ordered]@{InstalledProofState='Unknown';InstalledCafe='Unknown';InstalledAgent='Unknown';InstalledController='Unknown';
        AgentHealth='Unknown';LiveLease='Unknown';Starter='Unknown';Updates='Not checked';ControlsEnabled=$false;OperationAuthority='None';Admission='ReviewOnly';ObservedUtcTicks=0L}
    if($ClosedReceipt.Length -gt 256 -or $ClosedReceipt -cnotmatch '\A\{"schema":1,"status":"InstalledProofOnlyV1","runtime":"2026\.12\.27\.1","agent":"2026\.12\.27\.1","controller":"2026\.12\.26\.6","observedUtcTicks":(?<ticks>[1-9][0-9]{17})\}\z'){return [pscustomobject]$row}
    $observed=[long]0
    if(-not [long]::TryParse($Matches.ticks,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$observed) -or
       $observed -gt $NowUtcTicks -or $NowUtcTicks-$observed -gt [TimeSpan]::FromSeconds(15).Ticks){return [pscustomobject]$row}
    $row.InstalledProofState='InstalledReceiptShapeReviewOnly';$row.InstalledCafe='2026.12.27.1';$row.InstalledAgent='2026.12.27.1';$row.InstalledController='2026.12.26.6';$row.ObservedUtcTicks=$observed
    return [pscustomobject]$row
}
# Structural review only. No production host admission is implemented.
Export-ModuleMember -Function @()
