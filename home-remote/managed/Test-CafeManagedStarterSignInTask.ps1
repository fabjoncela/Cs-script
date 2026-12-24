#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterSignInTask.psm1') -PassThru -Force
$register=& $m {Get-Command Invoke-CafeStarterScheduledCreateOnce}
foreach($case in @('Off','Occupied','Present','New','Unknown')){
    $fixture=@{Creates=0;Task=$null}
    if($case -eq 'Occupied'){$fixture.Task='different'}
    if($case -eq 'Present'){$fixture.Task='exact'}
    $allow={$case -ne 'Off'}.GetNewClosure()
    $read={$fixture.Task}.GetNewClosure()
    $create={$fixture.Creates++;$fixture.Task='exact';if($case -eq 'Unknown'){throw 'lost acknowledgement'}}.GetNewClosure()
    $exact={param($t) $t -ceq 'exact'}
    $observed=& $register $allow $read $create $exact
    $expect=@{Off='NotAuthorized';Occupied='ExistingTaskUntouched';Present='AlreadyRegisteredExact';New='RegisteredExact';Unknown='RegistrationOutcomeUnknown'}
    if($observed -cne $expect[$case] -or $fixture.Creates -ne [int]($case -in @('New','Unknown'))){throw "Unexpected task enrollment result for $case."}
}
'PASS create-only optional Starter sign-in task, exact existing/foreign task handling and no uncertain retry'

$retire=& $m {Get-Command Invoke-CafeStarterScheduledRetire}
foreach($case in @('NoConsent','Foreign','Off','Remove','AlreadyAbsent','Running','Unknown','Race')){
    $f=@{Task=@{Kind='exact';Enabled=$true;State=3};Disables=0;Deletes=0}
    if($case -ceq 'Foreign'){$f.Task.Kind='foreign'}
    if($case -ceq 'AlreadyAbsent'){$f.Task=$null}
    if($case -ceq 'Running'){$f.Task.State=4}
    $auth={$case -cne 'NoConsent'}.GetNewClosure()
    $read={$f.Task}.GetNewClosure()
    $disable={param($task)
        $f.Disables++
        $task.Enabled=$false
        if($case -ceq 'Race'){$task.Kind='foreign'}
        if($case -ceq 'Unknown'){throw 'uncertain disable'}
    }.GetNewClosure()
    $delete={param($task) $f.Deletes++;$f.Task=$null}.GetNewClosure()
    $exact={param($task) $task.Kind -ceq 'exact'}
    $out=& $retire $auth $read $disable $delete $exact ($case -cne 'Off')
    $expected=@{NoConsent='NotAuthorized';Foreign='ForeignTaskUntouched';Off='DisabledExact';Remove='RemovedExact';AlreadyAbsent='AlreadyAbsent';Running='DeferredRunning';Unknown='OutcomeUnknown';Race='OutcomeUnknown'}
    if($out -cne $expected[$case] -or $f.Deletes -ne [int]($case -ceq 'Remove')){throw "Unexpected optional task retirement result: $case / $out"}
    if($case -ceq 'Remove'){
        if((& $retire $auth $read $disable $delete $exact $true) -cne 'AlreadyAbsent' -or $f.Deletes -ne 1){throw 'Removal retry deleted another task.'}
    }
}
'PASS modern optional Starter task retirement model: exact owned, Off, absent, foreign, busy, interrupted, retry. No native task touched.'

