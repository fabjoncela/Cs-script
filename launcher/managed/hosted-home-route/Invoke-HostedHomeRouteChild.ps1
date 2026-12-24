#Requires -Version 5.1
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$phase='identity'
$task=$null;$folder=$null;$service=$null;$registered=$false;$running=$null
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.User.Value -cne $ExpectedSid -or $self.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
            ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not disposable standard owner.'}
    }finally{$id.Dispose();$self.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){[Environment]::SetEnvironmentVariable($key,$null,'Process')}}
    $local=[Environment]::GetFolderPath('LocalApplicationData')
    if($local -cnotmatch '(?i)\\CafeHRoute[a-f0-9]{8}\\AppData\\Local\z' -or $PSScriptRoot -cnotmatch '(?i)\\CafeHomeHostedRoute-[a-f0-9]{32}\z' -or [IO.Path]::GetDirectoryName($PSScriptRoot) -ine [Environment]::GetFolderPath('CommonApplicationData')){throw 'Wrong disposable scope.'}
    $scratch=Join-Path $local 'CafeRoutePrequal'
    if(Test-Path -LiteralPath $scratch){throw 'Existing fixture output.'}
    $null=[IO.Directory]::CreateDirectory($scratch)
    $marker=Join-Path $scratch 'witness.txt'
    $nonce=[guid]::NewGuid().ToString('N')
    if($marker -match "['\r\n]"){throw 'Unsafe fixture path.'}
    # Fixed inert witness only, no actual runtime/job/backend.
    $payload='$id=[Security.Principal.WindowsIdentity]::GetCurrent();try{if($id.User.Value -ceq '''+$ExpectedSid+'''){[IO.File]::WriteAllText('''+$marker+''','''+$nonce+''')}}finally{$id.Dispose()}'
    $legacyArguments='-NoProfile -STA -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($payload))
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $route=Import-Module (Join-Path $PSScriptRoot 'source\home-remote\managed\CafeManagedHomeSignInTaskRoute.psm1') -PassThru -DisableNameChecking
    $phase='native owner task create'
    $service=New-Object -ComObject 'Schedule.Service';$service.Connect();$folder=$service.GetFolder('\')
    if(@($folder.GetTasks(1)|Where-Object Name -ceq 'CafeLauncherHomeRemote').Count){throw 'Existing protected task.'}
    $definition=$service.NewTask(0);$definition.RegistrationInfo.URI='\CafeLauncherHomeRemote'
    $definition.Principal.UserId=$ExpectedSid;$definition.Principal.LogonType=3;$definition.Principal.RunLevel=0
    $trigger=$definition.Triggers.Create(9);$trigger.UserId=$ExpectedSid
    $action=$definition.Actions.Create(0);$action.Path=$ps;$action.Arguments=$legacyArguments
    $definition.Settings.StartWhenAvailable=$false;$definition.Settings.DisallowStartIfOnBatteries=$false
    $sddl='O:'+$ExpectedSid+'G:'+$ExpectedSid+'D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FA;;;'+$ExpectedSid+')'
    $task=$folder.RegisterTaskDefinition('CafeLauncherHomeRemote',$definition,2,$ExpectedSid,$null,3,$sddl)
    $registered=$true
    $phase='native exact route verification'
    $accepted=& $route {
        param($task,$sid,$ps,$legacyArguments,$local)
        $snapshot=ConvertTo-CafeRouteSnapshot ([string]$task.Xml) ([string]$task.GetSecurityDescriptor(7))
        $policy=@{OwnerSid=$sid;PowerShellPath=$ps;LegacyArgumentsSha256=(Get-CafeRouteDigest $script:Utf8.GetBytes($legacyArguments));ControllerPath=(Join-Path $local 'CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe')}
        $observed=@{Snapshot=$snapshot;RunLevel=[int]$task.Definition.Principal.RunLevel}
        $actual=Read-CafeRouteSnapshot $snapshot $policy $observed
        return ($actual.Mode -ceq 'Legacy' -and (Get-CafeApprovedLegacyArgumentsDigest $snapshot) -ceq $policy.LegacyArgumentsSha256)
    } $task $ExpectedSid $ps $legacyArguments $local
    if($accepted -ne $true){throw 'Exact native route not accepted.'}
    Write-Host 'PHASE: actual owner legacy task route accepted'
    $phase='actual InteractiveToken task run'
    $running=$task.Run($null)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while($clock.Elapsed.TotalSeconds -lt 20 -and -not [IO.File]::Exists($marker)){Start-Sleep -Milliseconds 100}
    if(-not [IO.File]::Exists($marker) -or [IO.File]::ReadAllText($marker) -cne $nonce){throw 'No actual owner witness.'}
    $phase='fixture task idle and exact cleanup'
    while($clock.Elapsed.TotalSeconds -lt 25 -and $task.State -ne 3){Start-Sleep -Milliseconds 100}
    if($task.State -ne 3){throw 'Fixture task did not become ready.'}
    $folder.DeleteTask('CafeLauncherHomeRemote',0);$registered=$false
    if(@($folder.GetTasks(1)|Where-Object Name -ceq 'CafeLauncherHomeRemote').Count){throw 'Fixture route remained.'}
    Write-Host 'PASS: genuine disposable owner InteractiveToken task executed fixed witness and was removed.'
}catch{
    $reason='UnhandledFixtureError'
    switch -Exact ($_.Exception.Message){
        'The sign-in task is not owned by the paired Windows account.' {$reason='NativeOwnerMismatch'}
        'Unknown Home sign-in task shape.' {$reason='NativeTaskShape'}
        'The sign-in task does not have verified least privilege.' {$reason='NativeRunLevel'}
        'Unrecognized or differently owned Home sign-in route.' {$reason='NativeOwnerOrRoute'}
        'The action is not the exact approved legacy or managed entry.' {$reason='NativeActionDigest'}
        'Unexpected task value.' {$reason='NativeTaskValue'}
        'Native privilege evidence does not match this exact task.' {$reason='NativePrivilegeEvidence'}
        'Exact native route not accepted.' {$reason='NativeRouteRejected'}
        'No actual owner witness.' {$reason='InteractiveTokenNotQualified'}
        'Fixture task did not become ready.' {$reason='FixtureTaskNotIdle'}
    }
    if($reason -ceq 'UnhandledFixtureError' -and $_.Exception.HResult -eq -2147024891){$reason='AccessDenied'}
    Write-Host ('FAIL: '+$phase+' ('+$reason+')')
    exit 1
}
finally{
    if($registered -and $folder -and $task){try{if($task.State -eq 3){$folder.DeleteTask('CafeLauncherHomeRemote',0)}}catch{}}
    foreach($x in @($running,$task,$folder,$service)){if($x -and [Runtime.InteropServices.Marshal]::IsComObject($x)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($x)}}
}
