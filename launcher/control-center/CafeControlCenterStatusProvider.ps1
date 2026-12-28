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
