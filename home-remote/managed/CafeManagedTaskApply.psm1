#Requires -Version 5.1
# Instantiated by an independently authenticated installer after Home migration.
# No live task is registered by import, a portable BAT, or a dashboard request.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$planModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -DisableNameChecking -PassThru
$coreModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeManagedTaskFolder {
    $service=New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    return $service.GetFolder('\')
}

function Get-CafeManagedTaskRecord($Folder,[string]$Name){
    try{return $Folder.GetTask($Name)}
    catch{
        $code=$_.Exception.HResult
        if($code -ne -2147024894 -and $_.Exception.InnerException){$code=$_.Exception.InnerException.HResult}
        if($code -ne -2147024894){throw}
        return $null
    }
}

function Test-CafeManagedTaskSid([string]$Identity,[string]$Expected){
    if($Identity -ieq $Expected){return $true}
    if(-not $Identity){return $false}
    try{return ([Security.Principal.NTAccount]::new($Identity).Translate([Security.Principal.SecurityIdentifier]).Value -ceq $Expected)}
    catch{return $false}
}
function Test-CafeManagedTaskDuration([string]$Actual,[int]$Minutes){
    try{return ([Xml.XmlConvert]::ToTimeSpan($Actual) -eq [TimeSpan]::FromMinutes($Minutes))}
    catch{return $false}
}

function Test-CafeManagedTaskRecord($Entry,$Task) {
    try {
        $d=$Entry.Definition
        $p=$d.Principal
        $s=$d.Settings
        if($Entry.Path -cne ('\'+$Task.Name) -or -not $Entry.Enabled -or -not $s.Enabled -or
           -not (Test-CafeManagedTaskSid $p.UserId $Task.UserSid) -or $p.LogonType -ne 3 -or $p.RunLevel -ne 0 -or
           $d.Triggers.Count -ne 1 -or $d.Actions.Count -ne 1 -or
           $s.WakeToRun -or $s.StartWhenAvailable -or -not $s.DisallowStartIfOnBatteries -or
           -not $s.StopIfGoingOnBatteries -or $s.MultipleInstances -ne 2 -or
           -not (Test-CafeManagedTaskDuration $s.ExecutionTimeLimit $Task.ExecutionLimitMinutes)){
            return $false
        }
        $t=$d.Triggers.Item(1)
        $a=$d.Actions.Item(1)
        $repeatMatches=if($Task.RepeatMinutes -eq 0){[string]::IsNullOrEmpty([string]$t.Repetition.Interval)}
        else{Test-CafeManagedTaskDuration $t.Repetition.Interval $Task.RepeatMinutes}
        return ($t.Type -eq 9 -and $t.Enabled -and (Test-CafeManagedTaskSid $t.UserId $Task.UserSid) -and
                (Test-CafeManagedTaskDuration $t.Delay 1) -and $repeatMatches -and
                -not $t.Repetition.Duration -and -not $t.Repetition.StopAtDurationEnd -and
                $a.Type -eq 0 -and $a.Path -ieq $Task.Executable -and $a.Arguments -ceq $Task.Arguments -and
                $a.WorkingDirectory -ieq $Task.WorkingDirectory)
    }catch{return $false}
}

function Confirm-CafeManagedTaskConsent {
    Add-Type -AssemblyName System.Windows.Forms
    $body='Enable automatic updates for Cafe Home Agent on this Windows account?'+[Environment]::NewLine+[Environment]::NewLine+
          'Cafe verifies updates and waits until no remote job or CS2 is running. If an update fails its startup checks, Cafe keeps the previous working version. Your pairing and allowed actions stay the same. Future updates do not ask again.'
    return ([Windows.Forms.MessageBox]::Show($body,'Cafe Home Agent automatic updates',
        [Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,
        [Windows.Forms.MessageBoxDefaultButton]::Button2) -eq [Windows.Forms.DialogResult]::Yes)
}

function Invoke-CafeManagedTaskEnrollment($Task,[scriptblock]$Approve,[scriptblock]$FinalCheck) {
    $folder=Get-CafeManagedTaskFolder
    $existing=Get-CafeManagedTaskRecord $folder $Task.Name
    if($existing){
        if(Test-CafeManagedTaskRecord $existing $Task){return 'AlreadyConfigured'}
        return 'TaskNeedsReview'
    }
    $answer=& $Approve
    if($answer -isnot [bool] -or -not $answer){return 'NotApproved'}
    $allowed=& $FinalCheck
    if($allowed -isnot [bool] -or -not $allowed){return 'TrustRequired'}
    $registered=New-CafeManagedTaskNative $Task
    if($registered -ceq 'Registered'){
        $entry=Get-CafeManagedTaskRecord $folder $Task.Name
        if(-not $entry -or -not (Test-CafeManagedTaskRecord $entry $Task)){return 'RegistrationUnverified'}
    }
    return $registered
}

function New-CafeManagedTaskNative($Task) {
    $service=New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder=$service.GetFolder('\')
    if(Get-CafeManagedTaskRecord $folder $Task.Name){return 'TaskNeedsReview'}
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
    if($Task.RepeatMinutes -gt 0){$trigger.Repetition.Interval='PT'+$Task.RepeatMinutes+'M'}
    $action=$definition.Actions.Create(0) # TASK_ACTION_EXEC
    $action.Path=$Task.Executable
    $action.Arguments=$Task.Arguments
    $action.WorkingDirectory=$Task.WorkingDirectory
    # TASK_CREATE (2) and the exact owner; never use CREATE_OR_UPDATE or pass a password.
    $registered=$folder.RegisterTaskDefinition($Task.Name,$definition,2,$Task.UserSid,$null,3,$null)
    if($registered -and $registered.Path -ceq ('\'+$Task.Name)){return 'Registered'}
    return 'RegistrationUnverified'
}

function Test-CafeCleanTaskPlanBinding($Actual,$Expected){
    if($null -eq $Actual -or $null -eq $Expected){return $false}
    return ((ConvertTo-Json -InputObject $Actual -Depth 5 -Compress) -ceq (ConvertTo-Json -InputObject $Expected -Depth 5 -Compress))
}

function New-CafeNativeCleanTaskAdapters($SignIn,$Update,[scriptblock]$CanCreate){
    # Called by the fixed installer under its activity fence. Even a
    # create-only action must reverify consent and the exact signed EXE.
    if($SignIn.Name -cne 'CafeLauncherHomeManagedSignIn' -or $Update.Name -cne 'CafeLauncherHomeManagedUpdate' -or -not $CanCreate){
        throw 'Expected fixed clean Home task routes and installer authority.'
    }
    $module=$ExecutionContext.SessionState.Module
    $plans=@{}
    foreach($plan in @($SignIn,$Update)){
        $plans.Add($plan.Name,($plan|ConvertTo-Json -Depth 5 -Compress|ConvertFrom-Json))
    }
    return @{
        Read={
            param($task)
            & $module {
                param($item,$sealed)
                if(-not $sealed.ContainsKey($item.Name) -or -not (Test-CafeCleanTaskPlanBinding $item $sealed[$item.Name])){return 'Conflict'}
                try{
                    $record=Get-CafeManagedTaskRecord (Get-CafeManagedTaskFolder) $item.Name
                    if($null -eq $record){return 'Absent'}
                    if(Test-CafeManagedTaskRecord $record $sealed[$item.Name]){return 'Exact'}
                    return 'Conflict'
                }catch{return 'Conflict'}
            } $task $plans
        }.GetNewClosure()
        Create={
            param($task)
            & $module {
                param($item,$sealed,$guard)
                if(-not $sealed.ContainsKey($item.Name) -or -not (Test-CafeCleanTaskPlanBinding $item $sealed[$item.Name])){return 'Conflict'}
                try{
                    $mayCreate=& $guard
                    if($mayCreate -isnot [bool] -or -not $mayCreate){return 'Refused'}
                    # Registration is TASK_CREATE: a racing third party entry
                    # is never overwritten. The sequencer verifies read-back.
                    if((New-CafeManagedTaskNative $sealed[$item.Name]) -ceq 'Registered'){return 'Created'}
                    return 'Refused'
                }catch{return 'Refused'}
            } $task $plans $CanCreate
        }.GetNewClosure()
    }
}

function Get-CafeManagedTaskEvidence([string]$Root,[string]$PublisherPin) {
    $reader=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
    & $coreModule {
        param($root,$pin,$encoding,$enrollmentReader)
        $parent=[IO.Path]::GetDirectoryName($root)
        $settings=$encoding.GetString((Read-CafeManagedBytes (Join-Path $parent 'DeviceSettings.json') 1MB)) | ConvertFrom-Json
        if($settings.Environment -cne 'HomePC'){return 'CafeMode'}
        # Do not shadow PowerShell's protected HOME variable.
        $homeRemoteDirectory=Join-Path $parent 'HomeRemote'
        Assert-CafeManagedPath (Join-Path $homeRemoteDirectory 'Device.json')
        if(Test-CafeManagedExists (Join-Path $homeRemoteDirectory 'UnpairPending')){return 'Disabled'}
        $key=Read-CafeManagedBytes (Join-Path $root 'publisher-key.xml') 8192
        if((Get-CafeManagedSHA $key) -cne $pin){return 'TrustRequired'}
        if(Test-CafeManagedExists (Join-Path $root 'home-clean-enrolled.bin')){
            if(Test-CafeManagedExists (Join-Path $root 'migration.json')){return 'TrustRequired'}
            $approved=& $enrollmentReader {
                param($p,$pin)
                try{$null=Read-MigrationCleanEnrollment $p $pin;return $true}catch{return $false}
            } $root $pin
            if($approved -isnot [bool] -or -not $approved){return 'TrustRequired'}
        }else{
        $marker=$encoding.GetString((Read-CafeManagedBytes (Join-Path $root 'migration.json') 256))
        $pattern='\A(?:\{"schema":1,"publisherKeySha256":"'+$pin+'"\}|\{"schema":2,"publisherKeySha256":"'+$pin+'","homeRouteIntentSha256":"[a-f0-9]{64}"\})\z'
        if($marker -cnotmatch $pattern){return 'TrustRequired'}
        }
        $current=Get-CafeManagedCurrent -Root $root
        if($current.Status -cne 'Active' -or -not $current.Confirmed -or -not $current.AgentPath){return 'TrustRequired'}
        # Do not enable a scheduler for an agent that cannot distinguish an
        # acknowledged maintenance stop from a manual Quit.
        $body=$encoding.GetString((Read-CafeManagedBytes $current.AgentPath 2MB))
        if(@(($body -split '\r?\n') | Select-Object -First 32) -cnotcontains '# CAFE_MANAGED_STOP_ACK_V1'){
            return 'CompatibleAgentRequired'
        }
        return 'ApprovedHome'
    } $Root $PublisherPin $utf8 $reader
}

function Get-CafeManagedTaskRegistrationState($Task) {
    $existing=Get-CafeManagedTaskRecord (Get-CafeManagedTaskFolder) $Task.Name
    if(-not $existing){return 'NotConfigured'}
    if(-not (Test-CafeManagedTaskRecord $existing $Task)){return 'TaskNeedsReview'}
    return 'Configured'
}

function Get-CafeManagedHomeUpdateTaskStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256
    )
    # For use by an already authenticated local controller. This is a
    # read-only check of opt-in, not authorization supplied by a server job.
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'Disabled'}
    $user=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($self.SessionId -eq 0 -or $user.IsSystem -or $user.User.Value -cne $PairedUserSid -or
           [Security.Principal.WindowsPrincipal]::new($user).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'WrongOwner'}
    }finally{$user.Dispose();$self.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'InvalidLocalProfile'}
    $root=Join-Path $local 'CafeLauncher\Managed'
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
        $digest=& $coreModule {param($f) Get-CafeManagedSHA (Read-CafeManagedBytes $f 32MB)} $target
        if($digest -cne $AuthenticatedControllerSha256){return 'TrustRequired'}
        return (Get-CafeManagedTaskRegistrationState $planned.Task)
    }catch{return 'TaskNeedsReview'}
}

function Install-CafeManagedHomeUpdateTask {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-\d+(?:-\d+){1,15}\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [switch]$HomeUpdateOptIn,[switch]$RequestConsent
    )
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'Disabled'}
    if((-not $HomeUpdateOptIn -and -not $RequestConsent) -or ($HomeUpdateOptIn -and $RequestConsent) -or -not [Environment]::UserInteractive){return 'Disabled'}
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
        $approve={
            if($RequestConsent){return (Confirm-CafeManagedTaskConsent)}
            # An independently trusted installer may already have captured the
            # specific opt-in on this same Windows session.
            return [bool]$HomeUpdateOptIn
        }
        $recheck={(Get-CafeManagedTaskEvidence $root $IndependentPublisherPin) -ceq 'ApprovedHome'}
        return (Invoke-CafeManagedTaskEnrollment $planned.Task $approve $recheck)
    }catch{return 'TaskNeedsReview'}
    finally{if($held){$held.Dispose()}}
}

Export-ModuleMember -Function Install-CafeManagedHomeUpdateTask,Get-CafeManagedHomeUpdateTaskStatus
