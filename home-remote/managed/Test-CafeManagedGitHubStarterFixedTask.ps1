
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFixedTask.psm1') -PassThru -DisableNameChecking -Force
function Assert([bool]$Ok,[string]$Message){if(-not $Ok){throw $Message}}
$route=@{Snapshot='exact-managed-task';State=3;RunLevel=0;MultipleInstances=2;Enabled=$true;AllowDemandStart=$true}
$state=@{Ready=$true;Reads=0;Consumes=0;Runs=0;Consumed=$false;Drift=$false;Lose=$false;RunResult='Requested';Raw=$route}
function Trial {
    $fresh={return ($state.Ready -and -not ($state.Lose -and $state.Consumed))}.GetNewClosure()
    $observe={
        $state.Reads++
        $copy=$state.Raw.Clone()
        if($state.Drift -and $state.Reads -gt 1){$copy.Snapshot='different-task'}
        return $copy
    }.GetNewClosure()
    $consume={
        if($state.Consumed){return 'AlreadyConsumed'}
        $state.Consumes++;$state.Consumed=$true
        return 'ConsumedNew'
    }.GetNewClosure()
    $run={ $state.Runs++;return $state.RunResult }.GetNewClosure()
    & $m {param($f,$o,$c,$r) Invoke-CafeStarterFixedTaskOnceCore 'exact-managed-task' $f $o $c $r} $fresh $observe $consume $run
}
function Reset {
    $state.Ready=$true;$state.Reads=0;$state.Consumes=0;$state.Runs=0;$state.Consumed=$false
    $state.Drift=$false;$state.Lose=$false;$state.RunResult='Requested';$state.Raw=$route.Clone()
}
Assert ((Trial) -ceq 'LaunchRequestedAwaitAgent' -and $state.Runs -eq 1 -and $state.Consumes -eq 1) 'Fixed native request was not consumed once.'
Assert ((Trial) -ceq 'AlreadyConsumedOrUnavailable' -and $state.Runs -eq 1) 'Duplicate request retried a launch.'
foreach($case in @(@{Key='Snapshot';Value='legacy-task'},@{Key='State';Value=4},@{Key='RunLevel';Value=1},
                 @{Key='MultipleInstances';Value=0},@{Key='Enabled';Value=$false},@{Key='AllowDemandStart';Value=$false})){
    Reset
    $state.Raw[$case.Key]=$case.Value
    Assert ((Trial) -ceq 'NotReady' -and $state.Consumes -eq 0 -and $state.Runs -eq 0) "Unsafe native route accepted: $($case.Key)"
}
Reset
$state.Drift=$true
Assert ((Trial) -ceq 'ConsumedNotStarted' -and $state.Runs -eq 0) 'Changed route used after consumption.'
Reset
$state.Lose=$true
Assert ((Trial) -ceq 'ConsumedNotStarted' -and $state.Runs -eq 0) 'Lost armed session used after consumption.'
Reset
$state.RunResult='timeout'
Assert ((Trial) -ceq 'ConsumedOutcomeUnknown' -and $state.Runs -eq 1) 'Uncertain result was treated as ready.'
Assert ((Trial) -ceq 'AlreadyConsumedOrUnavailable' -and $state.Runs -eq 1) 'Uncertain result retried.'
'PASS: fixed Ready/least-privilege/IgnoreNew task admission, route drift, retire/disarm after consumption, lost response and duplicate denial. The native Task Scheduler was not contacted.'
