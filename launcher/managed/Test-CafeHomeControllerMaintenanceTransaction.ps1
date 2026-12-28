#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceTransaction.psm1') -Force -DisableNameChecking
function Test-Case($stageResult,$candidate,$previous,$restoreResult,$expected,$wanted,$unchanged=$null){
    $calls=[Collections.Generic.List[string]]::new()
    $c=[Collections.Generic.Queue[string]]::new()
    $o=[Collections.Generic.Queue[string]]::new()
    foreach($x in $candidate){$c.Enqueue($x)}
    foreach($x in $previous){$o.Enqueue($x)}
    $stage={$calls.Add('stage');$stageResult}.GetNewClosure()
    $start={param($w)$calls.Add('start-'+$w);$true}.GetNewClosure()
    $observe={param($w)$calls.Add('observe-'+$w);$q=if($w -ceq 'Candidate'){,$c}else{,$o};if($q.Count){$q.Dequeue()}else{'Waiting'}}.GetNewClosure()
    $restore={$calls.Add('restore');$restoreResult}.GetNewClosure()
        $extra=@{}
    if($null -ne $unchanged){$extra.CanRestartUnchanged={$calls.Add('unchanged');$unchanged}.GetNewClosure()}
    $result=Invoke-CafeControllerMaintenanceTransaction -Stage $stage -Observe $observe -Start $start -Restore $restore -Delay {} -Checks 3 @extra
    if($result -cne $expected -or ($calls -join ',') -cne $wanted){throw "Unexpected result: $result; $($calls -join ',')"}
}
Test-Case 'Deferred' @() @() 'PreviousControllerRestored' 'Deferred' 'stage'
Test-Case 'ControllerStagedForHealthCheck' @('Waiting','Healthy') @() 'PreviousControllerRestored' 'ControllerConfirmedHealthy' 'stage,start-Candidate,observe-Candidate,observe-Candidate'
Test-Case 'ControllerStagedForHealthCheck' @('Waiting','ExitedPending') @('Healthy') 'PreviousControllerRestored' 'PreviousControllerRestoredHealthy' 'stage,start-Candidate,observe-Candidate,observe-Candidate,restore,start-Previous,observe-Previous'
Test-Case 'ControllerStagedForHealthCheck' @('Unexpected') @() 'PreviousControllerRestored' 'ControllerMaintenanceNeedsReview' 'stage,start-Candidate,observe-Candidate'
Test-Case 'ControllerStagedForHealthCheck' @('Waiting','Waiting','Waiting') @() 'PreviousControllerRestored' 'ControllerHealthCheckPending' 'stage,start-Candidate,observe-Candidate,observe-Candidate,observe-Candidate'
Test-Case 'ControllerStagedForHealthCheck' @('ExitedPending') @() 'Deferred' 'ControllerRecoveryDeferred' 'stage,start-Candidate,observe-Candidate,restore'
Test-Case 'ControllerStagedForHealthCheck' @('ExitedPending') @('ExitedPending') 'PreviousControllerRestored' 'PreviousControllerRestoredHealthUnconfirmed' 'stage,start-Candidate,observe-Candidate,restore,start-Previous,observe-Previous'
Test-Case 'Deferred' @() @('Healthy') 'PreviousControllerRestored' 'PreviousControllerUnchangedHealthy' 'stage,unchanged,start-Previous,observe-Previous' $true
Test-Case 'StarterRebindRequired' @() @('Healthy') 'PreviousControllerRestored' 'PreviousControllerUnchangedHealthy' 'stage,unchanged,start-Previous,observe-Previous' $true
Test-Case 'RecoveryRequired' @() @() 'PreviousControllerRestored' 'RecoveryRequired' 'stage,unchanged' $false
'Controller maintenance single-approval sequencing fixtures passed.'
