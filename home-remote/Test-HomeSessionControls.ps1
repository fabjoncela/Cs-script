# Compiles the native boundary; all process/UI/network calls below are fixtures.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$errors=$null
$agent=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'HomeRemote.ps1'),[ref]$null,[ref]$errors)
if($errors.Count){throw ($errors -join [Environment]::NewLine)}
foreach($name in @('Initialize-HomeCS2ProcessApi','Test-HomeCS2SteamImage','Test-HomeCS2SessionJob',
                   'Clear-HomeCS2ForceTarget','Start-HomeCS2SessionAction','Invoke-HomeAgentPoll',
                   'Test-HomeAgentDispatchAllowed','Test-HomeV2JobFields','Invoke-HomeAgentWork',
                   'Start-HomeShutdownAction','Invoke-HomeNormalShutdown')){
    $function=$agent.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$true)
    if(-not $function){throw "Missing $name"}
    . ([ScriptBlock]::Create($function.Extent.Text))
}
Initialize-HomeCS2ProcessApi
function Assert-Equal($Expected,$Actual,[string]$Description) {
    if($Expected -cne $Actual){throw "${Description}: expected $Expected, got $Actual"}
}
if($env:OS -eq 'Windows_NT'){
    # Read-only smoke test of the actual SafeProcessHandle/Query/Wait ABI on this
    # disposable PowerShell itself. Never invoke RequestClose/EndSameProcess.
    $self=[CafeHomeCS2Process]::new([uint32]$PID)
    try{
        Assert-Equal $PID $self.Id 'Native handle retains the current fixture process'
        Assert-Equal $true ([IO.Path]::GetFileName($self.Image) -in @('powershell.exe','pwsh.exe')) 'Native process image evidence'
        Assert-Equal $false $self.WaitForExit(0) 'Fixture process is alive'
    }finally{$self.Dispose()}
    # Call the actual identity export with anonymous event handles only; do not
    # call RequestClose or EndSameProcess, and do not target another process.
    $compare=[CafeHomeCS2Process].GetMethod('CompareObjectHandles',[Reflection.BindingFlags]'NonPublic,Static')
    if(-not $compare){throw 'Missing native object identity check'}
    $left=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset)
    $right=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset)
    try{
        $leftView=[Microsoft.Win32.SafeHandles.SafeProcessHandle]::new($left.SafeWaitHandle.DangerousGetHandle(),$false)
        $rightView=[Microsoft.Win32.SafeHandles.SafeProcessHandle]::new($right.SafeWaitHandle.DangerousGetHandle(),$false)
        try{
            Assert-Equal $true ($compare.Invoke($null,[object[]]@($leftView,$leftView))) 'Native identity recognizes the same kernel object'
            Assert-Equal $false ($compare.Invoke($null,[object[]]@($leftView,$rightView))) 'Native identity rejects a different kernel object'
        }finally{$leftView.Dispose();$rightView.Dispose()}
    }finally{$left.Dispose();$right.Dispose()}
}
class CafeFixtureHttpRejection : Exception {
    [object]$Response
    CafeFixtureHttpRejection([int]$Status) : base('Fixture HTTP rejection') {
        $this.Response=@{StatusCode=$Status}
    }
}
class CafeFixtureCS2Target {
    [uint32]$Id=100
    [uint32]$Session=7
    [string]$Image='D:\SteamLibrary\steamapps\common\Counter-Strike Global Offensive\game\bin\win64\cs2.exe'
    [bool]$Exited
    [bool]$RespondToClose
    [bool]$AccessDenied
    [int]$GracefulCalls
    [int]$ForceCalls
    [bool]$Disposed
    [bool] WaitForExit([uint32]$Delay) {
        if($this.Disposed){throw 'Disposed fixture target'}
        return $this.Exited
    }
    [bool] EndSameProcess() {
        if($this.Disposed){throw 'Disposed fixture target'}
        $this.ForceCalls++
        if($this.AccessDenied){throw [ComponentModel.Win32Exception]::new(5)}
        $this.Exited=$true
        return $true
    }
    [void] RequestClose() {
        if($this.Disposed){throw 'Disposed fixture target'}
        $this.GracefulCalls++
        if($this.AccessDenied){throw [ComponentModel.Win32Exception]::new(5)}
        if($this.RespondToClose){$this.Exited=$true}
    }
    [void] Dispose() {$this.Disposed=$true}
}
function Get-CafeSteamPrimaryCandidates([switch]$LocalOnly) { 'C:\Program Files (x86)\Steam\steam.exe' }
function Test-HomeCS2FixedFile([string]$Path) { $Path -notlike '*Junction*' }
function Read-HomeCS2SteamMetadata([string]$Path,[int]$Limit) {
    if($Path -like '*libraryfolders.vdf'){return $script:fixtureLibraries}
    if($Path -like '*appmanifest_730.acf'){return $script:fixtureManifest}
    throw 'Unexpected metadata file'
}
function Test-HomeMode { $true }
function Test-HomeUnlockedDesktop { $script:unlocked }
function Read-HomeConfig { $script:latest }
function Get-HomeCS2SessionId { [uint32]7 }
function Get-HomeCS2SessionProcessIds([uint32]$Session) {$script:inventory}
function Open-HomeCS2SessionProcess([uint32]$Id) {
    if($script:target.Id -ne $Id){throw 'Unexpected process opened'}
    return $script:target
}
function Get-HomeAdvertisedActions($Config,[bool]$Ready,[ref]$Blocker) {
    $Config.Allowed | Where-Object {$_ -cin $actionsBasic}
}
function Call-Home([string]$Origin,[string]$Token,[string]$Route,$Body,[bool]$Paused,[string]$Blocker) {
    $script:pollCalls.Add(@($Route,($Body.allowed -join ',')))
    if($script:oldBackend -and 'close-cs2' -cin $Body.allowed){
        throw [CafeFixtureHttpRejection]::new(400)
    }
    if(-not $script:oldBackend){return @{session_controls_v1=$true}}
    return @{}
}

$fixtureManifest=@'
"AppState"
{
    "appid" "730"
    "installdir" "Counter-Strike Global Offensive"
}
'@
$fixtureLibraries=@'
"libraryfolders"
{
    "0"
    {
        "path" "C:\\Program Files (x86)\\Steam"
    }
    "1"
    {
        "path" "D:\\SteamLibrary"
    }
    "2"
    {
        "path" "E:\\"
    }
}
'@
$state=@{Paused=$false;Quitting=$false}
$config=@{Origin='https://fixture.example.ts.net';Token='fixture';Allowed=@('open-steam','close-cs2','end-cs2')}
$latest=$config
$force=@{}
$unlocked=$true
$target=[CafeFixtureCS2Target]::new()
$close=@{id=('a'*43);action='close-cs2';profile=$null;revision=$null}
$end=@{id=('b'*43);action='end-cs2';profile=$null;revision=$null;close_id=$close.id}
$inventory=@()
Assert-Equal $true (Test-HomeCS2SteamImage $target.Image) 'Verify a registered secondary Steam library'
Assert-Equal $true (Test-HomeCS2SteamImage ($target.Image.Replace('D:\SteamLibrary','E:'))) 'Verify a root Steam library'
Assert-Equal $false (Test-HomeCS2SteamImage ($target.Image.Replace('D:\SteamLibrary','C:\Downloads'))) 'Reject an unregistered library'
Assert-Equal $false (Test-HomeCS2SteamImage ($target.Image.Replace('D:\SteamLibrary','D:\Junction\SteamLibrary'))) 'Reject a reparse path'
$tempManifest=$fixtureManifest
$fixtureManifest=$fixtureManifest -replace '730','731'
Assert-Equal $false (Test-HomeCS2SteamImage $target.Image) 'Reject a different Steam app manifest'
$fixtureManifest=$tempManifest
Assert-Equal 'cs2_already_closed' (Start-HomeCS2SessionAction $close $config $state $force) 'CS2 is not running'
$inventory=@(100,101)
Assert-Equal 'cs2_target_unverified' (Start-HomeCS2SessionAction $close $config $state $force) 'Reject ambiguity'
$inventory=@(100)
$unlocked=$false
Assert-Equal 'not_ready' (Start-HomeCS2SessionAction $close $config $state $force) 'Do not act on locked desktop'
Assert-Equal 0 $target.GracefulCalls 'No close request while locked'
$unlocked=$true
$bad=@{id=$end.id;action=$end.action;profile=$null;revision=$null}
Assert-Equal $false (Test-HomeCS2SessionJob $bad) 'Force requires a nonce from the previous close'
$bad=@{id=$close.id;action=$close.action;profile=$null;revision=$null;pid=100}
Assert-Equal $false (Test-HomeCS2SessionJob $bad) 'Reject phone-supplied PID'
Assert-Equal 'cs2_target_changed' (Start-HomeCS2SessionAction $end $config $state $force) 'No force after restarted worker'
$target.RespondToClose=$true
Assert-Equal 'cs2_closed' (Start-HomeCS2SessionAction $close $config $state $force) 'Graceful close verifies exit'
Assert-Equal 1 $target.GracefulCalls 'Graceful close is sent once'
Assert-Equal 0 $target.ForceCalls 'Never force from the normal close'
Assert-Equal $true $target.Disposed 'Release exited process'
$target=[CafeFixtureCS2Target]::new()
$target.Image='C:\Temp\cs2.exe'
Assert-Equal 'cs2_target_unverified' (Start-HomeCS2SessionAction $close $config $state $force) 'Do not close a decoy process'
Assert-Equal 0 $target.GracefulCalls 'Decoy receives no close message'
$target=[CafeFixtureCS2Target]::new()
$target.AccessDenied=$true
Assert-Equal 'cs2_access_denied' (Start-HomeCS2SessionAction $close $config $state $force) 'Report denied access'
Assert-Equal 0 $target.ForceCalls 'No force fallback on access denied'
$target=[CafeFixtureCS2Target]::new()
Assert-Equal 'cs2_close_unconfirmed' (Start-HomeCS2SessionAction $close $config $state $force) 'Hung close offers a verified same-instance confirmation'
Assert-Equal 0 $target.ForceCalls 'Still no automatic fallback'
$stale=@{id=$end.id;action=$end.action;profile=$null;revision=$null;close_id=('z'*43)}
Assert-Equal 'cs2_target_changed' (Start-HomeCS2SessionAction $stale $config $state $force) 'Stale request cannot use a newer close receipt'
$target.Exited=$true
Assert-Equal 'cs2_target_changed' (Start-HomeCS2SessionAction $end $config $state $force) 'Old handle remains tied to the exited game even if a matching PID is listed'
Assert-Equal 0 $target.ForceCalls 'Do not end a restarted game'
$target=[CafeFixtureCS2Target]::new()
Assert-Equal 'cs2_close_unconfirmed' (Start-HomeCS2SessionAction $close $config $state $force) 'New confirmed target'
$force.Age=@{ElapsedMilliseconds=60001}
Assert-Equal 'cs2_target_changed' (Start-HomeCS2SessionAction $end $config $state $force) 'Expired confirmation does not run'
Assert-Equal 0 $target.ForceCalls 'Expired callback never ends task'
$target=[CafeFixtureCS2Target]::new()
Assert-Equal 'cs2_close_unconfirmed' (Start-HomeCS2SessionAction $close $config $state $force) 'Target is reverified per attempt'
$latest=@{Origin=$config.Origin;Token=$config.Token;Allowed=@('close-cs2')}
Assert-Equal 'not_ready' (Start-HomeCS2SessionAction $end $config $state $force) 'Permission is rechecked after force confirmation'
Assert-Equal 0 $target.ForceCalls 'Revoked permission prevented force'
$latest=$config
$target=[CafeFixtureCS2Target]::new()
Assert-Equal 'cs2_close_unconfirmed' (Start-HomeCS2SessionAction $close $config $state $force) 'Safe force setup'
Assert-Equal 'cs2_ended' (Start-HomeCS2SessionAction $end $config $state $force) 'The original verified task is ended and its exit observed'
Assert-Equal 'cs2_target_changed' (Start-HomeCS2SessionAction $end $config $state $force) 'Duplicate force is not replayed'
Assert-Equal 1 $target.ForceCalls 'Force once only'
Assert-Equal $true $target.Disposed 'Release retained process on completion'

$actionsBasic=@('open-steam')
$actionsSession=@('close-cs2','end-cs2')
$pollCalls=[Collections.Generic.List[object]]::new()
$oldBackend=$false
$retry=0L
$enabled=$false
$null=Invoke-HomeAgentPoll $config $true ([ref]$retry) -SessionNegotiated ([ref]$enabled)
Assert-Equal 'open-steam' $pollCalls[0][1] 'Do not advertise new actions before negotiation'
Assert-Equal $true $enabled 'New dashboard opt-in'
$null=Invoke-HomeAgentPoll $config $true ([ref]$retry) -SessionNegotiated ([ref]$enabled)
Assert-Equal 'open-steam,close-cs2,end-cs2' $pollCalls[1][1] 'Send both local opt-ins to a compatible backend'
$oldBackend=$true
$poll=Invoke-HomeAgentPoll $config $true ([ref]$retry) -SessionNegotiated ([ref]$enabled)
Assert-Equal '/device/v2/poll' $pollCalls[3][0] 'Rollback retries v2 once before fallback'
Assert-Equal 'open-steam' $pollCalls[3][1] 'Rollback retry omits new action names'
Assert-Equal $false $enabled 'Clear negotiation when rolling back'
Assert-Equal 2 $poll.Version 'Old v2 retains ordinary Play support'
Assert-Equal 4 $pollCalls.Count 'No further requests after v2 retry succeeds'
# Run the actual worker dispatch, including two sequential authenticated jobs
# and the existing result receipt entry point, without touching a real PC app.
function Test-Path([string]$LiteralPath,[string]$PathType) { return $true }
function ConvertTo-HomeWakeSummary {}
function Write-HomeRemoteLog {}
function Set-CafeHomeAgentError { throw 'Unexpected worker diagnostic.' }
function Send-HomeAgentReceipt($Config,[int]$Version,[hashtable]$Body) {
    $script:receipts.Add([pscustomobject]$Body)
}
function Call-Home([string]$Origin,[string]$Token,[string]$Route,$Body,[bool]$Paused,[string]$Blocker) {
    if($Route -cne '/device/v2/poll'){throw 'Unexpected legacy poll'}
    $reply=@{session_controls_v1=$true;job=$null;timing_v1=$true;last_wake=$null}
    switch(++$script:workerPoll){
        1 {Assert-Equal 'open-steam' ($Body.allowed -join ',') 'Worker must negotiate before advertising'}
        2 {$reply.job=[pscustomobject]$close}
        3 {$reply.job=[pscustomobject]$end}
        default {$script:state.Quitting=$true}
    }
    return $reply
}
$actionsAdvanced=@()
$configPath='C:\fixture\Device.json'
$config.Launcher='C:\fixture\cafe.bat'
$state=@{Quitting=$false;Paused=$false;LastWake=$null;LastPoll=0L;Ready=$false;Connection='starting';
         ReportableError=$null;ErrorDedupKey=$null;AdvancedBusy=$false;ManagedInFlight=$false}
$target=[CafeFixtureCS2Target]::new()
$receipts=[Collections.Generic.List[object]]::new()
$workerPoll=0
$signal=[pscustomobject]@{}
$signal | Add-Member -MemberType ScriptMethod -Name WaitOne -Value {param([int]$WaitMs) return $true}
Invoke-HomeAgentWork $state $signal $null
Assert-Equal 2 $receipts.Count 'Worker publishes exactly two receipts'
Assert-Equal 'cs2_close_unconfirmed' $receipts[0].result 'Worker remembers the graceful attempt'
Assert-Equal $close.id $receipts[0].id 'Graceful result uses same job ID'
Assert-Equal 'cs2_ended' $receipts[1].result 'Confirmed force result'
Assert-Equal $end.id $receipts[1].id 'Force result uses its own job ID'
Assert-Equal 1 $target.ForceCalls 'Only one force execution through agent dispatch'
Write-Output 'Home session controls: native compile, worker dispatch and mocked safeguards passed.'

# Shutdown uses the actual worker and job schema; only its native boundary is mocked.
# Test the fixed executable and switches without launching any executable.
& {
    function Join-Path($Path,$ChildPath){return 'C:\Windows\System32\'+$ChildPath}
    function Start-Process($FilePath,$ArgumentList,$WindowStyle,[switch]$PassThru,$ErrorAction){
        Assert-Equal 'C:\Windows\System32\shutdown.exe' $FilePath 'Fixed Windows executable'
        Assert-Equal '/s,/t,0' ($ArgumentList -join ',') 'Normal shutdown only; no force and no nonzero timeout'
        $script:nativeCalls++
        $child=[pscustomobject]@{ExitCode=$script:nativeExit}
        $child | Add-Member ScriptMethod WaitForExit {param($Milliseconds) return $script:nativeWait}
        $child | Add-Member ScriptMethod Dispose {}
        return $child
    }
    $script:nativeCalls=0
    $script:nativeWait=$true
    $script:nativeExit=0
    Assert-Equal 'shutdown_requested' (Invoke-HomeNormalShutdown) 'Exit zero acknowledges request, not PC off'
    $script:nativeExit=1
    Assert-Equal 'shutdown_rejected' (Invoke-HomeNormalShutdown) 'Nonzero exit is not acceptance'
    $script:nativeWait=$false
    Assert-Equal 'shutdown_unconfirmed' (Invoke-HomeNormalShutdown) 'No process completion is uncertain'
    Assert-Equal 3 $script:nativeCalls 'Exactly one invocation per independent fixture'
}
function Get-HomeShutdownCS2State {return $script:gameState}
function Invoke-HomeNormalShutdown {
    $script:shutdownCalls++
    if($script:lostShutdown){throw 'Simulated lost native acknowledgement'}
    return 'shutdown_requested'
}
$actionsSession=@('close-cs2','end-cs2','shutdown-pc')
$config.Allowed=@('open-steam','close-cs2','end-cs2','shutdown-pc')
$latest=$config
$state.Quitting=$false
$gameState='closed'
$shutdownCalls=0
$lostShutdown=$false
$attempts=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$shutdown=@{id=('s'*43);action='shutdown-pc';profile=$null;revision=$null}
Assert-Equal $true (Test-HomeCS2SessionJob $shutdown) 'Fixed shutdown schema'
$bad=$shutdown.Clone();$bad['args']='/f'
Assert-Equal $false (Test-HomeCS2SessionJob $bad) 'Reject arbitrary shutdown arguments'
$bad=$shutdown.Clone();$bad['close_id']=$close.id
Assert-Equal $false (Test-HomeCS2SessionJob $bad) 'Reject force confirmation for shutdown'
$latest=$config.Clone();$latest.Allowed=@('close-cs2')
Assert-Equal 'not_ready' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Opt-in revoked after claim'
$latest=$config.Clone();$latest.Token='different'
$shutdown.id=('t'*43)
Assert-Equal 'not_ready' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Pairing changed after claim'
$latest=$config
$unlocked=$false
$shutdown.id=('u'*43)
Assert-Equal 'not_ready' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Locked desktop'
$unlocked=$true
$state.Paused=$true
$shutdown.id=('v'*43)
Assert-Equal 'not_ready' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Paused agent'
$state.Paused=$false
$gameState='running'
$shutdown.id=('w'*43)
Assert-Equal 'blocked_cs2' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'CS2 appeared after claim'
$gameState='unknown'
$shutdown.id=('x'*43)
Assert-Equal 'shutdown_cs2_unverified' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Inventory failure blocks shutdown'
Assert-Equal 0 $shutdownCalls 'No blocked request reaches native boundary'
$gameState='closed'
$lostShutdown=$true
$shutdown.id=('y'*43)
Assert-Equal 'shutdown_unconfirmed' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Missing native acknowledgement is uncertain'
Assert-Equal 'shutdown_unconfirmed' (Start-HomeShutdownAction $shutdown $config $state $attempts) 'Duplicate uncertain claim does not execute'
Assert-Equal 1 $shutdownCalls 'One simulated native invocation'

# A fresh capability is removed whenever CS2 state is no longer known closed.
function Call-Home([string]$Origin,[string]$Token,[string]$Route,$Body,[bool]$Paused,[string]$Blocker) {
    if($script:rollback -and 'shutdown-pc' -cin $Body.allowed){throw [CafeFixtureHttpRejection]::new(400)}
    $script:pollCalls.Add(($Body.allowed -join ','))
    return @{session_controls_v1=$true;shutdown_v1=(-not $script:rollback)}
}
$rollback=$false
$compatible=$true
$enabled=$true
$retry=0L
$pollCalls=[Collections.Generic.List[object]]::new()
$gameState='running'
$poll=Invoke-HomeAgentPoll $config $true ([ref]$retry) -SessionNegotiated ([ref]$enabled) -ShutdownNegotiated ([ref]$compatible)
Assert-Equal $false ('shutdown-pc' -cin $poll.Allowed) 'CS2 running suppresses shutdown capability'
$gameState='unknown'
$poll=Invoke-HomeAgentPoll $config $true ([ref]$retry) -SessionNegotiated ([ref]$enabled) -ShutdownNegotiated ([ref]$compatible)
Assert-Equal $false ('shutdown-pc' -cin $poll.Allowed) 'Unverified CS2 suppresses capability'
$gameState='closed'
$without=$config.Clone();$without.Allowed=@('open-steam')
$poll=Invoke-HomeAgentPoll $without $true ([ref]$retry) -SessionNegotiated ([ref]$enabled) -ShutdownNegotiated ([ref]$compatible)
Assert-Equal $false ('shutdown-pc' -cin $poll.Allowed) 'No local opt-in suppresses capability'
$rollback=$true
$poll=Invoke-HomeAgentPoll $config $true ([ref]$retry) -SessionNegotiated ([ref]$enabled) -ShutdownNegotiated ([ref]$compatible)
Assert-Equal $false $compatible 'Older backend rollback clears shutdown negotiation'
Assert-Equal 'open-steam' ($poll.Allowed -join ',') 'Rollback safely retries capability negotiation only'

# Exercise negotiation plus dispatch in the production loop, including a duplicate
# delivery after an uncertain native result. No shutdown executable is reachable.
function Call-Home([string]$Origin,[string]$Token,[string]$Route,$Body,[bool]$Paused,[string]$Blocker) {
    if($Route -cne '/device/v2/poll'){throw 'Unexpected legacy poll'}
    $reply=@{session_controls_v1=$true;shutdown_v1=$script:compatible;job=$null;timing_v1=$true;last_wake=$null}
    $script:pollCalls.Add(($Body.allowed -join ','))
    switch(++$script:workerPoll){
        1 {}
        2 {}
        3 {$reply.job=[pscustomobject]$shutdown}
        4 {$reply.job=[pscustomobject]$shutdown}
        default {$script:state.Quitting=$true}
    }
    if($script:workerPoll -eq 1){$script:compatible=$true}
    return $reply
}
$compatible=$false
$workerPoll=0
$pollCalls=[Collections.Generic.List[object]]::new()
$receipts.Clear()
$state.Quitting=$false
$shutdownCalls=0
Invoke-HomeAgentWork $state $signal $null
Assert-Equal 'open-steam' $pollCalls[0] 'First poll negotiates'
Assert-Equal 'open-steam,close-cs2,end-cs2' $pollCalls[1] 'Legacy v2 cannot receive shutdown opt-in'
Assert-Equal 'open-steam,close-cs2,end-cs2,shutdown-pc' $pollCalls[2] 'Compatible v2 receives local shutdown opt-in'
Assert-Equal 2 $receipts.Count 'Two bounded receipts for duplicate delivery'
Assert-Equal 'shutdown_unconfirmed' $receipts[0].result 'Uncertain receipt is not acceptance'
Assert-Equal 'shutdown_unconfirmed' $receipts[1].result 'Duplicate receives uncertain receipt'
Assert-Equal 1 $shutdownCalls 'Duplicate job never re-executes shutdown'
Write-Output 'Home shutdown controls: mocked normal command, negotiated worker, local gates, and no replay passed.'
