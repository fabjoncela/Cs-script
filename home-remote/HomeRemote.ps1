# CAFE_MANAGED_AGENT_V1
# CAFE_MANAGED_STOP_ACK_V1
# CAFE_HOME_OWNER_WORKER_GATE_V1
# CAFE_GITHUB_MANAGED_HOME_TRAY_V1
# CAFE_GITHUB_MANAGED_HOME_LOCAL_PAUSE_V1
# CAFE_GITHUB_MANAGED_HOME_TRIAL_V1
# CAFE_GITHUB_MANAGED_HOME_IDLE_UPDATE_V1
# CAFE_GITHUB_MANAGED_HOME_SETTINGS_HANDOFF_V1
param(
    [ValidateSet('Configure','Agent','Disable')][string]$Mode = 'Configure',
    [string]$LauncherPath,
    [ValidatePattern('^[a-f0-9]{64}$')][string]$PackageHash,
    [string]$ManagedRoot,
    [string]$ManagedVersion,
    [string]$ManagedNonce,
    [string]$GitHubProbeNonce,
    [switch]$GitHubProbeHold,
    [psobject]$VerifiedGitHubBoot
)
$ErrorActionPreference='Stop'
if(-not $PackageHash){throw 'Start the verified add-on from CafeLauncher.'}
$root=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
$configPath=Join-Path $root 'Device.json'
$agentStatusPath=Join-Path $root 'AgentStatus.json'
$settingsPath=Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json'
$runKey='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName='CafeLauncherHomeRemote'
$actionsBasic=@('open-steam','open-nvidia','open-cafe','detect-pc')
$actionsAdvanced=@('apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all')
$actionsSession=@('close-cs2','end-cs2','shutdown-pc')
$actionsCenter=@('pause-agent','resume-agent','restart-agent','check-updates')
$actionsHome=$actionsBasic+$actionsAdvanced+$actionsSession
$revokePending=Join-Path $root 'UnpairPending'
$psExe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12

function Test-HomeMode {
    try { return ((Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json).Environment -ceq 'HomePC') }
    catch { return $false }
}


function Test-HomeManagedSafeItem([string]$Path,[switch]$Directory) {
    try{
        for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
            $attributes=[IO.File]::GetAttributes($cursor)
            if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory.IsPresent -or $cursor -ine $Path)){
                return $false
            }
        }
        return $true
    }catch{return $false}
}

function Read-HomeManagedRecord([string]$Path) {
    if(-not (Test-HomeManagedSafeItem $Path)){return}
    $stream=$null
    try{
        $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
        if($stream.Length -lt 1 -or $stream.Length -gt 4096){return}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($offset=0;$offset -lt $bytes.Length;$offset+=$count){
            $count=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if($count -le 0){return}
        }
        if($stream.ReadByte() -ne -1){return}
        $json=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if(-not $json.TrimStart().StartsWith('{')){return}
        return ConvertFrom-Json -InputObject $json
    }catch{return}
    finally{if($stream){$stream.Dispose()}}
}

function Get-HomeManagedFileDigest([string]$Path,[switch]$CanonicalBootstrap) {
    if(-not (Test-HomeManagedSafeItem $Path)){return}
    $stream=$null
    $hasher=[Security.Cryptography.SHA256]::Create()
    try{
        $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return}
        if($CanonicalBootstrap){
            # Repository module digests use strict UTF-8, no BOM, LF line endings.
            $reader=[IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true)
            try{$text=$reader.ReadToEnd()}finally{$reader.Dispose()}
            if($text.Length -gt 2MB -or $text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){return}
            $normalized=$text.Replace(([string][char]13+[string][char]10),[string][char]10)
            $digest=$hasher.ComputeHash([Text.UTF8Encoding]::new($false).GetBytes($normalized))
        }else{$digest=$hasher.ComputeHash($stream)}
        return [BitConverter]::ToString($digest).Replace('-','').ToLowerInvariant()
    }catch{return}
    finally{if($stream){$stream.Dispose()};$hasher.Dispose()}
}

function Get-HomeManagedBootstrap([string]$Root) {
    # BEGIN SHARED MANAGED BOOTSTRAP PINS (also in cafe.bat)
    $pins=[ordered]@{
        'CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
        'CafeManagedMigration.psm1'='0481ff1799a1e45544cc37bf1f7bc7cea68f95ffe92b18231bcdb5583cd3c97c'
    }
    # END SHARED MANAGED BOOTSTRAP PINS
    $directory=Join-Path $Root 'bootstrap'
    if(-not (Test-HomeManagedSafeItem $directory -Directory)){return}
    $modules=@()
    foreach($name in $pins.Keys){
        $path=Join-Path $directory $name
        if((Get-HomeManagedFileDigest $path -CanonicalBootstrap) -cne $pins[$name]){return}
        $modules+=@($path)
    }
    return ,$modules
}


function Get-HomeManagedOpenCafeBootstrap([string]$Root) {
    if(-not (Get-HomeManagedBootstrap $Root)){return}
    # Optional Desktop bridge and its complete import closure, canonical UTF-8/LF.
    $pins=[ordered]@{
        'CafeManagedSupervisor.psm1'='fcfba3acdb819ee275b27994c6bf85db485c71ef8bb724d0f494e48d149b0331'
        'CafeManagedGitHub.psm1'='176d2907485689c303376557c43ac87280ed08170e6ce3e87c604173a0d1a745'
        'CafeManagedDesktop.psm1'='72d0de9ce48e2c2c15a2542355a204381b3bf3c45b81c98cafb01f83eab4236f'
        'CafeManagedOpenCafeHandoff.psm1'='7e205cd82cffe12f9118301af9c59da235f6379ea3070b89de87999f35419cca'
        'Start-CafeManagedOpenCafeHandoff.ps1'='542e6a93dc03c3af53b6a8214b83aa960e9b983b9bf0a9038abc546f495242e3'
    }
    $directory=Join-Path $Root 'bootstrap'
    foreach($name in $pins.Keys){
        $path=Join-Path $directory $name
        if((Get-HomeManagedFileDigest $path -CanonicalBootstrap) -cne $pins[$name]){return}
    }
    return @{Module=(Join-Path $directory 'CafeManagedOpenCafeHandoff.psm1');Shim=(Join-Path $directory 'Start-CafeManagedOpenCafeHandoff.ps1')}
}

function Start-HomeManagedOpenCafe($Managed,[IO.FileStream]$ActivityFence,[string]$JobId) {
    if(-not $Managed['OpenCafeEnabled'] -or -not $ActivityFence -or -not (Test-HomeUnlockedDesktop)){return 'not_ready'}
    if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
    $bridge=Get-HomeManagedOpenCafeBootstrap $Managed.Root
    if(-not $bridge){return 'not_ready'}
    try{
        $path=$bridge.Shim
        $launcher={
            param($Nonce)
            if($Nonce -cnotmatch '\A[a-f0-9]{64}\z'){return}
            $start=[Diagnostics.ProcessStartInfo]::new()
            $start.FileName=$psExe
            $start.Arguments='-NoProfile -STA -NonInteractive -WindowStyle Hidden -File "'+$path+'" -Nonce '+$Nonce
            $start.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
            $start.UseShellExecute=$false
            $start.CreateNoWindow=$true
            $start.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
            foreach($key in @($start.EnvironmentVariables.Keys)){
                if($key -like 'CAFE_*'){$start.EnvironmentVariables.Remove($key)}
            }
            $p=[Diagnostics.Process]::Start($start)
            if(-not $p){return}
            try{return [pscustomobject]@{Process=$p;ProcessId=$p.Id;ProcessStartedUtcTicks=$p.StartTime.ToUniversalTime().Ticks}}
            catch{$p.Dispose();return}
        }.GetNewClosure()
        $outcome=Invoke-CafeManagedOpenCafe -Root $Managed.Root -ActivityFence $ActivityFence -JobId $JobId -AgentNonce $Managed.Nonce -StartShim $launcher
        switch -CaseSensitive ($outcome){
            'LaunchRequested' {return 'launch_requested'}
            'NotReady' {return 'not_ready'}
            'DuplicateOrUnavailable' {return 'not_ready'}
            default {return 'failed'} # A missing acknowledgement must never replay.
        }
    }catch{return 'failed'}
}


function Test-HomeManagedRecordIdentity($Managed,$Record) {
    if(-not $Record -or $Record.schema -ne 1 -or $Record.nonce -isnot [string] -or
       $Record.nonce -cne $Managed.Nonce -or $Record.buildVersion -cne $Managed.Version -or
       $Record.agentSha256 -cne $Managed.Digest -or ($Record.pid -isnot [int] -and $Record.pid -isnot [long]) -or
       $Record.pid -ne $Managed.ProcessId -or ($Record.processStartedUtcTicks -isnot [int] -and $Record.processStartedUtcTicks -isnot [long]) -or
       $Record.processStartedUtcTicks -ne $Managed.Started){return $false}
    return $true
}

function Test-HomeManagedLaunch($Managed) {
    if(-not $Managed){return $false}
    return (Test-HomeManagedRecordIdentity $Managed (Read-HomeManagedRecord $Managed.LaunchPath))
}

function Test-HomeManagedStop($Managed,[long]$Now) {
    if(-not $Managed){return $false}
    $stop=Read-HomeManagedRecord $Managed.StopPath
    if(-not (Test-HomeManagedRecordIdentity $Managed $stop) -or
       $stop.requestId -isnot [string] -or $stop.requestId -cnotmatch '\A[a-f0-9]{64}\z' -or
       ($stop.requestedUtcTicks -isnot [int] -and $stop.requestedUtcTicks -isnot [long])){return $false}
    return ($stop.requestedUtcTicks -ge $Managed.Started -and $stop.requestedUtcTicks -le $Now -and
            $stop.requestedUtcTicks -ge ($Now-[TimeSpan]::FromSeconds(30).Ticks))
}

function Confirm-HomeManagedStop($Managed,$State) {
    # Synchronize with ordinary Quit. Only the winner may close the tray.
    # Ack independent of its polling/health timestamp: it binds a fresh request.
    [Threading.Monitor]::Enter($State.SyncRoot)
    try{
        if($State.Quitting -or $State.ManagedInFlight -or -not (Test-HomeManagedStop $Managed ([DateTime]::UtcNow.Ticks))){return $false}
        $stop=Read-HomeManagedRecord $Managed.StopPath
        if(-not (Test-HomeManagedRecordIdentity $Managed $stop) -or $stop.requestId -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
        $now=[DateTime]::UtcNow.Ticks
        if(($stop.requestedUtcTicks -isnot [long] -and $stop.requestedUtcTicks -isnot [int]) -or
           $stop.requestedUtcTicks -gt $now -or $stop.requestedUtcTicks -lt ($now-[TimeSpan]::FromSeconds(30).Ticks)){return $false}
        $path=$Managed.StopPath+'.ack'
        $tmp=$path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
        try{
            $record=[ordered]@{schema=1;nonce=$Managed.Nonce;buildVersion=$Managed.Version;agentSha256=$Managed.Digest;
                pid=$Managed.ProcessId;processStartedUtcTicks=$Managed.Started;requestId=$stop.requestId;
                requestedUtcTicks=$stop.requestedUtcTicks;acknowledgedUtcTicks=$now}
            $data=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $record -Compress))
            $file=[IO.FileStream]::new($tmp,'CreateNew','Write','None')
            try{$file.Write($data,0,$data.Length);$file.Flush($true)}finally{$file.Dispose()}
            if([IO.File]::Exists($path)){
                if(-not (Test-HomeManagedSafeItem $path)){return $false}
                [IO.File]::Replace($tmp,$path,[NullString]::Value)
            }else{[IO.File]::Move($tmp,$path)}
        }catch{return $false}
        finally{if([IO.File]::Exists($tmp)){try{[IO.File]::Delete($tmp)}catch{}}}
        $State.Quitting=$true
        $State.Ready=$false
        return $true
    }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
}

function New-HomeManagedContext([string]$SelectedRoot,[string]$Version,[string]$Nonce,[string]$Digest) {
    try{
        $expected=[IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed'))
        if(-not $SelectedRoot -or [IO.Path]::GetFullPath($SelectedRoot) -ine $expected -or
           $Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
           $Nonce -cnotmatch '\A[a-f0-9]{64}\z' -or $Digest -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not [Environment]::UserInteractive -or -not (Test-HomeManagedSafeItem $expected -Directory)){return}
        $process=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if($process.SessionId -eq 0){return}
            $started=$process.StartTime.ToUniversalTime().Ticks
        }finally{$process.Dispose()}
        $runtime=Join-Path $expected 'runtime'
        if(-not (Test-HomeManagedSafeItem $runtime -Directory)){return}
        $versionDir=Join-Path (Join-Path $expected 'versions') $Version
        $managed=@{
            Root=$expected;Version=$Version;Nonce=$Nonce;Digest=$Digest;ProcessId=$PID;Started=$started
            LaunchPath=(Join-Path $runtime 'agent-launch.json')
            StopPath=(Join-Path $runtime ('agent-stop.'+$Nonce+'.json'))
            HealthPath=(Join-Path $runtime ('agent-health.'+$Nonce+'.json'))
            Launcher=(Join-Path $versionDir 'cafe.bat')
            Agent=(Join-Path $versionDir 'HomeRemote.ps1')
        }
        if(-not (Test-HomeManagedLaunch $managed)){return}
        $modules=Get-HomeManagedBootstrap $expected
        if(-not $modules -or $modules.Count -ne 2){return}
        foreach($module in $modules){Import-Module $module -Scope Local -DisableNameChecking -ErrorAction Stop}
        $selection=Get-CafeManagedCurrent -Root $expected
        if($selection.Status -cne 'Active' -or $selection.Version -cne $Version -or $selection.AgentPath -ine $managed.Agent -or
           $selection.LauncherPath -ine $managed.Launcher -or $selection.LauncherSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           (Get-HomeManagedFileDigest $managed.Agent) -cne $Digest){return}
        $managed.LauncherSha256=$selection.LauncherSha256
        return $managed
    }catch{return}
}

function Enter-HomeManagedActivity($Managed) {
    if(-not $Managed -or -not (Test-HomeManagedSafeItem $Managed.Root -Directory)){return}
    $path=Join-Path $Managed.Root 'activity.lock'
    try{
        # Identical file and sharing mode as the supervisor and desktop shim.
        # Existing redirections are rejected before open; we don't create other paths.
        try{
            $attributes=[IO.File]::GetAttributes($path)
            if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or ($attributes -band [IO.FileAttributes]::Directory)){return}
        }catch [IO.FileNotFoundException]{}
        return [IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    }catch{return}
}

function Test-HomeGitHubAgentDispatch($Managed,[switch]$VerifyRelease) {
    try{
        # Only the controller can supply these process-local verified handles.
        # The pairing and profile mode still apply; no old BAT may take over.
        $boot=$Managed['GitHubBoot']
        if(-not $boot -or $boot.Status -cne 'BootRuntimeVerifiedHeld' -or
           $boot.HandoffLock -isnot [IO.FileStream] -or -not $boot.HandoffLock.CanWrite -or
           $boot.HandoffLock.Name -ine (Join-Path $Managed.Root 'github-home-handoff.lock') -or
           $Managed.ProcessId -ne $PID -or -not (Test-HomeMode) -or
           -not (Test-HomeManagedSafeItem $settingsPath) -or -not (Test-HomeManagedSafeItem $configPath) -or
           (Test-Path -LiteralPath $revokePending)){return $false}
        $slot=$boot.Slot
        if($slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Family -cne 'Home' -or
           $slot.Version -cne $Managed.Version -or $slot.AgentPath -ine $Managed.Agent -or
           $slot.LauncherPath -ine $Managed.Launcher -or $slot.LauncherSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           $slot.LauncherSha256 -cne $Managed.LauncherSha256){return $false}
        foreach($path in @($Managed.Agent,$Managed.Launcher)){
            if(@($slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $path}).Count -ne 1){return $false}
        }
        if($VerifyRelease -and ((Get-HomeManagedFileDigest $Managed.Agent) -cne $Managed.Digest -or
           (Get-HomeManagedFileDigest $Managed.Launcher) -cne $Managed.LauncherSha256)){return $false}
        return $true
    }catch{return $false}
}

# A supplementary, negative-only process-lifetime observation. It is not
# mapped-image proof, does not attest a controller, and never grants authority.
# Current-path digest and CIM relation only select the already admitted parent
# process to watch. Missing/unavailable observation preserves the existing route.
function Open-HomeNativeParentExitObservation($Managed) {
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or
       -not (Test-HomeGitHubAgentDispatch $Managed)){return}
    $self=$null;$identity=$null;$parent=$null;$image=$null;$keep=$false
    try{
        $boot=$Managed.GitHubBoot
        $owner=$boot.Record.owner
        $pin=$boot.Record.controller
        if($owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $pin -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $self=[Diagnostics.Process]::GetCurrentProcess()
        if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $identity.User.Value -cne $owner -or
           $self.SessionId -le 0 -or $self.Path -ine (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe')){return}
        $entry=Join-Path $Managed.Root 'entry\CafeManagedUpdateHost.exe'
        if(-not (Test-HomeManagedSafeItem $entry)){return}
        $child=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -OperationTimeoutSec 2 -ErrorAction Stop
        if(-not $child -or [int]$child.ProcessId -ne $PID -or
           (Invoke-CimMethod -InputObject $child -MethodName GetOwnerSid -OperationTimeoutSec 2 -ErrorAction Stop).Sid -cne $owner){return}
        $parentId=[int]$child.ParentProcessId
        if($parentId -le 0 -or $parentId -eq $PID){return}
        $parent=[Diagnostics.Process]::GetProcessById($parentId)
        $null=$parent.Handle
        if($parent.HasExited -or $parent.Path -ine $entry -or $parent.SessionId -ne $self.SessionId){return}
        $start=$parent.StartTime.ToUniversalTime().Ticks
        if($start -ge $self.StartTime.ToUniversalTime().Ticks){return}
        $row=Get-CimInstance Win32_Process -Filter ('ProcessId='+$parentId) -OperationTimeoutSec 2 -ErrorAction Stop
        if(-not $row -or [int]$row.ProcessId -ne $parentId -or
           (Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -OperationTimeoutSec 2 -ErrorAction Stop).Sid -cne $owner){return}
        $image=[IO.FileStream]::new($entry,'Open','Read','Read')
        if($image.Length -lt 64 -or $image.Length -gt 32MB){return}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($image)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($digest -cne $pin -or $parent.HasExited -or $parent.StartTime.ToUniversalTime().Ticks -ne $start){return}
        # Only the exact kernel process object is retained across runspaces.
        # Drop the current-path file handle now; it is not boot authority or
        # an additional Controller maintenance lock.
        $observation=[hashtable]::Synchronized(@{Process=$parent;Id=$parentId;Started=$start;Exited=$false;Unavailable=$false})
        $keep=$true
        return $observation
    }catch{return}
    finally{
        if($image){$image.Dispose()};if($identity){$identity.Dispose()};if($self){$self.Dispose()}
        if($parent -and -not $keep){$parent.Dispose()}
    }
}
function Test-HomeObservedParentExit($Managed) {
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or -not $Managed['ParentExitObservation']){return $false}
    $watch=$Managed['ParentExitObservation']
    [Threading.Monitor]::Enter($watch.SyncRoot)
    try{
        if($watch.Exited){return $true}
        if($watch.Unavailable){return $false}
        try{
            if($watch.Process -isnot [Diagnostics.Process] -or $watch.Process.Id -ne $watch.Id){$watch.Unavailable=$true;return $false}
            if($watch.Process.HasExited){
                # The actual originally held process exited. Never re-open by
                # PID, never advance readiness or re-authorize this boot.
                $watch.Exited=$true
                return $true
            }
        }catch{$watch.Unavailable=$true}
        return $false
    }finally{[Threading.Monitor]::Exit($watch.SyncRoot)}
}
function Enter-HomeLocalTrayActivity($Managed,$State,[string]$BusyKey='') {
    [Threading.Monitor]::Enter($State.SyncRoot)
    try{
        if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){return $false}
        $State['LocalTrayActivityDepth']=[int]$State['LocalTrayActivityDepth']+1
        if($BusyKey){$State[$BusyKey]=$true}
        return $true
    }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
}
function Exit-HomeLocalTrayActivity($State,[string]$BusyKey='') {
    [Threading.Monitor]::Enter($State.SyncRoot)
    try{
        $State['LocalTrayActivityDepth']=[Math]::Max(0,([int]$State['LocalTrayActivityDepth']-1))
        if($BusyKey){$State[$BusyKey]=$false}
    }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
}
function Test-HomeLocalTrayActivity($State) {
    [Threading.Monitor]::Enter($State.SyncRoot)
    try{return ([int]$State['LocalTrayActivityDepth'] -gt 0)}
    finally{[Threading.Monitor]::Exit($State.SyncRoot)}
}
function Test-HomeObservedParentDrainComplete($Managed,$State,[bool]$NonReadyPollAccepted) {
    # Worker only, after the current poll/result completed. No UI timer may
    # declare completion while a network claim or receipt is still uncertain.
    if(-not $NonReadyPollAccepted -or -not (Test-HomeObservedParentExit $Managed)){return $false}
    [Threading.Monitor]::Enter($State.SyncRoot)
    try{
        return (-not $State.Quitting -and -not $State.ManagedInFlight -and -not $State.AdvancedBusy -and
                -not $State['CenterRequest'] -and -not $State['CenterChecking'] -and -not $State['CenterReceipt'] -and
                -not $State['CenterRestart'] -and -not $State['ParentDrainUncertain'] -and
                -not $State['LocalSettingsBusy'] -and -not $State['LocalCenterBusy'] -and [int]$State['LocalTrayActivityDepth'] -eq 0)
    }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
}

function Test-HomeManagedDispatch($Managed,[switch]$VerifyRelease) {
    if(-not $Managed){return $false}
    if($Managed['GitHubStartupOnly']){return (-not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -and (Test-HomeGitHubAgentDispatch $Managed -VerifyRelease:$VerifyRelease))}
    try{
        if(-not (Test-HomeManagedLaunch $Managed) -or -not (Test-CafeManagedMigrationEnabled -Root $Managed.Root)){return $false}
        $pointer=Read-HomeManagedRecord (Join-Path $Managed.Root 'current.json')
        if(-not $pointer -or $pointer.schema -ne 1 -or $pointer.version -cne $Managed.Version -or
           $pointer.confirmed -isnot [bool] -or -not $pointer.confirmed){return $false}
        if($VerifyRelease){
            if(-not (Get-HomeManagedBootstrap $Managed.Root)){return $false}
            $release=Get-CafeManagedCurrent -Root $Managed.Root
            return [bool]($release.Status -ceq 'Active' -and $release.Confirmed -and $release.Version -ceq $Managed.Version -and
                $release.LauncherPath -ieq $Managed.Launcher -and $release.AgentPath -ieq $Managed.Agent -and
                $release.LauncherSha256 -ceq $Managed.LauncherSha256 -and
                (Get-HomeManagedFileDigest $Managed.Agent) -ceq $Managed.Digest)
        }
        return $true
    }catch{return $false}
}

function Write-HomeManagedHealth($Managed,$State,[long]$Now) {
    if($Managed['GitHubStartupOnly'] -or -not (Test-HomeManagedLaunch $Managed)){return}
    $path=$Managed.HealthPath
    $tmp=$path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $ready=[bool]($State.Ready -and -not $State.Paused -and -not $State.Quitting)
    $record=[ordered]@{
        schema=1;nonce=$Managed.Nonce;buildVersion=$Managed.Version;agentSha256=$Managed.Digest
        pid=$Managed.ProcessId;processStartedUtcTicks=$Managed.Started;updatedUtcTicks=$Now
        lastSuccessfulPollUtcTicks=[long]$State.LastPoll;connected=[bool]($State.Connection -ceq 'online' -and $State.LastPoll -gt 0)
        ready=$ready;inFlight=[bool]$State.ManagedInFlight
    }
    try{
        if([IO.File]::Exists($path) -and -not (Test-HomeManagedSafeItem $path)){return}
        $json=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $record -Compress))
        $file=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$file.Write($json,0,$json.Length);$file.Flush($true)}finally{$file.Dispose()}
        if([IO.File]::Exists($path)){[IO.File]::Replace($tmp,$path,[NullString]::Value)}
        else{[IO.File]::Move($tmp,$path)}
    }catch{}
    finally{if([IO.File]::Exists($tmp)){try{[IO.File]::Delete($tmp)}catch{}}}
}

function Set-HomeManagedWorkerEnvironment($Start,$Managed) {
    if(-not $Managed){return}
    if($Managed['GitHubStartupOnly']){
        $owner=[Diagnostics.Process]::GetCurrentProcess()
        try{$Start.EnvironmentVariables['CAFE_HOME_GITHUB_STARTED']=[string]$owner.StartTime.ToUniversalTime().Ticks}
        finally{$owner.Dispose()}
        $Start.EnvironmentVariables['CAFE_HOME_GITHUB_WORKER']='1'
    }
    $Start.EnvironmentVariables['CAFE_HOME_MANAGED_VERSION']=$Managed.Version
    if(-not $Managed['GitHubStartupOnly']){$Start.EnvironmentVariables['CAFE_HOME_MANAGED_NONCE']=$Managed.Nonce}
    $Start.EnvironmentVariables['CAFE_HOME_MANAGED_AGENT_PID']=[string]$Managed.ProcessId
    $Start.EnvironmentVariables['CAFE_HOME_MANAGED_LAUNCHER_SHA']=[string]$Managed.LauncherSha256
}


function Test-Origin([string]$Value) {
    if($Value -cnotmatch '^https://[a-z0-9][a-z0-9.-]*\.ts\.net(?::[1-9][0-9]{0,4})?$'){return $false}
    $asUri=$null
    return ([uri]::TryCreate($Value,[UriKind]::Absolute,[ref]$asUri) -and $asUri.Port -le 65535)
}

function Get-HomeAgentPollIdentity([string]$Digest,[string]$Launcher,[string]$VerifiedLauncherDigest) {
    $identity=@{}
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z'){return $identity}
    # The legacy and managed bootstraps verify the exact bytes before invoking
    # this script block. Do not re-read an installed file that may have changed.
    $identity.Build=$Digest.Substring(0,12)
    if(-not (Test-HomeRemoteLauncherName $Launcher)){return $identity}
    $file=$null
    try{
        $absolute=[IO.Path]::GetFullPath($Launcher)
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($absolute))
        if($drive.DriveType -ne [IO.DriveType]::Fixed){return $identity}
        # Check parents from the drive root first; don't probe through a
        # junction or mapped/network path just to learn an optional version.
        $rootPath=$drive.RootDirectory.FullName
        $nodes=$absolute.Substring($rootPath.Length).Split([char]'\')
        $current=$rootPath
        foreach($node in $nodes){
            $current=[IO.Path]::Combine($current,$node)
            if(([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $identity}
        }
        $file=[IO.File]::OpenRead($absolute)
        $length=$file.Length
        if($length -lt 1 -or $length -gt 4MB){return $identity}
        $bytes=[byte[]]::new([int]$length)
        for($offset=0;$offset -lt $bytes.Length;){
            $read=$file.Read($bytes,$offset,$bytes.Length-$offset)
            if($read -le 0){return $identity}
            $offset+=$read
        }
        if($file.ReadByte() -ne -1){return $identity}
        if($VerifiedLauncherDigest){
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
            if($actual -cne $VerifiedLauncherDigest){return $identity}
        }
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        $versions=[regex]::Matches($text,'(?m)^# CAFE_RELEASE=(\d{4}\.\d{1,2}\.\d{1,2}\.[1-9][0-9]{0,8})\r?$')
        $pins=[regex]::Matches($text,"(?m)^function Get-CafeHomeRemotePackageHash \{\r?\n[ \t]*return '([a-f0-9]{64})'\r?\n\}\r?$")
        if($versions.Count -eq 1 -and $pins.Count -eq 1 -and $pins[0].Groups[1].Value -ceq $Digest){
            $identity.Release=$versions[0].Groups[1].Value
        }
    }catch{}
    finally{if($file){$file.Dispose()}}
    return $identity
}

function Call-Home([string]$Origin,[string]$Token,[string]$Route,$Body,[bool]$Paused=$false,[string]$PlayBlocker='') {
    if(-not (Test-Origin $Origin) -or $Token -cnotmatch '^[A-Za-z0-9_-]{43}$'){throw 'Invalid Home Remote configuration.'}
    $headers=@{Authorization=('Bearer '+$Token)}
    if($Route -cin @('/device/poll','/device/v2/poll') -and $agentPollIdentity.Build -cmatch '\A[a-f0-9]{12}\z'){
        $headers['X-Cafe-Agent-Build']=$agentPollIdentity.Build
        if($agentPollIdentity.Release -cmatch '\A[0-9]{4}\.[0-9]{1,2}\.[0-9]{1,2}\.[1-9][0-9]{0,8}\z'){
            $headers['X-Cafe-Agent-Release']=$agentPollIdentity.Release
        }
    }
    if($Paused -and $Route -cin @('/device/poll','/device/v2/poll')){$headers['X-Cafe-Agent-Readiness']='paused'}
    if($Route -ceq '/device/v2/poll' -and $agentPollIdentity -and $agentPollIdentity['Center']){
        $headers['X-Cafe-Control-Center']='1'
    }
    if($Route -ceq '/device/v2/poll' -and $PlayBlocker -cin @('permissions','desktop_locked','launcher_missing','launcher_incompatible','do_all_incompatible')){
        $headers['X-Cafe-Play-Blocker']=$PlayBlocker
    }
    Invoke-RestMethod -Method Post -Uri ($Origin+$Route) -Headers $headers -ContentType 'application/json' -Body (ConvertTo-Json -InputObject $Body -Compress) -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 6
}

function Read-HomeCenterPermissions {
    # Keep consent separate from the exact pairing bytes held by the
    # verified Controller and Starter.
    try{
        $consent=Read-HomeManagedRecord (Join-Path $root 'ControlCenter.json')
        if(-not $consent -or $consent.schema -ne 1 -or $consent.pair -cnotmatch '\A[a-f0-9]{64}\z' -or
           $consent.pair -cne (Get-HomeManagedFileDigest $configPath)){return}
        return @($consent.allowed | Where-Object {$_ -cin $actionsCenter})
    }catch{return}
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

# Receipt presence is not managed authority. It is only a conservative
# exclusion fence: a portable/old add-on must never alter a verified or
# unresolved managed startup route, even if its old BAT path is missing.
function Test-HomeManagedEnrollmentGuard([string]$ManagedPath=''){
    try{
        if(-not $ManagedPath){
            $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
            if(-not $local -or $env:LOCALAPPDATA -ine $local){return $true}
            $ManagedPath=Join-Path $local 'CafeLauncher\Managed'
        }
        for($part=$ManagedPath;$part;$part=[IO.Path]::GetDirectoryName($part)){
            try{if([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint){return $true}}
            catch [IO.FileNotFoundException]{}catch [IO.DirectoryNotFoundException]{}
        }
        foreach($leaf in @('github-home-active.v1','github-home-signin-recovery.v1','github-home-handoff.pending',
            'github-home-controller-rebind.v2','migration.json','home-clean-enrolled.bin')){
            try{$null=[IO.File]::GetAttributes((Join-Path $ManagedPath $leaf));return $true}
            catch [IO.FileNotFoundException]{}catch [IO.DirectoryNotFoundException]{}
        }
        return $false
    }catch{return $true}
}
function Test-HomeLegacyCleanupTask {
    try{
        $task=Get-ScheduledTask -TaskName $runName -TaskPath '\' -ErrorAction Stop
        $actions=@($task.Actions)
        return ($actions.Count -eq 1 -and $actions[0].Execute -ieq $psExe -and
            (Test-HomeStartupTaskOwner ([string]$task.Principal.UserId) (Get-HomeStartupAccount)) -and
            [bool](Get-HomeAgentTaskIdentity ([string]$actions[0].Arguments)))
    }catch{
        # A missing task is valid for portable cleanup, but unreadable or
        # non-legacy startup is not authority to unregister anything.
        return ($_.CategoryInfo.Category -eq [Management.Automation.ErrorCategory]::ObjectNotFound)
    }
}
function Test-HomeSettingsManagedLifecycle($Managed){
    if($Managed -or (Test-HomeManagedEnrollmentGuard)){return $true}
    if(Test-Path Function:Test-CafeGitHubHomeSettingsLaunch){return $true}
    return $false
}
function Get-HomeManagedLifecycleGuidance([ValidateSet('Start','Remove','Unpair','Pair')][string]$Action){
    if($Action -ceq 'Start'){return 'Close Cafe, then open Cafe Control Center from Start and use Start Agent. Wait for a fresh dashboard check-in.'}
    return 'Managed Home pairing and startup require verified maintenance. Nothing was changed here. Use Pause or Quit in the tray for a temporary stop.'
}
function Disable-HomeRemote {
    if((Test-HomeManagedEnrollmentGuard) -or -not (Test-HomeLegacyCleanupTask)){return $false}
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
        'apply-profile' {'Apply Profile'}
        'apply-graphics' {'Apply Graphics'}
        'play-exec' {'Play + Exec'}
        'logfc' {'FACEIT login'}
        'rdyrepeek' {'Set up Repeek'}
        'do-all' {'Do All'}
        'close-cs2' {'Close CS2'}
        'end-cs2' {'End CS2 task'}
        'shutdown-pc' {'Shut down gaming PC'}
        'tray-settings' {'Tray Settings'}
        'tray-open-cafe' {'Tray Open Cafe'}
        default {return}
    }
    $outcome=switch -CaseSensitive ($Result) {
        'launch_requested' {'launch requested'}
        'not_found' {'app not found'}
        'detected_steam' {'Steam detected'}
        'detected_no_steam' {'Steam not detected'}
        'not_ready' {'PC or action not ready'}
        'blocked_cs2' {'blocked while CS2 is running'}
        'cs2_closed' {'CS2 closed'}
        'cs2_already_closed' {'CS2 was already closed in this session'}
        'cs2_close_unconfirmed' {'CS2 did not exit; no task was forced to end'}
        'cs2_ended' {'CS2 task ended'}
        'cs2_target_changed' {'prior CS2 instance not available; no task ended'}
        'cs2_target_unverified' {'could not verify one Steam CS2 process'}
        'cs2_access_denied' {'Windows denied access'}
        'shutdown_requested' {'normal shutdown requested; PC off not confirmed'}
        'shutdown_unconfirmed' {'shutdown acceptance unknown; do not replay'}
        'shutdown_rejected' {'Windows did not accept normal shutdown'}
        'shutdown_cs2_unverified' {'CS2 status could not be verified; no shutdown requested'}
        'completed' {'completed'}
        'partial' {'partially completed'}
        'skipped' {'skipped'}
        'interrupted' {'interrupted; check the PC before retrying'}
        'failed' {'failed'}
        'managed_launcher_unverified' {'verified launcher unavailable; no fallback used'}
        'configured_launcher_missing' {'configured launcher unavailable'}
        'settings_dialog_failed' {'settings dialog could not open'}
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

function Test-HomeRemoteLauncherPath([string]$Path,[switch]$Advanced,[switch]$DoAll) {
    if(-not (Test-HomeRemoteLauncherName $Path)){return $false}
    try{
        $file=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 4MB){return $false}
        $header=@(Get-Content -LiteralPath $file.FullName -TotalCount 32 -ErrorAction Stop)
        return ($header -ccontains '@echo off' -and $header -ccontains '# POWERSHELL_GUI' -and
                $header -ccontains '# CAFE_HOME_REMOTE_V1' -and
                (-not $Advanced -or $header -ccontains '# CAFE_HOME_REMOTE_PLAY_V2') -and
                (-not $DoAll -or $header -ccontains '# CAFE_HOME_REMOTE_DO_ALL_V1') -and
                [bool]($header -cmatch '^# CAFE_RELEASE=\d{4}\.\d+\.\d+\.\d+$'))
    }catch{return $false}
}

function Get-HomeRemoteConfiguredLauncher {
    try {
        $launcher=[string](Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).launcher
        if(Test-HomeRemoteLauncherPath $launcher){return $launcher}
    }catch{}
}

function Get-HomeTraySettingsLauncher($Managed) {
    # Managed agents must use their held verified release, not the obsolete
    # portable BAT path retained in the pairing record. Never fall back when
    # the managed proof is unavailable or has changed.
    if($Managed){
        if((Test-HomeManagedDispatch $Managed -VerifyRelease) -and
           (Test-HomeRemoteLauncherPath ([string]$Managed.Launcher))){return [string]$Managed.Launcher}
        return
    }
    return (Get-HomeRemoteConfiguredLauncher)
}

function Test-HomeAgentCS2Session {
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$session=$self.SessionId}finally{$self.Dispose()}
    foreach($process in @(Get-Process -Name cs2 -ErrorAction SilentlyContinue)){
        try{if(-not $process.HasExited -and $process.SessionId -eq $session){return $true}}catch{}
    }
    return $false
}

function Test-HomeUnlockedDesktop {
    # WTS active alone includes locked sessions; require the current Default input desktop too.
    if(-not [Environment]::UserInteractive){return $false}
    try{
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        try{$session=$proc.SessionId}finally{$proc.Dispose()}
        if($session -eq 0){return $false}
        if(-not ('CafeHomeDesktopGate' -as [type])){
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeHomeDesktopGate {
    [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode)]
    private static extern bool WTSQuerySessionInformation(IntPtr server,int session,int info,out IntPtr data,out int size);
    [DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr data);
    [DllImport("user32.dll")] private static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
    [DllImport("user32.dll")] private static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    private static extern bool GetUserObjectInformation(IntPtr obj,int index,StringBuilder text,int length,out int needed);
    public static bool IsActive(int session) {
        IntPtr data;
        int size;
        if(!WTSQuerySessionInformation(IntPtr.Zero,session,8,out data,out size) || data==IntPtr.Zero) return false;
        try { if(size<4 || Marshal.ReadInt32(data)!=0) return false; }
        finally { WTSFreeMemory(data); }
        IntPtr desktop=OpenInputDesktop(0,false,1);
        if(desktop==IntPtr.Zero) return false;
        try {
            var text=new StringBuilder(128);
            int needed;
            return GetUserObjectInformation(desktop,2,text,text.Capacity*2,out needed) &&
                String.Equals(text.ToString(),"Default",StringComparison.OrdinalIgnoreCase);
        } finally { CloseDesktop(desktop); }
    }
}
'@ -ErrorAction Stop
        }
        return [CafeHomeDesktopGate]::IsActive($session)
    }catch{return $false}
}

function Test-HomeAdvancedJob($Job) {
    if($null -eq $Job -or $Job.id -isnot [string] -or
       $Job.id -cnotmatch '^[A-Za-z0-9_-]{43}$' -or
       $Job.action -isnot [string] -or $Job.action -cnotin $actionsAdvanced){return $false}
    if($Job.action -ceq 'rdyrepeek'){return ($null -eq $Job.profile -and $null -eq $Job.revision)}
    return ($Job.profile -is [string] -and $Job.profile -cmatch '^(FabMode|ArliMode|BrileMode|ArmlMode|OliMode|Provmode)$' -and
            ($Job.revision -is [int] -or $Job.revision -is [long]) -and $Job.revision -ge 1 -and $Job.revision -le 999999999)
}

# BEGIN SHARED STEAM PRIMARY LOOKUP (keep identical in cafe.bat and HomeRemote.ps1)
function Test-CafeSteamFastPath([string]$Path) {
    # Only probe normal fixed-drive Steam executables in the long-running
    # runspace. Leave unusual installs to the existing timeout-bounded worker.
    if($Path -notmatch '^[A-Za-z]:[\\/].+[\\/]steam\.exe\z'){return $false}
    try{
        $full=[IO.Path]::GetFullPath($Path)
        if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))).DriveType -ne [IO.DriveType]::Fixed){return $false}
        # Check ancestors from the root before touching the target; a junction
        # can lead to a slow or unavailable volume despite a fixed drive letter.
        $root=[IO.Path]::GetPathRoot($full)
        $parent=$root
        $parts=@($full.Substring($root.Length).Split([char]92))
        for($i=0;$i -lt $parts.Count-1;$i++){
            $parent=[IO.Path]::Combine($parent,$parts[$i])
            $item=Get-Item -LiteralPath $parent -Force -ErrorAction Stop
            if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){return $false}
        }
        $file=Get-Item -LiteralPath $full -Force -ErrorAction Stop
        if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){return $false}
        return $true
    }catch{return $false}
}

function Get-CafeSteamPrimaryCandidates {
    param([switch]$LocalOnly)
    $candidates=New-Object 'System.Collections.Generic.List[string]'
    # Prefer the client whose ActiveProcess registry value supplied the user ID.
    # This avoids pairing an active account with another stale Steam install.
    try{
        foreach($process in @(Get-Process -Name 'steam' -ErrorAction Stop)){
            if($LocalOnly){
                if(Test-CafeSteamFastPath $process.Path){return $process.Path}
            }elseif($process.Path -and (Test-Path -LiteralPath $process.Path -PathType Leaf)){$candidates.Add($process.Path)}
        }
    }catch{}
    foreach($key in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')){
        try{
            $props=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach($name in @('SteamExe','SteamPath','InstallPath')){
                $value=[string]$props.$name
                if([string]::IsNullOrWhiteSpace($value)){continue}
                if($name -eq 'SteamExe'){$candidate=$value}
                elseif($LocalOnly){$candidate=[IO.Path]::Combine($value,'steam.exe')}
                else{$candidate=Join-Path $value 'steam.exe'}
                if($LocalOnly){
                    if(Test-CafeSteamFastPath $candidate){return $candidate}
                }elseif(Test-Path -LiteralPath $candidate -PathType Leaf){$candidates.Add($candidate)}
            }
        }catch{}
    }
    foreach($candidate in @(
        "${env:ProgramFiles(x86)}\Steam\steam.exe",
        "$env:ProgramFiles\Steam\steam.exe",
        "$env:LOCALAPPDATA\Steam\steam.exe"
    )){
        if($LocalOnly){
            if(Test-CafeSteamFastPath $candidate){return $candidate}
        }elseif($candidate){$candidates.Add($candidate)}
    }
    return $candidates.ToArray()
}

# END SHARED STEAM PRIMARY LOOKUP

function Initialize-HomeCS2ProcessApi {
    if('CafeHomeCS2Process' -as [type]){return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public sealed class CafeHomeCS2Process : IDisposable {
    const uint QueryAndWait = 0x00101000; // SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION
    const uint WaitTimeout = 258;
    const uint ErrorAccessDenied = 5;
    readonly SafeProcessHandle process;
    public uint Id { get; private set; }
    public uint Session { get; private set; }
    public string Image { get; private set; }

    [DllImport("kernel32.dll", SetLastError=true)]
    static extern SafeProcessHandle OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool ProcessIdToSessionId(uint pid, out uint session);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
    static extern bool QueryFullProcessImageNameW(SafeProcessHandle process, uint flags, StringBuilder image, ref uint size);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern uint WaitForSingleObject(SafeProcessHandle process, uint milliseconds);
    [DllImport("KernelBase.dll", ExactSpelling=true)]
    static extern bool CompareObjectHandles(SafeProcessHandle first, SafeProcessHandle second);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool TerminateProcess(SafeProcessHandle process, uint exitCode);
    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll")]
    static extern bool IsWindowEnabled(IntPtr window);
    [DllImport("user32.dll", SetLastError=true, ExactSpelling=true)]
    static extern bool PostMessageW(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);

    public CafeHomeCS2Process(uint pid) {
        process = OpenProcess(QueryAndWait, false, pid);
        try {
            if (process.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            // The open handle keeps this PID from being recycled, even if it exits.
            uint session;
            if (!ProcessIdToSessionId(pid, out session)) throw new Win32Exception(Marshal.GetLastWin32Error());
            var image = new StringBuilder(32768);
            uint size = (uint)image.Capacity;
            if (!QueryFullProcessImageNameW(process, 0, image, ref size)) throw new Win32Exception(Marshal.GetLastWin32Error());
            Id = pid;
            Session = session;
            Image = image.ToString();
        } catch { process.Dispose(); throw; }
    }

    public bool WaitForExit(uint milliseconds) {
        uint answer = WaitForSingleObject(process, milliseconds);
        if (answer == 0) return true;
        if (answer == WaitTimeout) return false;
        throw new Win32Exception(Marshal.GetLastWin32Error());
    }

    public void RequestClose() {
        if (WaitForExit(0)) return;
        IntPtr window;
        try {
            using (var view = Process.GetProcessById((int)Id)) window = view.MainWindowHandle;
        } catch (ArgumentException) {
            if (WaitForExit(0)) return;
            throw;
        }
        uint owner;
        if (window == IntPtr.Zero || !IsWindowEnabled(window) ||
            GetWindowThreadProcessId(window, out owner) == 0 || owner != Id || WaitForExit(0)) return;
        if (!PostMessageW(window, 0x0010, IntPtr.Zero, IntPtr.Zero) &&
            Marshal.GetLastWin32Error() == ErrorAccessDenied) throw new Win32Exception(5);
    }

    public bool EndSameProcess() {
        if (WaitForExit(0)) return false;
        using (var target = OpenProcess(1, false, Id)) { // PROCESS_TERMINATE only
            if (target.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            if (!CompareObjectHandles(process, target) || WaitForExit(0)) return false;
            // The least-privilege handle is the already verified object, not a fresh name lookup.
            if (!TerminateProcess(target, 1)) throw new Win32Exception(Marshal.GetLastWin32Error());
            return true;
        }
    }

    public void Dispose() { process.Dispose(); }
}
'@ -ErrorAction Stop
}

function Test-HomeCS2FixedFile([string]$Path) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>"/|?*]+\z'){return $false}
    try{
        $full=[IO.Path]::GetFullPath($Path)
        if($full -ine $Path){return $false}
        $root=[IO.Path]::GetPathRoot($full)
        if(([IO.DriveInfo]::new($root)).DriveType -ne [IO.DriveType]::Fixed){return $false}
        $current=$root
        $nodes=$full.Substring($root.Length).Split([char]92)
        for($i=0;$i -lt $nodes.Length;$i++){
            $current=[IO.Path]::Combine($current,$nodes[$i])
            $isParent=$i -lt $nodes.Length-1
            $attributes=[IO.File]::GetAttributes($current)
            if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
                ([bool]($attributes -band [IO.FileAttributes]::Directory) -ne $isParent)){return $false}
        }
        return $true
    }catch{return $false}
}

function Read-HomeCS2SteamMetadata([string]$Path,[int]$Limit) {
    if(-not (Test-HomeCS2FixedFile $Path)){return}
    $stream=$null
    try{
        $stream=[IO.File]::OpenRead($Path)
        if($stream.Length -lt 1 -or $stream.Length -gt $Limit){return}
        $reader=[IO.StreamReader]::new($stream)
        try{return $reader.ReadToEnd()}finally{$reader.Dispose()}
    }catch{}
    finally{if($stream){$stream.Dispose()}}
}

function Test-HomeCS2SteamImage([string]$Image) {
    $capture=[regex]::Match($Image,'(?i)\A([A-Za-z]:(?:\\[^\\]+)*)\\steamapps\\common\\([A-Za-z0-9 _.-]{1,120})\\game\\bin\\win64\\cs2\.exe\z')
    if(-not $capture.Success -or -not (Test-HomeCS2FixedFile $Image)){return $false}
    # Take the exact library from the process image, not a first-match file search.
    $library=$capture.Groups[1].Value
    $folder=$capture.Groups[2].Value
    if($folder -in @('.','..') -or $folder -ne $folder.TrimEnd([char[]]@(' ','.'))){return $false}
    if($library -match '^[A-Za-z]:$'){$library+='\'}
    $steam=Get-CafeSteamPrimaryCandidates -LocalOnly
    if(-not $steam -or $steam -isnot [string]){return $false}
    $primary=[IO.Path]::GetDirectoryName($steam)
    if($primary.TrimEnd([char]92) -ine $library.TrimEnd([char]92)){
        $vdf=Read-HomeCS2SteamMetadata ([IO.Path]::Combine($primary,'steamapps\libraryfolders.vdf')) 262144
        if(-not $vdf){return $false}
        $listed=$false
        foreach($entry in [regex]::Matches($vdf,'(?im)^\s*"(?:path|\d+)"\s+"([^"\r\n]+)"')){
            $candidate=$entry.Groups[1].Value.Replace('\\','\').Replace('/','\').TrimEnd([char]92)
            if($candidate -ieq $library.TrimEnd([char]92)){$listed=$true;break}
        }
        if(-not $listed){return $false}
    }
    $manifest=Read-HomeCS2SteamMetadata ([IO.Path]::Combine($library,'steamapps\appmanifest_730.acf')) 262144
    if(-not $manifest){return $false}
    $ids=[regex]::Matches($manifest,'(?im)^\s*"appid"\s+"(\d+)"\s*$')
    $installs=[regex]::Matches($manifest,'(?im)^\s*"installdir"\s+"([^"\r\n]+)"\s*$')
    return ($ids.Count -eq 1 -and $ids[0].Groups[1].Value -ceq '730' -and
            $installs.Count -eq 1 -and $installs[0].Groups[1].Value -ieq $folder)
}

function Get-HomeCS2SessionId {
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{return $self.SessionId}finally{$self.Dispose()}
}

function Get-HomeCS2SessionProcessIds([uint32]$Session) {
    $candidates=[Diagnostics.Process]::GetProcessesByName('cs2')
    try{
        foreach($candidate in $candidates){
            if(-not $candidate.HasExited -and $candidate.SessionId -eq $Session){[uint32]$candidate.Id}
        }
    }finally{foreach($candidate in $candidates){$candidate.Dispose()}}
}

function Open-HomeCS2SessionProcess([uint32]$Id) {
    Initialize-HomeCS2ProcessApi
    return [CafeHomeCS2Process]::new($Id)
}

function Clear-HomeCS2ForceTarget($Force) {
    if($Force['Target']){$Force['Target'].Dispose()}
    $Force.Clear()
}

function Test-HomeCS2SessionJob($Job) {
    if($Job.id -isnot [string] -or $Job.id -cnotmatch '\A[A-Za-z0-9_-]{43}\z' -or
       $null -ne $Job.profile -or $null -ne $Job.revision){return $false}
    $names=if($Job -is [Collections.IDictionary]){$Job.Keys}else{$Job.PSObject.Properties.Name}
    if(@($names | Where-Object {$_ -cnotin @('id','action','profile','revision','close_id')}).Count){return $false}
    $closeId=if($Job -is [Collections.IDictionary]){
        if($Job.Contains('close_id')){$Job['close_id']}
    }else{
        $prop=$Job.PSObject.Properties['close_id']
        if($prop){$prop.Value}
    }
    if($Job.action -ceq 'end-cs2'){
        return ($closeId -is [string] -and $closeId -cmatch '\A[A-Za-z0-9_-]{43}\z' -and $closeId -cne $Job.id)
    }
    return ($Job.action -cin @('close-cs2','shutdown-pc') -and 'close_id' -cnotin $names)
}

function Get-HomeShutdownCS2State {
    try{
        $games=@([Diagnostics.Process]::GetProcessesByName('cs2'))
        try{
            # Any CS2 process in any session blocks a system-wide shutdown.
            if($games.Count){return 'running'}
            return 'closed'
        }finally{foreach($game in $games){$game.Dispose()}}
    }catch{return 'unknown'}
}

function Invoke-HomeNormalShutdown {
    # Fixed local Windows executable and arguments. /t 0 is essential:
    # a positive shutdown.exe timeout implies /f. No force or elevation.
    $exe=Join-Path ([Environment]::SystemDirectory) 'shutdown.exe'
    $process=Start-Process -FilePath $exe -ArgumentList @('/s','/t','0') -WindowStyle Hidden -PassThru -ErrorAction Stop
    try{
        if(-not $process.WaitForExit(5000)){return 'shutdown_unconfirmed'}
        if($process.ExitCode -eq 0){return 'shutdown_requested'}
        return 'shutdown_rejected'
    }finally{$process.Dispose()}
}

function Start-HomeShutdownAction($Job,$Config,$State,$Attempted) {
    if(-not (Test-HomeCS2SessionJob $Job) -or $Job.action -cne 'shutdown-pc'){return 'failed'}
    # The backend claims each job exactly once. Also suppress a repeated job
    # within this worker even if its receipt was lost. No restart/retry path
    # invokes the shutdown executable a second time for this claim.
    if(-not $Attempted.Add($Job.id)){return 'shutdown_unconfirmed'}
    try{
        $fresh=Read-HomeConfig
        if($State.Paused -or $State.Quitting -or -not (Test-HomeMode) -or
           -not (Test-HomeUnlockedDesktop) -or $fresh.Origin -cne $Config.Origin -or
           $fresh.Token -cne $Config.Token -or 'shutdown-pc' -cnotin $fresh.Allowed){
            return 'not_ready'
        }
        $game=Get-HomeShutdownCS2State
        if($game -ceq 'running'){return 'blocked_cs2'}
        if($game -cne 'closed'){return 'shutdown_cs2_unverified'}
        try{return Invoke-HomeNormalShutdown}catch{return 'shutdown_unconfirmed'}
    }catch{return 'not_ready'}
}

function Start-HomeCS2SessionAction($Job,$Config,$State,$Force) {
    $target=$null
    $confirmationAge=$null
    $forceAction=$Job.action -ceq 'end-cs2'
    if($Job.action -cnotin @('close-cs2','end-cs2') -or -not (Test-HomeCS2SessionJob $Job)){return 'failed'}
    try{
        # Force authorization is single-use, local, and never survives a restart.
        if($forceAction){
            if(-not $Force['Target'] -or $Force.Job -cne $Job.close_id -or $Force.Origin -cne $Config.Origin -or
               $Force.Token -cne $Config.Token -or $Force.Age.ElapsedMilliseconds -ge 60000){return 'cs2_target_changed'}
            $target=$Force['Target']
            $confirmationAge=$Force.Age
            $Force.Clear()
        }else{Clear-HomeCS2ForceTarget $Force}

        if($State.Paused -or $State.Quitting -or -not (Test-HomeMode) -or -not (Test-HomeUnlockedDesktop)){
            return 'not_ready'
        }
        $session=Get-HomeCS2SessionId
        $gameIds=@(Get-HomeCS2SessionProcessIds $session)
        if($forceAction){
            if($target.WaitForExit(0) -or $gameIds.Count -ne 1 -or $gameIds[0] -ne $target.Id){
                return 'cs2_target_changed'
            }
        }else{
            if(-not $gameIds.Count){return 'cs2_already_closed'}
            if($gameIds.Count -ne 1){return 'cs2_target_unverified'}
            $target=Open-HomeCS2SessionProcess $gameIds[0]
        }
        if($target.Session -ne $session -or -not (Test-HomeCS2SteamImage $target.Image)){
            return 'cs2_target_unverified'
        }
        # Local permissions/desktop may have changed during metadata validation.
        $fresh=Read-HomeConfig
        if($State.Paused -or $State.Quitting -or -not (Test-HomeMode) -or -not (Test-HomeUnlockedDesktop) -or
           $fresh.Token -cne $Config.Token -or $fresh.Origin -cne $Config.Origin -or
           $Job.action -cnotin $fresh.Allowed -or ($forceAction -and 'close-cs2' -cnotin $fresh.Allowed)){
            return 'not_ready'
        }
        if($forceAction){
            if($confirmationAge.ElapsedMilliseconds -ge 60000 -or -not $target.EndSameProcess()){
                return 'cs2_target_changed'
            }
            if($target.WaitForExit(6000)){return 'cs2_ended'}
            return 'failed'
        }
        $target.RequestClose()
        if($target.WaitForExit(6000)){return 'cs2_closed'}
        $Force['Target']=$target
        $Force.Job=$Job.id
        $Force.Origin=$Config.Origin
        $Force.Token=$Config.Token
        $Force.Age=[Diagnostics.Stopwatch]::StartNew()
        $target=$null
        return 'cs2_close_unconfirmed'
    }catch{
        $errorDetail=$_.Exception
        while($errorDetail){
            if($errorDetail -is [ComponentModel.Win32Exception] -and $errorDetail.NativeErrorCode -eq 5){
                return 'cs2_access_denied'
            }
            $errorDetail=$errorDetail.InnerException
        }
        return 'failed'
    }finally{if($target){$target.Dispose()}}
}

function Invoke-HomeSteamFastPath([string]$Action) {
    if($Action -cnotin @('open-steam','detect-pc')){return}
    if($Action -ceq 'open-steam' -and (Test-HomeAgentCS2Session)){return 'blocked_cs2'}
    $steam=Get-CafeSteamPrimaryCandidates -LocalOnly
    if(-not $steam){return} # Existing bounded worker covers unusual discovery.
    if($Action -ceq 'detect-pc'){return 'detected_steam'}
    # CS2 may have started while Steam was being located.
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){return 'not_ready'}
    if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
    # Do not retry through the worker after an uncertain launch.
    try{Start-Process -FilePath $steam -ErrorAction Stop;return 'launch_requested'}catch{return 'failed'}
}

function Start-HomeVerifiedNvidiaPanel {
    # Open only. Locate a fixed NVIDIA executable or the exact Store app, not
    # a similarly named Start entry and never a command supplied by a job.
    if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
    if(-not (Test-HomeUnlockedDesktop)){return 'not_ready'}
    $windows=[Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
    $system=[Environment]::SystemDirectory
    $file=$null
    $arguments=$null
    foreach($folder in @(
        [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    )){
        if(-not $folder){continue}
        $candidate=Join-Path $folder 'NVIDIA Corporation\Control Panel Client\nvcplui.exe'
        if(Test-HomeManagedSafeItem $candidate){$file=$candidate;break}
    }
    if(-not $file -and $system){
        $candidate=Join-Path $system 'nvcplui.exe'
        if(Test-HomeManagedSafeItem $candidate){$file=$candidate}
    }
    if(-not $file -and $windows){
        $appId='NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIACorp.NVIDIAControlPanel'
        try{$apps=@(Get-StartApps -ErrorAction Stop|Where-Object {$_.AppID -ceq $appId})}catch{$apps=@()}
        $explorer=Join-Path $windows 'explorer.exe'
        if($apps.Count -eq 1 -and (Test-HomeManagedSafeItem $explorer)){
            $file=$explorer
            $arguments='shell:AppsFolder\'+$appId
        }
    }
    if(-not $file){return 'not_found'}
    # Recheck after discovery, before doing anything that steals focus.
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf) -or
       (Test-Path -LiteralPath $revokePending) -or -not (Test-HomeUnlockedDesktop)){return 'not_ready'}
    if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
    try{
        if($arguments){Start-Process -FilePath $file -ArgumentList $arguments -ErrorAction Stop}
        else{Start-Process -FilePath $file -ErrorAction Stop}
        return 'launch_requested'
    }catch{return 'failed'} # No second attempt after an uncertain launch.
}
function Test-HomeGitHubLauncherFence($Managed,$ActivityFence) {
    try{
        return ($ActivityFence -is [IO.FileStream] -and $ActivityFence.CanWrite -and
            $ActivityFence.Name -ieq (Join-Path $Managed.Root 'activity.lock') -and
            -not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -and (Test-HomeGitHubAgentDispatch $Managed -VerifyRelease))
    }catch{return $false}
}

function Start-HomeGitHubOpenCafe($Managed,$ActivityFence) {
    # Supply only the current pairing file identity, never its credential.
    $settingsPair=Get-HomeManagedFileDigest $configPath
    try{$before=Read-HomeConfig}catch{return 'not_ready'}
    if($settingsPair -and (Get-HomeManagedFileDigest $configPath) -cne $settingsPair){$settingsPair=$null}
    if('open-cafe' -cnotin $before.Allowed){return 'not_ready'}
    if(-not (Test-HomeGitHubLauncherFence $Managed $ActivityFence) -or -not (Test-HomeUnlockedDesktop)){return 'not_ready'}
    if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
    $runner=@'
$ErrorActionPreference='Stop'
$__CafeTrayHeldDesktop=$null
$__CafeTrayHeldLauncher=$null
try{
    $root=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CafeLauncher'
    $version=$env:CAFE_HOME_MANAGED_VERSION
    $pin=$env:CAFE_HOME_MANAGED_LAUNCHER_SHA
    if($version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or $pin -cnotmatch '\A[a-f0-9]{64}\z'){exit 4}
    $path=Join-Path $root ('GitHubRuntimeIntake\Home\cafe-home-runtime-'+$version+'\cafe.bat')
    $managed=Join-Path $root 'Managed'
    $lock=Join-Path $managed 'desktop-session.lock'
    foreach($candidate in @($path,$lock)){
        for($p=$candidate;$p;$p=[IO.Path]::GetDirectoryName($p)){
            try{
                if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){exit 4}
            }catch [IO.FileNotFoundException]{if($p -ine $lock){exit 4}}
        }
    }
    $__CafeTrayHeldDesktop=[IO.FileStream]::new($lock,'OpenOrCreate','ReadWrite','None')
    foreach($guard in @('desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
        try{$null=[IO.File]::GetAttributes((Join-Path $managed $guard));exit 4}catch [IO.FileNotFoundException]{}
    }
    $__CafeTrayHeldLauncher=[IO.FileStream]::new($path,'Open','Read','Read')
    if($__CafeTrayHeldLauncher.Length -lt 1 -or $__CafeTrayHeldLauncher.Length -gt 4MB){exit 4}
    $reader=[IO.BinaryReader]::new($__CafeTrayHeldLauncher,[Text.Encoding]::UTF8,$true)
    try{$bytes=$reader.ReadBytes([int]$__CafeTrayHeldLauncher.Length)}finally{$reader.Dispose()}
    if($bytes.Length -ne $__CafeTrayHeldLauncher.Length){exit 4}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    if($actual -cne $pin){exit 4}
    $lines=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) -split '\r\n'
    $i=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
    if($i -lt 1 -or $i -ge 32 -or $i -ge $lines.Length-1){exit 4}
    $payload=[scriptblock]::Create(($lines[($i+1)..($lines.Length-1)] -join [Environment]::NewLine))
    # The payload will own this child scope. Refuse direct collisions with
    # the wrapper's two private leases before issuing a launch witness.
    if($payload.Ast.Find({param($n) $n -is [Management.Automation.Language.VariableExpressionAst] -and $n.VariablePath.UserPath -imatch '(?:^|:)__CafeTrayHeld(?:Desktop|Launcher)$'},$true)){exit 4}
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$session=$self.SessionId}finally{$self.Dispose()}
    if($session -eq 0 -or -not [Environment]::UserInteractive){exit 4}
    [Console]::Out.WriteLine('VERIFIED-LAUNCH')
    [Console]::Out.Flush()
    # No acknowledgement, timeout or lost agent may commit a late launch.
    $inputPipe=[Console]::OpenStandardInput()
    $go=$inputPipe.ReadByte()
    if($go -eq 0xef){
        if($inputPipe.ReadByte() -ne 0xbb -or $inputPipe.ReadByte() -ne 0xbf){exit 4}
        $go=$inputPipe.ReadByte()
    }elseif($go -eq 0xff -or $go -eq 0xfe){
        if($inputPipe.ReadByte() -ne (0x1fd-$go)){exit 4}
        $go=$inputPipe.ReadByte()
    }
    if($go -ne 0x43){exit 4}
    foreach($game in @(Get-Process cs2 -ErrorAction SilentlyContinue)){
        try{if(-not $game.HasExited -and $game.SessionId -eq $session){exit 4}}finally{$game.Dispose()}
    }
    # Only the held GitHub Home launcher opens Starter maintenance. This
    # process-local guard is not added to portable or shared launchers.
    # Close over the held handles before running user-interface functions;
    # a nested handler's similarly named locals are not launch evidence.
    $settingsGate={
        return ($__CafeTrayHeldLauncher -is [IO.FileStream] -and $__CafeTrayHeldLauncher.CanRead -and -not $__CafeTrayHeldLauncher.CanWrite -and
            $__CafeTrayHeldLauncher.Name -ieq $path -and $__CafeTrayHeldDesktop -is [IO.FileStream] -and $__CafeTrayHeldDesktop.CanWrite -and
            $__CafeTrayHeldDesktop.Name -ieq $lock -and $env:CAFE_SCRIPT -ieq $path -and $env:CAFE_MANAGED_LAUNCH -ceq '1' -and
            [Environment]::UserInteractive -and [Threading.Thread]::CurrentThread.ApartmentState -eq 'STA' -and
            $session -ne 0)
    }.GetNewClosure()
    Set-Item -LiteralPath Function:Test-CafeGitHubHomeSettingsLaunch -Value $settingsGate
    $currentPair=$env:CAFE_HOME_SETTINGS_PAIR_SHA
    $currentOrigin=$env:CAFE_HOME_SETTINGS_PAIR_ORIGIN
    [Environment]::SetEnvironmentVariable('CAFE_HOME_SETTINGS_PAIR_SHA',$null,'Process')
    [Environment]::SetEnvironmentVariable('CAFE_HOME_SETTINGS_PAIR_ORIGIN',$null,'Process')
    $settingsPairContext={
        if((& $settingsGate) -and $currentPair -cmatch '\A[a-f0-9]{64}\z' -and $currentOrigin){
            return @{PairTag=$currentPair;Origin=$currentOrigin}
        }
    }.GetNewClosure()
    Set-Item -LiteralPath Function:Get-CafeGitHubHomeSettingsPair -Value $settingsPairContext
    $env:CAFE_SCRIPT=$path
    $env:CAFE_MANAGED_LAUNCH='1'
    # The verified payload owns this disposable child process's script
    # scope, as in the normal desktop entry. A nested call scope hides
    # dashboard functions from WinForms GetNewClosure callbacks.
    # The exclusively held launch/desktop handles have dedicated names
    # and the Settings closures already captured their exact objects.
    . $payload | Out-Null
}catch{exit 4}
finally{if($__CafeTrayHeldLauncher){$__CafeTrayHeldLauncher.Dispose()};if($__CafeTrayHeldDesktop){$__CafeTrayHeldDesktop.Dispose()}}
'@
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=$psExe
    $start.Arguments='-NoProfile -STA -NonInteractive -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($runner))
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardInput=$true
    foreach($key in @($start.EnvironmentVariables.Keys)){if($key -like 'CAFE_*'){$start.EnvironmentVariables.Remove($key)}}
    $start.EnvironmentVariables['CAFE_HOME_MANAGED_VERSION']=$Managed.Version
    $start.EnvironmentVariables['CAFE_HOME_MANAGED_LAUNCHER_SHA']=$Managed.LauncherSha256
    if($settingsPair -cmatch '\A[a-f0-9]{64}\z'){
        $start.EnvironmentVariables['CAFE_HOME_SETTINGS_PAIR_SHA']=$settingsPair
        $start.EnvironmentVariables['CAFE_HOME_SETTINGS_PAIR_ORIGIN']=$before.Origin
    }
    $child=$null
    try{
        $child=[Diagnostics.Process]::Start($start)
        if(-not $child){return 'failed'}
        $reply=$child.StandardOutput.ReadLineAsync()
        if(-not $reply.Wait(5000) -or $reply.Result -cne 'VERIFIED-LAUNCH'){return 'not_ready'}
        if(-not (Test-HomeGitHubLauncherFence $Managed $ActivityFence) -or -not (Test-HomeUnlockedDesktop)){return 'not_ready'}
        if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
        $live=Read-HomeConfig
        if($live.Token -cne $before.Token -or $live.Origin -cne $before.Origin -or
           'open-cafe' -cnotin $live.Allowed -or
           ($settingsPair -and (Get-HomeManagedFileDigest $configPath) -cne $settingsPair)){return 'not_ready'}
        $child.StandardInput.BaseStream.WriteByte(0x43)
        $child.StandardInput.BaseStream.Flush()
        return 'launch_requested'
    }catch{return 'failed'}
    finally{
        if($child){
            try{$child.StandardInput.Close()}catch{}
            $child.Dispose()
        }
    }
}

function Start-HomeAction([string]$Action,[string]$Launcher,$Managed,$ActivityFence,[string]$JobId) {
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){return 'not_ready'}
    if($Action -cnotin @('open-cafe','open-steam','open-nvidia','detect-pc')){return 'failed'}
    if($Managed -and $Managed['GitHubStartupOnly']){
        # Fixed in-process actions must never fall back to an unbound launcher.
        if($Action -ceq 'open-cafe'){return (Start-HomeGitHubOpenCafe $Managed $ActivityFence)}
        if($Action -cnotin @('open-steam','detect-pc','open-nvidia') -or -not $ActivityFence -or -not $ActivityFence.CanWrite){return 'not_ready'}
        if($Action -ceq 'open-nvidia'){return (Start-HomeVerifiedNvidiaPanel)}
        $fast=Invoke-HomeSteamFastPath $Action
        if($fast){return $fast}
        # Local-only discovery isn't conclusive when the path is unusual.
        return 'not_ready'
    }
    if(-not (Test-HomeRemoteLauncherPath $Launcher)){return 'not_ready'}
    # Also protect paired PCs whose saved launcher still points at a pre-guard build.
    if($Action -ceq 'open-nvidia' -and (Test-HomeAgentCS2Session)){return 'blocked_cs2'}
    if($Action -cin @('open-steam','detect-pc')){
        $fast=Invoke-HomeSteamFastPath $Action
        if($fast){return $fast}
    }
    if($Action -ceq 'open-cafe'){
        if($Managed){return (Start-HomeManagedOpenCafe $Managed $ActivityFence $JobId)}
        # Unlike a status check, opening the local Cafe window can steal game focus.
        if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
        try{Start-Process -FilePath $Launcher;return 'launch_requested'}catch{return 'failed'}
    }
    # The launcher path is chosen locally at pairing, not supplied in a request.
    # Execute its existing PowerShell entry point in a non-elevated worker.
    $loader=@'
$ErrorActionPreference='Stop'
try{
    # Managed workers already hold the activity fence and use the embedded
    # action entry, not CMD / the desktop resolver. Verify the same signed
    # launcher bytes we will actually execute before entering that payload.
    if($env:CAFE_HOME_MANAGED_VERSION -or $env:CAFE_HOME_MANAGED_NONCE -or $env:CAFE_HOME_MANAGED_AGENT_PID){
        if($env:CAFE_HOME_MANAGED_LAUNCHER_SHA -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing signed launcher digest.'}
        $f=[IO.FileStream]::new($env:CAFE_SCRIPT,'Open','Read','Read')
        try{
            if($f.Length -lt 1 -or $f.Length -gt 4MB){throw 'Invalid launcher size.'}
            $bytes=[byte[]]::new([int]$f.Length)
            for($offset=0;$offset -lt $bytes.Length;){
                $read=$f.Read($bytes,$offset,$bytes.Length-$offset)
                if($read -le 0){throw 'Truncated launcher.'}
                $offset+=$read
            }
            if($f.ReadByte() -ne -1){throw 'Launcher size changed.'}
        }finally{$f.Dispose()}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($actual -cne $env:CAFE_HOME_MANAGED_LAUNCHER_SHA){throw 'Launcher digest changed.'}
        $source=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) -split '\r\n'
    }else{$source=[IO.File]::ReadAllLines($env:CAFE_SCRIPT)}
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
        if($key -like 'CAFE_WEB_*' -or $key -like 'CAFE_HOME_*' -or $key -eq 'CAFE_RESTART_SIGNAL'){$start.EnvironmentVariables.Remove($key)}
    }
    $start.EnvironmentVariables['CAFE_SCRIPT']=$Launcher
    $start.EnvironmentVariables['CAFE_HOME_ACTION']=$Action
    if($Managed){Set-HomeManagedWorkerEnvironment $start $Managed}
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

function Read-HomeDoAllDetail([string]$ProgressPath,[int]$Stage) {
    if($Stage -notin @(0,1)){return}
    $stream=$null
    try{
        $stream=[IO.File]::OpenRead($ProgressPath+'.detail')
        $length=$stream.Length
        if($length -lt 1 -or $length -gt 32){return}
        $bytes=[byte[]]::new([int]$length)
        if($stream.Read($bytes,0,$bytes.Length) -ne $bytes.Length -or $stream.ReadByte() -ne -1){return}
        $detail=[Text.Encoding]::ASCII.GetString($bytes)
        $allowed=if($Stage -eq 0){@('opening_steam','steam_started','steam_ready','steam_already_running','steam_ready_after_launch')}
                 else{@('waiting_faceit','waiting_faceit_ac')}
        if($detail -cin $allowed){return $detail}
    }catch{}
    finally{if($stream){$stream.Dispose()}}
}

function Start-HomeAdvancedAction($Job,[string]$Launcher,$Config,[ref]$ResultReason,$Managed,[ref]$ResultSteps,$ActivityFence) {
    if(-not (Test-HomeAdvancedJob $Job)){return 'failed'}
    if($Managed -and $Managed['GitHubStartupOnly'] -and
       ($Job.action -cnotin @('apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all') -or $Launcher -ine $Managed.Launcher -or
        -not (Test-HomeGitHubLauncherFence $Managed $ActivityFence))){return 'not_ready'}
    if($Job.action -ceq 'do-all' -and -not (Test-HomeRemoteLauncherPath $Launcher -DoAll)){return 'not_ready'}
    if(-not (Test-HomeMode) -or -not (Test-HomeRemoteLauncherPath $Launcher -Advanced) -or
       -not (Test-HomeUnlockedDesktop)){return 'not_ready'}
    if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
    # The child receives only a canonical profile tuple and locally chosen launcher.
    # Outcome is communicated by fixed exit codes, not stdout, JSON paths, or credentials.
    $loader=@'
$ErrorActionPreference='Stop'
try{
    # Managed workers already hold the activity fence and use the embedded
    # action entry, not CMD / the desktop resolver. Verify the same signed
    # launcher bytes we will actually execute before entering that payload.
    if($env:CAFE_HOME_MANAGED_VERSION -or $env:CAFE_HOME_MANAGED_NONCE -or $env:CAFE_HOME_MANAGED_AGENT_PID){
        if($env:CAFE_HOME_MANAGED_LAUNCHER_SHA -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing signed launcher digest.'}
        $f=[IO.FileStream]::new($env:CAFE_SCRIPT,'Open','Read','Read')
        try{
            if($f.Length -lt 1 -or $f.Length -gt 4MB){throw 'Invalid launcher size.'}
            $bytes=[byte[]]::new([int]$f.Length)
            for($offset=0;$offset -lt $bytes.Length;){
                $read=$f.Read($bytes,$offset,$bytes.Length-$offset)
                if($read -le 0){throw 'Truncated launcher.'}
                $offset+=$read
            }
            if($f.ReadByte() -ne -1){throw 'Launcher size changed.'}
        }finally{$f.Dispose()}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($actual -cne $env:CAFE_HOME_MANAGED_LAUNCHER_SHA){throw 'Launcher digest changed.'}
        $source=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) -split '\r\n'
    }else{$source=[IO.File]::ReadAllLines($env:CAFE_SCRIPT)}
    $offset=[Array]::IndexOf($source,'# POWERSHELL_GUI')
    if($offset -lt 0 -or ($source -cnotcontains '# CAFE_HOME_REMOTE_PLAY_V2')){exit 34}
    $code=$source[($offset+1)..($source.Length-1)] -join [Environment]::NewLine
    & ([ScriptBlock]::Create($code))
    exit 35
}catch{exit 35}
'@
    $process=$null
    $progressPath=$null
    $supportsReason=$false
    $supportsOutcome=$false
    $supportsDetail=$false
    try{
        # Setup failures are definitive because no desktop child is running
        # yet. Return a bounded result so the server can release the claim.
        $start=[Diagnostics.ProcessStartInfo]::new()
        $start.FileName=$psExe
        $start.Arguments='-NoProfile -STA -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($loader))
        $start.UseShellExecute=$false
        $start.CreateNoWindow=$true
        foreach($key in @($start.EnvironmentVariables.Keys)){
            if($key -like 'CAFE_WEB_*' -or $key -like 'CAFE_HOME_*' -or
               $key -in @('CAFE_RESTART_SIGNAL','CAFE_LOGFC_HOST_PID','CAFE_LAUNCHER_TEST_MODE')){
                $start.EnvironmentVariables.Remove($key)
            }
        }
        $start.EnvironmentVariables['CAFE_SCRIPT']=$Launcher
        $start.EnvironmentVariables['CAFE_HOME_PLAY_V2_ACTION']=$Job.action
        if($Managed){Set-HomeManagedWorkerEnvironment $start $Managed}
        $start.EnvironmentVariables['CAFE_HOME_PLAY_V2_ID']=$Job.id
        if($Job.action -cne 'rdyrepeek'){
            $start.EnvironmentVariables['CAFE_HOME_PLAY_V2_PROFILE']=$Job.profile
            $start.EnvironmentVariables['CAFE_HOME_PLAY_V2_REVISION']=$Job.revision.ToString([Globalization.CultureInfo]::InvariantCulture)
        }
        $limitMs=if($Job.action -ceq 'do-all'){330000}elseif($Job.action -ceq 'logfc'){180000}else{120000}
        if($Job.action -ceq 'do-all'){
            if(-not $Config){return 'not_ready'}
            # The tray runspace is isolated. Use its injected local config path
            # rather than relying on a variable from the parent script scope.
            $progressRoot=[IO.Path]::GetDirectoryName($configPath)
            if(-not $progressRoot -or -not [IO.Path]::IsPathRooted($progressRoot)){
                throw 'Home Remote configuration folder is unavailable.'
            }
            $progressPath=Join-Path $progressRoot ('do-all-'+[guid]::NewGuid().ToString('N')+'.stage')
            $start.EnvironmentVariables['CAFE_HOME_DO_ALL_STAGE']=$progressPath
        }
        if($progressPath){
            # An older/restarted server or a revoked pairing must not start
            # another desktop step. Stop is separate from releasing the claim.
            $control=Call-Home $Config.Origin $Config.Token '/device/v2/do-all-progress' @{id=$Job.id;stage=0}
            if($control.stop -isnot [bool] -or $control.stop){return 'skipped'}
            $capability=$control.PSObject.Properties['do_all_reason_v1']
            $supportsReason=($capability -and $capability.Value -is [bool] -and $capability.Value)
            $detailCapability=$control.PSObject.Properties['do_all_detail_v1']
            $supportsDetail=($detailCapability -and $detailCapability.Value -is [bool] -and $detailCapability.Value)
            if($supportsDetail){$start.EnvironmentVariables['CAFE_HOME_DO_ALL_DETAIL_V1']='1'}
            $start.EnvironmentVariables.Remove('CAFE_HOME_DO_ALL_OUTCOMES_V1')
            $outcomeCapability=$control.PSObject.Properties['do_all_outcomes_v1']
            $supportsOutcome=($outcomeCapability -and $outcomeCapability.Value -is [bool] -and $outcomeCapability.Value)
            if($supportsOutcome){$start.EnvironmentVariables['CAFE_HOME_DO_ALL_OUTCOMES_V1']='1'}
        }
        if($Managed -and $Managed['GitHubStartupOnly'] -and
           (-not (Test-HomeGitHubLauncherFence $Managed $ActivityFence) -or -not (Test-HomeUnlockedDesktop))){return 'not_ready'}
        if($Managed -and $Managed['GitHubStartupOnly'] -and (Test-HomeAgentCS2Session)){return 'blocked_cs2'}
        $process=[Diagnostics.Process]::Start($start)
        if($progressPath){
            $clock=[Diagnostics.Stopwatch]::StartNew()
            $stopAt=$null
            $stage=0
            while(-not $process.WaitForExit(800) -and $clock.ElapsedMilliseconds -lt $limitMs){
                if($null -eq $stopAt){
                    try{
                        if((Test-Path -LiteralPath $progressPath -PathType Leaf) -and
                           (Get-Item -LiteralPath $progressPath -ErrorAction Stop).Length -eq 1){
                            $value=[IO.File]::ReadAllText($progressPath)
                            if($value -cmatch '^[0-4]$'){$stage=[Math]::Max($stage,[int]$value)}
                        }
                        $body=@{id=$Job.id;stage=$stage}
                        if($supportsDetail){
                            $detail=Read-HomeDoAllDetail $progressPath $stage
                            if($detail){$body.detail=$detail}
                        }
                        $control=Call-Home $Config.Origin $Config.Token '/device/v2/do-all-progress' $body
                        if($control.stop -isnot [bool] -or $control.stop){$stopAt=$clock.ElapsedMilliseconds}
                    }catch{$stopAt=$clock.ElapsedMilliseconds}
                    if($null -ne $stopAt){[IO.File]::WriteAllText($progressPath+'.stop','stop')}
                }elseif($clock.ElapsedMilliseconds - $stopAt -ge 5000){break}
            }
        }
        $finished=if($progressPath){$process.HasExited}else{$process.WaitForExit($limitMs)}
        if(-not $finished){
            try{$process.Kill()}catch{}
            return 'interrupted'
        }
        if($progressPath -and $supportsOutcome -and $process.ExitCode -in (60..69)){
            $reasons=@('steam_sign_in','steam_not_found','steam_open_not_allowed','steam_other_session','steam_desktop_locked',
                       'steam_launch_unconfirmed','steam_not_ready_in_time','steam_closed','steam_cs2_target_unverified','steam_cs2_running')
            if($ResultReason){$ResultReason.Value=$reasons[$process.ExitCode-60]}
            switch($process.ExitCode){
                65 {return 'interrupted'}
                69 {return 'blocked_cs2'}
                default {return 'skipped'}
            }
        }
        if($progressPath -and ($process.ExitCode -in (40..45) -or $process.ExitCode -in (50..55))){
            $reasons=@('faceit_setup','faceit_website_unverified','faceit_wrong_account','faceit_ac_unverified','faceit_ac_not_connected','faceit_manual_timeout')
            if($supportsReason -and $ResultReason){$ResultReason.Value=$reasons[$process.ExitCode % 10]}
            if($process.ExitCode -ge 50){return 'partial'}
            return 'failed'
        }
        switch($process.ExitCode){
            30 {'completed'}
            31 {'partial'}
            32 {'skipped'}
            33 {'blocked_cs2'}
            34 {'not_ready'}
            36 {'failed'}
            default {'interrupted'}
        }
    }catch{if($process){return 'interrupted'};return 'failed'}
    finally{
        if($process){$process.Dispose()}
        if($progressPath){
            if($supportsOutcome -and $ResultSteps){
                # One bounded ASCII bit set. Neither local paths nor raw child output are sent.
                $evidence=$null
                try{
                    $evidence=[IO.File]::OpenRead($progressPath+'.outcome')
                    if($evidence.Length -eq 1){
                        $bits=$evidence.ReadByte()
                        if($bits -ge 48 -and $bits -le 55 -and $evidence.ReadByte() -eq -1){
                            $ResultSteps.Value=[string][char]$bits
                        }
                    }
                }catch{}finally{if($evidence){$evidence.Dispose()}}
            }
            foreach($path in @($progressPath,($progressPath+'.stop'),($progressPath+'.detail'),($progressPath+'.outcome'),($progressPath+'.outcome.tmp'))){
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }
    }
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

function Get-HomeAgentConnectionFreshness($Record,[long]$Now) {
    $age=$Now-[long]$Record.updated
    $pollAge=$Now-[long]$Record.lastPoll
    return @{
        Local=($age -ge 0 -and $age -le [TimeSpan]::FromSeconds(8).Ticks)
        Dashboard=([long]$Record.lastPoll -gt 0 -and $pollAge -ge 0 -and $pollAge -le [TimeSpan]::FromSeconds(12).Ticks)
    }
}

function Get-HomeAgentSummary($Record,[bool]$ProcessMatches,[long]$Now) {
    if(-not $ProcessMatches){return 'Agent not running'}
    $freshness=Get-HomeAgentConnectionFreshness $Record $Now
    if(-not $freshness.Local){return 'Agent running; local status is stale'}
    if($Record.advancedBusy -eq $true){return 'Agent running a remote Play or FACEIT action'}
    if($Record.connection -ceq 'rejected'){return 'Agent running; dashboard rejected pairing'}
    if($Record.connection -ceq 'unreachable'){
        if($Record.paused -eq $true){return 'Agent paused; dashboard unreachable'}
        return 'Agent running; dashboard unreachable'
    }
    if(-not $freshness.Dashboard){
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

function Get-HomeStagedAgentArguments([string]$Digest,[string]$Previous) {
    # A fixed two-slot bootstrap. Previous is taken only from a recognized task
    # with verified bytes, never from the server, the config, or a mutable pointer.
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z' -or ($Previous -and $Previous -cnotmatch '\A[a-f0-9]{64}\z')){
        throw 'Invalid Home Remote package pin.'
    }
    $startupCode=@'
$ErrorActionPreference='Stop'
$packages=@('CURRENT_DIGEST','PREVIOUS_DIGEST')
$folder=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
foreach($digest in $packages){
    if(-not $digest){continue}
    try{
        $path=Join-Path $folder ('HomeRemote-'+$digest+'.ps1')
        $file=Get-Item -LiteralPath $path -ErrorAction Stop
        if($file.Length -lt 1 -or $file.Length -gt 1MB -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){continue}
        $bytes=[IO.File]::ReadAllBytes($path)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($actual -cne $digest){continue}
        & ([ScriptBlock]::Create([Text.Encoding]::UTF8.GetString($bytes))) -Mode Agent -PackageHash $digest
        # A clean return covers both intentional Quit and an already-running
        # agent. Neither is a reason to try to launch an older agent.
        exit 0
    }catch{}
}
exit 1
'@
    $startupCode=$startupCode.Replace('CURRENT_DIGEST',$Digest).Replace('PREVIOUS_DIGEST',$Previous)
    return '-NoProfile -STA -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($startupCode))
}

function Get-HomeAgentTaskIdentity([string]$Arguments) {
    if($Arguments -cnotmatch '^-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand ([A-Za-z0-9+/=]+)$'){return}
    try{
        $decoded=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))
        $pair=[regex]::Match($decoded,'(?m)^\$packages=@\(''([a-f0-9]{64})'',''([a-f0-9]{64}|)''\)\r?$')
        if($pair.Success){
            $digest=$pair.Groups[1].Value
            $previous=$pair.Groups[2].Value
            if($Arguments -ceq (Get-HomeStagedAgentArguments $digest $previous)){
                return @{Digest=$digest;Previous=$previous;Staged=$true}
            }
            return
        }
        $hashes=[regex]::Matches($decoded,"'([a-f0-9]{64})'")
        if($hashes.Count -ne 2 -or $hashes[0].Groups[1].Value -cne $hashes[1].Groups[1].Value){return}
        $digest=$hashes[0].Groups[1].Value
        if($Arguments -ceq (Get-HomeAgentArguments $digest) -or
           $Arguments -ceq (Get-HomeAgentArguments $digest -Legacy)){return @{Digest=$digest;Previous='';Staged=$false}}
    }catch{}
}

function Get-HomeAgentTaskDigest([string]$Arguments) {
    return (Get-HomeAgentTaskIdentity $Arguments).Digest
}

function Test-HomeAgentPackagePin([string]$Path,[string]$Digest) {
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
    try{
        $file=Get-Item -LiteralPath $Path -ErrorAction Stop
        return (-not $file.PSIsContainer -and $file.Length -gt 0 -and $file.Length -le 1MB -and
            -not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash -ieq $Digest)
    }catch{return $false}
}

function Save-HomeAgentStagedPackage([string]$Source,[string]$Digest) {
    if(-not (Test-HomeAgentPackagePin $Source $Digest)){throw 'Home Remote package verification failed.'}
    $target=Join-Path $root ('HomeRemote-'+$Digest+'.ps1')
    if(Test-HomeAgentPackagePin $target $Digest){return}
    $temp=Join-Path $root ([guid]::NewGuid().ToString('N')+'.stage')
    try{
        Copy-Item -LiteralPath $Source -Destination $temp -ErrorAction Stop
        if(-not (Test-HomeAgentPackagePin $temp $Digest)){throw 'Home Remote package verification failed.'}
        if([IO.File]::Exists($target)){[IO.File]::Replace($temp,$target,[NullString]::Value)}
        else{[IO.File]::Move($temp,$target)}
    }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
}

function Get-HomeStartupAccount {
    $account=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{return @{Name=$account.Name;Sid=$account.User.Value}}finally{$account.Dispose()}
}

function Test-HomeStartupTaskOwner([string]$TaskUser,$Account) {
    if($TaskUser -in @($Account.Name,$Account.Sid)){return $true}
    try{return ([Security.Principal.NTAccount]::new($TaskUser).Translate([Security.Principal.SecurityIdentifier]).Value -ceq $Account.Sid)}
    catch{return $false}
}

function Test-HomeLegacyAgentInSession([string]$Arguments,$Account) {
    if(-not $Arguments){return $false}
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $legacyCommandPattern='(?i)-EncodedCommand\s+'+[regex]::Escape(($Arguments -split ' ')[-1])+'(?:\s|$)'
    foreach($candidate in Get-CimInstance -ClassName Win32_Process -Filter "Name='powershell.exe' AND SessionId=$session" -ErrorAction Stop){
        if($candidate.ExecutablePath -ieq $psExe -and $candidate.CommandLine -match $legacyCommandPattern){
            $ownerSid=Invoke-CimMethod -InputObject $candidate -MethodName GetOwnerSid -ErrorAction Stop
            if($ownerSid.ReturnValue -eq 0 -and $ownerSid.Sid -ceq $Account.Sid){return $true}
        }
    }
    return $false
}

function Get-HomeOwnerAgentMutexName([string]$OwnerSid) {
    if($OwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){throw 'Unexpected Home owner SID.'}
    return ('Global\CafeHomeRemoteAgentV1-'+$OwnerSid)
}

function Enter-HomeOwnerAgentMutex([string]$OwnerSid) {
    # A controller is never allowed to seize this lock from a worker. A
    # second session fails closed. Keep the old Local mutex separately until
    # every approved worker can participate, including the rollback slot.
    $mutex=$null
    $held=$false
    $returnHandle=$false
    $identity=$null
    try{
        $name=Get-HomeOwnerAgentMutexName $OwnerSid
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $identity.User.Value -cne $OwnerSid){return}
        $security=[Security.AccessControl.MutexSecurity]::new()
        $security.SetOwner($identity.User)
        $security.SetAccessRuleProtection($true,$false)
        $security.AddAccessRule([Security.AccessControl.MutexAccessRule]::new(
            $identity.User,[Security.AccessControl.MutexRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
        $created=$false
        $mutex=[Threading.Mutex]::new($false,$name,[ref]$created,$security)
        if($mutex.GetAccessControl().GetOwner([Security.Principal.SecurityIdentifier]).Value -cne $OwnerSid){return}
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){return}
        $returnHandle=$true
        return $mutex
    }catch{return}
    finally{
        if(-not $returnHandle -and $mutex){
            try{if($held){$mutex.ReleaseMutex()}}finally{$mutex.Dispose()}
        }
        if($identity){$identity.Dispose()}
    }
}

function Start-HomeAgent {
    param([switch]$EnableSignIn)
    if(Test-HomeManagedEnrollmentGuard){return 'managed_requires_verified_start'}
    if(-not (Test-HomeMode) -or -not (Test-Path -LiteralPath $configPath -PathType Leaf)){throw 'Home PC has not been paired.'}
    if(Read-HomeAgentSnapshot){return 'agent_running'}
    $account=Get-HomeStartupAccount
    # Existing agents own this mutex throughout dispatch, even while the
    # local status snapshot is missing/stale. Never kill one to upgrade.
    $gate=[Threading.Mutex]::new($false,('Local\CafeHomeRemote-'+$account.Sid))
    $held=$false
    $taskChanged=$false
    $oldArgs=''
    $argsRemote=''
    $ownerGate=$null
    try{
        $ownerGate=Enter-HomeOwnerAgentMutex $account.Sid
        if(-not $ownerGate){return 'agent_running'}
        try{$held=$gate.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){return 'agent_running'}
        if(Test-HomeManagedEnrollmentGuard){return 'managed_requires_verified_start'}
        $staged=Join-Path $root ('HomeRemote-'+$PackageHash+'.ps1')
        $flat=Join-Path $root 'HomeRemote.ps1'
        if(-not (Test-HomeAgentPackagePin $staged $PackageHash)){Save-HomeAgentStagedPackage $flat $PackageHash}
        $existing=Get-ScheduledTask -TaskName $runName -TaskPath '\' -ErrorAction SilentlyContinue
        $previous=''
        if($existing){
            $action=$existing.Actions
            if($action.Count -ne 1 -or $action[0].Execute -ine $psExe -or
               -not (Test-HomeStartupTaskOwner ([string]$existing.Principal.UserId) $account)){
                throw 'The existing Home Remote startup task was not recognized. It was left unchanged.'
            }
            $oldArgs=[string]$action[0].Arguments
            $identity=Get-HomeAgentTaskIdentity $oldArgs
            if(-not $identity){throw 'The existing Home Remote startup task was not recognized. It was left unchanged.'}
            if(-not $identity.Staged -and (Test-HomeLegacyAgentInSession $oldArgs $account)){return 'agent_running'}
            $oldPackage=if($identity.Staged){Join-Path $root ('HomeRemote-'+$identity.Digest+'.ps1')}else{$flat}
            if($identity.Digest -cne $PackageHash -and (Test-HomeAgentPackagePin $oldPackage $identity.Digest)){
                Save-HomeAgentStagedPackage $oldPackage $identity.Digest
                $previous=$identity.Digest
            }elseif($identity.Previous -and $identity.Previous -cne $PackageHash -and
               (Test-HomeAgentPackagePin (Join-Path $root ('HomeRemote-'+$identity.Previous+'.ps1')) $identity.Previous)){
                $previous=$identity.Previous
            }
            # Keep the current task and its choice of rollback slot untouched
            # when it already names this verified package.
            if($identity.Staged -and $identity.Digest -ceq $PackageHash){$argsRemote=$oldArgs}
        }
        if(-not $argsRemote){$argsRemote=Get-HomeStagedAgentArguments $PackageHash $previous}
        if($oldArgs -cne $argsRemote -and ($existing -or $EnableSignIn)){
            if(Test-HomeManagedEnrollmentGuard){return 'managed_requires_verified_start'}
            if(Test-HomeAgentCS2Session){return 'cs2_running'}
            $taskAction=New-ScheduledTaskAction -Execute $psExe -Argument $argsRemote
            if($existing){
                # Switch just the action after both verified slots exist. All
                # prior triggers and the principal remain unchanged.
                Set-ScheduledTask -TaskName $runName -TaskPath '\' -Action $taskAction -ErrorAction Stop | Out-Null
            }else{
                $trigger=New-ScheduledTaskTrigger -AtLogOn -User $account.Name
                $principal=New-ScheduledTaskPrincipal -UserId $account.Name -LogonType Interactive -RunLevel Limited
                $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
                Register-ScheduledTask -TaskName $runName -TaskPath '\' -Action $taskAction -Trigger $trigger -Principal $principal -Settings $settings -ErrorAction Stop | Out-Null
            }
            $taskChanged=$true
        }
    }finally{
        try{if($held){$gate.ReleaseMutex()}}finally{
            $gate.Dispose()
            if($ownerGate){try{$ownerGate.ReleaseMutex()}finally{$ownerGate.Dispose()}}
        }
    }
    try{Start-Process -FilePath $psExe -ArgumentList $argsRemote -WindowStyle Hidden -ErrorAction Stop}
    catch{
        # A synchronous launch failure restores the prior task, but never
        # overwrites a task another operation has since changed.
        if($taskChanged){
            $current=Get-ScheduledTask -TaskName $runName -TaskPath '\' -ErrorAction SilentlyContinue
            if($current -and (Test-HomeStartupTaskOwner ([string]$current.Principal.UserId) $account) -and
               $current.Actions.Count -eq 1 -and $current.Actions[0].Execute -ieq $psExe -and
               $current.Actions[0].Arguments -ceq $argsRemote){
                if($oldArgs){
                    $oldAction=New-ScheduledTaskAction -Execute $psExe -Argument $oldArgs
                    Set-ScheduledTask -TaskName $runName -TaskPath '\' -Action $oldAction -ErrorAction Stop | Out-Null
                }else{Unregister-ScheduledTask -TaskName $runName -TaskPath '\' -Confirm:$false -ErrorAction Stop}
            }
        }
        throw
    }
    return 'started'
}

function Test-HomeAgentDispatchAllowed($State,[bool]$Ready,[string]$Action,$Allowed) {
    return ($Ready -and -not $State.Paused -and -not $State.Quitting -and $Action -cin $Allowed)
}

function Send-HomeAgentReceipt($Config,[int]$Version,[hashtable]$Body) {
    $route=if($Version -eq 2){'/device/v2/result'}else{'/device/result'}
    # Retry only this receipt. No action body or dispatch code is reachable
    # here, and the worker does not fetch another job while a receipt is pending.
    $clock=[Diagnostics.Stopwatch]::StartNew()
    for($attempt=0;$attempt -lt 3;$attempt++){
        try{
            $ack=Call-Home $Config.Origin $Config.Token $route $Body
            if($ack.ok -is [bool] -and $ack.ok){return}
            throw 'Home Remote result was not acknowledged.'
        }catch{
            $failure=$_
            $status=0
            $response=$failure.Exception.PSObject.Properties['Response']
            if($response -and $response.Value){
                try{$status=[int]$response.Value.StatusCode}catch{}
            }
            $legacyFallback=($attempt -eq 0 -and $Version -eq 1 -and
                             $Body.result -ceq 'blocked_cs2' -and $status -eq 400)
            if(-not $legacyFallback -and $status -ne 0 -and $status -notin @(408,429) -and
               ($status -lt 500 -or $status -ge 600)){throw}
            if($attempt -ge 2 -or $clock.ElapsedMilliseconds -ge 18000){throw}
            if($legacyFallback){
                # Match the old protocol only after an explicit rejection,
                # never after losing an acknowledgment for blocked_cs2.
                $Body=@{id=$Body.id;result='not_ready'}
            }else{
                Start-Sleep -Milliseconds $(if($attempt -eq 0){750}else{2250})
            }
            try{$current=Read-HomeConfig}catch{$current=$null}
            if(-not $current -or $current.Origin -cne $Config.Origin -or
               $current.Token -cne $Config.Token -or $clock.ElapsedMilliseconds -ge 18000){
                throw $failure
            }
        }
    }
}

function Send-HomeAgentResult($Config,[string]$Id,[string]$Result) {
    Send-HomeAgentReceipt $Config 1 @{id=$Id;result=$Result}
}

function Get-HomeAdvertisedActions($Config,[bool]$Ready,[ref]$PlayBlocker) {
    $available=@($Config.Allowed | Where-Object {$_ -cin $actionsBasic})
    $advanced=@($Config.Allowed | Where-Object {$_ -cin $actionsAdvanced})
    if($Ready){
        $blocker='permissions'
        if($advanced.Count){
            if(-not (Test-HomeRemoteLauncherPath $Config.Launcher -Advanced)){$blocker='launcher_incompatible'}
            elseif(-not (Test-HomeUnlockedDesktop)){$blocker='desktop_locked'}
            else{
                if('do-all' -cin $advanced){
                    $hasAllPermissions=('apply-profile' -cin $advanced -and 'apply-graphics' -cin $advanced -and 'play-exec' -cin $advanced -and 'logfc' -cin $advanced)
                    if(-not $hasAllPermissions){
                        $advanced=@($advanced | Where-Object {$_ -cne 'do-all'})
                    }elseif(-not (Test-HomeRemoteLauncherPath $Config.Launcher -DoAll)){
                        $blocker='do_all_incompatible'
                        $advanced=@($advanced | Where-Object {$_ -cne 'do-all'})
                    }
                }
                $available+=$advanced
            }
        }
        if($PlayBlocker){$PlayBlocker.Value=$blocker}
    }
    return $available
}

function Invoke-HomeAgentPoll($Config,[bool]$Ready,[ref]$RetryV2After,[bool]$Paused=$false,[bool]$LauncherMissing=$false,
                              [ref]$SessionNegotiated,[ref]$ShutdownNegotiated,$Center=$null) {
    $reportPause=$Paused -and -not $Ready
    $now=[DateTime]::UtcNow.Ticks
    $centerRejection=''
    if($now -ge $RetryV2After.Value){
        try{
            $playBlocker=if($LauncherMissing -and -not $reportPause){'launcher_missing'}else{''}
            $available=@(Get-HomeAdvertisedActions $Config $Ready ([ref]$playBlocker))
            $sessionAllowed=@()
            if($SessionNegotiated -and $SessionNegotiated.Value -and $Ready){
                $sessionAllowed=@($Config.Allowed | Where-Object {$_ -cin $actionsSession})
                # Negotiate the new action independently of legacy session controls.
                if('shutdown-pc' -cin $sessionAllowed -and
                   (-not $ShutdownNegotiated -or -not $ShutdownNegotiated.Value -or
                    (Get-HomeShutdownCS2State) -cne 'closed')){
                    $sessionAllowed=@($sessionAllowed | Where-Object {$_ -cne 'shutdown-pc'})
                }
                if('close-cs2' -cnotin $sessionAllowed){$sessionAllowed=@($sessionAllowed | Where-Object {$_ -cne 'end-cs2'})}
                if($sessionAllowed.Count -and -not (Test-HomeUnlockedDesktop)){
                    $playBlocker='desktop_locked'
                    $sessionAllowed=@()
                }
            }
            $sentCenter=[bool]$Center
            try{
                $body=@{ready=$Ready;allowed=($available+$sessionAllowed)}
                if($Center){$body.center=$Center}
                $answer=Call-Home $Config.Origin $Config.Token '/device/v2/poll' $body $reportPause $playBlocker
            }catch{
                $response=$_.Exception.Response
                if((-not $sessionAllowed.Count -and -not $Center) -or -not $response -or [int]$response.StatusCode -ne 400){throw}
                if($Center){
                    # The authenticated v2 endpoint may provide one fixed
                    # rejection reason. Never copy raw header/body text into
                    # diagnostics, and never let it change negotiation/retry.
                    $centerRejection='PollRejectedUnknown'
                    try{
                        if($response.Headers -is [Net.WebHeaderCollection]){
                            $values=@($response.Headers.GetValues('X-Cafe-Poll-Rejection'))
                            if($values.Count -eq 1 -and $values[0] -is [string]){
                                $mapped=switch -CaseSensitive ($values[0]){
                                    'center_shape' {'PollRejectedCenterShape'}
                                    'versions_shape' {'PollRejectedVersionsShape'}
                                    'versions_value' {'PollRejectedVersionsValue'}
                                    'updates_shape' {'PollRejectedUpdatesShape'}
                                    'updates_value' {'PollRejectedUpdatesValue'}
                                    'starter_version_required' {'PollRejectedStarterVersionRequired'}
                                    'starter_version_unexpected' {'PollRejectedStarterVersionUnexpected'}
                                    'allowed_shape' {'PollRejectedCenterAllowedShape'}
                                    'allowed_value' {'PollRejectedCenterAllowedValue'}
                                    'allowed_duplicate' {'PollRejectedCenterAllowedDuplicate'}
                                    'receipt_shape' {'PollRejectedReceiptShape'}
                                    'receipt_id' {'PollRejectedReceiptId'}
                                    'receipt_result' {'PollRejectedReceiptResult'}
                                    'poll_content_type' {'PollRejectedContentType'}
                                    'poll_body' {'PollRejectedBody'}
                                    'poll_shape' {'PollRejectedShape'}
                                    'poll_ready' {'PollRejectedReady'}
                                    'poll_allowed_shape' {'PollRejectedAllowedShape'}
                                    'poll_allowed_value' {'PollRejectedAllowedValue'}
                                    'poll_allowed_duplicate' {'PollRejectedAllowedDuplicate'}
                                    'poll_processing' {'PollRejectedProcessing'}
                                }
                                if($mapped -is [string]){$centerRejection=$mapped}
                            }
                        }
                    }catch{} # Diagnostics must not interfere with fallback.
                }
                # Rollback to an older v2 backend may reject these action names.
                # Retry the negotiation once, without sending session permissions.
                if($SessionNegotiated){$SessionNegotiated.Value=$false}
                if($ShutdownNegotiated){$ShutdownNegotiated.Value=$false}
                $sessionAllowed=@()
                $sentCenter=$false
                $answer=Call-Home $Config.Origin $Config.Token '/device/v2/poll' @{ready=$Ready;allowed=$available} $reportPause $playBlocker
            }
            if($SessionNegotiated){
                $feature=if($answer -is [Collections.IDictionary]){$answer['session_controls_v1']}
                         elseif($answer -and $answer.PSObject.Properties['session_controls_v1']){$answer.session_controls_v1}
                $SessionNegotiated.Value=$feature -is [bool] -and $feature
                if(-not $SessionNegotiated.Value){$sessionAllowed=@()}
            }
            if($ShutdownNegotiated){
                $feature=if($answer -is [Collections.IDictionary]){$answer['shutdown_v1']}
                         elseif($answer -and $answer.PSObject.Properties['shutdown_v1']){$answer.shutdown_v1}
                $ShutdownNegotiated.Value=$feature -is [bool] -and $feature
                if(-not $ShutdownNegotiated.Value){$sessionAllowed=@($sessionAllowed | Where-Object {$_ -cne 'shutdown-pc'})}
            }
            return @{Version=2;Answer=$answer;Allowed=($available+$sessionAllowed);CenterSent=$sentCenter;CenterRejection=$centerRejection}
        }catch{
            # Legacy dashboards return 400 for unknown device paths. This fallback
            # sends only basic permissions. Never downgrade a rejected pairing.
            $response=$_.Exception.Response
            if(-not $response -or [int]$response.StatusCode -notin @(400,404,405,501)){throw}
            if($SessionNegotiated){$SessionNegotiated.Value=$false}
            if($ShutdownNegotiated){$ShutdownNegotiated.Value=$false}
            $RetryV2After.Value=$now+[TimeSpan]::FromSeconds(60).Ticks
        }
    }
    $basic=@($Config.Allowed | Where-Object {$_ -cin $actionsBasic})
    $answer=Call-Home $Config.Origin $Config.Token '/device/poll' @{ready=$Ready;allowed=$basic} $reportPause
    return @{Version=1;Answer=$answer;Allowed=$basic;CenterRejection=$centerRejection}
}

function Test-HomeV2JobFields($Job) {
    if($null -eq $Job){return $false}
    foreach($field in @('id','action','profile','revision')){
        if($Job -is [Collections.IDictionary]){
            if(-not $Job.Contains($field)){return $false}
        }elseif(-not $Job.PSObject.Properties[$field]){return $false}
    }
    return $true
}

function New-CafeHomeErrorReport([string]$Build,$Diagnostic) {
    # Do not pass through free-form strings, raw exceptions or logs.
    if($Build -cnotmatch '^[0-9a-f]{64}\z' -or -not $Diagnostic){return}
    $action=[string]$Diagnostic.Action
    $step=[string]$Diagnostic.Step
    $result=[string]$Diagnostic.Result
    if($action -cnotin @('none','open-steam','open-nvidia','open-cafe','detect-pc','apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all','close-cs2','end-cs2','shutdown-pc') -or
       $step -cnotin @('configuration','poll','validate-job','preflight','execute-action','publish-result') -or
       $result -cnotin @('not_found','not_ready','failed','partial','interrupted','unreachable','rejected','endpoint_busy','endpoint_error','endpoint_denied')){
        return
    }
    $elapsed=$null
    if($Diagnostic.ElapsedMs -is [long] -and $Diagnostic.ElapsedMs -ge 0 -and $Diagnostic.ElapsedMs -le 900000){
        $elapsed=$Diagnostic.ElapsedMs
    }
    return [ordered]@{reportId=[guid]::NewGuid().ToString('N');component='Home Agent';version=('cafe-home-agent@sha256:'+$Build);
                     action=$action;step=$step;result=$result;elapsedMs=$elapsed}
}

function New-CafeHomeSentryEnvelope($Report,[switch]$LabeledTest) {
    # Rebuild from the validated report instead of serializing an object blindly.
    if($Report.reportId -isnot [string] -or $Report.reportId -cnotmatch '^[0-9a-f]{32}\z' -or
       $Report.component -cne 'Home Agent' -or $Report.version -cnotmatch '^cafe-home-agent@sha256:[0-9a-f]{64}\z'){
        throw 'Invalid report metadata.'
    }
    $safe=New-CafeHomeErrorReport $Report.version.Substring(23) @{
        Action=$Report.action;Step=$Report.step;Result=$Report.result;ElapsedMs=$Report.elapsedMs
    }
    if(-not $safe){throw 'Invalid report diagnostics.'}
    $timestamp=[DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ss.fffZ",[Globalization.CultureInfo]::InvariantCulture)
    $event=[ordered]@{
        event_id=$Report.reportId;timestamp=$timestamp;platform='other';level='error'
        logger='CafeLauncher';message='Cafe Home Agent user error report';release=$safe.version;environment='production'
        tags=@{component=$safe.component;action=$safe.action;step=$safe.step;result=$safe.result}
        extra=@{elapsed_ms=$safe.elapsedMs}
        fingerprint=@('cafe-user-error-report',$Report.reportId)
    }
    # The tray calls without this switch; only a separate acceptance test uses it.
    if($LabeledTest){$event.message='[TEST] '+$event.message;$event.environment='test'}
    $head=ConvertTo-Json -InputObject @{event_id=$Report.reportId;sent_at=$timestamp} -Compress
    $body=ConvertTo-Json -InputObject $event -Compress -Depth 5
    $encoding=[Text.UTF8Encoding]::new($false)
    $item=ConvertTo-Json -InputObject @{type='event';length=$encoding.GetByteCount($body);content_type='application/json'} -Compress
    return ,($encoding.GetBytes(($head+[char]10+$item+[char]10+$body+[char]10)))
}

function Send-CafeHomeErrorReport($Report,[switch]$LabeledTest) {
    # Same fixed send-only Sentry project as cafe.bat. This entry point is used
    # only from the explicit tray confirmation; it is not part of polling.
    $uri='https://o4512273562402816.ingest.de.sentry.io/api/4512273566007376/envelope/'
    $auth='Sentry sentry_version=7, sentry_client=cafelauncher/1.0, sentry_key=0d97a16d9ecacc4ebced5dddd7b4aff1'
    $body=New-CafeHomeSentryEnvelope $Report -LabeledTest:$LabeledTest
    if($body.Length -gt 2048){throw 'Report exceeds its size limit.'}
    $request=[Net.HttpWebRequest][Net.WebRequest]::Create($uri)
    $request.Method='POST'
    $request.ContentType='application/x-sentry-envelope'
    $request.Headers['X-Sentry-Auth']=$auth
    $request.UserAgent='Cafe-Error-Report'
    $request.AllowAutoRedirect=$false
    $request.UseDefaultCredentials=$false
    $request.Credentials=$null
    $request.Proxy=$null
    $request.Timeout=6000
    $request.ReadWriteTimeout=6000
    $request.ContentLength=$body.Length
    $stream=$null
    $response=$null
    try{
        $stream=$request.GetRequestStream()
        $stream.Write($body,0,$body.Length)
        $stream.Dispose()
        $stream=$null
        $response=[Net.HttpWebResponse]$request.GetResponse()
        return ([int]$response.StatusCode -ge 200 -and [int]$response.StatusCode -lt 300)
    }catch [Net.WebException]{
        if($_.Exception.Response){$_.Exception.Response.Dispose()}
        return $false
    }finally{
        if($stream){$stream.Dispose()}
        if($response){$response.Dispose()}
    }
}

function Confirm-CafeHomeErrorReport([string]$Preview) {
    $answer=[Windows.Forms.MessageBox]::Show($Preview,'Send error report','OKCancel','Information','Button2')
    return ($answer -eq [Windows.Forms.DialogResult]::OK)
}

function Write-CafeHomeErrorReportStatus([string]$Message) {
    [void][Windows.Forms.MessageBox]::Show($Message,'Send error report')
}

function Show-CafeHomeErrorReport([string]$Build,$Diagnostic,$MenuState) {
    $report=New-CafeHomeErrorReport $Build $Diagnostic
    if(-not $report){
        Write-CafeHomeErrorReportStatus 'There is no reportable error from this Cafe Home Agent session.'
        return
    }
    if([object]::ReferenceEquals($MenuState.LastSubmitted,$Diagnostic)){
        Write-CafeHomeErrorReportStatus 'This error report was already submitted or its receipt could not be confirmed.'
        return
    }
    $duration=if($null -eq $report.elapsedMs){'Unavailable'}else{[string]$report.elapsedMs+' ms'}
    $preview=@(
        'Send only these diagnostic fields to Sentry? No logs, paths, account details or credentials are included.'
        ''
        ('Component: '+$report.component)
        ('Version: '+$report.version)
        ('Action: '+$report.action)
        ('Step: '+$report.step)
        ('Result: '+$report.result)
        ('Time spent in this stage: '+$duration)
        ('Report ID: '+$report.reportId)
    ) -join [Environment]::NewLine
    if(-not (Confirm-CafeHomeErrorReport $preview)){return}
    $MenuState.LastSubmitted=$Diagnostic
    $accepted=$false
    try{$accepted=Send-CafeHomeErrorReport $report}catch{}
    $message=if($accepted){'Sentry accepted your report. Report ID: '+$report.reportId}
             else{'Could not confirm the report. It was not retried. Report ID: '+$report.reportId}
    Write-CafeHomeErrorReportStatus $message
}

function Set-CafeHomeAgentError($State,[string]$Action,[string]$Step,[string]$Result,[long]$ElapsedMs) {
    # Ignore identical repeated failures during an outage; never log raw text.
    if($Action -cnotin @('none','open-steam','open-nvidia','open-cafe','detect-pc','apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all','close-cs2','end-cs2','shutdown-pc')){$Action='none'}
    if($Step -cnotin @('configuration','poll','validate-job','preflight','execute-action','publish-result') -or
       $Result -cnotin @('not_found','not_ready','failed','partial','interrupted','unreachable','rejected','endpoint_busy','endpoint_error','endpoint_denied')){return}
    $key=$Action+'|'+$Step+'|'+$Result
    if($State.ErrorDedupKey -ceq $key){return}
    $State.ErrorDedupKey=$key
    $State.ReportableError=@{Action=$Action;Step=$Step;Result=$Result;ElapsedMs=$ElapsedMs}
    if($Step -in @('validate-job','preflight','execute-action')){return} # Existing per-job log covers these.
    $record='Home Agent diagnostic: {0} ({1}; {2}; {3} ms)' -f $Step,$Action,$Result,$ElapsedMs
    try{
        $path=Join-Path ([IO.Path]::GetTempPath()) 'CafeLauncher.log'
        [IO.File]::AppendAllText($path,((Get-Date -Format 'HH:mm:ss')+' [remote] '+$record+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
    }catch{}
}


function Get-HomeCenterPoll($Managed,$State,$Config,$Lease,[bool]$Ready) {
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or -not (Test-HomeGitHubAgentDispatch $Managed)){return}
    $boot=$Managed.GitHubBoot
    $versions=@{cafe=$Managed.Version;agent=$Managed.Version}
    $parentExited=($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed))
    if($parentExited){$Ready=$false}
    if(-not $parentExited -and $boot.PSObject.Properties['ControllerVersion'] -and $boot.ControllerVersion){$versions.controller=$boot.ControllerVersion}
    $allowed=@()
    $remote=$boot.PSObject.Properties['RemoteCenter']
    if(-not $parentExited -and $remote -and $remote.Value -and $Lease -and -not $State['CenterRequest'] -and -not $State.CenterChecking -and
       -not $State.Quitting -and -not $State.ManagedInFlight -and -not $State.AdvancedBusy -and
       (Test-HomeUnlockedDesktop) -and (Get-HomeShutdownCS2State) -ceq 'closed'){
        $possible=if($State.Paused){'resume-agent'}elseif($Ready){'pause-agent','restart-agent','check-updates'}
        $permitted=@(Read-HomeCenterPermissions)
        $allowed=@($possible | Where-Object {
            $_ -cin $permitted -and ($_ -cne 'check-updates' -or $State.CenterCheckReady)
        })
    }
    $updates=@{}
    $starterVersion=$null
    $status=$State.CenterUpdates
    if($status -and $status.Clock.ElapsedMilliseconds -lt 300000 -and
       $status.Origin -ceq $Config.Origin -and $status.Token -ceq $Config.Token){
        $updates=$status.Updates
        # A no-output conditional in a different PowerShell runspace can
        # arrive as AutomationNull and serialize as {}, not JSON null.
        # Only an exact typed Starter version with matching status is evidence.
        if($updates -is [Collections.IDictionary] -and $updates.Contains('starter')){
            $candidate=$status['StarterVersion']
            if($candidate -is [string] -and $candidate -cmatch '\A[0-9]{4}\.[0-9]{1,2}\.[0-9]{1,2}\.[1-9][0-9]{0,8}\z'){
                $starterVersion=[string]$candidate
            }else{
                # Preserve the shared status and reporting for Cafe/Agent;
                # unavailable Starter evidence remains Unknown.
                $copy=@{};foreach($name in $updates.Keys){if($name -cne 'starter'){$copy[$name]=$updates[$name]}}
                $updates=$copy
            }
        }
    }
    $receipt=$State.CenterReceipt
    $wireReceipt=$null
    if($receipt -and $receipt.Origin -ceq $Config.Origin -and $receipt.Token -ceq $Config.Token -and
       ($receipt.Result -cne 'center_confirmed' -or
        ($receipt.Action -ceq 'pause-agent' -and $State.Paused -and -not $Ready) -or
        ($receipt.Action -cin @('resume-agent','restart-agent') -and $Ready -and -not $State.Paused))){
        $wireReceipt=@{id=$receipt.Id;result=$receipt.Result}
    }
    return @{versions=$versions;updates=$updates;starter_version=$starterVersion;allowed=$allowed;receipt=$wireReceipt}
}

function Test-HomeCenterJob($Job,$Report) {
    if(-not $Report -or $Job.id -isnot [string] -or $Job.id -cnotmatch '\A[A-Za-z0-9_-]{24,64}\z' -or
       $Job.action -isnot [string] -or $Job.action -cnotin $Report.allowed){return $false}
    $names=if($Job -is [Collections.IDictionary]){$Job.Keys}else{$Job.PSObject.Properties.Name}
    return (@($names).Count -eq 2 -and 'id' -cin $names -and 'action' -cin $names)
}

function Invoke-HomeAgentWork($State,$Wake,$Managed) {
    $retryV2After=[long]0
    $sessionNegotiated=$false
    $shutdownNegotiated=$false
    $centerNegotiated=$false
    $shutdownAttempted=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $sessionOrigin=$null
    $sessionToken=$null
    $force=@{}
    try{
    while(-not $State.Quitting -and (Test-Path -LiteralPath $configPath -PathType Leaf)){
        if($Managed){
            if(-not (Test-HomeMode) -or ($Managed['GitHubStartupOnly'] -and (Test-Path -LiteralPath $revokePending)) -or
               (-not $Managed['GitHubStartupOnly'] -and (-not (Test-HomeManagedLaunch $Managed) -or
               (Confirm-HomeManagedStop $Managed $State)))){$State.Ready=$false;return}
        }elseif(-not (Test-HomeMode)){[void](Disable-HomeRemote);return}
        # The UI owns lifecycle transitions. Drain the worker's activity
        # fence before the tray tries to acquire it for a claimed request.
        if($State['CenterRequest']){[void]$Wake.WaitOne(250);continue}
        $lease=$null
        $waitMs=3000
        $diagnosticStep='configuration'
        $diagnosticAction='none'
        $diagnosticClock=[Diagnostics.Stopwatch]::StartNew()
        $mayHaveClaim=$false;$drainPollAccepted=$false
        try{
            $cfg=Read-HomeConfig
            if($cfg.Origin -cne $sessionOrigin -or $cfg.Token -cne $sessionToken){
                $sessionNegotiated=$false
                $shutdownNegotiated=$false
                $centerNegotiated=$false
                $sessionOrigin=$cfg.Origin
                $sessionToken=$cfg.Token
            }
            if($force['Target'] -and ($force.Origin -cne $cfg.Origin -or $force.Token -cne $cfg.Token -or
                $force.Age.ElapsedMilliseconds -ge 60000 -or $State.Paused -or $State.Quitting -or
                'close-cs2' -cnotin $cfg.Allowed -or 'end-cs2' -cnotin $cfg.Allowed)){
                Clear-HomeCS2ForceTarget $force
            }
            $parentExited=($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed))
            $localReady=(-not $parentExited -and -not $State.Paused -and -not $State.Quitting)
            $pairedLauncher=$cfg.Launcher
            $launcherMissing=$false
            if($Managed){
                if(-not $parentExited -and ($localReady -or ($centerNegotiated -and $State.Paused -and $Managed['GitHubStartupOnly']))){
                    $lease=Enter-HomeManagedActivity $Managed
                }
                $isReady=[bool]($localReady -and $lease -and (Test-HomeManagedDispatch $Managed))
                if($isReady){
                    $cfg.Launcher=$Managed.Launcher
                    # Leave legacy desktop availability gated by its installed bridge.
                    if($Managed['GitHubStartupOnly']){
                        # Pairing still limits every action; launcher actions also require the held verified slot.
                        $cfg.Allowed=@($cfg.Allowed|Where-Object {$_ -cin (@('open-steam','detect-pc','open-nvidia','open-cafe')+$actionsSession+$actionsAdvanced)})
                    }elseif(-not $Managed['OpenCafeEnabled']){$cfg.Allowed=@($cfg.Allowed|Where-Object {$_ -cne 'open-cafe'})}
                }else{$cfg.Allowed=@()}
            }else{
                $launcherMissing=$localReady -and -not (Test-Path -LiteralPath $cfg.Launcher -PathType Leaf)
                $isReady=$localReady -and -not $launcherMissing
            }
            $diagnosticStep='poll'
            $diagnosticClock.Restart()
            $receipt=$State['CenterReceipt']
            $center=if($centerNegotiated -and $Managed){Get-HomeCenterPoll $Managed $State $cfg $lease $isReady}
            # The parent can disappear while preparing the proof/status poll.
            # Recompute as non-ready without dropping any legitimate receipt.
            if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){
                $isReady=$false;$cfg.Allowed=@()
                if($centerNegotiated){$center=Get-HomeCenterPoll $Managed $State $cfg $lease $false}
            }
            # The STA can publish a new completion while the worker snapshots
            # or sends a poll. Only a wire receipt matching this exact captured
            # completion can be retired after successful transport.
            $matchedReceipt=($receipt -and $center -and $center.receipt -and
                $center.receipt.id -ceq $receipt.Id -and $center.receipt.result -ceq $receipt.Result)
            if($matchedReceipt -and $receipt.Action -ceq 'check-updates' -and -not $receipt['DiagnosticOffered']){
                $receipt.DiagnosticOffered=$true
                Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck ReceiptOffered
            }
            # A failed ready/Center poll can have claimed work whose response
            # was lost. Do not later auto-exit a parent-loss drain as certain.
            $mayHaveClaim=($isReady -or ($center -and @($center.allowed).Count -gt 0))
            $poll=Invoke-HomeAgentPoll $cfg $isReady ([ref]$retryV2After) ($State.Paused -and -not $State.Quitting) $launcherMissing ([ref]$sessionNegotiated) ([ref]$shutdownNegotiated) $center
            $answer=$poll.Answer
            $centerFeature=if($answer -is [Collections.IDictionary]){$answer['control_center_v1']}
                           elseif($answer -and $answer.PSObject.Properties['control_center_v1']){$answer.control_center_v1}
            $centerNegotiated=($poll.Version -eq 2 -and $centerFeature -is [bool] -and $centerFeature)
            $retiredReceipt=$false
            if($centerNegotiated -and $poll.CenterSent -and $matchedReceipt){
                [Threading.Monitor]::Enter($State.SyncRoot)
                try{
                    if([object]::ReferenceEquals($State['CenterReceipt'],$receipt)){
                        $State.CenterReceipt=$null;$retiredReceipt=$true
                    }
                }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
            }
            if($retiredReceipt){
                if($receipt.Action -ceq 'check-updates'){Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck ReceiptPollSucceeded}
            }elseif($matchedReceipt -and $receipt.Action -ceq 'check-updates' -and -not $receipt['DiagnosticNotAccepted']){
                $receipt.DiagnosticNotAccepted=$true
                Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck ReceiptPollNotAccepted
                if($poll['CenterRejection']){Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck $poll['CenterRejection']}
            }
            $State.LastWake=ConvertTo-HomeWakeSummary $answer.last_wake ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
            $State.LastPoll=[DateTime]::UtcNow.Ticks
            $State.Connection='online'
            $State.Ready=[bool]($isReady -and -not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -and -not $State.Paused -and -not $State.Quitting)
            $waitMs=if($isReady){1000}else{3000}
            if($centerNegotiated -and $null -ne $answer.job -and $answer.job.action -cin $actionsCenter){
                $job=$answer.job
                if($poll.CenterSent -and (Test-HomeCenterJob $job $center)){
                    $claimed=$false
                    [Threading.Monitor]::Enter($State.SyncRoot)
                    try{
                        $currentReceipt=$State['CenterReceipt']
                        # A response may carry a new distinct claim after the
                        # prior receipt was ignored/expired server-side. Never
                        # replay the captured ID or overwrite a newer local
                        # completion that appeared during this poll.
                        if((-not $receipt -or $job.id -cne $receipt.Id) -and
                           (-not $currentReceipt -or [object]::ReferenceEquals($currentReceipt,$receipt))){
                            if($lease){$lease.Dispose();$lease=$null}
                            $State.CenterRequest=@{Id=$job.id;Action=$job.action;Origin=$cfg.Origin;Token=$cfg.Token;Clock=$diagnosticClock}
                            $claimed=$true
                        }
                    }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
                    if($claimed -and $job.action -ceq 'check-updates'){Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck Claimed}
                    if(-not $claimed -and $Managed -and $Managed['ParentExitObservation']){$State['ParentDrainUncertain']=$true}
                }elseif($Managed -and $Managed['ParentExitObservation']){$State['ParentDrainUncertain']=$true}
            }elseif($null -ne $answer.job){
                $mayHaveClaim=$true
                if($Managed -and $isReady){$State.ManagedInFlight=$true}
                $job=$answer.job
                $id=$job.id
                $action=$job.action
                $diagnosticStep='validate-job'
                $diagnosticClock.Restart()
                $diagnosticAction=$action
                $advanced=($action -is [string] -and $action -cin $actionsAdvanced)
                $basic=($action -is [string] -and $action -cin $actionsBasic)
                $sessionAction=($action -is [string] -and $action -cin $actionsSession)
                if($id -isnot [string] -or $id -cnotmatch '^[A-Za-z0-9_-]{24,64}$'){throw 'Invalid Home Remote job.'}
                if($poll.Version -eq 1 -and -not $basic){throw 'Unsupported legacy Home Remote job.'}
                $elapsed=[Diagnostics.Stopwatch]::StartNew()
                $failureStep='preflight'
                $actionClock=$elapsed
                $result='not_ready'
                $reason=''
                $timing=$null
                $steps=''
                # Read again after the poll so changed permissions or unpairing take effect before execution.
                $fresh=$null
                try{$fresh=Read-HomeConfig}catch{}
                if($poll.Version -eq 2 -and (-not (Test-HomeV2JobFields $job) -or
                   ($advanced -and -not (Test-HomeAdvancedJob $job)) -or
                   ($sessionAction -and -not (Test-HomeCS2SessionJob $job)) -or
                   ($basic -and ($null -ne $job.profile -or $null -ne $job.revision)))){
                    $result='failed'
                    $failureStep='validate-job'
                }elseif($fresh -and $fresh.Token -ceq $cfg.Token -and $fresh.Origin -ceq $cfg.Origin -and
                    $fresh.Launcher -ceq $pairedLauncher -and $action -cin $poll.Allowed -and
                    (Test-HomeAgentDispatchAllowed $State $isReady $action $fresh.Allowed) -and
                    (-not $Managed -or ($lease -and (Test-HomeManagedDispatch $Managed -VerifyRelease)))){
                    if($Managed){$fresh.Launcher=$Managed.Launcher}
                    $failureStep='execute-action'
                    $diagnosticStep='execute-action'
                    $actionClock=[Diagnostics.Stopwatch]::StartNew()
                    $preflightMs=$elapsed.ElapsedMilliseconds
                    $diagnosticClock.Restart()
                    if($basic){$result=Start-HomeAction $action $fresh.Launcher $Managed $lease $id}
                    elseif($action -ceq 'shutdown-pc'){$result=Start-HomeShutdownAction $job $fresh $State $shutdownAttempted}
                    elseif($sessionAction){$result=Start-HomeCS2SessionAction $job $fresh $State $force}
                    elseif($advanced){
                        $State.AdvancedBusy=$true
                        try{$result=Start-HomeAdvancedAction $job $fresh.Launcher $fresh ([ref]$reason) $Managed ([ref]$steps) $lease}
                        finally{$State.AdvancedBusy=$false}
                    }
                    $actionClock.Stop()
                    # Durations only; Windows and ProDesk clocks need not agree.
                    if($answer.timing_v1 -is [bool] -and $answer.timing_v1 -and
                       $preflightMs -le 600000 -and $actionClock.ElapsedMilliseconds -le 600000){
                        $timing=@{preflight_ms=$preflightMs;worker_ms=$actionClock.ElapsedMilliseconds}
                    }
                }
                Write-HomeRemoteLog $action $result $elapsed.ElapsedMilliseconds
                if($result -cin @('not_found','not_ready','failed','partial','interrupted')){
                    Set-CafeHomeAgentError $State $action $failureStep $result $actionClock.ElapsedMilliseconds
                }else{$State.ErrorDedupKey=$null}
                $diagnosticStep='publish-result'
                $diagnosticClock.Restart()
                if($poll.Version -eq 2){
                    $body=@{id=$id;result=$result}
                    if($action -ceq 'do-all'){
                        if($reason){$body.reason=$reason}
                        if($steps -cmatch '^[0-7]$'){$body.steps=$steps}
                    }
                    if($timing){$body.timing=$timing}
                    Send-HomeAgentReceipt $cfg 2 $body
                }else{Send-HomeAgentResult $cfg $id $result}
                $waitMs=0
            }elseif($State.ReportableError -and $State.ReportableError.Step -cin @('configuration','poll')){$State.ErrorDedupKey=$null}
            # A completed response and (if needed) acknowledged exact result
            # is the only path that permits a later natural idle drain.
            $mayHaveClaim=$false
            $drainPollAccepted=(-not $isReady -and $null -eq $answer.job)
        }catch{
            if($mayHaveClaim -and $Managed -and $Managed['ParentExitObservation']){$State['ParentDrainUncertain']=$true}
            $State.Ready=$false
            $responseProp=$_.Exception.PSObject.Properties['Response']
            $status=0
            if($responseProp -and $responseProp.Value){
                try{$status=[int]$responseProp.Value.StatusCode}catch{}
            }
            if($status -eq 401){$State.Connection='rejected';$State.LastWake=$null;$waitMs=6000}
            else{$State.Connection='unreachable';$waitMs=3000}
            $result=if($diagnosticStep -in @('configuration','validate-job','execute-action')){'failed'}
                    elseif($status -eq 401){'rejected'}
                    elseif($status -eq 429 -or $status -eq 503){'endpoint_busy'}
                    elseif($status -ge 500){'endpoint_error'}
                    elseif($status -ge 400){'endpoint_denied'}
                    else{'unreachable'}
            Set-CafeHomeAgentError $State $diagnosticAction $diagnosticStep $result $diagnosticClock.ElapsedMilliseconds
        }finally{
            if($Managed){$State.ManagedInFlight=$false}
            if($lease){$lease.Dispose()}
        }
        if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentDrainComplete $Managed $State $drainPollAccepted)){return}
        if($waitMs -gt 0 -and -not $State.Quitting){[void]$Wake.WaitOne($waitMs)}
    }
    }finally{if($force['Target']){Clear-HomeCS2ForceTarget $force}}
    # Best-effort disconnected status on intentional quit; never revoke or erase pairing here.
    if(-not $Managed -and $State.Quitting -and (Test-HomeMode) -and (Test-Path -LiteralPath $configPath -PathType Leaf)){
        try{
            $cfg=Read-HomeConfig
            $null=Invoke-HomeAgentPoll $cfg $false ([ref]$retryV2After)
        }catch{}
    }
}

function Test-HomeCafeUpdateWitness($Witness,$Record,[long]$Now) {
    # Display-only in-memory witness from this tray's successful exact trial.
    # Neither a normal startup nor a stale AgentStatus can manufacture one.
    return ($Witness -is [hashtable] -and $Record -is [hashtable] -and
       $Witness['ConfirmedAt'] -is [long] -and $Witness.ConfirmedAt -gt 0 -and
       $Witness['Build'] -is [string] -and $Witness.Build -cmatch '\A[a-f0-9]{12}\z' -and
       $Record['packageBuild'] -ceq $Witness.Build -and $Now -ge $Witness.ConfirmedAt -and
       $Record['ready'] -is [bool] -and $Record['paused'] -is [bool] -and $Record['advancedBusy'] -is [bool] -and
       $Record['updated'] -is [long] -and $Record['lastPoll'] -is [long] -and $Record.lastPoll -ge 0 -and
       $Record['connection'] -cin @('starting','online','unreachable','rejected'))
}
function Test-HomeCafeUpdateReadiness($Witness,$Record,[long]$Now,[bool]$Busy) {
    if(-not (Test-HomeCafeUpdateWitness $Witness $Record $Now) -or $Busy -or
       $Record['ready'] -isnot [bool] -or -not $Record.ready -or
       $Record['paused'] -isnot [bool] -or $Record.paused -or
       $Record['advancedBusy'] -isnot [bool] -or $Record.advancedBusy -or
       $Record['connection'] -cne 'online' -or $Record['updated'] -isnot [long] -or
       $Record['lastPoll'] -isnot [long] -or $Record.lastPoll -lt $Witness.ConfirmedAt){return $false}
    $fresh=Get-HomeAgentConnectionFreshness $Record $Now
    return [bool]($fresh.Local -and $fresh.Dashboard)
}
function Get-HomeCafeUpdateBusy($State) {
    return [bool](-not $State.Ready -or $State.Paused -or $State.ManagedInFlight -or $State.AdvancedBusy -or
        $State.LocalSettingsBusy -or $State.LocalCenterBusy -or $State.LocalTrayActivityDepth -or $State.CenterRequest -or
        $State.CenterChecking -or $State.CenterReceipt -or $State.CenterRestart)
}
# The optional projection exists only on a newer authenticated controller.
# Controller V1's Boolean Poll is not a progress API. No log, downloaded
# directory, AgentStatus file or manual request signal is a phase witness.
function Get-HomeCafePendingUpdatePhase($Managed,$State) {
    try{
        if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or $Managed.ProcessId -ne $PID -or $State.Quitting -or
           ($Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed))){return 'none'}
        $boot=$Managed.GitHubBoot
        if(-not $boot -or $boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not $boot.HandoffLock.CanWrite -or
           -not $boot.PSObject.Properties['IdleUpdateStatus'] -or $boot.IdleUpdateStatus -isnot [scriptblock]){return 'none'}
        $rows=@(& $boot.IdleUpdateStatus)
        if($rows.Count -ne 1 -or $rows[0] -isnot [hashtable]){return 'none'}
        $row=$rows[0];$expected=@('AgeMilliseconds','Controller','Owner','Pair','Phase','ProcessId','Source','Version')
        if((($row.Keys|Sort-Object) -join ',') -cne ($expected -join ',') -or
           @('Phase','Owner','Controller','Pair','Version','Source'|Where-Object {$row[$_] -isnot [string]}).Count -or
           $row.Phase -cnotin @('checking','updating') -or $row.AgeMilliseconds -isnot [long] -or
           $row.AgeMilliseconds -lt 0 -or $row.AgeMilliseconds -ge 300000 -or $row.ProcessId -isnot [int] -or $row.ProcessId -ne $PID -or
           $row.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $row.Owner -cne $boot.Record.owner -or
           $row.Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $row.Controller -cne $boot.Record.controller -or
           $boot.Slot.Status -cne 'RetainedProofVerifiedHeld' -or $boot.Slot.Family -cne 'Home' -or
           $row.Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or
           $row.Version -cne $Managed.Version -or $row.Version -cne $boot.Slot.Version -or
           $row.Source -cnotmatch '\A[a-f0-9]{40}\z' -or $row.Source -cne $boot.Slot.SourceSha -or
           $row.Pair -cnotmatch '\A[a-f0-9]{64}\z' -or (Test-Path -LiteralPath $revokePending) -or
           $row.Pair -cne (Get-HomeManagedFileDigest $configPath)){return 'none'}
        return [string]$row.Phase
    }catch{return 'none'}
}
function Get-HomeCafeUpdateMenuGate($Tick,$State,$Record,[long]$Now) {
    if($State.Quitting){return 'none'}
    if($Tick['CafePendingUpdatePhase'] -cin @('checking','updating')){return [string]$Tick.CafePendingUpdatePhase}
    if(-not $Tick['CafeUpdateWitness']){return 'none'}
    # Settle once for this particular in-memory witness. Later unrelated busy
    # actions or disconnects must not be misrepresented as another update.
    if($Tick['CafeUpdateSettled']){return 'none'}
    if(-not $Tick['CafeUpdateClock']){return 'unknown'}
    $elapsed=$Tick.CafeUpdateClock.ElapsedMilliseconds
    if($elapsed -isnot [long] -or $elapsed -lt 0){return 'unknown'}
    # The already-confirmed exact runtime trial's extra UI inhibition is
    # bounded to the original status horizon. After expiry, no completion
    # or progress is claimed; the original independently verified local
    # Open Cafe route decides whether it may open even without dashboard.
    if($elapsed -ge 300000){return 'none'}
    if(-not (Test-HomeCafeUpdateWitness $Tick.CafeUpdateWitness $Record $Now)){return 'unknown'}
    if(Test-HomeCafeUpdateReadiness $Tick.CafeUpdateWitness $Record $Now (Get-HomeCafeUpdateBusy $State)){
        $Tick.CafeUpdateSettled=$true
        return 'none'
    }
    $fresh=Get-HomeAgentConnectionFreshness $Record $Now
    if(-not $fresh.Local -or $Record.connection -cin @('unreachable','rejected') -or
       ($Record.connection -ceq 'online' -and -not $fresh.Dashboard)){return 'unknown'}
    return 'updating'
}
function Get-HomeCafeUpdateDisplay($Witness,$Record,[long]$Now,[long]$Elapsed,[bool]$Busy,[string]$OpenAvailability='') {
    if(-not (Test-HomeCafeUpdateWitness $Witness $Record $Now) -or $Elapsed -lt 0 -or $Elapsed -ge 300000){return}
    if(-not (Test-HomeCafeUpdateReadiness $Witness $Record $Now $Busy)){
        return @{Text='Cafe update confirmed; waiting for readiness';Color='DarkGoldenrod';AwaitingReadiness=$true}
    }
    if($OpenAvailability -ceq 'available'){
        return @{Text='Cafe update complete; safe to open';Color='DarkGreen'}
    }
    if($OpenAvailability){return @{Text='Cafe updated; Open Cafe unavailable';Color='DarkGoldenrod'}}
    return @{Text='Cafe update complete; Agent ready';Color='DarkGreen'}
}
function Update-HomeCafeUpdateTrayLabel($View,$Tick,$State,$Record,[long]$Now,[string]$OpenAvailability='') {
    if(-not $View['CafeUpdate']){return}
    $display=$null
    if(-not $State.Quitting -and $Tick['CafePendingUpdatePhase'] -ceq 'checking'){
        $display=@{Text='Cafe update check in progress';Color='DarkGoldenrod'}
    }elseif(-not $State.Quitting -and $Tick['CafePendingUpdatePhase'] -ceq 'updating'){
        $display=@{Text='Cafe update pending; wait to reopen';Color='DarkGoldenrod'}
    }elseif($Tick['CafeUpdateWitness'] -and $Tick['CafeUpdateClock'] -and -not $State.Quitting){
        $gate=Get-HomeCafeUpdateMenuGate $Tick $State $Record $Now
        $display=Get-HomeCafeUpdateDisplay $Tick.CafeUpdateWitness $Record $Now $Tick.CafeUpdateClock.ElapsedMilliseconds (Get-HomeCafeUpdateBusy $State) $OpenAvailability
        if($gate -ceq 'none' -and $Tick['CafeUpdateSettled'] -and $display -and $display['AwaitingReadiness']){
            $display=@{Text='Cafe updated; Agent readiness unavailable';Color='DarkGoldenrod'}
        }
    }
    $View.CafeUpdate.Visible=[bool]$display
    if($display){
        $View.CafeUpdate.Text=$display.Text
        $View.CafeUpdate.ForeColor=[Drawing.Color]::FromName($display.Color)
        return $display.Text
    }
}

function Update-HomeRemoteTrayStatus($View,$State,[long]$Started,$Tick,$Managed) {
    $now=[DateTime]::UtcNow.Ticks
    $record=@{version=1;pid=$PID;started=$Started;updated=$now;lastPoll=[long]$State.LastPoll
              paused=[bool]$State.Paused;connection=[string]$State.Connection;ready=[bool]($State.Ready -and -not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)));advancedBusy=[bool]$State.AdvancedBusy}
    if($PackageHash -cmatch '\A[a-f0-9]{64}\z'){$record.packageBuild=$PackageHash.Substring(0,12)}
    $record.lastWake=ConvertTo-HomeWakeSummary $State.LastWake ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $wakeKey=if($record.lastWake){'{0}:{1}' -f $record.lastWake.at,$record.lastWake.status}else{''}
    $text=if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){'Controller stopped; new actions blocked'}else{Get-HomeAgentSummary $record $true $now}
    $View.Status.Text=$text
    $View.Pause.Text=if($State.Paused){'Resume'}else{'Pause'}
    # NotifyIcon tooltips on .NET Framework are limited to 63 characters.
    $updateText=$null
    if($View['CafeUpdate']){
        $Tick.CafeUpdateRecord=$record
        $Tick.CafePendingUpdatePhase=Get-HomeCafePendingUpdatePhase $Managed $State
        if($text -ceq 'Controller stopped; new actions blocked'){$View.CafeUpdate.Visible=$false}
        else{$updateText=Update-HomeCafeUpdateTrayLabel $View $Tick $State $record $now}
    }
    $tooltip="Cafe Home Agent: "+$(if($updateText){$updateText}else{$text})
    $View.Icon.Text=$tooltip.Substring(0,[Math]::Min(63,$tooltip.Length))
    if($text -ne $Tick.LastText -or $wakeKey -ne $Tick.LastWakeKey -or ($now-$Tick.LastWrite) -ge [TimeSpan]::FromSeconds(3).Ticks){
        Write-HomeAgentSnapshot $record
        if($Managed){Write-HomeManagedHealth $Managed $State $now}
        $Tick.LastWrite=$now
        $Tick.LastText=$text
        $Tick.LastWakeKey=$wakeKey
    }
}

function New-CafeHomeAgentIcon {
    # Embedded ICO (16/20/24/32/48 px) from the Cafe dashboard favicon.
    # The verified one-file add-on never fetches artwork while running.
    $encoded=@"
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
rkJggg==
"@
    $stream=[IO.MemoryStream]::new([Convert]::FromBase64String($encoded),$false)
    try{
        $source=[Drawing.Icon]::new($stream,[Windows.Forms.SystemInformation]::SmallIconSize)
        try{return $source.Clone()}finally{$source.Dispose()}
    }finally{$stream.Dispose()}
}

function Write-HomeGitHubTrayTrialDiagnostic($Managed,[string]$Step,[string]$Code,$Failure=$null) {
    # Fixed codes only, no request/response contents, credentials, raw stack
    # traces, usernames, URLs or local file paths. Logging must not authorize.
    try {
        if($Step -cnotmatch '\A[A-Za-z]{1,32}\z' -or $Code -cnotmatch '\A[A-Za-z]{1,64}\z'){return}
        $detail=''
        if($Failure){
            $type=$Failure.Exception.GetType().Name
            $category=$Failure.CategoryInfo.Category.ToString()
            if($type -cmatch '\A[A-Za-z0-9_.-]{1,100}\z'){$detail+=' exception='+$type}
            if($category -cmatch '\A[A-Za-z]{1,40}\z'){$detail+=' category='+$category}
        }
        $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed'
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $Managed.Root -ine $root -or -not (Test-HomeManagedSafeItem $root -Directory)){return}
        $path=Join-Path $root 'controller-maintenance.log'
        if([IO.File]::Exists($path) -and -not (Test-HomeManagedSafeItem $path)){return}
        $file=[IO.FileStream]::new($path,'OpenOrCreate','Write','Read')
        try {
            if($file.Length -gt 256KB){return}
            $null=$file.Seek(0,[IO.SeekOrigin]::End)
            $line=('{0:o} TrayTrial {1} {2}{3}' -f [DateTime]::UtcNow,$Step,$Code,$detail)+[Environment]::NewLine
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes($line)
            $file.Write($bytes,0,$bytes.Length);$file.Flush()
        }finally{$file.Dispose()}
    }catch{}
}

function Confirm-HomeGitHubTrayUpdate($Managed,$Identity) {
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or
       -not $Managed.GitHubBoot.PSObject.Properties['UpdateTrial'] -or -not $Managed.GitHubBoot.UpdateTrial){return $true}
    $step='Trial'
    try{
        $trial=$Managed.GitHubBoot.UpdateTrial
        if($trial.Confirm -isnot [scriptblock] -or $trial.Nonce -cnotmatch '\A[a-f0-9]{64}\z'){
            Write-HomeGitHubTrayTrialDiagnostic $Managed $step InvalidTrial;return $false
        }
        $step='BeforePoll'
        if(($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -or -not (Test-HomeGitHubAgentDispatch $Managed -VerifyRelease)){
            Write-HomeGitHubTrayTrialDiagnostic $Managed $step DispatchNotVerified;return $false
        }
        if(Test-HomeAgentCS2Session){Write-HomeGitHubTrayTrialDiagnostic $Managed $step CS2Running;return $false}
        $step='Config'
        $paired=Read-HomeConfig
        Write-HomeGitHubTrayTrialDiagnostic $Managed $step Ready
        $step='Poll'
        $answer=Call-Home $paired.Origin $paired.Token '/device/v2/poll' @{ready=$false;allowed=@()}
        if(-not $answer){Write-HomeGitHubTrayTrialDiagnostic $Managed $step NoResponse;return $false}
        if($null -ne $answer.job){Write-HomeGitHubTrayTrialDiagnostic $Managed $step UnexpectedJob;return $false}
        Write-HomeGitHubTrayTrialDiagnostic $Managed $step NoJob
        $step='AfterPoll'
        if(Test-HomeAgentCS2Session){Write-HomeGitHubTrayTrialDiagnostic $Managed $step CS2Running;return $false}
        if(($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -or -not (Test-HomeGitHubAgentDispatch $Managed -VerifyRelease)){
            Write-HomeGitHubTrayTrialDiagnostic $Managed $step DispatchNotVerified;return $false
        }
        $step='Confirm'
        $result=& $trial.Confirm $Managed.Version $Managed.GitHubBoot.Slot.SourceSha $trial.Nonce ([DateTime]::UtcNow.Ticks) $PID
        $ok=($result -is [bool] -and $result)
        Write-HomeGitHubTrayTrialDiagnostic $Managed $step $(if($ok){'Confirmed'}else{'Rejected'})
        return $ok
    }catch{Write-HomeGitHubTrayTrialDiagnostic $Managed $step Failed $_;return $false}
}
function New-HomeLocalMaintenanceQuitSignal($Managed,[string]$Sid,[long]$Started) {
    # Same signed-in Windows owner only; no socket, dashboard command, process
    # termination, executable path or persistent request. A signal is one-shot.
    try{
        if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or
           $Managed.GitHubBoot.Record.owner -cne $Sid -or
           $Sid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Started -le 0 -or
           -not (Test-HomeGitHubAgentDispatch $Managed)){return}
        $owner=[Security.Principal.SecurityIdentifier]::new($Sid)
        $security=[Security.AccessControl.EventWaitHandleSecurity]::new()
        $security.SetOwner($owner)
        $security.SetAccessRuleProtection($true,$false)
        $security.AddAccessRule([Security.AccessControl.EventWaitHandleAccessRule]::new(
            $owner,[Security.AccessControl.EventWaitHandleRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
        $name='Local\CafeHomeMaintenanceQuit-'+$Sid+'-'+$PID+'-'+$Started
        $created=$false
        $handle=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,$name,[ref]$created,$security)
        if(-not $created){$handle.Dispose();return}
        return $handle
    }catch{return}
}

function New-HomeLocalPauseResumeSignal($Managed,[string]$Sid,[long]$Started,[ValidateSet('Pause','Resume')][string]$Action){
    try{
        if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or $Managed.GitHubBoot.Record.owner -cne $Sid -or
           $Sid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Started -le 0 -or -not (Test-HomeGitHubAgentDispatch $Managed)){return}
        $owner=[Security.Principal.SecurityIdentifier]::new($Sid)
        $security=[Security.AccessControl.EventWaitHandleSecurity]::new()
        $security.SetOwner($owner);$security.SetAccessRuleProtection($true,$false)
        $security.AddAccessRule([Security.AccessControl.EventWaitHandleAccessRule]::new($owner,[Security.AccessControl.EventWaitHandleRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
        $name='Local\CafeHomeLocal'+$Action+'-'+$Sid+'-'+$PID+'-'+$Started
        $created=$false
        $handle=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,$name,[ref]$created,$security)
        if(-not $created){$handle.Dispose();return}
        return $handle
    }catch{return}
}
function Update-HomeLocalPauseResume($Managed,$State,$View,$Wake,[ValidateSet('Pause','Resume')][string]$Action,[switch]$Remote){
    # Explicit target state, never a blind toggle. The existing worker checks
    # its normal Home Mode/permission/freshness gates again after wake.
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or $State.Quitting -or $State.ManagedInFlight -or
       $State.AdvancedBusy -or -not $View.Enabled -or -not(Test-HomeUnlockedDesktop) -or (Test-HomeAgentCS2Session)){return 'Refused'}
    $activity=$null
    try{
        $activity=Enter-HomeManagedActivity $Managed
        if(-not $activity){return 'Deferred'}
        if(-not(Test-HomeGitHubLauncherFence $Managed $activity) -or -not(Test-HomeUnlockedDesktop) -or (Test-HomeAgentCS2Session) -or
           ($Remote -and ((Get-HomeShutdownCS2State) -cne 'closed' -or -not (& $Managed.GitHubBoot.StillOwnsRoute)))){return 'Refused'}
        [Threading.Monitor]::Enter($State.SyncRoot)
        try{
            if($State.Quitting -or $State.ManagedInFlight -or $State.AdvancedBusy -or -not $View.Enabled){return 'Refused'}
            $desired=$Action -ceq 'Pause'
            if($State.Paused -eq $desired){return 'Already'}
            $State.Paused=$desired;$State.Ready=$false
        }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
        [void]$Wake.Set()
        return 'Applied'
    }catch{return 'Refused'}
    finally{if($activity){$activity.Dispose()}}
}

function Enter-HomeIdleDesktopFence($Managed) {
    $desktop=$null
    try{
        $sessionFile=Join-Path $Managed.Root 'desktop-session.lock'
        try{
            $attrs=[IO.File]::GetAttributes($sessionFile)
            if($attrs -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)){return}
        }catch [IO.FileNotFoundException]{}
        $desktop=[IO.FileStream]::new($sessionFile,'OpenOrCreate','ReadWrite','None')
        foreach($guard in @('desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            try{$null=[IO.File]::GetAttributes((Join-Path $Managed.Root $guard));return}
            catch [IO.FileNotFoundException]{}
        }
        $held=$desktop;$desktop=$null
        return $held
    }catch{return}
    finally{if($desktop){$desktop.Dispose()}}
}

function Request-HomeGitHubIdleYield($Managed,$State,$View,$Wake,$Context,[switch]$LocalQuit,[hashtable]$LocalQuitResult,$RemoteRestart=$null) {
    if(-not $LocalQuit -and ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed))){return}
    if($LocalQuitResult){$LocalQuitResult.Code='Refused'}
    # Fixed redacted refusal codes distinguish existing guards without changing authority.
    if(-not $Managed -or -not $Managed['GitHubStartupOnly']){if($LocalQuitResult){$LocalQuitResult.Code='ManagedUnavailable'};return}
    if(-not $LocalQuit -and -not $RemoteRestart -and (-not $Managed.GitHubBoot.PSObject.Properties['IdleUpdatePoll'] -or $Managed.GitHubBoot.IdleUpdatePoll -isnot [scriptblock])){return}
    if($State.Paused){if($LocalQuitResult){$LocalQuitResult.Code='Paused'};return}
    if($State.Quitting){if($LocalQuitResult){$LocalQuitResult.Code='Quitting'};return}
    if(-not $State.Ready){if($LocalQuitResult){$LocalQuitResult.Code='NotReady'};return}
    if($State.ManagedInFlight){if($LocalQuitResult){$LocalQuitResult.Code='ManagedJobBusy'};return}
    if($State.AdvancedBusy){if($LocalQuitResult){$LocalQuitResult.Code='AdvancedBusy'};return}
    if(-not $View.Enabled){if($LocalQuitResult){$LocalQuitResult.Code='SettingsBusy'};return}
    if(-not (Test-HomeUnlockedDesktop)){if($LocalQuitResult){$LocalQuitResult.Code='DesktopLocked'};return}
    if(Test-HomeAgentCS2Session){if($LocalQuitResult){$LocalQuitResult.Code='GameBusy'};return}
    $activity=$null
    $desktop=$null
    try{
        if(-not $LocalQuit -and -not $RemoteRestart){
            $available=& $Managed.GitHubBoot.IdleUpdatePoll
            if($available -isnot [bool] -or -not $available){return}
        }
        $activity=Enter-HomeManagedActivity $Managed
        if(-not $activity){if($LocalQuitResult){$LocalQuitResult.Code='ActivityBusy'};return}
        $desktop=Enter-HomeIdleDesktopFence $Managed
        if(-not $desktop){if($LocalQuitResult){$LocalQuitResult.Code='DesktopFenceUnavailable'};return}
        if(-not (Test-HomeGitHubLauncherFence $Managed $activity)){if($LocalQuitResult){$LocalQuitResult.Code='LauncherFenceRejected'};return}
        if(-not (Test-HomeUnlockedDesktop)){if($LocalQuitResult){$LocalQuitResult.Code='DesktopChanged'};return}
        if(Test-HomeAgentCS2Session){if($LocalQuitResult){$LocalQuitResult.Code='GameChanged'};return}
        [Threading.Monitor]::Enter($State.SyncRoot)
        try{
            if($State.Paused -or $State.Quitting -or -not $State.Ready -or $State.ManagedInFlight -or
               $State.AdvancedBusy -or -not $View.Enabled){if($LocalQuitResult){$LocalQuitResult.Code='StateChanged'};return}
            # The worker cannot claim work while we hold activity.lock. It
            # sees Quitting before either lock is released.
            if($RemoteRestart){
                if((Get-HomeShutdownCS2State) -cne 'closed' -or -not (& $Managed.GitHubBoot.StillOwnsRoute)){return}
                $RemoteRestart.Pair=Get-HomeManagedFileDigest $configPath
                if(-not $RemoteRestart.Pair){return}
                $Managed.GitHubBoot.RemoteCenter.Restart=$RemoteRestart
                $State.CenterRestart=$true
            }
            $State.Quitting=$true;$State.Ready=$false;$State.YieldForUpdate=(-not $LocalQuit -and -not $RemoteRestart)
        }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
        if($LocalQuitResult){$LocalQuitResult.Code='Accepted'}
        if($LocalQuit){Write-HomeGitHubTrayTrialDiagnostic $Managed LocalQuit Accepted}
        [void]$Wake.Set()
        $Context.ExitThread()
    }catch{if($LocalQuitResult){$LocalQuitResult.Code='GuardException'}}
    finally{if($desktop){$desktop.Dispose()};if($activity){$activity.Dispose()}}
}

function Invoke-HomeCenterRequest($Managed,$State,$View,$Wake,$Context,$Request) {
    $receipt=@{Id=$Request.Id;Action=$Request.Action;Origin=$Request.Origin;Token=$Request.Token;Result='center_deferred'}
    $pair=$null;$activity=$null;$desktop=$null
    try{
        if($Request.Clock.ElapsedMilliseconds -ge 12000 -or -not $View.Enabled -or -not $Managed -or
           -not $Managed['GitHubStartupOnly'] -or ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -or $State.Quitting -or $State.ManagedInFlight -or $State.AdvancedBusy -or
           -not (Test-HomeUnlockedDesktop) -or (Get-HomeShutdownCS2State) -cne 'closed'){return}
        if(-not (Test-HomeManagedSafeItem $configPath)){return}
        $pair=[IO.FileStream]::new($configPath,'Open','Read','Read')
        $fresh=Read-HomeConfig
        if($fresh.Origin -cne $Request.Origin -or $fresh.Token -cne $Request.Token -or
           $Request.Action -cnotin @(Read-HomeCenterPermissions)){return}
        if($Request.Action -ceq 'restart-agent'){
            Request-HomeGitHubIdleYield $Managed $State $View $Wake $Context -RemoteRestart $receipt
            return
        }
        $desktop=Enter-HomeIdleDesktopFence $Managed
        if(-not $desktop){return}
        if($Request.Action -cin @('pause-agent','resume-agent')){
            $desired=if($Request.Action -ceq 'pause-agent'){'Pause'}else{'Resume'}
            if((Update-HomeLocalPauseResume $Managed $State $View $Wake $desired -Remote) -cin @('Applied','Already')){
                $receipt.Result='center_confirmed'
            }
        }elseif($Request.Action -ceq 'check-updates' -and $State.Ready -and -not $State.Paused){
            $activity=Enter-HomeManagedActivity $Managed
            if(-not $activity -or -not (Test-HomeGitHubLauncherFence $Managed $activity) -or
               -not (Test-HomeUnlockedDesktop) -or (Get-HomeShutdownCS2State) -cne 'closed'){return}
            $bridge=$Managed.GitHubBoot.RemoteCenter
            if($bridge.Check -and (& $bridge.Check -RemoteRequest)){
                $State.CenterChecking=$receipt
                Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck DiscoveryAccepted
                $State.CenterUpdates=@{Origin=$Request.Origin;Token=$Request.Token;Clock=[Diagnostics.Stopwatch]::StartNew();
                                       Updates=@{cafe='checking';agent='checking'}}
                $receipt=$null
            }
        }
    }catch{}
    finally{
        if($desktop){$desktop.Dispose()}
        if($activity){$activity.Dispose()}
        if($pair){$pair.Dispose()}
        if($receipt -and -not $State.CenterRestart){
            if($receipt.Action -ceq 'check-updates'){Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck Deferred}
            $State.CenterReceipt=$receipt
        }
        $State.CenterRequest=$null
        [void]$Wake.Set()
    }
}

function Update-HomeLocalMaintenanceQuit($Managed,$State,$View,$Wake,$Context,[hashtable]$Request,[long]$Now,[bool]$SignalReceived) {
    # A one-shot local event can arrive during the short poll activity lock.
    # Retry only that exact busy gate, for a bounded time in this agent instance.
    # A changed job, game, desktop or permission guard cancels the request.
    if($SignalReceived -and -not $Request.Pending){
        $Request.Pending=$true
        $Request.Deadline=$Now+15000
    }
    if(-not $Request.Pending){return}
    if($Now -ge $Request.Deadline){
        $Request.Pending=$false
        Write-HomeGitHubTrayTrialDiagnostic $Managed LocalQuit ActivityTimeout
        return
    }
    $outcome=@{Code='Refused'}
    Request-HomeGitHubIdleYield $Managed $State $View $Wake $Context -LocalQuit -LocalQuitResult $outcome
    if($outcome.Code -ceq 'ActivityBusy'){return}
    $Request.Pending=$false
    if($outcome.Code -cne 'Accepted'){Write-HomeGitHubTrayTrialDiagnostic $Managed LocalQuit $outcome.Code}
}

function Invoke-HomeVerifiedTraySettingsHandoff($Managed,$State,$SettingsItem,[string]$Sid){
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -or -not $Managed.GitHubBoot.PSObject.Properties['SettingsHandoff'] -or
       -not $Managed.GitHubBoot.SettingsHandoff -or $Managed.GitHubBoot.SettingsHandoff.Poll -isnot [scriptblock]){return}
    $fence=@{Activity=$null;Mutex=$null;Held=$false}
    try{
        # The controller invokes this closure from a different module scope.
        # Retain actual FunctionInfo guards, not dynamic same-named functions.
        $unlocked=Get-Command Test-HomeUnlockedDesktop -CommandType Function -ErrorAction Stop
        $cs2=Get-Command Test-HomeAgentCS2Session -CommandType Function -ErrorAction Stop
        $dispatch=Get-Command Test-HomeGitHubAgentDispatch -CommandType Function -ErrorAction Stop
        $activity=Get-Command Enter-HomeManagedActivity -CommandType Function -ErrorAction Stop
        $verify=Get-Command Test-HomeGitHubLauncherFence -CommandType Function -ErrorAction Stop
        $eligible={param($phase)
            if(-not $SettingsItem.Enabled -or $State.Quitting -or $State.ManagedInFlight -or $State.AdvancedBusy -or
               -not (& $unlocked) -or (& $cs2) -or -not (& $dispatch $Managed)){return $false}
            if($phase -ceq 'Request'){return $true}
            if($phase -cne 'Commit'){return $false}
            # The only accepted handoff owns the same modal mutex and exact
            # activity fence while checking current idle/held launcher state.
            $fence.Activity= & $activity $Managed
            if(-not $fence.Activity -or -not (& $verify $Managed $fence.Activity)){return $false}
            $fence.Mutex=[Threading.Mutex]::new($false,('Local\CafeHomeRemoteSettings-'+$Sid))
            try{$fence.Held=$fence.Mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$fence.Held=$true}
            return ($fence.Held -and $SettingsItem.Enabled -and -not $State.Quitting -and -not $State.ManagedInFlight -and -not $State.AdvancedBusy -and
                    (& $unlocked) -and -not (& $cs2))
        }.GetNewClosure()
        $result=& $Managed.GitHubBoot.SettingsHandoff.Poll $eligible
        if($result -ceq 'Accepted' -and $fence.Held -and $fence.Activity){
            # Do not lock normal Agent polling for the lifetime of a modal.
            # The named mutex remains held on this same STA thread; the normal
            # Settings handler can recursively acquire it, but another window cannot.
            $fence.Activity.Dispose();$fence.Activity=$null
            $SettingsItem.PerformClick()
        }
    }catch{}
    finally{if($fence.Activity){$fence.Activity.Dispose()};if($fence.Held){$fence.Mutex.ReleaseMutex()};if($fence.Mutex){$fence.Mutex.Dispose()}}
}

function Get-HomeManagedStarterLifecycle($Managed) {
    if(-not $Managed -or -not $Managed['GitHubStartupOnly'] -or ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -or -not $Managed.GitHubBoot -or
       $Managed.GitHubBoot.Status -cne 'BootRuntimeVerifiedHeld' -or
       -not $Managed.GitHubBoot.PSObject.Properties['StarterLifecycle']){return}
    $route=$Managed.GitHubBoot.StarterLifecycle
    if($route -isnot [hashtable] -or $route['Start'] -isnot [scriptblock] -or
       $route['Arm'] -isnot [scriptblock] -or $route['Check'] -isnot [scriptblock]){return}
    return $route
}

function Update-HomeManagedStarterTrayReadiness($Route,[hashtable]$StarterUI){
    # A ticket is useful only while its fixed, verified lifecycle callback
    # still recognizes the selected Starter and a fresh receiver heartbeat.
    # Never retain a stale ticket after Off, removal or loss of authority.
    try{
        if(-not $StarterUI.Ticket){$StarterUI.Ticket=& $Route.Start}
        $checked=if($StarterUI.Ticket){& $Route.Check}else{$false}
        $StarterUI.Ready=($checked -is [bool] -and $checked)
    }catch{$StarterUI.Ready=$false}
    if(-not $StarterUI.Ready){$StarterUI.Ticket=$null}
    return [bool]$StarterUI.Ready
}

function Set-HomeManagedStarterQuitIntent([hashtable]$State,[bool]$Arm){
    [Threading.Monitor]::Enter($State.SyncRoot)
    try{
        if($State.Quitting -or ($Arm -and ($State.Paused -or $State.ManagedInFlight -or $State.AdvancedBusy))){return $false}
        $State.StarterQuitRequested=$Arm
        $State.Quitting=$true
        $State.Ready=$false
        return $true
    }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
}

function Complete-HomeManagedStarterQuit($Route,$Ticket,[hashtable]$State,[bool]$Drained,[bool]$GateHeld) {
    if(-not $Route -or -not $Ticket -or -not $State.StarterQuitRequested -or $State.YieldForUpdate -or
       -not $Drained -or -not $GateHeld -or $State.Paused -or $State.ManagedInFlight -or $State.AdvancedBusy){return}
    try{
        $evidence=@{ExplicitLocalQuit=$true;WorkerDrained=$Drained;JobIdle=$true;OwnerGateHeld=$GateHeld;NotPaused=$true}
        $null=& $Route.Arm $Ticket $evidence
    }catch{}
}

# BEGIN SHARED CONTROL CENTER HOST
function Open-CafePinnedControlCenter($Actions){
$k='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';$l=[Environment]::GetFolderPath('LocalApplicationData')
if(!$l -or [IO.Path]::GetFullPath($l) -ine $l -or !$l.StartsWith(([Environment]::GetFolderPath('UserProfile')+'\'),[StringComparison]::OrdinalIgnoreCase) -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($l)).DriveType -ne 'Fixed'){throw 'Unsafe Center.'}
$d=Join-Path $l 'CafeLauncher\ControlCenter'
foreach($p in "$d\Slots\$k\CafeControlCenter.ps1","$d\CafeControlCenter.ps1"){
$m=$false
for($a=$p;$a;$a=[IO.Path]::GetDirectoryName($a)){
try{$t=[IO.File]::GetAttributes($a)}catch [IO.FileNotFoundException],[IO.DirectoryNotFoundException]{$m=$true;continue}
if(($t -band 1024) -or [bool]($t -band 16) -ne ($a -ine $p)){throw 'Unsafe Center.'}
}
if($m){continue}
$f=[IO.File]::OpenRead($p)
try{
if($f.Length -lt 1 -or $f.Length -gt 128KB){throw 'Invalid size.'}
$b=([IO.BinaryReader]::new($f)).ReadBytes([int]$f.Length)
$s=[Security.Cryptography.SHA256]::Create()
try{$h=[BitConverter]::ToString($s.ComputeHash($b)).Replace('-','')}finally{$s.Dispose()}
if($h -ine $k){throw 'Unverified Center.'}
& ([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($b))) -LocalActions $Actions
return
}finally{$f.Dispose()}
}
throw 'Center unavailable.'
}
# END SHARED CONTROL CENTER HOST

function Get-HomeTrayOpenCafeAvailability($Managed,$State,[bool]$SettingsEnabled) {
    # This is a local entry into the existing verified Open Cafe route, not
    # a new remote job. Respect its current owner permission and held proofs.
    try{
        if(-not $Managed -or -not $Managed['GitHubStartupOnly']){return 'route_unavailable'}
        # The worker transfers a claimed Control Center request while
        # releasing its activity lease under this same synchronized state.
        # Capture the entire idle snapshot atomically, then release before
        # proof/desktop queries or launch. The caller rechecks after fencing.
        [Threading.Monitor]::Enter($State.SyncRoot)
        try{
            if(-not $SettingsEnabled -or $State.Quitting -or $State.ManagedInFlight -or $State.AdvancedBusy -or
               $State.CenterRequest -or $State.CenterChecking -or $State.CenterReceipt -or $State.CenterRestart){return 'busy'}
            if($State.Paused){return 'paused'}
        }finally{[Threading.Monitor]::Exit($State.SyncRoot)}
        if(-not (Test-HomeManagedDispatch $Managed) -or -not (Test-HomeUnlockedDesktop)){return 'not_ready'}
        if(Test-HomeAgentCS2Session){return 'blocked_cs2'}
        $config=Read-HomeConfig
        if('open-cafe' -cnotin $config.Allowed){return 'permission_missing'}
        return 'available'
    }catch{return 'not_ready'}
}

function Set-HomeTrayOpenCafeMenuItem($Item,[string]$Availability,[string]$UpdateGate) {
    if($UpdateGate -ceq 'checking'){
        $Item.Enabled=$false
        $Item.Text='Open Cafe (checking for update)'
        return
    }
    if($UpdateGate -ceq 'updating'){
        $Item.Enabled=$false
        $Item.Text='Open Cafe (is updating)'
        return
    }
    if($UpdateGate -cne 'none'){
        $Item.Enabled=$false
        $Item.Text='Open Cafe (update status unavailable)'
        return
    }
    # Update feedback can only restrict the original verified Open Cafe
    # route, never enable it independently of a fresh availability check.
    $Item.Enabled=($Availability -ceq 'available')
    $Item.Text=switch -CaseSensitive ($Availability){
        'available' {'Open Cafe'}
        'permission_missing' {'Open Cafe (enable Open Cafe in Settings)'}
        'busy' {'Open Cafe (busy)'}
        'paused' {'Open Cafe (resume Agent first)'}
        'blocked_cs2' {'Open Cafe (CS2 running)'}
        default {'Open Cafe (verified route unavailable)'}
    }
}

function Invoke-HomeTrayOpenCafe($Managed,$State,[bool]$SettingsEnabled) {
    $activity=$null
    try{
        $availability=Get-HomeTrayOpenCafeAvailability $Managed $State $SettingsEnabled
        if($availability -cne 'available'){return $availability}
        $activity=Enter-HomeManagedActivity $Managed
        if(-not $activity){return 'busy'}
        $availability=Get-HomeTrayOpenCafeAvailability $Managed $State $SettingsEnabled
        if($availability -cne 'available'){return $availability}
        # Same existing route and permission recheck, no synthetic job ID,
        # raw BAT, portable fallback, permission write or automatic retry.
        return (Start-HomeGitHubOpenCafe $Managed $activity)
    }catch{return 'not_ready'}
    finally{if($activity){$activity.Dispose()}}
}

function Show-HomeAgentTray($Managed) {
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
    $brandIcon=$null
    $menu=$null
    $timer=$null
    $context=$null
    $ownerGate=$null
    $starterRoute=$null
    $starterUI=@{Ticket=$null;Ready=$false}
    $armStarterItem=$null
    $localQuitSignal=$null;$localPauseSignal=$null;$localResumeSignal=$null
    $state=[hashtable]::Synchronized(@{CenterRequest=$null;CenterReceipt=$null;CenterRestart=$false;CenterChecking=$null;CenterUpdates=$null;CenterCheckReady=$false;Paused=$false;Quitting=$false;Ready=$false;LastPoll=[long]0;Connection='starting';LastWake=$null;AdvancedBusy=$false;ManagedInFlight=$false;ReportableError=$null;ErrorDedupKey=$null;YieldForUpdate=$false;StarterQuitRequested=$false;ParentDrainUncertain=$false;LocalSettingsBusy=$false;LocalCenterBusy=$false;LocalTrayActivityDepth=0})
    try{
        $ownerGate=Enter-HomeOwnerAgentMutex $sid
        if(-not $ownerGate){
            if($Managed -and $Managed['GitHubStartupOnly']){return 'VerifiedTrayAlreadyRunning'}
            return
        }
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){
            if($Managed -and $Managed['GitHubStartupOnly']){return 'VerifiedTrayAlreadyRunning'}
            return
        }
        if($Managed -and $Managed['GitHubStartupOnly']){
            $Managed['ParentExitObservation']=Open-HomeNativeParentExitObservation $Managed
        }
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $candidate=''
        $launcherSha=''
        if($Managed){
            $candidate=$Managed.Launcher
            $launcherSha=$Managed.LauncherSha256
        }else{
            try{
                if((Get-Item -LiteralPath $configPath -ErrorAction Stop).Length -le 16384){
                    $candidate=[string](Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).launcher
                }
            }catch{}
        }
        $agentPollIdentity=Get-HomeAgentPollIdentity $PackageHash $candidate $launcherSha
        if($Managed -and $Managed['GitHubStartupOnly']){
            $agentPollIdentity.Release=$Managed.Version
            $agentPollIdentity.Center=$true
        }
        $centerBridge=if($Managed -and $Managed['GitHubStartupOnly'] -and $Managed.GitHubBoot.PSObject.Properties['RemoteCenter']){
            $Managed.GitHubBoot.RemoteCenter
        }
        if($centerBridge -and $centerBridge.ConfirmRestart){
            if($centerBridge.ConfirmRestart.Pair -ceq (Get-HomeManagedFileDigest $configPath) -and
               'restart-agent' -cin @(Read-HomeCenterPermissions)){
                $state.CenterReceipt=$centerBridge.ConfirmRestart
            }
            $centerBridge.ConfirmRestart=$null
        }
        $state.CenterCheckReady=[bool]($centerBridge -and $centerBridge.Check)
        $wake=[Threading.AutoResetEvent]::new($false)
        $runspace=[RunspaceFactory]::CreateRunspace()
        $runspace.Open()
        $worker=[PowerShell]::Create()
        $worker.Runspace=$runspace
        # Transfer only the agent's fixed local helpers; the token stays within the worker's request flow.
        $functions=@('Test-HomeMode','Test-Origin','Call-Home','Test-HomeRemoteLauncherName','Test-HomeRemoteLauncherPath','Read-HomeConfig','Test-HomeManagedEnrollmentGuard','Get-HomeAgentArguments','Get-HomeStagedAgentArguments','Get-HomeAgentTaskIdentity','Get-HomeStartupAccount','Test-HomeStartupTaskOwner','Test-HomeLegacyCleanupTask','Disable-HomeRemote',
                     'Write-HomeRemoteLog','Test-HomeAgentCS2Session','Start-HomeAction','Test-HomeAgentDispatchAllowed',
                     'Test-CafeSteamFastPath','Get-CafeSteamPrimaryCandidates','Invoke-HomeSteamFastPath',
                     'Send-HomeAgentReceipt','Send-HomeAgentResult','ConvertTo-HomeWakeSummary','Test-HomeObservedParentExit','Test-HomeObservedParentDrainComplete','Invoke-HomeAgentWork','Test-HomeUnlockedDesktop',
                     'Test-HomeAdvancedJob','Test-HomeV2JobFields','Start-HomeAdvancedAction','Read-HomeDoAllDetail','Get-HomeAdvertisedActions','Invoke-HomeAgentPoll','Get-HomeCenterPoll','Test-HomeCenterJob','Set-CafeHomeAgentError')
        $functions+=@('Initialize-HomeCS2ProcessApi','Test-HomeCS2FixedFile','Read-HomeCS2SteamMetadata',
                      'Test-HomeCS2SteamImage','Get-HomeCS2SessionId','Get-HomeCS2SessionProcessIds','Open-HomeCS2SessionProcess',
                      'Clear-HomeCS2ForceTarget','Test-HomeCS2SessionJob','Start-HomeCS2SessionAction',
                      'Get-HomeShutdownCS2State','Invoke-HomeNormalShutdown','Start-HomeShutdownAction')
        if($Managed){
            $functions+=@('Test-HomeManagedSafeItem','Read-HomeManagedRecord','Get-HomeManagedFileDigest','Get-HomeManagedBootstrap',
                          'Test-HomeManagedRecordIdentity','Test-HomeManagedLaunch','Test-HomeManagedStop','Confirm-HomeManagedStop',
                          'Enter-HomeManagedActivity','Test-HomeManagedDispatch','Test-HomeGitHubAgentDispatch','Set-HomeManagedWorkerEnvironment',
                          'Read-HomeCenterPermissions','Write-HomeGitHubTrayTrialDiagnostic','Get-HomeManagedOpenCafeBootstrap','Start-HomeManagedOpenCafe','Start-HomeVerifiedNvidiaPanel','Test-HomeGitHubLauncherFence','Start-HomeGitHubOpenCafe')
        }
        $definitions=foreach($name in $functions){
            "function $name {"+[Environment]::NewLine+(Get-Command -Name $name -CommandType Function).Definition+[Environment]::NewLine+'}'
        }
        $entry=@'
param($shared,$signal,$locals,$managedWorker)
$ErrorActionPreference='Stop'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
foreach($key in $locals.Keys){Set-Variable -Name $key -Value $locals[$key]}
'@
        $entry=$entry+[Environment]::NewLine+($definitions -join [Environment]::NewLine)+[Environment]::NewLine+
@'
if($managedWorker -and -not $managedWorker['GitHubStartupOnly']){
    $modules=Get-HomeManagedBootstrap $managedWorker.Root
    if(-not $modules -or $modules.Count -ne 2){throw 'Managed Cafe bootstrap module verification failed.'}
    foreach($module in $modules){Import-Module $module -DisableNameChecking -ErrorAction Stop}
    $managedWorker.OpenCafeEnabled=$false
    $bridge=Get-HomeManagedOpenCafeBootstrap $managedWorker.Root
    if($bridge){
        try{
            Import-Module $bridge.Module -DisableNameChecking -ErrorAction Stop
            $managedWorker.OpenCafeEnabled=$true
        }catch{}
    }
}
Invoke-HomeAgentWork $shared $signal $managedWorker
'@
        [void]$worker.AddScript($entry).AddArgument($state).AddArgument($wake).AddArgument(@{
            root=$root; configPath=$configPath; settingsPath=$settingsPath; runKey=$runKey; runName=$runName
            agentPollIdentity=$agentPollIdentity
            actionsHome=$actionsHome; actionsBasic=$actionsBasic; actionsAdvanced=$actionsAdvanced; actionsSession=$actionsSession; actionsCenter=$actionsCenter; revokePending=$revokePending; psExe=$psExe
        }).AddArgument($Managed)
        $context=[Windows.Forms.ApplicationContext]::new()
        $menu=[Windows.Forms.ContextMenuStrip]::new()
        $tray=[Windows.Forms.NotifyIcon]::new()
        try{$brandIcon=New-CafeHomeAgentIcon}catch{}
        $tray.Icon=if($brandIcon){$brandIcon}else{[Drawing.SystemIcons]::Application}
        $tray.Text="Cafe Home Agent"
        $tray.ContextMenuStrip=$menu
        if($Managed -and $Managed['GitHubStartupOnly']){
            $previewStatus=$menu.Items.Add('GitHub-verified Home Agent')
            $previewStatus.Enabled=$false
        }
        $trayStatusItem=$menu.Items.Add('Agent starting')
        $trayStatusItem.Enabled=$false
        # A noninteractive status label, not a new command. Its color and
        # caption are both descriptive; chronological authority stays with
        # the existing verified controller and normal Open Cafe route.
        $cafeUpdateItem=[Windows.Forms.ToolStripLabel]::new()
        $cafeUpdateItem.Visible=$false
        [void]$menu.Items.Add($cafeUpdateItem)
        $openCafeItem=$menu.Items.Add('Open Cafe')
        $openCafeItem.Enabled=$false
        $pause=$menu.Items.Add('Pause')
        $settingsItem=$menu.Items.Add('Settings...')
        $controlCenterItem=$menu.Items.Add('Open Control Center')
        $openDashboard=$menu.Items.Add('Open dashboard')
        $openLogs=$menu.Items.Add('Open logs')
        $sendErrorReport=$menu.Items.Add('Send error report...')
        $reportMenuState=@{LastSubmitted=$null}
        $sendErrorReport.Add_Click({
            if(-not (Enter-HomeLocalTrayActivity $Managed $state)){return}
            $sendErrorReport.Enabled=$false
            try{Show-CafeHomeErrorReport $PackageHash $state.ReportableError $reportMenuState}
            finally{$sendErrorReport.Enabled=$true;Exit-HomeLocalTrayActivity $state}
        })
        $quit=$menu.Items.Add('Quit until sign-in or Start agent')
        $starterRoute=Get-HomeManagedStarterLifecycle $Managed
        if($starterRoute){
            $armStarterItem=$menu.Items.Add('Quit and allow Start agent')
            $armStarterItem.Visible=$false
            $armStarterItem.Enabled=$false
        }
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        try{$started=$proc.StartTime.ToUniversalTime().Ticks}finally{$proc.Dispose()}
        $tick=@{
            LastWrite=[long]0
            LastText=''
            LastWakeKey=''
        }
        # Modal Settings pumps tray timers, so retain exact controls instead of
        # resolving generic names such as $label through the nested callback's scope.
        $trayView=@{Status=$trayStatusItem;Pause=$pause;Icon=$tray;CafeUpdate=$cafeUpdateItem}
        $refresh={ Update-HomeRemoteTrayStatus $trayView $state $started $tick $Managed }
        $pause.Add_Click({
            $state.Paused=-not $state.Paused
            $state.Ready=$false
            if($armStarterItem){$armStarterItem.Enabled=($starterUI.Ready -and -not $state.Paused)}
            [void]$wake.Set()
            & $refresh
        })
        $settingsItem.Add_Click({
            if(-not (Enter-HomeLocalTrayActivity $Managed $state LocalSettingsBusy)){return}
            $settingsItem.Enabled=$false
            $quit.Enabled=$false
            if($armStarterItem){$armStarterItem.Enabled=$false}
            $settingsOutcome=if($Managed){'managed_launcher_unverified'}else{'configured_launcher_missing'}
            try{
                $launcher=Get-HomeTraySettingsLauncher $Managed
                if(-not $launcher){throw 'Tray settings launcher unavailable.'}
                $settingsOutcome='settings_dialog_failed'
                Show-HomeRemoteSettings $launcher -Managed $Managed
            }catch{
                Write-HomeRemoteLog 'tray-settings' $settingsOutcome
                $message=switch -CaseSensitive ($settingsOutcome){
                    'managed_launcher_unverified' {'The verified Managed Cafe launcher is unavailable. No other launcher was opened. Check the managed installation.'}
                    'configured_launcher_missing' {'The paired portable Cafe launcher is unavailable. Open CafeLauncher and choose Home PC Remote Control.'}
                    default {'Home Remote settings could not open from the tray. Check the local Cafe log.'}
                }
                [void][Windows.Forms.MessageBox]::Show($message,'Cafe Home Remote')
            }finally{
                Exit-HomeLocalTrayActivity $state LocalSettingsBusy
                $settingsItem.Enabled=$true
                $quit.Enabled=$true
                if($armStarterItem){$armStarterItem.Enabled=($starterUI.Ready -and -not $state.Paused)}
            }
        })
        $menu.Add_Opening({
            $tick.CafePendingUpdatePhase=Get-HomeCafePendingUpdatePhase $Managed $state
            $availability=Get-HomeTrayOpenCafeAvailability $Managed $state $settingsItem.Enabled
            # Only the existing fresh Open Cafe availability check can add
            # 'safe to open'; never broaden the command's own rechecks.
            if($tick['CafeUpdateRecord']){
                if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){$cafeUpdateItem.Visible=$false}
                else{$null=Update-HomeCafeUpdateTrayLabel $trayView $tick $state $tick.CafeUpdateRecord ([DateTime]::UtcNow.Ticks) $availability}
            }
            $gate=if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){'none'}
                else{Get-HomeCafeUpdateMenuGate $tick $state $tick['CafeUpdateRecord'] ([DateTime]::UtcNow.Ticks)}
            $tick.CafeUpdateMenuGate=$gate
            Set-HomeTrayOpenCafeMenuItem $openCafeItem $availability $gate
        })
        $openCafeItem.Add_Click({
            # Recheck the same local update fence before entering the action;
            # a stale enabled menu must not race the current readiness wait.
            $tick.CafePendingUpdatePhase=Get-HomeCafePendingUpdatePhase $Managed $state
            $gate=Get-HomeCafeUpdateMenuGate $tick $state $tick['CafeUpdateRecord'] ([DateTime]::UtcNow.Ticks)
            if($gate -cne 'none'){
                Set-HomeTrayOpenCafeMenuItem $openCafeItem 'busy' $gate
                return
            }
            if(-not (Enter-HomeLocalTrayActivity $Managed $state)){return}
            try{
                $openCafeItem.Enabled=$false
                $clock=[Diagnostics.Stopwatch]::StartNew()
                $result=Invoke-HomeTrayOpenCafe $Managed $state $settingsItem.Enabled
                $logResult=if($result -cin @('launch_requested','blocked_cs2','failed')){$result}else{'not_ready'}
                Write-HomeRemoteLog 'tray-open-cafe' $logResult $clock.ElapsedMilliseconds
                if($result -cne 'launch_requested'){
                    $message=switch -CaseSensitive ($result){
                        'blocked_cs2' {'Close CS2 before opening Cafe from the tray.'}
                        'permission_missing' {'The verified Open Cafe route requires Open Cafe to be allowed in Home Remote Settings.'}
                        'busy' {'Wait for the current Cafe or Home Agent action to finish.'}
                        'paused' {'Resume the Home Agent before opening Cafe from this tray route.'}
                        default {'Cafe launch was not confirmed. Check the PC before trying again. No other launcher was opened.'}
                    }
                    [void][Windows.Forms.MessageBox]::Show($message,'Cafe Home Remote')
                }
            }finally{Exit-HomeLocalTrayActivity $state}
        })
        $controlCenterItem.Add_Click({
            if(-not (Enter-HomeLocalTrayActivity $Managed $state LocalCenterBusy)){return}
            try{
                $idleProbe=Get-Command Test-HomeAgentCS2Session -CommandType Function
                $actions=@{
                    HomeSettings={$settingsItem.PerformClick()}.GetNewClosure()
                    Pause={$pause.PerformClick()}.GetNewClosure()
                    Quit={
                        if($state.ManagedInFlight -or $state.AdvancedBusy -or (& $idleProbe)){throw 'Wait for the active job or CS2.'}
                        $quit.PerformClick()
                    }.GetNewClosure()
                }
                Open-CafePinnedControlCenter $actions
            }catch{[void][Windows.Forms.MessageBox]::Show('The matching Control Center is not available. Cafe and its startup settings were not changed.','Cafe Control Center')}
            finally{Exit-HomeLocalTrayActivity $state LocalCenterBusy}
        })
        $openDashboard.Add_Click({
            if(-not (Enter-HomeLocalTrayActivity $Managed $state)){return}
            try{
                $origin=[string](Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).origin
                if(Test-Origin $origin){Start-Process -FilePath $origin -ErrorAction Stop}
            }catch{[void][Windows.Forms.MessageBox]::Show('The private dashboard address could not be opened.','Cafe Home Remote')}
            finally{Exit-HomeLocalTrayActivity $state}
        })
        $openLogs.Add_Click({
            if(-not (Enter-HomeLocalTrayActivity $Managed $state)){return}
            try{
                $log=Join-Path ([IO.Path]::GetTempPath()) 'CafeLauncher.log'
                if(Test-Path -LiteralPath $log -PathType Leaf){
                    $notepad=Join-Path $env:SystemRoot 'System32\notepad.exe'
                    Start-Process -FilePath $notepad -ArgumentList ('"'+$log+'"') -ErrorAction Stop
                }else{[void][Windows.Forms.MessageBox]::Show('The Cafe log has not been created yet.','Cafe Home Remote')}
            }catch{[void][Windows.Forms.MessageBox]::Show('The Cafe log could not be opened.','Cafe Home Remote')}
            finally{Exit-HomeLocalTrayActivity $state}
        })
        $quit.Add_Click({
            if(-not (Set-HomeManagedStarterQuitIntent $state $false)){return}
            [void]$wake.Set()
            $tray.Visible=$false
            $context.ExitThread()
        })
        if($armStarterItem){
            $armStarterItem.Add_Click({
                if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){return}
                $current=$false
                try{
                    if($starterUI.Ready -and $starterUI.Ticket){$checked=& $starterRoute.Check;$current=($checked -is [bool] -and $checked)}
                }catch{}
                if(-not $current){
                    $starterUI.Ready=$false;$starterUI.Ticket=$null
                    $armStarterItem.Visible=$false;$armStarterItem.Enabled=$false
                    $quit.Text='Quit until sign-in or local Start'
                    return
                }
                if(-not (Set-HomeManagedStarterQuitIntent $state $true)){return}
                [void]$wake.Set()
                $tray.Visible=$false
                $context.ExitThread()
            })
        }
        $timer=[Windows.Forms.Timer]::new()
        $timer.Interval=1000
        $idleUpdateClock=[Diagnostics.Stopwatch]::StartNew()
        $localQuitClock=[Diagnostics.Stopwatch]::StartNew()
        $localQuitRequest=@{Pending=$false;Deadline=[long]0}
        $starterClock=[Diagnostics.Stopwatch]::StartNew()
        $timer.Add_Tick({
            if($pending.IsCompleted){
                # Modal dialogs pump this timer; never tear down a local
                # operation that began before the parent loss was observed.
                if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed) -and (Test-HomeLocalTrayActivity $state)){return}
                $tray.Visible=$false
                if($settingsItem.Enabled){$context.ExitThread()}
                return
            }
            & $refresh
            # Only refresh open-menu eligibility on an actual phase
            # transition. The read-only optional status callback never polls.
            if($menu.Visible -and ($tick['CafeUpdateWitness'] -or $tick['CafePendingUpdatePhase'] -cne 'none' -or $tick['CafeUpdateMenuGate'] -cne 'none')){
                $gate=if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){'none'}
                    else{Get-HomeCafeUpdateMenuGate $tick $state $tick['CafeUpdateRecord'] ([DateTime]::UtcNow.Ticks)}
                if($gate -cne $tick['CafeUpdateMenuGate']){
                    $availability=Get-HomeTrayOpenCafeAvailability $Managed $state $settingsItem.Enabled
                    Set-HomeTrayOpenCafeMenuItem $openCafeItem $availability $gate
                    $tick.CafeUpdateMenuGate=$gate
                }
            }
            Invoke-HomeVerifiedTraySettingsHandoff $Managed $state $settingsItem $sid
            if(($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -and $armStarterItem){
                $starterUI.Ready=$false;$starterUI.Ticket=$null
                $armStarterItem.Enabled=$false;$armStarterItem.Visible=$false
                $quit.Text='Quit until sign-in or local Start'
            }
            if(-not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -and $armStarterItem -and $settingsItem.Enabled -and $starterClock.ElapsedMilliseconds -ge 8000){
                $starterClock.Restart()
                $null=Update-HomeManagedStarterTrayReadiness $starterRoute $starterUI
                $armStarterItem.Visible=$starterUI.Ready
                $armStarterItem.Enabled=($starterUI.Ready -and -not $state.Paused -and -not $state.AdvancedBusy -and -not $state.ManagedInFlight)
                $quit.Text=if($starterUI.Ready){'Quit until next sign-in'}else{'Quit until sign-in or local Start'}
            }
            if($localQuitSignal){
                Update-HomeLocalMaintenanceQuit $Managed $state $settingsItem $wake $context $localQuitRequest $localQuitClock.ElapsedMilliseconds ($localQuitSignal.WaitOne(0))
            }
            $pauseRequested=($localPauseSignal -and $localPauseSignal.WaitOne(0))
            $resumeRequested=($localResumeSignal -and $localResumeSignal.WaitOne(0))
            if($pauseRequested -xor $resumeRequested){
                $desired=if($pauseRequested){'Pause'}else{'Resume'}
                $null=Update-HomeLocalPauseResume $Managed $state $settingsItem $wake $desired
                & $refresh
            }
            if($state.CenterRequest){
                Invoke-HomeCenterRequest $Managed $state $settingsItem $wake $context $state.CenterRequest
                if($state.Quitting){return}
            }
            if($state.CenterChecking -and $centerBridge.Check){$null=& $centerBridge.Check -CollectRemote}
            if($state.CenterChecking -and $centerBridge.Outcome){
                $receipt=$state.CenterChecking
                $outcome=$centerBridge.Outcome
                $receipt.Result=if($outcome.Updates.cafe -ceq 'failed'){'center_failed'}else{'center_checked'}
                Write-HomeGitHubTrayTrialDiagnostic $Managed RemoteCheck $(if($receipt.Result -ceq 'center_failed'){'DiscoveryFailed'}else{'DiscoveryCompleted'})
                $state.CenterUpdates=@{Origin=$receipt.Origin;Token=$receipt.Token;Clock=[Diagnostics.Stopwatch]::StartNew();
                                       Updates=$outcome.Updates;StarterVersion=$outcome.StarterVersion}
                $centerBridge.Outcome=$null
                $state.CenterReceipt=$receipt
                $state.CenterChecking=$null
                [void]$wake.Set()
            }
            if($Managed -and $Managed['GitHubStartupOnly'] -and -not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)) -and $idleUpdateClock.ElapsedMilliseconds -ge 15000){
                $idleUpdateClock.Restart()
                Request-HomeGitHubIdleYield $Managed $state $settingsItem $wake $context
            }
        })
        # A candidate cannot dispatch while its update is unconfirmed.
        # Acquire the normal live agent mutexes and build the tray first,
        # then require a fresh paired maintenance poll from this same process.
        if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){return 'VerifiedTrayClosed'}
        # Ordinary startup also returns true from Confirm. Remember only
        # the presence of an actual Home runtime trial on this held boot.
        $cafeRuntimeTrial=($Managed -and $Managed['GitHubStartupOnly'] -and
            $Managed.GitHubBoot.PSObject.Properties['UpdateTrial'] -and $Managed.GitHubBoot.UpdateTrial -and
            (-not $Managed.GitHubBoot.PSObject.Properties['ControllerReview'] -or -not $Managed.GitHubBoot.ControllerReview))
        if(-not (Confirm-HomeGitHubTrayUpdate $Managed $agentPollIdentity)){
            if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){return 'VerifiedTrayClosed'}
            return 'VerifiedTrayTrialFailed'
        }
        if($cafeRuntimeTrial -and $PackageHash -cmatch '\A[a-f0-9]{64}\z'){
            $tick.CafeUpdateWitness=@{ConfirmedAt=[DateTime]::UtcNow.Ticks;Build=$PackageHash.Substring(0,12)}
            $tick.CafeUpdateClock=[Diagnostics.Stopwatch]::StartNew()
        }
        $localQuitSignal=New-HomeLocalMaintenanceQuitSignal $Managed $sid $started
        $localPauseSignal=New-HomeLocalPauseResumeSignal $Managed $sid $started Pause
        $localResumeSignal=New-HomeLocalPauseResumeSignal $Managed $sid $started Resume
        $pending=$worker.BeginInvoke()
        & $refresh
        $timer.Start()
        $tray.Visible=$true
        [Windows.Forms.Application]::Run($context)
        # A detached controller must never iterate as a restart/update yield.
        if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){return 'VerifiedTrayClosed'}
        if($state.CenterRestart){return 'VerifiedTrayRestartRequested'}
        if($state.YieldForUpdate){return 'VerifiedTrayYieldForUpdate'}
    }finally{
        if($held){
            if($timer){$timer.Stop();$timer.Dispose()}
            if($localQuitSignal){$localQuitSignal.Dispose()}
            if($localPauseSignal){$localPauseSignal.Dispose()}
            if($localResumeSignal){$localResumeSignal.Dispose()}
            if($tray){$tray.Visible=$false;$tray.Dispose()}
            if($brandIcon){$brandIcon.Dispose()}
            if($menu){$menu.Dispose()}
            if($context){$context.Dispose()}
            if($wake){
                $state.Quitting=$true
                [void]$wake.Set()
            }
            Remove-Item -LiteralPath $agentStatusPath -Force -ErrorAction SilentlyContinue
            $workerDrained=$false
            if($worker -and $pending){
                # Let in-flight work report its result. Quit does not interrupt an app already launched.
                try{
                    $finishLimit=if($Managed){343000}else{194000}
                    $finishedInTime=$pending.AsyncWaitHandle.WaitOne($finishLimit)
                    if(-not $finishedInTime){$worker.Stop()}
                    [void]$worker.EndInvoke($pending)
                    $workerDrained=($finishedInTime -and -not $worker.HadErrors)
                }catch{}
            }
            if($worker){$worker.Dispose()}
            if($runspace){$runspace.Dispose()}
            if($wake){$wake.Dispose()}
            if(-not ($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed))){Complete-HomeManagedStarterQuit $starterRoute $starterUI.Ticket $state $workerDrained ([bool]$ownerGate)}
            if($Managed -and $Managed['ParentExitObservation']){
                try{$Managed['ParentExitObservation'].Process.Dispose()}finally{$Managed['ParentExitObservation']=$null}
            }
        }
        # Runspace disposal above must finish before giving another session
        # permission to advertise ready or run commands.
        if($held){$mutex.ReleaseMutex()}
        $mutex.Dispose()
        if($ownerGate){try{$ownerGate.ReleaseMutex()}finally{$ownerGate.Dispose()}}
    }
}

function Save-HomeCenterPermissions($Selected) {
    $pair=$null
    $temp=$null
    try{
        if(-not (Test-HomeManagedSafeItem $configPath)){throw 'Pairing unavailable.'}
        $pair=[IO.FileStream]::new($configPath,'Open','Read','Read')
        $digest=Get-HomeManagedFileDigest $configPath
        if(-not $digest){throw 'Pairing unavailable.'}
        $consent=Join-Path $root 'ControlCenter.json'
        $allowed=@($Selected | Where-Object {$_ -cin $actionsCenter} | Select-Object -Unique)
        if(-not $allowed.Count -and -not [IO.File]::Exists($consent)){return}
        $temp=$consent+'.'+[guid]::NewGuid().ToString('N')
        [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject @{schema=1;pair=$digest;allowed=$allowed} -Compress),
            [Text.UTF8Encoding]::new($false))
        if([IO.File]::Exists($consent)){
            if(-not (Test-HomeManagedSafeItem $consent)){throw 'Control Center settings unavailable.'}
            [IO.File]::Replace($temp,$consent,[NullString]::Value)
        }else{[IO.File]::Move($temp,$consent)}
    }finally{
        if($pair){$pair.Dispose()}
        if($temp){[IO.File]::Delete($temp)}
    }
}

function Save-HomeRemoteAllowed($Selected,[switch]$SaveCenter) {
    if(-not (Test-HomeMode)){throw 'Home PC is disabled.'}
    $existing=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if(-not $existing -or -not $existing.PSObject.Properties['allowed']){throw 'No paired actions to update.'}
    $normal=@($Selected | Where-Object {$_ -cin $actionsHome} | Select-Object -Unique)
    if(@($existing.allowed).Count -ne $normal.Count -or @($existing.allowed | Where-Object {$_ -cnotin $normal}).Count){
        $existing.allowed=$normal
        $temp=$configPath+'.'+[guid]::NewGuid().ToString('N')
        try{
            [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject $existing -Depth 16 -Compress),[Text.UTF8Encoding]::new($false))
            # Never create a config if the agent unpaired while Settings was open.
            [IO.File]::Replace($temp,$configPath,[NullString]::Value)
        }finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
    }
    if($SaveCenter){Save-HomeCenterPermissions $Selected}
}

function Get-HomeReadinessProcessState([string]$Name) {
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$session=$self.SessionId}finally{$self.Dispose()}
    $other=$false
    $unknown=$false
    $running=$false
    foreach($process in @(Get-Process -Name $Name -ErrorAction SilentlyContinue)){
        try{
            if(-not $process.HasExited){
                if($process.SessionId -eq $session){$running=$true}else{$other=$true}
            }
        }catch{$unknown=$true}
        finally{$process.Dispose()}
    }
    if($running){return 'running'}
    if($unknown){return 'unknown'}
    if($other){return 'other-session'}
    return 'closed'
}

function Test-HomeReadinessSteamSession {
    # Only check whether Steam reports a session, never use or return the ID.
    try{
        $flag=Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Valve\Steam\ActiveProcess' -Name 'ActiveUser' -ErrorAction Stop
        return (($flag -is [int] -or $flag -is [long]) -and $flag -ne 0)
    }catch{return $false}
}

function Test-HomeReadinessFaceitProfile([string]$Profile) {
    # Return only a boolean; do not reveal the configured account name, load a
    # helper, decrypt credentials, or invoke the actual Do All verifier.
    try{
        if((Get-Item -LiteralPath $settingsPath -ErrorAction Stop).Length -gt 1MB){return $false}
        $settings=Get-Content -LiteralPath $settingsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $names=$settings.FaceitAccountNames
        if($names){
            $entry=$names.PSObject.Properties[$Profile]
            if($entry){return ($entry.Value -is [string] -and $entry.Value -cmatch '^[A-Za-z0-9_-]{1,32}\z')}
        }
        # Match the launcher's built-in profile default without copying its account name.
        return $Profile -ceq 'FabMode'
    }catch{return $false}
}

function Get-HomeReadinessLauncherState([string]$Configured,[string]$LauncherPath,$Managed) {
    # A managed readiness check follows the same verified route as its Settings
    # host. The pairing's historical portable BAT is not a managed selector.
    if($Managed){
        try{
            $path=Get-HomeTraySettingsLauncher $Managed
            if($path -and $path -ieq $LauncherPath -and (Test-HomeRemoteLauncherPath $path -DoAll)){return 'Ready'}
        }catch{}
        return 'ManagedUnverified'
    }
    if((Test-Path Function:Test-CafeGitHubHomeSettingsLaunch) -or $env:CAFE_MANAGED_LAUNCH -or $env:CAFE_SHARED_VERIFIED_PAYLOAD){
        try{
            if(Test-Path Function:Test-CafeGitHubHomeSettingsLaunch){
                $verified=Test-CafeGitHubHomeSettingsLaunch
                if($verified -is [bool] -and $verified -and $LauncherPath -and $LauncherPath -ieq $env:CAFE_SCRIPT -and
                   (Test-HomeRemoteLauncherPath $LauncherPath -DoAll)){return 'Ready'}
            }
        }catch{}
        return 'ManagedUnverified'
    }
    if(Test-HomeRemoteLauncherPath $Configured -DoAll){return 'Ready'}
    return 'PortableUnavailable'
}

function Get-HomeReadinessReport([string]$Profile,[string]$LauncherPath,$Managed) {
    if($Profile -cnotin @('FabMode','ArliMode','BrileMode','ArmlMode','OliMode','Provmode')){
        return 'Choose the same Cafe profile you plan to use from the dashboard.'
    }
    try{
        if((Get-Item -LiteralPath $configPath -ErrorAction Stop).Length -gt 16384){throw 'Invalid configuration.'}
        $config=Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if(-not $config){throw 'Invalid configuration.'}
    }catch{return 'Pair this PC first, or reopen Settings if pairing has just changed.'}
    $needed=[ordered]@{'do-all'='Do All';'logfc'='FACEIT login (logFc)';'apply-profile'='Apply Profile';
                       'apply-graphics'='Apply Graphics';'play-exec'='Play + Exec'}
    foreach($action in $needed.Keys){
        if($action -cnotin @($config.allowed)){return ('Enable '+$needed[$action]+' and press Save allowed actions.')}
    }
    switch -CaseSensitive (Get-HomeReadinessLauncherState ([string]$config.launcher) $LauncherPath $Managed){
        'Ready' {}
        'ManagedUnverified' {return 'The verified Managed Cafe launcher is unavailable or incompatible with Do All. Check the managed installation.'}
        default {return 'Update the paired Cafe launcher before using Do All.'}
    }
    $record=Read-HomeAgentSnapshot
    if(-not $record){return 'Start Cafe Home Agent and wait for a dashboard check-in.'}
    if($record.paused -eq $true){return 'Resume Cafe Home Agent in the system tray.'}
    if($record.advancedBusy -eq $true){return 'Wait for the active Play or FACEIT action to finish.'}
    $freshness=Get-HomeAgentConnectionFreshness $record ([DateTime]::UtcNow.Ticks)
    if(-not $freshness.Local -or -not $freshness.Dashboard -or
       $record.connection -cin @('unreachable','rejected') -or $record.ready -ne $true){
        return 'The agent is not ready. Check the connection status in Settings and keep this Windows session unlocked.'
    }
    $cs2=Get-HomeReadinessProcessState 'cs2'
    if($cs2 -ceq 'running'){return 'Close CS2 in this Windows session first.'}
    if($cs2 -ceq 'unknown'){return 'CS2 state could not be verified. Check that CS2 is closed.'}
    switch -CaseSensitive (Get-HomeReadinessProcessState 'steam'){
        'closed' {
            # Do not search shares, unusual paths, or use the broader launch
            # fallback from this passive check.
            if(-not (Get-CafeSteamPrimaryCandidates -LocalOnly)){
                return 'Steam is closed, and the check did not find it in the usual local locations. Open Steam on this PC or check its installation.'
            }
            if('open-steam' -cin @($config.allowed)){
                return 'Steam is closed. Do All can try to open it; sign-in is not verified. Open Steam and verify sign-in first to avoid waiting.'
            }
            return 'Steam is closed. Open it on this PC; Do All cannot open it without the Open Steam permission.'
        }
        'other-session' {return 'Steam is open in a different Windows session. Open it in this session before using Do All.'}
        'unknown' {return 'Steam state could not be verified. Open Steam in this Windows session and check sign-in.'}
    }
    if(-not (Test-HomeReadinessSteamSession)){
        return 'Steam is open, but sign-in is not verified. Check the Steam window on this PC.'
    }
    if(-not (Test-HomeReadinessFaceitProfile $Profile)){
        return 'Check the FACEIT account name configured for this profile in Cafe Settings.'
    }
    $ac=Get-HomeReadinessProcessState 'faceitclient'
    if($ac -in @('closed','other-session')){
        return 'FACEIT Anti-Cheat is not detected in this Windows session. Open it here and check that it shows Connected.'
    }
    return 'FACEIT readiness: Not verified. Check the selected account in Chrome and in FACEIT Anti-Cheat, and confirm Anti-Cheat says Connected.'
}

function Add-HomeReadinessControls($Form,[string]$LauncherPath,$Managed) {
    $profile=New-Object Windows.Forms.ComboBox
    $profile.Location=New-Object Drawing.Point(15,523)
    $profile.Size=New-Object Drawing.Size(225,28)
    $profile.DropDownStyle='DropDownList'
    $profile.AccessibleName='Cafe profile for Do All readiness'
    $profile.Items.AddRange([object[]]@('Choose profile for readiness','FabMode','ArliMode','BrileMode','ArmlMode','OliMode','Provmode'))
    $profile.SelectedIndex=0
    $Form.Controls.Add($profile)
    $button=New-Object Windows.Forms.Button
    $button.Text='Check Readiness'
    $button.Location=New-Object Drawing.Point(250,519)
    $button.Size=New-Object Drawing.Size(168,32)
    $button.Tag=@{Profile=$profile;Form=$Form;Launcher=$LauncherPath;Managed=$Managed}
    $button.Add_Click({
        param($sender,$eventArgs)
        $context=$sender.Tag
        $name=[string]$context.Profile.SelectedItem
        try{$message=Get-HomeReadinessReport $name $context.Launcher $context.Managed}
        catch{$message='Readiness could not be verified. Check the launcher and Cafe Home Agent locally.'}
        $title=if($context.Profile.SelectedIndex -gt 0){'Do All readiness - '+$name}else{'Do All readiness'}
        Show-HomeReadinessResult $context.Form $title $message
    })
    $Form.Controls.Add($button)
}

function Show-HomeReadinessResult($Form,[string]$Title,[string]$Message) {
    [void][Windows.Forms.MessageBox]::Show($Form,$Message,$Title,'OK','Information')
}


function Get-HomeAgentStartWaitingText([bool]$WaitingForGame,[bool]$GameRunning) {
    if(-not $WaitingForGame){return ''}
    if($GameRunning){return 'Waiting for CS2 to close. Your agent has not been switched.'}
    return 'CS2 is closed. Click Start agent to finish the update.'
}

# Publisher approval is independent of the installer files. This is the
# Cafe production package publisher fingerprint, not Windows Authenticode.
function Get-HomeManagedSetupPublisherPin {
    return '150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
}

function Open-HomeManagedSetupInput([string]$Path,[int]$Maximum,$Handles) {
    if(-not (Test-HomeManagedSafeItem $Path)){throw 'Unsafe managed setup input.'}
    $file=[IO.FileStream]::new($Path,'Open','Read','Read')
    $Handles.Add($file)
    if($file.Length -lt 1 -or $file.Length -gt $Maximum){throw 'Invalid managed setup input size.'}
    return $file
}

function Read-HomeManagedSetupInput([IO.FileStream]$File) {
    $buffer=[byte[]]::new([int]$File.Length)
    for($offset=0;$offset -lt $buffer.Length;){
        $n=$File.Read($buffer,$offset,$buffer.Length-$offset)
        if($n -lt 1){throw 'Truncated managed setup input.'}
        $offset+=$n
    }
    return ,$buffer
}

function Get-HomeManagedSetupDigest($BytesOrStream) {
    $hasher=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hasher.ComputeHash($BytesOrStream)).Replace('-','').ToLowerInvariant()}
    finally{$hasher.Dispose()}
}

function Get-HomeManagedSetupApproval([string]$Entry,[string]$PublisherPin,$Handles) {
    $key=Join-Path $Entry 'home-setup-publisher.xml'
    $manifest=Join-Path $Entry 'home-setup-controller.json'
    $sig=Join-Path $Entry 'home-setup-controller.sig'
    $exe=Join-Path $Entry 'CafeManagedUpdateHost.exe'
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $publicBytes=Read-HomeManagedSetupInput (Open-HomeManagedSetupInput $key 8192 $Handles)
    if((Get-HomeManagedSetupDigest $publicBytes) -cne $PublisherPin){throw 'Unexpected managed setup publisher.'}
    $meta=Read-HomeManagedSetupInput (Open-HomeManagedSetupInput $manifest 4096 $Handles)
    $signature=Read-HomeManagedSetupInput (Open-HomeManagedSetupInput $sig 512 $Handles)
    $rsa=[Security.Cryptography.RSACng]::new()
    try{
        $rsa.FromXmlString($utf.GetString($publicBytes))
        if($rsa.KeySize -lt 3072 -or -not $rsa.VerifyData($meta,$signature,[Security.Cryptography.HashAlgorithmName]::SHA256,
            [Security.Cryptography.RSASignaturePadding]::Pkcs1)){throw 'Managed setup signature could not be verified.'}
    }finally{$rsa.Dispose()}
    $policy=ConvertFrom-Json -InputObject ($utf.GetString($meta)) -ErrorAction Stop
    if($null -eq $policy -or $policy -isnot [pscustomobject] -or @($policy.PSObject.Properties).Count -ne 5 -or
        'schema' -cnotin $policy.PSObject.Properties.Name -or 'scope' -cnotin $policy.PSObject.Properties.Name -or
        'version' -cnotin $policy.PSObject.Properties.Name -or 'sha256' -cnotin $policy.PSObject.Properties.Name -or
        'bytes' -cnotin $policy.PSObject.Properties.Name -or
        $policy.schema -isnot [int] -or $policy.schema -ne 1 -or $policy.scope -cne 'CafeHomeMigrationController' -or
        $policy.version -isnot [string] -or $policy.version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or
        $policy.sha256 -isnot [string] -or $policy.sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
        ($policy.bytes -isnot [int] -and $policy.bytes -isnot [long])){
        throw 'Unexpected managed setup release policy.'
    }
    $binary=Open-HomeManagedSetupInput $exe 32MB $Handles
    if($binary.Length -ne $policy.bytes -or (Get-HomeManagedSetupDigest $binary) -cne $policy.sha256){
        throw 'Managed setup did not match the approved controller.'
    }
    return $exe
}

function Get-HomeManagedSettingsState([string]$Root,$Managed) {
    if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){return 'GitHubManagedNeedsReview'}
    # The active tray or verified desktop controller can establish status.
    # In the desktop runspace the controller supplies this live lease gate;
    # mere record presence, environment markers or a portable BAT cannot.
    if(Test-Path Function:Test-CafeGitHubHomeSettingsLaunch){
        try{
            $desktopVerified=Test-CafeGitHubHomeSettingsLaunch
            if($desktopVerified -is [bool] -and $desktopVerified){return 'GitHubManagedActive'}
        }catch{}
    }
    if($Managed -and $Managed['GitHubStartupOnly']){
        if(Test-HomeGitHubAgentDispatch $Managed -VerifyRelease){return 'GitHubManagedActive'}
        return 'GitHubManagedNeedsReview'
    }
    if($Root){
        try{
            $null=[IO.File]::GetAttributes((Join-Path $Root 'github-home-active.v1'))
            return 'GitHubManagedNeedsReview'
        }catch [IO.FileNotFoundException]{}catch [IO.DirectoryNotFoundException]{}catch{
            return 'GitHubManagedNeedsReview'
        }
    }
    return 'LegacySetup'
}

function Set-HomeManagedSettingsStatus($Button,$Label,[string]$State) {
    switch -CaseSensitive ($State){
        'GitHubManagedActive' {
            $Button.Enabled=$false
            $Button.Text='Already on Managed Cafe'
            $Label.Text='This PC is already using GitHub-verified Managed Home. No switch is needed.'
        }
        'GitHubManagedNeedsReview' {
            $Button.Enabled=$false
            $Button.Text='Check Managed Cafe status'
            $Label.Text='A Managed Home setup record exists or could not be checked. Open Settings from the Cafe Home Agent tray to check its status.'
        }
        default {
            $Button.Enabled=$true
            $Button.Text='Switch to managed Cafe'
            $Label.Text='Available when the verified Home installer is installed.'
        }
    }
}

function Start-HomeManagedSetupFromSettings([string]$LauncherPath,$Managed) {
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not (Test-HomeMode) -or -not (Test-HomeUnlockedDesktop)){
            return 'NotEligible'
        }
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local -or
            ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($local))).DriveType -ne [IO.DriveType]::Fixed){return 'NotEligible'}
        $id=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{
            if($id.IsSystem -or ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
                return 'NotEligible'
            }
        }finally{$id.Dispose()}
        $root=Join-Path $local 'CafeLauncher\Managed'
        $setupState=Get-HomeManagedSettingsState $root $Managed
        if($setupState -cne 'LegacySetup'){return $setupState}
        $paired=Get-HomeRemoteConfiguredLauncher
        if(-not $paired -or $paired -ine $LauncherPath -or (Test-Path -LiteralPath $revokePending)){return 'UsePairedLauncher'}
        $entry=Join-Path $root 'entry'
        if(Test-Path -LiteralPath (Join-Path $root 'migration.json')){return 'AlreadyManagedOrNeedsReview'}
        if(Test-HomeAgentCS2Session){return 'WaitingForCS2'}
        if(-not (Test-Path -LiteralPath (Join-Path $entry 'CafeManagedUpdateHost.exe') -PathType Leaf)){return 'InstallerNotAvailable'}
        try{$exe=Get-HomeManagedSetupApproval $entry (Get-HomeManagedSetupPublisherPin) $held}
        catch{return 'InstallerNotVerified'}
        # The controller owns explicit local consent, idle checks, sign-in
        # ownership, runtime signatures, the candidate check-in and rollback.
        # This entry point cannot supply any route, credentials, or command.
        if(Test-HomeAgentCS2Session){return 'WaitingForCS2'}
        if(-not (Test-HomeUnlockedDesktop) -or (Get-HomeRemoteConfiguredLauncher) -ine $LauncherPath -or
            (Test-Path -LiteralPath $revokePending)){return 'NotEligible'}
        $setupState=Get-HomeManagedSettingsState $root $Managed
        if($setupState -cne 'LegacySetup'){return $setupState}
        $start=[Diagnostics.ProcessStartInfo]::new($exe,'--home-migrate')
        $start.UseShellExecute=$false
        $start.WorkingDirectory=$entry
        foreach($key in @($start.EnvironmentVariables.Keys)){
            if($key -like 'CAFE_*'){$start.EnvironmentVariables.Remove($key)}
        }
        $proc=[Diagnostics.Process]::Start($start)
        if(-not $proc){return 'LaunchFailed'}
        $proc.Dispose()
        return 'InstallerOpened'
    }catch{return 'LaunchFailed'}
    finally{foreach($file in $held){$file.Dispose()}}
}


function Show-HomeRemoteSettings {
    param([string]$LauncherPath,$Managed)
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $dialogLock=[Threading.Mutex]::new($false,('Local\CafeHomeRemoteSettings-'+$sid))
    $dialogHeld=$false
    $handoff=@{Requested=$false}
    try{
        try{$dialogHeld=$dialogLock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$dialogHeld=$true}
        if(-not $dialogHeld){
            [void][Windows.Forms.MessageBox]::Show('Home Remote settings is already open.','Cafe Home Remote')
            return
        }

if(-not (Test-HomeMode)){throw 'Select Home PC in CafeLauncher first.'}
if(-not (Test-HomeRemoteLauncherPath $LauncherPath)){throw 'A local Cafe launcher .bat that supports Home Remote is required.'}

$form=New-Object Windows.Forms.Form
$form.Text='Cafe Home Remote'
$form.StartPosition='CenterScreen'
$form.ClientSize=New-Object Drawing.Size(540,686)
$form.AutoScroll=$true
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
$allowedList.Size=New-Object Drawing.Size(505,157)
$allowedList.CheckOnClick=$true
$allowedList.AccessibleName='Desktop actions allowed from the phone'
$showCenter=[bool]($Managed -and $Managed['GitHubStartupOnly'] -and $Managed.GitHubBoot.PSObject.Properties['RemoteCenter'])
$actionsSettings=if($showCenter){$actionsHome+$actionsCenter}else{$actionsHome}
$pairedSelection=$null
if(Test-Path -LiteralPath $configPath -PathType Leaf){
    try{
        $existing=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        $pairedSelection=@($existing.allowed)
        if($showCenter){$pairedSelection+=@(Read-HomeCenterPermissions)}
    }catch{$pairedSelection=@()}
}
$labels=@('Open Steam','Open NVIDIA Control Panel','Open Cafe','Detect PC',
          'Apply Profile','Apply Graphics','Play + Exec','FACEIT login (logFc)','Set up Repeek','Do All (requires logFc and all three Play permissions)',
          'Close CS2','End CS2 task (requires separate confirmation)','Shut down gaming PC (normal shutdown)',
          'Pause Home Agent from Control Center','Resume Home Agent from Control Center',
          'Restart Home Agent from Control Center','Check for updates from Control Center')
for($index=0;$index -lt $actionsSettings.Count;$index++){
    $action=$actionsSettings[$index]
    $checked=if($null -eq $pairedSelection){$action -cin $actionsBasic}else{$action -cin $pairedSelection}
    [void]$allowedList.Items.Add($labels[$index],[bool]$checked)
}
$form.Controls.Add($allowedList)
$allowedHint=New-Object Windows.Forms.Label
$allowedHint.Location=New-Object Drawing.Point(15,300)
$allowedHint.Size=New-Object Drawing.Size(510,36)
$allowedHint.Text=if($showCenter){
    'Control Center actions are off by default. Windows must be unlocked and idle, with CS2 closed.'
}else{
    'Play, FACEIT and session controls are off by default and need an unlocked desktop. Close CS2 first before using Play or FACEIT.'
}
$form.Controls.Add($allowedHint)
$saveAllowed=New-Object Windows.Forms.Button
$saveAllowed.Text='Save allowed actions'
$saveAllowed.Location=New-Object Drawing.Point(15,340)
$saveAllowed.Size=New-Object Drawing.Size(170,32)
$form.Controls.Add($saveAllowed)
$saveAllowed.Add_Click({
    try{
        $selected=@(foreach($index in $allowedList.CheckedIndices){$actionsSettings[$index]})
        Save-HomeRemoteAllowed $selected -SaveCenter:$showCenter
        $info.Text='Allowed actions saved. The PC stays paired.'
    }catch{$info.Text='Could not save allowed actions. Check that Home PC is still paired.'}
})
$localStatus=New-Object Windows.Forms.Label
$localStatus.Location=New-Object Drawing.Point(15,384)
$localStatus.Size=New-Object Drawing.Size(510,38)
$localStatus.AccessibleName='Local agent and dashboard status'
$form.Controls.Add($localStatus)
$powerHistory=New-Object Windows.Forms.Label
$powerHistory.Location=New-Object Drawing.Point(15,425)
$powerHistory.Size=New-Object Drawing.Size(510,38)
$powerHistory.AccessibleName='Last power-on check history'
$form.Controls.Add($powerHistory)
$startAgent=New-Object Windows.Forms.Button
$startAgent.Text='Start agent'
$startAgent.Location=New-Object Drawing.Point(15,474)
$startAgent.Size=New-Object Drawing.Size(145,32)
$startAgent.Tag=[long]0
$form.Controls.Add($startAgent)
$updateStatus=New-Object Windows.Forms.Label
$updateStatus.Location=New-Object Drawing.Point(174,474)
$updateStatus.Size=New-Object Drawing.Size(346,38)
$updateStatus.AccessibleName='Home Agent update status'
$form.Controls.Add($updateStatus)
$startWait=[pscustomobject]@{WaitingForGame=$false}
Add-HomeReadinessControls $form $LauncherPath $Managed
$refreshHomeStatus={
    $paired=Test-Path -LiteralPath $configPath -PathType Leaf
    $saveAllowed.Enabled=$paired
    $install.Enabled=-not $paired
    $record=Read-HomeAgentSnapshot
    $now=[DateTime]::UtcNow.Ticks
    $starting=([long]$startAgent.Tag -gt $now)
    $startAgent.Text=if(Test-HomeSettingsManagedLifecycle $Managed){'Start Agent help'}else{'Start agent'}
    $startAgent.Enabled=($paired -and -not $record -and -not $starting)
    $history=if($paired -and $record){$record.lastWake}else{$null}
    $powerHistory.Text=Format-HomeWakeSummary $history ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $updateStatus.Text=''
    if(-not $paired){$localStatus.Text='Not paired. The agent is not running.';return}
    if($record){
        $startAgent.Tag=[long]0
        $summary=Get-HomeAgentSummary $record $true $now
        $seconds=[Math]::Floor(($now-[long]$record.lastPoll)/[TimeSpan]::TicksPerSecond)
        $last=if([long]$record.lastPoll -le 0 -or $seconds -lt 0){'No successful dashboard check-in yet.'}
              elseif($seconds -gt 120){'Last successful dashboard check-in: over 2 minutes ago.'}
              else{"Last successful dashboard check-in: $seconds s ago."}
        $localStatus.Text=$summary+[Environment]::NewLine+$last
        if($record.packageBuild -cne $PackageHash.Substring(0,12)){
            $updateStatus.Text='Previous agent running. To apply the update, Quit it when idle, then click Start agent.'
        }
    }elseif($startWait.WaitingForGame){
        $cs2Active=Test-HomeAgentCS2Session
        $updateStatus.Text=Get-HomeAgentStartWaitingText $true $cs2Active
        if($cs2Active){
            $localStatus.Text='Paired. Agent update paused to avoid interrupting your game.'
            $startAgent.Enabled=$false
            $startAgent.Text='Waiting for CS2'
        }else{
            $localStatus.Text='Paired. Ready to finish the agent update.'
        }
    }elseif($starting){$localStatus.Text='Starting the paired agent; waiting for its local tray status...'}
    elseif([long]$startAgent.Tag -gt 0){$localStatus.Text='The agent did not start. Try Start agent again; pairing is retained.'}
    else{$localStatus.Text=if(Test-HomeSettingsManagedLifecycle $Managed){'Paired, but the tray agent is not running. '+(Get-HomeManagedLifecycleGuidance Start)}else{'Paired, but the tray agent is not running. Use Start agent to reconnect.'}}
}
$startAgent.Add_Click({
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Start;return}
    $startWait.WaitingForGame=$false
    try{
        switch -CaseSensitive (Start-HomeAgent -EnableSignIn) {
            'managed_requires_verified_start' {$info.Text=Get-HomeManagedLifecycleGuidance Start}
            'started' {$startAgent.Tag=[DateTime]::UtcNow.AddSeconds(10).Ticks;$info.Text='Starting Cafe Home Agent.'}
            'agent_running' {$info.Text='The existing agent is still running. When idle, Quit it in the tray, then click Start agent.'}
            'cs2_running' {
                $startAgent.Tag=[long]0
                $startWait.WaitingForGame=$true
                $info.Text='Cafe will not switch agents while CS2 is running.'
            }
        }
    }catch{
        $startAgent.Tag=[DateTime]::UtcNow.Ticks
        $info.Text='Could not start Home Remote. Check the installed add-on and startup task; pairing was not changed.'
    }
    & $refreshHomeStatus
})
$switchManaged=New-Object Windows.Forms.Button
$switchManaged.Location=New-Object Drawing.Point(15,620)
$switchManaged.Size=New-Object Drawing.Size(203,33)
$form.Controls.Add($switchManaged)
$managedStatus=New-Object Windows.Forms.Label
$managedStatus.Location=New-Object Drawing.Point(230,615)
$managedStatus.Size=New-Object Drawing.Size(294,54)
$managedStatus.AccessibleName='Managed Cafe setup status'
$form.Controls.Add($managedStatus)
$local= [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$managedSettingsRoot=if($local){Join-Path $local 'CafeLauncher\Managed'}
Set-HomeManagedSettingsStatus $switchManaged $managedStatus (Get-HomeManagedSettingsState $managedSettingsRoot $Managed)
$switchManaged.Add_Click({
    $result=Start-HomeManagedSetupFromSettings $LauncherPath $Managed
    switch -CaseSensitive ($result) {
        'GitHubManagedActive' {Set-HomeManagedSettingsStatus $switchManaged $managedStatus $result}
        'GitHubManagedNeedsReview' {Set-HomeManagedSettingsStatus $switchManaged $managedStatus $result}
        'InstallerOpened' {$managedStatus.Text='Installer opened. Review the switch in its window.'}
        'InstallerNotAvailable' {$managedStatus.Text='The verified Home installer is not installed. Your current setup is unchanged.'}
        'InstallerNotVerified' {$managedStatus.Text='Could not verify the Home installer. Nothing was switched.'}
        'WaitingForCS2' {$managedStatus.Text='Waiting for CS2 to close. Then click Switch to managed Cafe again.'}
        'UsePairedLauncher' {$managedStatus.Text='Open Home Remote settings from the Cafe copy paired to this PC.'}
        'AlreadyManagedOrNeedsReview' {$managedStatus.Text='Managed setup already has a record. It was not changed.'}
        'NotEligible' {$managedStatus.Text='Unlock Windows and use Cafe in Home PC mode without administrator rights.'}
        default {$managedStatus.Text='Could not open the Home installer. Nothing was switched.'}
    }
})

if(-not $Managed -and (Test-Path Function:Test-CafeGitHubHomeSettingsLaunch)){
    $verified=Test-CafeGitHubHomeSettingsLaunch
    if($verified -is [bool] -and $verified){
        $form.ClientSize=New-Object Drawing.Size(540,740)
        $openTray=New-Object Windows.Forms.Button
        $openTray.Text='Open Starter setup in tray'
        $openTray.SetBounds(15,678,245,32)
        $openTray.Enabled=(Test-Path Function:Request-CafeGitHubHomeTraySettings)
        $trayHint=New-Object Windows.Forms.Label
        $trayHint.SetBounds(270,674,252,56)
        $trayHint.Text='Or right-click Cafe Home Agent in the system tray and choose Settings.'
        $form.Controls.AddRange(@($openTray,$trayHint))
        $openTray.Add_Click({$handoff.Requested=$true;$form.Close()})
    }
}

if($Managed -and $Managed['GitHubStartupOnly'] -and $Managed.GitHubBoot -and
   $Managed.GitHubBoot.PSObject.Properties['StarterSetup'] -and $Managed.GitHubBoot.StarterSetup -is [scriptblock]){
    $form.ClientSize=New-Object Drawing.Size(540,775)
    $starterButton=New-Object Windows.Forms.Button
    $starterButton.Text='Enable Home Starter'
    $starterButton.SetBounds(15,678,203,32)
    $starterLabel=New-Object Windows.Forms.Label
    $starterLabel.AccessibleName='Home Starter setup status'
    $starterLabel.SetBounds(230,675,292,74)
    $starterLabel.Text='Optional. Start the Agent from your private dashboard after a deliberate Quit. Uses your existing pairing.'
    $form.Controls.AddRange(@($starterButton,$starterLabel))
    $starterButton.Add_Click({
        if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){$starterLabel.Text='The Controller stopped. Restart the Agent locally before Starter setup.';return}
        $starterButton.Enabled=$false
        $starterLabel.Text='Checking for a verified published Starter release...'
        $starterLabel.Refresh()
        $form.UseWaitCursor=$true
        try{
            $outcome=& $Managed.GitHubBoot.StarterSetup $form
            $starterLabel.Text=switch -CaseSensitive ($outcome){
                'Declined' {'Nothing changed.'}
                'LegacyStarterSeparate' {'An older Starter is still present. Use the separate Home Starter removal controls; setup did not touch it.'}
                'LegacyMigrationReviewUnavailable' {'The older Starter retirement proof could not be verified for this setup. Nothing was enabled; keep historical files and check the local Starter settings.'}
                'VerifiedReleaseUnavailable' {'A compatible published Starter could not be verified. Nothing was enabled. Try again when a verified release is available.'}
                'PrivateServeProofRequired' {'The current pairing could not verify the private dashboard. Nothing was enabled.'}
                'AlreadyExistsOrOff' {'Starter is already installed, turned off, or needs local recovery. Setup will not overwrite it.'}
                'PartialStarterRecoveryRequired' {'An interrupted setup retained a local receipt. Do not retry, delete files or unpair. Separate verified recovery is required.'}
                'PartialStarterStateUnverified' {'Starter records cannot be verified. Keep existing files and pairing; no setup was attempted.'}
                'RegisteredStartRequested' {'Starter installed. Close Settings, quit the Agent normally, then Start Home Agent locally. After restart, wait for Quit and allow Start agent.'}
                'RegisteredStartNotVerified' {'Starter installed; listener not confirmed. Restart the Agent normally using local Start Home Agent, then check status. Do not run setup again.'}
                'UnusedRegistrationRetired' {'Unused registration cleared. Choose Enable Home Starter again to continue.'}
                'EnrollmentUnknownReviewRequired' {'Setup could not confirm private dashboard registration. It will not retry automatically.'}
                'LiveReceiverNotVerified' {'The trial did not check in. A local receipt may remain. Do not retry setup; separate recovery is required.'}
                'ScopedReceiptInert' {'Setup left an inactive local receipt. Do not retry or remove files; verified recovery is required.'}
                'EnrollmentUnconfirmed' {'Setup could not confirm enrollment. Keep existing files and pairing; do not retry automatically.'}
                'DeferredBusy' {'Wait until the current action finishes and close CS2. No startup task was changed.'}
                'NotAuthorized' {'Setup could not verify the local Home Agent and pairing. Keep your current pairing; nothing was enabled.'}
                'StartupDisabled' {'Enable the Home Agent startup option first, then try again.'}
                default {'Setup could not finish. Your Home Agent and pairing were not changed.'}
            }
        }catch{$starterLabel.Text='Setup could not finish. Your Home Agent and pairing were not changed.'}
        finally{$form.UseWaitCursor=$false;$starterButton.Enabled=$true}
    })
    # Advanced build-only pilot preparation remains a controller review route, not a production Settings button.
    if($Managed.GitHubBoot.PSObject.Properties['StarterRetirement'] -and $Managed.GitHubBoot.StarterRetirement -is [scriptblock]){
        $form.ClientSize=New-Object Drawing.Size(540,821)
        $starterOff=New-Object Windows.Forms.Button
        $starterOff.Text='Turn off phone Start Agent'
        $starterOff.SetBounds(15,765,244,32)
        $starterRemove=New-Object Windows.Forms.Button
        $starterRemove.Text='Remove Home Starter'
        $starterRemove.SetBounds(266,765,256,32)
        $form.Controls.AddRange(@($starterOff,$starterRemove))
        $retirementAction={
            param($choice)
            if($Managed -and $Managed['ParentExitObservation'] -and (Test-HomeObservedParentExit $Managed)){$starterLabel.Text='The Controller stopped. Restart the Agent locally before Starter changes.';return}
            $starterOff.Enabled=$false
            $starterRemove.Enabled=$false
            try{
                $status=& $Managed.GitHubBoot.StarterRetirement $form $choice
                $starterLabel.Text=switch -CaseSensitive ($status){
                    'NotApproved' {'Nothing changed.'}
                    'PartialStarterRecoveryRequired' {'Interrupted setup is not an active enrollment. Normal Remove cannot recover it; keep the files and pairing.'}
                    'PartialStarterStateUnverified' {'Starter records cannot be verified. No removal was attempted.'}
                    'LocalOffRemoteUnconfirmed' {'Starter is off locally; remote revocation not confirmed.'}
                    'LocalOffRemovedRemoteConfirmed' {'Optional Starter removed and its dashboard registration retired.'}
                    'LocalOffAlreadyRemovedRemoteConfirmed' {'Optional Starter already removed; dashboard registration retired.'}
                    'LocalOffRemovalBusyRemoteUnconfirmed' {'Starter is off locally. Waiting for helper exit; retry removal later.'}
                    'LocalOffRemovalIncompleteRemoteUnconfirmed' {'Starter is off locally. Removal incomplete; retry after review.'}
                    'DeferredBusy' {'Wait until the current action finishes. Nothing was changed.'}
                    default {'Starter ownership could not be verified. Your Home Agent and pairing were not changed.'}
                }
            }catch{$starterLabel.Text='Could not verify Starter retirement.'}
            finally{$starterOff.Enabled=$true;$starterRemove.Enabled=$true}
        }
        $starterOff.Add_Click({& $retirementAction Off})
        $starterRemove.Add_Click({& $retirementAction Remove})
    }
}

$homeStatusTimer=[Windows.Forms.Timer]::new()
$homeStatusTimer.Interval=1000
$homeStatusTimer.Add_Tick({& $refreshHomeStatus})

$install=New-Object Windows.Forms.Button
$install.Text='Pair and enable'
$install.Location=New-Object Drawing.Point(15,571)
$install.Size=New-Object Drawing.Size(145,36)
$form.Controls.Add($install)
$disable=New-Object Windows.Forms.Button
$disable.Text='Unpair PC'
$disable.AccessibleName='Unpair this PC from the dashboard'
$disable.Location=New-Object Drawing.Point(180,571)
$disable.Size=New-Object Drawing.Size(185,36)
$form.Controls.Add($disable)
$remove=New-Object Windows.Forms.Button
$remove.Text='Remove add-on'
$remove.Location=New-Object Drawing.Point(379,571)
$remove.Size=New-Object Drawing.Size(141,36)
$form.Controls.Add($remove)
$remove.Add_Click({
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Remove;return}
    $confirmed=[Windows.Forms.MessageBox]::Show('Disable remote control and remove the local add-on?','Cafe Home Remote','YesNo','Question')
    if($confirmed -ne [Windows.Forms.DialogResult]::Yes){return}
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Remove;return}
    if(-not (Disable-HomeRemote)){
        [void][Windows.Forms.MessageBox]::Show('Stopped locally. Unpair the PC on the dashboard to revoke Power On.','Cafe Home Remote')
    }
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Remove;return}
    Remove-Item -LiteralPath (Join-Path $root 'HomeRemote.ps1') -Force -ErrorAction SilentlyContinue
    foreach($package in @(Get-ChildItem -LiteralPath $root -File -ErrorAction SilentlyContinue)){
        if($package.Name -cmatch '\AHomeRemote-[a-f0-9]{64}\.ps1\z' -and
           -not ($package.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            Remove-Item -LiteralPath $package.FullName -Force -ErrorAction SilentlyContinue
        }
    }
    $form.Close()
})
$disable.Add_Click({
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Unpair;return}
    $confirmed=[Windows.Forms.MessageBox]::Show(
        $form,'Unpair this PC from the dashboard? This stops the agent, removes its sign-in task, and requires a new pairing secret to reconnect. For a temporary stop, use Pause or Quit in the tray.',
        'Unpair PC','YesNo','Warning','Button2')
    if($confirmed -ne [Windows.Forms.DialogResult]::Yes){return}
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Unpair;return}
    if(Disable-HomeRemote){$info.Text='Unpaired. Use Pair PC on the dashboard to reconnect.'}
    else{$info.Text='Stopped locally. Unpair the PC on the dashboard to revoke access there.'}
    $tokenBox.Clear()
})
$install.Add_Click({
    if((Test-HomeSettingsManagedLifecycle $Managed) -or -not (Test-HomeLegacyCleanupTask)){$info.Text=Get-HomeManagedLifecycleGuidance Pair;return}
    $token=$tokenBox.Text.Trim()
    $origin=$originBox.Text.Trim().TrimEnd('/')
    $setupStarted=$false
    try{
        if(-not (Test-HomeMode) -or (Test-Path -LiteralPath $configPath -PathType Leaf)){throw 'Pairing is already configured or Home PC is disabled.'}
        $selected=@(foreach($index in $allowedList.CheckedIndices){$actionsSettings[$index]})
        $pairing=Call-Home $origin $token '/device/enroll' @{}
        $token=[string]$pairing.token
        if($token -cnotmatch '^[A-Za-z0-9_-]{43}$'){throw 'Invalid device credential.'}
        $setupStarted=$true
        if(Test-HomeManagedEnrollmentGuard){throw 'Managed enrollment appeared; no local pairing was written.'}
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $encrypted=ConvertFrom-SecureString (ConvertTo-SecureString -String $token -AsPlainText -Force)
        $temp=$configPath+'.'+[guid]::NewGuid().ToString('N')
        try{
            [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject @{origin=$origin;secret=$encrypted;launcher=$LauncherPath;allowed=@($selected | Where-Object {$_ -cin $actionsHome})} -Compress))
            if([IO.File]::Exists($configPath)){[IO.File]::Replace($temp,$configPath,[NullString]::Value)}
            else{[IO.File]::Move($temp,$configPath)}
        }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
        $null=Start-HomeAgent
        $startAgent.Tag=[DateTime]::UtcNow.AddSeconds(10).Ticks
        & $refreshHomeStatus
        Remove-Item -LiteralPath $revokePending -ErrorAction SilentlyContinue
        $info.Text='Paired. Refresh the dashboard to confirm Cafe ready.'
    }catch{
        if($setupStarted -and -not (Test-HomeManagedEnrollmentGuard) -and (Test-HomeLegacyCleanupTask)){
            Remove-ItemProperty -LiteralPath $runKey -Name $runName -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $runName -Confirm:$false -ErrorAction SilentlyContinue
            if(Test-Path -LiteralPath $configPath){[void](Disable-HomeRemote)}
        }
        if($setupStarted){try{$null=Call-Home $origin $token '/device/revoke' @{}}catch{}}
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
    # Only hand off after closing the Desktop modal and releasing its mutex.
    if($handoff.Requested){
        $request='Unavailable'
        try{if(Test-Path Function:Request-CafeGitHubHomeTraySettings){$request=Request-CafeGitHubHomeTraySettings}}catch{}
        if($request -cne 'Accepted'){
            $text=if($request -ceq 'UnconfirmedDoNotRetry'){'The tray Settings request was not confirmed. Check if it opened before trying again.'}else{'The tray Settings request is unavailable. Start Cafe Home Agent if needed, then right-click its tray icon and choose Settings.'}
            [void][Windows.Forms.MessageBox]::Show($text,'Cafe Home Remote')
        }
    }
}


function Invoke-HomeGitHubPreSwitchCheckIn([string]$Version,[string]$Nonce,[string]$Digest,[switch]$Hold) {
    if($Hold -and -not [Console]::IsInputRedirected){throw 'A held check-in requires a controller-owned input pipe.'}
    # This invocation never enters the tray or dispatches a command. The
    # independently verified controller holds the runtime while launching it.
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $Nonce -cnotmatch '\A[a-f0-9]{64}\z' -or $Digest -cnotmatch '\A[a-f0-9]{64}\z' -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){throw 'Invalid verified Home check-in parameters.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){throw 'Home check-in needs the active Windows profile.'}
    $folder=Join-Path $local ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$Version)
    $expected=Join-Path $folder 'HomeRemote.ps1'
    if($PSCommandPath -ine $expected -or (Get-HomeManagedFileDigest $expected) -cne $Digest){
        throw 'Home check-in must run from the exact verified Home slot.'
    }
    $process=[Diagnostics.Process]::GetCurrentProcess()
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $gate=$null
    $legacyMutex=$null
    $legacyHeld=$false
    try{
        if($process.SessionId -eq 0 -or -not $identity.IsAuthenticated -or $identity.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Home check-in needs the signed-in non-elevated account.'
        }
        $gate=Enter-HomeOwnerAgentMutex $identity.User.Value
        if(-not $gate){throw 'Existing Home Agent still owns the account.'}
        $legacyMutex=[Threading.Mutex]::new($false,('Local\CafeHomeRemote-'+$identity.User.Value))
        try{$legacyHeld=$legacyMutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$legacyHeld=$true}
        if(-not $legacyHeld){throw 'Existing Home Agent still owns the Windows session.'}
        if(-not (Test-HomeManagedSafeItem $settingsPath) -or -not (Test-HomeMode) -or
           -not (Test-HomeManagedSafeItem $configPath) -or (Test-Path -LiteralPath $revokePending)){
            throw 'The current account has no eligible Home pairing.'
        }
        try{
            $agentPollIdentity=@{Build=$Digest.Substring(0,12);Release=$Version}
            $configuration=Read-HomeConfig
            $answer=Call-Home $configuration.Origin $configuration.Token '/device/v2/poll' @{ready=$false;allowed=@()}
        }catch{throw 'Home pairing check-in failed.'}
        if(-not $answer -or $null -ne $answer.job){throw 'Expected a successful non-dispatch check-in.'}
        $receipt=[ordered]@{nonce=$Nonce;BuildVersion=$Version;AgentSha256=$Digest;ProcessId=$PID
            ProcessStartedUtcTicks=$process.StartTime.ToUniversalTime().Ticks
            LastSuccessfulPollUtcTicks=[DateTime]::UtcNow.Ticks;Connected=$true}|ConvertTo-Json -Compress
        if($Hold){
            # The child holds both worker mutexes until its controller closes
            # stdin. EOF also releases them if the controller crashes. The
            # input is never parsed as a command and cannot enable dispatch.
            [Console]::Out.WriteLine($receipt)
            [Console]::Out.Flush()
            # A .NET input writer can emit an encoding preamble even when
            # no command was written. Wait for EOF, not the first byte.
            for($i=0;$i -lt 256;$i++){
                if([Console]::In.Read() -eq -1){break}
            }
        }else{return $receipt}
    }finally{
        if($legacyMutex){if($legacyHeld){$legacyMutex.ReleaseMutex()};$legacyMutex.Dispose()}
        if($gate){$gate.ReleaseMutex();$gate.Dispose()}
        $identity.Dispose()
        $process.Dispose()
    }
}
function New-HomeGitHubStartupContext($Boot,[string]$Digest) {
    if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not $Boot.Slot -or
       $Boot.HandoffLock -isnot [IO.FileStream] -or -not $Boot.HandoffLock.CanWrite -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return}
    $slot=$Boot.Slot
    if($slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Family -cne 'Home' -or
       $slot.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){return}
    $managed=Join-Path $local 'CafeLauncher\Managed'
    $expected=Join-Path $local ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$slot.Version)
    if($Boot.HandoffLock.Name -ine (Join-Path $managed 'github-home-handoff.lock') -or
       $PSCommandPath -ine (Join-Path $expected 'HomeRemote.ps1') -or $slot.AgentPath -ine $PSCommandPath -or
       $slot.LauncherPath -ine (Join-Path $expected 'cafe.bat') -or
       $slot.LauncherSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       (Get-HomeManagedFileDigest $slot.LauncherPath) -cne $slot.LauncherSha256 -or
       (Get-HomeManagedFileDigest $PSCommandPath) -cne $Digest -or
       -not (Test-HomeManagedSafeItem $settingsPath) -or -not (Test-HomeMode) -or
       -not (Test-HomeManagedSafeItem $configPath) -or (Test-Path -LiteralPath $revokePending)){return}
    foreach($required in @($slot.AgentPath,$slot.LauncherPath)){
        if(@($slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $required}).Count -ne 1){return}
    }
    $process=[Diagnostics.Process]::GetCurrentProcess()
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        if($process.SessionId -eq 0 -or -not $identity.IsAuthenticated -or $identity.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return}
    }finally{$identity.Dispose();$process.Dispose()}
    return @{Root=$managed;Version=$slot.Version;Launcher=$slot.LauncherPath;LauncherSha256=$slot.LauncherSha256;GitHubStartupOnly=$true
        GitHubBoot=$Boot;ProcessId=$PID;Agent=$slot.AgentPath;Digest=$Digest}
}

if($GitHubProbeHold -and -not $PSBoundParameters.ContainsKey('GitHubProbeNonce')){throw 'Held check-in must use the probe entry.'}
if($PSBoundParameters.ContainsKey('VerifiedGitHubBoot')){
    if($Mode -cne 'Agent' -or $ManagedRoot -or $ManagedVersion -or $ManagedNonce -or $LauncherPath -or
       $PSBoundParameters.ContainsKey('GitHubProbeNonce')){throw 'Conflicting verified Home tray arguments.'}
    $context=New-HomeGitHubStartupContext $VerifiedGitHubBoot $PackageHash
    if(-not $context){throw 'A committed GitHub Home boot with held verified files is required.'}
    $result=Show-HomeAgentTray $context
    if($result -cin @('VerifiedTrayAlreadyRunning','VerifiedTrayTrialFailed','VerifiedTrayYieldForUpdate','VerifiedTrayRestartRequested')){return $result}
    return 'VerifiedTrayClosed'
}
if($PSBoundParameters.ContainsKey('GitHubProbeNonce')){
    if($Mode -cne 'Agent' -or $ManagedRoot -or $ManagedNonce -or $LauncherPath){throw 'Conflicting Home check-in arguments.'}
    try{Invoke-HomeGitHubPreSwitchCheckIn $ManagedVersion $GitHubProbeNonce $PackageHash -Hold:$GitHubProbeHold;exit 0}
    catch{[Console]::Error.WriteLine('Verified Home check-in rejected.');exit 1}
}

if($ManagedRoot -or $ManagedVersion -or $ManagedNonce){
    if($Mode -cne 'Agent'){throw 'Managed Cafe arguments are only for the verified agent.'}
    $managedContext=New-HomeManagedContext $ManagedRoot $ManagedVersion $ManagedNonce $PackageHash
    if(-not $managedContext){throw 'Managed Cafe launch or bootstrap verification failed.'}
    Show-HomeAgentTray $managedContext
    return
}
if($Mode -ceq 'Agent'){
    Show-HomeAgentTray
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if($Mode -ceq 'Disable'){
    if((Test-HomeManagedEnrollmentGuard) -or -not (Test-HomeLegacyCleanupTask)){
        [void][Windows.Forms.MessageBox]::Show((Get-HomeManagedLifecycleGuidance Unpair),'Cafe Home Remote')
        return
    }
    if(-not (Disable-HomeRemote)){
        [void][Windows.Forms.MessageBox]::Show('Stopped locally. Unpair the PC on the dashboard to disable its Power On button.','Cafe Home Remote')
    }
    return
}
Show-HomeRemoteSettings $LauncherPath
