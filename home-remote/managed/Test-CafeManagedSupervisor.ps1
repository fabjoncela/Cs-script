
# Windows PowerShell 5.1. Real signed packages, simulated network/processes only.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -Force -DisableNameChecking
$temporaryRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$fixtureName='Cafe-Managed-Supervisor-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temporaryRoot $fixtureName
$store=Join-Path $fixture 'managed'
$pairing=Join-Path $fixture 'pairing-fixture.txt'
$null=[IO.Directory]::CreateDirectory($store)
[IO.File]::WriteAllText($pairing,'local pairing fixture stays unchanged')
$public=Join-Path $store 'publisher-key.xml'
$private=Join-Path $fixture 'disposable-signing-key.xml'
$rsa=[Security.Cryptography.RSACng]::new(2048)
try{[IO.File]::WriteAllText($public,$rsa.ToXmlString($false));[IO.File]::WriteAllText($private,$rsa.ToXmlString($true))}
finally{$rsa.Dispose()}
$repo=Join-Path $PSScriptRoot '../..'
$producer=Join-Path $PSScriptRoot 'Release-Package.ps1'
$bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$utf8=[Text.UTF8Encoding]::new($false)
$script:fixtureEnabled=$false
$script:fixtureIdle=$true
$script:idleCalls=0
$script:idleLimit=100
$script:offered=$null
$script:stageCalls=0
$script:restartCalls=@()
$script:probeHealth=$null
$script:badVersion=''
$script:clockPid=400
$script:badHealth='wrong-version'
$script:fixtureStore=$store

function New-FixedPackage([string]$Version) {
    $source=Join-Path $fixture ('source-'+$Version)
    $release=Join-Path $fixture ('release-'+$Version)
    $null=[IO.Directory]::CreateDirectory((Join-Path $source 'home-remote'))
    Copy-Item -LiteralPath (Join-Path $repo 'home-remote/HomeRemote.ps1') -Destination (Join-Path $source 'home-remote/HomeRemote.ps1')
    [IO.File]::WriteAllText((Join-Path $source 'cafe.bat'),([regex]::Replace($bat,'(?m)^# CAFE_RELEASE=[0-9.]+\r$','# CAFE_RELEASE='+$Version+[char]13)),$utf8)
    $null=& $producer -SourceDirectory $source -OutputDirectory $release -SigningKeyPath $private -PublicKeyPath $public
    return @{Root=$store;ManifestPath=(Join-Path $release 'cafe-home-runtime.manifest.json');
             SignaturePath=(Join-Path $release 'cafe-home-runtime.manifest.sig');PackagePath=(Join-Path $release 'cafe-home-runtime.zip')}
}
function Set-FixtureHealthy($Current) {
    $script:probeHealth=[pscustomobject]@{
        BuildVersion=$Current.Version;AgentSha256=(Get-FileHash -LiteralPath $Current.AgentPath -Algorithm SHA256).Hash.ToLowerInvariant()
        ProcessId=$script:clockPid;ProcessStartedUtcTicks=[DateTime]::UtcNow.Ticks;Connected=$true;Ready=$false
    }
}
function Assert-Status($Result,[string]$Expected) {
    if($Result.Status -cne $Expected){throw ('Expected '+$Expected+'; got '+($Result|ConvertTo-Json -Compress))}
}
function Reset-FixtureCadence {
    $stateFile=Join-Path $store 'supervisor-state.json'
    $state=Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
    $state.LastCheckUtcTicks=[long]0
    [IO.File]::WriteAllText($stateFile,(ConvertTo-Json -InputObject $state -Compress),$utf8)
}
$lifecycle=@{
    IsEnabled={param($Root) return $script:fixtureEnabled}
    IsIdle={
        param($Root)
        $script:idleCalls++
        return ($script:fixtureIdle -and $script:idleCalls -le $script:idleLimit)
    }
    RestartExpected={
        param($Release,$RequestUtcTicks)
        # A competing job/shortcut cannot start while candidate or fallback is restarted.
        $wouldBeJob=Enter-CafeManagedActivityFence -Root $script:fixtureStore
        if($wouldBeJob){$wouldBeJob.Dispose();throw 'Supervisor let a competing job start.'}
        $script:restartCalls+=@($Release.Version)
        $script:clockPid++
        Set-FixtureHealthy $Release
        if($Release.Version -ceq $script:badVersion){
            switch($script:badHealth){
                'wrong-version' {$script:probeHealth.BuildVersion='2026.01.01.1'}
                'wrong-digest' {$script:probeHealth.AgentSha256='0'*64}
                'wrong-pid' {$script:probeHealth.ProcessId+=10000}
                'stale' {$script:probeHealth.Connected=$false}
            }
        }
        return @{ProcessId=$script:clockPid;ProcessStartedUtcTicks=$script:probeHealth.ProcessStartedUtcTicks}
    }
    ReadHealth={
        param($Release)
        if(-not $script:probeHealth){return}
        [pscustomobject]@{
            BuildVersion=$script:probeHealth.BuildVersion;AgentSha256=$script:probeHealth.AgentSha256
            ProcessId=$script:probeHealth.ProcessId;ProcessStartedUtcTicks=$script:probeHealth.ProcessStartedUtcTicks
            LastSuccessfulPollUtcTicks=[DateTime]::UtcNow.Ticks;Connected=$script:probeHealth.Connected;Ready=$false
        }
    }
}
$stage={
    param($Root)
    $script:stageCalls++
    if($script:offered -is [string]){return @{Status=$script:offered}}
    $offer=$script:offered
    if(-not $offer){return @{Status='NoEligibleRelease'}}
    return (Stage-CafeManagedRelease @offer)
}
$params=@{Root=$store;Lifecycle=$lifecycle;RunTrigger='Startup';HealthTimeoutSeconds=1;HealthProbeMilliseconds=30;Stage=$stage}
try{
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'Disabled'
    if($stageCalls -ne 0 -or (Test-Path -LiteralPath (Join-Path $store 'supervisor.lock'))){throw 'Disabled supervisor accessed update state.'}
    $one='2026.12.18.51';$two='2026.12.18.52';$three='2026.12.18.53';$four='2026.12.18.54'
    $base=New-FixedPackage $one
    Assert-Status (Stage-CafeManagedRelease @base) 'Staged'
    Assert-Status (Switch-CafeManagedRelease -Root $store -Version $one -IdleCheck {$true}) 'Activated'
    Assert-Status (Confirm-CafeManagedRelease -Root $store -Version $one) 'Confirmed'
    Set-FixtureHealthy (Get-CafeManagedCurrent -Root $store)
    $script:fixtureEnabled=$true
    $script:offered=New-FixedPackage $two
    $job=Enter-CafeManagedActivityFence -Root $store
    if(-not $job){throw 'Fixture could not acquire the managed job fence.'}
    try{Assert-Status (Invoke-CafeManagedSupervisor @params) 'StagedBusy'}
    finally{$job.Dispose()}
    $params.RunTrigger='Scheduled'
    $script:fixtureIdle=$false
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'StagedBusy'
    if($stageCalls -ne 1 -or $restartCalls.Count -or (Get-CafeManagedCurrent -Root $store).Version -cne $one){
        throw 'A busy job/CS2 prompted a new fetch or changed the active release.'
    }
    $script:fixtureIdle=$true
    $script:probeHealth.Connected=$false
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'AwaitingCurrentHealth'
    Set-FixtureHealthy (Get-CafeManagedCurrent -Root $store)
    $updated=Invoke-CafeManagedSupervisor @params
    Assert-Status $updated 'Updated'
    if($updated.RunningVersion -cne $two -or -not (Get-CafeManagedCurrent -Root $store).Confirmed -or $stageCalls -ne 1){
        throw 'A fresh expected-process check-in or staging cadence was not enforced.'
    }
    $stored=Get-CafeManagedSupervisorState -Root $store
    if($stored.RunningVersion -or $stored.LastObservedVersion -cne $two -or $stored.SelectedVersion -cne $two){throw 'Persisted status claimed the process was still running.'}
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'AlreadyChecked'
    if($stageCalls -ne 1){throw 'Startup/scheduled checks ran before the interval elapsed.'}

    Reset-FixtureCadence
    $script:offered='ReleaseFeedUnavailable'
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'SourceUnavailable'
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'AlreadyChecked'
    Assert-Status (Get-CafeManagedSupervisorState -Root $store) 'SourceUnavailable'
    if($restartCalls.Count -ne 1){throw 'An offline release feed restarted Cafe.'}

    Reset-FixtureCadence
    $script:offered=New-FixedPackage $three
    $script:badVersion=$three
    $script:badHealth='wrong-pid'
    $rolled=Invoke-CafeManagedSupervisor @params
    Assert-Status $rolled 'RolledBack'
    $current=Get-CafeManagedCurrent -Root $store
    if($current.Version -cne $two -or $current.HighWaterVersion -cne $three -or
       $rolled.RunningVersion -cne $two -or $rolled.RecoveryRequired){throw 'Wrong-process health did not restore the previous verified build.'}
    if(($restartCalls -join ',') -cne "$two,$three,$two"){throw 'Unexpected restart order after wrong-process health.'}

    Reset-FixtureCadence
    $script:offered=New-FixedPackage $four
    $script:idleCalls=0
    $script:idleLimit=2
    $interrupted=Invoke-CafeManagedSupervisor @params
    Assert-Status $interrupted 'RecoveryPending'
    if(-not $interrupted.RecoveryRequired -or (Get-CafeManagedCurrent -Root $store).Confirmed){throw 'A mid-switch CS2 state let the candidate become confirmed.'}
    $countBeforeRecovery=$script:stageCalls
    $script:idleLimit=100
    $recovered=Invoke-CafeManagedSupervisor @params
    Assert-Status $recovered 'RolledBack'
    if($script:stageCalls -ne $countBeforeRecovery -or $recovered.RunningVersion -cne $two){
        throw 'Recovery checked GitHub or failed to restore the last healthy build.'
    }
    $guard=[IO.FileStream]::new((Join-Path $store 'supervisor.lock'),'Open','ReadWrite','None')
    try{Assert-Status (Invoke-CafeManagedSupervisor @params) 'Busy'}
    finally{$guard.Dispose()}
    [IO.File]::WriteAllText((Join-Path $store 'supervisor-state.json'),'{"schema":1}')
    Assert-Status (Invoke-CafeManagedSupervisor @params) 'StateNeedsReview'
    if([IO.File]::ReadAllText($pairing) -cne 'local pairing fixture stays unchanged'){throw 'Supervisor altered unrelated pairing data.'}
    'PASS: signed candidate, opt-in, cadence, cross-worker fence, CS2 deferral, expected local runtime health, offline status, and restart/rollback recovery.'
}finally{
    $resolved=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($resolved -and ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
       $resolved.Name -ceq $fixtureName -and $resolved.Parent.FullName.TrimEnd('\','/') -ieq $temporaryRoot){
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
}
