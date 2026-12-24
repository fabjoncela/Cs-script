#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Companion,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedSha,[string]$ChildSid)
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
 $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
 $env:GITHUB_REF -cne 'refs/tags/cafe-github-core-enrollment-v2026.12.24.2'){throw 'Disposable hosted test only.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$admin=([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){throw 'Interactive runner required.'}
$path=(Resolve-Path -LiteralPath $Companion).ProviderPath
if([IO.Path]::GetFileName($path) -cne 'Setup-Managed-Cafe.cmd' -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $ExpectedSha){throw 'Wrong exact companion.'}
if(-not $ChildSid){
 if(-not $admin){throw 'A standard user fixture is required.'}
 if(@(Get-ScheduledTask|Where-Object {$_.TaskName -match 'CafeLauncher|CafeHome'}).Count){throw 'Nonempty runner.'}
 $folder=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('CafeCoreHostedCompanion-'+[guid]::NewGuid().ToString('N'))
 $null=[IO.Directory]::CreateDirectory($folder)
 $secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
 $child=$null;$proc=$null
 try{
  $child=New-LocalUser -Name ('CafeCoreTest'+[guid]::NewGuid().ToString('N').Substring(0,8)) -Password $secret -Description 'Disposable companion pilot'
  if($child.SID.Value -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Unexpected admin.'}
  if($child.SID.Value -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
  $dest=Join-Path $folder 'Setup-Managed-Cafe.cmd';Copy-Item -LiteralPath $path -Destination $dest
  $script=Join-Path $folder 'Test-CafeHostedCoreCompanion.ps1';Copy-Item -LiteralPath $PSCommandPath -Destination $script
  $acl=Get-Acl $folder;$acl.SetAccessRuleProtection($true,$false)
  foreach($s in @('S-1-5-18','S-1-5-32-544')){
   $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($s),'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
  }
  $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'))
  Set-Acl -LiteralPath $folder -AclObject $acl
  $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
  $arg='-NoLogo -NoProfile -STA -File "'+$script+'" -Companion "'+$dest+'" -ExpectedSha '+$ExpectedSha+' -ChildSid '+$child.SID.Value
  $info=[Diagnostics.ProcessStartInfo]::new($exe,$arg)
  $info.UserName=$child.Name;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true;$info.WorkingDirectory=$folder
  $info.UseShellExecute=$false;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
  $info.EnvironmentVariables.Clear()
  foreach($key in @('SystemRoot','WINDIR','PATH','ComSpec','PATHEXT','ProgramFiles','ProgramFiles(x86)','ProgramData','GITHUB_ACTIONS','RUNNER_ENVIRONMENT','GITHUB_EVENT_NAME','GITHUB_REPOSITORY','GITHUB_REF')){
   $value=[Environment]::GetEnvironmentVariable($key);if($value){$info.EnvironmentVariables[$key]=$value}
  }
  $proc=[Diagnostics.Process]::Start($info);$proc.BeginErrorReadLine()
  $safe=[Collections.Generic.List[string]]::new();$sw=[Diagnostics.Stopwatch]::StartNew();$line=$proc.StandardOutput.ReadLineAsync()
  while($sw.Elapsed.TotalSeconds -lt 500){
   if(-not $line.Wait(250)){if($proc.HasExited){break};continue}
   if($null -eq $line.Result){break}
   if($line.Result -cmatch '^(?:PHASE|PASS|FAIL): [A-Za-z0-9 .,:()_-]{1,130}$'){$safe.Add($line.Result);Write-Host $line.Result}
   $line=$proc.StandardOutput.ReadLineAsync()
  }
  if(-not $proc.WaitForExit(1000) -or $proc.ExitCode -ne 0 -or $safe -cnotcontains 'PASS: exact companion No and Yes opened verified Core and created owned shortcut.'){throw 'Companion pilot failed.'}
  if(@(Get-ScheduledTask|Where-Object {$_.TaskName -match 'CafeLauncher|CafeHome'}).Count){throw 'Unexpected Cafe task.'}
 }finally{
  if($proc){if(-not $proc.HasExited){$proc.Kill();$null=$proc.WaitForExit(3000)};$proc.Dispose()}
  if($child){Remove-LocalUser -SID $child.SID};$secret.Dispose()
 }
 return
}
if($admin -or $id.User.Value -cne $ChildSid){throw 'Unexpected child identity.'}
$local=[Environment]::GetFolderPath('LocalApplicationData');$desktop=[Environment]::GetFolderPath('DesktopDirectory')
if($local -notmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z' -or -not $desktop){throw 'Wrong test profile.'}
$env:USERPROFILE=[Environment]::GetFolderPath('UserProfile');$env:APPDATA=[Environment]::GetFolderPath('ApplicationData')
$env:LOCALAPPDATA=$local;$env:TEMP=Join-Path $local 'Temp';$env:TMP=$env:TEMP
$null=[IO.Directory]::CreateDirectory($env:TEMP);$null=[IO.Directory]::CreateDirectory($desktop)
$parent=Join-Path $local 'CafeLauncher'
if([IO.Directory]::Exists($parent) -or [IO.File]::Exists((Join-Path $desktop 'Cafe.lnk'))){throw 'Nonempty sandbox profile.'}
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
function Get-Dialog($launcher,[string]$title){
 foreach($row in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'"|Where-Object {$_.ParentProcessId -eq $launcher.Id -and $_.CommandLine -like '*CAFE_ENROLLMENT_SCRIPT*'})){
  if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid).Sid -cne $ChildSid){continue}
  $cond=[Windows.Automation.AndCondition]::new([Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$row.ProcessId),[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$title))
  $win=[Windows.Automation.AutomationElement]::RootElement.FindFirst([Windows.Automation.TreeScope]::Children,$cond)
  if($win){return $win}
 }
}
function Run-Companion([bool]$Accept){
 $worker=$null
 try{
  $info=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'cmd.exe'),('/d /c ""'+$path+'""'))
  $info.UseShellExecute=$false;$info.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
  $worker=[Diagnostics.Process]::Start($info)
  $sw=[Diagnostics.Stopwatch]::StartNew();$win=$null
  while($sw.Elapsed.TotalSeconds -lt 30){
   $win=Get-Dialog $worker 'Switch to Managed Cafe'
   if($win){break};if($worker.HasExited){throw 'No consent dialog.'};Start-Sleep -Milliseconds 200
  }
  if(-not $win){throw 'Consent dialog missing.'}
  $label=if($Accept){'Yes'}else{'No'};$number=if($Accept){'6'}else{'7'}
  $cond=[Windows.Automation.AndCondition]::new([Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$label),[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::AutomationIdProperty,$number))
  $btn=$win.FindFirst([Windows.Automation.TreeScope]::Descendants,$cond)
  if(-not $btn -or -not $btn.Current.IsEnabled){throw 'Exact enabled button missing.'}
  $btn.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
  if(-not $Accept){if(-not $worker.WaitForExit(10000)){throw 'Decline did not exit.'};return}
  $sw.Restart();$expected=Join-Path $parent 'GitHubRuntimeIntake\Core\cafe-core-runtime-2026.12.24.2\cafe.bat'
  while($sw.Elapsed.TotalSeconds -lt 400){
   if($worker.HasExited -or (Get-Dialog $worker 'Managed Cafe setup')){throw 'Setup stopped before managed UI.'}
   foreach($row in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)){
    if($row.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){continue}
    try{$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}catch{continue}
    if(-not $body.Contains($expected) -or -not $body.Contains('$env:CAFE_MANAGED_LAUNCH=')){continue}
    if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid).Sid -cne $ChildSid){continue}
    $gui=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
    if($gui -and $gui.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center' -and $gui.CloseMainWindow()){
     if(-not $worker.WaitForExit(20000)){throw 'Companion did not finish after verified Cafe closed.'};return
    }
   }
   Start-Sleep -Milliseconds 350
  }
  throw 'No verified managed window.'
 }finally{if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}}
}
$phase='decline'
try{
 Run-Companion $false
 if([IO.Directory]::Exists($parent) -or [IO.File]::Exists((Join-Path $desktop 'Cafe.lnk'))){throw 'Decline changed state.'}
 Write-Host 'PHASE: actual companion No made no changes'
 $phase='approved install';Run-Companion $true
 $root=Join-Path $parent 'Managed';$entry=Join-Path $root 'entry\cafe.bat'
 if(-not [IO.File]::Exists((Join-Path $root 'github-core-portable-redirect.v1')) -or -not [IO.File]::Exists($entry) -or [IO.Directory]::Exists((Join-Path $parent 'HomeRemote'))){throw 'Wrong enrolled state.'}
 $shell=New-Object -ComObject WScript.Shell;$link=$shell.CreateShortcut((Join-Path $desktop 'Cafe.lnk'))
 try{if($link.TargetPath -ine $entry -or $link.Arguments){throw 'Wrong shortcut.'}}finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($link);[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
 Write-Host 'PASS: exact companion No and Yes opened verified Core and created owned shortcut.'
}catch{Write-Host ('FAIL: '+$phase);exit 1}

