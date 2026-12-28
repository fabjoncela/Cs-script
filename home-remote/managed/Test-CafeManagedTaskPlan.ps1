#Requires -Version 5.1
# No Windows Task Scheduler, account, process or certificate store mutation.
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -Force
$owner='S-1-5-21-101-102-103-1001'
$fixture=@{Mode='HomePC';PairOwnerSid=$owner;InteractiveUserSid=$owner;LocalAppData='C:\Fixture\Local AppData';
           HomeUpdateOptIn=$true;SignedPairVerified=$true;TrustedControllerVerified=$true;MigrationVerified=$true}
function Assert($Truth,[string]$Why){if(-not $Truth){throw $Why}}
foreach($case in @(
    @('Mode','InternetCafe','CafeMode'),@('HomeUpdateOptIn',$false,'Disabled'),@('PendingUnpair',$true,'Disabled'),
    @('ManualQuit',$true,'Disabled'),@('TrustedControllerVerified',$false,'TrustRequired'),
    @('MigrationVerified',$false,'TrustRequired'),@('SignedPairVerified',$false,'TrustRequired'),
    @('InteractiveUserSid','S-1-5-18','WrongOwner'),@('IsElevated',$true,'WrongOwner'),
    @('LocalAppData','C:\Other\..\Bad','InvalidLocalProfile'),@('ExistingTaskUnreadable',$true,'TaskNeedsReview')
)){
    $p=$fixture.Clone()
    $p[$case[0]]=$case[1]
    $r=New-CafeManagedHomeTaskPlan @p
    Assert ($r.Status -ceq $case[2] -and -not $r.Task) ('Unsafe input reached task plan: '+$case[0])
}
$r=New-CafeManagedHomeTaskPlan @fixture
$t=$r.Task
Assert ($r.Status -ceq 'CreateOnlyPending' -and $t.UserSid -ceq $owner -and
    $t.RunLevel -ceq 'LeastPrivilege' -and $t.LogonType -ceq 'InteractiveToken' -and
    $t.Executable -ceq 'C:\Fixture\Local AppData\CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe' -and
    $t.Arguments -ceq '--scheduled' -and -not $t.WakeToRun -and $t.MultipleInstances -ceq 'IgnoreNew') 'Plan is not fixed, local and least privilege.'
Assert ((New-CafeManagedHomeTaskPlan @fixture -ExistingCanonicalTask $t).Status -ceq 'AlreadyConfigured') 'Duplicate task creation was not suppressed.'
$t.Arguments='--scheduled --changed'
Assert ((New-CafeManagedHomeTaskPlan @fixture -ExistingCanonicalTask $t).Status -ceq 'TaskNeedsReview') 'Foreign task could be overwritten.'
'PASS: Home-only least-privilege create-only task planning; no task was registered.'

$signArgs=@{OwnerSid=$owner;InteractiveSid=$owner;LocalAppData='C:\Fixture\Local AppData';Mode='HomePC';ControllerVerified=$true;LocalOptIn=$true}
Assert ((New-CafeManagedCleanSignInTaskPlan @signArgs).Status -ceq 'TrustRequired') 'Clean sign-in planned without a verified first check-in.'
$signArgs.FreshCheckInVerified=$true
$sign=New-CafeManagedCleanSignInTaskPlan @signArgs
Assert ($sign.Status -ceq 'CreateOnlyPending' -and $sign.Task.Name -ceq 'CafeLauncherHomeManagedSignIn' -and
    $sign.Task.Arguments -ceq '--home-sign-in' -and $sign.Task.RepeatMinutes -eq 0 -and $sign.Task.RunLevel -ceq 'LeastPrivilege') 'Clean sign-in task is not fixed, isolated and non-repeating.'
Assert ((New-CafeManagedCleanSignInTaskPlan @signArgs -ExistingCanonicalTask $sign.Task).Status -ceq 'AlreadyConfigured') 'Existing exact clean route should be reused.'
$sign.Task.RepeatMinutes=60
Assert ((New-CafeManagedCleanSignInTaskPlan @signArgs -ExistingCanonicalTask $sign.Task).Status -ceq 'TaskNeedsReview') 'A repeating sign-in route must not be treated as exact.'
'PASS: clean sign-in plan uses its own fixed named task, no repetition or legacy task replacement.'
