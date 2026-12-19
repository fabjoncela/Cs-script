#Requires -Version 5.1
# Execute the actual extracted worker and tray lifecycle helpers with inert
# transport, worker, storage and UI substitutes. No modules from a real profile.
$ErrorActionPreference='Stop'
$agent=Join-Path $PSScriptRoot 'start-broker-review\pilot-agent\HomeRemote.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join [Environment]::NewLine)}
function Eq($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
$names=@('Get-HomeStarterPinnedModuleSet','Request-HomeStarterArmedQuit','Publish-HomeStarterAfterDrain','Invoke-HomeAgentWork','Test-HomeAgentDispatchAllowed','Test-HomeV2JobFields')
foreach($name in $names){
    $matches=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    Eq $matches.Count 1 ('actual entry '+$name)
    . ([ScriptBlock]::Create($matches[0].Extent.Text))
}
$tray=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeAgentTray'},$true).Extent.Text
Eq ($tray.IndexOf('Open-HomeStarterLifecycleBinding') -lt $tray.IndexOf('BeginInvoke()')) $true 'startup invalidates before worker begins'
Eq ($tray.IndexOf('EndInvoke($pending)') -lt $tray.IndexOf('Publish-HomeStarterAfterDrain')) $true 'publish after real worker join'
Eq ($tray.IndexOf('Publish-HomeStarterAfterDrain') -lt $tray.LastIndexOf('$mutex.ReleaseMutex()')) $true 'publish while owning existing local mutex'
Eq $tray.Contains('Quit until sign-in or Start agent') $true 'ordinary Quit remains distinct'
Eq $tray.Contains('Quit and allow remote start') $true 'new opt-in Quit entry'
$utf=[Text.UTF8Encoding]::new($false,$true)
foreach($m in (Get-HomeStarterPinnedModuleSet)){
    $localPath=if($m.Path.StartsWith('broker\')){Join-Path $PSScriptRoot ('start-broker-review\'+[IO.Path]::GetFileName($m.Path))}
        else{Join-Path $PSScriptRoot $m.Path}
    $raw=$utf.GetString([IO.File]::ReadAllBytes($localPath)).TrimStart([char]0xfeff)
    $bytes=$utf.GetBytes($raw.Replace(([string][char]13+[char]10),[string][char]10).Replace([string][char]13,[string][char]10))
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$fingerprint=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    Eq $fingerprint $m.Sha256 ('pinned bundle module '+$m.Name)
}

$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$name='CafeAgentStarterEntryFixture-'+[guid]::NewGuid().ToString('N')
$tmp=Join-Path $base $name
$null=New-Item -ItemType Directory -Path $tmp
$configPath=Join-Path $tmp 'fixture.txt'
$revokePending=Join-Path $tmp 'NotRevoked'
[IO.File]::WriteAllText($configPath,'inert placeholder')
$actionsBasic=@('detect-pc')
$actionsAdvanced=@()
$actionsSession=@()
$inertBoundary=New-Module -ScriptBlock { }
function Test-HomeMode{return $true}
function Read-HomeConfig{return [pscustomobject]@{Origin='synthetic';Token='not a token';Launcher=$configPath;Allowed=$actionsBasic}}
function Test-HomeAgentCS2Session{return [bool]$script:run.CS2}
function ConvertTo-HomeWakeSummary($value,$now){return $null}
function Set-CafeHomeAgentError($s,$a,$b,$c,$d){}
function Write-HomeRemoteLog($a,$r,$elapsed){}
function Start-HomeAction($action,$launcher,$managed,$lease,$id){
    ++$script:run.ActualFixtureCalls
    Eq (Request-HomeStarterArmedQuit $script:workerState) $false 'cannot arm during actual worker action'
    return 'detected_steam'
}
function Send-HomeAgentResult($cfg,$id,$result){
    Eq (Request-HomeStarterArmedQuit $script:workerState) $false 'cannot arm before real worker result acknowledgement'
    if($script:run.Mode -cin @('ReceiptLost','ReceiptV2Lost')){throw 'Synthetic missing result acknowledgement.'}
}
function Send-HomeAgentReceipt($cfg,$version,$body){
    Eq $version 2 'verified v2 result path'
    Eq $body.id ('x'*43) 'result bound to same fixture job'
    Eq $body.result 'detected_steam' 'v2 expected action outcome'
    Send-HomeAgentResult $cfg $body.id $body.result
}
function Invoke-HomeAgentPoll($cfg,$ready,$retry,$pause,$launcherMissing,$negotiated){
    if($script:workerState.Quitting -and -not $ready){
        ++$script:run.FinalCalls
        if($script:run.Mode -ceq 'NoFinalAck'){throw 'Synthetic missing final acknowledgement.'}
        return [pscustomobject]@{Answer=[pscustomobject]@{job=$null;last_wake=$null};Version=1;Allowed=$actionsBasic}
    }
    ++$script:run.NormalCalls
    Eq (Request-HomeStarterArmedQuit $script:workerState) $false 'cannot arm during actual worker poll'
    if($script:run.Mode -ceq 'PollLost'){throw 'Synthetic lost claim response.'}
    $job=if($script:run.NormalCalls -eq 1 -and $script:run.Mode -cin @('ReceiptAck','ReceiptLost','ReceiptV2Ack','ReceiptV2Lost')){
        [pscustomobject]@{id=('x'*43);action='detect-pc';profile=$null;revision=$null}
    }else{$null}
    return [pscustomobject]@{Answer=[pscustomobject]@{job=$job;last_wake=$null;timing_v1=$false};Version=$(if($script:run.Mode -clike 'ReceiptV2*'){2}else{1});Allowed=$actionsBasic}
}
function Invoke-InertHomeWorker([string]$Mode,[bool]$ExpectArm) {
    $script:run=@{Mode=$Mode;CS2=$false;ActualFixtureCalls=0;NormalCalls=0;FinalCalls=0;PublishCalls=0}
    $script:workerState=[hashtable]::Synchronized(@{StarterLifecycleActive=$true;StarterArmRequested=$false;StarterPollInFlight=$false;StarterJobInFlight=$false
        StarterUncertain=$false;StarterShutdownAck=$false;Paused=$false;Quitting=$false;Ready=$false;AdvancedBusy=$false;ManagedInFlight=$false
        LastPoll=[long]0;Connection='starting';LastWake=$null;ReportableError=$null;ErrorDedupKey=$null})
    $signal=[pscustomobject]@{}
    $signal|Add-Member ScriptMethod WaitOne {
        param($ms)
        if($script:run.Mode -ceq 'OrdinaryQuit'){$script:workerState.Quitting=$true;return $true}
        if(-not (Request-HomeStarterArmedQuit $script:workerState)){$script:workerState.Quitting=$true}
        return $true
    }
    # Execute the function that the WinForms tray really runs, not a duplicate.
    Invoke-HomeAgentWork $script:workerState $signal $null
    if($Mode -clike 'Receipt*'){Eq $script:run.ActualFixtureCalls 1 'exactly one inert basic action'}
    Eq $script:run.FinalCalls 1 'worker performs one final synthetic not-ready request'
    $ticket=[pscustomobject]@{Owner='S-1-5-21-1-2-3-1001';Logon='S-1-5-5-1-2';Session=1;ProcessId=77
        ProcessStartUtcTicks=[DateTime]::UtcNow.AddMinutes(-5).Ticks;Epoch=('a'*32)}
    $binding=@{Status='Running';Ticket=$ticket}
    $publish={
        param($b,$proof)
        ++$script:run.PublishCalls
        # Invoke the same callback across a module boundary, as the real
        # protected lifecycle producer does, not in the fixture's script scope.
        $receipt=& $inertBoundary {param($reader) & $reader} $proof
        Eq $receipt.currentPairing $true 'scope retains exact current pairing probe'
        Eq ($receipt.normalQuit -and $receipt.workerDrained -and $receipt.noActiveJob -and $receipt.sessionGateHeld) $true 'exact trusted local evidence'
        Eq $receipt.epoch $b.Ticket.Epoch 'same startup epoch'
        return 'QuitArmed'
    }
    Eq (Publish-HomeStarterAfterDrain $script:workerState $binding $false $true $publish) 'NotArmed' 'forced/interrupted join never arms'
    Eq (Publish-HomeStarterAfterDrain $script:workerState $binding $true $false $publish) 'NotArmed' 'lost session gate never arms'
    $script:run.CS2=$true
    Eq (Publish-HomeStarterAfterDrain $script:workerState $binding $true $true $publish) 'NotArmed' 'late CS2 guard'
    $script:run.CS2=$false
    $result=Publish-HomeStarterAfterDrain $script:workerState $binding $true $true $publish
    if($ExpectArm){Eq $result 'QuitArmed' $Mode; Eq $script:run.PublishCalls 1 'only one recipe callback'}
    else{Eq $result 'NotArmed' $Mode; Eq $script:run.PublishCalls 0 'nothing published for nonqualifying case'}
    if($Mode -cin @('ReceiptLost','ReceiptV2Lost','PollLost')){Eq $script:workerState.StarterUncertain $true 'ambiguous dispatch persists'}
}
try{
    Invoke-InertHomeWorker 'IdleAck' $true
    Invoke-InertHomeWorker 'ReceiptAck' $true
    Invoke-InertHomeWorker 'ReceiptLost' $false
    Invoke-InertHomeWorker 'ReceiptV2Ack' $true
    Invoke-InertHomeWorker 'ReceiptV2Lost' $false
    Invoke-InertHomeWorker 'PollLost' $false
    Invoke-InertHomeWorker 'NoFinalAck' $false
    Invoke-InertHomeWorker 'OrdinaryQuit' $false
    Write-Host 'Actual Home worker and tray helpers passed inert local startup/drain gates. No Apps, UI, server, pairing, or real task accessed.'
}finally{
    if([IO.Path]::GetFullPath($tmp) -ceq (Join-Path $base $name) -and [IO.Directory]::Exists($tmp)){
        Remove-Item -LiteralPath $tmp -Recurse -Force
    }
}
