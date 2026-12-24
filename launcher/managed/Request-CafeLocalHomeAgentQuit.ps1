#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedControllerSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{12}\z')][string]$ExpectedAgentBuild
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# In a trusted source checkout share the verified controller's exact helper.
# Retain the original fixed standalone procedure below for a separately
# obtained single-file maintenance script with no adjacent source checkout.
$routeModule=Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedHomeSignInTaskRoute.psm1'
if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotInteractive'}
if(Test-Path -LiteralPath $routeModule -PathType Leaf){
    $module=Import-Module $routeModule -PassThru -DisableNameChecking
    return (& $module {param($c,$b) Request-CafeExactLocalHomeAgentQuit -ExpectedControllerSha256 $c -ExpectedAgentBuild $b} $ExpectedControllerSha256 $ExpectedAgentBuild)
}
if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){return 'NotInteractive'}
$event=$null
try{
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $entry=Join-Path $root 'Managed\entry\CafeManagedUpdateHost.exe'
    $status=Join-Path $root 'HomeRemote\AgentStatus.json'
    if((Get-Item -LiteralPath $status).Length -gt 4096 -or
       ((Get-Item -LiteralPath $status).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
       (Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant() -cne $ExpectedControllerSha256){return 'IdentityNotVerified'}
    $s=Get-Content -LiteralPath $status -Raw|ConvertFrom-Json
    $now=[DateTime]::UtcNow.Ticks
    if($s.version -ne 1 -or $s.packageBuild -cne $ExpectedAgentBuild -or
       $s.ready -ne $true -or $s.paused -ne $false -or $s.advancedBusy -ne $false -or
       [long]$s.updated -gt $now -or ($now-[long]$s.updated) -gt [TimeSpan]::FromSeconds(10).Ticks -or
       (Get-Process -Name cs2 -ErrorAction SilentlyContinue)){return 'NotIdleOrStale'}
    $task=Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\'
    if($task.State -ne 'Running' -or @($task.Actions).Count -ne 1 -or
       $task.Actions.Execute -ine $entry -or $task.Actions.Arguments -cne '--home-sign-in'){return 'StartupRouteChanged'}
    $worker=Get-Process -Id ([int]$s.pid) -ErrorAction Stop
    $controllers=@(Get-Process -Name CafeManagedUpdateHost -ErrorAction SilentlyContinue)
    if($controllers.Count -ne 1 -or $controllers[0].Path -ine $entry -or
       $controllers[0].SessionId -ne $session -or
       $worker.ProcessName -ine 'powershell' -or $worker.SessionId -ne $session -or
       $worker.StartTime.ToUniversalTime().Ticks -ne [long]$s.started){return 'IdentityNotVerified'}
    $child=Get-CimInstance Win32_Process -Filter ('ProcessId='+[int]$s.pid)
    if($child.ParentProcessId -ne $controllers[0].Id -or
       (Invoke-CimMethod -InputObject $child -MethodName GetOwnerSid).Sid -cne $owner){return 'IdentityNotVerified'}
    $name='Local\CafeHomeMaintenanceQuit-'+$owner+'-'+[int]$s.pid+'-'+[long]$s.started
    try{$event=[Threading.EventWaitHandle]::OpenExisting($name,[Security.AccessControl.EventWaitHandleRights]::Modify)}
    catch [Threading.WaitHandleCannotBeOpenedException]{return 'LocalQuitNotSupported'}
    if(-not $event.Set()){return 'QuitRequestFailed'}
    # Accepted signal is not proof of an exit. Do not force-stop or start the task.
    $limit=[DateTime]::UtcNow.AddSeconds(20)
    do{
        if((Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\').State -eq 'Ready' -and
           -not (Get-Process -Name CafeManagedUpdateHost -ErrorAction SilentlyContinue)){
            return 'AgentQuitConfirmed'
        }
        Start-Sleep -Milliseconds 300
    }while([DateTime]::UtcNow -lt $limit)
    return 'AgentQuitDeferred'
}catch{return 'LocalQuitNotConfirmed'}
finally{if($event){$event.Dispose()}}
