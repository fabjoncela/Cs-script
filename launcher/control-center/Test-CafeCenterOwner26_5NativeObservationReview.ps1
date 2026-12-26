#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterOwner26_5NativeObservationReview.psm1') -PassThru -DisableNameChecking
try{
    if($m.ExportedFunctions.Count){throw 'Review seam exported authority.'}
    # Same synthetic owner/pair/route, never actual local identity or files.
    $controller='313daeea84e1cdadc2ffc76fb8bd6632bb0896153869dd349ef17b20246a6d0f'
    $agent='030f257bbc4f9cd33520690912ac42bec27d6d2d58a9abfa0c75111848338744'
    $launcher='034a595e00bcf2183d29a752581db7d988d42d3ea36ed4bf5917dcde68d6018b'
    $receipt='{"schema":1,"status":"HomeRuntimeVerified","version":"2026.12.26.2","agentDigest":"'+$agent+'","launcherDigest":"'+$launcher+'","controllerDigest":"'+$controller+'"}'
    $scope=[ordered]@{Owner='S-1-5-21-1-2-3-4';Mode='Home';Controller=$controller;Pair=('a'*64);Binding=('b'*64);Route=('c'*64);Shortcut=('d'*64);Capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate';Pending=$false}
    $now=[DateTime]::UtcNow.Ticks;$start=$now-[TimeSpan]::FromSeconds(1).Ticks
    function Observe($Text,$Before,$After,$From,$To){
        & $m {param($r,$b,$a,$s,$t) Get-CafeCenterOwner26_5NativeObservationReview $r $s $t $b $a} $Text $Before $After $From $To
    }
    $accepted='ExactDistinctNativeReceiptAndScopeReviewOnly'
    if((Observe $receipt $scope $scope $start $now) -cne $accepted){throw 'Exact inert distinct receipt rejected.'}
    $invalid=@(
        $receipt.Replace('2026.12.26.2','2026.12.26.5')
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
    $extra=[ordered]@{};foreach($k in $scope.Keys){$extra[$k]=$scope[$k]};$extra.Consent='Yes'
    if((Observe $receipt $extra $extra $start $now) -ceq $accepted){throw 'Caller-asserted authority accepted.'}
    if((Observe $receipt $scope $scope ($now-[TimeSpan]::FromSeconds(16).Ticks) $now) -ceq $accepted -or
       (Observe $receipt $scope $scope ($now+1) $now) -ceq $accepted -or
       (Observe $receipt $scope $scope ($now-[TimeSpan]::FromSeconds(17).Ticks) ($now-[TimeSpan]::FromSeconds(16).Ticks)) -ceq $accepted -or
       (Observe $receipt $scope $scope ($now+[TimeSpan]::FromSeconds(60).Ticks) ($now+[TimeSpan]::FromSeconds(61).Ticks)) -ceq $accepted){throw 'Stale or future observation accepted.'}
    'PASS: inert exact .26.5 controller/.26.2 runtime receipt, structural same-scope/freshness checks, malformed and drift refusal; no live proof, owner authority or operation.'
}finally{Remove-Module $m}
