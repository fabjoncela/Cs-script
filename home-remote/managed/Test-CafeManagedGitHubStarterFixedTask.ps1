
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFixedTask.psm1') -PassThru -DisableNameChecking -Force
function Assert([bool]$Ok,[string]$Message){if(-not $Ok){throw $Message}}
$route=@{Snapshot='exact-managed-task';State=3;RunLevel=0;MultipleInstances=2;Enabled=$true;AllowDemandStart=$true}
$fixedTaskCase=@{Ready=$true;Reads=0;Consumes=0;Runs=0;Consumed=$false;Drift=$false;Lose=$false;RunResult='Requested';Raw=$route}
function Trial([hashtable]$fixture,[Management.Automation.PSModuleInfo]$starterModule) {
    $fresh={return ($fixture.Ready -and -not ($fixture.Lose -and $fixture.Consumed))}.GetNewClosure()
    $observe={
        $fixture.Reads++
        $copy=$fixture.Raw.Clone()
        if($fixture.Drift -and $fixture.Reads -gt 1){$copy.Snapshot='different-task'}
        return $copy
    }.GetNewClosure()
    $consume={
        if($fixture.Consumed){return 'AlreadyConsumed'}
        $fixture.Consumes++;$fixture.Consumed=$true
        return 'ConsumedNew'
    }.GetNewClosure()
    $run={ $fixture.Runs++;return $fixture.RunResult }.GetNewClosure()
    & $starterModule {param($f,$o,$c,$r) Invoke-CafeStarterFixedTaskOnceCore 'exact-managed-task' $f $o $c $r} $fresh $observe $consume $run
}
function Reset {
    $fixedTaskCase.Ready=$true;$fixedTaskCase.Reads=0;$fixedTaskCase.Consumes=0;$fixedTaskCase.Runs=0;$fixedTaskCase.Consumed=$false
    $fixedTaskCase.Drift=$false;$fixedTaskCase.Lose=$false;$fixedTaskCase.RunResult='Requested';$fixedTaskCase.Raw=$route.Clone()
}
$first=Trial $fixedTaskCase $m
Assert ($first -ceq 'LaunchRequestedAwaitAgent' -and $fixedTaskCase.Runs -eq 1 -and $fixedTaskCase.Consumes -eq 1) "Fixed native request was not consumed once (status=$first; reads=$($fixedTaskCase.Reads); runs=$($fixedTaskCase.Runs); consumes=$($fixedTaskCase.Consumes))."
Assert ((Trial $fixedTaskCase $m) -ceq 'AlreadyConsumedOrUnavailable' -and $fixedTaskCase.Runs -eq 1) 'Duplicate request retried a launch.'
foreach($case in @(@{Key='Snapshot';Value='legacy-task'},@{Key='State';Value=4},@{Key='RunLevel';Value=1},
                 @{Key='MultipleInstances';Value=0},@{Key='Enabled';Value=$false},@{Key='AllowDemandStart';Value=$false})){
    Reset
    $fixedTaskCase.Raw[$case.Key]=$case.Value
    Assert ((Trial $fixedTaskCase $m) -ceq 'NotReady' -and $fixedTaskCase.Consumes -eq 0 -and $fixedTaskCase.Runs -eq 0) "Unsafe native route accepted: $($case.Key)"
}
Reset
$fixedTaskCase.Drift=$true
Assert ((Trial $fixedTaskCase $m) -ceq 'ConsumedNotStarted' -and $fixedTaskCase.Runs -eq 0) 'Changed route used after consumption.'
Reset
$fixedTaskCase.Lose=$true
Assert ((Trial $fixedTaskCase $m) -ceq 'ConsumedNotStarted' -and $fixedTaskCase.Runs -eq 0) 'Lost armed session used after consumption.'
Reset
$fixedTaskCase.RunResult='timeout'
Assert ((Trial $fixedTaskCase $m) -ceq 'ConsumedOutcomeUnknown' -and $fixedTaskCase.Runs -eq 1) 'Uncertain result was treated as ready.'
Assert ((Trial $fixedTaskCase $m) -ceq 'AlreadyConsumedOrUnavailable' -and $fixedTaskCase.Runs -eq 1) 'Uncertain result retried.'
'PASS: fixed Ready/least-privilege/IgnoreNew task admission, route drift, retire/disarm after consumption, lost response and duplicate denial. The native Task Scheduler was not contacted.'
