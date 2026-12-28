#Requires -Version 5.1
# Optional local managed Starter task only. No mutation occurs on import.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Native=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStarterNative.psm1') -PassThru -DisableNameChecking
$script:Path='\CafeLauncherManagedHomeStarter'
$script:Leaf='CafeLauncherManagedHomeStarter'

function Test-CafeStarterScheduledTask($Task,[string]$Owner,[string]$ExpectedExe,[switch]$AllowDisabled){
    if(-not $Task -or $Task.Path -cne $script:Path -or (-not $AllowDisabled -and -not $Task.Enabled)){return $false}
    $d=$Task.Definition
    if(-not $d -or $d.Principal.UserId -cne $Owner -or [int]$d.Principal.LogonType -ne 3 -or
       [int]$d.Principal.RunLevel -ne 0 -or [int]$d.Settings.MultipleInstances -ne 2 -or
       [int]$d.Settings.RestartCount -ne 0 -or (-not $AllowDisabled -and -not $d.Settings.Enabled) -or $d.Actions.Count -ne 1 -or $d.Triggers.Count -ne 1){return $false}
    $a=$d.Actions.Item(1)
    $t=$d.Triggers.Item(1)
    return ([int]$a.Type -eq 0 -and $a.Path -ine '' -and $a.Path -ieq $ExpectedExe -and
        $a.Arguments -ceq '--home-starter' -and -not $a.WorkingDirectory -and
        [int]$t.Type -eq 9 -and $t.UserId -ceq $Owner -and $t.Enabled)
}

function Invoke-CafeStarterScheduledCreateOnce([scriptblock]$Allow,[scriptblock]$Read,[scriptblock]$Create,[scriptblock]$Matches) {
    try{
        if(-not (& $Allow)){return 'NotAuthorized'}
        $before=& $Read
        if($before){
            if(& $Matches $before){return 'AlreadyRegisteredExact'}
            return 'ExistingTaskUntouched'
        }
        if(-not (& $Allow)){return 'NotAuthorized'}
        try{$null=& $Create}catch{return 'RegistrationOutcomeUnknown'}
        $after=& $Read
        if(-not (& $Matches $after)){return 'RegistrationOutcomeUnknown'}
        if(-not (& $Allow)){return 'RegisteredButLocallyDisabled'}
        return 'RegisteredExact'
    }catch{return 'Unavailable'}
}

function Register-CafeManagedStarterSignIn($Enrollment,$Slot,[IO.FileStream]$VerifiedController,[scriptblock]$FreshActivation) {
    # Genuine local enrollment coordinator only. The paired agent's normal
    # CafeLauncherHomeRemote task is not read or touched by this entry.
    try{
        if(-not $Enrollment -or $Enrollment.Status -cne 'ProtectedStarterEnrollmentCommitted' -or
           -not $Slot -or $Slot.Status -cne 'RetainedStarterProofVerifiedHeld' -or $Slot.Family -cne 'Starter' -or
           $Enrollment.StartupEntryVerified -isnot [bool] -or -not $Enrollment.StartupEntryVerified -or
           $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not (& $FreshActivation)){return 'NotAuthorized'}
        $id=& $script:Native {Get-CafeStarterCurrentIdentity}
        if($id.Owner -cne $Enrollment.Owner -or $Enrollment.PairTag -cnotmatch '\A[a-f0-9]{64}\z'){return 'NotAuthorized'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $root=Join-Path $local 'CafeLauncher\Managed\HomeStarter'
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Slot.Version
        $exe=Join-Path $root ('slots\'+$Slot.Version+'\CafeHomeStartBroker.exe')
        & $script:Core {param($p) Assert-CafeManagedPath $p} $exe
        if($Slot.Exe -isnot [IO.FileStream] -or $Slot.Exe.Name -ine $exe -or -not $Slot.Exe.CanRead -or
           $Slot.Exe.CanWrite -or -not [CafeBootstrapIdentity]::SingleRegular($Slot.Exe.SafeFileHandle)){return 'NotAuthorized'}
        # The stable verified controller chooses the committed slot. Pointing
        # this task at the first slot would strand Startup after any update.
        $controller=Join-Path $local 'CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $controller
        if(-not $VerifiedController -or $VerifiedController.Name -ine $controller -or
           -not $VerifiedController.CanRead -or $VerifiedController.CanWrite -or
           -not [CafeBootstrapIdentity]::SingleRegular($VerifiedController.SafeFileHandle)){return 'NotAuthorized'}
        $schedule=New-Object -ComObject 'Schedule.Service'
        $schedule.Connect()
        $folder=$schedule.GetFolder('\')
        $verify={param($t) Test-CafeStarterScheduledTask $t $id.Owner $controller}
        $read={
            try{return $folder.GetTask($script:Path)}
            catch [System.Runtime.InteropServices.COMException]{
                if(($_.Exception.HResult -band 65535) -eq 2){return}
                throw
            }
        }
        $create={
            $task=$schedule.NewTask(0)
            $task.RegistrationInfo.Description='Optional Cafe Home Starter. Runs only the verified local receiver after Windows sign-in.'
            $task.Principal.UserId=$id.Owner
            $task.Principal.LogonType=3
            $task.Principal.RunLevel=0
            $task.Settings.MultipleInstances=2
            $task.Settings.RestartCount=0
            $task.Settings.Enabled=$true
            $task.Settings.AllowDemandStart=$true
            $task.Settings.ExecutionTimeLimit='PT0S'
            $task.Settings.DisallowStartIfOnBatteries=$false
            $task.Settings.StopIfGoingOnBatteries=$false
            $task.Settings.StartWhenAvailable=$false
            $trigger=$task.Triggers.Create(9)
            $trigger.Id='CafeManagedStarterOwnerSignIn'
            $trigger.UserId=$id.Owner
            $trigger.Enabled=$true
            $action=$task.Actions.Create(0)
            $action.Path=$controller
            $action.Arguments='--home-starter'
            # TASK_CREATE, not create-or-update. Regular Home startup, old
            # pilot task, Windows credentials and elevation are untouched.
            $null=$folder.RegisterTaskDefinition($script:Leaf,$task,2,$id.Owner,$null,3,$null)
        }
        return Invoke-CafeStarterScheduledCreateOnce $FreshActivation $read $create $verify
    }catch{return 'Unavailable'}
}
function Invoke-CafeStarterScheduledRetire([scriptblock]$Authorized,[scriptblock]$Read,[scriptblock]$Disable,[scriptblock]$Delete,[scriptblock]$Matches,[bool]$Remove){
    try{
        if(-not (& $Authorized)){return 'NotAuthorized'}
        $task=& $Read
        if(-not $task){return 'AlreadyAbsent'}
        if(-not (& $Matches $task)){return 'ForeignTaskUntouched'}
        if($task.Enabled){
            if(-not (& $Authorized)){return 'NotAuthorized'}
            try{$null=& $Disable $task}catch{return 'OutcomeUnknown'}
        }
        $task=& $Read
        if(-not $task){return 'AlreadyAbsent'}
        if(-not (& $Matches $task) -or $task.Enabled){return 'OutcomeUnknown'}
        if(-not $Remove){return 'DisabledExact'}
        # Do not stop a running task. The owner retirement coordinator must
        # hold the receiver-loop fence and independently prove its process exit.
        if([int]$task.State -eq 4){return 'DeferredRunning'}
        if(-not (& $Authorized)){return 'NotAuthorized'}
        $before=& $Read
        if(-not $before){return 'AlreadyAbsent'}
        if(-not (& $Matches $before) -or $before.Enabled -or [int]$before.State -eq 4){return 'OutcomeUnknown'}
        try{$null=& $Delete $before}catch{return 'OutcomeUnknown'}
        if(& $Read){return 'OutcomeUnknown'}
        return 'RemovedExact'
    }catch{return 'OutcomeUnknown'}
}
Export-ModuleMember -Function @()
