#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterControllerTrial.psm1') -Force -PassThru
$run=& $m {Get-Command Invoke-CafeManagedStarterSwitchCore}
foreach($scenario in @('Healthy','CommitReplyLost','BadHealth','StopUncertain','UnknownJournal','TurnedOff','ParkUncertain','NoTrial','UncertainStart','TrialUnknownExit')){
    $c=@{State='RetainedConfirmed';On=$true;Park=0;Start=0;Stop=0;Recover=0;Restore=0}
    $check={if($c.On){'Eligible'}else{'Off'}}.GetNewClosure()
    $begin={$c.State='PendingExactTrial';'PendingHealthReview'}.GetNewClosure()
    $park={$c.Park++;if($scenario -cne 'ParkUncertain'){'ExclusiveRetainedParked'}}.GetNewClosure()
    $start={
        $c.Start++
        if($scenario -ceq 'UncertainStart'){throw 'Start acknowledgement lost'}
        if($scenario -ceq 'NoTrial'){return @{Status='ExactTrialUnavailable';ProvenNotRunning=$true}}
        if($scenario -ceq 'TrialUnknownExit'){return @{Status='ExactTrialUnavailable';ProvenNotRunning=$false}}
        return @{Status='ExactTrialStarted'}
    }.GetNewClosure()
    $health={
        param($proc)
        if($scenario -ceq 'TurnedOff'){$c.On=$false}
        if($scenario -cin @('Healthy','CommitReplyLost')){@{Status='ObservedExactStarterReady'}}
    }.GetNewClosure()
    $confirm={param($w) $c.State='CandidateConfirmed';if($scenario -ceq 'CommitReplyLost'){throw 'Lost reply'}}.GetNewClosure()
    $inspect={if($scenario -ceq 'UnknownJournal'){'Unknown'}else{$c.State}}.GetNewClosure()
    $stop={
        param($proc)
        $c.Stop++
        if($scenario -cin @('StopUncertain','UncertainStart')){return}
        if($proc -and ($proc.Status -ceq 'ExactTrialStarted' -or $proc.ProvenNotRunning -eq $true)){'ExactTrialStopped'}
        elseif(-not $proc){'NoTrialObserved'}
    }.GetNewClosure()
    $recover={$c.Recover++;$c.State='RetainedConfirmed';'RolledBackToRetained'}.GetNewClosure()
    $restore={$c.Restore++}.GetNewClosure()
    $null=& $run $check $begin $park $start $health $confirm $inspect $stop $recover $restore
    # Run a fresh controller's gate with the first invocation's pending record.
    if($scenario -ceq 'TrialUnknownExit'){
        $persisted=[pscustomobject]@{Pending='2026.12.23.2'}
        $restart=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterControllerTrial.psm1') -Force -PassThru
        if((& $restart {param($j) Get-CafeStarterRestartDisposition $j} $persisted) -cne 'PendingNeedsRecovery' -or $c.Recover -or $c.Restore){
            throw 'Restart may recover a pending trial without exact evidence.'
        }
        if((& $restart {Get-CafeStarterRestartDisposition ([pscustomobject]@{Pending=''})}) -cne 'MayDiscover'){
            throw 'Restart blocked a confirmed slot without pending trial.'
        }
    }
    switch -CaseSensitive ($scenario){
        {$_ -cin @('Healthy','CommitReplyLost')} {
            if($c.State -cne 'CandidateConfirmed' -or $c.Stop -or $c.Recover -or $c.Restore){throw "Confirmed slot stopped: $scenario"}
        }
        {$_ -cin @('BadHealth','NoTrial')} {
            if($c.State -cne 'RetainedConfirmed' -or $c.Stop -ne 1 -or $c.Recover -ne 1 -or $c.Restore -ne 1){throw "Verified parked slot not recovered: $scenario"}
        }
        {$_ -cin @('StopUncertain','UnknownJournal','UncertainStart','TrialUnknownExit')} {
            if($c.State -cne 'PendingExactTrial' -or $c.Recover -or $c.Restore){throw "Uncertain state could start another peer: $scenario"}
        }
        'TurnedOff' {
            if($c.State -cne 'RetainedConfirmed' -or $c.Stop -ne 1 -or $c.Restore){throw 'Opt-out recovered the journal but restarted an Off listener.'}
        }
        'ParkUncertain' {
            if($c.Start -or $c.Restore){throw 'Unknown park started a trial or another old peer.'}
        }
    }
}
'PASS controller-side Starter trial ordering, confirmed acknowledgement loss, exact stop, rollback, and Off during trial'
