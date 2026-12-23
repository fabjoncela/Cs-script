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
