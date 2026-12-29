#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Exact retained .11 health gate is unchanged in current HomeRemote.ps1.
# The fixture enters the real controller startup and monitor constructor,
# invokes the actual health gate from a separate script with inert backend
# responses, and never accesses installed state or a real scheduler/task.
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeIdleMonitorStartup-'+[guid]::NewGuid().ToString('N'))
$managed=Join-Path $root 'Managed'
$null=[IO.Directory]::CreateDirectory($managed)
$lockPath=Join-Path $managed 'github-home-handoff.lock'
$lock=[IO.FileStream]::new($lockPath,'CreateNew','ReadWrite','None')
$agent=Join-Path $managed 'fixture-retained-agent.ps1'
try{
    $path=Join-Path (Split-Path $PSScriptRoot) 'HomeRemote.ps1'
    $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$null)
    $health=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Confirm-HomeGitHubTrayUpdate'},$true)
    if(-not $health){throw 'Retained health function unavailable.'}
    $body=@'
param($Mode,$PackageHash,$VerifiedGitHubBoot)
$ErrorActionPreference='Stop'
function Write-HomeGitHubTrayTrialDiagnostic($M,$S,$C,$F){}
function Test-HomeGitHubAgentDispatch($Managed,[switch]$VerifyRelease){[bool]$VerifyRelease}
function Test-HomeAgentCS2Session {$false}
function Read-HomeConfig {@{Origin='fixture-only';Token='fixture-only'}}
function Call-Home($Origin,$Token,$Route,$Payload){
    if($Origin -cne 'fixture-only' -or $Token -cne 'fixture-only' -or $Route -cne '/device/v2/poll' -or
       $Payload.ready -ne $false -or @($Payload.allowed).Count -ne 0){throw 'Unexpected fixture poll.'}
    @{job=$null}
}
if($Mode -cne 'Agent' -or $PackageHash -notmatch '^[a-f0-9]{64}$' -or
   $VerifiedGitHubBoot.IdleUpdatePoll -isnot [scriptblock] -or $VerifiedGitHubBoot.IdleUpdateStatus -isnot [scriptblock]){
    throw 'Actual boot did not construct its idle monitor and optional read-only projection.'
}
if(& $VerifiedGitHubBoot.IdleUpdateStatus){throw 'Ordinary cold boot projected an update phase.'}
if(& $VerifiedGitHubBoot.IdleUpdatePoll){throw 'Cold monitor performed an unrequested check.'}
if(-not (Confirm-HomeGitHubTrayUpdate @{GitHubStartupOnly=$true;GitHubBoot=$VerifiedGitHubBoot;Version=$VerifiedGitHubBoot.Slot.Version} $null)){
    return 'VerifiedTrayTrialFailed'
}
return 'VerifiedTrayClosed'
'@
    $body=$body.Replace('param($Mode,$PackageHash,$VerifiedGitHubBoot)',('param($Mode,$PackageHash,$VerifiedGitHubBoot)'+[Environment]::NewLine+$health.Extent.Text))
    [IO.File]::WriteAllText($agent,$body,[Text.UTF8Encoding]::new($false))
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -Force -PassThru -DisableNameChecking
    & $mod {
        param($root,$agent,$lock)
        # Only bypass the physical installed slot/proof gate in this fixture.
        # Real monitor factory and tray startup are not replaced.
        Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking
        function script:Read-CafeVerifiedGitHubHomeTray($Slot,$Expected){
            if($Slot.AgentPath -ine $agent){throw 'Unexpected fixture agent.'}
            [pscustomobject]@{Status='VerifiedPersistentTray';AgentSha256=(Get-FileHash -LiteralPath $Slot.AgentPath).Hash.ToLowerInvariant();SupportsIdleUpdate=$true;SupportsUpdateTrial=$true}
        }
        $slot=@{Version='2026.12.24.11';SourceSha='aabe26765d75585c06dc1bbd31af82d2b654ce0a';AgentPath=$agent;
            Status='RetainedProofVerifiedHeld';Family='Home'}
        $observed=@{Count=0}
        $nonce='f'*64
        $confirm={
            param($v,$s,$n,$t,$pidValue)
            if($v -cne $slot.Version -or $s -cne $slot.SourceSha -or $n -cne $nonce -or $t -le 0 -or $pidValue -ne $PID){return $false}
            $observed.Count++
            return $true
        }.GetNewClosure()
        $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=$slot;HandoffLock=$lock;
            Record=@{owner='S-1-5-21-1-2-3-1001';controller=('a'*64)};
            ControllerReview=$true;StillOwnsRoute={$true};UpdateState=@{Active='2026.12.24.11';High='2026.12.24.12';Pending=''};
            UpdateTrial=@{Nonce=$nonce;Confirm=$confirm;MaintenanceDiagnostic=$null};IdleUpdatePoll=$null}
        $now=[DateTime]::UtcNow.Ticks
        foreach($case in @(@(0L,0L),@(($now-1),0L),@($now,0L),@(($now+1),1L),
            @(($now+[TimeSpan]::FromMilliseconds(2).Ticks),2L),@([long]::MaxValue,3600000L))){
            $delay=Get-CafeHomeRemainingQuotaMilliseconds $case[0] $now
            if($delay -isnot [long] -or $delay -ne $case[1]){throw 'Wrong bounded quota remaining type or duration.'}
        }
        foreach($until in @(0L,[DateTime]::UtcNow.AddHours(-1).Ticks,[DateTime]::UtcNow.AddMinutes(10).Ticks)){
            $script:HomeGitHubQuotaBackoffUtcTicks=$until
            $before=$observed.Count
            $result=Invoke-CafeGitHubHomeTrayFromVerifiedBoot $boot
            if($result -cne 'VerifiedTrayClosed' -or $observed.Count -ne ($before+1) -or $boot.IdleUpdatePoll -or $boot.IdleUpdateStatus){
                throw 'Retained controller-trial startup did not reach exact health callback and release monitor.'
            }
        }
        # Induce a precise pre-tray failure only after positive cases. The
        # controller logs the phase/line, not exception message or path.
        function script:New-CafeGitHubHomeIdleMonitor($Boot){throw 'PRIVATE_MONITOR_FIXTURE_SECRET'}
        $messages=[Collections.Generic.List[string]]::new()
        $thrown=$false
        try{Invoke-CafeGitHubHomeTrayFromVerifiedBoot $boot 6>&1|ForEach-Object {$messages.Add([string]$_)}}catch{$thrown=$true}
        $report=$messages -join ' '
        if(-not $thrown -or $report -notmatch 'HomeSignIn TrayIdleMonitor TrayFailed' -or
           $report -notmatch 'function=New-CafeGitHubHomeIdleMonitor' -or $report -match 'PRIVATE_MONITOR_FIXTURE_SECRET|CafeIdleMonitorStartup-'){
            throw 'Missing or unsafe pre-tray startup diagnostic.'
        }
    } $managed $agent $lock
    'PASS: actual retained Home controller-trial startup and monitor factory reach the exact health callback in cold, expired and future quota states.'
}finally{
    $lock.Dispose();[IO.File]::Delete($agent);[IO.File]::Delete($lockPath)
    [IO.Directory]::Delete($managed,$false);[IO.Directory]::Delete($root,$false)
}
