#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterOwner266InstalledOnlyReview.psm1') -PassThru -DisableNameChecking
try{
    if($m.ExportedFunctions.Count){throw 'Unexpected status-only exported authority.'}
    $controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
    $agent='ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98'
    $launcher='887bb2600dc0e2835ca17746bf83eecc07b7f0885cced21026fb95be90c467da'
    $receipt='{"schema":1,"status":"HomeRuntimeVerified","version":"2026.12.26.10","agentDigest":"'+$agent+'","launcherDigest":"'+$launcher+'","controllerDigest":"'+$controller+'"}'
    $scope=[ordered]@{Owner='S-1-5-21-1-2-3-4';Mode='Home';Controller=$controller;Pair=('a'*64);Binding=('b'*64);Route=('c'*64);Shortcut=('d'*64);Capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate';Pending=$false}
    $now=[DateTime]::UtcNow.Ticks;$start=$now-[TimeSpan]::FromSeconds(1).Ticks
    function Check-Projection($Text,$Before,$After,$From,$To,$Idle,[bool]$Expected){
        $p=& $m {param($r,$b,$a,$s,$t,$i) Get-CafeCenterOwner266InstalledOnlyReview $r $s $t $b $a $i} $Text $Before $After $From $To $Idle
        if(($p.PSObject.Properties.Name -join ',') -cne 'Schema,Status,InstalledProofState,InstalledCafe,InstalledAgent,InstalledController,Starter,LiveLease,AgentHealth,Updates,ControlsEnabled,OperationAuthority,ObservedUtcTicks'){
            throw 'Status-only closure differs.'
        }
        if($p.Schema -ne 1 -or $p.ControlsEnabled -isnot [bool] -or $p.ControlsEnabled -or
           $p.OperationAuthority -cne 'None' -or $p.Starter -cne 'Unknown' -or $p.LiveLease -cne 'Unknown' -or
           $p.AgentHealth -cne 'Unknown' -or $p.Updates -cne 'Not checked' -or
           ($p|ConvertTo-Json -Compress) -match 'EligibleNotActivated|VerifiedRuntime|ActivationAuthorized'){
            throw 'Status-only result granted operation authority.'
        }
        if($Expected){
            if($p.Status -cne 'InstalledHomeProofVerifiedStatusOnly' -or $p.InstalledProofState -cne 'VerifiedInstalledOnly' -or
               $p.InstalledCafe -cne '2026.12.26.10' -or $p.InstalledAgent -cne '2026.12.26.10' -or
               $p.InstalledController -cne '2026.12.26.6' -or $p.ObservedUtcTicks -ne $To){throw 'Installed-only display mismatch.'}
        }else{
            if($p.Status -cne 'InstalledHomeProofUnavailableStatusOnly' -or $p.InstalledProofState -cne 'Unknown' -or
               $p.InstalledCafe -cne 'Unknown' -or $p.InstalledAgent -cne 'Unknown' -or
               $p.InstalledController -cne 'Unknown' -or $p.ObservedUtcTicks -ne 0){throw 'Unavailable status claimed installed proof.'}
        }
    }
    Check-Projection $receipt $scope $scope $start $now $true $true
    foreach($idle in @($false,$null,'true',1)){Check-Projection $receipt $scope $scope $start $now $idle $false}
    foreach($status in 'HomeStatusUnavailable','HomeRecoveryRequired','HomeRouteChanged','HomeStateChanged'){
        Check-Projection ('{"schema":1,"status":"'+$status+'"}') $scope $scope $start $now $true $false
    }
    foreach($bad in @($receipt.Replace('2026.12.26.10','2026.12.26.9'),$receipt.Replace($agent,('e'*64)),
                     $receipt.Replace($launcher,('e'*64)),$receipt.Replace($controller,('e'*64)),
                     $receipt.Replace('"schema":1','"schema":1,"ControlsEnabled":true'),($receipt+' '))){
        Check-Projection $bad $scope $scope $start $now $true $false
    }
    foreach($key in 'Owner','Pair','Binding','Route','Shortcut','Controller','Capabilities','Mode','Pending'){
        $changed=[ordered]@{};foreach($k in $scope.Keys){$changed[$k]=$scope[$k]}
        $changed[$key]=if($key -ceq 'Pending'){$true}elseif($key -ceq 'Owner'){'S-1-5-21-1-2-3-5'}else{'f'*64}
        Check-Projection $receipt $scope $changed $start $now $true $false
    }
    Check-Projection $receipt $scope $scope ($now-[TimeSpan]::FromSeconds(16).Ticks) $now $true $false
    Check-Projection $receipt $scope $scope ($now+[TimeSpan]::FromSeconds(60).Ticks) ($now+[TimeSpan]::FromSeconds(61).Ticks) $true $false
    'PASS: exact inert installed-only display, stale/mismatch/busy refusal, no live lease or operational authority.'
}finally{Remove-Module $m}
