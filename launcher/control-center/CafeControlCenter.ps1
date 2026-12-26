#Requires -Version 5.1
[CmdletBinding()]
param([switch]$NoShow,[hashtable]$LocalActions)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:CafeCenterReflectedControllers=@{}

function Test-CafeCenterFile([string]$Path) {
    try{
        for($current=$Path;$current;$current=[IO.Path]::GetDirectoryName($current)){
            $attrs=[IO.File]::GetAttributes($current)
            if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or
                ([bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($current -ine $Path))){return $false}
        }
        return $true
    }catch{return $false}
}
function Read-CafeCenterJson([string]$Path,[int]$Max) {
    if(-not (Test-CafeCenterFile $Path)){return}
    $stream=$null
    try{
        $stream=[IO.FileStream]::new($Path,'Open','Read',([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
        if($stream.Length -lt 2 -or $stream.Length -gt $Max){return}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$stream.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){return}}
        if($stream.ReadByte() -ne -1){return}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes).TrimStart([char]0xfeff)
        return ConvertFrom-Json -InputObject $text
    }catch{return}
    finally{if($stream){$stream.Dispose()}}
}
function Get-CafeCenterField($Row,[string]$Name) {
    if($null -eq $Row){return}
    $prop=$Row.PSObject.Properties[$Name]
    if($prop){return $prop.Value}
}
function Test-CafeCenterLiveAgent($Row) {
    $pidValue=Get-CafeCenterField $Row 'pid'
    $started=Get-CafeCenterField $Row 'started'
    if(($pidValue -isnot [int] -and $pidValue -isnot [long]) -or $pidValue -lt 1 -or $pidValue -gt [int]::MaxValue -or
       ($started -isnot [int] -and $started -isnot [long])){return $false}
    try{
        $self=[Diagnostics.Process]::GetCurrentProcess()
        $process=$null
        try{
            $process=[Diagnostics.Process]::GetProcessById([int]$pidValue)
            return ($self.SessionId -ne 0 -and $process.SessionId -eq $self.SessionId -and -not $process.HasExited -and
                $process.ProcessName -ieq 'powershell' -and $process.StartTime.ToUniversalTime().Ticks -eq $started)
        }finally{if($process){$process.Dispose()};$self.Dispose()}
    }catch{return $false}
}
function Get-CafeCenterTaskState {
    try{
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $task=$service.GetFolder('\').GetTask('CafeLauncherHomeRemote')
        if(-not $task.Enabled){return 'Registration disabled'}
        if($task.State -eq 4){return 'Registration running'}
        return 'Registration enabled'
    }catch{return 'Not detected or unreadable'}
}
function New-CafeCenterRow($Id,$Component,$Version,$Health,$Running,$Startup,$Update='Not checked') {
    [pscustomobject]@{Id=$Id;Component=$Component;Version=$Version;Health=$Health;Running=$Running;Startup=$Startup;Update=$Update}
}
function Get-CafeCenterInventory {
    param([Parameter(Mandatory)][string]$Root,[scriptblock]$AgentProbe={param($row) Test-CafeCenterLiveAgent $row},
        [scriptblock]$TaskProbe={Get-CafeCenterTaskState},[long]$Now=[DateTime]::UtcNow.Ticks)
    # Root describes CafeLauncher, not an input supplied by a dashboard. Nothing is written.
    $managed=Join-Path $Root 'Managed'
    $homePath=Join-Path $Root 'HomeRemote'
    $mode=Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment'
    $core=Test-CafeCenterFile (Join-Path $managed 'github-core-state.v1')
    $homePathCurrent=Test-CafeCenterFile (Join-Path $managed 'github-home-active.v1')
    $family=if($core -and $homePathCurrent){'Multiple route records; review'}elseif($homePathCurrent){'Home route recorded'}elseif($core){'Internet Cafe route recorded'}else{'No managed route detected'}
    New-CafeCenterRow 'cafe' 'Managed Cafe' 'Unknown' $family 'Not verified' 'Foreground launch'
    # Regular Cafe does not inspect or load Home components.
    if($mode -cne 'HomePC'){return}
    $paired=Test-CafeCenterFile (Join-Path $homePath 'Device.json')
    $agent=Read-CafeCenterJson (Join-Path $homePath 'AgentStatus.json') 4096
    $updated=Get-CafeCenterField $agent 'updated'
    $validTime=($updated -is [long] -and $updated -gt 0 -and $updated -le $Now -and ($Now-$updated) -le [TimeSpan]::FromSeconds(10).Ticks)
    $live=$false
    if((Get-CafeCenterField $agent 'version') -eq 1 -and $validTime){try{$live=((& $AgentProbe $agent) -eq $true)}catch{}}
    $build=Get-CafeCenterField $agent 'packageBuild'
    $version=if($live -and $build -is [string] -and $build -cmatch '\A[a-f0-9]{12}\z'){'Build '+$build}else{'Unknown'}
    $lastPoll=Get-CafeCenterField $agent 'lastPoll'
    $freshPoll=($lastPoll -is [long] -and $lastPoll -gt 0 -and $lastPoll -le $Now -and ($Now-$lastPoll) -le [TimeSpan]::FromSeconds(12).Ticks)
    $agentHealth=if(-not $paired){'Pairing not detected'}elseif(-not $live){'No fresh local status'}elseif((Get-CafeCenterField $agent 'paused') -eq $true){'Paused'}
        elseif($freshPoll -and (Get-CafeCenterField $agent 'connection') -ceq 'online'){'Dashboard connected'}else{'Dashboard not confirmed'}
    $running=if($live){'Running in this session'}else{'Not confirmed'}
    $startup=& $TaskProbe
    $choice=Get-CafeCenterStartupChoiceDisplay $Root
    if($choice){$startup=$choice+'; '+$startup}
    New-CafeCenterRow 'agent' 'Cafe Home Agent' $version $agentHealth $running $startup
    $controller=Test-CafeCenterFile (Join-Path $managed 'entry\CafeManagedUpdateHost.exe')
    $health=if($controller){'Host file detected; proof not checked'}else{'Host not detected'}
    New-CafeCenterRow 'controller' 'Home Controller' 'Unknown' $health 'Not verified' 'Shares Home sign-in route'
    $starter=Test-CafeCenterFile (Join-Path $managed 'HomeStarter\starter-enrollment.v1')
    $legacy=Join-Path $homePath 'StartBroker'
    $old=Test-CafeCenterFile (Join-Path $legacy 'CafeHomeStartBroker.exe')
    $off=Test-CafeCenterFile (Join-Path $legacy 'StarterOff')
    $health=if($starter -and $old){'Managed and legacy records detected'}
        elseif($starter){'Managed enrollment record detected'}
        elseif($off){'Legacy Off marker detected'}
        elseif($old){'Legacy Starter file detected'}
        else{'No Starter record detected'}
    New-CafeCenterRow 'starter' 'Home Starter' 'Unknown' $health 'Not verified' 'Separate phone-start permission'
}

function Get-CafeCenterExactDigest([IO.FileStream]$Held,[int]$Max){
    if($Held.Length -lt 1 -or $Held.Length -gt $Max){throw 'Invalid local file length.'}
    $Held.Position=0
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hash.ComputeHash($Held)).Replace('-','').ToLowerInvariant()}
    finally{$Held.Position=0;$hash.Dispose()}
}
function Get-CafeCenterPairTag([string]$Root){
    if((Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment') -cne 'HomePC'){throw 'Home Mode is not enabled.'}
    $remote=Join-Path $Root 'HomeRemote'
    if(Test-Path -LiteralPath (Join-Path $remote 'UnpairPending')){throw 'Pairing is changing.'}
    $path=Join-Path $remote 'Device.json'
    if(-not(Test-CafeCenterFile $path)){throw 'Pairing unavailable.'}
    $file=[IO.FileStream]::new($path,'Open','Read','Read')
    try{return Get-CafeCenterExactDigest $file 64KB}finally{$file.Dispose()}
}
function Get-CafeCenterBindingEntropy([string]$Root){
    return ,[Text.Encoding]::UTF8.GetBytes('CafeControlCenterHomeBinding-v1|'+$Root.ToUpperInvariant())
}
function Get-CafeCenterBoundHomeTrust([string]$Root){
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $file=$null;$controller=$null;$keep=$false
    try{
        if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or
           $identity.IsSystem -or -not $identity.IsAuthenticated -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
           $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return}
        # Ordinary Cafe never loads the Home binding or inspects its assets.
        if((Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment') -cne 'HomePC'){return}
        $path=Join-Path $Root 'ControlCenter\home-control.v1'
        if(-not(Test-CafeCenterFile $path)){return}
        $file=[IO.FileStream]::new($path,'Open','Read','Read')
        if($file.Length -lt 1 -or $file.Length -gt 8192){return}
        $bytes=[byte[]]::new([int]$file.Length)
        for($n=0;$n -lt $bytes.Length;$n+=$got){$got=$file.Read($bytes,$n,$bytes.Length-$n);if($got -lt 1){return}}
        Add-Type -AssemblyName System.Security
        $raw=[Security.Cryptography.ProtectedData]::Unprotect($bytes,(Get-CafeCenterBindingEntropy $Root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $record=[Text.UTF8Encoding]::new($false,$true).GetString($raw)|ConvertFrom-Json
        if($record.schema -notin @(1,2,3,4,5) -or $record.owner -cne $identity.User.Value -or $record.scope -cne 'verified-local-home-controls' -or
           $record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or $record.pair -cnotmatch '\A[a-f0-9]{64}\z' -or
           $record.pair -cne (Get-CafeCenterPairTag $Root)){return}
        $capabilities=@('Open','Start')
        if($record.schema -ge 2){
            $expected=if($record.schema -eq 2){'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable'}elseif($record.schema -eq 3){'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable'}elseif($record.schema -eq 4){'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable'}else{'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'}
            if((Get-CafeCenterField $record 'capabilities') -isnot [string] -or $record.capabilities -cne $expected){return}
            $capabilities+=@('Quit','MaintenanceEnable','MaintenanceDisable')
            if($record.schema -ge 3){$capabilities+=@('Pause','Resume')}
            if($record.schema -ge 4){$capabilities+=@('StartupEnable','StartupDisable')}
            if($record.schema -eq 5){$capabilities+=@('CheckUpdate')}
        }
        $entry=Join-Path $Root 'Managed\entry\CafeManagedUpdateHost.exe'
        if(-not(Test-CafeCenterFile $entry)){return}
        $controller=[IO.FileStream]::new($entry,'Open','Read','Read')
        if((Get-CafeCenterExactDigest $controller 8MB) -cne $record.controller){return}
        $keep=$true
        return @{Owner=$record.owner;Pair=$record.pair;Controller=$record.controller;Held=$controller;Path=$entry;Capabilities=$capabilities}
    }catch{return}
    finally{if($file){$file.Dispose()};if($controller -and -not $keep){$controller.Dispose()};$identity.Dispose()}
}

function Test-CafeCenterLocalPathPresent([string]$Path){
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
    catch{return $true}
}
function Get-CafeCenterCoreEntryTrust([string]$Root){
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $receipt=$null;$entry=$null;$keep=$false
    try{
        if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or
           $identity.IsSystem -or -not $identity.IsAuthenticated -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
           $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return}
        $settings=Join-Path $Root 'DeviceSettings.json'
        if((Test-CafeCenterLocalPathPresent $settings) -and (Get-CafeCenterField (Read-CafeCenterJson $settings 64KB) 'Environment') -cne 'InternetCafe'){return}
        $managed=Join-Path $Root 'Managed'
        foreach($leaf in @('github-home-active.v1','github-home-handoff.pending','github-home-controller-rebind.v2','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            if(Test-CafeCenterLocalPathPresent (Join-Path $managed $leaf)){return}
        }
        if(-not(Test-CafeCenterFile (Join-Path $managed 'github-core-state.v1'))){return}
        $path=Join-Path $managed 'github-core-portable-redirect.v1'
        if(-not(Test-CafeCenterFile $path)){return}
        $receipt=[IO.FileStream]::new($path,'Open','Read','Read')
        if($receipt.Length -lt 1 -or $receipt.Length -gt 16KB){return}
        $sealed=[byte[]]::new([int]$receipt.Length)
        for($i=0;$i -lt $sealed.Length;$i+=$n){$n=$receipt.Read($sealed,$i,$sealed.Length-$i);if($n -lt 1){return}}
        $entropy=[Text.Encoding]::UTF8.GetBytes('CafeGitHubCorePortableRedirect-v1|'+$managed.ToUpperInvariant())
        Add-Type -AssemblyName System.Security
        $raw=[Text.UTF8Encoding]::new($false,$true).GetString([Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
        $record=ConvertFrom-Json $raw
        $canonical=[ordered]@{schema=1;owner=$identity.User.Value;family='Core';entrySha256=$record.entrySha256}
        if((ConvertTo-Json -InputObject $canonical -Compress) -cne $raw -or $record.entrySha256 -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $target=Join-Path $managed 'entry\cafe.bat'
        if(-not(Test-CafeCenterFile $target)){return}
        $entry=[IO.FileStream]::new($target,'Open','Read','Read')
        if((Get-CafeCenterExactDigest $entry 16KB) -cne $record.entrySha256){return}
        $keep=$true
        return @{Path=$target;EntryLease=$entry;ReceiptLease=$receipt}
    }catch{return}
    finally{if(-not $keep){if($entry){$entry.Dispose()};if($receipt){$receipt.Dispose()}};$identity.Dispose()}
}
function Invoke-CafeCenterCoreOpen([string]$Root){
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
    $route=Get-CafeCenterCoreEntryTrust $Root
    if(-not $route){return 'CoreEntryNotVerified'}
    try{
        # Identical to existing managed redirect: exact held stable entry,
        # fixed working directory. Its existing verifier/prompt owns the
        # current release, update approval and rollback; no portable fallback.
        $process=Start-Process -FilePath $route.Path -WorkingDirectory ([IO.Path]::GetDirectoryName($route.Path)) -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop
        try{if($process.ExitCode -eq 0){return 'Closed'};return 'CoreEntryNotVerified'}finally{$process.Dispose()}
    }catch{return 'CoreEntryNotVerified'}
    finally{$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}
}

# The embedded shortcut publisher is byte-for-byte the existing managed
# shortcut module. Tests assert parity so the proof-pinned single companion
# never imports arbitrary local .psm1 files or forks ownership rules.
function New-CafeCenterShortcutPublisher {
    New-Module -Name CafeCenterShortcutPublisher -ScriptBlock {
# BEGIN SHARED SHORTCUT PUBLISHER
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$shortcutDescription='Cafe managed launcher'

function Test-CafeShortcutLocalPath([string]$Path,[bool]$Directory) {
    try {
        if($Path -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetFullPath($Path) -ine $Path){return $false}
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))
        if($drive.DriveType -ne [IO.DriveType]::Fixed){return $false}
        for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $attributes=[IO.File]::GetAttributes($p)
            if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){
                return $false
            }
        }
        return $true
    }catch{return $false}
}
function Test-CafeShortcutPathExists([string]$Path){
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}
function Release-CafeShortcutCom($Object){
    if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)
    }
}
function Test-CafeOwnedShortcut($Shell,[string]$Link,[string]$Target,[string]$EntryDirectory){
    $shortcut=$null
    try{
        if(-not (Test-CafeShortcutLocalPath $Link $false)){return $false}
        $info=[IO.FileInfo]::new($Link)
        if($info.Length -lt 1 -or $info.Length -gt 65536){return $false}
        $shortcut=$Shell.CreateShortcut($Link)
        $icon=[regex]::Match([string]$shortcut.IconLocation,'\A(.+),\s*0\z')
        return ($shortcut.TargetPath -ieq $Target -and
                $shortcut.WorkingDirectory -ieq $EntryDirectory -and
                [string]::IsNullOrEmpty($shortcut.Arguments) -and
                [string]::IsNullOrEmpty($shortcut.Hotkey) -and
                $shortcut.Description -ceq $shortcutDescription -and
                $shortcut.WindowStyle -eq 1 -and
                $icon.Success -and $icon.Groups[1].Value -ieq $Target)
    }catch{return $false}finally{Release-CafeShortcutCom $shortcut}
}
function New-CafeShortcutResult([string]$Status){
    [pscustomobject]@{Status=$Status}
}
function Publish-CafeShortcutAt([string]$Root,[string]$Desktop,[string]$PinnedEntrySha256) {
    # Private adapter for the fixed current-user Desktop. Never run the BAT or
    # load code from the shortcut. Only an independently verified installer
    # can supply the expected stable entry digest.
    if($PinnedEntrySha256 -cnotmatch '^[a-f0-9]{64}$'){
        return (New-CafeShortcutResult 'InvalidEntry')
    }
    if(-not (Test-CafeShortcutLocalPath $Desktop $true)){
        return (New-CafeShortcutResult 'UnsafeDesktop')
    }
    $entry=Join-Path $Root 'entry'
    $target=Join-Path $entry 'cafe.bat'
    $link=Join-Path $Desktop 'Cafe.lnk'
    $shell=$null;$stage=$null
    try{
        if(-not (Test-CafeShortcutLocalPath $target $false) -or
           (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PinnedEntrySha256){
            return (New-CafeShortcutResult 'InvalidEntry')
        }
        $shell=New-Object -ComObject WScript.Shell
        if(Test-CafeShortcutPathExists $link){
            if(Test-CafeOwnedShortcut $shell $link $target $entry){return (New-CafeShortcutResult 'AlreadyCurrent')}
            return (New-CafeShortcutResult 'ShortcutConflict')
        }
        $stage=Join-Path $Desktop ('.CafeShortcut-'+[guid]::NewGuid().ToString('N')+'.lnk')
        $pending=$null
        try{
            $pending=$shell.CreateShortcut($stage)
            $pending.TargetPath=$target
            $pending.WorkingDirectory=$entry
            $pending.Arguments=''
            $pending.Description=$shortcutDescription
            $pending.Hotkey=''
            $pending.WindowStyle=1
            $pending.IconLocation=$target+',0'
            $pending.Save()
        }finally{Release-CafeShortcutCom $pending}
        if(-not (Test-CafeOwnedShortcut $shell $stage $target $entry)){
            return (New-CafeShortcutResult 'PublishFailed')
        }
        try{
            # Same-directory move, fails rather than replacing a concurrent
            # Cafe.lnk created by the user or another installer.
            [IO.File]::Move($stage,$link)
        }catch [IO.IOException]{
            if(Test-CafeShortcutPathExists $link){
                if(Test-CafeOwnedShortcut $shell $link $target $entry){return (New-CafeShortcutResult 'AlreadyCurrent')}
                return (New-CafeShortcutResult 'ShortcutConflict')
            }
            return (New-CafeShortcutResult 'PublishFailed')
        }
        return (New-CafeShortcutResult 'Created')
    }catch{
        return (New-CafeShortcutResult 'PublishFailed')
    }finally{
        if($stage -and [IO.File]::Exists($stage)){try{[IO.File]::Delete($stage)}catch{}}
        Release-CafeShortcutCom $shell
    }
}
function Publish-CafeManagedDesktopShortcut {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$PinnedEntrySha256)
    if($env:OS -cne 'Windows_NT' -or -not [Environment]::UserInteractive){
        return (New-CafeShortcutResult 'Unsupported')
    }
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local){return (New-CafeShortcutResult 'InvalidRoot')}
        $expected=[IO.Path]::GetFullPath((Join-Path $local 'CafeLauncher\Managed'))
        if($Root -ine $expected){return (New-CafeShortcutResult 'InvalidRoot')}
        $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
        return (Publish-CafeShortcutAt $expected $desktop $PinnedEntrySha256)
    }catch{return (New-CafeShortcutResult 'PublishFailed')}
}
Export-ModuleMember -Function Publish-CafeManagedDesktopShortcut
# END SHARED SHORTCUT PUBLISHER
    }
}
function Invoke-CafeCenterCoreShortcutRepairAt([string]$Root,[string]$Desktop){
    # This function creates a missing shortcut only. The held exact stable
    # entry is not proof that the selected runtime is healthy; launch still
    # performs its own full proof and checks. No automatic rerun on uncertainty.
    $route=$null;$lock=$null;$publisher=$null
    try{
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        foreach($leaf in @('Device.json','UnpairPending')){
            if(Test-CafeCenterLocalPathPresent (Join-Path $Root ('HomeRemote\'+$leaf))){return 'CoreRepairNotVerified'}
        }
        $managed=Join-Path $Root 'Managed'
        $route=Get-CafeCenterCoreEntryTrust $Root
        if(-not $route){return 'CoreRepairNotVerified'}
        $lockPath=Join-Path $managed 'github-core-desktop.lock'
        if((Test-CafeCenterLocalPathPresent $lockPath) -and -not(Test-CafeCenterFile $lockPath)){return 'CoreRepairNotVerified'}
        # Same exclusive lock as the managed desktop/entry maintenance route.
        # A busy desktop owns it; no waiting, stopping, or second launch.
        try{$lock=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')}catch{return 'DeferredBusy'}
        if(Test-CafeCenterLocalPathPresent (Join-Path $managed 'github-core-entry-maintenance.v1')){return 'RecoveryRequired'}
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        $pin=Get-CafeCenterExactDigest $route.EntryLease 16KB
        $publisher=New-CafeCenterShortcutPublisher
        $result=& $publisher {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $managed $Desktop $pin
        switch -CaseSensitive ($result.Status){
            'Created' {return 'CoreShortcutCreated'}
            'AlreadyCurrent' {return 'CoreShortcutAlreadyCurrent'}
            'ShortcutConflict' {return 'CoreShortcutConflict'}
            'UnsafeDesktop' {return 'CoreShortcutUnsafeDesktop'}
            'InvalidEntry' {return 'CoreRepairNotVerified'}
            default {return 'CoreShortcutUnconfirmed'}
        }
    }catch{return 'CoreShortcutUnconfirmed'}
    finally{
        if($publisher){Remove-Module -ModuleInfo $publisher -ErrorAction SilentlyContinue}
        if($lock){$lock.Dispose()}
        if($route){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}
    }
}
function Invoke-CafeCenterCoreShortcutRepair([string]$Root){
    # Public local UI wrapper has a fixed current-account root and Desktop.
    # It cannot be pointed at another user's files or redirected locations
    # by settings, action parameters, or dashboard data.
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA -or $Root -ine [IO.Path]::GetFullPath((Join-Path $local 'CafeLauncher'))){return 'CoreRepairNotVerified'}
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    if(-not $desktop){return 'CoreShortcutUnsafeDesktop'}
    Invoke-CafeCenterCoreShortcutRepairAt $Root $desktop
}
function Get-CafeCenterStartupChoiceDisplay([string]$Root){
    $trust=Get-CafeCenterBoundHomeTrust $Root
    if(-not $trust){return}
    $h=$null
    try{
        if('StartupDisable' -cnotin $trust.Capabilities){return}
        $path=Join-Path $Root 'Managed\github-home-startup-preference.v1'
        if(-not(Test-Path -LiteralPath $path)){return 'Startup preference enabled'}
        if(-not(Test-CafeCenterFile $path)){return 'Startup preference unverified'}
        $h=[IO.FileStream]::new($path,'Open','Read','Read')
        if($h.Length -lt 1 -or $h.Length -gt 8192){return 'Startup preference unverified'}
        $bytes=[byte[]]::new([int]$h.Length)
        for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$h.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){return 'Startup preference unverified'}}
        $entropy=[Text.Encoding]::UTF8.GetBytes('CafeHomeStartupPreference-v1|'+(Join-Path $Root 'Managed').ToUpperInvariant())
        Add-Type -AssemblyName System.Security
        $raw=[Text.UTF8Encoding]::new($false,$true).GetString([Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
        $rec=ConvertFrom-Json $raw
        if($rec.owner -cne $trust.Owner -or $rec.pair -cne $trust.Pair -or $rec.enabled -isnot [bool] -or $rec.grant -isnot [string] -or
           $rec.grantController -isnot [string] -or ($rec.expires -isnot [int] -and $rec.expires -isnot [long])){return 'Startup preference unverified'}
        $shape=[ordered]@{schema=1;owner=$rec.owner;pair=$rec.pair;enabled=$rec.enabled;grant=$rec.grant;grantController=$rec.grantController;expires=$rec.expires}
        if((ConvertTo-Json -InputObject $shape -Compress) -cne $raw){return 'Startup preference unverified'}
        if($rec.grant){if($rec.enabled -or $rec.grant -cnotmatch '\A[a-f0-9]{32}\z' -or $rec.grantController -cnotmatch '\A[a-f0-9]{64}\z' -or $rec.expires -le 0){return 'Startup preference unverified'}}elseif($rec.grantController -or $rec.expires -ne 0){return 'Startup preference unverified'}
        if($rec.enabled){return 'Startup preference enabled'}
        return 'Automatic startup disabled'
    }catch{return 'Startup preference unverified'}
    finally{if($h){$h.Dispose()};$trust.Held.Dispose()}
}

function Invoke-CafeCenterControllerModules($Trust,[string]$Root,[ValidateSet('Inspect','Start','Open','Quit','Pause','Resume','MaintenanceEnable','MaintenanceDisable','StartupEnable','StartupDisable','CheckUpdate')][string]$Operation){
    # The independently approved native controller is held and verified.
    # Reflection-only loading reads its exact embedded PowerShell modules;
    # no executable assembly code runs, no module path comes from settings.
    $stage=$null;$handles=[Collections.Generic.List[IO.FileStream]]::new();$owned=[Collections.Generic.List[string]]::new()
    $ps=$null;$runspace=$null
    try{
        if((Get-CafeCenterExactDigest $Trust.Held 8MB) -cne $Trust.Controller){return 'ControllerNotVerified'}
        $image=[byte[]]::new([int]$Trust.Held.Length)
        for($i=0;$i -lt $image.Length;$i+=$n){$n=$Trust.Held.Read($image,$i,$image.Length-$i);if($n -lt 1){return 'ControllerNotVerified'}}
        $Trust.Held.Position=0
        if(-not $script:CafeCenterReflectedControllers.ContainsKey($Trust.Controller)){
            # .NET Framework cannot load the same assembly identity from
            # fresh byte arrays twice. Cache only after exact digest proof,
            # and require a fresh Control Center after a controller change.
            if($script:CafeCenterReflectedControllers.Count){return 'ControllerRestartCenterRequired'}
            $script:CafeCenterReflectedControllers[$Trust.Controller]=[Reflection.Assembly]::ReflectionOnlyLoad($image)
        }
        $assembly=$script:CafeCenterReflectedControllers[$Trust.Controller]
        $names=@($assembly.GetManifestResourceNames())
        if($names.Count -lt 2 -or $names.Count -gt 41 -or 'CafeHomeController.CafeManagedGitHubHomeSignIn.psm1' -cnotin $names){return 'ControllerNotSupported'}
        $parent=Join-Path $Root 'ControlCenter'
        if(-not(Test-CafeCenterFile (Join-Path $parent 'home-control.v1')) -and $Operation -ceq 'Start'){return 'BindingRequired'}
        $stage=Join-Path $parent ('.controller-'+[guid]::NewGuid().ToString('N'))
        $owner=[Security.Principal.SecurityIdentifier]::new($Trust.Owner)
        $acl=[Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true,$false)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($owner,'FullControl','ContainerInherit, ObjectInherit','None','Allow'))
        if([IO.Directory]::Exists($stage) -or [IO.File]::Exists($stage)){return 'ControllerNotVerified'}
        $null=[IO.Directory]::CreateDirectory($stage,$acl)
        $total=0
        foreach($name in $names){
            if($name -cin @('CafeHomeController.Invoke-CafeManagedHomeController.ps1','CafeHomeController.Maintenance.v2')){continue}
            if($name -cnotmatch '\ACafeHomeController\.(Cafe[A-Za-z0-9]+\.psm1)\z'){return 'ControllerNotSupported'}
            $target=Join-Path $stage $Matches[1]
            $resource=$assembly.GetManifestResourceStream($name)
            if(-not $resource){return 'ControllerNotSupported'}
            try{
                if($resource.Length -lt 1 -or $resource.Length -gt 2MB -or (($total+=$resource.Length) -gt 8MB)){return 'ControllerNotSupported'}
                $resourceBytes=[byte[]]::new([int]$resource.Length)
                for($i=0;$i -lt $resourceBytes.Length;$i+=$n){$n=$resource.Read($resourceBytes,$i,$resourceBytes.Length-$i);if($n -lt 1){return 'ControllerNotVerified'}}
                $sha=[Security.Cryptography.SHA256]::Create()
                try{$expected=[BitConverter]::ToString($sha.ComputeHash($resourceBytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
                $out=[IO.FileStream]::new($target,'CreateNew','Write','None');$owned.Add($target)
                try{$out.Write($resourceBytes,0,$resourceBytes.Length);$out.Flush($true)}finally{$out.Dispose()}
            }finally{$resource.Dispose()}
            if(-not(Test-CafeCenterFile $target)){return 'ControllerNotVerified'}
            $h=[IO.FileStream]::new($target,'Open','Read','Read');$handles.Add($h)
            if((Get-CafeCenterExactDigest $h 2MB) -cne $expected){return 'ControllerNotVerified'}
        }
        $module=Join-Path $stage 'CafeManagedGitHubHomeSignIn.psm1'
        # Use a fresh runspace so imported reviewed modules cannot replace
        # functions in an existing Cafe/tray or user PowerShell session.
        $runspace=[RunspaceFactory]::CreateRunspace();$runspace.ApartmentState='STA';$runspace.ThreadOptions='ReuseThread';$runspace.Open()
        $ps=[PowerShell]::Create();$ps.Runspace=$runspace
        $null=$ps.AddScript({
            param($Path,$Owner,$Hash,$Action)
            $ErrorActionPreference='Stop'
            $m=Import-Module -Name $Path -PassThru -DisableNameChecking
            if($Action -cin @('StartupEnable','StartupDisable')){
                $mode=if($Action -ceq 'StartupEnable'){'Enable'}else{'Disable'}
                $result=Set-CafeCommittedGitHubHomeStartupPreference -Mode $mode -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash -ExplicitConsent -Confirm:$false
                if($result -ceq 'Enabled'){return 'HomeStartupEnabled'}
                if($result -ceq 'Disabled'){return 'HomeStartupDisabled'}
                return $result
            }
            if($Action -cin @('MaintenanceEnable','MaintenanceDisable')){
                $mode=if($Action -ceq 'MaintenanceEnable'){'Enable'}else{'Disable'}
                return Set-CafeLocalControllerMaintenanceConsent -Mode $mode -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash
            }
            if($Action -ceq 'Open'){
                return Invoke-CafeCommittedGitHubHomeDesktop -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash
            }
            if($Action -cin @('Pause','Resume','CheckUpdate')){
                return Request-CafeCommittedGitHubHomeLocalControl -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash -ExplicitConsent -Action $Action -Confirm:$false
            }
            if($Action -ceq 'Quit'){
                $f=Get-Command Request-CafeCommittedGitHubHomeLocalQuit -Module $m.Name -ErrorAction Stop
                return & $f -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash -ExplicitConsent -Confirm:$false
            }
            if($Action -ceq 'Start'){
                $f=Get-Command Request-CafeCommittedGitHubHomeLocalStart -Module $m.Name -ErrorAction Stop
                return & $f -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash -ExplicitConsent -Confirm:$false
            }
            foreach($required in @('Request-CafeCommittedGitHubHomeLocalStart','Request-CafeCommittedGitHubHomeLocalQuit','Request-CafeCommittedGitHubHomeLocalControl','Set-CafeLocalControllerMaintenanceConsent','Set-CafeCommittedGitHubHomeStartupPreference')){
                if(-not (Get-Command $required -Module $m.Name -ErrorAction SilentlyContinue)){return 'ControllerNotSupported'}
            }
            $actionCommand=Get-Command Request-CafeCommittedGitHubHomeLocalControl -Module $m.Name
            $actionSet=@($actionCommand.Parameters['Action'].Attributes|Where-Object {$_ -is [Management.Automation.ValidateSetAttribute]}|ForEach-Object {$_.ValidValues})
            if('CheckUpdate' -cnotin $actionSet){return 'ControllerNotSupported'}
            $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $Owner -AuthenticatedControllerSha256 $Hash -InspectOnly
            if($boot -is [string]){return $boot}
            try{
                if($boot.Status -ceq 'BootRuntimeVerifiedHeld' -and -not $boot.ControllerReview -and (& $boot.StillOwnsRoute)){
                    $tray=& $m {param($held) Read-CafeVerifiedGitHubHomeTray $held ([IO.Path]::GetDirectoryName($held.AgentPath))} $boot.Slot
                    if($tray -isnot [string] -and $tray.SupportsLocalPause){return 'CommittedHomeVerified'}
                    return 'ControllerNotSupported'
                }
                return 'RecoveryRequired'
            }finally{$boot.Dispose()}
        }.ToString()).AddArgument($module).AddArgument($Trust.Owner).AddArgument($Trust.Controller).AddArgument($Operation)
        $rows=@($ps.Invoke())
        if($ps.HadErrors -or $rows.Count -ne 1){return 'ControllerRequestUnconfirmed'}
        return [string]$rows[0]
    }catch{return 'ControllerRequestUnconfirmed'}
    finally{
        if($ps){$ps.Dispose()}
        if($runspace){$runspace.Dispose()}
        foreach($h in $handles){$h.Dispose()}
        foreach($path in $owned){try{[IO.File]::Delete($path)}catch{}}
        if($stage){try{[IO.Directory]::Delete($stage,$false)}catch{}}
    }
}
function Invoke-CafeCenterBoundHomeAction([string]$Root,[ValidateSet('Open','Start','Quit','Pause','Resume','MaintenanceEnable','MaintenanceDisable','StartupEnable','StartupDisable','CheckUpdate')][string]$Operation){
    $trust=Get-CafeCenterBoundHomeTrust $Root
    if(-not $trust){return 'BindingRequired'}
    $pairLease=$null
    try{
        if($Operation -cnotin $trust.Capabilities){return 'BindingRequired'}
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        if($trust.Pair -cne (Get-CafeCenterPairTag $Root)){return 'BindingRequired'}
        if($Operation -cin @('Start','Quit','Pause','Resume','CheckUpdate')){
            $pairPath=Join-Path $Root 'HomeRemote\Device.json'
            if(-not(Test-CafeCenterFile $pairPath)){return 'BindingRequired'}
            $pairLease=[IO.FileStream]::new($pairPath,'Open','Read','Read')
            if((Get-CafeCenterExactDigest $pairLease 64KB) -cne $trust.Pair){return 'BindingRequired'}
        }
        return Invoke-CafeCenterControllerModules $trust $Root $Operation
    }finally{if($pairLease){$pairLease.Dispose()};$trust.Held.Dispose()}
}
function Get-CafeCenterStandaloneActions([string]$Root){
    if((Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment') -cne 'HomePC'){
        $core=Get-CafeCenterCoreEntryTrust $Root
        if(-not $core){return @{}}
        $core.EntryLease.Dispose();$core.ReceiptLease.Dispose()
        $open=Get-Command Invoke-CafeCenterCoreOpen -CommandType Function
        $repair=Get-Command Invoke-CafeCenterCoreShortcutRepair -CommandType Function
        return @{CoreOpen={& $open $Root}.GetNewClosure();RepairCoreShortcut={& $repair $Root}.GetNewClosure()}
    }
    $trust=Get-CafeCenterBoundHomeTrust $Root
    if(-not $trust){return @{}}
    $trust.Held.Dispose()
    $invoke=Get-Command Invoke-CafeCenterBoundHomeAction -CommandType Function
    $actions=@{
        OpenCafe={& $invoke $Root Open}.GetNewClosure()
        StartAgent={& $invoke $Root Start}.GetNewClosure()
    }
    if('Quit' -cin $trust.Capabilities){
        $actions.QuitAgent={
            $answer=[Windows.Forms.MessageBox]::Show('Quit the Home Agent until the next Windows sign-in or explicit Start? Startup and pairing will stay enabled.','Cafe Home Agent',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
            if($answer -ne [Windows.Forms.DialogResult]::Yes){return 'NotAuthorized'}
            & $invoke $Root Quit
        }.GetNewClosure()
        $actions.MaintenanceEnable={& $invoke $Root MaintenanceEnable}.GetNewClosure()
        $actions.MaintenanceDisable={& $invoke $Root MaintenanceDisable}.GetNewClosure()
    }
    if('Pause' -cin $trust.Capabilities){
        $actions.PauseAgent={& $invoke $Root Pause}.GetNewClosure()
        $actions.ResumeAgent={& $invoke $Root Resume}.GetNewClosure()
    }
    if('StartupDisable' -cin $trust.Capabilities){
        $actions.StartupDisable={
            $answer=[Windows.Forms.MessageBox]::Show('Turn off automatic Home Agent startup at the next Windows sign-in? The registered task, running Agent, and pairing are unchanged. Manual Start remains available. An enrolled Home Starter must be removed first.','Cafe Home Agent startup',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
            if($answer -ne [Windows.Forms.DialogResult]::Yes){return 'NotAuthorized'}
            & $invoke $Root StartupDisable
        }.GetNewClosure()
        $actions.StartupEnable={
            $answer=[Windows.Forms.MessageBox]::Show('Enable automatic Home Agent startup at the next Windows sign-in? This does not immediately launch the Agent.','Cafe Home Agent startup',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
            if($answer -ne [Windows.Forms.DialogResult]::Yes){return 'NotAuthorized'}
            & $invoke $Root StartupEnable
        }.GetNewClosure()
    }
    if('CheckUpdate' -cin $trust.Capabilities){$actions.CheckAgentUpdate={& $invoke $Root CheckUpdate}.GetNewClosure()}
    return $actions
}
# Local-only diagnostic history. No records authorize actions, and nothing is uploaded.
function Get-CafeCenterActivityComponent([string]$Action){
    switch -CaseSensitive ($Action){
        {$_ -cin @('CoreOpen','OpenCafe','UpdateCafe','RepairCoreShortcut')} {return 'Managed Cafe'}
        {$_ -cin @('StartAgent','QuitAgent','PauseAgent','ResumeAgent','CheckAgentUpdate','HomeSettings','StartupEnable','StartupDisable','Pause','Quit')} {return 'Home Agent'}
        {$_ -cin @('MaintenanceEnable','MaintenanceDisable','RepairController','UpdateController')} {return 'Home Controller'}
        {$_ -cin @('StarterSettings','StarterEnable','StarterDisable','StarterRemove','StarterUpdate')} {return 'Home Starter'}
        {$_ -cin @('Refresh','UpdateCenter')} {return 'Control Center'}
    }
}
function Get-CafeCenterActivityResult([string]$Action,$Outcome,[switch]$Failed){
    if($Failed){return @{Outcome='Failed';Stage='Local request'}}
    if($Outcome -isnot [string]){return @{Outcome='Unconfirmed';Stage='Local request'}}
    switch -CaseSensitive ($Outcome){
        {($_ -ceq 'Closed' -and $Action -cin @('CoreOpen','OpenCafe')) -or
          ($_ -cin @('Enabled','AlreadyEnabled') -and $Action -ceq 'MaintenanceEnable') -or
          ($_ -cin @('Disabled','AlreadyDisabled') -and $Action -ceq 'MaintenanceDisable') -or
          ($_ -cin @('AgentPausedConfirmed','AgentAlreadyPaused') -and $Action -ceq 'PauseAgent') -or
          ($_ -cin @('AgentResumedConfirmed','AgentAlreadyResumed') -and $Action -ceq 'ResumeAgent') -or
          ($_ -ceq 'HomeStartupEnabled' -and $Action -ceq 'StartupEnable') -or
          ($_ -ceq 'HomeStartupDisabled' -and $Action -ceq 'StartupDisable') -or
          ($_ -ceq 'AgentQuitConfirmed' -and $Action -ceq 'QuitAgent') -or ($_ -cin @('CoreShortcutCreated','CoreShortcutAlreadyCurrent') -and $Action -ceq 'RepairCoreShortcut')} {return @{Outcome='Confirmed';Stage='Local result'}}
        {($_ -ceq 'ManualUpdateRequested' -and $Action -ceq 'CheckAgentUpdate') -or ($_ -ceq 'ManagedStartRequested' -and $Action -ceq 'StartAgent')} {return @{Outcome='Requested';Stage='Awaiting verification'}}
        {$_ -cin @('DeferredBusy','DesktopBusy','CS2Running','Busy','Deferred','AgentQuitDeferred','NotIdleOrStale','ManualStartPending','StarterSeparate')} {return @{Outcome='Deferred';Stage='Local safeguard'}}
        {$_ -cin @('BindingRequired','ControllerNotSupported','ControllerRestartCenterRequired','ControllerNotVerified','DesktopLaunchNotVerified','IdentityNotVerified','RecoveryRequired','NotAuthorized','PairChanged','StartupRouteChanged','ExistingConsentNeedsDisable','ConsentNotChanged','StartupDisabled','CoreEntryNotVerified','ManualUpdateNotAvailable','CoreShortcutConflict','CoreShortcutUnsafeDesktop','CoreRepairNotVerified')} {return @{Outcome='Blocked';Stage='Verification or permission'}}
        {$_ -cin @('DesktopPayloadFailed','QuitRequestFailed')} {return @{Outcome='Failed';Stage='Local result'}}
        default {return @{Outcome='Unconfirmed';Stage='Awaiting verification'}}
    }
}
function Get-CafeCenterActivityDirectory([string]$Root){
    if(-not [IO.Path]::IsPathRooted($Root)){return}
    try{
        $dir=Join-Path ([IO.Path]::GetFullPath($Root)) 'ControlCenter'
        for($p=$dir;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $a=[IO.File]::GetAttributes($p)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){return}
        }
        return $dir
    }catch{return}
}
function Test-CafeCenterActivityBuild($Build){
    return ($Build -is [string] -and ($Build -ceq 'Not verified' -or $Build -cmatch '\A(?:[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}|Build [a-f0-9]{12})\z'))
}
function Test-CafeCenterActivityProjection([string]$Action,[string]$Outcome,[string]$Stage){
    # The on-disk record is diagnostic, never authority. Recheck its closed
    # writer projection rather than allowing arbitrary valid column values
    # to combine into a misleading confirmed result.
    switch -CaseSensitive ($Outcome){
        'Confirmed' {return ($Stage -ceq 'Local result' -and $Action -cin @('CoreOpen','OpenCafe','MaintenanceEnable','MaintenanceDisable','PauseAgent','ResumeAgent','StartupEnable','StartupDisable','QuitAgent','RepairCoreShortcut'))}
        'Requested' {return ($Stage -ceq 'Awaiting verification' -and $Action -cin @('CheckAgentUpdate','StartAgent'))}
        'Deferred' {return ($Stage -ceq 'Local safeguard')}
        'Blocked' {return ($Stage -ceq 'Verification or permission')}
        'Failed' {return ($Stage -cin @('Local request','Local result'))}
        'Unconfirmed' {return ($Stage -cin @('Local request','Awaiting verification'))}
        default {return $false}
    }
}
function Get-CafeCenterActivity {
    param([Parameter(Mandatory)][string]$Root)
    $dir=Get-CafeCenterActivityDirectory $Root
    if(-not $dir){return}
    $data=Read-CafeCenterJson (Join-Path $dir 'activity.v1.json') 48KB
    if(-not $data -or @($data.PSObject.Properties.Name).Count -ne 2 -or @($data.PSObject.Properties.Name|Where-Object {$_ -cnotin @('Schema','Records')}).Count){return}
    $schema=Get-CafeCenterField $data 'Schema'
    if(($schema -isnot [int] -and $schema -isnot [long]) -or $schema -ne 1){return}
    $recordProperty=$data.PSObject.Properties['Records'];if(-not $recordProperty){return};$rows=$recordProperty.Value
    if($rows -isnot [array] -or $rows.Count -gt 60){return}
    $culture=[Globalization.CultureInfo]::InvariantCulture
    $now=[DateTime]::UtcNow
    foreach($r in $rows){
        if(-not $r -or @($r.PSObject.Properties.Name).Count -ne 6 -or @($r.PSObject.Properties.Name|Where-Object {$_ -cnotin @('Utc','Component','Action','Outcome','Stage','Build')}).Count){continue}
        $date=Get-CafeCenterField $r 'Utc';$action=Get-CafeCenterField $r 'Action';$component=Get-CafeCenterField $r 'Component'
        $outcome=Get-CafeCenterField $r 'Outcome';$stage=Get-CafeCenterField $r 'Stage';$build=Get-CafeCenterField $r 'Build'
        if($date -isnot [string] -or $action -isnot [string] -or $component -isnot [string] -or $outcome -isnot [string] -or $stage -isnot [string] -or -not(Test-CafeCenterActivityBuild $build)){continue}
        $expectedComponent=Get-CafeCenterActivityComponent $action
        if(-not $expectedComponent -or $component -cne $expectedComponent -or -not(Test-CafeCenterActivityProjection $action $outcome $stage)){continue}
        $utc=[DateTime]::MinValue
        if(-not [DateTime]::TryParseExact($date,'yyyy-MM-ddTHH:mm:ssZ',$culture,[Globalization.DateTimeStyles]::AdjustToUniversal,[ref]$utc) -or $utc -gt $now.AddSeconds(1) -or $utc -lt $now.AddDays(-30)){continue}
        [pscustomobject]@{Utc=$date;Component=$component;Action=$action;Outcome=$outcome;Stage=$stage;Build=$build}
    }
}
function Write-CafeCenterActivity {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$Action,$Outcome,[switch]$Failed,[string]$Build='Not verified')
    $lease=$null;$staged=$null
    try{
        $component=Get-CafeCenterActivityComponent $Action
        if(-not $component){return $false}
        if(-not(Test-CafeCenterActivityBuild $Build)){$Build='Not verified'}
        $dir=Get-CafeCenterActivityDirectory $Root
        if(-not $dir){return $false}
        $lock=Join-Path $dir 'activity.v1.lock';$path=Join-Path $dir 'activity.v1.json'
        if((Test-Path -LiteralPath $lock) -and -not(Test-CafeCenterFile $lock)){return $false}
        $lease=[IO.FileStream]::new($lock,'OpenOrCreate','ReadWrite','None')
        if(-not(Test-CafeCenterFile $lock)){return $false}
        $exists=Test-Path -LiteralPath $path
        if($exists -and -not(Test-CafeCenterFile $path)){return $false}
        $result=Get-CafeCenterActivityResult $Action $Outcome -Failed:$Failed
        if(-not (Test-CafeCenterActivityProjection $Action $result.Outcome $result.Stage)){return $false}
        $row=[ordered]@{Utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ',[Globalization.CultureInfo]::InvariantCulture);Component=$component;Action=$Action;Outcome=$result.Outcome;Stage=$result.Stage;Build=$Build}
        $records=@($row)+@(Get-CafeCenterActivity -Root $Root | Select-Object -First 59)
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes((@{Schema=1;Records=$records}|ConvertTo-Json -Depth 4 -Compress))
        if($bytes.Length -gt 48KB){return $false}
        $next=Join-Path $dir 'activity.v1.next'
        if(Test-Path -LiteralPath $next){if(-not(Test-CafeCenterFile $next)){return $false};[IO.File]::Delete($next)}
        $staged=$next
        $f=[IO.FileStream]::new($staged,'CreateNew','Write','None')
        try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
        if(-not (Test-CafeCenterFile $staged) -or ($exists -and -not(Test-CafeCenterFile $path))){return $false}
        if($exists){[IO.File]::Replace($staged,$path,[NullString]::Value)}else{[IO.File]::Move($staged,$path)}
        $staged=$null
        return $true
    }catch{return $false}
    finally{if($staged){try{[IO.File]::Delete($staged)}catch{}};if($lease){$lease.Dispose()}}
}

# BEGIN SHARED STATUSPROVIDER
# Source-review provider: compile into the independently attested single-file
# Control Center. Do not import a loose installed neighbor at runtime.
function New-CafeCenterStatusRow([string]$Id,[string]$Component,[string]$Health,[string]$Running,[string]$Startup,
    [string]$ReasonCode,[string]$Version='Unknown',[string]$VersionState='Unavailable',[long]$Now=[DateTime]::UtcNow.Ticks){
    [pscustomobject]@{Id=$Id;Component=$Component;Version=$Version;Health=$Health;Running=$Running;Startup=$Startup;
        Update='Not checked';VersionState=$VersionState;ReasonCode=$ReasonCode;CheckedUtc=[DateTime]::new($Now,[DateTimeKind]::Utc).ToString('o')}
}
function Get-CafeCenterStatusFreshness($Row,[long]$Now,[int]$Seconds=15){
    try{
        $parsed=[DateTime]::ParseExact([string]$Row.CheckedUtc,'o',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)
        return ($parsed.Kind -eq [DateTimeKind]::Utc -and $parsed.Ticks -le $Now -and $Now-$parsed.Ticks -le [TimeSpan]::FromSeconds($Seconds).Ticks)
    }catch{return $false}
}
function Get-CafeCenterStatusAgent([string]$Root,[long]$Now){
    $remote=Join-Path $Root 'HomeRemote'
    $paired=Test-CafeCenterFile (Join-Path $remote 'Device.json')
    if(-not $paired){return New-CafeCenterStatusRow 'agent' 'Cafe Home Agent' 'Pairing not confirmed' 'Not confirmed' 'Not checked' 'PairingUnavailable' -Now $Now}
    $row=Read-CafeCenterJson (Join-Path $remote 'AgentStatus.json') 4096
    $time=Get-CafeCenterField $row 'updated'
    if((Get-CafeCenterField $row 'version') -ne 1 -or $time -isnot [long] -or $time -le 0 -or $time -gt $Now -or
       $Now-$time -gt [TimeSpan]::FromSeconds(10).Ticks -or -not(Test-CafeCenterLiveAgent $row)){
        return New-CafeCenterStatusRow 'agent' 'Cafe Home Agent' 'No fresh matching local status' 'Not confirmed' 'Not checked' 'LocalStatusUnavailable' -Now $Now
    }
    # AgentStatus is a local self-report, even with a matching PID/start/session.
    # Do not promote it to an independently verified installed runtime version.
    $build=Get-CafeCenterField $row 'packageBuild'
    $version=if($build -is [string] -and $build -cmatch '\A[a-f0-9]{12}\z'){'Reported build '+$build}else{'Unknown'}
    $versionState=if($version -ceq 'Unknown'){'Unavailable'}else{'LocalObservation'}
    $poll=Get-CafeCenterField $row 'lastPoll'
    $fresh=($poll -is [long] -and $poll -gt 0 -and $poll -le $Now -and $Now-$poll -le [TimeSpan]::FromSeconds(12).Ticks)
    $connection=Get-CafeCenterField $row 'connection'; $paused=Get-CafeCenterField $row 'paused';$ready=Get-CafeCenterField $row 'ready'
    $health=if($paused -is [bool] -and $paused){'Reported paused'}elseif($fresh -and $connection -ceq 'online' -and $ready -is [bool] -and $ready){'Reported ready; recent dashboard check-in'}elseif($fresh -and $connection -ceq 'online'){'Recent reported check-in; not ready'}else{'Dashboard check-in not confirmed'}
    return New-CafeCenterStatusRow 'agent' 'Cafe Home Agent' $health 'Matching local process observed' 'Not independently checked' 'AgentStatusObserved' $version $versionState $Now
}
function Get-CafeCenterVerifiedStatus {
    # Execute on an isolated background runspace of the verified companion,
    # never during first paint or on a dashboard-controlled path. The trusted
    # local adapter functions belong to the same independently attested script.
    param([Parameter(Mandatory)][string]$Root,[long]$Now=[DateTime]::UtcNow.Ticks)
    $mode=Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment'
    $managed=Join-Path $Root 'Managed'
    $core=Test-CafeCenterLocalPathPresent (Join-Path $managed 'github-core-state.v1')
    $homeRoute=Test-CafeCenterLocalPathPresent (Join-Path $managed 'github-home-active.v1')
    # Mode unresolved or conflicting routes: no probing the opposing family.
    if(($core -and $homeRoute) -or ($mode -ceq 'HomePC' -and $core) -or ($mode -cne 'HomePC' -and $homeRoute)){
        New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'Conflicting or unresolved managed route' 'Not confirmed' 'Not checked' 'RouteReviewRequired' -Now $Now
        if($mode -ceq 'HomePC'){
            foreach($item in @(@('agent','Cafe Home Agent'),@('controller','Home Controller'),@('starter','Home Starter'))){New-CafeCenterStatusRow $item[0] $item[1] 'Managed route needs review' 'Not confirmed' 'Not checked' 'RouteReviewRequired' -Now $Now}
        }
        return
    }
    if($mode -cne 'HomePC'){
        if(-not $core){New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'No managed route confirmed' 'Not confirmed' 'Foreground launch' 'CoreUnavailable' -Now $Now;return}
        if(Test-CafeCenterLocalPathPresent (Join-Path $managed 'github-core-entry-maintenance.v1')){New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'Entry maintenance needs review' 'Not confirmed' 'Foreground launch' 'CoreRecoveryRequired' -Now $Now;return}
        $trust=$null
        try{
            $trust=Get-CafeCenterCoreEntryTrust $Root
            if($trust){New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'Verified stable entry; active runtime proof not checked' 'Not independently checked' 'Foreground launch' 'CoreEntryVerified' -Now $Now}
            else{New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'Stable entry could not be verified' 'Not confirmed' 'Foreground launch' 'CoreEntryUnverified' -Now $Now}
        }catch{New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'Stable entry check unavailable' 'Not confirmed' 'Foreground launch' 'CoreEntryUnverified' -Now $Now}
        finally{if($trust){$trust.EntryLease.Dispose();$trust.ReceiptLease.Dispose()}}
        return
    }
    New-CafeCenterStatusRow 'cafe' 'Managed Cafe' $(if($homeRoute){'Home enrollment recorded; active runtime proof unavailable in this Center'}else{'No Home enrollment confirmed'}) 'Not independently checked' 'Foreground launch' 'HomeRuntimeUnverified' -Now $Now
    Get-CafeCenterStatusAgent $Root $Now
    $trust=$null
    try{
        $trust=Get-CafeCenterBoundHomeTrust $Root
        if($trust){
            # Schema 1-5 receipts do not contain the semantic controller version;
            # this exact digest identifies the proved image only, not route health.
            New-CafeCenterStatusRow 'controller' 'Home Controller' 'Bound controller bytes verified; route health not checked' 'Not independently checked' 'Separate Home sign-in route' 'ControllerBindingVerified' ('Verified build '+$trust.Controller.Substring(0,12)) 'VerifiedBuild' $Now
        }else{New-CafeCenterStatusRow 'controller' 'Home Controller' 'Controller approval or exact image unavailable' 'Not confirmed' 'Separate Home sign-in route' 'ControllerBindingUnavailable' -Now $Now}
    }catch{New-CafeCenterStatusRow 'controller' 'Home Controller' 'Controller proof check unavailable' 'Not confirmed' 'Separate Home sign-in route' 'ControllerBindingUnavailable' -Now $Now}
    finally{if($trust){$trust.Held.Dispose()}}
    $starter=Join-Path $managed 'HomeStarter'
    $old=Join-Path $Root 'HomeRemote\StartBroker'
    $record=Test-CafeCenterLocalPathPresent (Join-Path $starter 'starter-enrollment.v1')
    $off=Test-CafeCenterLocalPathPresent (Join-Path $starter 'StarterOff')
    $oldRecord=Test-CafeCenterLocalPathPresent (Join-Path $old 'CafeHomeStartBroker.exe')
    $oldOff=Test-CafeCenterLocalPathPresent (Join-Path $old 'StarterOff')
    $health=if($off -or $oldOff){'Off marker detected; retirement proof unavailable in this Center'}elseif($record -or $oldRecord){'Starter files recorded; enrollment and receiver proof unavailable in this Center'}else{'No active Starter record confirmed'}
    New-CafeCenterStatusRow 'starter' 'Home Starter' $health 'Not confirmed' 'Separate phone-start permission' 'StarterProofUnavailable' -Now $Now
}
# END SHARED STATUSPROVIDER

# BEGIN SHARED COREPROOFSTATUS
# Compile into the verified Control Center; never execute the stable BAT to inspect it.
function Read-CafeCenterCoreEntryPlan([IO.FileStream]$Entry){
    if(-not $Entry.CanRead -or $Entry.CanWrite -or $Entry.Length -lt 1 -or $Entry.Length -gt 16KB){throw 'Core entry not held.'}
    $Entry.Position=0;$bytes=[byte[]]::new([int]$Entry.Length)
    for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$Entry.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){throw 'Short entry.'}}
    $Entry.Position=0
    $text=[Text.Encoding]::ASCII.GetString($bytes)
    $match=[regex]::Match($text,'\A@echo off\r\n"%SystemRoot%\\System32\\WindowsPowerShell\\v1\.0\\powershell\.exe" -NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand ([A-Za-z0-9+/=]+)\r\n@exit /b %ERRORLEVEL%\r\n\z')
    if(-not $match.Success){throw 'Unsupported entry format.'}
    $source=[Text.UnicodeEncoding]::new($false,$false,$true).GetString([Convert]::FromBase64String($match.Groups[1].Value))
    $errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Invalid stable entry.'}
    $pins=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [Management.Automation.Language.VariableExpressionAst] -and $n.Left.VariablePath.UserPath -ceq 'pins'},$true))
    if($pins.Count -ne 1){throw 'Unknown stable closure.'}
    $tables=@($pins[0].Right.FindAll({param($n)$n -is [Management.Automation.Language.HashtableAst]},$true))
    if($tables.Count -ne 1){throw 'Unknown stable closure.'}
    $values=$tables[0].SafeGetValue()
    $expected=@('launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1','launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1','launcher\managed\CafeManagedGitHubReleaseLocator.psm1','launcher\managed\CafeManagedInstallerAttestation.psm1','home-remote\managed\CafeManagedCore.psm1')
    if($values.Count -ne $expected.Count){throw 'Unknown stable closure.'}
    foreach($name in $values.Keys){if($name -cnotin $expected -or $values[$name] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unknown stable closure.'}}
    $calls=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Start-CafeGitHubCoreDesktop'},$true))
    if($calls.Count -ne 1 -or $calls[0].Redirections.Count -or $calls[0].CommandElements.Count -ne 13){throw 'Unknown stable enrollment.'}
    $args=@{};$elements=$calls[0].CommandElements
    for($i=1;$i -lt $elements.Count;$i+=2){
        if($elements[$i] -isnot [Management.Automation.Language.CommandParameterAst] -or $elements[$i].Argument -or $elements[$i+1] -isnot [Management.Automation.Language.StringConstantExpressionAst]){throw 'Nonliteral enrollment.'}
        $key=$elements[$i].ParameterName
        if($key -cnotin @('Owner','Version','MinimumVersion','Source','GhPin','RootPin') -or $args.ContainsKey($key)){throw 'Unknown enrollment.'}
        $args[$key]=$elements[$i+1].Value
    }
    if($args.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $args.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $args.MinimumVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $args.Source -cnotmatch '\A[a-f0-9]{40}\z' -or $args.GhPin -cnotmatch '\A[a-f0-9]{64}\z' -or $args.RootPin -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid enrollment.'}
    return @{Pins=$values;Owner=$args.Owner;Version=$args.Version;Minimum=$args.MinimumVersion;Source=$args.Source;GhPin=$args.GhPin;RootPin=$args.RootPin}
}
function Get-CafeCenterStateFileDigest([string]$Path){
    if(-not(Test-CafeCenterFile $Path)){throw 'State unavailable.'}
    $stream=[IO.FileStream]::new($Path,'Open','Read',([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try{return Get-CafeCenterExactDigest $stream 16KB}finally{$stream.Dispose()}
}
function Get-CafeCenterVerifiedCoreRuntimeStatus([string]$Root){
    # Separate background proof check, not the fast observation pass. This can
    # run the existing offline retained-attestation verifier, never the BAT,
    # runtime payload or update locator. No desktop lock/state write.
    $route=$null;$leases=[Collections.Generic.List[IO.FileStream]]::new();$module=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $Root -ine (Join-Path $local 'CafeLauncher')){return 'CoreStatusUnavailable'}
        $route=Get-CafeCenterCoreEntryTrust $Root
        if(-not $route){return 'CoreStatusUnavailable'}
        $plan=Read-CafeCenterCoreEntryPlan $route.EntryLease
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{if($plan.Owner -cne $identity.User.Value){return 'CoreStatusUnavailable'}}finally{$identity.Dispose()}
        $managed=Join-Path $Root 'Managed';$base=Join-Path $managed 'github-core';$state=Join-Path $managed 'github-core-state.v1';$journal=Join-Path $managed 'github-core-entry-maintenance.v1'
        if(Test-CafeCenterLocalPathPresent $journal){return 'CoreRecoveryRequired'}
        foreach($name in $plan.Pins.Keys){
            $path=Join-Path $base $name
            if(-not(Test-CafeCenterFile $path)){return 'CoreClosureUnverified'}
            $held=[IO.FileStream]::new($path,'Open','Read','Read');$leases.Add($held)
            if((Get-CafeCenterExactDigest $held 256KB) -cne $plan.Pins[$name]){return 'CoreClosureUnverified'}
        }
        $previous=Get-CafeCenterStateFileDigest $state
        # Verified fixed closure only; called inside a fresh isolated runspace.
        $module=Import-Module (Join-Path $base 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking
        $proof=& $module {
            param($Root,$Managed,$Base,$Plan)
            Assert-CoreMode $Root
            $policy=@{Family='Core';Version=$Plan.Version;MinimumVersion=$Plan.Minimum;ApprovedSourceSha=$Plan.Source;
                VerifierPath=(Join-Path $Base 'trust\gh.exe');TrustedRootPath=(Join-Path $Base 'trust\trusted-root.jsonl');IndependentVerifierSha256=$Plan.GhPin;IndependentRootSha256=$Plan.RootPin}
            $selected=Read-CoreState (New-CoreStateContext $Managed $policy $Plan.Owner)
            $slot=Open-CoreDesktopSlot $policy $selected.Active $selected.Source
            try{
                if($slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Family -cne 'Core' -or $slot.Version -cne $selected.Active -or $slot.SourceSha -cne $selected.Source){return 'CoreRuntimeUnverified'}
                Assert-CoreMode $Root
                return [pscustomobject]@{Status='CoreRuntimeVerified';Version=$slot.Version;Digest=$slot.LauncherSha256}
            }finally{if($slot){$slot.Dispose()}}
        } $Root $managed $base $plan
        if((Get-CafeCenterStateFileDigest $state) -cne $previous -or (Test-CafeCenterLocalPathPresent $journal)){return 'CoreStateChanged'}
        return $proof
    }catch{return 'CoreStatusUnavailable'}
    finally{if($module){Remove-Module $module -Force -ErrorAction SilentlyContinue};foreach($h in $leases){$h.Dispose()};if($route){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}}
}
# END SHARED COREPROOFSTATUS

# BEGIN SHARED STATUSWORKER
# Fixed-function background status worker compiled into the trusted companion.
# Rendering code receives plain bounded rows only, never credentials or handles.
function Start-CafeCenterStatusJob([string]$Root,[long]$Now=[DateTime]::UtcNow.Ticks,[switch]$IncludeRetainedProof){
    $runspace=$null;$powershell=$null
    try{
        $functions=@('Test-CafeCenterFile','Read-CafeCenterJson','Get-CafeCenterField','Test-CafeCenterLiveAgent','Get-CafeCenterExactDigest','Get-CafeCenterPairTag','Get-CafeCenterBindingEntropy','Get-CafeCenterBoundHomeTrust','Test-CafeCenterLocalPathPresent','Get-CafeCenterCoreEntryTrust','New-CafeCenterStatusRow','Get-CafeCenterStatusAgent','Get-CafeCenterVerifiedStatus','Read-CafeCenterCoreEntryPlan','Get-CafeCenterStateFileDigest','Get-CafeCenterVerifiedCoreRuntimeStatus')
        $state=[Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        foreach($name in $functions){
            $fn=Get-Command $name -CommandType Function -ErrorAction Stop
            $state.Commands.Add([Management.Automation.Runspaces.SessionStateFunctionEntry]::new($name,$fn.Definition))
        }
        $runspace=[RunspaceFactory]::CreateRunspace($state)
        $runspace.Open()
        $powershell=[PowerShell]::Create();$powershell.Runspace=$runspace
        $null=$powershell.AddScript({
            param($root,$time,$deep)
            $ErrorActionPreference='Stop';Set-StrictMode -Version Latest
            $rows=@(Get-CafeCenterVerifiedStatus -Root $root -Now $time)
            # Deep retained proof is attempted only for a verified Core entry.
            # Home standalone/controller proof adapter remains independently reviewed.
            if($deep -and $rows.Count -eq 1 -and $rows[0].ReasonCode -ceq 'CoreEntryVerified'){
                $proof=Get-CafeCenterVerifiedCoreRuntimeStatus $root
                if($proof -isnot [string] -and $proof.Status -ceq 'CoreRuntimeVerified' -and $proof.Version -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){
                    $rows[0].Version=$proof.Version;$rows[0].VersionState='VerifiedRuntime';$rows[0].ReasonCode='CoreRuntimeVerified';$rows[0].Health='Active retained runtime proof verified';$rows[0].CheckedUtc=[DateTime]::UtcNow.ToString('o')
                }elseif($proof -is [string] -and $proof -cin @('CoreStateChanged','CoreRecoveryRequired','CoreClosureUnverified')){
                    $rows[0].Health='Managed state changed or needs review';$rows[0].ReasonCode=$proof
                }
            }
            $rows
        }.ToString()).AddArgument($Root).AddArgument($Now).AddArgument([bool]$IncludeRetainedProof)
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $invocation=$powershell.BeginInvoke()
        return @{Power=$powershell;Runspace=$runspace;Invocation=$invocation;Watch=$watch;Stopping=$null;Finished=$false}
    }catch{if($powershell){$powershell.Dispose()};if($runspace){$runspace.Dispose()};return}
}
function Read-CafeCenterStatusJob($Job,[switch]$Cancel){
    # Poll from WinForms timer. No blocking EndInvoke or Dispose before the
    # worker completes. Deadline affects the shown result, not a claim that the
    # native verifier has already exited. Caller must not launch a second job
    # until completion/cancellation cleanup is observed.
    if(-not $Job -or $Job.Finished){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
    if($Job.Stopping){
        if(-not $Job.Stopping.IsCompleted -or -not $Job.Invocation.IsCompleted){return [pscustomobject]@{Status='Stopping';Rows=@()}}
        try{$Job.Power.EndStop($Job.Stopping)}catch{}
        try{$null=$Job.Power.EndInvoke($Job.Invocation)}catch{}
        $Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true
        return [pscustomobject]@{Status='Unavailable';Rows=@()}
    }
    if($Cancel -or $Job.Watch.ElapsedMilliseconds -gt 15000){
        if(-not $Job.Invocation.IsCompleted){
            try{$Job.Stopping=$Job.Power.BeginStop($null,$null)}catch{}
            return [pscustomobject]@{Status='Stopping';Rows=@()}
        }
        try{$null=$Job.Power.EndInvoke($Job.Invocation)}catch{}
        $Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true
        return [pscustomobject]@{Status='Unavailable';Rows=@()}
    }
    if(-not $Job.Invocation.IsCompleted){return [pscustomobject]@{Status='Checking';Rows=@()}}
    try{
        $rows=@($Job.Power.EndInvoke($Job.Invocation))
        if($Job.Power.HadErrors -or $rows.Count -notin @(1,4)){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
        return [pscustomobject]@{Status='Checked';Rows=$rows}
    }catch{return [pscustomobject]@{Status='Unavailable';Rows=@()}}
    finally{$Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true}
}
# END SHARED STATUSWORKER

function Show-CafeCenterActivity([string]$Root){
    $dialog=[Windows.Forms.Form]::new();$dialog.Text='Cafe local Activity';$dialog.Size=[Drawing.Size]::new(760,420);$dialog.MinimumSize=[Drawing.Size]::new(560,300)
    $dialog.StartPosition='CenterParent'
    $label=[Windows.Forms.Label]::new();$label.Dock='Top';$label.Height=56;$label.Text='Local action results only. Requested is not confirmed. No report was sent.';$label.AccessibleName=$label.Text
    $list=[Windows.Forms.ListView]::new();$list.Dock='Fill';$list.View='Details';$list.FullRowSelect=$true;$list.AccessibleName='Recent local action results'
    foreach($col in @(@('UTC',155),@('Component',120),@('Action',135),@('Outcome',90),@('Stage',140),@('Build',116))){[void]$list.Columns.Add($col[0],$col[1])}
    foreach($r in @(Get-CafeCenterActivity -Root $Root)){
        $item=[Windows.Forms.ListViewItem]::new($r.Utc)
        foreach($name in @('Component','Action','Outcome','Stage','Build')){[void]$item.SubItems.Add([string]$r.$name)}
        [void]$list.Items.Add($item)
    }
    $dialog.Controls.Add($list);$dialog.Controls.Add($label)
    try{[void]$dialog.ShowDialog()}finally{$dialog.Dispose()}
}

function New-CafeCenterForm {
    param([scriptblock]$Inventory,[hashtable]$Actions=@{},[string]$Root,[switch]$ResolveStandaloneActions)
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form=[Windows.Forms.Form]::new()
    $form.Text='Cafe Control Center';$form.Size=[Drawing.Size]::new(850,690);$form.MinimumSize=[Drawing.Size]::new(640,490)
    $form.StartPosition='CenterScreen'
    $form.AutoScaleMode='Font';$form.Font=[Drawing.Font]::new('Segoe UI',10)
    $form.AccessibleName='Cafe Control Center'
    $frame=[Windows.Forms.TableLayoutPanel]::new();$frame.Dock='Fill';$frame.ColumnCount=1;$frame.RowCount=3
    [void]$frame.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$frame.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
    [void]$frame.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
    [void]$frame.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
    $header=[Windows.Forms.Label]::new();$header.AutoSize=$true;$header.Margin=[Windows.Forms.Padding]::new(16,12,12,12)
    $header.Font=[Drawing.Font]::new($form.Font.FontFamily,16,[Drawing.FontStyle]::Bold)
    $header.Text='Local Cafe components';$header.AccessibleName='Local Cafe components';$header.TabStop=$false;$header.TabIndex=0
    $body=[Windows.Forms.FlowLayoutPanel]::new();$body.Dock='Fill';$body.FlowDirection='TopDown';$body.WrapContents=$false
    $body.AutoScroll=$true;$body.Padding=[Windows.Forms.Padding]::new(10,2,10,8);$body.TabIndex=1;$body.TabStop=$false
    $body.AccessibleName='Installed Cafe component cards'
    $footer=[Windows.Forms.TableLayoutPanel]::new();$footer.Dock='Fill';$footer.AutoSize=$true;$footer.ColumnCount=1;$footer.RowCount=2
    $footer.Padding=[Windows.Forms.Padding]::new(12,6,12,8);$footer.TabIndex=2
    [void]$footer.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$footer.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
    [void]$footer.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
    $notice=[Windows.Forms.Label]::new();$notice.Dock='Fill';$notice.AutoSize=$true;$notice.MinimumSize=[Drawing.Size]::new(0,38)
    $notice.AccessibleName='Local status and action result';$notice.TabStop=$false
    $notice.Text='Offline inventory. Unverified records are not proof of installation or startup.'
    $refresh=[Windows.Forms.Button]::new();$refresh.Text='Refresh';$refresh.AccessibleName='Refresh local component status'
    $refresh.AutoSize=$true;$refresh.MinimumSize=[Drawing.Size]::new(100,34);$refresh.TabIndex=0
    $footer.Controls.Add($notice,0,0);$footer.Controls.Add($refresh,0,1)
    $frame.Controls.Add($header,0,0);$frame.Controls.Add($body,0,1);$frame.Controls.Add($footer,0,2);$form.Controls.Add($frame)
    $form.AcceptButton=$refresh
    # UI-only map: the supported keys, callback bodies and consent rules are
    # unchanged. The family/card only determines where a supplied action is
    # displayed. Never infer permission from an inventory status label.
    $specs=@(
        @('cafe','CoreOpen','Open / check Cafe update',$false),@('cafe','OpenCafe','Open Cafe',$false),@('cafe','UpdateCafe','Check for Cafe Update',$false),@('cafe','RepairCoreShortcut','Repair missing Desktop shortcut',$true),
        @('agent','StartAgent','Start Home Agent',$false),@('agent','CheckAgentUpdate','Check Agent update',$false),
        @('agent','PauseAgent','Pause Agent',$false),@('agent','ResumeAgent','Resume Agent',$false),@('agent','Pause','Pause / Resume Agent',$false),
        @('agent','HomeSettings','Home Agent Settings',$false),@('agent','QuitAgent','Quit Home Agent',$true),@('agent','Quit','Quit Agent',$true),
        @('agent','StartupEnable','Enable Agent startup',$true),@('agent','StartupDisable','Disable Agent startup',$true),
        @('controller','MaintenanceEnable','Allow controller maintenance',$true),@('controller','MaintenanceDisable','Disable maintenance permission',$true),
        @('starter','StarterSettings','Home Starter Settings',$false))
    $writeActivity=Get-Command Write-CafeCenterActivity -CommandType Function
    $ui=@{Cards=@{};Buttons=@{};AdvancedExpanded=@{};LayoutBusy=$false;Loading=$false;Order=@();Async=[bool]$Root;Rows=@();Actions=$Actions;Job=$null;Closing=$false;Stale=$false;Freshness=(Get-Command Get-CafeCenterStatusFreshness -CommandType Function)}
    if($ui.Async){
        # First paint has no filesystem/proof/status work.
        $ui.Rows=@([pscustomobject]@{Id='cafe';Component='Managed Cafe';Version='Unknown';Health='Not checked';Running='Not checked';Startup='Not checked';Update='Not checked'})
    }
    $deepButton=[Windows.Forms.Button]::new();$deepButton.AutoSize=$true;$deepButton.Text='Verify Core version';$deepButton.AccessibleName='Verify retained Core runtime version';$deepButton.Visible=$false
    $activityButton=[Windows.Forms.Button]::new();$activityButton.AutoSize=$true;$activityButton.Text='Activity';$activityButton.AccessibleName='Local Activity';$activityButton.Visible=$ui.Async
    $footerButtons=[Windows.Forms.FlowLayoutPanel]::new();$footerButtons.AutoSize=$true;$footerButtons.FlowDirection='LeftToRight';$footerButtons.WrapContents=$true
    $footer.Controls.Remove($refresh);$footer.Controls.Add($footerButtons,0,1)
    foreach($b in @($refresh,$deepButton,$activityButton)){[void]$footerButtons.Controls.Add($b)}
    $form.AcceptButton=$refresh
    $showActivity=Get-Command Show-CafeCenterActivity -CommandType Function
    $activityButton.Add_Click({if($Root){& $showActivity $Root}}.GetNewClosure())
    $layout={
        if($ui.LayoutBusy){return};$ui.LayoutBusy=$true
        try{
            $width=[Math]::Max(320,($body.ClientSize.Width-$body.Padding.Horizontal-[Windows.Forms.SystemInformation]::VerticalScrollBarWidth-8))
            $labelWidth=[Math]::Max(270,($width-40));$body.SuspendLayout()
            $notice.MaximumSize=[Drawing.Size]::new([Math]::Max(240,($body.ClientSize.Width-40)),0)
            $footerButtons.MaximumSize=[Drawing.Size]::new([Math]::Max(240,($body.ClientSize.Width-40)),0)
            foreach($id in $ui.Order){
                $card=$ui.Cards[$id];$card.Panel.SuspendLayout()
                try{
                    $card.Panel.MaximumSize=[Drawing.Size]::new($width,0);$card.Panel.MinimumSize=[Drawing.Size]::new($width,0);$card.Panel.Width=$width
                    foreach($label in @($card.Title,$card.Health,$card.Details)){$label.MaximumSize=[Drawing.Size]::new($labelWidth,0)}
                    foreach($group in @($card.Primary,$card.Advanced)){$group.MaximumSize=[Drawing.Size]::new($labelWidth,0)}
                }finally{$card.Panel.ResumeLayout($true)}
            }
        }finally{$body.ResumeLayout($true);$ui.LayoutBusy=$false}
    }.GetNewClosure()
    $body.Add_SizeChanged($layout)
    # Event data holds the exact supplied adapter and UI references. Do not
    # create nested dynamic-module closures during refresh: WinPS 5.1 can
    # otherwise lose the parent form/notice and action context.
    $onActionClick={
        param($sender,$eventArgs)
        $binding=$sender.Tag;$actionForm=$binding.Form;$actionNotice=$binding.Notice
        if($binding.UI.Job){return}
        $actionFinished=$false
        try{
            if($binding.CloseFirst){$actionForm.Close()}
            $outcome=& $binding.Callback
            $actionFinished=$true
            if($binding.Root){
                $build='Not verified'
                if($binding.UI.Async -and -not $binding.UI.Stale){foreach($row in $binding.UI.Rows){
                    if($row.Id -ceq $binding.Id -and $row.PSObject.Properties['VersionState'] -and $row.VersionState -ceq 'VerifiedRuntime' -and (& $binding.UI.Freshness $row ([DateTime]::UtcNow.Ticks))){$build=$row.Version;break}
                }}
                try{$null=& $binding.WriteActivity -Root $binding.Root -Action $binding.Key -Outcome $outcome -Build $build}catch{}
            }
            if($binding.CloseAfter){$actionForm.Close()}
            elseif(-not $binding.CloseFirst){$actionNotice.Text=if($outcome -eq 'Closed'){'Cafe window closed.'}elseif($outcome -cin @('Enabled','AlreadyEnabled')){'Controller maintenance permission enabled.'}elseif($outcome -cin @('Disabled','AlreadyDisabled')){'Controller maintenance permission disabled; normal startup unchanged.'}elseif($outcome -cin @('AgentPausedConfirmed','AgentAlreadyPaused')){'Home Agent paused.'}elseif($outcome -cin @('AgentResumedConfirmed','AgentAlreadyResumed')){'Home Agent resumed locally; refresh to check connection.'}elseif($outcome -eq 'HomeStartupEnabled'){'Automatic Agent startup enabled; manual Start remains available.'}elseif($outcome -eq 'HomeStartupDisabled'){'Automatic Agent startup disabled; running Agent and pairing unchanged.'}elseif($outcome -eq 'StarterSeparate'){'Remove Home Starter through its authenticated Settings before disabling Agent startup.'}elseif($outcome -eq 'ManualUpdateRequested'){'Agent update discovery requested. Existing verification and idle requirements still apply.'}elseif($outcome -eq 'ManualUpdateNotAvailable'){'Update check unavailable. Start the verified Agent first.'}elseif($outcome -eq 'AgentQuitConfirmed'){'Home Agent quit confirmed; startup and pairing unchanged.'}elseif($outcome -eq 'AgentQuitDeferred'){'Quit not confirmed. No forced stop or retry.'}elseif($outcome -eq 'CoreShortcutCreated'){'Missing Desktop Cafe shortcut created. Runtime health was not tested.'}elseif($outcome -eq 'CoreShortcutAlreadyCurrent'){'The exact Desktop Cafe shortcut is already present.'}elseif($outcome -eq 'CoreShortcutConflict'){'Existing Desktop shortcut preserved. Resolve the conflict before retrying.'}elseif($outcome -eq 'CoreShortcutUnsafeDesktop'){'Desktop location could not be verified. No shortcut changed.'}elseif($outcome -eq 'CoreRepairNotVerified'){'Regular managed entry could not be verified. No repair performed.'}elseif($outcome -eq 'CoreShortcutUnconfirmed'){'Shortcut repair was not confirmed. No automatic retry.'}elseif($outcome -eq 'ManagedStartRequested'){'Agent start requested. Refresh to verify readiness.'}elseif($outcome -is [string] -and $outcome -cmatch '\A(?:BindingRequired|ControllerNotSupported|ControllerRestartCenterRequired|ControllerNotVerified|ControllerRequestUnconfirmed|ManagedStart[A-Za-z]+|DeferredBusy|OpenUnconfirmed|DesktopLaunchNotVerified|DesktopPayloadFailed|DesktopBusy|CS2Running|RecoveryRequired|Busy|Deferred|LocalQuit[A-Za-z]+|LocalControl[A-Za-z]+|IdentityNotVerified|NotIdleOrStale|StartupRouteChanged|QuitRequestFailed|ConsentNotChanged|NotAuthorized|PairChanged|ExistingConsentNeedsDisable|StartupChoice[A-Za-z]+|ManualStartPending|StartupDisabled|ManualUpdateNotConfirmed|CoreEntryNotVerified)\z'){'Request deferred or not confirmed: '+$outcome}else{'Request handed to Cafe. Check the resulting state.'};& $binding.UI.Reload}
        }catch{if(-not $actionFinished){if($binding.Root){try{$null=& $binding.WriteActivity -Root $binding.Root -Action $binding.Key -Failed}catch{}};$actionNotice.Text='Cafe could not complete the request. No success was assumed.'}}
    }
    $onAdvancedClick={
        param($sender,$eventArgs)
        $binding=$sender.Tag;$binding.UI.AdvancedExpanded[$binding.Id]=-not $binding.UI.AdvancedExpanded[$binding.Id]
        $binding.Group.Visible=[bool]$binding.UI.AdvancedExpanded[$binding.Id]
        $sender.Text=if($binding.UI.AdvancedExpanded[$binding.Id]){'Hide advanced options'}else{'Advanced options'}
        & $binding.Layout
    }
    # Populate only the fixed inventory families, preserving expanded state
    # across a refresh. No status text grants permissions or asserts proof.
    $load={
        if($ui.Loading){return};$ui.Loading=$true
        try{
            $rows=if($ui.Async){@($ui.Rows)}else{@(& $Inventory)}
            $focusKey=$null
            foreach($key in @($ui.Buttons.Keys)){if($ui.Buttons[$key].Focused){$focusKey=$key;break}}
            $body.SuspendLayout()
            foreach($prior in @($body.Controls)){$prior.Dispose()}
            $body.Controls.Clear();$ui.Cards.Clear();$ui.Buttons.Clear();$ui.Order=@()
            foreach($row in $rows){
                $id=[string]$row.Id
                if($id -cnotin @('cafe','agent','controller','starter') -or $ui.Cards.ContainsKey($id)){continue}
                $card=[Windows.Forms.FlowLayoutPanel]::new();$card.AutoSize=$true;$card.AutoSizeMode='GrowAndShrink';$card.FlowDirection='TopDown';$card.WrapContents=$false
                $card.BorderStyle='FixedSingle';$card.BackColor=[Drawing.SystemColors]::Window;$card.ForeColor=[Drawing.SystemColors]::WindowText
                $card.Padding=[Windows.Forms.Padding]::new(12,9,12,9);$card.Margin=[Windows.Forms.Padding]::new(0,0,0,9)
                $card.TabIndex=$ui.Order.Count;$card.TabStop=$false;$card.AccessibleName=([string]$row.Component+' card')
                $title=[Windows.Forms.Label]::new();$title.AutoSize=$true;$title.Font=[Drawing.Font]::new($form.Font.FontFamily,12,[Drawing.FontStyle]::Bold);$title.Text=[string]$row.Component;$title.TabStop=$false
                $health=[Windows.Forms.Label]::new();$health.AutoSize=$true;$health.Font=[Drawing.Font]::new($form.Font,[Drawing.FontStyle]::Bold);$health.Text='Status: '+$(if($ui.Stale){'Stale observation - '}else{''})+[string]$row.Health;$health.AccessibleName=([string]$row.Component+' '+$health.Text);$health.TabStop=$false
                $details=[Windows.Forms.Label]::new();$details.AutoSize=$true;$details.TabStop=$false
                $details.Text=('Version / build: '+[string]$row.Version+"`r`nRunning: "+[string]$row.Running+"`r`nStartup: "+[string]$row.Startup+"`r`nUpdate: "+[string]$row.Update)
                if($ui.Stale){$details.Text='Last observation (stale)'+"`r`n"+$details.Text}
                $details.AccessibleName=([string]$row.Component+': '+$details.Text)
                foreach($text in @($title,$health,$details)){$text.Margin=[Windows.Forms.Padding]::new(0,2,0,3);[void]$card.Controls.Add($text)}
                $primary=[Windows.Forms.FlowLayoutPanel]::new();$advanced=[Windows.Forms.FlowLayoutPanel]::new()
                foreach($group in @($primary,$advanced)){$group.AutoSize=$true;$group.AutoSizeMode='GrowAndShrink';$group.WrapContents=$true;$group.FlowDirection='LeftToRight';$group.Margin=[Windows.Forms.Padding]::new(0,4,0,0);$group.TabStop=$false}
                $primary.TabIndex=0;$advanced.TabIndex=2
                # Each action closure is still the exact named adapter supplied
                # by the verified caller; the card does not implement actions.
                foreach($spec in $specs){
                    if($spec[0] -cne $id){continue};$key=$spec[1]
                    if(-not $ui.Actions.ContainsKey($key) -or $ui.Actions[$key] -isnot [scriptblock]){continue}
                    $action=$ui.Actions[$key];$closeFirst=$key -ceq 'UpdateCafe';$closeAfter=$key -ceq 'Quit'
                    $button=[Windows.Forms.Button]::new();$button.AutoSize=$true;$button.MinimumSize=[Drawing.Size]::new(0,32);$button.Text=$spec[2];$button.Name='CafeCenter_'+$key
                    $button.AccessibleName=([string]$row.Component+': '+$button.Text);$button.TabStop=$true
                    $button.Tag=@{Callback=$action;Key=$key;Id=$id;Form=$form;Notice=$notice;UI=$ui;CloseFirst=$closeFirst;CloseAfter=$closeAfter;WriteActivity=$writeActivity;Root=$Root}
                    $button.Add_Click($onActionClick);$button.Enabled= -not [bool]$ui.Job
                    $group=if($spec[3]){$advanced}else{$primary};$button.TabIndex=$group.Controls.Count;[void]$group.Controls.Add($button);$ui.Buttons[$key]=$button
                }
                $primary.Visible=($primary.Controls.Count -gt 0);[void]$card.Controls.Add($primary)
                $toggle=$null
                if($advanced.Controls.Count){
                    $toggle=[Windows.Forms.Button]::new();$toggle.AutoSize=$true;$toggle.TabIndex=1;$toggle.MinimumSize=[Drawing.Size]::new(0,30);$toggle.AccessibleName=([string]$row.Component+' advanced options')
                    if(-not $ui.AdvancedExpanded.ContainsKey($id)){$ui.AdvancedExpanded[$id]=$false}
                    $toggle.Text=if($ui.AdvancedExpanded[$id]){'Hide advanced options'}else{'Advanced options'}
                    $advanced.Visible=[bool]$ui.AdvancedExpanded[$id]
                    $toggle.Tag=@{UI=$ui;Id=$id;Group=$advanced;Layout=$layout}
                    $toggle.Add_Click($onAdvancedClick)
                    [void]$card.Controls.Add($toggle)
                }else{$advanced.Visible=$false}
                [void]$card.Controls.Add($advanced)
                $ui.Cards[$id]=@{Panel=$card;Title=$title;Health=$health;Details=$details;Primary=$primary;Advanced=$advanced;AdvancedToggle=$toggle}
                $ui.Order+=@($id);[void]$body.Controls.Add($card)
            }
            & $layout
            if($focusKey -and $ui.Buttons.ContainsKey($focusKey) -and $ui.Buttons[$focusKey].CanFocus){[void]$ui.Buttons[$focusKey].Focus()}
        }catch{$notice.Text='Could not read all local status. No settings were changed.'}
        finally{$body.ResumeLayout($true);$ui.Loading=$false}
    }.GetNewClosure()
    $statusTimer=$null
    $ui.Paint=$load
    $ui.Reload=$load
    if($ui.Async){
        $startJob=Get-Command Start-CafeCenterStatusJob -CommandType Function
        $readJob=Get-Command Read-CafeCenterStatusJob -CommandType Function
        $resolve=Get-Command Get-CafeCenterStandaloneActions -CommandType Function
        $statusTimer=[Windows.Forms.Timer]::new();$statusTimer.Interval=150
        $request={
            param([bool]$deep=$false)
            if($ui.Job -or $ui.Closing){return}
            if($ResolveStandaloneActions -and -not $deep){
                try{$ui.Actions=& $resolve $Root}catch{$ui.Actions=@{}}
            }
            $ui.Job=& $startJob -Root $Root -IncludeRetainedProof:$deep
            if(-not $ui.Job){$header.Text='Local status unavailable';return}
            $header.Text=if($deep){'Checking retained Core proof...'}else{'Checking local components...'}
            $refresh.Text='Cancel check';$deepButton.Enabled=$false
            foreach($b in $ui.Buttons.Values){$b.Enabled=$false}
        }.GetNewClosure()
        $ui.Reload={& $request $false}.GetNewClosure()
        $refresh.Add_Click({
            if($ui.Job){$null=& $readJob $ui.Job -Cancel;$header.Text='Stopping status check...';return}
            & $request $false
        }.GetNewClosure())
        $deepButton.Add_Click({& $request $true}.GetNewClosure())
        $statusTimer.Add_Tick({
            if($ui.Job){
                $r=& $readJob $ui.Job -Cancel:$ui.Closing
                if(-not $ui.Job.Finished){return}
                $ui.Job=$null
                if($ui.Closing){$statusTimer.Stop();$form.Close();return}
                $refresh.Text='Refresh';$deepButton.Enabled=$true
                if($r.Status -ceq 'Checked'){
                    $ui.Rows=@($r.Rows);$ui.Stale=$false
                    $header.Text='Local components - checked'
                }else{
                    $ui.Stale=$true;$header.Text='Local status unavailable or cancelled'
                }
                $deepButton.Visible=($ui.Rows.Count -eq 1 -and $ui.Rows[0].PSObject.Properties['ReasonCode'] -and @('CoreEntryVerified','CoreRuntimeVerified') -ccontains [string]$ui.Rows[0].ReasonCode)
                & $ui.Paint
            }elseif(-not $ui.Stale -and $ui.Rows.Count -and $ui.Rows[0].PSObject.Properties['CheckedUtc'] -and -not (& $ui.Freshness $ui.Rows[0] ([DateTime]::UtcNow.Ticks))){
                $ui.Stale=$true;$header.Text='Local components - stale';& $ui.Paint
            }
        }.GetNewClosure())
        $form.Add_Shown({$statusTimer.Start();& $request $false}.GetNewClosure())
        $form.Add_FormClosing({
            param($sender,$e)
            if($ui.Job){
                $e.Cancel=$true;$ui.Closing=$true;$header.Text='Closing after status cancellation...'
                $null=& $readJob $ui.Job -Cancel;return
            }
            $statusTimer.Stop()
        }.GetNewClosure())
        $form.Add_FormClosed({$statusTimer.Stop();$statusTimer.Dispose()}.GetNewClosure())
    }else{$refresh.Add_Click($load)}
    & $load
    & $layout
    return [pscustomobject]@{Form=$form;Cards=$ui.Cards;Buttons=$ui.Buttons;Refresh=$refresh;Notice=$notice;Body=$body;AdvancedExpanded=$ui.AdvancedExpanded;Model=$ui;DeepCheck=$deepButton;Activity=$activityButton;StatusTimer=$statusTimer;Header=$header}
}
if(-not $NoShow){
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $view=New-CafeCenterForm -Root $root -Actions $(if($PSBoundParameters.ContainsKey('LocalActions')){$LocalActions}else{@{}}) -ResolveStandaloneActions:(-not $PSBoundParameters.ContainsKey('LocalActions'))
    try{[void]$view.Form.ShowDialog()}finally{$view.Form.Dispose()}
}
