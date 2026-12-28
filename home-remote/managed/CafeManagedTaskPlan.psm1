#Requires -Version 5.1
# An offline plan for the independently authenticated Home installer.
# Does not read, register, replace or start a Windows scheduled task.
Set-StrictMode -Version Latest

function New-CafeManagedHomeTaskPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-\d+(?:-\d+){1,15}\z')][string]$PairOwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-\d+(?:-\d+){1,15}\z')][string]$InteractiveUserSid,
        [Parameter(Mandatory)][string]$LocalAppData,
        [Parameter(Mandatory)][string]$Mode,
        [switch]$HomeUpdateOptIn,
        [switch]$SignedPairVerified,
        [switch]$TrustedControllerVerified,
        [switch]$MigrationVerified,
        [switch]$PendingUnpair,
        [switch]$ManualQuit,
        [switch]$IsElevated,
        [switch]$ExistingTaskUnreadable,
        $ExistingCanonicalTask
    )
    # Inputs are observations by the trusted installer, not claims from a BAT,
    # release manifest, dashboard, or an arbitrary app message.
    if($Mode -cne 'HomePC'){return @{Status='CafeMode';Task=$null}}
    if(-not $HomeUpdateOptIn -or $PendingUnpair -or $ManualQuit){return @{Status='Disabled';Task=$null}}
    if($IsElevated -or $InteractiveUserSid -ceq 'S-1-5-18' -or $InteractiveUserSid -cne $PairOwnerSid){
        return @{Status='WrongOwner';Task=$null}
    }
    if(-not ($SignedPairVerified -and $TrustedControllerVerified -and $MigrationVerified)){
        return @{Status='TrustRequired';Task=$null}
    }
    if($LocalAppData -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or $LocalAppData -match '(?:^|\\)\.\.?(?:\\|$)'){
        return @{Status='InvalidLocalProfile';Task=$null}
    }
    $path=$LocalAppData.TrimEnd([char]92)+'\CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe'
    # A registered task must be creation-only, non-elevated in the signed-in
    # owner's session. --scheduled triggers at most one transaction; the host
    # independently throttles feed checks to the existing persisted cadence.
    $task=[ordered]@{
        Name='CafeLauncherHomeManagedUpdate'
        Path='\'
        UserSid=$PairOwnerSid
        LogonType='InteractiveToken'
        RunLevel='LeastPrivilege'
        Executable=$path
        Arguments='--scheduled'
        WorkingDirectory=$path.Substring(0,$path.LastIndexOf([char]92))
        Trigger='AtLogon'
        RepeatMinutes=60
        WakeToRun=$false
        StartWhenAvailable=$false
        DisallowStartOnBattery=$true
        MultipleInstances='IgnoreNew'
        ExecutionLimitMinutes=5
    }
    if($ExistingTaskUnreadable){return @{Status='TaskNeedsReview';Task=$null}}
    if($null -ne $ExistingCanonicalTask){
        # The native reader must account for every action, setting and trigger.
        # An unknown, disabled, partial or edited entry is never updated in place.
        if((ConvertTo-Json $ExistingCanonicalTask -Compress -Depth 5) -ceq (ConvertTo-Json $task -Compress -Depth 5)){
            return @{Status='AlreadyConfigured';Task=$null}
        }
        return @{Status='TaskNeedsReview';Task=$null}
    }
    return @{Status='CreateOnlyPending';Task=$task}
}

function New-CafeManagedCleanSignInTaskPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$OwnerSid,[Parameter(Mandatory)][string]$InteractiveSid,
        [Parameter(Mandatory)][string]$LocalAppData,[Parameter(Mandatory)][string]$Mode,
        [switch]$FreshCheckInVerified,[switch]$ControllerVerified,[switch]$LocalOptIn,
        [switch]$PendingUnpair,[switch]$IsElevated,[switch]$ExistingTaskUnreadable,
        $ExistingCanonicalTask
    )
    # This is a task description, not an activation or permission. Using a
    # separate fixed name avoids modifying a legacy CafeLauncherHomeRemote task.
    $inputPlan=@{
        PairOwnerSid=$OwnerSid;InteractiveUserSid=$InteractiveSid;LocalAppData=$LocalAppData;Mode=$Mode
        HomeUpdateOptIn=$LocalOptIn;SignedPairVerified=$FreshCheckInVerified
        TrustedControllerVerified=$ControllerVerified;MigrationVerified=$FreshCheckInVerified
        PendingUnpair=$PendingUnpair;IsElevated=$IsElevated;ExistingTaskUnreadable=$ExistingTaskUnreadable
    }
    $result=New-CafeManagedHomeTaskPlan @inputPlan
    if($result.Status -cne 'CreateOnlyPending'){return $result}
    $task=$result.Task
    $task.Name='CafeLauncherHomeManagedSignIn'
    $task.Arguments='--home-sign-in'
    $task.RepeatMinutes=0
    if($null -ne $ExistingCanonicalTask){
        if((ConvertTo-Json $ExistingCanonicalTask -Compress -Depth 5) -ceq (ConvertTo-Json $task -Compress -Depth 5)){
            return @{Status='AlreadyConfigured';Task=$null}
        }
        return @{Status='TaskNeedsReview';Task=$null}
    }
    return $result
}

Export-ModuleMember -Function New-CafeManagedHomeTaskPlan,New-CafeManagedCleanSignInTaskPlan
