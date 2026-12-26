#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterOwner26_6NativeObservationReview.psm1') -PassThru -DisableNameChecking
try{
    if($m.ExportedFunctions.Count){throw 'Review seam exported authority.'}
    # Same synthetic owner/pair/route, never actual local identity or files.
    $controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
    $agent='ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98'
    $launcher='887bb2600dc0e2835ca17746bf83eecc07b7f0885cced21026fb95be90c467da'
    $receipt='{"schema":1,"status":"HomeRuntimeVerified","version":"2026.12.26.10","agentDigest":"'+$agent+'","launcherDigest":"'+$launcher+'","controllerDigest":"'+$controller+'"}'
    $scope=[ordered]@{Owner='S-1-5-21-1-2-3-4';Mode='Home';Controller=$controller;Pair=('a'*64);Binding=('b'*64);Route=('c'*64);Shortcut=('d'*64);Capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate';Pending=$false}
    $now=[DateTime]::UtcNow.Ticks;$start=$now-[TimeSpan]::FromSeconds(1).Ticks
    function Observe($Text,$Before,$After,$From,$To){
        & $m {param($r,$b,$a,$s,$t) Get-CafeCenterOwner26_6NativeObservationReview $r $s $t $b $a} $Text $Before $After $From $To
    }
    $accepted='ExactDistinctNativeReceiptAndScopeReviewOnly'
    if((Observe $receipt $scope $scope $start $now) -cne $accepted){throw 'Exact inert distinct receipt rejected.'}
    $invalid=@(
        $receipt.Replace('2026.12.26.10','2026.12.26.6')
        $receipt.Replace('2026.12.26.10','2026.12.26.8').Replace($launcher,'8b78f1a72bb70375748a9e0a1b90a93b2d0ea56521f8e78b55111b995b9a2554')
        $receipt.Replace('2026.12.26.10','2026.12.26.9').Replace($launcher,'4c7524c5a905fc63d2306c6319b82832bc140bbeafa7146ddd609907949c5afc')
        $receipt.Replace('2026.12.26.10','2026.12.26.11')
        $receipt.Replace($launcher,'8b78f1a72bb70375748a9e0a1b90a93b2d0ea56521f8e78b55111b995b9a2554')
        $receipt.Replace($agent,('f'*64))
        $receipt.Replace($launcher,('e'*64))
        $receipt.Replace($controller,'9bb272eb191ea72c572909410cf6fa0027c8572b7aee9f71ecebd753f4758d8b')
        $receipt.Replace($controller,'ee496d54748296aaf55105c086ead79b3b7cad27e50abe0306cb70857c9fc539')
        $receipt.Replace('"schema":1','"schema":1,"schema":1')
        ($receipt+' ')
        ('x'*513)
        '{"schema":1,"status":"HomeRecoveryRequired"}'
    )
    foreach($bad in $invalid){
        if((Observe $bad $scope $scope $start $now) -ceq $accepted){throw 'Foreign/malformed receipt accepted.'}
    }
    foreach($key in 'Owner','Pair','Binding','Route','Shortcut','Controller','Capabilities','Mode','Pending'){
        $changed=[ordered]@{};foreach($k in $scope.Keys){$changed[$k]=$scope[$k]}
        $changed[$key]=if($key -ceq 'Pending'){$true}elseif($key -ceq 'Owner'){'S-1-5-21-1-2-3-5'}else{'f'*64}
        if((Observe $receipt $scope $changed $start $now) -ceq $accepted){throw 'Scope drift accepted.'}
    }
    foreach($key in 'Mode','Capabilities'){
        $changed=[ordered]@{};foreach($k in $scope.Keys){$changed[$k]=$scope[$k]}
        $changed[$key]=$changed[$key].Insert(1,[string][char]0x00ad)
        if((Observe $receipt $changed $changed $start $now) -ceq $accepted){throw 'Culture-equivalent malformed scope accepted.'}
    }
    $extra=[ordered]@{};foreach($k in $scope.Keys){$extra[$k]=$scope[$k]};$extra.Consent='Yes'
    if((Observe $receipt $extra $extra $start $now) -ceq $accepted){throw 'Caller-asserted authority accepted.'}
    if((Observe $receipt $scope $scope ($now-[TimeSpan]::FromSeconds(16).Ticks) $now) -ceq $accepted -or
       (Observe $receipt $scope $scope ($now+1) $now) -ceq $accepted -or
       (Observe $receipt $scope $scope ($now-[TimeSpan]::FromSeconds(17).Ticks) ($now-[TimeSpan]::FromSeconds(16).Ticks)) -ceq $accepted -or
       (Observe $receipt $scope $scope ($now+[TimeSpan]::FromSeconds(60).Ticks) ($now+[TimeSpan]::FromSeconds(61).Ticks)) -ceq $accepted){throw 'Stale or future observation accepted.'}
    'PASS: inert exact .26.6 controller/.26.10 runtime receipt, structural same-scope/freshness checks, malformed and drift refusal; no live proof, owner authority or operation.'
}finally{Remove-Module $m}
