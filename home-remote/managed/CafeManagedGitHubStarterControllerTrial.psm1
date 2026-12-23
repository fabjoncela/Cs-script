#Requires -Version 5.1
# Private controller adapter; never enrolls, creates a scheduled task, or
# destroys the previous Starter. Native owner/verification are prerequisites.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:State=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking

function Get-CafeStarterRestartDisposition($PersistedSelection){
    # A restarted controller never inherits the prior process witness.
    if(-not $PersistedSelection){return 'PendingNeedsRecovery'}
    if($PersistedSelection.Pending){return 'PendingNeedsRecovery'}
    return 'MayDiscover'
}
function Invoke-CafeManagedStarterSwitchCore([scriptblock]$Check,[scriptblock]$Begin,
    [scriptblock]$ParkRetained,[scriptblock]$StartTrial,[scriptblock]$ObserveHealth,
    [scriptblock]$Confirm,[scriptblock]$InspectExactDecision,[scriptblock]$StopExactTrial,
    [scriptblock]$Recover,[scriptblock]$RestoreRetained){
    $pending=$false;$oldParked=$false;$trial=$null;$trialInvoked=$false
    try{
        if((& $Check) -cne 'Eligible'){return 'Deferred'}
        if((& $Begin) -cne 'PendingHealthReview'){return 'Deferred'}
        $pending=$true
        if((& $Check) -cne 'Eligible'){return 'Deferred'}
        # Only the exact authenticated old peer is asked to stop polling. Its
        # executable and retained proof handles must stay intact throughout.
        if((& $ParkRetained) -cne 'ExclusiveRetainedParked'){return 'RetainedNotParked'}
        $oldParked=$true
        if((& $Check) -cne 'Eligible'){return 'AuthorityEndedBeforeTrial'}
        $trialInvoked=$true
        $trial=& $StartTrial
        if(-not $trial -or $trial.Status -cne 'ExactTrialStarted'){return 'TrialNotStarted'}
        $health=& $ObserveHealth $trial
        if(-not $health -or $health.Status -cne 'ObservedExactStarterReady' -or (& $Check) -cne 'Eligible'){
            return 'TrialNotVerified'
        }
        # Confirm response may be lost after the atomic protected journal
        # changes. Always inspect the actual durable decision before cleanup.
        try{$null=& $Confirm $health}catch{}
        return 'TrialDecisionRecorded'
    }catch{return 'SwitchUncertain'}
    finally{
        if($pending){
            $decision='Unknown'
            try{$decision=& $InspectExactDecision}catch{}
            if($decision -ceq 'PendingExactTrial'){
                $mayRecover=$false
                try{
                    $mayRecover=if($trial){(& $StopExactTrial $trial) -ceq 'ExactTrialStopped'}
                        elseif(-not $trialInvoked){(& $StopExactTrial $null) -ceq 'NoTrialObserved'}else{$false}
                }catch{}
                if($mayRecover){
                    $restoredSelection=$false
                    try{$restoredSelection=((& $Recover) -ceq 'RolledBackToRetained' -and (& $InspectExactDecision) -ceq 'RetainedConfirmed')}catch{}
                    # Off/unpair can race with recovery. Roll back the journal,
                    # but do not restart any stopped listener without permission.
                    try{if($restoredSelection -and $oldParked -and (& $Check) -ceq 'Eligible'){$null=& $RestoreRetained}}catch{}
                }
            }
            # Confirmed candidate keeps running. Unknown decisions keep all
            # evidence and leave stopped peers stopped for explicit recovery.
        }
    }
}

function Invoke-CafeManagedStarterControllerTrial($Boot,[IO.FileStream]$Fence,[IO.FileStream]$Pair,[IO.FileStream]$Receipt,
    $Retained,$Candidate,[hashtable]$Native) {
    # Each native callback is supplied only by the verified controller's
    # fixed receiver supervisor. No address, task name, command or path is
    # accepted from the dashboard; both slot handles are independently held.
    foreach($k in @('Check','Park','Start','Health','Stop','Restore')){
        if(-not $Native -or $Native[$k] -isnot [scriptblock]){return 'Deferred'}
    }
    if(-not $Boot -or -not $Retained -or -not $Candidate){return 'Deferred'}
    $state=$script:State
    $stateCmd=& $state {Get-Command Invoke-CafeGitHubStarterSelectionReview}
    $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
    $check={& $Native.Check $Boot $Retained $Candidate}.GetNewClosure()
    $begin={& $stateCmd $Boot $Fence $Pair $Receipt $Retained Begin $Candidate $nonce}.GetNewClosure()
    $park={& $Native.Park $Retained $nonce}.GetNewClosure()
    $start={& $Native.Start $Candidate $nonce}.GetNewClosure()
    $health={param($peer) & $Native.Health $Candidate $peer $nonce}.GetNewClosure()
    $confirm={param($w) & $stateCmd $Boot $Fence $Pair $Receipt $Retained Confirm $Candidate $nonce $w}.GetNewClosure()
    $inspect={
        try{
            & $state {
                param($b,$f,$p,$r,$old,$new,$n)
                $ent=Open-CafeStarterUpdateEnrollment $b $f $p $r
                if(-not $ent){return 'Unknown'}
                $status=& $script:HomeUpdate {param($c) Invoke-UpdateTransition $c Read '' '' ''} $ent.State
                if($status.Active -ceq $new.Version -and $status.Source -ceq $new.SourceSha -and -not $status.Pending){return 'CandidateConfirmed'}
                if($status.Active -cne $old.Version -or $status.Source -cne $old.SourceSha){return 'Unknown'}
                if(-not $status.Pending){return 'RetainedConfirmed'}
                if($status.Pending -ceq $new.Version -and $status.PendingSource -ceq $new.SourceSha -and $status.Nonce -ceq $n){return 'PendingExactTrial'}
                return 'Unknown'
            } $Boot $Fence $Pair $Receipt $Retained $Candidate $nonce
        }catch{return 'Unknown'}
    }.GetNewClosure()
    $stop={param($peer) & $Native.Stop $Candidate $peer $nonce}.GetNewClosure()
    $recover={& $stateCmd $Boot $Fence $Pair $Receipt $Retained Recover $Candidate $nonce}.GetNewClosure()
    $restore={& $Native.Restore $Retained}.GetNewClosure()
    $result=Invoke-CafeManagedStarterSwitchCore $check $begin $park $start $health $confirm $inspect $stop $recover $restore
    $final=& $inspect
    if($result -ceq 'Deferred'){return 'Deferred'}
    switch -CaseSensitive ($final){
        'CandidateConfirmed' {return 'StarterUpdateVerified'}
        'RetainedConfirmed' {return 'RetainedSelectionUnchanged'}
        default {return 'StarterUpdateUnconfirmed'}
    }
}
Export-ModuleMember -Function @()
