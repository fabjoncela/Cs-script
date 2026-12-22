
# Disposable Windows PowerShell 5.1 fixtures. All process inspection/start/wait calls are faked.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -Force -DisableNameChecking
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$name='Cafe-Managed-WindowsLifecycle-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $name
$script:fixtureStore=Join-Path $fixture 'store'
$null=[IO.Directory]::CreateDirectory($script:fixtureStore)
$private=Join-Path $fixture 'disposable-signing-key.xml'
$public=Join-Path $script:fixtureStore 'publisher-key.xml'
$rsa=[Security.Cryptography.RSACng]::new(2048)
try{
    [IO.File]::WriteAllText($private,$rsa.ToXmlString($true))
    [IO.File]::WriteAllText($public,$rsa.ToXmlString($false))
}finally{$rsa.Dispose()}
$utf8=[Text.UTF8Encoding]::new($false)
$repo=Join-Path $PSScriptRoot '../..'
$producer=Join-Path $PSScriptRoot 'Release-Package.ps1'
$bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$runtime=Join-Path $script:fixtureStore 'runtime'
$launchFile=Join-Path $runtime 'agent-launch.json'
$script:stubPid=1500
$script:stubProcesses=@{}
$script:stubPlans=@()
$script:stopClaims=@()
$script:waitResult=$true
$script:fixtureIdle=$true
$script:fixtureFindUnavailable=$false
$script:findUntilQuit=-1
$script:ackStop=$true
$script:failOneStart=$false

function New-FixtureRelease([string]$Version,[bool]$Compatible) {
    $src=Join-Path $fixture ('source-'+$Version)
    $out=Join-Path $fixture ('package-'+$Version)
    $null=[IO.Directory]::CreateDirectory((Join-Path $src 'home-remote'))
    $agentFile=Join-Path $src 'home-remote/HomeRemote.ps1'
    $source=if($Compatible){"# CAFE_MANAGED_AGENT_V1"+[char]10+"# CAFE_MANAGED_STOP_ACK_V1"+[char]10+"throw 'fixture-only: never execute'"}else{"throw 'fixture-only: never execute'"}
    [IO.File]::WriteAllText($agentFile,$source,$utf8)
    $digest=(Get-FileHash -LiteralPath $agentFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $text=[regex]::Replace($bat,'(?m)^# CAFE_RELEASE=[0-9.]+\r$','# CAFE_RELEASE='+$Version+[char]13)
    $pattern="(?m)(^function Get-CafeHomeRemotePackageHash \{\r\n    return ')[a-f0-9]{64}('\r\n\}\r$)"
    $matcher=[Text.RegularExpressions.MatchEvaluator]{param($hit) $hit.Groups[1].Value+$digest+$hit.Groups[2].Value}
    [IO.File]::WriteAllText((Join-Path $src 'cafe.bat'),([regex]::Replace($text,$pattern,$matcher)),$utf8)
    $null=& $producer -SourceDirectory $src -OutputDirectory $out -SigningKeyPath $private -PublicKeyPath $public
    $package=@{Root=$script:fixtureStore;ManifestPath=(Join-Path $out 'cafe-home-runtime.manifest.json');
       SignaturePath=(Join-Path $out 'cafe-home-runtime.manifest.sig');PackagePath=(Join-Path $out 'cafe-home-runtime.zip')}
    $stage=Stage-CafeManagedRelease @package
    if($stage.Status -cne 'Staged'){throw ('Fixture staging failed: '+$stage.Status)}
}
function Read-FixtureLaunch {return (Get-Content -LiteralPath $launchFile -Raw|ConvertFrom-Json)}
function Set-FixtureHealth($Record,[hashtable]$Overrides=@{}) {
    $now=[datetime]::UtcNow.Ticks
    $health=@{schema=1;nonce=$Record.nonce;buildVersion=$Record.buildVersion;agentSha256=$Record.agentSha256;
      pid=$Record.pid;processStartedUtcTicks=$Record.processStartedUtcTicks;updatedUtcTicks=$now;
      lastSuccessfulPollUtcTicks=$now;connected=$true;ready=$false;inFlight=$false}
    foreach($key in $Overrides.Keys){$health[$key]=$Overrides[$key]}
    $path=Join-Path $runtime ('agent-health.'+$Record.nonce+'.json')
    [IO.File]::WriteAllText($path,(ConvertTo-Json -InputObject $health -Compress),$utf8)
}
function Assert-True($Value,[string]$Message){if(-not $Value){throw $Message}}
$fixtureHost=@{
    Enabled={param($Root) $true}
    Idle={param($Root) return $script:fixtureIdle}
    InitialGate={param($sid) return $script:fixtureInitialGate}
    Find={
        param([int]$ProcessId)
        if($script:fixtureFindUnavailable){throw 'Injected access denied, not process absence.'}
        if($script:findUntilQuit -eq 0){$script:stubProcesses.Remove($ProcessId)}
        if($script:findUntilQuit -gt 0){$script:findUntilQuit--}
        return $script:stubProcesses[$ProcessId]
    }
    Start={
        param($Plan)
        if($script:failOneStart){$script:failOneStart=$false;return}
        $script:stubPid++
        $script:stubPlans+=@($Plan)
        $script:stubProcesses[$script:stubPid]=[pscustomobject]@{
            ProcessId=$script:stubPid;ProcessStartedUtcTicks=[datetime]::UtcNow.Ticks;SessionId=91;
            OwnerSid='S-1-5-21-111-222-333-1001';Exe=$Plan.Exe;CommandLine=('"'+$Plan.Exe+'" '+$Plan.Arguments)
        }
        return $script:stubProcesses[$script:stubPid]
    }
    Wait={
        param($Tracked,$Milliseconds)
        $current=Get-Content -LiteralPath (Join-Path $script:fixtureStore 'runtime/agent-launch.json') -Raw | ConvertFrom-Json
        $path=Join-Path $script:fixtureStore ('runtime/agent-stop.'+$current.nonce+'.json')
        if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw 'Missing stop message.'}
        $claim=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        if($claim.pid -ne $Tracked.ProcessId -or $claim.processStartedUtcTicks -ne $Tracked.ProcessStartedUtcTicks -or
           $claim.nonce -cne $current.nonce -or $claim.agentSha256 -cne $current.agentSha256 -or $Milliseconds -ne 12000 -or $claim.requestId -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unbound graceful stop.'}
        $script:stopClaims+=@($claim)
        if($script:waitResult){
            if($script:ackStop){
                $ack=@{}
                foreach($item in $claim.PSObject.Properties){$ack[$item.Name]=$item.Value}
                $ack.acknowledgedUtcTicks=[datetime]::UtcNow.Ticks
                [IO.File]::WriteAllText(($path+'.ack'),(ConvertTo-Json -InputObject $ack -Compress))
            }
            $script:stubProcesses.Remove([int]$Tracked.ProcessId)
        }
        return $script:waitResult
    }
}
try{
    $strict=New-CafeManagedWindowsLifecycle -Root $script:fixtureStore -FixtureHost $fixtureHost
    $life=New-CafeManagedWindowsLifecycle -Root $script:fixtureStore -FixtureHost $fixtureHost -AllowColdStart
    Assert-True (& $life.IsEnabled $script:fixtureStore) 'Explicit fixture adapter should be enabled.'
    Assert-True (-not (& $strict.IsIdle $script:fixtureStore)) 'Default adapter must not take over an untracked process.'
    $one='2026.12.18.151';$two='2026.12.18.152';$three='2026.12.18.153'
    New-FixtureRelease $one $true
    $selected=Switch-CafeManagedRelease -Root $script:fixtureStore -Version $one -IdleCheck {$true}
    Assert-True ($selected.Status -ceq 'Activated') 'Fixture could not select baseline.'
    $ticket=& $life.RestartExpected $selected ([datetime]::UtcNow.Ticks)
    Assert-True $ticket 'Verified candidate was not given a start ticket.'
    $first=Read-FixtureLaunch
    Assert-True ($first.nonce -cmatch '\A[a-f0-9]{64}\z' -and $first.pid -eq $ticket.ProcessId) 'Start did not persist nonce and process identity.'
    Assert-True ($stubPlans.Count -eq 1 -and $stubPlans[0].Arguments -cmatch '\A-NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand ') 'Unsafe or unexpected process invocation.'
    $encoded=($stubPlans[0].Arguments -split ' ')[-1]
    $bootstrap=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
    Assert-True ($bootstrap.Contains('CAFE_MANAGED_AGENT_V1') -and $bootstrap.Contains('ManagedNonce') -and $bootstrap.Contains('agent-launch.json')) 'Verified loader missing launch authorization.'
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($bootstrap,[ref]$tokens,[ref]$errors)
    Assert-True ($errors.Count -eq 0) 'Loader did not parse in Windows PowerShell 5.1.'
    Assert-True (-not (& $life.ReadHealth $selected)) 'Missing status must not imply healthy.'
    foreach($bad in @(
        @{nonce=('a'*64)},@{pid=54321},@{agentSha256=('f'*64)},
        @{buildVersion=$two},@{updatedUtcTicks=([datetime]::UtcNow.AddMinutes(-2).Ticks)},
        @{ready=$true},@{inFlight=$true},@{connected=$false},@{connected='true'},@{notice='unknown field'}
    )){
        Set-FixtureHealth $first $bad
        Assert-True (-not (& $life.ReadHealth $selected)) 'Managed health accepted a wrong, stale, or dispatching snapshot.'
    }
    Set-FixtureHealth $first
    $healthy=& $life.ReadHealth $selected
    Assert-True ($healthy.BuildVersion -ceq $one -and $healthy.ProcessId -eq $ticket.ProcessId) 'Fresh maintenance-only authenticated health was rejected.'
    $confirmed=Confirm-CafeManagedRelease -Root $script:fixtureStore -Version $one
    Assert-True ($confirmed.Status -ceq 'Confirmed') 'Baseline health was not confirmed.'
    Set-FixtureHealth $first @{ready=$true}
    Assert-True (& $life.ReadHealth $confirmed) 'Confirmed agent may advertise ready.'

    New-FixtureRelease $two $false
    $badSelection=Switch-CafeManagedRelease -Root $script:fixtureStore -Version $two -IdleCheck {$true}
    Assert-True (-not (& $life.RestartExpected $badSelection ([datetime]::UtcNow.Ticks))) 'Agent without marker was started.'
    Assert-True ($stopClaims.Count -eq 0 -and $stubPlans.Count -eq 1) 'Incompatible candidate disrupted the previous process.'
    $back=Rollback-CafeManagedRelease -Root $script:fixtureStore -ExpectedCurrentVersion $two -IdleCheck {$true}
    Assert-True ($back.Status -ceq 'RolledBack') 'Fixture could not restore baseline acknowledgement.'
    New-FixtureRelease $three $true
    $newSelection=Switch-CafeManagedRelease -Root $script:fixtureStore -Version $three -IdleCheck {$true}
    Assert-True ($newSelection.Status -ceq 'Activated') 'Fixture could not select the next candidate.'
    Set-FixtureHealth $first @{inFlight=$true}
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Adapter interrupted an in-flight claim.'
    Set-FixtureHealth $first
    $script:fixtureIdle=$false
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'CS2/app-idle refusal was ignored.'
    $script:fixtureIdle=$true
    $script:fixtureFindUnavailable=$true
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Lookup failure was treated as process disappearance.'
    $script:fixtureFindUnavailable=$false
    $previous=$script:stubProcesses[[int]$first.pid]
    $correctLine=$previous.CommandLine
    $previous.CommandLine=$correctLine+' extra'
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Unrecognized command was given a stop request.'
    $previous.CommandLine=$correctLine
    $previous.ProcessStartedUtcTicks+=[TimeSpan]::FromMilliseconds(40).Ticks
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Recycled PID was given a stop request.'
    $previous.ProcessStartedUtcTicks=$first.processStartedUtcTicks
    $correctOwner=$previous.OwnerSid
    $previous.OwnerSid='S-1-5-18'
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Wrong owner was given a stop request.'
    $previous.OwnerSid=$correctOwner
    Assert-True ($stopClaims.Count -eq 0 -and $stubPlans.Count -eq 1) 'Identity checks did not fail closed.'
    $script:stubProcesses.Remove([int]$first.pid)
    Assert-True (-not (& $strict.IsIdle $script:fixtureStore)) 'A fresh scheduler treated normal Quit as idle.'
    Assert-True (-not (& $strict.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Scheduler relaunched a stale descriptor.'
    $script:stubProcesses[[int]$first.pid]=$previous
    $script:findUntilQuit=1
    Assert-True (-not (& $strict.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Process disappearing before stop was restarted.'
    Assert-True ($stopClaims.Count -eq 0 -and $stubPlans.Count -eq 1) 'Disappearing process obtained a stop or restart.'
    $script:findUntilQuit=-1
    $script:stubProcesses[[int]$first.pid]=$previous
    $script:ackStop=$false
    Assert-True (-not (& $strict.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Exit without an acknowledgment was restarted.'
    Assert-True ($stopClaims.Count -eq 1 -and $stubPlans.Count -eq 1) 'Unacknowledged exit did not fail closed.'
    $script:stopClaims=@()
    $script:ackStop=$true
    $script:stubProcesses[[int]$first.pid]=$previous
    $script:waitResult=$false
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'A hung prior process allowed a duplicate start.'
    Assert-True ($stopClaims.Count -eq 1 -and $stubPlans.Count -eq 1 -and $script:stubProcesses.ContainsKey([int]$first.pid)) 'Timeout forced a process stop or launched a duplicate.'
    $script:waitResult=$true
    Set-FixtureHealth $first
    $script:failOneStart=$true
    Assert-True (-not (& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks))) 'Injected start failure produced a ticket.'
    Assert-True (& $life.IsIdle $script:fixtureStore) 'In-flight adapter lost its own acknowledged exit needed for rollback.'
    Assert-True (-not (& $strict.IsIdle $script:fixtureStore)) 'Fresh adapter borrowed the previous acknowledgment.'
    $replacement=& $life.RestartExpected $newSelection ([datetime]::UtcNow.Ticks)
    Assert-True $replacement 'Recognized idle prior process could not be replaced.'
    $last=Read-FixtureLaunch
    Assert-True ($last.nonce -cne $first.nonce -and $last.pid -eq $replacement.ProcessId -and $stubPlans.Count -eq 2) 'Replacement re-used a launch nonce or stale ticket.'
    Set-FixtureHealth $last
    Assert-True (& $life.ReadHealth $newSelection) 'Replacement maintenance health was not ready for supervisor verification.'
    Assert-True (-not (& $life.ReadHealth $confirmed)) 'Old verified pair could borrow replacement health.'

    $winner=Confirm-CafeManagedRelease -Root $script:fixtureStore -Version $three
    Assert-True ($winner.Status -ceq 'Confirmed') 'Fixture sign-in baseline did not confirm.'
    $sip=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -Force -PassThru
    $owner='S-1-5-21-111-222-333-1001'
    $pin=(Get-FileHash -LiteralPath $public -Algorithm SHA256).Hash.ToLowerInvariant()
    $boot=[DateTime]::UtcNow.AddHours(-1).Ticks
    function SignIn-Fixture([string]$Logon,[string]$ExpectedPin=$pin,[long]$Boot=$boot) {
        & $sip {
            param($store,$hostFixture,$account,$session,$publisher,$boot)
            $local=New-CafeWindowsLifecycleContext -Root $store -FixtureHost $hostFixture
            Invoke-CafeSignInOnce $local $account $session $boot $publisher
        } $script:fixtureStore $fixtureHost $owner $Logon $ExpectedPin $Boot
    }
    function SignIn-CheckInFixture([string]$Logon,[long]$Boot=$boot) {
        & $sip {
            param($store,$hostFixture,$account,$session,$publisher,$boot)
            $local=New-CafeWindowsLifecycleContext -Root $store -FixtureHost $hostFixture
            Read-CafeSignInCheckInAtRoot $local $account $session $boot $publisher
        } $script:fixtureStore $fixtureHost $owner $Logon $pin $Boot
    }
    $logon='S-1-5-5-91-2001'
    Assert-True ((SignIn-Fixture $logon ('0'*64)) -ceq 'NotEligible') 'Wrong publisher could establish startup.'
    Assert-True ((SignIn-Fixture $logon) -ceq 'BaselineRecorded') 'Initial live logon started or failed to record baseline.'
    Assert-True ((SignIn-Fixture 'S-1-5-5-91-2999') -ceq 'AlreadyRunning') 'A live process was displaced by sign-in.'
    $script:stubProcesses.Remove([int]$last.pid)
    Assert-True ((SignIn-Fixture $logon) -ceq 'AlreadyHandled') 'Ordinary Quit reopened at baseline logon.'
    $nextLogon='S-1-5-5-91-2002'
    $activity=& $sip {param($r) Enter-CafeManagedActivityFence -Root $r} $script:fixtureStore
    try{Assert-True ((SignIn-Fixture $nextLogon) -ceq 'Busy') 'Existing activity did not defer sign-in.'}
    finally{$activity.Dispose()}
    $script:fixtureIdle=$false
    Assert-True ((SignIn-Fixture $nextLogon) -ceq 'DeferredBusy') 'An active CS2 or legacy route did not block sign-in.'
    $script:fixtureIdle=$true
    Assert-True ((SignIn-Fixture $nextLogon) -ceq 'LaunchRequested') 'New verified logon did not start the exact signed selection.'
    $started=Read-FixtureLaunch
    Assert-True ($started.buildVersion -ceq $three -and $started.nonce -cne $last.nonce -and $stubPlans.Count -eq 3) 'New launch descriptor was not bound.'
    Assert-True ((SignIn-CheckInFixture $nextLogon) -ceq 'AwaitingCheckIn') 'Starting the process must not be treated as a fresh poll.'
    Assert-True ((SignIn-CheckInFixture $logon) -ceq 'Unverified') 'Enrollment logon is not a fresh sign-in.'
    Assert-True ((SignIn-CheckInFixture 'S-1-5-5-91-2999') -ceq 'Unverified') 'Already-running receipt borrowed a different sign-in.'
    Set-FixtureHealth $started @{connected=$false}
    Assert-True ((SignIn-CheckInFixture $nextLogon) -ceq 'AwaitingCheckIn') 'A disconnected agent was reported checked in.'
    Set-FixtureHealth $started
    Assert-True ((SignIn-CheckInFixture $nextLogon ($boot+10)) -ceq 'Unverified') 'Another boot borrowed this proof.'
    $proc=$script:stubProcesses[[int]$started.pid]
    $proc.SessionId=92
    Assert-True ((SignIn-CheckInFixture $nextLogon) -ne 'ExactAgentCheckedIn') 'Process in another session counted as a fresh sign-in.'
    $proc.SessionId=91
    $proc.ProcessStartedUtcTicks++
    Assert-True ((SignIn-CheckInFixture $nextLogon) -ne 'ExactAgentCheckedIn') 'Recycled PID counted as a fresh sign-in.'
    $proc.ProcessStartedUtcTicks--
    Assert-True ((SignIn-CheckInFixture $nextLogon) -ceq 'ExactAgentCheckedIn') 'Exact fresh poll after sign-in was not observed.'
    Assert-True ($stubPlans.Count -eq 3) 'Read-only sign-in observation launched another agent.'
    $script:stubProcesses.Remove([int]$started.pid)
    Assert-True ((SignIn-CheckInFixture $nextLogon) -ne 'ExactAgentCheckedIn') 'A ceased process remained confirmed.'
    Assert-True ((SignIn-Fixture $nextLogon) -ceq 'AlreadyHandled') 'Replayed sign-in revived ordinary Quit.'
    $thirdLogon='S-1-5-5-91-2003'
    $script:failOneStart=$true
    Assert-True ((SignIn-Fixture $thirdLogon) -ceq 'LaunchUnconfirmed') 'Ambiguous sign-in failure was treated as success.'
    Assert-True ((SignIn-Fixture $thirdLogon) -ceq 'AlreadyHandled') 'Ambiguous start was retried.'
    Assert-True ((SignIn-Fixture $nextLogon $pin ($boot+10000)) -ceq 'LaunchRequested') 'A repeated Windows logon SID on a new boot was treated as replay.'
    Assert-True ($stubPlans.Count -eq 4 -and $stopClaims.Count -eq 2) 'Sign-in issued a stop request or restarted twice.'
    # The same older signed pair remains recognized by legacy fixtures, but
    # after a bound Home commit it must not replace a worker with the new gate.
    $bound=Join-Path $script:fixtureStore 'migration.json'
    [IO.File]::WriteAllText($bound,('{"schema":2,"publisherKeySha256":"'+$pin+'","homeRouteIntentSha256":"'+('f'*64)+'"}'),$utf8)
    Assert-True (-not (& $life.RestartExpected $winner ([DateTime]::UtcNow.Ticks))) 'Bound Home allowed a signed candidate without the worker gate.'
    Assert-True ($stubPlans.Count -eq 4 -and $stopClaims.Count -eq 2) 'Gate compatibility was checked after stopping or launching.'

    # Model an independently approved first installation in a second disposable
    # store. The mock process provider never starts a real agent.
    $fresh=Join-Path $fixture 'first-install-store'
    [void][IO.Directory]::CreateDirectory($fresh)
    [IO.File]::Copy($public,(Join-Path $fresh 'publisher-key.xml'))
    $script:fixtureStore=$fresh
    $runtime=Join-Path $fresh 'runtime'
    $launchFile=Join-Path $runtime 'agent-launch.json'
    $baseline='2026.12.18.154'
    New-FixtureRelease $baseline $true
    $pair=Switch-CafeManagedRelease -Root $fresh -Version $baseline -IdleCheck {$true}
    Assert-True ($pair.Status -ceq 'Activated') 'Initial baseline could not be selected.'
    $digest=(Get-FileHash -LiteralPath $pair.AgentPath).Hash.ToLowerInvariant()
    $candidate=[pscustomobject]@{Version=$baseline;LauncherPath=$pair.LauncherPath;AgentPath=$pair.AgentPath;AgentSha256=$digest;Nonce=('a'*64)}
    $activity=& $sip {param($r) Enter-CafeManagedActivityFence -Root $r} $fresh
    try{
        $initial=& $sip {
            param($r,$h,$guard,$pin)
            $c=New-CafeWindowsLifecycleContext -Root $r -FixtureHost $h
            New-CafeInitialCandidateCallbacks $c $guard $pin
        } $fresh $fixtureHost $activity $pin
        $candidate.Nonce='malformed'
        Assert-True (-not (& $initial.StartCandidate $candidate)) 'A short migration nonce was accepted.'
        $candidate.Nonce=('a'*32)
        $script:fixtureInitialGate=$false
        Assert-True (-not (& $initial.StartCandidate $candidate)) 'Held native owner gate must defer before creating a candidate.'
        $script:fixtureInitialGate=$true
        $identity=& $initial.StartCandidate $candidate
        Assert-True ($identity -match '^\d+-\d+$') 'Fenced initial baseline did not start.'
        Assert-True (-not (& $initial.StartCandidate $candidate)) 'Initial candidate was started twice.'
        $launch=Read-FixtureLaunch
        Assert-True ($launch.nonce -cmatch '\A[a-f0-9]{64}\z' -and $launch.nonce -cne $candidate.Nonce) 'Initial start did not bind a separate native nonce.'
        Assert-True (-not (& $initial.ReadCandidateHealth $candidate $identity)) 'Missing health was accepted.'
        Set-FixtureHealth $launch @{ready=$true}
        Assert-True (-not (& $initial.ReadCandidateHealth $candidate $identity)) 'Unconfirmed initial candidate may not be ready for jobs.'
        Set-FixtureHealth $launch
        Assert-True (-not (& $initial.ReadCandidateHealth $candidate 'wrong-identity')) 'Other processes may not supply health.'
        $health=& $initial.ReadCandidateHealth $candidate $identity
        Assert-True ($health.CheckedIn -and $health.ProcessIdentity -ceq $identity -and $health.Nonce -ceq $candidate.Nonce) 'Real migration health format not supplied.'
        $retained=[pscustomobject]@{
            ownerSid=$owner;version=$baseline;agentSha256=$digest;processIdentity=$identity
            observedUtcTicks=[DateTime]::UtcNow.Ticks
        }
        $verifyReceipt={
            param($receipt)
            & $sip {param($r,$h,$proof)
                $c=New-CafeWindowsLifecycleContext -Root $r -FixtureHost $h
                Test-CafeRetainedFirstCheckIn $c $proof ([DateTime]::UtcNow.Ticks)
            } $fresh $fixtureHost $receipt
        }
        Assert-True (-not (& $verifyReceipt $retained)) 'An unconfirmed pointer must not qualify for enrollment.'
        Assert-True ((Confirm-CafeManagedRelease -Root $fresh -Version $baseline).Status -ceq 'Confirmed') 'Fixture could not confirm exact staged version.'
        Set-FixtureHealth $launch
        Assert-True (& $verifyReceipt $retained) 'Retained receipt and a fresh exact paused check-in did not match.'
        Set-FixtureHealth $launch @{ready=$true}
        Assert-True (-not (& $verifyReceipt $retained)) 'Enrollment must reject a worker that is already ready for commands.'
        Set-FixtureHealth $launch
        $retained.processIdentity='321-56'
        Assert-True (-not (& $verifyReceipt $retained)) 'A receipt for a different process must not match.'
        $originSaved=& $sip {
            param($r,$h,$lease,$pin)
            $c=New-CafeWindowsLifecycleContext -Root $r -FixtureHost $h
            Write-CafeCleanSignInOrigin $c $lease $pin 'S-1-5-5-10-20' ([DateTime]::UtcNow.AddMinutes(-1).Ticks)
        } $fresh $fixtureHost $activity $pin
        Assert-True $originSaved 'Clean enrollment did not record the current logon before scheduled sign-in.'
        $originChanged=& $sip {
            param($r,$h,$lease,$pin)
            $c=New-CafeWindowsLifecycleContext -Root $r -FixtureHost $h
            Write-CafeCleanSignInOrigin $c $lease $pin 'S-1-5-5-11-21' ([DateTime]::UtcNow.AddMinutes(-3).Ticks)
        } $fresh $fixtureHost $activity $pin
        Assert-True (-not $originChanged) 'An enrollment retry must not replace the original logon seed.'
        Assert-True (& $initial.StopCandidate) 'Rollback could not stop the exact acknowledged test candidate.'
        Assert-True (-not $script:stubProcesses.ContainsKey([int]$launch.pid)) 'Rollback left the candidate process alive.'
        Assert-True (-not(Test-Path (Join-Path $fresh 'migration.json'))) 'Candidate adapter should not make the route live.'
    }finally{$activity.Dispose()}

    'PASS: managed maintenance bootstrap, nonce-bound health and PID identity, no legacy takeover, bounded graceful stop, safe fallback.'
}finally{
    $path=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($path -and $path.Name -ceq $name -and $path.Parent.FullName.TrimEnd('\','/') -ieq $temp -and
       ($path.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $path.FullName -Recurse -Force}
}
