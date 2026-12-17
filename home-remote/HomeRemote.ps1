param(
    [ValidateSet('Configure','Agent','Disable')][string]$Mode = 'Configure',
    [string]$LauncherPath,
    [ValidatePattern('^[a-f0-9]{64}$')][string]$PackageHash
)
$ErrorActionPreference='Stop'
if(-not $PackageHash){throw 'Start the verified add-on from CafeLauncher.'}
$root=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
$configPath=Join-Path $root 'Device.json'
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
    if(-not (Test-Origin $cfg.origin) -or [IO.Path]::GetFileName([string]$cfg.launcher) -ine 'cafe.bat' -or
       [string]$cfg.launcher -notmatch '^[A-Za-z]:\\'){throw 'Invalid Home Remote configuration.'}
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


function Start-HomeAction([string]$Action,[string]$Launcher) {
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){return 'not_ready'}
    if($Action -cnotin @('open-cafe','open-steam','open-nvidia','detect-pc')){return 'failed'}
    if(-not (Test-Path -LiteralPath $Launcher -PathType Leaf)){return 'not_ready'}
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
            default {'failed'}
        }
    }catch{return 'failed'}finally{if($process){$process.Dispose()}}
}

if($Mode -ceq 'Agent'){
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $mutex=New-Object Threading.Mutex($false,('Local\CafeHomeRemote-'+$sid))
    $held=$false
    try{
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){return}
        while(Test-Path -LiteralPath $configPath -PathType Leaf){
            if(-not (Test-HomeMode)){[void](Disable-HomeRemote);return}
            $waitMs=3000
            try{
                # Reload each poll so replacing the pairing cannot use stale local settings.
                $cfg=Read-HomeConfig
                $isReady=([Environment]::UserInteractive -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0 -and (Test-Path -LiteralPath $cfg.Launcher -PathType Leaf))
                $answer=Call-Home $cfg.Origin $cfg.Token '/device/poll' @{ready=[bool]$isReady;allowed=@($cfg.Allowed)}
                $waitMs=if($isReady){1000}else{3000}
                if($null -ne $answer.job){
                    $id=[string]$answer.job.id
                    if($id -cmatch '^[A-Za-z0-9_-]{24,64}$'){
                        $action=[string]$answer.job.action
                        $elapsed=[Diagnostics.Stopwatch]::StartNew()
                        $result='not_ready'
                        if($isReady -and $action -cin $cfg.Allowed){
                            $result=Start-HomeAction $action $cfg.Launcher
                        }
                        Write-HomeRemoteLog $action $result $elapsed.ElapsedMilliseconds
                        $null=Call-Home $cfg.Origin $cfg.Token '/device/result' @{id=$id;result=$result}
                        $waitMs=0 # Check for the next queued job as soon as this result is sent.
                    }
                }
            }catch{
                if($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401){return}
                $waitMs=3000
            }
            if($waitMs -gt 0){Start-Sleep -Milliseconds $waitMs}
        }
    }finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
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
if(-not (Test-HomeMode)){throw 'Select Home PC in CafeLauncher first.'}
if([IO.Path]::GetFileName($LauncherPath) -ine 'cafe.bat' -or $LauncherPath -notmatch '^[A-Za-z]:\\' -or
   -not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)){throw 'A local cafe.bat is required.'}

$form=New-Object Windows.Forms.Form
$form.Text='Café Home Remote'
$form.StartPosition='CenterScreen'
$form.ClientSize=New-Object Drawing.Size(540,311)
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
foreach($label in @('Open Steam','Open NVIDIA Control Panel','Open Cafe','Detect PC')){[void]$allowedList.Items.Add($label,$true)}
$form.Controls.Add($allowedList)
$install=New-Object Windows.Forms.Button
$install.Text='Pair and enable'
$install.Location=New-Object Drawing.Point(15,240)
$install.Size=New-Object Drawing.Size(145,36)
$form.Controls.Add($install)
$disable=New-Object Windows.Forms.Button
$disable.Text='Disable remote control'
$disable.Location=New-Object Drawing.Point(180,240)
$disable.Size=New-Object Drawing.Size(185,36)
$form.Controls.Add($disable)
$remove=New-Object Windows.Forms.Button
$remove.Text='Remove add-on'
$remove.Location=New-Object Drawing.Point(379,240)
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
    if(Disable-HomeRemote){$info.Text='Remote control is disabled.'}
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
            if([IO.File]::Exists($configPath)){[IO.File]::Replace($temp,$configPath,$null)}
            else{[IO.File]::Move($temp,$configPath)}
        }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
        # Fixed command, with no passwords or agent key in the registry/arguments.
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
        $startupCode=$startupCode.Replace('PACKAGE_DIGEST',$PackageHash)
        $argsRemote='-NoProfile -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($startupCode))
        $account=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        $taskAction=New-ScheduledTaskAction -Execute $psExe -Argument $argsRemote
        $trigger=New-ScheduledTaskTrigger -AtLogOn -User $account
        $principal=New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
        $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $runName -Action $taskAction -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        Start-Process -FilePath $psExe -ArgumentList $argsRemote -WindowStyle Hidden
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
[void]$form.ShowDialog()
$form.Dispose()
