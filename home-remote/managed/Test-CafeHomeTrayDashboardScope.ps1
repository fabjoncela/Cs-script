#Requires -Version 5.1
# Actual WinPS 5.1 form-construction parity; no visible dashboard, network
# actions, real profiles, Windows pairing, or actual Home worker.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$bat=Join-Path $repo 'cafe.bat'
$agent=Join-Path $repo 'home-remote/HomeRemote.ps1'
$raw=[IO.File]::ReadAllText($agent)
if($raw -notmatch '(?m)^    \. \$payload \| Out-Null\r?$' -or $raw -notmatch '__CafeTrayHeldDesktop' -or $raw -notmatch '__CafeTrayHeldLauncher'){throw 'Actual tray invocation or reserved held lease boundary differs.'}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeTrayDashboardScope-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$scriptTemplate=@'
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$p=Join-Path $scratch 'cafe.bat'
[IO.File]::Copy($source,$p,$false)
$env:LOCALAPPDATA=Join-Path $scratch 'Local'
$env:TEMP=Join-Path $scratch 'Temp'
$env:TMP=$env:TEMP
[void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA)
[void][IO.Directory]::CreateDirectory($env:TEMP)
foreach($name in @(Get-ChildItem Env:|Where-Object Name -like 'CAFE_*'|ForEach-Object Name)){[Environment]::SetEnvironmentVariable($name,$null,'Process')}
$env:CAFE_LAUNCHER_TEST_MODE='1'
$env:CAFE_MANAGED_LAUNCH='1'
$env:CAFE_SCRIPT=$p
$raw=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($p))
$marker='# POWERSHELL_GUI'+"`r`n"
$i=$raw.IndexOf($marker)
if($i -lt 0){throw 'Fixture marker missing.'}
$code=$raw.Substring($i+$marker.Length)
$stop="Write-Log ('CafeLauncher dashboard ready. Log file: '+`$script:LogPath)"
if(([regex]::Matches($code,[regex]::Escape($stop))).Count -ne 1){throw 'Fixture stop marker differs.'}
# Truncate before dashboard ready, before any ShowDialog or startup timers.
$code=$code.Substring(0,$code.IndexOf($stop))+"[Console]::WriteLine('DASHBOARD-CONSTRUCTED'); `$form.Dispose(); return"
try{
 $payload=[scriptblock]::Create($code)
 if($mode -ceq 'Nested'){& $payload|Out-Null}
 elseif($mode -ceq 'Tray'){. $payload|Out-Null}
 elseif($mode -ceq 'Desktop'){Invoke-Expression $code|Out-Null}
 else{throw 'Unknown fixture mode.'}
}catch{
 $inner=$_.Exception
 while($inner.InnerException){$inner=$inner.InnerException}
 if($_.FullyQualifiedErrorId -ceq 'CommandNotFoundException' -and $inner.Message -match 'Update-CafeDashboardRoundedRegion'){
  [Console]::WriteLine('NESTED-CALL-CLOSURE-UNAVAILABLE');exit 4
 }
 [Console]::WriteLine('UNEXPECTED-FIXTURE-FAILURE');exit 5
}
'@
try{
 foreach($mode in 'Nested','Tray','Desktop'){
  $scratch=Join-Path $root $mode
  [void][IO.Directory]::CreateDirectory($scratch)
  $prefix='$scratch='''+$scratch.Replace("'","''")+''';$source='''+$bat.Replace("'","''")+''';$mode='''+$mode+''';'
  $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($prefix+$scriptTemplate))
  $old=$ErrorActionPreference;$ErrorActionPreference='Continue'
  try{$result=@(& (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell/v1.0/powershell.exe') -NoProfile -STA -NonInteractive -EncodedCommand $encoded 2>&1);$exit=$LASTEXITCODE}finally{$ErrorActionPreference=$old}
  if($mode -ceq 'Nested'){
   if($exit -ne 4 -or 'NESTED-CALL-CLOSURE-UNAVAILABLE' -cnotin $result){throw 'Historical nested invocation no longer reproduces the closure error.'}
  }elseif($exit -ne 0 -or 'DASHBOARD-CONSTRUCTED' -cnotin $result){throw ('Actual disposable dashboard construction failed: '+$mode)}
 }
 'PASS: actual historical nested scope fails rounded-region callback; normal desktop and corrected tray scope construct actual hidden dashboard.'
}finally{
 # Only our freshly named isolated fixture tree, never a real installation.
 if([IO.Directory]::Exists($root) -and [IO.Path]::GetFileName($root) -cmatch '\ACafeTrayDashboardScope-[a-f0-9]{32}\z' -and [IO.Path]::GetDirectoryName($root) -ieq ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\'))){
  [IO.Directory]::Delete($root,$true)
 }
}
exit 0
