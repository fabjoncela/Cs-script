#Requires -Version 5.1
param([ValidateSet('Host','Leader','Contender','Tray')][string]$Role='Host',[string]$ExpectedSid)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Wait-FixtureFile([string]$File){
    $limit=[Diagnostics.Stopwatch]::StartNew()
    while($limit.Elapsed.TotalSeconds -lt 40){
        if([IO.File]::Exists($File)){
            $value=[IO.File]::ReadAllText($File)
            if($value){return $value}
        }
        Start-Sleep -Milliseconds 200
    }
    throw ('Missing session evidence: '+[IO.Path]::GetFileName($File))
}
if($Role -ne 'Host'){
    $data=Join-Path $PSScriptRoot 'data'
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $lease=$null
    try{
        if($id.User.Value -cne $ExpectedSid -or $id.Name -cnotmatch '\\CafeLock[a-f0-9]{10}\z' -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Unexpected fixture account.'
        }
        $local=[Environment]::GetFolderPath('LocalApplicationData')
        if(!$local -or [IO.Path]::GetFileName([Environment]::GetFolderPath('UserProfile')) -ine ($id.Name.Split('\')[-1])){
            throw 'Unexpected fixture profile.'
        }
        $root=Join-Path $local 'CafeLauncher\HomeRemote'
        $tokens=$null
        $errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'HomeRemote.ps1'),[ref]$tokens,[ref]$errors)
        if($errors.Count){throw 'Agent parse failed.'}
        foreach($name in @('Test-HomeManagedSafeItem','Enter-HomeWorkerLease')){
            $fn=$ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
            if(@($fn).Count -ne 1){throw 'Missing unique worker helper.'}
            . ([scriptblock]::Create($fn[0].Extent.Text))
        }
        [IO.File]::WriteAllText((Join-Path $data ($Role+'.session')),[string]$session)
        $source=Join-Path $PSScriptRoot 'HomeRemote.ps1'
        $pin='221b449470461d62c47598eced5c300705d566c825e9f61afe37899243de7074'
        if((Get-FileHash -LiteralPath $source).Hash.ToLowerInvariant() -cne $pin){throw 'Unapproved source bytes.'}
        if($Role -ceq 'Tray'){
            if($session -eq 0 -or -not [Environment]::UserInteractive){throw 'Expected desktop.'}
            # Only the fixture pumps a local exit signal. No changes to the agent or pairing.
            Add-Type -AssemblyName System.Windows.Forms
            $stopPath=Join-Path $data 'exit-tray'
            $watch=[Windows.Forms.Timer]::new()
            $watch.Interval=250
            $clock=[Diagnostics.Stopwatch]::StartNew()
            $watch.Add_Tick({
                if([IO.File]::Exists($stopPath) -or $clock.Elapsed.TotalSeconds -gt 75){
                    [Windows.Forms.Application]::ExitThread()
                }
            })
            $watch.Start()
            try{& $source -Mode Agent -PackageHash $pin}
            finally{$watch.Stop();$watch.Dispose()}
            return
        }
        if($Role -ceq 'Leader'){
            if($session -eq 0 -or (Test-Path -LiteralPath $root)){throw 'Expected a fresh interactive session.'}
            $null=[IO.Directory]::CreateDirectory($root)
            $config=Join-Path $root 'Device.json'
            $settings=Join-Path $local 'CafeLauncher\DeviceSettings.json'
            if(Test-Path -LiteralPath $settings){throw 'Settings already present.'}
            [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}')
            # The short synthetic credential cannot pass Call-Home validation.
            # No backend, pairing request, credential or job is used.
            $secret=ConvertFrom-SecureString (ConvertTo-SecureString 'offline-test' -AsPlainText -Force)
            $record=@{origin='https://fixture.test.ts.net';launcher=(Join-Path $root 'cafe.bat');secret=$secret;allowed=@('detect-pc')}
            [IO.File]::WriteAllText($config,($record|ConvertTo-Json -Compress))
            $before=(Get-FileHash -LiteralPath $config).Hash
            $settingsBefore=(Get-FileHash -LiteralPath $settings).Hash
            $snapshot=Join-Path $root 'AgentStatus.json'
            $agentExe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
            $launch=@{FilePath=$agentExe;WindowStyle='Hidden';PassThru=$true;WorkingDirectory=$PSScriptRoot
                ArgumentList=('-NoProfile -NonInteractive -STA -File "'+$PSCommandPath+'" -ExpectedSid '+$ExpectedSid+' -Role Tray')}
            $first=Start-Process @launch
            try{
                $status=(Wait-FixtureFile $snapshot)|ConvertFrom-Json
                if($first.HasExited -or $status.pid -ne $first.Id -or $status.started -ne $first.StartTime.ToUniversalTime().Ticks -or
                   $status.packageBuild -cne $pin.Substring(0,12) -or $status.ready){throw 'Unexpected initial tray identity.'}
                $duplicate=Start-Process @launch
                if(!$duplicate.WaitForExit(12000) -or $duplicate.ExitCode -ne 0 -or $first.HasExited){throw 'Duplicate did not stand down.'}
                if(((Wait-FixtureFile $snapshot)|ConvertFrom-Json).pid -ne $first.Id){throw 'Primary agent was replaced.'}
                [IO.File]::WriteAllText((Join-Path $data 'leader'),[string]$session)
                $null=Wait-FixtureFile (Join-Path $data 'blocked')
                if($first.HasExited){throw 'Primary exited during contention.'}
            }finally{
                [IO.File]::WriteAllText((Join-Path $data 'exit-tray'),'yes')
            }
            if(!$first.WaitForExit(20000) -or $first.ExitCode -ne 0 -or (Test-Path -LiteralPath $snapshot)){throw 'Tray did not exit cleanly.'}
            if((Get-FileHash -LiteralPath $config).Hash -cne $before -or (Get-FileHash -LiteralPath $settings).Hash -cne $settingsBefore){
                throw 'Fixture pairing or permissions changed.'
            }
            [IO.File]::WriteAllText((Join-Path $data 'released'),'yes')
        }else{
            if($session -ne 0){throw 'Scheduled contender did not enter session zero.'}
            $lease=Enter-HomeWorkerLease
            if($lease){throw 'Concurrent worker acquired the lease.'}
            [IO.File]::WriteAllText((Join-Path $data 'blocked'),'yes')
            $null=Wait-FixtureFile (Join-Path $data 'released')
            $lease=Enter-HomeWorkerLease
            if(!$lease){throw 'Lease could not be transferred.'}
            [IO.File]::WriteAllText((Join-Path $data 'contender'),'transferred')
        }
    }catch{
        [IO.File]::WriteAllText((Join-Path $data ($Role+'.error')),($_.Exception.GetType().Name+' line '+$_.InvocationInfo.ScriptLineNumber))
        throw
    }finally{
        if($lease){$lease.Dispose()}
        $id.Dispose()
    }
    return
}
if($env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_HEAD_REF -cne 'dot/cafe-managed-stage-coordinated-pins' -or
   $env:GITHUB_WORKFLOW_REF -cnotmatch '\Afabjoncela/Cs-script/\.github/workflows/cafe-home-review-inputs\.yml@refs/pull/170/merge\z'){
    throw 'Only the approved disposable review VM may create a fixture.'
}
$nonce=[guid]::NewGuid().ToString('N')
$userName='CafeLock'+$nonce.Substring(0,10)
$taskName='CafeWorkerLock-'+$nonce
$stage=Join-Path ([Environment]::GetFolderPath('CommonDocuments')) $taskName
$data=Join-Path $stage 'data'
$exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$account=$null
$registered=$false
$batchAssigned=$false
# A batch logon is disabled for new standard accounts on this VM. Grant only
# this logon type, only to the new SID, and drop it before removing the account.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Security.Principal;
public static class CafeSessionFixture {
    [StructLayout(LayoutKind.Sequential)]
    struct Attributes {
        public uint Length;
        public IntPtr Root, Name;
        public uint Flags;
        public IntPtr Descriptor, Quality;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Right {
        public ushort Length, Capacity;
        public IntPtr Name;
    }
    [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr system, ref Attributes attrs, uint access, out IntPtr handle);
    [DllImport("advapi32.dll")] static extern uint LsaAddAccountRights(IntPtr handle, byte[] sid, ref Right right, uint count);
    [DllImport("advapi32.dll")] static extern uint LsaRemoveAccountRights(IntPtr handle, byte[] sid, byte all, ref Right right, uint count);
    [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr handle);
    [DllImport("advapi32.dll")] static extern int LsaNtStatusToWinError(uint status);
    static void Check(uint status) {
        if(status != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(status));
    }
    public static void BatchLogon(SecurityIdentifier id, bool grant) {
        const string name = "SeBatchLogonRight";
        byte[] sid = new byte[id.BinaryLength];
        id.GetBinaryForm(sid, 0);
        Attributes attrs = new Attributes { Length = (uint)Marshal.SizeOf(typeof(Attributes)) };
        IntPtr handle;
        Check(LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x800 | 0x10, out handle));
        try {
            Right right = new Right {Length=(ushort)(name.Length*2), Capacity=(ushort)(name.Length*2+2), Name=Marshal.StringToHGlobalUni(name)};
            try {
                Check(grant ? LsaAddAccountRights(handle, sid, ref right, 1)
                            : LsaRemoveAccountRights(handle, sid, 0, ref right, 1));
            } finally { Marshal.FreeHGlobal(right.Name); }
        } finally { LsaClose(handle); }
    }
}
'@
$password=ConvertTo-SecureString ('Case7!'+[guid]::NewGuid().ToString('N')) -AsPlainText -Force
try{
    # Record only result codes for this nonce task on the disposable VM.
    $channel=[Diagnostics.Eventing.Reader.EventLogConfiguration]::new('Microsoft-Windows-TaskScheduler/Operational')
    $wasEnabled=$channel.IsEnabled
    if(!$wasEnabled){$channel.IsEnabled=$true;$channel.SaveChanges()}
    $account=New-LocalUser -Name $userName -Password $password -Description 'Temporary session lock CI account'
    $sid=$account.SID.Value
    [CafeSessionFixture]::BatchLogon($account.SID,$true)
    $batchAssigned=$true
    $members=@(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})
    if($sid -cnotin $members){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $account}
    $user=$env:COMPUTERNAME+'\'+$userName
    $null=New-Item -ItemType Directory -Path $stage
    $null=New-Item -ItemType Directory -Path $data
    $scriptPath=Join-Path $stage 'Test-HomeWorkerSessions.ps1'
    Copy-Item -LiteralPath $PSCommandPath -Destination $scriptPath
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'HomeRemote.ps1') -Destination $stage
    $acl=Get-Acl -LiteralPath $stage
    $acl.SetAccessRuleProtection($true,$false)
    foreach($owner in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($owner),'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($account.SID,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $stage -AclObject $acl
    $access=Get-Acl -LiteralPath $data
    $access.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($account.SID,'Modify','ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $data -AclObject $access
    $base='-NoProfile -NonInteractive -File "'+$scriptPath+'" -ExpectedSid '+$sid+' -Role '
    # S4U registration for a different local user is refused on hosted Windows.
    # Only the random, short-lived fixture account runs this triggerless task.
    $credential=[pscredential]::new($user,$password)
    $action=New-ScheduledTaskAction -Execute $exe -Argument ($base+'Contender') -WorkingDirectory $stage
    $settings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::FromMinutes(2))
    $leader=Start-Process -FilePath $exe -ArgumentList ($base+'Leader') -WorkingDirectory $stage -Credential $credential -LoadUserProfile -WindowStyle Hidden -PassThru
    $session=Wait-FixtureFile (Join-Path $data 'leader')
    $null=Register-ScheduledTask -TaskName $taskName -Action $action -Settings $settings -User $user -Password $credential.GetNetworkCredential().Password -RunLevel Limited
    $registered=$true
    $service=New-Object -ComObject Schedule.Service
    $service.Connect()
    $native=$service.GetFolder('\').GetTask($taskName)
    if(!$native.Enabled -or !$native.Definition.Settings.AllowDemandStart){throw 'Disposable task is not eligible for demand start.'}
    $instance=$native.Run($null)
    Write-Host ('Requested task instance state '+$instance.State)
    $check=Get-ScheduledTask -TaskName $taskName
    Write-Host ('Scheduled session logon type: '+$check.Principal.LogonType)
    Start-Sleep -Seconds 5
    $detail=Get-ScheduledTaskInfo -TaskName $taskName
    Write-Host ('Contender task result: 0x{0:X8}' -f $detail.LastTaskResult)
    if($detail.LastTaskResult -eq 0x41303 -and !$instance){throw 'Scheduler did not issue a running instance.'}
    $result=Wait-FixtureFile (Join-Path $data 'contender')
    if($result -cne 'transferred' -or !$leader.WaitForExit(10000)){throw 'Incomplete transfer.'}
    Write-Host "PASS: same disposable owner, unmodified offline tray in session $session, duplicate stood down, session 0 entered only after process exit, fixture permissions intact."
}finally{
    if($registered){
        $events=@()
        try{$events=Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-TaskScheduler/Operational';StartTime=(Get-Date).AddMinutes(-3)} -ErrorAction SilentlyContinue}catch{}
        foreach($event in $events){
            if($event.ToXml().Contains($taskName)){
                $xml=[xml]$event.ToXml()
                $code=$xml.SelectSingleNode("//*[@Name='ResultCode' or @Name='ErrorCode']")
                if($code){Write-Host ('Scheduler event {0}, code {1}' -f $event.Id,$code.InnerText)}
                else{Write-Host ('Scheduler event '+$event.Id)}
            }
        }
        $detail=Get-ScheduledTaskInfo -TaskName $taskName
        Write-Host ('Final contender task result: 0x{0:X8}' -f $detail.LastTaskResult)
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
    }
    if($channel -and !$wasEnabled){$channel.IsEnabled=$false;$channel.SaveChanges()}
    if($channel){$channel.Dispose()}
    try{
        if($batchAssigned){[CafeSessionFixture]::BatchLogon($account.SID,$false)}
    }finally{
        if($account){Remove-LocalUser -SID $account.SID}
    }
    $password.Dispose()
    if(Test-Path -LiteralPath $data){
        Get-ChildItem -LiteralPath $data -Filter '*.error' -File|ForEach-Object {Write-Host ($_.Name+' '+(Get-Content -LiteralPath $_.FullName))}
    }
}
