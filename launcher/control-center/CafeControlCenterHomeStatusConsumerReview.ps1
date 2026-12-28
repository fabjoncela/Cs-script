# Source-only closed consumer contract. A future independently verified local
# Center host must admit the exact controller/status capability, capture fixed
# --home-status, and supply its own independently authenticated version pin.
# This module does not launch a host, acquire consent, select proofs, or write
# installation state. The original .19 selection remains untouched.

function ConvertFrom-CafeCenterHomeStatusReceipt([string]$Receipt,[string]$ExpectedController) {
    if($ExpectedController -cnotmatch '\A[a-f0-9]{64}\z' -or $Receipt.Length -gt 512){return}
    # Canonical producer output; matching closed JSON rejects duplicates and
    # extra fields before parsing (ConvertFrom-Json alone is not sufficient).
    if($Receipt -cmatch '\A\{"schema":1,"status":"(HomeStatusUnavailable|HomeRecoveryRequired|HomeRouteChanged|HomeStateChanged)"\}\z'){
        return [pscustomobject]@{Status=$Matches[1]}
    }
    if($Receipt -cnotmatch '\A\{"schema":1,"status":"HomeRuntimeVerified","version":"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}","agentDigest":"[a-f0-9]{64}","launcherDigest":"[a-f0-9]{64}","controllerDigest":"[a-f0-9]{64}"\}\z'){return}
    try{$r=ConvertFrom-Json -InputObject $Receipt -ErrorAction Stop}catch{return}
    if($r.controllerDigest -cne $ExpectedController){return}
    return [pscustomobject]@{Status='HomeRuntimeVerified';Version=$r.version;AgentDigest=$r.agentDigest;LauncherDigest=$r.launcherDigest;ControllerDigest=$r.controllerDigest}
}

# Inputs are held by an independently verified caller. The existing binding
# is a digest authority, not a semantic Controller version proof. The optional
# ControllerVersion is admitted only with an independent exact digest pin;
# never infer version from runtime or filename. Agent runtime proof does not
# imply a matching live process or ready check-in.
function Get-CafeCenterHomeStatusReviewProjection(
    [string]$Receipt,[string]$ExpectedController,[long]$ReceiptUtcTicks,[long]$NowUtcTicks,
    [string]$IndependentControllerVersion='', [string]$IndependentControllerDigest='',
    [string]$ObservedAgentBuild='', [bool]$AgentProcessMatched=$false,[bool]$AgentCheckInFresh=$false
){
    $unavailable=[pscustomobject]@{Cafe='Unknown';Agent='Unknown';Controller='Unknown';Starter='Unknown';AgentHealth='Not confirmed';Updates='Not checked';Reason='HomeStatusUnavailable'}
    if($ReceiptUtcTicks -le 0 -or $NowUtcTicks -lt $ReceiptUtcTicks -or $NowUtcTicks-$ReceiptUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks){return $unavailable}
    $r=ConvertFrom-CafeCenterHomeStatusReceipt $Receipt $ExpectedController
    if(-not $r){return $unavailable}
    if($r.Status -cne 'HomeRuntimeVerified'){$unavailable.Reason=$r.Status;return $unavailable}
    $controller='Unknown'
    if($IndependentControllerDigest -ceq $ExpectedController -and $IndependentControllerVersion -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){$controller=$IndependentControllerVersion}
    $health='Not confirmed'
    if($AgentProcessMatched -and $ObservedAgentBuild -cmatch '\A[a-f0-9]{12}\z' -and $ObservedAgentBuild -ceq $r.AgentDigest.Substring(0,12)){
        $health=if($AgentCheckInFresh){'Matching reported process and recent check-in'}else{'Matching reported process; check-in not confirmed'}
    }
    return [pscustomobject]@{Cafe=$r.Version;Agent=$r.Version;Controller=$controller;Starter='Unknown';AgentHealth=$health;Updates='Not checked';Reason='HomeRuntimeVerified'}
}
