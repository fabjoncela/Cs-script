param(
    [ValidateSet('Configure','Agent','Disable')][string]$Mode = 'Configure',
    [string]$LauncherPath,
    [ValidatePattern('^[a-f0-9]{64}$')][string]$PackageHash
)
$ErrorActionPreference='Stop'
if(-not $PackageHash){throw 'Start the verified add-on from CafeLauncher.'}
$root=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
$configPath=Join-Path $root 'Device.json'
$agentStatusPath=Join-Path $root 'AgentStatus.json'
$settingsPath=Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json'
$runKey='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName='CafeLauncherHomeRemote'
$actionsHome=@('open-steam','open-nvidia','open-cafe','detect-pc')
$revokePending=Join-Path $root 'UnpairPending'
$psExe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12

function Test-HomeMode {
    try { return ((Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json).Environment -ceq 'HomePC') }
    catch { return $false }
}

function Test-Origin([string]$Value) {
    if($Value -cnotmatch '^https://[a-z0-9][a-z0-9.-]*\.ts\.net(?::[1-9][0-9]{0,4})?$'){return $false}
    $asUri=$null
    return ([uri]::TryCreate($Value,[UriKind]::Absolute,[ref]$asUri) -and $asUri.Port -le 65535)
}

function Call-Home([string]$Origin,[string]$Token,[string]$Route,$Body) {
    if(-not (Test-Origin $Origin) -or $Token -cnotmatch '^[A-Za-z0-9_-]{43}$'){throw 'Invalid Home Remote configuration.'}
    Invoke-RestMethod -Method Post -Uri ($Origin+$Route) -Headers @{Authorization=('Bearer '+$Token)} -ContentType 'application/json' -Body (ConvertTo-Json -InputObject $Body -Compress) -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 6
}

function Read-HomeConfig {
    $cfg=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if(-not (Test-Origin $cfg.origin) -or -not (Test-HomeRemoteLauncherName ([string]$cfg.launcher))){
        throw 'Invalid Home Remote configuration.'
    }
    $credential=New-Object Management.Automation.PSCredential('CafeHome', (ConvertTo-SecureString -String $cfg.secret))
    $allowed=@($cfg.allowed | Where-Object { $_ -cin $actionsHome } | Select-Object -Unique)
    return @{Origin=[string]$cfg.origin;Launcher=[string]$cfg.launcher;Token=$credential.GetNetworkCredential().Password;Allowed=$allowed}
}

function Disable-HomeRemote {
    Remove-ItemProperty -LiteralPath $runKey -Name $runName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $runName -Confirm:$false -ErrorAction SilentlyContinue
    if(-not (Test-Path -LiteralPath $configPath -PathType Leaf)){return (-not (Test-Path -LiteralPath $revokePending))}
    $cfg=$null
    try{$cfg=Read-HomeConfig}catch{}
    Remove-Item -LiteralPath $configPath -Force -ErrorAction SilentlyContinue
    $ok=$false
    if($cfg){
        try{
            $null=Call-Home $cfg.Origin $cfg.Token '/device/revoke' @{}
            $ok=$true
        }catch{
            $ok=[bool]($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401)
        }
    }
    if($ok){Remove-Item -LiteralPath $revokePending -ErrorAction SilentlyContinue}
    else{[IO.File]::WriteAllText($revokePending,'Unpair the PC on the dashboard.')}
    return $ok
}

function Write-HomeRemoteLog([string]$Action,[string]$Result,[long]$ElapsedMs=0) {
    # These are fixed local labels and outcome codes, not request values or errors.
    $label=switch -CaseSensitive ($Action) {
        'open-steam' {'Open Steam'}
        'open-nvidia' {'Open NVIDIA Control Panel'}
        'open-cafe' {'Open Cafe'}
        'detect-pc' {'Detect PC'}
        default {return}
    }
    $outcome=switch -CaseSensitive ($Result) {
        'launch_requested' {'launch requested'}
        'not_found' {'app not found'}
        'detected_steam' {'Steam detected'}
        'detected_no_steam' {'Steam not detected'}
        'not_ready' {'PC or action not ready'}
        'blocked_cs2' {'blocked while CS2 is running'}
        'failed' {'failed'}
        default {return}
    }
    $line='{0} [remote] {1}: {2} ({3} ms){4}' -f (Get-Date -Format 'HH:mm:ss'),$label,$outcome,$ElapsedMs,[Environment]::NewLine
    $path=Join-Path ([IO.Path]::GetTempPath()) 'CafeLauncher.log'
    for($attempt=0;$attempt -lt 3;$attempt++){
        try{[IO.File]::AppendAllText($path,$line,[Text.UTF8Encoding]::new($false));return}
        catch [IO.IOException] {if($attempt -lt 2){Start-Sleep -Milliseconds 25}}
        catch {return}
    }
}


function Test-HomeRemoteLauncherName([string]$Path) {
    # A locally chosen drive-qualified .bat may keep its original download name.
    # Never accept shares, alternate streams, or shell metacharacters.
    return $Path -match '^[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\.bat$'
}

function Test-HomeRemoteLauncherPath([string]$Path) {
    if(-not (Test-HomeRemoteLauncherName $Path)){return $false}
    try{
        $file=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 4MB){return $false}
        $header=@(Get-Content -LiteralPath $file.FullName -TotalCount 32 -ErrorAction Stop)
        return ($header -ccontains '@echo off' -and $header -ccontains '# POWERSHELL_GUI' -and
                $header -ccontains '# CAFE_HOME_REMOTE_V1' -and
                [bool]($header -cmatch '^# CAFE_RELEASE=\d{4}\.\d+\.\d+\.\d+$'))
    }catch{return $false}
}

function Get-HomeRemoteConfiguredLauncher {
    try {
        $launcher=[string](Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).launcher
        if(Test-HomeRemoteLauncherPath $launcher){return $launcher}
    }catch{}
}

function Test-HomeAgentCS2Session {
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$session=$self.SessionId}finally{$self.Dispose()}
    foreach($process in @(Get-Process -Name cs2 -ErrorAction SilentlyContinue)){
        try{if(-not $process.HasExited -and $process.SessionId -eq $session){return $true}}catch{}
    }
    return $false
}

function Start-HomeAction([string]$Action,[string]$Launcher) {
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){return 'not_ready'}
    if($Action -cnotin @('open-cafe','open-steam','open-nvidia','detect-pc')){return 'failed'}
    if(-not (Test-HomeRemoteLauncherPath $Launcher)){return 'not_ready'}
    # Also protect paired PCs whose saved launcher still points at a pre-guard build.
    if($Action -cin @('open-steam','open-nvidia') -and (Test-HomeAgentCS2Session)){return 'blocked_cs2'}
    if($Action -ceq 'open-cafe'){
        try{Start-Process -FilePath $Launcher;return 'launch_requested'}catch{return 'failed'}
    }
    # The launcher path is chosen locally at pairing, not supplied in a request.
    # Execute its existing PowerShell entry point in a non-elevated worker.
    $loader=@'
$ErrorActionPreference='Stop'
try{
    $source=[IO.File]::ReadAllLines($env:CAFE_SCRIPT)
    $offset=[Array]::IndexOf($source,'# POWERSHELL_GUI')
    if($offset -lt 0 -or ($source -cnotcontains '# CAFE_HOME_REMOTE_V1')){exit 24}
    $code=$source[($offset+1)..($source.Length-1)] -join [Environment]::NewLine
    & ([ScriptBlock]::Create($code))
    exit 24
}catch{exit 24}
'@
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($loader))
    $start=New-Object Diagnostics.ProcessStartInfo
    $start.FileName=$psExe
    $start.Arguments='-NoProfile -STA -EncodedCommand '+$encoded
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    foreach($key in @($start.EnvironmentVariables.Keys)){
        if($key -like 'CAFE_WEB_*' -or $key -eq 'CAFE_RESTART_SIGNAL'){$start.EnvironmentVariables.Remove($key)}
    }
    $start.EnvironmentVariables['CAFE_SCRIPT']=$Launcher
    $start.EnvironmentVariables['CAFE_HOME_ACTION']=$Action
    $process=$null
    try{
        $process=[Diagnostics.Process]::Start($start)
        if(-not $process.WaitForExit(30000)){try{$process.Kill()}catch{};return 'failed'}
        switch($process.ExitCode){
            20 {'launch_requested'}
            21 {'not_found'}
            22 {'detected_steam'}
            23 {'detected_no_steam'}
            25 {'not_ready'}
            26 {'blocked_cs2'}
            default {'failed'}
        }
    }catch{return 'failed'}finally{if($process){$process.Dispose()}}
}

function Get-HomeAgentArguments([string]$Digest,[switch]$Legacy) {
    # Fixed command. No authorization token, URL, or device details in the task or arguments.
    $startupCode=@'
$ErrorActionPreference='Stop'
$path=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote\HomeRemote.ps1'
if(-not (Test-Path -LiteralPath $path -PathType Leaf)){exit 1}
$bytes=[IO.File]::ReadAllBytes($path)
$sha=[Security.Cryptography.SHA256]::Create()
try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
if($actual -cne 'PACKAGE_DIGEST'){exit 1}
& ([ScriptBlock]::Create([Text.Encoding]::UTF8.GetString($bytes))) -Mode Agent -PackageHash 'PACKAGE_DIGEST'
'@
    $startupCode=$startupCode.Replace('PACKAGE_DIGEST',$Digest)
    $prefix=if($Legacy){'-NoProfile -WindowStyle Hidden -EncodedCommand '}else{'-NoProfile -STA -WindowStyle Hidden -EncodedCommand '}
    return $prefix+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($startupCode))
}

function ConvertTo-HomeWakeSummary($Payload,[long]$NowUnix) {
    # Store only the two version-tolerant, non-identifying fields.
    if($null -eq $Payload -or $Payload.status -isnot [string] -or
       $Payload.status -cnotin @('checking','reachable','unconfirmed','not_configured')){return}
    if($Payload.at -isnot [int] -and $Payload.at -isnot [long]){return}
    $at=[long]$Payload.at
    if($at -lt 946684800 -or $at -gt ($NowUnix+300)){return}
    return [pscustomobject]@{at=$at;status=[string]$Payload.status}
}

function Format-HomeWakeSummary($Payload,[long]$NowUnix) {
    $summary=ConvertTo-HomeWakeSummary $Payload $NowUnix
    if(-not $summary){return 'Last power-on check: not reported by the agent yet.'}
    $when=[DateTimeOffset]::FromUnixTimeSeconds($summary.at).ToLocalTime().ToString('g')
    $detail=switch -CaseSensitive ($summary.status) {
        'reachable' {'Tailscale reachability confirmed (not Windows sign-in)'}
        'unconfirmed' {'PC reachability was not confirmed'}
        'checking' {'Tailscale reachability check in progress'}
        'not_configured' {'Tailscale reachability check not configured'}
    }
    return ('Last power-on check: {0} - {1}.' -f $when,$detail)
}

function Get-HomeAgentSummary($Record,[bool]$ProcessMatches,[long]$Now) {
    if(-not $ProcessMatches){return 'Agent not running'}
    $age=$Now-[long]$Record.updated
    if($age -lt 0 -or $age -gt [TimeSpan]::FromSeconds(8).Ticks){return 'Agent running; local status is stale'}
    $pollAge=$Now-[long]$Record.lastPoll
    $recent=([long]$Record.lastPoll -gt 0 -and $pollAge -ge 0 -and $pollAge -le [TimeSpan]::FromSeconds(12).Ticks)
    if($Record.connection -ceq 'rejected'){return 'Agent running; dashboard rejected pairing'}
    if($Record.connection -ceq 'unreachable'){
        if($Record.paused -eq $true){return 'Agent paused; dashboard unreachable'}
        return 'Agent running; dashboard unreachable'
    }
    if(-not $recent){
        if($Record.paused -eq $true){return 'Agent paused; no recent dashboard check-in'}
        return 'Agent running; no recent dashboard check-in'
    }
    if($Record.paused -eq $true){return 'Agent paused; dashboard connected'}
    if($Record.ready -eq $true){return 'Agent running; dashboard connected'}
    return 'Agent running; dashboard connected, PC not ready'
}

function Read-HomeAgentSnapshot {
    try{
        if((Get-Item -LiteralPath $agentStatusPath -ErrorAction Stop).Length -gt 4096){return}
        $snapshot=Get-Content -LiteralPath $agentStatusPath -Raw | ConvertFrom-Json
        if(($snapshot.version -ne 1) -or ($snapshot.pid -le 0)){return}
        $p=[Diagnostics.Process]::GetProcessById([int]$snapshot.pid)
        try{
            if($p.HasExited -or $p.ProcessName -ine 'powershell' -or
               $p.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId -or
               $p.StartTime.ToUniversalTime().Ticks -ne [long]$snapshot.started){return}
            return $snapshot
        }finally{$p.Dispose()}
    }catch{}
}

function Write-HomeAgentSnapshot($Record) {
    $tmp=$agentStatusPath+'.'+[guid]::NewGuid().ToString('N')
    try{
        [IO.File]::WriteAllText($tmp,(ConvertTo-Json -InputObject $Record -Compress),[Text.UTF8Encoding]::new($false))
        if([IO.File]::Exists($agentStatusPath)){[IO.File]::Replace($tmp,$agentStatusPath,[NullString]::Value)}
        else{[IO.File]::Move($tmp,$agentStatusPath)}
    }catch{}
    finally{Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}
}

function Get-HomeAgentTaskDigest([string]$Arguments) {
    # Recognize only this script's fixed, digest-pinned startup template.
    if($Arguments -cnotmatch '^-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand ([A-Za-z0-9+/=]+)$'){return}
    try{
        $decoded=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))
        $hashes=[regex]::Matches($decoded,"'([a-f0-9]{64})'")
        if($hashes.Count -ne 2 -or $hashes[0].Groups[1].Value -cne $hashes[1].Groups[1].Value){return}
        $digest=$hashes[0].Groups[1].Value
        if($Arguments -ceq (Get-HomeAgentArguments $digest) -or
           $Arguments -ceq (Get-HomeAgentArguments $digest -Legacy)){return $digest}
    }catch{}
}

function Start-HomeAgent {
    param([switch]$EnableSignIn)
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){throw 'Home PC has not been paired.'}
    if(Read-HomeAgentSnapshot){return}
    $package=Join-Path $root 'HomeRemote.ps1'
    if((Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ine $PackageHash){throw 'Home Remote package verification failed.'}
    $argsRemote=Get-HomeAgentArguments $PackageHash
    $account=[Security.Principal.WindowsIdentity]::GetCurrent()
    $existing=Get-ScheduledTask -TaskName $runName -TaskPath '\' -ErrorAction SilentlyContinue
    $legacyProcesses=@()
    if($existing){
        $action=$existing.Actions
        $taskUser=[string]$existing.Principal.UserId
        $taskIsOurs=($taskUser -in @($account.Name,$account.User.Value))
        if(-not $taskIsOurs){
            try{$taskIsOurs=([Security.Principal.NTAccount]::new($taskUser).Translate([Security.Principal.SecurityIdentifier]).Value -ceq $account.User.Value)}
            catch{}
        }
        if($action.Count -ne 1 -or $action[0].Execute -ine $psExe -or
           -not $taskIsOurs -or
           -not (Get-HomeAgentTaskDigest $action[0].Arguments)){
            throw 'The existing Home Remote startup task was not recognized. It was left unchanged.'
        }
        $legacyArgs=[string]$action[0].Arguments
        if($legacyArgs -cne $argsRemote){
            $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
            $legacyCommandPattern='(?i)-EncodedCommand\s+'+[regex]::Escape(($legacyArgs -split ' ')[-1])+'(?:\s|$)'
            foreach($candidate in Get-CimInstance -ClassName Win32_Process -Filter "Name='powershell.exe' AND SessionId=$session"){
                if($candidate.ExecutablePath -ieq $psExe -and $candidate.CommandLine -match $legacyCommandPattern){
                    $ownerSid=Invoke-CimMethod -InputObject $candidate -MethodName GetOwnerSid
                    if($ownerSid.ReturnValue -eq 0 -and $ownerSid.Sid -ceq $account.User.Value){$legacyProcesses+=@($candidate)}
                }
            }
        }
    }
    if($existing -and $legacyArgs -cne $argsRemote){
        $taskAction=New-ScheduledTaskAction -Execute $psExe -Argument $argsRemote
        # Change only the pinned program; retain the user's existing sign-in settings.
        Set-ScheduledTask -TaskName $runName -TaskPath '\' -Action $taskAction | Out-Null
    }elseif(-not $existing -and $EnableSignIn){
        $taskAction=New-ScheduledTaskAction -Execute $psExe -Argument $argsRemote
        $trigger=New-ScheduledTaskTrigger -AtLogOn -User $account.Name
        $principal=New-ScheduledTaskPrincipal -UserId $account.Name -LogonType Interactive -RunLevel Limited
        $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $runName -TaskPath '\' -Action $taskAction -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    }
    foreach($candidate in $legacyProcesses){
        # Re-resolve the CIM instance before stopping it so a recycled PID is never selected.
        $current=Get-CimInstance -ClassName Win32_Process -Filter ("ProcessId="+[int]$candidate.ProcessId) -ErrorAction SilentlyContinue
        if($current -and $current.CreationDate -eq $candidate.CreationDate -and $current.CommandLine -eq $candidate.CommandLine){
            $legacy=Get-Process -Id $candidate.ProcessId -ErrorAction SilentlyContinue
            if($legacy){
                Stop-Process -InputObject $legacy -ErrorAction Stop
                [void]$legacy.WaitForExit(2000)
            }
        }
    }
    Start-Process -FilePath $psExe -ArgumentList $argsRemote -WindowStyle Hidden -ErrorAction Stop
}

function Test-HomeAgentDispatchAllowed($State,[bool]$Ready,[string]$Action,$Allowed) {
    return ($Ready -and -not $State.Paused -and -not $State.Quitting -and $Action -cin $Allowed)
}

function Send-HomeAgentResult($Config,[string]$Id,[string]$Result) {
    try {
        $null=Call-Home $Config.Origin $Config.Token '/device/result' @{id=$Id;result=$Result}
    }catch{
        if($Result -cne 'blocked_cs2' -or -not $_.Exception.Response -or [int]$_.Exception.Response.StatusCode -ne 400){throw}
        # Older dashboards reject the new result without completing the job.
        $null=Call-Home $Config.Origin $Config.Token '/device/result' @{id=$Id;result='not_ready'}
    }
}

function Invoke-HomeAgentWork($State,$Wake) {
    while(-not $State.Quitting -and (Test-Path -LiteralPath $configPath -PathType Leaf)){
        if(-not (Test-HomeMode)){[void](Disable-HomeRemote);return}
        $waitMs=3000
        try{
            $cfg=Read-HomeConfig
            $isReady=(-not $State.Paused -and -not $State.Quitting -and (Test-Path -LiteralPath $cfg.Launcher -PathType Leaf))
            $answer=Call-Home $cfg.Origin $cfg.Token '/device/poll' @{ready=[bool]$isReady;allowed=@($cfg.Allowed)}
            $State.LastWake=ConvertTo-HomeWakeSummary $answer.last_wake ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
            $State.LastPoll=[DateTime]::UtcNow.Ticks
            $State.Connection='online'
            $State.Ready=[bool]($isReady -and -not $State.Paused -and -not $State.Quitting)
            $waitMs=if($isReady){1000}else{3000}
            if($null -ne $answer.job){
                $id=[string]$answer.job.id
                if($id -cmatch '^[A-Za-z0-9_-]{24,64}$'){
                    $action=[string]$answer.job.action
                    $elapsed=[Diagnostics.Stopwatch]::StartNew()
                    $result='not_ready'
                    if(Test-HomeAgentDispatchAllowed $State $isReady $action $cfg.Allowed){
                        $result=Start-HomeAction $action $cfg.Launcher
                    }
                    Write-HomeRemoteLog $action $result $elapsed.ElapsedMilliseconds
                    Send-HomeAgentResult $cfg $id $result
                    $waitMs=0
                }
            }
        }catch{
            $State.Ready=$false
            if($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401){$State.Connection='rejected';$State.LastWake=$null;$waitMs=6000}
            else{$State.Connection='unreachable';$waitMs=3000}
        }
        if($waitMs -gt 0 -and -not $State.Quitting){[void]$Wake.WaitOne($waitMs)}
    }
    # Best-effort disconnected status on intentional quit; never revoke or erase pairing here.
    if($State.Quitting -and (Test-HomeMode) -and (Test-Path -LiteralPath $configPath -PathType Leaf)){
        try{
            $cfg=Read-HomeConfig
            $null=Call-Home $cfg.Origin $cfg.Token '/device/poll' @{ready=$false;allowed=@($cfg.Allowed)}
        }catch{}
    }
}

function Update-HomeRemoteTrayStatus($View,$State,[long]$Started,$Tick) {
    $now=[DateTime]::UtcNow.Ticks
    $record=@{version=1;pid=$PID;started=$Started;updated=$now;lastPoll=[long]$State.LastPoll
              paused=[bool]$State.Paused;connection=[string]$State.Connection;ready=[bool]$State.Ready}
    $record.lastWake=ConvertTo-HomeWakeSummary $State.LastWake ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $wakeKey=if($record.lastWake){'{0}:{1}' -f $record.lastWake.at,$record.lastWake.status}else{''}
    $text=Get-HomeAgentSummary $record $true $now
    $View.Status.Text=$text
    $View.Pause.Text=if($State.Paused){'Resume'}else{'Pause'}
    # NotifyIcon tooltips on .NET Framework are limited to 63 characters.
    $View.Icon.Text=$text.Substring(0,[Math]::Min(63,$text.Length))
    if($text -ne $Tick.LastText -or $wakeKey -ne $Tick.LastWakeKey -or ($now-$Tick.LastWrite) -ge [TimeSpan]::FromSeconds(3).Ticks){
        Write-HomeAgentSnapshot $record
        $Tick.LastWrite=$now
        $Tick.LastText=$text
        $Tick.LastWakeKey=$wakeKey
    }
}

function Show-HomeAgentTray {
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){return}
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){return}
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $mutex=New-Object Threading.Mutex($false,('Local\CafeHomeRemote-'+$sid))
    $held=$false
    $wake=$null
    $worker=$null
    $pending=$null
    $runspace=$null
    $tray=$null
    $menu=$null
    $timer=$null
    $context=$null
    $state=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting';LastWake=$null})
    try{
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){return}
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $wake=[Threading.AutoResetEvent]::new($false)
        $runspace=[RunspaceFactory]::CreateRunspace()
        $runspace.Open()
        $worker=[PowerShell]::Create()
        $worker.Runspace=$runspace
        # Transfer only the agent's fixed local helpers; the token stays within the worker's request flow.
        $functions=@('Test-HomeMode','Test-Origin','Call-Home','Test-HomeRemoteLauncherName','Test-HomeRemoteLauncherPath','Read-HomeConfig','Disable-HomeRemote',
                     'Write-HomeRemoteLog','Test-HomeAgentCS2Session','Start-HomeAction','Test-HomeAgentDispatchAllowed',
                     'Send-HomeAgentResult','ConvertTo-HomeWakeSummary','Invoke-HomeAgentWork')
        $definitions=foreach($name in $functions){
            "function $name {"+[Environment]::NewLine+(Get-Command -Name $name -CommandType Function).Definition+[Environment]::NewLine+'}'
        }
        $entry=@'
param($shared,$signal,$locals)
$ErrorActionPreference='Stop'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
foreach($key in $locals.Keys){Set-Variable -Name $key -Value $locals[$key]}
'@
        $entry=$entry+[Environment]::NewLine+($definitions -join [Environment]::NewLine)+[Environment]::NewLine+
            'Invoke-HomeAgentWork $shared $signal'
        [void]$worker.AddScript($entry).AddArgument($state).AddArgument($wake).AddArgument(@{
            configPath=$configPath; settingsPath=$settingsPath; runKey=$runKey; runName=$runName
            actionsHome=$actionsHome; revokePending=$revokePending; psExe=$psExe
        })
        $pending=$worker.BeginInvoke()

        $context=[Windows.Forms.ApplicationContext]::new()
        $menu=[Windows.Forms.ContextMenuStrip]::new()
        $tray=[Windows.Forms.NotifyIcon]::new()
        $tray.Icon=[Drawing.SystemIcons]::Application
        $tray.Text='Café Home Remote'
        $tray.ContextMenuStrip=$menu
        $trayStatusItem=$menu.Items.Add('Agent starting')
        $trayStatusItem.Enabled=$false
        $pause=$menu.Items.Add('Pause')
        $settingsItem=$menu.Items.Add('Settings...')
        $openDashboard=$menu.Items.Add('Open dashboard')
        $openLogs=$menu.Items.Add('Open logs')
        $quit=$menu.Items.Add('Quit until sign-in or Start agent')
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        try{$started=$proc.StartTime.ToUniversalTime().Ticks}finally{$proc.Dispose()}
        $tick=@{
            LastWrite=[long]0
            LastText=''
            LastWakeKey=''
        }
        # Modal Settings pumps tray timers, so retain exact controls instead of
        # resolving generic names such as $label through the nested callback's scope.
        $trayView=@{Status=$trayStatusItem;Pause=$pause;Icon=$tray}
        $refresh={ Update-HomeRemoteTrayStatus $trayView $state $started $tick }
        $pause.Add_Click({
            $state.Paused=-not $state.Paused
            $state.Ready=$false
            [void]$wake.Set()
            & $refresh
        })
        $settingsItem.Add_Click({
            $settingsItem.Enabled=$false
            $quit.Enabled=$false
            try{
                $launcher=Get-HomeRemoteConfiguredLauncher
                if(-not $launcher){throw 'Open CafeLauncher to restore the local launcher path.'}
                Show-HomeRemoteSettings $launcher
            }catch{
                [void][Windows.Forms.MessageBox]::Show('Home Remote settings could not open from the tray. Open CafeLauncher and choose Home PC Remote Control.','Café Home Remote')
            }finally{
                $settingsItem.Enabled=$true
                $quit.Enabled=$true
            }
        })
        $openDashboard.Add_Click({
            try{
                $origin=[string](Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).origin
                if(Test-Origin $origin){Start-Process -FilePath $origin -ErrorAction Stop}
            }catch{[void][Windows.Forms.MessageBox]::Show('The private dashboard address could not be opened.','Café Home Remote')}
        })
        $openLogs.Add_Click({
            try{
                $log=Join-Path ([IO.Path]::GetTempPath()) 'CafeLauncher.log'
                if(Test-Path -LiteralPath $log -PathType Leaf){
                    $notepad=Join-Path $env:SystemRoot 'System32\notepad.exe'
                    Start-Process -FilePath $notepad -ArgumentList ('"'+$log+'"') -ErrorAction Stop
                }else{[void][Windows.Forms.MessageBox]::Show('The Café log has not been created yet.','Café Home Remote')}
            }catch{[void][Windows.Forms.MessageBox]::Show('The Café log could not be opened.','Café Home Remote')}
        })
        $quit.Add_Click({
            $state.Quitting=$true
            $state.Ready=$false
            [void]$wake.Set()
            $tray.Visible=$false
            $context.ExitThread()
        })
        $timer=[Windows.Forms.Timer]::new()
        $timer.Interval=1000
        $timer.Add_Tick({
            if($pending.IsCompleted){
                $tray.Visible=$false
                if($settingsItem.Enabled){$context.ExitThread()}
                return
            }
            & $refresh
        })
        & $refresh
        $timer.Start()
        $tray.Visible=$true
        [Windows.Forms.Application]::Run($context)
    }finally{
        if($held){
            if($timer){$timer.Stop();$timer.Dispose()}
            if($tray){$tray.Visible=$false;$tray.Dispose()}
            if($menu){$menu.Dispose()}
            if($context){$context.Dispose()}
            if($wake){
                $state.Quitting=$true
                [void]$wake.Set()
            }
            Remove-Item -LiteralPath $agentStatusPath -Force -ErrorAction SilentlyContinue
            if($worker -and $pending){
                # Let in-flight work report its result. Quit does not interrupt an app already launched.
                try{
                    if(-not $pending.AsyncWaitHandle.WaitOne(42000)){$worker.Stop()}
                    [void]$worker.EndInvoke($pending)
                }catch{}
            }
            if($worker){$worker.Dispose()}
            if($runspace){$runspace.Dispose()}
            if($wake){$wake.Dispose()}
            $mutex.ReleaseMutex()
        }
        $mutex.Dispose()
    }
}

function Show-HomeRemoteSettings {
    param([string]$LauncherPath)
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $dialogLock=[Threading.Mutex]::new($false,('Local\CafeHomeRemoteSettings-'+$sid))
    $dialogHeld=$false
    try{
        try{$dialogHeld=$dialogLock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$dialogHeld=$true}
        if(-not $dialogHeld){
            [void][Windows.Forms.MessageBox]::Show('Home Remote settings is already open.','Café Home Remote')
            return
        }

if(-not (Test-HomeMode)){throw 'Select Home PC in CafeLauncher first.'}
if(-not (Test-HomeRemoteLauncherPath $LauncherPath)){throw 'A local Café launcher .bat that supports Home Remote is required.'}

$form=New-Object Windows.Forms.Form
$form.Text='Café Home Remote'
$form.StartPosition='CenterScreen'
$form.ClientSize=New-Object Drawing.Size(540,428)
$info=New-Object Windows.Forms.Label
$info.Location=New-Object Drawing.Point(15,12)
$info.Size=New-Object Drawing.Size(505,42)
$info.Text='Open the private ProDesk dashboard, choose Pair PC, and paste the HTTPS origin and one-time secret below.'
$form.Controls.Add($info)
$originBox=New-Object Windows.Forms.TextBox
$originBox.Location=New-Object Drawing.Point(15,62)
$originBox.Size=New-Object Drawing.Size(505,24)
$originBox.AccessibleName='Dashboard HTTPS origin'
$originBox.Text='https://'
$form.Controls.Add($originBox)
$tokenBox=New-Object Windows.Forms.TextBox
$tokenBox.Location=New-Object Drawing.Point(15,100)
$tokenBox.Size=New-Object Drawing.Size(505,24)
$tokenBox.UseSystemPasswordChar=$true
$tokenBox.AccessibleName='One-time pairing secret'
$form.Controls.Add($tokenBox)
$allowedList=New-Object Windows.Forms.CheckedListBox
$allowedList.Location=New-Object Drawing.Point(15,135)
$allowedList.Size=New-Object Drawing.Size(505,85)
$allowedList.CheckOnClick=$true
$allowedList.AccessibleName='Desktop actions allowed from the phone'
foreach($actionLabel in @('Open Steam','Open NVIDIA Control Panel','Open Cafe','Detect PC')){[void]$allowedList.Items.Add($actionLabel,$true)}
$form.Controls.Add($allowedList)
$localStatus=New-Object Windows.Forms.Label
$localStatus.Location=New-Object Drawing.Point(15,232)
$localStatus.Size=New-Object Drawing.Size(510,38)
$localStatus.AccessibleName='Local agent and dashboard status'
$form.Controls.Add($localStatus)
$powerHistory=New-Object Windows.Forms.Label
$powerHistory.Location=New-Object Drawing.Point(15,273)
$powerHistory.Size=New-Object Drawing.Size(510,38)
$powerHistory.AccessibleName='Last power-on check history'
$form.Controls.Add($powerHistory)
$startAgent=New-Object Windows.Forms.Button
$startAgent.Text='Start agent'
$startAgent.Location=New-Object Drawing.Point(15,322)
$startAgent.Size=New-Object Drawing.Size(145,32)
$startAgent.Tag=[long]0
$form.Controls.Add($startAgent)
$refreshHomeStatus={
    $paired=Test-Path -LiteralPath $configPath -PathType Leaf
    $record=Read-HomeAgentSnapshot
    $now=[DateTime]::UtcNow.Ticks
    $starting=([long]$startAgent.Tag -gt $now)
    $startAgent.Enabled=($paired -and -not $record -and -not $starting)
    $history=if($paired -and $record){$record.lastWake}else{$null}
    $powerHistory.Text=Format-HomeWakeSummary $history ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    if(-not $paired){$localStatus.Text='Not paired. The agent is not running.';return}
    if($record){
        $startAgent.Tag=[long]0
        $summary=Get-HomeAgentSummary $record $true $now
        $seconds=[Math]::Floor(($now-[long]$record.lastPoll)/[TimeSpan]::TicksPerSecond)
        $last=if([long]$record.lastPoll -le 0 -or $seconds -lt 0){'No successful dashboard check-in yet.'}
              elseif($seconds -gt 120){'Last successful dashboard check-in: over 2 minutes ago.'}
              else{"Last successful dashboard check-in: $seconds s ago."}
        $localStatus.Text=$summary+[Environment]::NewLine+$last
    }elseif($starting){$localStatus.Text='Starting the paired agent; waiting for its local tray status...'}
    elseif([long]$startAgent.Tag -gt 0){$localStatus.Text='The agent did not start. Try Start agent again; pairing is retained.'}
    else{$localStatus.Text='Paired, but the tray agent is not running. Use Start agent to reconnect.'}
}
$startAgent.Add_Click({
    try{
        Start-HomeAgent -EnableSignIn
        $startAgent.Tag=[DateTime]::UtcNow.AddSeconds(10).Ticks
    }catch{
        $startAgent.Tag=[DateTime]::UtcNow.Ticks
        $info.Text='Could not start Home Remote. Check the installed add-on and startup task; pairing was not changed.'
    }
    & $refreshHomeStatus
})
$homeStatusTimer=[Windows.Forms.Timer]::new()
$homeStatusTimer.Interval=1000
$homeStatusTimer.Add_Tick({& $refreshHomeStatus})

$install=New-Object Windows.Forms.Button
$install.Text='Pair and enable'
$install.Location=New-Object Drawing.Point(15,370)
$install.Size=New-Object Drawing.Size(145,36)
$form.Controls.Add($install)
$disable=New-Object Windows.Forms.Button
$disable.Text='Unpair PC'
$disable.AccessibleName='Unpair this PC from the dashboard'
$disable.Location=New-Object Drawing.Point(180,370)
$disable.Size=New-Object Drawing.Size(185,36)
$form.Controls.Add($disable)
$remove=New-Object Windows.Forms.Button
$remove.Text='Remove add-on'
$remove.Location=New-Object Drawing.Point(379,370)
$remove.Size=New-Object Drawing.Size(141,36)
$form.Controls.Add($remove)
$remove.Add_Click({
    $confirmed=[Windows.Forms.MessageBox]::Show('Disable remote control and remove the local add-on?','Café Home Remote','YesNo','Question')
    if($confirmed -ne [Windows.Forms.DialogResult]::Yes){return}
    if(-not (Disable-HomeRemote)){
        [void][Windows.Forms.MessageBox]::Show('Stopped locally. Unpair the PC on the dashboard to revoke Power On.','Café Home Remote')
    }
    Remove-Item -LiteralPath (Join-Path $root 'HomeRemote.ps1') -Force -ErrorAction SilentlyContinue
    $form.Close()
})
$disable.Add_Click({
    $confirmed=[Windows.Forms.MessageBox]::Show(
        $form,'Unpair this PC from the dashboard? This stops the agent, removes its sign-in task, and requires a new pairing secret to reconnect. For a temporary stop, use Pause or Quit in the tray.',
        'Unpair PC','YesNo','Warning','Button2')
    if($confirmed -ne [Windows.Forms.DialogResult]::Yes){return}
    if(Disable-HomeRemote){$info.Text='Unpaired. Use Pair PC on the dashboard to reconnect.'}
    else{$info.Text='Stopped locally. Unpair the PC on the dashboard to revoke access there.'}
    $tokenBox.Clear()
})
$install.Add_Click({
    $token=$tokenBox.Text.Trim()
    $origin=$originBox.Text.Trim().TrimEnd('/')
    $setupStarted=$false
    try{
        if(-not (Test-HomeMode)){throw 'Home PC is disabled.'}
        $selected=@(foreach($index in $allowedList.CheckedIndices){$actionsHome[$index]})
        $pairing=Call-Home $origin $token '/device/enroll' @{}
        $token=[string]$pairing.token
        if($token -cnotmatch '^[A-Za-z0-9_-]{43}$'){throw 'Invalid device credential.'}
        $setupStarted=$true
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $encrypted=ConvertFrom-SecureString (ConvertTo-SecureString -String $token -AsPlainText -Force)
        $temp=$configPath+'.'+[guid]::NewGuid().ToString('N')
        try{
            [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject @{origin=$origin;secret=$encrypted;launcher=$LauncherPath;allowed=$selected} -Compress))
            if([IO.File]::Exists($configPath)){[IO.File]::Replace($temp,$configPath,[NullString]::Value)}
            else{[IO.File]::Move($temp,$configPath)}
        }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
        Start-HomeAgent
        $startAgent.Tag=[DateTime]::UtcNow.AddSeconds(10).Ticks
        & $refreshHomeStatus
        Remove-Item -LiteralPath $revokePending -ErrorAction SilentlyContinue
        $info.Text='Paired. Refresh the dashboard to confirm Café ready.'
    }catch{
        if($setupStarted){
            Remove-ItemProperty -LiteralPath $runKey -Name $runName -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $runName -Confirm:$false -ErrorAction SilentlyContinue
            if(Test-Path -LiteralPath $configPath){[void](Disable-HomeRemote)}
            try{$null=Call-Home $origin $token '/device/revoke' @{}}catch{}
        }
        $info.Text='Pairing failed. Verify the private address and request a fresh secret.'
    }finally{$tokenBox.Clear()}
})
& $refreshHomeStatus
$homeStatusTimer.Start()
try{[void]$form.ShowDialog()}
finally{$homeStatusTimer.Stop();$homeStatusTimer.Dispose();$form.Dispose()}
    }finally{
        if($dialogHeld){$dialogLock.ReleaseMutex()}
        $dialogLock.Dispose()
    }
}

if($Mode -ceq 'Agent'){
    Show-HomeAgentTray
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if($Mode -ceq 'Disable'){
    if(-not (Disable-HomeRemote)){
        [void][Windows.Forms.MessageBox]::Show('Stopped locally. Unpair the PC on the dashboard to disable its Power On button.','Café Home Remote')
    }
    return
}
Show-HomeRemoteSettings $LauncherPath
