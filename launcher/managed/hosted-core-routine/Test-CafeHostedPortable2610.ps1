#Requires -Version 5.1
[CmdletBinding()]
param([ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$version='2026.12.26.10'
$hash='bbb3124d24618a62e2a39a9e8c1c3aa133df0081c99348495312f7e0b8d98f37'
$length=980595
$base='https://fabjon-hp.tail681ec9.ts.net:10000'
$receipt='PASS: exact published portable 2026.12.26.10 window and version observed; no Managed or Home enrollment.'
function Assert-Bat([string]$Path){
    $file=Get-Item -LiteralPath $Path
    if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -ne $length -or (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash){throw 'Exact portable bytes differ.'}
}
function Assert-NoEnrollment {
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    foreach($leaf in @('Managed','HomeRemote')){if(Test-Path -LiteralPath (Join-Path $local ('CafeLauncher\'+$leaf))){throw 'Managed or Home state present.'}}
    if(Test-Path -LiteralPath (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)) 'Cafe.lnk')){throw 'Managed shortcut present.'}
    if(Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'CafeLauncherHomeRemote' -ErrorAction SilentlyContinue){throw 'Home startup present.'}
}
if($ExpectedSid){
    # Only the fresh non-admin test account can run this child. Never use the
    # actual paired owner or a test-mode launcher which skips portable entry.
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if($id.User.Value -cne $ExpectedSid -or $env:USERNAME -cnotmatch '\ACafePortTest[a-f0-9]{8}\z' -or ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not the disposable standard user.'}}finally{$id.Dispose()}
    foreach($key in @('CAFE_LAUNCHER_TEST_MODE','CAFE_MANAGED_LAUNCH','CAFE_SHARED_VERIFIED_PAYLOAD','CAFE_HOME_MANAGED_VERSION','CAFE_WEB_ACTION')){if([Environment]::GetEnvironmentVariable($key)){throw 'Unexpected launcher mode environment.'}}
    Assert-NoEnrollment
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $scratch=Join-Path $local ('CafePortableReview-'+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($scratch)
    $bat=Join-Path $scratch 'cafe.bat'; Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'cafe.bat') -Destination $bat
    Assert-Bat $bat
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    $info=[Diagnostics.ProcessStartInfo]::new((Join-Path $env:SystemRoot 'System32\cmd.exe'),('/d /s /c ""'+$bat+'""'))
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.WorkingDirectory=$scratch
    $cmd=[Diagnostics.Process]::Start($info)
    try{
        if(-not $cmd){throw 'Portable CMD did not start.'}
        $clock=[Diagnostics.Stopwatch]::StartNew();$seen=$false
        while($clock.Elapsed.TotalSeconds -lt 95 -and -not $cmd.HasExited){
            $rows=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object {$_.ParentProcessId -eq $cmd.Id})
            foreach($row in $rows){
                if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $ExpectedSid){continue}
                $gui=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                if(-not $gui){continue}
                try{
                    if($gui.MainWindowTitle -cne 'CafeLauncher | CS2 Setup Center' -or -not $gui.MainWindowHandle){continue}
                    $window=[Windows.Automation.AutomationElement]::FromHandle($gui.MainWindowHandle)
                    if($window.Current.ProcessId -ne $gui.Id -or $window.Current.IsOffscreen){continue}
                    $cond=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,('v'+$version))
                    $label=$window.FindFirst([Windows.Automation.TreeScope]::Descendants,$cond)
                    if(-not $label -or $label.Current.IsOffscreen -or $label.Current.ProcessId -ne $gui.Id){continue}
                    Assert-NoEnrollment
                    if(-not $gui.CloseMainWindow()){throw 'Exact dashboard did not close normally.'}
                    if(-not $gui.WaitForExit(10000)){throw 'Exact dashboard did not exit.'}
                    $seen=$true;break
                }finally{$gui.Dispose()}
            }
            if($seen){break};Start-Sleep -Milliseconds 250
        }
        if(-not $seen -or -not $cmd.WaitForExit(10000) -or $cmd.ExitCode -ne 0){throw 'Actual standalone window/version/normal exit not witnessed.'}
        Assert-Bat $bat; Assert-NoEnrollment
        Write-Output $receipt
    }finally{if($cmd){$cmd.Dispose()}}
    return
}
# Supervisor uses the exact standard-user pattern from the accepted hosted Core
# fixture. Refuse manual/local runs and any PR execution of the real test.
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1'){throw 'Exact hosted owner dispatch required.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$p=[Diagnostics.Process]::GetCurrentProcess()
try{if(-not [Environment]::UserInteractive -or $p.SessionId -eq 0 -or -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Hosted interactive supervisor unavailable.'}}finally{$p.Dispose();$id.Dispose()}
if(@(Get-ScheduledTask | Where-Object {$_.TaskName -match '^CafeLauncherHome'}).Count){throw 'Existing Home scheduled task.'}
$folder=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)) ('CafePortableHosted-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $folder){throw 'Fixture folder exists.'};$null=[IO.Directory]::CreateDirectory($folder)
$manifest=Join-Path $folder 'manifest.json';$bat=Join-Path $folder 'cafe.bat'
function Download-Exact([string]$Url,[string]$Output,[int]$Cap){
    & curl.exe --disable --silent --show-error --fail --max-redirs 0 --proto '=https' --max-time 45 --max-filesize $Cap --output $Output $Url
    if($LASTEXITCODE){throw 'Exact public download failed.'}
}
Download-Exact "$base/v1/releases/$version/manifest" $manifest 16384
$m=Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
if($m.version -cne $version -or $m.artifacts.launcher.sha256 -cne $hash -or $m.artifacts.launcher.size -ne $length -or $m.artifacts.launcher.url -cne "/v1/releases/$version/launcher"){throw 'Pinned manifest identity differs.'}
Download-Exact "$base/v1/releases/$version/launcher" $bat $length;Assert-Bat $bat
$script=Join-Path $folder 'Test-CafeHostedPortable2610.ps1';Copy-Item -LiteralPath $PSCommandPath -Destination $script
$name='CafePortTest'+[guid]::NewGuid().ToString('N').Substring(0,8)
$secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null;$worker=$null
try{
    $child=New-LocalUser -Name $name -Password $secret -Description 'Disposable GitHub-hosted portable launcher review'
    $sid=$child.SID.Value
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Test account unexpectedly administrative.'}
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
    $acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetAccessRuleProtection($true,$false)
    foreach($principal in @('S-1-5-18','S-1-5-32-544')){$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($principal),[Security.AccessControl.FileSystemRights]::FullControl,'ContainerInherit,ObjectInherit','None','Allow'))}
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,[Security.AccessControl.FileSystemRights]::ReadAndExecute,'ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    $ps=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $info=[Diagnostics.ProcessStartInfo]::new($ps,('-NoLogo -NoProfile -NonInteractive -File "'+$script+'" -ExpectedSid '+$sid))
    $info.UserName=$name;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true;$info.WorkingDirectory=$folder;$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $worker=[Diagnostics.Process]::Start($info)
    $worker.BeginErrorReadLine();$output=$worker.StandardOutput.ReadToEndAsync()
    if(-not $worker.WaitForExit(130000) -or -not $output.Wait(3000) -or $worker.ExitCode -ne 0 -or @($output.Result -split '\r?\n' | Where-Object {$_ -ceq $receipt}).Count -ne 1){throw 'Disposable standard-user portable acceptance failed.'}
    Assert-Bat $bat
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -match '^CafeLauncherHome'}).Count){throw 'Unexpected Home scheduled task.'}
    Write-Host $receipt
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}
    if($child){Remove-LocalUser -SID $child.SID}
    $secret.Dispose()
    # The disposable hosted VM owns the test profile and its scratch files.
}
