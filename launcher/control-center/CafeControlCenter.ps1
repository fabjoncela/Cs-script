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
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4')){
            if(Test-CafeCenterLocalPathPresent (Join-Path $Root ('Managed\'+$leaf))){return}
        }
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
        return @{CoreOpen={& $open $Root}.GetNewClosure()}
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
function New-CafeCenterForm {
    param([scriptblock]$Inventory,[hashtable]$Actions=@{})
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form=[Windows.Forms.Form]::new()
    $form.Text='Cafe Control Center';$form.Size=[Drawing.Size]::new(870,410);$form.MinimumSize=[Drawing.Size]::new(690,340)
    $form.StartPosition='CenterScreen'
    $grid=[Windows.Forms.ListView]::new()
    $grid.View='Details';$grid.FullRowSelect=$true;$grid.Dock='Fill';$grid.AccessibleName='Installed Cafe components'
    $columns=@(@('Component',140),@('Version / build',125),@('Health',215),@('Running',120),@('Startup',150),@('Update',96))
    foreach($column in $columns){[void]$grid.Columns.Add([string]$column[0],[int]$column[1])}
    $footer=[Windows.Forms.FlowLayoutPanel]::new();$footer.Dock='Bottom';$footer.Height=96
    $notice=[Windows.Forms.Label]::new();$notice.Dock='Bottom';$notice.Height=46
    $notice.Text='Offline inventory. Unverified records are not proof of installation or startup.'
    $form.Controls.Add($grid);$form.Controls.Add($notice);$form.Controls.Add($footer)
    $refresh=[Windows.Forms.Button]::new();$refresh.Text='Refresh';[void]$footer.Controls.Add($refresh)
    $load={
        try{
            $grid.BeginUpdate();$grid.Items.Clear()
            foreach($row in @(& $Inventory)){
                $item=[Windows.Forms.ListViewItem]::new([string]$row.Component)
                foreach($field in @('Version','Health','Running','Startup','Update')){[void]$item.SubItems.Add([string]$row.$field)}
                [void]$grid.Items.Add($item)
            }
        }catch{$notice.Text='Could not read all local status. No settings were changed.'}
        finally{$grid.EndUpdate()}
    }.GetNewClosure()
    $refresh.Add_Click($load)
    # Only internal callers can provide named UI actions. The standalone host passes none.
    foreach($spec in @(@('CoreOpen','Open / check Cafe update'),@('OpenCafe','Open Cafe'),@('CheckAgentUpdate','Check Agent update'),@('StartAgent','Start Home Agent'),@('QuitAgent','Quit Home Agent'),@('PauseAgent','Pause Agent'),@('ResumeAgent','Resume Agent'),@('StartupEnable','Enable Agent startup'),@('StartupDisable','Disable Agent startup'),@('MaintenanceEnable','Allow controller maintenance'),@('MaintenanceDisable','Disable maintenance permission'),@('HomeSettings','Home Agent Settings'),@('StarterSettings','Home Starter Settings'),@('UpdateCafe','Check for Cafe Update'),@('Pause','Pause / Resume Agent'),@('Quit','Quit Agent'))){
        $key=$spec[0]
        if(-not $Actions.ContainsKey($key) -or $Actions[$key] -isnot [scriptblock]){continue}
        $action=$Actions[$key]
        $closeFirst=$key -ceq 'UpdateCafe'
        $closeAfter=$key -ceq 'Quit'
        $button=[Windows.Forms.Button]::new();$button.AutoSize=$true;$button.Text=$spec[1]
        $button.Add_Click({
            try{
                if($closeFirst){$form.Close()}
                $outcome=& $action
                if($closeAfter){$form.Close()}
                elseif(-not $closeFirst){$notice.Text=if($outcome -eq 'Closed'){'Cafe window closed.'}elseif($outcome -cin @('Enabled','AlreadyEnabled')){'Controller maintenance permission enabled.'}elseif($outcome -cin @('Disabled','AlreadyDisabled')){'Controller maintenance permission disabled; normal startup unchanged.'}elseif($outcome -cin @('AgentPausedConfirmed','AgentAlreadyPaused')){'Home Agent paused.'}elseif($outcome -cin @('AgentResumedConfirmed','AgentAlreadyResumed')){'Home Agent resumed locally; refresh to check connection.'}elseif($outcome -eq 'HomeStartupEnabled'){'Automatic Agent startup enabled; manual Start remains available.'}elseif($outcome -eq 'HomeStartupDisabled'){'Automatic Agent startup disabled; running Agent and pairing unchanged.'}elseif($outcome -eq 'StarterSeparate'){'Remove Home Starter through its authenticated Settings before disabling Agent startup.'}elseif($outcome -eq 'ManualUpdateRequested'){'Agent update discovery requested. Existing verification and idle requirements still apply.'}elseif($outcome -eq 'ManualUpdateNotAvailable'){'Update check unavailable. Start the verified Agent first.'}elseif($outcome -eq 'AgentQuitConfirmed'){'Home Agent quit confirmed; startup and pairing unchanged.'}elseif($outcome -eq 'AgentQuitDeferred'){'Quit not confirmed. No forced stop or retry.'}elseif($outcome -eq 'ManagedStartRequested'){'Agent start requested. Refresh to verify readiness.'}elseif($outcome -is [string] -and $outcome -cmatch '\A(?:BindingRequired|ControllerNotSupported|ControllerRestartCenterRequired|ControllerNotVerified|ControllerRequestUnconfirmed|ManagedStart[A-Za-z]+|DeferredBusy|OpenUnconfirmed|DesktopLaunchNotVerified|DesktopPayloadFailed|DesktopBusy|CS2Running|RecoveryRequired|Busy|Deferred|LocalQuit[A-Za-z]+|LocalControl[A-Za-z]+|IdentityNotVerified|NotIdleOrStale|StartupRouteChanged|QuitRequestFailed|ConsentNotChanged|NotAuthorized|PairChanged|ExistingConsentNeedsDisable|StartupChoice[A-Za-z]+|ManualStartPending|StartupDisabled|ManualUpdateNotConfirmed|CoreEntryNotVerified)\z'){'Request deferred or not confirmed: '+$outcome}else{'Request handed to Cafe. Check the resulting state.'}; & $load}
            }
            catch{$notice.Text='Cafe could not complete the request. No success was assumed.'}
        }.GetNewClosure())
        [void]$footer.Controls.Add($button)
    }
    & $load
    return [pscustomobject]@{Form=$form;Grid=$grid;Refresh=$refresh;Notice=$notice;Actions=$footer}
}
if(-not $NoShow){
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $reader=Get-Command Get-CafeCenterInventory -CommandType Function
    $read={& $reader -Root $root}.GetNewClosure()
    $view=New-CafeCenterForm -Inventory $read -Actions $(if($PSBoundParameters.ContainsKey('LocalActions')){$LocalActions}else{Get-CafeCenterStandaloneActions $root})
    try{[void]$view.Form.ShowDialog()}finally{$view.Form.Dispose()}
}
