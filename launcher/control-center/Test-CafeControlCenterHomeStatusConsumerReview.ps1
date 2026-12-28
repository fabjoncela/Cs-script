#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeProofStatus.ps1')
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusConsumerReview.ps1')
function Assert-Equal($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
$controller='c'*64
$agent='a'*64
$v='2026.12.25.10'
$fixture=[pscustomobject][ordered]@{Status='HomeRuntimeVerified';Version=$v;AgentDigest=$agent;LauncherDigest=('b'*64);ControllerDigest=$controller}
$wire=ConvertTo-CafeHomeControllerStatusReceipt $fixture $controller
$now=[DateTime]::UtcNow.Ticks
$r=ConvertFrom-CafeCenterHomeStatusReceipt $wire $controller
Assert-Equal $r.Version $v 'closed native receipt accepted'
Assert-Equal $r.AgentDigest $agent 'agent digest bound'
$p=Get-CafeCenterHomeStatusReviewProjection $wire $controller $now $now '2026.12.25.11' $controller ($agent.Substring(0,12)) $true $true
Assert-Equal $p.Cafe $v 'runtime version'
Assert-Equal $p.Agent $v 'installed agent version'
Assert-Equal $p.Controller '2026.12.25.11' 'independent controller version'
Assert-Equal $p.AgentHealth 'Matching reported process and recent check-in' 'live observation separate'
Assert-Equal $p.Starter 'Unknown' 'standalone producer supplies no Starter proof'
Assert-Equal $p.Updates 'Not checked' 'installed version does not establish updates'
$p=Get-CafeCenterHomeStatusReviewProjection $wire $controller $now $now '2026.12.25.11' ('d'*64) ('e'*12) $true $true
Assert-Equal $p.Controller 'Unknown' 'other controller version refused'
Assert-Equal $p.AgentHealth 'Not confirmed' 'different agent observation rejected'
foreach($bad in @(
    ($wire -creplace '"schema":1','"schema":1,"schema":1'),
    ($wire -creplace 'HomeRuntimeVerified','Whatever'),
    ($wire -creplace '"schema":1','"schema":1,"private":"value"'),
    ($wire -creplace $controller,('d'*64)),
    ($wire+[char]10),
    ('x'*513)
)){
    if(ConvertFrom-CafeCenterHomeStatusReceipt $bad $controller){throw 'Noncanonical or unbound receipt accepted.'}
}
foreach($at in @(($now-1),($now+[TimeSpan]::FromSeconds(16).Ticks))){
    $p=Get-CafeCenterHomeStatusReviewProjection $wire $controller $now $at
    Assert-Equal $p.Cafe 'Unknown' 'future/stale observation'
}
$wire=ConvertTo-CafeHomeControllerStatusReceipt 'HomeRecoveryRequired' $controller
$p=Get-CafeCenterHomeStatusReviewProjection $wire $controller $now $now
Assert-Equal $p.Reason 'HomeRecoveryRequired' 'closed recovery reason'
Assert-Equal $p.Cafe 'Unknown' 'no installed version on recovery'
'PASS: closed Home native status consumer and held-version/local-observation projection fixture; no actual producer/paired activation.'
