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
# Inert filesystem adapter mocks: mode must be checked before touching Home
# paths; every known recovery marker must block both observations.
$script:mode='InternetCafe';$script:marker='';$script:probes=0
function Read-CafeCenterJson($Path,$Limit){[pscustomobject]@{Environment=$script:mode}}
function Get-CafeCenterField($Object,$Name){$Object.$Name}
function Test-CafeCenterFile($Path){$script:probes++;return $true}
function Test-CafeCenterLocalPathPresent($Path){$script:probes++;return ($script:marker -and $Path.EndsWith($script:marker,[StringComparison]::OrdinalIgnoreCase))}
if((Test-CafeCenterHomeTransportMode 'C:\inert') -or $script:probes){throw 'Non-Home mode touched Home paths.'}
$script:mode='HomePC'
if(-not (Test-CafeCenterHomeTransportMode 'C:\inert')){throw 'Inert clean Home mode gate rejected.'}
foreach($script:marker in @('UnpairPending','independent-enrollment.pending.v1','github-core-state.v1',
    'github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4',
    'github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1',
    'desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
    if(Test-CafeCenterHomeTransportMode 'C:\inert'){throw 'Recovery marker admitted.'}
}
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
