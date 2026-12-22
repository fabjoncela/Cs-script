#Requires -Version 5.1
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeScheduledRoute.psm1') -DisableNameChecking -PassThru
& $m {
    $script:status='NotConfigured'
    $script:created=0
    $script:ran=0
    function script:Get-CafeManagedHomeUpdateTaskStatus { $script:status }
    function script:New-CafeManagedWindowsLifecycle {
        param($Root,$InteractiveIdleCheck,[switch]$AllowColdStart)
        if($AllowColdStart){throw 'Scheduled route may not cold start'}
        $script:created++
        @{Idle=$InteractiveIdleCheck}
    }
    function script:Invoke-CafeManagedSupervisor {
        param($Root,$Lifecycle,$RunTrigger)
        if($RunTrigger -cne 'Scheduled'){throw 'Wrong trigger'}
        $script:ran++
        [pscustomobject]@{Status=if(& $Lifecycle.Idle $Root){'FixtureUpdate'}else{'FixtureDeferred'}}
    }
    $p=@{
        PairedUserSid='S-1-5-21-101-102-103-1001'
        IndependentPublisherPin=('a'*64);AuthenticatedControllerSha256=('b'*64)
        InteractiveIdleCheck={$true}
    }
    foreach($blocked in @('NotConfigured','TaskNeedsReview','TrustRequired','WrongOwner')){
        $script:status=$blocked
        if((Invoke-CafeManagedHomeScheduledRoute @p).Status -cne $blocked){throw 'Scheduler bypassed an enrollment block'}
    }
    if($script:created -ne 0 -or $script:ran -ne 0){throw 'Blocked route started the lifecycle'}
    $script:status='Configured'
    if((Invoke-CafeManagedHomeScheduledRoute @p).Status -cne 'FixtureUpdate'){throw 'Opted-in idle fixture did not reach supervisor'}
    $p.InteractiveIdleCheck={'true'}
    if((Invoke-CafeManagedHomeScheduledRoute @p).Status -cne 'FixtureDeferred'){throw 'Non-Boolean idle evidence was accepted'}
    function script:New-CafeManagedWindowsLifecycle {
        param($Root,$InteractiveIdleCheck)
        $script:status='NotConfigured'
        @{Idle=$InteractiveIdleCheck}
    }
    $p.InteractiveIdleCheck={$true}
    if((Invoke-CafeManagedHomeScheduledRoute @p).Status -cne 'FixtureDeferred'){throw 'Changed registration was not rechecked'}
    'PASS: configured idle only, changed registration and ambiguous idle deferred; no task or agent touched.'
}
