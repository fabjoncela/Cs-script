#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

# Private coordinator. The fixed controller, never a release or caller,
# supplies the durable and native adapters.
function Invoke-CafeCleanEnrollmentAtRoot($Requests,[hashtable]$Authority,[hashtable]$Tasks){
    $state='EnrollmentBlocked'
    try{
        if($Requests -isnot [array] -or $Requests.Count -ne 2 -or $Authority.Count -ne 4 -or $Tasks.Count -ne 2){return $state}
        foreach($key in @('CheckFresh','CaptureConsent','WritePrepared','Commit')){
            if($Authority[$key] -isnot [scriptblock]){return $state}
        }
        foreach($key in @('Read','Create')){if($Tasks[$key] -isnot [scriptblock]){return $state}}
        $first=$Requests[0]; $second=$Requests[1]
        if($first.Name -cne 'CafeLauncherHomeManagedSignIn' -or $first.Arguments -cne '--home-sign-in' -or $first.RepeatMinutes -ne 0 -or
           $second.Name -cne 'CafeLauncherHomeManagedUpdate' -or $second.Arguments -cne '--scheduled' -or $second.RepeatMinutes -ne 60 -or
           $first.UserSid -cne $second.UserSid -or $first.Executable -ine $second.Executable -or
           $first.RunLevel -cne 'LeastPrivilege' -or $second.RunLevel -cne 'LeastPrivilege' -or
           $first.LogonType -cne 'InteractiveToken' -or $second.LogonType -cne 'InteractiveToken'){return $state}
        foreach($item in $Requests){if((& $Tasks.Read $item) -cne 'Absent'){return 'ExistingTaskNeedsReview'}}
        $fresh=& $Authority.CheckFresh
        if($fresh -isnot [bool] -or -not $fresh){return 'CheckInRequired'}
        $consent=& $Authority.CaptureConsent
        if($consent -isnot [bool] -or -not $consent){return 'NotApproved'}
        $fresh=& $Authority.CheckFresh
        if($fresh -isnot [bool] -or -not $fresh){return 'CheckInRequired'}
        # Both task operations must remain inert without the final protected
        # marker, so ambiguous partial writes can never enable the agent.
        $state='EnrollmentRecoveryRequired'
        $prepared=& $Authority.WritePrepared $Requests
        if($prepared -isnot [bool] -or -not $prepared){return $state}
        foreach($item in $Requests){
            $fresh=& $Authority.CheckFresh
            if($fresh -isnot [bool] -or -not $fresh -or (& $Tasks.Read $item) -cne 'Absent'){return $state}
            if((& $Tasks.Create $item) -cne 'Created' -or (& $Tasks.Read $item) -cne 'Exact'){return $state}
        }
        foreach($item in $Requests){if((& $Tasks.Read $item) -cne 'Exact'){return $state}}
        $fresh=& $Authority.CheckFresh
        if($fresh -isnot [bool] -or -not $fresh){return $state}
        $done=& $Authority.Commit $Requests
        if($done -isnot [bool] -or -not $done){return $state}
        return 'Enrolled'
    }catch{return $state}
}
