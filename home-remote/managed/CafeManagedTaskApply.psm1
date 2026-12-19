#Requires -Version 5.1
# Instantiated by an independently authenticated installer after Home migration.
# No live task is registered by import, a portable BAT, or a dashboard request.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$planModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -DisableNameChecking -PassThru
$coreModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$utf8=[Text.UTF8Encoding]::new($false,$true)

function New-CafeManagedTaskNative($Task) {
    $service=New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder=$service.GetFolder('\')
    try{
        $existing=$folder.GetTask($Task.Name)
        if($existing){return 'TaskNeedsReview'}
    }catch{
        # File not found is the only reason to create. Access denied or other
        # Scheduler errors do not establish that the name is free.
        $errorCode=$_.Exception.HResult
        if($errorCode -ne -2147024894 -and $_.Exception.InnerException){
            $errorCode=$_.Exception.InnerException.HResult
        }
        if($errorCode -ne -2147024894){throw}
    }
    $definition=$service.NewTask(0)
    $definition.RegistrationInfo.Description='Cafe Home Agent verified update check'
    $definition.Principal.UserId=$Task.UserSid
    $definition.Principal.LogonType=3 # TASK_LOGON_INTERACTIVE_TOKEN
    $definition.Principal.RunLevel=0 # TASK_RUNLEVEL_LUA
    $definition.Settings.Enabled=$true
    $definition.Settings.WakeToRun=$Task.WakeToRun
    $definition.Settings.StartWhenAvailable=$Task.StartWhenAvailable
    $definition.Settings.DisallowStartIfOnBatteries=$Task.DisallowStartOnBattery
    $definition.Settings.StopIfGoingOnBatteries=$true
    $definition.Settings.MultipleInstances=2 # TASK_INSTANCES_IGNORE_NEW
    $definition.Settings.ExecutionTimeLimit='PT'+$Task.ExecutionLimitMinutes+'M'
    $trigger=$definition.Triggers.Create(9) # TASK_TRIGGER_LOGON
    $trigger.UserId=$Task.UserSid
    $trigger.Delay='PT1M'
    $trigger.Repetition.Interval='PT'+$Task.RepeatMinutes+'M'
    $action=$definition.Actions.Create(0) # TASK_ACTION_EXEC
    $action.Path=$Task.Executable
    $action.Arguments=$Task.Arguments
    $action.WorkingDirectory=$Task.WorkingDirectory
    # TASK_CREATE (2) and the exact owner; never use CREATE_OR_UPDATE or pass a password.
    $registered=$folder.RegisterTaskDefinition($Task.Name,$definition,2,$Task.UserSid,$null,3,$null)
    if($registered -and $registered.Path -ceq ('\'+$Task.Name)){return 'Registered'}
    return 'RegistrationUnverified'
}

function Get-CafeManagedTaskEvidence([string]$Root,[string]$PublisherPin) {
    & $coreModule {
        param($root,$pin,$encoding)
        $parent=[IO.Path]::GetDirectoryName($root)
        $settings=$encoding.GetString((Read-CafeManagedBytes (Join-Path $parent 'DeviceSettings.json') 1MB)) | ConvertFrom-Json
        if($settings.Environment -cne 'HomePC'){return 'CafeMode'}
        $home=Join-Path $parent 'HomeRemote'
        Assert-CafeManagedPath (Join-Path $home 'Device.json')
        if(Test-CafeManagedExists (Join-Path $home 'UnpairPending')){return 'Disabled'}
        $key=Read-CafeManagedBytes (Join-Path $root 'publisher-key.xml') 8192
        if((Get-CafeManagedSHA $key) -cne $pin){return 'TrustRequired'}
        $wanted='{"schema":1,"publisherKeySha256":"'+$pin+'"}'
        if($encoding.GetString((Read-CafeManagedBytes (Join-Path $root 'migration.json') 256)) -cne $wanted){return 'TrustRequired'}
        $current=Get-CafeManagedCurrent -Root $root
        if($current.Status -cne 'Active' -or -not $current.Confirmed -or -not $current.AgentPath){return 'TrustRequired'}
        # Do not enable a scheduler for an agent that cannot distinguish an
        # acknowledged maintenance stop from a manual Quit.
        $body=$encoding.GetString((Read-CafeManagedBytes $current.AgentPath 2MB))
        if(@(($body -split '\r?\n') | Select-Object -First 32) -cnotcontains '# CAFE_MANAGED_STOP_ACK_V1'){
            return 'CompatibleAgentRequired'
        }
        return 'ApprovedHome'
    } $Root $PublisherPin $utf8
}

function Install-CafeManagedHomeUpdateTask {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-\d+(?:-\d+){1,15}\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [switch]$HomeUpdateOptIn
    )
    if(-not $HomeUpdateOptIn -or -not [Environment]::UserInteractive){return 'Disabled'}
    $user=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $principal=[Security.Principal.WindowsPrincipal]::new($user)
        if($self.SessionId -eq 0 -or $user.IsSystem -or $user.User.Value -cne $PairedUserSid -or
           $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'WrongOwner'}
    }finally{$user.Dispose();$self.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'InvalidLocalProfile'}
    $root=Join-Path $local 'CafeLauncher\Managed'
    $held=$null
    try{
        $evidence=Get-CafeManagedTaskEvidence $root $IndependentPublisherPin
        if($evidence -cne 'ApprovedHome'){return $evidence}
        $planned=& $planModule {
            param($local,$sid)
            New-CafeManagedHomeTaskPlan -LocalAppData $local -Mode HomePC -PairOwnerSid $sid -InteractiveUserSid $sid `
                -HomeUpdateOptIn -SignedPairVerified -TrustedControllerVerified -MigrationVerified
        } $local $PairedUserSid
        if($planned.Status -cne 'CreateOnlyPending'){return $planned.Status}
        $target=$planned.Task.Executable
        & $coreModule {param($f) Assert-CafeManagedPath (Get-CafeManagedLocalPath $f)} $target
        $held=[IO.FileStream]::new($target,'Open','Read','Read')
        if($held.Length -lt 1 -or $held.Length -gt 32MB){return 'TrustRequired'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $AuthenticatedControllerSha256){return 'TrustRequired'}
        if(-not $PSCmdlet.ShouldProcess($planned.Task.Name,'Create the per-user, non-elevated Home updater task')){return 'NotApproved'}
        if((Get-CafeManagedTaskEvidence $root $IndependentPublisherPin) -cne 'ApprovedHome'){return 'TrustRequired'}
        return (New-CafeManagedTaskNative $planned.Task)
    }catch{return 'TaskNeedsReview'}
    finally{if($held){$held.Dispose()}}
}

Export-ModuleMember -Function Install-CafeManagedHomeUpdateTask
