# Windows PowerShell 5.1. Optional one-shot supervisor; no registration or live wiring.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHub.psm1') -ErrorAction Stop
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Messages=@{
    Disabled='Managed Cafe updates are off.'
    InvalidRoot='The managed Cafe store could not be opened.'
    Busy='Another Cafe update check is already running.'
    AlreadyChecked='The next update check is not due yet.'
    SourceUnavailable='Could not check GitHub. Cafe was not changed.'
    VerificationFailed='The update could not be verified. Cafe was not changed.'
    CurrentNeedsReview='The selected Cafe runtime needs a local review.'
    UpToDate='No newer eligible Cafe release was found.'
    StagedBusy='Update staged. It will wait for Cafe and CS2 to be idle.'
    AwaitingCurrentHealth='Waiting for the current Cafe Agent to check in before updating.'
    Updated='Cafe updated and the new agent checked in.'
    RolledBack='The update did not check in. Cafe restored the last confirmed release.'
    RecoveryPending='Update recovery is waiting for Cafe and CS2 to be idle.'
    RecoveryFailed='The last known Cafe release could not be restarted or confirmed.'
    Recovered='The last selected Cafe release is running again.'
    StateNeedsReview='The managed update status could not be read or saved.'
    NoState='No managed Cafe update check has run yet.'
}
function Get-CafeSupervisorProperty($Value,[string]$Name) {
    if($null -eq $Value){return}
    if($Value -is [Collections.IDictionary]){return $Value[$Name]}
    $property=$Value.PSObject.Properties[$Name]
    if($property){return $property.Value}
}
function Test-CafeSupervisorInteger($Value,[long]$Min,[long]$Max) {
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Min -and $Value -le $Max)
}
function ConvertTo-CafeSupervisorVersion($Value) {
    if($Value -isnot [string] -or $Value -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return}
    $date=[datetime]::MinValue
    if(-not [datetime]::TryParseExact($Value.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,
       [Globalization.DateTimeStyles]::None,[ref]$date)){return}
    return [version]::Parse($Value)
}
function Get-CafeSupervisorRoot([string]$Root) {
    if($Root -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z'){throw 'Invalid managed store.'}
    $full=[IO.Path]::GetFullPath($Root).TrimEnd('\')
    $anchor=[IO.Path]::GetPathRoot($full)
    if($full -ceq $anchor.TrimEnd('\') -or [IO.DriveInfo]::new($anchor).DriveType -ne [IO.DriveType]::Fixed){throw 'Invalid managed drive.'}
    $dir=$anchor
    foreach($part in $full.Substring($anchor.Length).Split([char]92)){
        $dir=[IO.Path]::Combine($dir,$part)
        $attributes=[IO.File]::GetAttributes($dir)
        if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or -not ($attributes -band [IO.FileAttributes]::Directory)){
            throw 'Redirected managed store.'
        }
    }
    return $full
}
function Test-CafeSupervisorLocalFile([string]$Path) {
    try{$attrs=[IO.File]::GetAttributes($Path)}
    catch [IO.FileNotFoundException]{return $false}
    if(($attrs -band [IO.FileAttributes]::Directory) -or ($attrs -band [IO.FileAttributes]::ReparsePoint)){throw 'Redirected managed file.'}
    return $true
}
function Enter-CafeSupervisorLocalLock([string]$Root,[string]$Name) {
    $path=Join-Path $Root $Name
    $null=Test-CafeSupervisorLocalFile $path
    try{return [IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
    catch [IO.IOException]{return}
}
function Enter-CafeManagedActivityFence {
    # Worker/shortcut callers hold this same handle for the complete operation.
    # Null means do not claim/start work. A restart must not acquire this fence
    # just to check in; the candidate advertises ready=false while unconfirmed.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    try{return (Enter-CafeSupervisorLocalLock (Get-CafeSupervisorRoot $Root) 'activity.lock')}
    catch{return}
}

function Test-CafeManagedCS2Idle {
    # Optional production IsIdle callback helper. No task/process is started or stopped.
    [CmdletBinding()]
    param()
    try{
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{$session=$self.SessionId}finally{$self.Dispose()}
        foreach($process in [Diagnostics.Process]::GetProcessesByName('cs2')){
            try{if(-not $process.HasExited -and $process.SessionId -eq $session){return $false}}
            finally{$process.Dispose()}
        }
        return $true
    }catch{return $false}
}

function New-CafeSupervisorState {
    return [ordered]@{Schema=1;LastCheckUtcTicks=[long]0;PendingVersion=$null;SelectedVersion=$null;
                      RecoveryRequired=$false;Status='NoState';ObservedVersion=$null;ObservedAtUtcTicks=[long]0}
}
function Read-CafeSupervisorState([string]$Root) {
    $path=Join-Path $Root 'supervisor-state.json'
    if(-not (Test-CafeSupervisorLocalFile $path)){return (New-CafeSupervisorState)}
    $stream=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt 2048){throw 'Invalid supervisor state length.'}
        $reader=[IO.StreamReader]::new($stream,$script:Utf8,$false,1024,$true)
        try{$raw=$reader.ReadToEnd()}finally{$reader.Dispose()}
    }finally{$stream.Dispose()}
    if($raw.Length -gt 2048 -or -not $raw.TrimStart().StartsWith('{')){throw 'Invalid supervisor state.'}
    $record=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    $state=New-CafeSupervisorState
    $keys=@($state.Keys)
    if(@($record.PSObject.Properties.Name).Count -ne $keys.Count){throw 'Invalid supervisor state fields.'}
    foreach($name in $keys){
        if($name -cnotin $record.PSObject.Properties.Name){throw 'Missing supervisor state field.'}
        $state[$name]=$record.$name
    }
    $now=[DateTime]::UtcNow.Ticks
    if(-not (Test-CafeSupervisorInteger $state.Schema 1 1) -or
       -not (Test-CafeSupervisorInteger $state.LastCheckUtcTicks 0 ($now+[TimeSpan]::FromMinutes(5).Ticks)) -or
       -not (Test-CafeSupervisorInteger $state.ObservedAtUtcTicks 0 ($now+[TimeSpan]::FromMinutes(5).Ticks)) -or
       $state.RecoveryRequired -isnot [bool] -or $state.Status -isnot [string] -or
       $state.Status -cnotin $script:Messages.Keys){throw 'Invalid supervisor state data.'}
    foreach($name in @('PendingVersion','SelectedVersion','ObservedVersion')){
        if($null -ne $state[$name] -and $null -eq (ConvertTo-CafeSupervisorVersion $state[$name])){throw 'Invalid supervisor state version.'}
    }
    return $state
}
function Write-CafeSupervisorState([string]$Root,$State) {
    $path=Join-Path $Root 'supervisor-state.json'
    $exists=Test-CafeSupervisorLocalFile $path
    $temp=Join-Path $Root ('supervisor.'+[guid]::NewGuid().ToString('N')+'.tmp')
    $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $State -Compress))
    try{
        $stream=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}
        finally{$stream.Dispose()}
        if($exists){[IO.File]::Replace($temp,$path,[NullString]::Value)}
        else{[IO.File]::Move($temp,$path)}
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function New-CafeSupervisorResult([string]$Status,$State,[bool]$Fresh=$false) {
    [pscustomobject]@{
        Status=$Status
        Message=$script:Messages[$Status]
        SelectedVersion=if($State){$State.SelectedVersion}else{$null}
        StagedVersion=if($State){$State.PendingVersion}else{$null}
        RunningVersion=if($State -and $Fresh){$State.ObservedVersion}else{$null}
        LastObservedVersion=if($State){$State.ObservedVersion}else{$null}
        LastObservedUtcTicks=if($State){$State.ObservedAtUtcTicks}else{[long]0}
        LastCheckUtcTicks=if($State){$State.LastCheckUtcTicks}else{[long]0}
        RecoveryRequired=if($State){$State.RecoveryRequired}else{$false}
    }
}
function Complete-CafeSupervisor([string]$Root,$State,[string]$Status,[bool]$Fresh=$false) {
    $State.Status=$Status
    Write-CafeSupervisorState $Root $State
    return (New-CafeSupervisorResult $Status $State $Fresh)
}
function Get-CafeManagedSupervisorState {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    try{
        $state=Read-CafeSupervisorState (Get-CafeSupervisorRoot $Root)
        # A persisted observation is historical, never a live-process assertion.
        return (New-CafeSupervisorResult $state.Status $state)
    }catch{return (New-CafeSupervisorResult 'StateNeedsReview')}
}
function Test-CafeSupervisorCallback([scriptblock]$Check,[string]$Root) {
    try{$value=& $Check $Root;return ($value -is [bool] -and $value)}
    catch{return $false}
}
function Get-CafeSupervisorAgentDigest($Release) {
    $hash=[Security.Cryptography.SHA256]::Create()
    $stream=$null
    try{
        $stream=[IO.File]::OpenRead($Release.AgentPath)
        return [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-','').ToLowerInvariant()
    }finally{if($stream){$stream.Dispose()};$hash.Dispose()}
}
function Read-CafeSupervisorHealth($Lifecycle,$Release,[string]$Digest,$Ticket,[long]$NotBefore) {
    try{$health=& $Lifecycle.ReadHealth $Release}catch{return}
    $pidValue=Get-CafeSupervisorProperty $health 'ProcessId'
    $started=Get-CafeSupervisorProperty $health 'ProcessStartedUtcTicks'
    $polled=Get-CafeSupervisorProperty $health 'LastSuccessfulPollUtcTicks'
    $connected=Get-CafeSupervisorProperty $health 'Connected'
    $now=[DateTime]::UtcNow.Ticks
    if((Get-CafeSupervisorProperty $health 'BuildVersion') -cne $Release.Version -or
       (Get-CafeSupervisorProperty $health 'AgentSha256') -cne $Digest -or $connected -isnot [bool] -or -not $connected -or
       -not (Test-CafeSupervisorInteger $pidValue 1 ([int]::MaxValue)) -or
       -not (Test-CafeSupervisorInteger $started 1 $now) -or
       -not (Test-CafeSupervisorInteger $polled $started $now) -or $polled -lt $NotBefore -or
       $polled -lt ($now-[TimeSpan]::FromSeconds(30).Ticks)){return}
    if($Ticket -and ($pidValue -ne (Get-CafeSupervisorProperty $Ticket 'ProcessId') -or
       $started -ne (Get-CafeSupervisorProperty $Ticket 'ProcessStartedUtcTicks') -or $started -lt $NotBefore)){return}
    return [long]$polled
}
function Set-CafeSupervisorObservation($State,$Release,[long]$Observed) {
    if($Observed -gt 0){$State.ObservedVersion=$Release.Version;$State.ObservedAtUtcTicks=$Observed}
}
function Restart-CafeSupervisorExpected($Lifecycle,$Release,[int]$HealthTimeoutSeconds,[int]$HealthProbeMilliseconds) {
    try{
        $digest=Get-CafeSupervisorAgentDigest $Release
        $requested=[DateTime]::UtcNow.Ticks
        $ticket=& $Lifecycle.RestartExpected $Release $requested
        if(-not (Test-CafeSupervisorInteger (Get-CafeSupervisorProperty $ticket 'ProcessId') 1 ([int]::MaxValue)) -or
           -not (Test-CafeSupervisorInteger (Get-CafeSupervisorProperty $ticket 'ProcessStartedUtcTicks') $requested ([DateTime]::UtcNow.Ticks))){return}
        $clock=[Diagnostics.Stopwatch]::StartNew()
        do{
            $signal=Read-CafeSupervisorHealth $Lifecycle $Release $digest $ticket $requested
            if($signal){return [long]$signal}
            if($clock.Elapsed.TotalSeconds -ge $HealthTimeoutSeconds){return}
            Start-Sleep -Milliseconds $HealthProbeMilliseconds
        }while($clock.Elapsed.TotalSeconds -le $HealthTimeoutSeconds)
    }catch{return}
}

function Invoke-CafeSupervisorRecovery([string]$Root,$State,$Current,$Lifecycle,[scriptblock]$Gate,
                                        [int]$HealthTimeoutSeconds,[int]$HealthProbeMilliseconds) {
    # Caller holds the activity fence. A delayed response cannot roll back a different build.
    if(-not (& $Gate)){return (Complete-CafeSupervisor $Root $State 'RecoveryPending')}
    $hadRollback=$false
    $State.RecoveryRequired=$true
    Write-CafeSupervisorState $Root $State
    if($Current.Status -cne 'Active' -or -not $Current.Confirmed){
        if(-not (ConvertTo-CafeSupervisorVersion $Current.Version)){
            return (Complete-CafeSupervisor $Root $State 'CurrentNeedsReview')
        }
        $known=Rollback-CafeManagedRelease -Root $Root -ExpectedCurrentVersion $Current.Version -IdleCheck $Gate
        if($known.Status -in @('Busy','DeferredBusy')){return (Complete-CafeSupervisor $Root $State 'RecoveryPending')}
        if($known.Status -cne 'RolledBack'){return (Complete-CafeSupervisor $Root $State 'RecoveryFailed')}
        $hadRollback=$true
        $State.PendingVersion=$null
        $State.SelectedVersion=$known.Version
        Write-CafeSupervisorState $Root $State
        $Current=$known
    }
    if(-not (& $Gate)){return (Complete-CafeSupervisor $Root $State 'RecoveryPending')}
    # For a prior interrupted recovery, an already checked-in confirmed agent
    # is enough; for a just-requested rollback, restart the previous pair.
    $observation=$null
    if(-not $hadRollback){
        $digest=Get-CafeSupervisorAgentDigest $Current
        $observation=Read-CafeSupervisorHealth $Lifecycle $Current $digest $null 0
    }
    if(-not $observation){$observation=Restart-CafeSupervisorExpected $Lifecycle $Current $HealthTimeoutSeconds $HealthProbeMilliseconds}
    if(-not $observation){return (Complete-CafeSupervisor $Root $State 'RecoveryFailed')}
    Set-CafeSupervisorObservation $State $Current $observation
    $State.RecoveryRequired=$false
    $State.PendingVersion=$null
    $recoveryStatus=if($hadRollback){'RolledBack'}else{'Recovered'}
    return (Complete-CafeSupervisor $Root $State $recoveryStatus $true)
}

function Invoke-CafeManagedSupervisor {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Lifecycle,
        [Parameter(Mandatory)][ValidateSet('Startup','Scheduled')][string]$RunTrigger,
        [ValidateRange(60,1440)][int]$CheckIntervalMinutes=240,
        [ValidateRange(1,120)][int]$HealthTimeoutSeconds=45,
        [ValidateRange(20,5000)][int]$HealthProbeMilliseconds=250,
        [scriptblock]$Stage={param($Store) Invoke-CafeManagedGitHubStage -Root $Store}
    )
    # Callbacks are explicit trusted local adapters, not dashboard input.
    foreach($name in @('IsEnabled','IsIdle','RestartExpected','ReadHealth')){
        if($Lifecycle[$name] -isnot [scriptblock]){throw ('Missing managed lifecycle callback: '+$name)}
    }
    try{$Root=Get-CafeSupervisorRoot $Root}catch{return (New-CafeSupervisorResult 'InvalidRoot')}
    if(-not (Test-CafeSupervisorCallback $Lifecycle.IsEnabled $Root)){return (New-CafeSupervisorResult 'Disabled')}
    try{$runner=Enter-CafeSupervisorLocalLock $Root 'supervisor.lock'}
    catch{return (New-CafeSupervisorResult 'StateNeedsReview')}
    if(-not $runner){return (New-CafeSupervisorResult 'Busy')}
    $fence=$null
    $state=$null
    try{
        try{$state=Read-CafeSupervisorState $Root}catch{return (New-CafeSupervisorResult 'StateNeedsReview')}
        $current=Get-CafeManagedCurrent -Root $Root
        $state.SelectedVersion=if(ConvertTo-CafeSupervisorVersion $current.Version){$current.Version}else{$null}
        $idlePolicy=$Lifecycle.IsIdle
        $enablePolicy=$Lifecycle.IsEnabled
        $gate={
            try{
                $enabled=& $enablePolicy $Root
                if($enabled -isnot [bool] -or -not $enabled){return $false}
                $idle=& $idlePolicy $Root
                return ($idle -is [bool] -and $idle)
            }catch{return $false}
        }.GetNewClosure()
        if($current.Status -cnotin @('Active','InvalidCurrent') -or -not $current.Version){
            return (Complete-CafeSupervisor $Root $state 'CurrentNeedsReview')
        }
        if(-not $current.Confirmed -or $state.RecoveryRequired){
            $state.RecoveryRequired=$true
            $fence=Enter-CafeManagedActivityFence -Root $Root
            if(-not $fence){return (Complete-CafeSupervisor $Root $state 'RecoveryPending')}
            # No new remote command or managed launch can claim the full lease here.
            $current=Get-CafeManagedCurrent -Root $Root
            return (Invoke-CafeSupervisorRecovery $Root $state $current $Lifecycle $gate $HealthTimeoutSeconds $HealthProbeMilliseconds)
        }

        # A previous check can stage while busy. Revisit that local candidate
        # before any network check. The entry point itself never loops polling.
        if(-not $state.PendingVersion){
            $now=[DateTime]::UtcNow.Ticks
            if($state.LastCheckUtcTicks -gt 0 -and
               ($now-$state.LastCheckUtcTicks) -lt [TimeSpan]::FromMinutes($CheckIntervalMinutes).Ticks){
                # Do not replace a meaningful failure with a low-value cadence skip.
                return (New-CafeSupervisorResult 'AlreadyChecked' $state)
            }
            $state.LastCheckUtcTicks=$now
            Write-CafeSupervisorState $Root $state
            try{$candidate=& $Stage $Root}catch{return (Complete-CafeSupervisor $Root $state 'SourceUnavailable')}
            $status=Get-CafeSupervisorProperty $candidate 'Status'
            switch -CaseSensitive ($status){
                'NoEligibleRelease' {return (Complete-CafeSupervisor $Root $state 'UpToDate')}
                'ReleaseFeedUnavailable' {return (Complete-CafeSupervisor $Root $state 'SourceUnavailable')}
                'ReleaseDownloadUnavailable' {return (Complete-CafeSupervisor $Root $state 'SourceUnavailable')}
                'Busy' {return (Complete-CafeSupervisor $Root $state 'Busy')}
            }
            $version=Get-CafeSupervisorProperty $candidate 'Version'
            $candidateOrder=ConvertTo-CafeSupervisorVersion $version
            $minimum=ConvertTo-CafeSupervisorVersion $current.HighWaterVersion
            if($status -cnotin @('Staged','AlreadyStaged') -or -not $candidateOrder -or -not $minimum -or $candidateOrder -le $minimum){
                return (Complete-CafeSupervisor $Root $state 'VerificationFailed')
            }
            $state.PendingVersion=$version
            Write-CafeSupervisorState $Root $state
        }
        $fence=Enter-CafeManagedActivityFence -Root $Root
        if(-not $fence -or -not (& $gate)){return (Complete-CafeSupervisor $Root $state 'StagedBusy')}
        $current=Get-CafeManagedCurrent -Root $Root
        if($current.Status -cne 'Active' -or -not $current.Confirmed){
            return (Complete-CafeSupervisor $Root $state 'CurrentNeedsReview')
        }
        $state.SelectedVersion=$current.Version
        # Do not silently replace the only healthy agent starting on an
        # offline ProDesk day. First verify a fresh check-in for the old build.
        $lastSignal=Read-CafeSupervisorHealth $Lifecycle $current (Get-CafeSupervisorAgentDigest $current) $null 0
        if(-not $lastSignal){return (Complete-CafeSupervisor $Root $state 'AwaitingCurrentHealth')}
        Set-CafeSupervisorObservation $state $current $lastSignal

        # Write the recovery intent before changing the pointer. A dead
        # supervisor cannot leave a pending candidate treated as healthy.
        $state.RecoveryRequired=$true
        Write-CafeSupervisorState $Root $state
        $activated=Switch-CafeManagedRelease -Root $Root -Version $state.PendingVersion -IdleCheck $gate
        if($activated.Status -cne 'Activated'){
            $state.RecoveryRequired=$false
            if($activated.Status -in @('Busy','DeferredBusy')){return (Complete-CafeSupervisor $Root $state 'StagedBusy' $true)}
            $state.PendingVersion=$null
            return (Complete-CafeSupervisor $Root $state 'VerificationFailed' $true)
        }
        $state.SelectedVersion=$activated.Version
        Write-CafeSupervisorState $Root $state
        $newSignal=$null
        if(& $gate){$newSignal=Restart-CafeSupervisorExpected $Lifecycle $activated $HealthTimeoutSeconds $HealthProbeMilliseconds}
        if($newSignal){
            $confirmed=Confirm-CafeManagedRelease -Root $Root -Version $activated.Version
            if($confirmed.Status -ceq 'Confirmed'){
                Set-CafeSupervisorObservation $state $confirmed $newSignal
                $state.RecoveryRequired=$false
                $state.PendingVersion=$null
                return (Complete-CafeSupervisor $Root $state 'Updated' $true)
            }
        }
        return (Invoke-CafeSupervisorRecovery $Root $state (Get-CafeManagedCurrent -Root $Root) $Lifecycle $gate $HealthTimeoutSeconds $HealthProbeMilliseconds)
    }catch{return (New-CafeSupervisorResult 'StateNeedsReview' $state)}
    finally{if($fence){$fence.Dispose()};$runner.Dispose()}
}

Export-ModuleMember -Function Invoke-CafeManagedSupervisor,Get-CafeManagedSupervisorState,Enter-CafeManagedActivityFence,Test-CafeManagedCS2Idle
