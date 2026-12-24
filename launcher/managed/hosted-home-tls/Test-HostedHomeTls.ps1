#Requires -Version 5.1
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-home-hosted-tls-prequal.yml@refs/heads/main' -or
   $env:CAFE_HOSTED_TEST_INSTALL_APPROVED -cne 'true'){
    throw 'This test is restricted to an explicitly dispatched disposable GitHub-hosted Windows job.'
}
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or
       -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'Hosted supervisor lacks an interactive standard-user test host.'
    }
}finally{$self.Dispose();$id.Dispose()}
$folder=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)) ('CafeHomeHostedTls-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $folder){throw 'Unexpected existing fixture folder.'}
$null=[IO.Directory]::CreateDirectory($folder)
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
foreach($leaf in @('NoJobTlsFixture.cs','Invoke-HostedHomeTlsChild.ps1')){[IO.File]::Copy((Join-Path $PSScriptRoot $leaf),(Join-Path $folder $leaf),$false)}
$from=Join-Path $repo 'home-remote\HomeRemote.ps1';$dest=Join-Path $folder 'HomeRemote.ps1'
[IO.File]::Copy($from,$dest,$false)
if((Get-FileHash -LiteralPath $from).Hash -cne (Get-FileHash -LiteralPath $dest).Hash){throw 'Reviewed source copy mismatch.'}
$script=Join-Path $folder 'Invoke-HostedHomeTlsChild.ps1'
$protected=@('CafeLauncherHomeRemote','CafeLauncherHomeManagedUpdate','CafeLauncherManagedHomeStarter')
if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected Home task in disposable VM.'}
$fixtureHost='cafe-hosted-fixture-'+[guid]::NewGuid().ToString('N')+'.invalid.ts.net'
$hosts=Join-Path ([Environment]::SystemDirectory) 'drivers\etc\hosts'
$original=[IO.File]::ReadAllBytes($hosts)
if($original.Length -gt 64KB -or [Text.Encoding]::ASCII.GetString($original).Contains($fixtureHost)){throw 'Unexpected disposable hosts state.'}
$addition=[Text.Encoding]::ASCII.GetBytes(([char]13+[string][char]10)+'127.0.0.1 '+$fixtureHost+([char]13+[string][char]10))
$updated=[byte[]]($original+$addition)
$hostsChanged=$false
$firewall=$null;$firewallRequested=$false;$firewallName="CafeHostedTlsFence-"+[guid]::NewGuid().ToString('N')
$name='CafeHTls'+[guid]::NewGuid().ToString('N').Substring(0,8)
$secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null;$worker=$null
try{
    # This file exists only on the disposable hosted VM. Restore its exact original bytes.
    [IO.File]::WriteAllBytes($hosts,$updated);$hostsChanged=$true
    # Only allow the disposable PowerShell child to contact 127.0.0.1;
    # outside addresses are blocked even if fixture DNS changes mid-test.
    $psPath=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    if(Get-NetFirewallRule -Name $firewallName -ErrorAction SilentlyContinue){throw 'Unexpected firewall identity collision.'}
    $firewallRequested=$true
    $firewall=New-NetFirewallRule -Name $firewallName -DisplayName $firewallName -Direction Outbound -Action Block -Program $psPath -RemoteAddress @('0.0.0.0-126.255.255.255','127.0.0.2-255.255.255.255','::/0') -Profile Any -Enabled True
    if(-not $firewall -or $firewall.Name -cne $firewallName -or [string]$firewall.Enabled -cne 'True'){throw 'Disposable egress fence unavailable.'}
    Write-Host 'PHASE: disposable local account creation'
    $child=New-LocalUser -Name $name -Password $secret -Description 'Disposable hosted Cafe TLS test'
    Write-Host 'PHASE: disposable standard-user group check'
    $sid=$child.SID.Value
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Unexpected administrator test user.'}
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
    Write-Host 'PHASE: seal exact fixture inputs'
    $acl=Get-Acl -LiteralPath $folder
    $acl.SetAccessRuleProtection($true,$false)
    foreach($adminSid in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(([Security.Principal.SecurityIdentifier]::new($adminSid)),
            [Security.AccessControl.FileSystemRights]::FullControl,'ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,[Security.AccessControl.FileSystemRights]::ReadAndExecute,'ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -STA -File "'+$script+'" -ExpectedSid '+$sid+' -FixtureHost '+$fixtureHost
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$name;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true
    $info.WorkingDirectory=$folder;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    Write-Host 'PHASE: start disposable standard-user profile'
    $worker=[Diagnostics.Process]::Start($info)
    if(-not $worker){throw 'Disposable child did not start.'}
    $worker.BeginErrorReadLine()
    $safe=[Collections.Generic.List[string]]::new();$clock=[Diagnostics.Stopwatch]::StartNew();$line=$worker.StandardOutput.ReadLineAsync()
    while($clock.Elapsed.TotalSeconds -lt 90){
        if(-not $line.Wait(250)){if($worker.HasExited){break};continue}
        if($null -eq $line.Result){break}
        if($line.Result -cmatch '^(?:PHASE|PASS|FAIL): [A-Za-z0-9 .,:()_-]{1,140}$'){
            if($safe.Count -ge 15){throw 'Unexpected excess fixture output.'}
            $safe.Add($line.Result);Write-Host $line.Result
        }
        $line=$worker.StandardOutput.ReadLineAsync()
    }
    if(-not $worker.HasExited -and -not $worker.WaitForExit(1000)){throw 'Hosted standard-user acceptance timed out.'}
    if($worker.ExitCode -ne 0 -or $safe -cnotcontains 'PASS: actual TLS hostname validation and synthetic DPAPI authenticated no-job poll. Wrong token refused.'){throw 'TLS route not qualified.'}
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected Home task after prequalification.'}
}finally{
    try{
        if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}
        if($child){Remove-LocalUser -SID $child.SID}
    }finally{
        $secret.Dispose()
        try{
            if($firewallRequested -and (Get-NetFirewallRule -Name $firewallName -ErrorAction SilentlyContinue)){Remove-NetFirewallRule -Name $firewallName -ErrorAction Stop}
        }finally{
            if($hostsChanged){
                $current=[IO.File]::ReadAllBytes($hosts)
                if([Convert]::ToBase64String($current) -cne [Convert]::ToBase64String($updated)){throw 'Disposable hosts changed unexpectedly; do not overwrite unknown state.'}
                [IO.File]::WriteAllBytes($hosts,$original)
                if([Convert]::ToBase64String([IO.File]::ReadAllBytes($hosts)) -cne [Convert]::ToBase64String($original)){throw 'Disposable hosts restoration unconfirmed.'}
            }
        }
    }
    # The hosted VM owns this sealed disposable profile and scratch.
}