#Requires -Version 5.1
param([string]$Source = (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1'),
      [string]$AgentSource = (Join-Path $PSScriptRoot '..\HomeRemote.ps1'),
      [switch]$RetainedController266Review)

Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1) {
    throw 'Run this fixture in Windows PowerShell 5.1.'
}
if($RetainedController266Review){
    # Exact published-source counterpart to held .26.6 controller resource,
    # and exact combined #424/#427/#433 runtime consumer byte pin. No caller-selected source.
    if((Get-FileHash -LiteralPath $Source).Hash.ToLowerInvariant() -cne '1885ceaf5447e7d4884f3a68f1b3b2a96d5e6849aa5cc8db52d3d5762690af14' -or
       (Get-FileHash -LiteralPath $AgentSource).Hash.ToLowerInvariant() -cne 'ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98'){throw 'Retained .26.6 or candidate agent source digest changed.'}
}
# Execute the exact remote discovery worker string from the actual controller
# source under a separate native runspace. Only inert fixture modules supply
# results: no GitHub/network, installed state, selection or application.
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Controller source does not parse.'}
$monitor=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'New-CafeGitHubHomeIdleMonitor'},$true)
if(-not $monitor){throw 'Monitor source missing.'}
$workers=@($monitor.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -cmatch '\Aparam\(\$module,\$policy,\$starter,\$signInPath,\$remoteCheck\)'},$true))
if($workers.Count -ne 1){throw 'Exact monitor worker string missing or ambiguous.'}
$entry=$workers[0].Value
# Preserve actual discovery output across the native runspace boundary, then
# execute the exact tray serialization path in a second runspace. Same-runspace
# null comparisons cannot catch AutomationNull serializing as an object.
$agentErrors=$null;$agentTokens=$null
$agentAst=[Management.Automation.Language.Parser]::ParseFile($AgentSource,[ref]$agentTokens,[ref]$agentErrors)
if($agentErrors.Count){throw 'Agent source does not parse.'}
$wireDeclarations=@(foreach($name in 'Call-Home','Get-HomeCenterPoll','Invoke-HomeAgentPoll'){
    $defs=@($agentAst.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($defs.Count -ne 1){throw "Wire source missing or ambiguous: $name"};$defs[0].Extent.Text
})
function Assert-RemoteCheckWire($Outcome,[string]$ExpectedHome,[string]$ExpectedStarter,[switch]$AssertProducerNull,[switch]$AssertOldProducerObject){
    $cfg=@{Origin='https://fixture.invalid';Token=('a'*43);Allowed=@('open-steam')}
    $managed=@{GitHubStartupOnly=$true;Version='2026.12.26.7';GitHubBoot=[pscustomobject]@{ControllerVersion='2026.12.26.6';RemoteCenter=@{}}}
    $state=[hashtable]::Synchronized(@{CenterUpdates=@{Origin=$cfg.Origin;Token=$cfg.Token;Clock=[Diagnostics.Stopwatch]::StartNew();Updates=$Outcome.Updates;StarterVersion=$Outcome.StarterVersion};
        CenterReceipt=@{Origin=$cfg.Origin;Token=$cfg.Token;Action='check-updates';Id=('a'*32);Result='center_checked'};CenterChecking=$null;Quitting=$false;ManagedInFlight=$false;AdvancedBusy=$false;Paused=$false;CenterCheckReady=$true})
    $rs=[runspacefactory]::CreateRunspace();$rs.Open();$ps=[PowerShell]::Create();$ps.Runspace=$rs
    try{
        $rs.SessionStateProxy.SetVariable('State',$state);$rs.SessionStateProxy.SetVariable('Config',$cfg);$rs.SessionStateProxy.SetVariable('Managed',$managed);$rs.SessionStateProxy.SetVariable('Decl',$wireDeclarations);$rs.SessionStateProxy.SetVariable('ExpectedBuild',(Get-FileHash -LiteralPath $AgentSource).Hash.ToLowerInvariant().Substring(0,12))
        $null=$ps.AddScript(@'
foreach($d in $Decl){. ([scriptblock]::Create($d))}
function Test-Origin {return $true}
function Test-HomeGitHubAgentDispatch {return $true}
function Test-HomeUnlockedDesktop {return $true}
function Get-HomeShutdownCS2State {return 'closed'}
function Read-HomeCenterPermissions {return @('pause-agent','restart-agent','check-updates')}
function Get-HomeAdvertisedActions {return @('open-steam')}
function Invoke-RestMethod {
    param($Method,$Uri,$Headers,$ContentType,$Body,[switch]$UseBasicParsing,$MaximumRedirection,$TimeoutSec)
    if($Uri -cne 'https://fixture.invalid/device/v2/poll' -or $Method -cne 'Post' -or
       $Headers.Authorization -cne ('Bearer '+$Config.Token) -or $Headers['X-Cafe-Control-Center'] -cne '1' -or
       $Headers['X-Cafe-Agent-Build'] -cne $ExpectedBuild -or $Headers['X-Cafe-Agent-Release'] -cne '2026.12.26.7'){throw 'Unexpected fixture transport, pairing or version identity.'}
    $script:Wire=$Body;return @{control_center_v1=$true;session_controls_v1=$true;shutdown_v1=$true;job=$null}
}
$agentPollIdentity=@{Build=$ExpectedBuild;Release=$Managed.Version;Center=$true};$actionsSession=@();$actionsBasic=@('open-steam');$retry=[long]0;$sn=$true;$sd=$true
$center=Get-HomeCenterPoll $Managed $State $Config $true $true
$poll=Invoke-HomeAgentPoll $Config $true ([ref]$retry) $false $false ([ref]$sn) ([ref]$sd) $center
if($poll.Version -ne 2 -or -not $poll.CenterSent -or $poll.CenterRejection -cne ''){throw 'Wire fixture did not preserve successful v2 Center.'}
$wire=$script:Wire
$producerWire=ConvertTo-Json -InputObject @{center=@{starter_version=$State.CenterUpdates.StarterVersion}} -Compress
# Same native consumer must discard both stale pairing evidence and receipts.
$State.CenterUpdates.Token=('b'*43);$State.CenterReceipt.Token=('b'*43)
$stale=Get-HomeCenterPoll $Managed $State $Config $true $true
if($stale.updates.Count -ne 0 -or $null -ne $stale.starter_version -or $null -ne $stale.receipt){throw 'Old pairing evidence escaped.'}
$State.CenterUpdates.Token=$Config.Token;$State.CenterReceipt.Token=$Config.Token
@{Wire=$wire;ProducerNullWire=$producerWire}
'@)
        $wire=@($ps.Invoke());if($ps.HadErrors -or $wire.Count -ne 1){throw 'Cross-runspace wire fixture failed.'}
        $json=$wire[0].Wire|ConvertFrom-Json
        if($json.center.versions.cafe -cne '2026.12.26.7' -or $json.center.versions.agent -cne '2026.12.26.7' -or
           $json.center.versions.controller -cne '2026.12.26.6'){throw 'Mixed retained controller/runtime versions changed.'}
        if($json.center.receipt.id -cne ('a'*32) -or $json.center.receipt.result -cne 'center_checked' -or
           $json.center.updates.cafe -cne $ExpectedHome -or $json.center.updates.agent -cne $ExpectedHome){throw 'Receipt or verified Home statuses changed.'}
        if($ExpectedStarter){
            if($json.center.starter_version -isnot [string] -or $json.center.starter_version -cne $ExpectedStarter -or $json.center.updates.starter -cne 'no_candidate'){throw 'Valid Starter wire evidence lost.'}
        }else{
            if($wire[0].Wire -cnotmatch '"starter_version":null' -or $json.center.updates.PSObject.Properties['starter']){throw 'Unverified Starter must be omitted and JSON null, not object or string.'}
        }
        if($AssertProducerNull -and $wire[0].ProducerNullWire -cnotmatch '"starter_version":null'){throw 'Actual remote producer still emits non-null JSON on cross-runspace transfer.'}
        if($AssertOldProducerObject -and $wire[0].ProducerNullWire -cnotmatch '"starter_version":\{\}'){throw 'Exact retained producer did not reproduce the old wire defect.'}
        if($Outcome.Updates.Contains('starter') -and -not $state.CenterUpdates.Updates.Contains('starter')){throw 'Shared status was mutated.'}
    }finally{$ps.Dispose();$rs.Dispose()}
}
$root=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeHomeDiscoveryFixture-'+[Guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$runtime=Join-Path $root 'FixtureRuntime.psm1'
$signIn=Join-Path $root 'FixtureSignIn.psm1'
$marker=Join-Path $root 'disposed.marker'
$encoding=[Text.UTF8Encoding]::new($false)
try{
    [IO.File]::WriteAllText($runtime,@'
function Save-CafeGitHubHomeUpdateCandidate {
    param([string]$FixtureCase,[string]$FixtureMarker)
    switch -CaseSensitive ($FixtureCase){
        'NoCandidate' {return 'UpToDate'}
        'Unavailable' {return 'FixtureUnavailable'}
        'NetworkFailure' {throw [Net.WebException]::new('Fixture discovery network failure.')}
        'Available' {}
        'ContractRejected' {}
        'ProofFailure' {}
        default {throw 'Unexpected fixture case.'}
    }
    $slot=[pscustomobject]@{Version='2026.12.26.99';Marker=$FixtureMarker;Case=$FixtureCase}
    $slot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {[IO.File]::WriteAllText($this.Marker,'disposed')}
    return $slot
}
Export-ModuleMember -Function Save-CafeGitHubHomeUpdateCandidate
'@,$encoding)
    [IO.File]::WriteAllText($signIn,@'
function Test-CafeVerifiedGitHubHomeRuntimeUpdateContract($Slot){
    if($Slot.Case -ceq 'ProofFailure'){throw [IO.InvalidDataException]::new('Fixture proof evaluation failure.')}
    return ($Slot.Version -ceq '2026.12.26.99' -and $Slot.Case -ceq 'Available')
}
'@,$encoding)
    foreach($case in @(
        @{Name='NoCandidate';Status='no_candidate';Disposed=$false;Exception=$null},
        @{Name='Unavailable';Status='failed';Disposed=$false;Exception=$null},
        @{Name='Available';Status='available';Disposed=$true;Exception=$null},
        @{Name='ContractRejected';Status='failed';Disposed=$true;Exception=$null},
        @{Name='NetworkFailure';Status=$null;Disposed=$false;Exception=[Net.WebException]},
        @{Name='ProofFailure';Status=$null;Disposed=$true;Exception=[IO.InvalidDataException]}
    )){
        $ps=[PowerShell]::Create()
        try{
            $policy=@{FixtureCase=$case.Name;FixtureMarker=$marker}
            $null=$ps.AddScript($entry).AddArgument($runtime).AddArgument($policy).AddArgument($null).AddArgument($signIn).AddArgument($true)
            $pending=$ps.BeginInvoke()
            $output=@()
            $failure=$null
            try {
                $output=@($ps.EndInvoke($pending))
            } catch {
                $failure=$_.Exception.GetBaseException()
                if($null -eq $case.Exception -or -not $case.Exception.IsInstanceOfType($failure)){throw}
            }
            if($null -ne $case.Exception){
                if($null -eq $failure -or -not $ps.HadErrors){throw "Missing terminating error for $($case.Name)."}
            }else{
                if($ps.HadErrors -or $output.Count -ne 1 -or $output[0] -isnot [hashtable]){
                    throw "Remote discovery did not return one typed status for $($case.Name)."
                }
                $result=$output[0]
                if($result.Count -ne 2 -or $result.Updates -isnot [hashtable] -or $result.Updates.Count -ne 2 -or
                   $result.Updates.cafe -cne $case.Status -or $result.Updates.agent -cne $case.Status -or $null -ne $result.StarterVersion){
                    throw "Remote discovery status mismatch for $($case.Name)."
                }
                Assert-RemoteCheckWire $result $case.Status '' -AssertProducerNull:(-not $RetainedController266Review) -AssertOldProducerObject:$RetainedController266Review
            }
            if([IO.File]::Exists($marker) -ne $case.Disposed){throw 'Unexpected fixture candidate lifetime.'}
            if($case.Disposed -and [IO.File]::ReadAllText($marker) -cne 'disposed'){throw 'Candidate was not disposed.'}
        }finally{$ps.Dispose();if([IO.File]::Exists($marker)){[IO.File]::Delete($marker)}}
    }
    # A mixed-version controller can still send AutomationNull (no output),
    # and malformed/unverified Starter evidence must never be stringified.
    $legacy=[PowerShell]::Create()
    try{
        $null=$legacy.AddScript('return @{Updates=@{cafe="no_candidate";agent="no_candidate"};StarterVersion=if($false){"2026.12.23.3"}}')
        $pending=$legacy.BeginInvoke();$output=@($legacy.EndInvoke($pending))
        if($legacy.HadErrors -or $output.Count -ne 1){throw 'Legacy producer fixture failed.'}
        Assert-RemoteCheckWire $output[0] 'no_candidate' ''
    }finally{$legacy.Dispose()}
    foreach($bad in @(@{},@('2026.12.23.3'),42,'not-a-version')){
        Assert-RemoteCheckWire @{Updates=@{cafe='no_candidate';agent='no_candidate';starter='no_candidate'};StarterVersion=$bad} 'no_candidate' ''
    }
    Assert-RemoteCheckWire @{Updates=@{cafe='no_candidate';agent='no_candidate';starter='no_candidate'};StarterVersion='2026.12.23.3'} 'no_candidate' '2026.12.23.3'
    # Ordinary scheduled discovery retains its existing plain version offer
    # contract. The fixture has no actual selection or application function.
    $ps=[PowerShell]::Create()
    try{
        $policy=@{FixtureCase='Available';FixtureMarker=$marker}
        $null=$ps.AddScript($entry).AddArgument($runtime).AddArgument($policy).AddArgument($null).AddArgument($signIn).AddArgument($false)
        $pending=$ps.BeginInvoke();$captured=@($ps.EndInvoke($pending))
        if($ps.HadErrors -or $captured.Count -ne 1 -or $captured[0] -isnot [string] -or
           $captured[0] -cne '2026.12.26.99' -or [IO.File]::ReadAllText($marker) -cne 'disposed'){
            throw 'Existing scheduled discovery offer contract changed.'
        }
    }finally{$ps.Dispose();if([IO.File]::Exists($marker)){[IO.File]::Delete($marker)}}
    'PASS: exact remote discovery worker handles no candidate, verified and rejected candidates, malformed results, and network and proof exceptions. Staged fixtures are disposed and the scheduled offer still works.'
}finally{
    foreach($p in @($runtime,$signIn,$marker)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    [IO.Directory]::Delete($root,$false)
}


# Exercise the exact asynchronous monitor closure using inert modules. Only
# fixture root and test budget are substituted; production deadline classifier
# is independently checked at its exact 75-second boundary.
$deadline=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeRemoteDiscoveryDeadlineDisposition'},$true)
if(-not $deadline){throw 'Missing production deadline classifier.'}
. ([scriptblock]::Create($deadline.Extent.Text))
if((Get-CafeRemoteDiscoveryDeadlineDisposition $true $false 75000 74999) -cne 'RemotePending' -or
   (Get-CafeRemoteDiscoveryDeadlineDisposition $true $false 75000 75000) -cne 'Expire' -or
   (Get-CafeRemoteDiscoveryDeadlineDisposition $true $true 75000 76000) -cne 'DiscardLate' -or
   (Get-CafeRemoteDiscoveryDeadlineDisposition $false $false 0 90000) -cne 'Ordinary'){throw 'Remote deadline boundary or scheduled isolation changed.'}
$expiry=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Set-CafeRemoteDiscoveryExpired'},$true)
if(-not $expiry){throw 'Missing actual idempotent expiry helper.'}
. ([scriptblock]::Create($expiry.Extent.Text))
# Simulate elapsed time advancing across IsCompleted/EndInvoke collection.
$boundaryMonitor=@{Remote=$true;RemoteExpired=$false;RemoteDeadline=[long]75000};$boundaryBoot=@{RemoteCenter=@{Outcome=$null}}
if((Set-CafeRemoteDiscoveryExpired $boundaryMonitor $boundaryBoot 74999) -or $boundaryBoot.RemoteCenter.Outcome){throw 'Pre-collection gate expired too early.'}
if(-not (Set-CafeRemoteDiscoveryExpired $boundaryMonitor $boundaryBoot 75000) -or $boundaryBoot.RemoteCenter.Outcome.Updates.cafe -cne 'failed'){throw 'Post-collection boundary failed to expire.'}
$boundaryBoot.RemoteCenter.Outcome=$null
if((Set-CafeRemoteDiscoveryExpired $boundaryMonitor $boundaryBoot 75001) -or $boundaryBoot.RemoteCenter.Outcome){throw 'Expiry republished the consumed receipt.'}
$phaseFn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeHomeIdleUpdateDisplayPhase'},$true)
if(-not $RetainedController266Review){
    if(-not $phaseFn){throw 'Missing exact optional phase projection.'}
    . ([scriptblock]::Create($phaseFn.Extent.Text))
    $m=@{Closed=$false;Offered='';Manual=$true;Pending=$true;Remote=$false;ManualStartedAt=[long]1000;HomeOfferedAt=[long]-1}
    if((Get-CafeHomeIdleUpdateDisplayPhase $m 1000).Phase -cne 'checking' -or
       (Get-CafeHomeIdleUpdateDisplayPhase $m 300999).AgeMilliseconds -ne 299999 -or
       (Get-CafeHomeIdleUpdateDisplayPhase $m 301000) -or (Get-CafeHomeIdleUpdateDisplayPhase $m 999)){throw 'Manual check age fence differs.'}
    $m.Pending=$false;$m.Manual=$false;$m.Offered='Starter:2026.12.26.99';$m.HomeOfferedAt=1000L
    if(Get-CafeHomeIdleUpdateDisplayPhase $m 1100){throw 'Starter offer projected Cafe update.'}
    $m.Offered='2026.12.26.99';$m.HomeOfferedAt=1000L
    if((Get-CafeHomeIdleUpdateDisplayPhase $m 1100).Phase -cne 'updating' -or (Get-CafeHomeIdleUpdateDisplayPhase $m 301000)){throw 'Verified Home offer age fence differs.'}
    $m.Closed=$true;if(Get-CafeHomeIdleUpdateDisplayPhase $m 1100){throw 'Closed monitor projected progress.'}
}
$bridgeRoot=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeBridgeFixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($bridgeRoot)
$bridgeSource=$monitor.Extent.Text
if(([regex]::Matches($bridgeSource,'\$requestStarted\+75000')).Count -ne 1){throw 'Exact production deadline missing.'}
$bridgeSource=$bridgeSource.Replace('$PSScriptRoot',([string][char]39+$bridgeRoot+[char]39))
$script:HomeGitHubQuotaBackoffUtcTicks=[long]0
$script:fixtureDisposition='Wait'
$script:fixtureDiagnostics=[Collections.Generic.List[string]]::new()
function Get-CafeHomeRemainingQuotaMilliseconds($a,$b){return [long]0}
function New-CafeGitHubHomeManualUpdateSignal($a,$b,$c){return}
$script:fixturePair='a'*64;$script:fixtureOwnsRoute=$true
function Get-CafeControllerPairDigest($x){return $script:fixturePair}
function Get-CafeGitHubHomeUpdateCheckDisposition($a,$b,$c){return $script:fixtureDisposition}
function Write-CafeHomeControllerMaintenanceDiagnostic($a,$b,$c,$d){$script:fixtureDiagnostics.Add($b+' '+$c+' '+$d)}
function Get-CafeHomeUpdateFailureCode($a){return 'FixtureFailure'}
function Set-CafeHomeUpdateQuotaBackoff($a){return 0}
function Get-CafeStarterIdleMonitorPolicy($a){return}
$select=Join-Path $bridgeRoot 'CafeManagedGitHubHomeUpdateState.psm1';$bridgeRuntime=Join-Path $bridgeRoot 'FixtureRuntime.psm1';$bridgeSignIn=Join-Path $bridgeRoot 'CafeManagedGitHubHomeSignIn.psm1';$lockPath=Join-Path $bridgeRoot 'fixture.lock'
try{
    [IO.File]::WriteAllText($select,@'
function Update-CafeGitHubHomeSelection{param($Root,$Lock,$Enrollment,$Operation);@{High='2026.12.26.2';Pending=''}}
'@,$encoding)
    [IO.File]::WriteAllText($bridgeSignIn,@'
function Test-CafeVerifiedGitHubHomeRuntimeUpdateContract($slot){return $true}
'@,$encoding)
    [IO.File]::WriteAllText($bridgeRuntime,@'
function Save-CafeGitHubHomeUpdateCandidate{
    param($CurrentVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256)
    if($VerifierPath -cin @('slow','slowfail','manualok','manualfail','manualcandidate')){Start-Sleep -Milliseconds 350}
    if($VerifierPath -cin @('fail','slowfail','manualfail')){throw 'fixture failure'}
    if($VerifierPath -cin @('ok','manualok')){return 'UpToDate'}
    $slot=[pscustomobject]@{Version='2026.12.26.99'};$slot|Add-Member ScriptMethod Dispose {};return $slot
}
'@,$encoding)
    Import-Module $bridgeRuntime -Force
    $cases=@('ok','fail','slow','slowfail','scheduled')
    if(-not $RetainedController266Review){$cases+=@('manualok','manualfail','manualcandidate')}
    foreach($case in $cases){
        # Timely success and failure retain production budget, so their actual
        # outcomes cannot be silently accepted as timeouts on a busy runner.
        $caseSource=if($case -cin @('slow','slowfail')){$bridgeSource.Replace('$requestStarted+75000','$requestStarted+100')}else{$bridgeSource}
        . ([scriptblock]::Create($caseSource))
        $script:fixtureDiagnostics.Clear();$script:fixturePair='a'*64;$script:fixtureOwnsRoute=$true;$script:fixtureDisposition=if($case -ceq 'scheduled'){'Scheduled'}elseif($case -clike 'manual*'){'Manual'}else{'Wait'}
        $lock=[IO.FileStream]::new($lockPath,'CreateNew','ReadWrite','None');$boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';HandoffLock=$lock;Record=@{owner='S-1-5-21-1-2-3-1001';controller='a'*64;verifierPath=$case;rootPath='fixture';verifier='a'*64;root='b'*64};Slot=@{Status='RetainedProofVerifiedHeld';Family='Home';Version='2026.12.26.2';SourceSha='b'*40};RemoteCenter=@{Outcome=$null};StillOwnsRoute={$script:fixtureOwnsRoute}};$m=$null
        try{
            $m=New-CafeGitHubHomeIdleMonitor $boot
            if($case -clike 'manual*'){
                if((& $m.Status) -or (& $m.Poll)){throw 'Cold monitor or manual discovery falsely claimed offer.'}
                $script:fixtureDisposition='Wait'
                $checking=& $m.Status
                if($checking.Phase -cne 'checking' -or $checking.Pair -cne ('a'*64) -or $checking.Controller -cne ('a'*64) -or
                   $checking.Version -cne $boot.Slot.Version -or $checking.Source -cne $boot.Slot.SourceSha -or $checking.ProcessId -ne $PID){
                    throw 'Actual accepted asynchronous local discovery missing bound check phase.'
                }
                # Repeated projection does not consume or collect the worker.
                if((& $m.Status).Phase -cne 'checking'){throw 'Status callback consumed pending check.'}
                $sw=[Diagnostics.Stopwatch]::StartNew()
                while(-not @($script:fixtureDiagnostics|Where-Object {$_ -match 'HomeManualUpdate Discovery (?:VerifiedCandidate|NoNewVerifiedCandidate|CheckFailed|FixtureFailure)'}).Count -and $sw.ElapsedMilliseconds -lt 5000){
                    $null=& $m.Poll;Start-Sleep -Milliseconds 10
                }
                if(-not @($script:fixtureDiagnostics|Where-Object {$_ -match 'HomeManualUpdate Discovery (?:VerifiedCandidate|NoNewVerifiedCandidate|CheckFailed|FixtureFailure)'}).Count){
                    throw 'Actual manual worker did not reach terminal collection.'
                }
                $observed=& $m.Status
                if($case -ceq 'manualcandidate'){
                    if($observed.Phase -cne 'updating' -or -not (& $m.Poll)){throw 'Exact verified Home offer missing or status changed Poll behavior.'}
                    $script:fixturePair='c'*64;if(& $m.Status){throw 'Changed pair projected old offer.'}
                    $script:fixturePair='a'*64;$script:fixtureOwnsRoute=$false;if(& $m.Status){throw 'Lost route projected old offer.'}
                    $script:fixtureOwnsRoute=$true
                    $boot.Slot.SourceSha='c'*40;if(& $m.Status){throw 'Changed runtime source projected old offer.'};$boot.Slot.SourceSha='b'*40
                    & $m.Close;if(& $m.Status){throw 'Closed monitor projected old offer.'}
                }elseif($observed){throw 'Failed or no-candidate check projected update.'}
                continue
            }
            if($case -ceq 'scheduled'){
                $null=& $m.Poll;$script:fixtureDisposition='Wait';$sw=[Diagnostics.Stopwatch]::StartNew();$offered=$false
                while(-not $offered -and $sw.ElapsedMilliseconds -lt 5000){$offered=& $m.Poll;Start-Sleep -Milliseconds 10}
                if(-not $offered -or $boot.RemoteCenter.Outcome -or @($script:fixtureDiagnostics|Where-Object {$_ -match 'HomeRemoteUpdate'}).Count){throw 'Ordinary scheduled offer changed.'}
                continue
            }
            if((& $m.Poll -RemoteRequest) -ne $true){throw 'Remote start not accepted.'}
            $sw=[Diagnostics.Stopwatch]::StartNew()
            while(-not $boot.RemoteCenter.Outcome -and $sw.ElapsedMilliseconds -lt 5000){$null=& $m.Poll -CollectRemote;Start-Sleep -Milliseconds 10}
            if(-not $boot.RemoteCenter.Outcome){throw 'No terminal outcome.'}
            $wanted=if($case -ceq 'ok'){'no_candidate'}else{'failed'}
            if($case -cin @('ok','fail') -and $script:fixtureDiagnostics.Contains('HomeRemoteUpdate Discovery DeadlineExpired')){throw 'Timely fixture unexpectedly expired.'}
            if($boot.RemoteCenter.Outcome.Updates.cafe -cne $wanted -or $boot.RemoteCenter.Outcome.Updates.agent -cne $wanted){throw 'Wrong terminal status.'}
            if($case -cin @('slow','slowfail')){
                $lateCode=if($case -ceq 'slow'){'HomeRemoteUpdate Discovery LateResultDiscarded'}else{'HomeRemoteUpdate Discovery LateFailureDiscarded'}
                if(-not $script:fixtureDiagnostics.Contains('HomeRemoteUpdate Discovery DeadlineExpired')){throw 'Slow remote discovery did not expire.'}
                $boot.RemoteCenter.Outcome=$null
                if((& $m.Poll -RemoteRequest) -ne $false){throw 'Expired in-flight remote job replayed.'}
                $sw.Restart()
                while(-not $script:fixtureDiagnostics.Contains($lateCode) -and $sw.ElapsedMilliseconds -lt 5000){$offered=& $m.Poll; if($offered -or $boot.RemoteCenter.Outcome){throw 'Late result escaped as offer or receipt.'};Start-Sleep -Milliseconds 10}
                if(-not $script:fixtureDiagnostics.Contains($lateCode) -or @($script:fixtureDiagnostics|Where-Object {$_ -ceq 'HomeRemoteUpdate Discovery DeadlineExpired'}).Count -ne 1){throw 'Late worker did not drain exactly once.'}
            }
        }finally{if($m){& $m.Close};$lock.Dispose();[IO.File]::Delete($lockPath)}
    }
    'PASS: native asynchronous discovery deadline, single timeout, late result discarded, no overlap/replay or scheduled offer change.'
    if(-not $RetainedController266Review){'PASS: actual manual worker checking, verified Home offer, no-candidate/failure, monotonic expiry, wrong binding/lost route and closed projection.'}
}finally{
    Remove-Module FixtureRuntime,CafeManagedGitHubHomeUpdateState -ErrorAction SilentlyContinue
    foreach($leaf in @($select,$bridgeSignIn,$bridgeRuntime,$lockPath)){if([IO.File]::Exists($leaf)){[IO.File]::Delete($leaf)}}
    [IO.Directory]::Delete($bridgeRoot,$false)
}
