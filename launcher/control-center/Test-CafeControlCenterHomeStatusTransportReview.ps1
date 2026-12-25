#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeProofStatus.ps1')
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusConsumerReview.ps1')
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusTransportReview.ps1')
$controller='c'*64
$fixture=[pscustomobject][ordered]@{Status='HomeRuntimeVerified';Version='2026.12.25.10';AgentDigest=('a'*64);LauncherDigest=('b'*64);ControllerDigest=$controller}
$wire=ConvertTo-CafeHomeControllerStatusReceipt $fixture $controller
foreach($line in @("`r`n","`n")){
    if((ConvertFrom-CafeCenterHomeTransportOutput ($wire+$line) $false 0 $controller) -cne $wire){throw 'Exact receipt with one native newline refused.'}
}
foreach($sample in @(
    $wire,
    ($wire+"`r`n`n"),
    ("warning`n"+$wire+"`n"),
    ($wire+' '+"`n"),
    (($wire -creplace $controller,('d'*64))+"`n"),
    (($wire -creplace '"schema":1','"schema":1,"private":"secret"')+"`n"),
    ('x'*515)
)){
    if(ConvertFrom-CafeCenterHomeTransportOutput $sample $false 0 $controller){throw 'Noncanonical output accepted.'}
}
if(ConvertFrom-CafeCenterHomeTransportOutput ($wire+"`n") $true 0 $controller){throw 'Error stream accepted.'}
if(ConvertFrom-CafeCenterHomeTransportOutput ($wire+"`n") $false 75 $controller){throw 'Nonzero process exit accepted.'}
$recovery=ConvertTo-CafeHomeControllerStatusReceipt 'HomeRecoveryRequired' $controller
if((ConvertFrom-CafeCenterHomeTransportOutput ($recovery+"`r`n") $false 0 $controller) -cne $recovery){throw 'Closed recovery unavailable signal refused.'}
# No actual PC action: test mode and foreign paths must refuse before binding
# or launch. A temporary fake executable path is never accepted even held.
$prior=$env:CAFE_LAUNCHER_TEST_MODE
$temp=[IO.Path]::GetTempFileName();$held=$null
try{
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $r=Get-CafeCenterHeldHomeStatusReview $root $controller '2026.12.25.10'
    if($r.Cafe -cne 'Unknown' -or $r.Controller -cne 'Unknown'){throw 'Test-mode admitted native status.'}
    $env:CAFE_LAUNCHER_TEST_MODE=$null
    $held=[IO.FileStream]::new($temp,'Open','Read','Read')
    if(Read-CafeCenterFixedHomeStatusProcess $held $controller){throw 'Foreign executable transport accepted.'}
}finally{if($held){$held.Dispose()};Remove-Item -LiteralPath $temp -Force;$env:CAFE_LAUNCHER_TEST_MODE=$prior}
'PASS: bounded fixed Home status transport receipt checks and disarmed foreign/test paths; no native launch or actual owner acceptance.'
