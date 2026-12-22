#Requires -Version 5.1
# All task I/O is replaced inside the module. Never registers a Windows task.
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskApply.psm1') -DisableNameChecking -Force -PassThru
$plan=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -DisableNameChecking -Force -PassThru
$sid='S-1-5-21-101-102-103-1001'
$task=& $plan {
    param($owner)
    (New-CafeManagedHomeTaskPlan -PairOwnerSid $owner -InteractiveUserSid $owner -LocalAppData 'C:\Fixture\Local' -Mode HomePC -HomeUpdateOptIn -SignedPairVerified -TrustedControllerVerified -MigrationVerified).Task
} $sid
function New-Collection($Entry){
    $c=[pscustomobject]@{Count=1;Only=$Entry}
    $c | Add-Member ScriptMethod Item {param($Index) if($Index -ne 1){throw 'Invalid fixture index.'};$this.Only}
    return $c
}
$fixture=[pscustomobject]@{
    Path='\'+$task.Name; Enabled=$true
    Definition=[pscustomobject]@{
        Principal=[pscustomobject]@{UserId=$sid;LogonType=3;RunLevel=0}
        Settings=[pscustomobject]@{Enabled=$true; WakeToRun=$false; StartWhenAvailable=$false;
            DisallowStartIfOnBatteries=$true; StopIfGoingOnBatteries=$true; MultipleInstances=2; ExecutionTimeLimit='PT5M'}
        Triggers=(New-Collection ([pscustomobject]@{Type=9; Enabled=$true;UserId=$sid;Delay='PT1M';Repetition=[pscustomobject]@{Interval='PT1H';Duration='';StopAtDurationEnd=$false}}))
        Actions=(New-Collection ([pscustomobject]@{Type=0;Path=$task.Executable;Arguments=$task.Arguments;WorkingDirectory=$task.WorkingDirectory}))
    }
}
$clean=(New-CafeManagedCleanSignInTaskPlan -OwnerSid $sid -InteractiveSid $sid -Mode HomePC -LocalAppData 'C:\Fixture\Local' -FreshCheckInVerified -ControllerVerified -LocalOptIn).Task
$result=& $m {
    param($t,$entry,$clean)
    $script:reads=0; $script:creates=0; $script:prompts=0; $script:checks=0
    $script:registeredEntry=$null; $script:nextEntry=$entry
    function script:Get-CafeManagedTaskFolder {return 'fixture'}
    function script:Get-CafeManagedTaskRecord {param($folder,$name) $script:reads++;$script:registeredEntry}
    function script:New-CafeManagedTaskNative {param($which) $script:creates++;$script:registeredEntry=$script:nextEntry; 'Registered'}
    function Assert-Status($expected,$actual){if($actual -cne $expected){throw "$expected != $actual"}}
    $yes={$script:prompts++;$true}
    $no={$script:prompts++;$false}
    $ok={$script:checks++;$true}
    $notOk={$script:checks++;$false}
    Assert-Status 'NotConfigured' (Get-CafeManagedTaskRegistrationState $t)
    Assert-Status 'NotApproved' (Invoke-CafeManagedTaskEnrollment $t $no $ok)
    if($script:checks -ne 0 -or $script:creates -ne 0){throw 'Decline mutated the task.'}
    Assert-Status 'TrustRequired' (Invoke-CafeManagedTaskEnrollment $t $yes $notOk)
    if($script:creates -ne 0){throw 'Changed eligibility registered a task.'}
    Assert-Status 'Registered' (Invoke-CafeManagedTaskEnrollment $t $yes $ok)
    Assert-Status 'AlreadyConfigured' (Invoke-CafeManagedTaskEnrollment $t {throw 'Reprompt'} {throw 'Reregister'})
    Assert-Status 'Configured' (Get-CafeManagedTaskRegistrationState $t)
    $entry.Definition.Actions.Only.Arguments='--scheduled --extra'
    Assert-Status 'TaskNeedsReview' (Get-CafeManagedTaskRegistrationState $t)
    Assert-Status 'TaskNeedsReview' (Invoke-CafeManagedTaskEnrollment $t {throw 'Prompted for drifted task'} $ok)
    $script:registeredEntry=$null
    Assert-Status 'RegistrationUnverified' (Invoke-CafeManagedTaskEnrollment $t $yes $ok)
    if($script:prompts -ne 4 -or $script:creates -ne 2){throw 'Unexpected task enrollment side effects.'}
    'PASS: one-time consent, decline, eligibility recheck, no reprompt, drift refusal and registration read-back.'
    $script:registeredEntry=$null
    $make=$script:creates
    $native=New-CafeNativeCleanTaskAdapters $clean $t {$false}
    Assert-Status 'Absent' (& $native.Read $clean)
    Assert-Status 'Refused' (& $native.Create $clean)
    $forged=($clean|ConvertTo-Json -Depth 5 -Compress|ConvertFrom-Json);$forged.Arguments='--home-sign-in --extra'
    Assert-Status 'Conflict' (& $native.Create $forged)
    Assert-Status 'Conflict' (& $native.Read $forged)
    if($script:creates -ne $make){throw 'An unauthorized clean route reached Task Scheduler.'}
    $native=New-CafeNativeCleanTaskAdapters $clean $t {$true}
    $entry.Path='\'+$clean.Name
    $entry.Definition.Actions.Only.Arguments=$clean.Arguments
    $entry.Definition.Triggers.Only.Repetition.Interval=''
    Assert-Status 'Created' (& $native.Create $clean)
    Assert-Status 'Exact' (& $native.Read $clean)
    $entry.Definition.Triggers.Only.Repetition.Interval='PT1H'
    Assert-Status 'Conflict' (& $native.Read $clean)
    'PASS: native clean adapter requires an exact non-repeating route, guard, and read-back (mock scheduler).'
} $task $fixture $clean
$result
