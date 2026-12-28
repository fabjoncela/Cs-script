#Requires -Version 5.1
Set-StrictMode -Version Latest
# Internal transaction driver. The sole approval is obtained by the verified
# installer before invoking this function. Callbacks are fixed by that installer.
function Invoke-CafeControllerMaintenanceTransaction {
    param([scriptblock]$Stage,[scriptblock]$Observe,[scriptblock]$Start,[scriptblock]$Restore,
        [scriptblock]$Delay={Start-Sleep -Seconds 1},[int]$Checks=60,[scriptblock]$CanRestartUnchanged)
    $staged=& $Stage
    if($staged -cne 'ControllerStagedForHealthCheck'){
        # A normal local Quit preceded maintenance. A deferral must not
        # strand the agent if all protected bytes are provably unchanged.
        # Unknown/partial changes are never restarted here.
        $unchanged=$false
        try{if($CanRestartUnchanged){$proof=& $CanRestartUnchanged;$unchanged=($proof -is [bool] -and $proof)}}catch{}
        if(-not $unchanged){return $staged}
        $started=$false
        try{$answer=& $Start 'Previous';$started=($answer -is [bool] -and $answer)}catch{}
        if(-not $started){return 'PreviousControllerUnchangedStartPending'}
        for($i=0;$i -lt $Checks;$i++){
            $s=& $Observe 'Previous'
            if($s -ceq 'Healthy'){return 'PreviousControllerUnchangedHealthy'}
            if($s -cin @('ExitedPending','Unexpected')){break}
            & $Delay
        }
        return 'PreviousControllerUnchangedHealthUnconfirmed'
    }
    $started=$false
    try { $answer=& $Start 'Candidate';$started=($answer -is [bool] -and $answer) } catch {}
    # Never force-stop a task or restore while its execution is uncertain.
    # A successful health receipt alone is not evidence that the tray is online.
    $failed=$false
    for($i=0;$i -lt $Checks;$i++){
        $s=& $Observe 'Candidate'
        if($s -ceq 'Healthy'){return 'ControllerConfirmedHealthy'}
        if($s -ceq 'ExitedPending'){$failed=$true;break}
        if($s -ceq 'Unexpected'){return 'ControllerMaintenanceNeedsReview'}
        & $Delay
    }
    if(-not $failed){return 'ControllerHealthCheckPending'}
    $restored=& $Restore
    if($restored -cne 'PreviousControllerRestored'){return 'ControllerRecoveryDeferred'}
    try { $answer=& $Start 'Previous';$started=($answer -is [bool] -and $answer) } catch {$started=$false}
    if(-not $started){return 'PreviousControllerRestoredStartPending'}
    for($i=0;$i -lt $Checks;$i++){
        $s=& $Observe 'Previous'
        if($s -ceq 'Healthy'){return 'PreviousControllerRestoredHealthy'}
        if($s -cin @('ExitedPending','Unexpected')){break}
        & $Delay
    }
    return 'PreviousControllerRestoredHealthUnconfirmed'
}
Export-ModuleMember -Function Invoke-CafeControllerMaintenanceTransaction
