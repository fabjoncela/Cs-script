# Focused web profile-action checks with PC, backend, and Windows side effects stubbed.
param([switch]$ProbeFaceitUi)
Set-StrictMode -Version Latest
$script:CafeHomeDoAllOutcomesV1=$false # Public Web Runner has no private agent negotiation.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = [IO.File]::ReadAllText((Join-Path $root 'cafe.bat'))
if($source.IndexOf([char]12) -ge 0){throw 'Unexpected form-feed byte in launcher source.'}
$marker = [regex]::Match($source, '(?m)^# POWERSHELL_GUI\r?\n')
if(-not $marker.Success){throw 'Missing embedded PowerShell marker.'}
$tokens=$null;$errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseInput($source.Substring($marker.Index+$marker.Length),[ref]$tokens,[ref]$errors)
if($errors.Count){throw ('Launcher parse failed: '+$errors[0].Message)}
if($source -notmatch 'if\s*\(\s*\$profile\.LaunchApps\s*\)' -or
   $source -notmatch 'Launch-ProfileApps -SkipGHub -ProfileName \$ProfileName' -or
   $source -match 'Web Apply profile intentionally skipped Launch All'){
    throw 'Web and Windows Apply Profile must both honor LaunchApps and use the shared app-launch routine.'
}
$playStart=$source.IndexOf('function Invoke-CafeWebPlayExec {',[StringComparison]::Ordinal)
$playEnd=$source.IndexOf('if($env:CAFE_WEB_ACTION -ceq ''play-exec'')',$playStart,[StringComparison]::Ordinal)
if($playStart -lt 0 -or $playEnd -le $playStart){throw 'Could not isolate the Play + Exec web-action flow.'}
$playSource=$source.Substring($playStart,$playEnd-$playStart)
if($playSource -notmatch 'CAFE_WEB_PROFILE_REVISION' -or
   $playSource -notmatch 'Get-CafeBackendProfileHistoryRevision -ProfileName \$ProfileName -Revision \$revision' -or
   $playSource -match '\$latestResponse=Get-CafeHttpBytes'){
    throw 'Play + Exec must fetch the exact ticket-pinned profile bundle without a separate latest-revision request.'
}
$resultStages=@('Build final action result','Serialize final action result','Write final action result')
$stageOffsets=@($resultStages|ForEach-Object{$source.IndexOf("-Name '$_'",[StringComparison]::Ordinal)})
if(@($stageOffsets|Where-Object{$_ -lt 0}).Count -or $stageOffsets[0] -ge $stageOffsets[1] -or $stageOffsets[1] -ge $stageOffsets[2]){
    throw 'Web profile actions must report result construction, serialization, and result-file writing in order.'
}
foreach($name in @('Test-CafeWebPinnedActionTarget','New-CafeWebProfileActionEnvelope','Get-CafeWebPendingReason','Reset-CafeWebPendingEditsAfterRunnerUpdate','Complete-CafeWebRunnerProfileReset','Request-LogitechLiveDPI','Write-CafeWebProgress','Start-CafeWebProgressStage','Complete-CafeWebProgressStage','Get-CafeFaceitAcLoginStatus','Open-CafeFaceitAcClient','Wait-CafeFaceitAcLogin','Test-CafeNonblockingProfileSkip','Invoke-CafeWebApplyProfile','Invoke-CafeWebApplyGraphics','Get-CafeDoAllFaceitBlockerText','Test-CafeDoAllWebsiteProof','Get-CafeDoAllFaceitSession','Confirm-CafeDoAllFaceit','Write-CafeHomeDoAllOutcome','Get-FaceitCredentialCacheFile','Get-FaceitCredentialDeleteMarker','Test-CafeWebDoAllOptionalFaceitEnabled','Get-CafeWebDoAllCredentialPresence','Invoke-CafeWebDoAll')){
    $definition=@($ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object{$_.Name -eq $name})
    if($definition.Count -ne 1){throw ('Expected one definition for '+$name)}
    Invoke-Expression $definition[0].Extent.Text
}
$script:OriginalCafeFaceitWait=(Get-Command Wait-CafeFaceitAcLogin).ScriptBlock
if($ProbeFaceitUi){
    $liveFaceitStatus=Get-CafeFaceitAcLoginStatus
    if($liveFaceitStatus.State -notin @('LOGGED_IN','LOGGED_OUT','UNKNOWN')){throw 'The FACEIT login detector returned an unsupported status.'}
    Write-Output ('Live FACEIT AC detector: '+$liveFaceitStatus.State+' ('+$liveFaceitStatus.Reason+')')
    Add-Type -AssemblyName UIAutomationClient
    $condition=New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty,'FACEIT Anti-cheat')
    $elements=[System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children,$condition)
    foreach($element in $elements){$rect=$element.Current.BoundingRectangle;Write-Output ('UIA window='+$element.Current.NativeWindowHandle+' rect='+$rect.ToString()+' process='+$element.Current.ProcessId)}
}

$script:TargetRoot=Join-Path $env:TEMP ('CafeLauncher-WebProfileTarget-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path (Join-Path $script:TargetRoot 'game\csgo\cfg') -Force
[IO.File]::WriteAllText((Join-Path $script:TargetRoot 'steam.exe'),'test fixture')

function Reset-ProfileActionTest {
    $script:CafeHomePlayV2=$false
    $script:GamingProfiles=[ordered]@{FabMode=@{};ArliMode=@{}}
    $script:PendingSync=@{FabMode=$false};$script:PendingTarget=@{FabMode='Backend'}
    $script:PendingSync['ArliMode']=$false;$script:PendingTarget['ArliMode']='Backend'
    $script:PendingCfgSensitivity=@{};$script:PendingProfileCfgRestore=@{}
    $script:CapturedCS2Convars=@{};$script:CapturedCS2Binds=@{}
    $script:StepResults=New-Object 'System.Collections.Generic.List[object]'
    $script:RunOutcomes=New-Object 'System.Collections.Generic.List[object]'
    $script:FixtureOptionalProfileSkips=$false;$script:FixtureCriticalOutcome='';$script:FixtureCriticalReason='';$script:SnapshotCalls=0;$script:SnapshotRequestedRevisions=New-Object 'System.Collections.Generic.List[int]';$script:ApplyCalls=0;$script:SteamUser=76561198000000000L
    $script:SteamAvailable=$true;$script:Cs2Available=$true;$script:ThrowSnapshot=$false
    $script:SteamPath=Join-Path $script:TargetRoot 'steam.exe';$script:CfgPath=Join-Path $script:TargetRoot 'game\csgo\cfg'
    $script:QueueClearCalls=0;$script:SaveSettingsCalls=0;$script:ResetMarkerCompleteCalls=0;$script:SnapshotImportCalls=0
    $script:CafeWebProgressSequence=0;$script:CafeWebProgressTimers=@{};$script:CafeWebCurrentProgressStage=$null
    $env:CAFE_WEB_RUNNER_UPDATED=''
    $env:CAFE_WEB_PROFILE_REVISION='3'
}
function Get-CafeBackendQueuePath { return (Join-Path $env:TEMP 'CafeLauncher-profile-action-test-absent.json') }
function Clear-CafeBackendQueue { param([string]$ProfileName);$script:QueueClearCalls++ }
function Save-ProfileSettings { $script:SaveSettingsCalls++ }
function Complete-CafeWebRunnerProfileReset { $script:ResetMarkerCompleteCalls++ }
function Assert-LogitechDPI { param([int]$DPI) }
function Ensure-LogihubWebExecutable { $script:LogihubEnsureCalls++;return 'verified-helper.exe' }
function Set-LogitechLiveDPI { param([int]$DPI,[switch]$WebAction);$script:LiveDpiCalls++;$script:WebLiveDpiSwitch=[bool]$WebAction }
function Get-CafeWebActionSnapshot {
    param([string]$ProfileName,[int]$Revision=0,[switch]$NoCache)
    $script:SnapshotCalls++
    $script:SnapshotRequestedRevisions.Add($Revision)
    if($script:ThrowSnapshot -and $script:SnapshotCalls -ge 2){throw 'Simulated backend failure.'}
    return [pscustomobject]@{Source='Backend';Revision=$(if($Revision){$Revision}else{3});Graphics=[pscustomobject]@{ScalingMode=2}}
}
function Get-CafeVerifiedGraphicsModulePath { return 'verified-graphics.ps1' }
function Invoke-CafeGraphicsPresetCore {
    param([string]$ModeName,$Preset,[switch]$WebAction,[string]$ModulePath='')
    $script:GraphicsPresetRevision=$script:SnapshotRequestedRevisions[$script:SnapshotRequestedRevisions.Count-1]
    return [pscustomobject]@{state='COMPLETED';summary='Graphics settings verified.';steps=@([ordered]@{name='Video settings';status='SUCCESS';detail='Verified.'});data=[pscustomobject]@{executionOutcomeKnown=$true}}
}
function Set-CafeWebActionSnapshot { param([string]$ProfileName,$Snapshot,[switch]$NoSave);$script:SnapshotImportCalls++ }
function Get-PCDiagnostics {
    param([switch]$AsObject)
    [pscustomobject]@{
        Steam=[pscustomobject]@{ActiveSessionPresent=$script:SteamAvailable;Executable=$script:SteamPath}
        CS2=[pscustomobject]@{Status=$(if($script:Cs2Available){'DETECTED'}else{'NOT_UNIQUELY_DETECTED'});ConfigPath=$(if($script:Cs2Available){$script:CfgPath}else{$null})}
    }
}
function Get-CafeWebActiveSteamUserId { return $script:SteamUser }
function Invoke-GamingProfile {
    param([string]$ProfileName,[switch]$WebAction,$WebSnapshot,[long]$WebSteamUserId,[string]$WebCfgDirectory,[string]$WebSteamPath)
    $script:ApplyCalls++
    $script:StepResults.Add([pscustomobject]@{Run=$ProfileName;Step='Windows mouse settings';Status='SUCCESS';Detail='Read-back verified.'})
    $script:RunOutcomes.Add([pscustomobject]@{Run=$ProfileName;Setting='Logitech live DPI';Status='APPLIED';Detail='Synchronous read-back verified.';Actual='800';Requested='800';Target='mouse'})
    if($script:FixtureOptionalProfileSkips){
        # Optional effects are deliberately beyond the former eight-row cap.
        foreach($i in 1..12){$script:RunOutcomes.Add([pscustomobject]@{Run=$ProfileName;Setting="Fixture applied $i";Status='APPLIED';Detail='Fixture';Actual='ok';Requested='fixture';Target='fixture'})}
        $script:RunOutcomes.Add([pscustomobject]@{Run=$ProfileName;Setting='PhysX processor';Status='SKIPPED';Reason='PhysXAutomationDisabled';Detail='Current setting unchanged';Actual='';Requested='Auto-select';Target='NVIDIA'})
        $script:RunOutcomes.Add([pscustomobject]@{Run=$ProfileName;Setting='Scaling override checkbox';Status='SKIPPED';Reason='ScalingOverrideManualOnly';Detail='Manual';Actual='';Requested='Enabled';Target='NVIDIA'})
    }
    if($script:FixtureCriticalOutcome){
        $script:RunOutcomes.Add([pscustomobject]@{Run=$ProfileName;Setting='Windows display mode';Status=$script:FixtureCriticalOutcome;Reason=$script:FixtureCriticalReason;Detail='Critical effect fixture';Actual='';Requested='fixture';Target='display'})
    }
}
function Set-StepResult { param($Run,$Step,$Status,$Detail);$script:StepResults.Add([pscustomobject]@{Run=$Run;Step=$Step;Status=$Status;Detail=$Detail}) }
function Set-RunOutcome { param($Run,$Setting,$Status,$Detail,$Actual,$Requested,$Target);$script:RunOutcomes.Add([pscustomobject]@{Run=$Run;Setting=$Setting;Status=$Status;Detail=$Detail;Actual=$Actual;Requested=$Requested;Target=$Target}) }
function Write-Log { param($Message,$Level) }

Reset-ProfileActionTest
if(-not (Test-CafeWebPinnedActionTarget -SteamUserId $script:SteamUser -SteamPath $script:SteamPath -CfgDirectory $script:CfgPath)){throw 'The focused Steam/CS2 target check rejected its pinned fixture.'}
if(Test-CafeWebPinnedActionTarget -SteamUserId ($script:SteamUser+1) -SteamPath $script:SteamPath -CfgDirectory $script:CfgPath){throw 'The focused target check accepted a different Steam account.'}
$script:SteamUser=0
if(-not (Test-CafeWebPinnedActionTarget -SteamUserId 0 -SteamPath $script:SteamPath -CfgDirectory $script:CfgPath)){throw 'The focused target check rejected a signed-out Steam session.'}
$script:SteamUser=76561198000000000L
if(Test-CafeWebPinnedActionTarget -SteamUserId 0 -SteamPath $script:SteamPath -CfgDirectory $script:CfgPath){throw 'The signed-out target check accepted a changed Steam session.'}
if(Test-CafeWebPinnedActionTarget -SteamUserId $script:SteamUser -SteamPath $script:SteamPath -CfgDirectory ($script:CfgPath+'\missing')){throw 'The focused target check accepted a missing config path.'}

Reset-ProfileActionTest
$script:LogihubEnsureCalls=0;$script:LiveDpiCalls=0;$script:WebLiveDpiSwitch=$false
Request-LogitechLiveDPI -DPI 800 -WebAction
if($script:LogihubEnsureCalls -ne 1 -or $script:LiveDpiCalls -ne 1 -or -not $script:WebLiveDpiSwitch){
    throw 'The web Logitech path did not synchronously ensure the pinned helper and invoke live DPI with web-mode verification.'
}

function Confirm-CafeHomePlayLocalGate { $script:HomePlayGateChecks++ }
Reset-ProfileActionTest
$script:CafeHomePlayV2=$true
$script:HomePlayGateChecks=0
$env:CAFE_HOME_PLAY_V2_REVISION='8'
$env:CAFE_WEB_RUNNER_UPDATED='1' # Even a stale marker cannot reset drafts in private mode.
$script:PendingSync['FabMode']=$true
$privateResult=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($privateResult.state -cne 'SKIPPED' -or $script:SnapshotCalls -ne 0 -or $script:QueueClearCalls -ne 0){
    throw 'Private Apply Profile let public runner state discard pending edits.'
}
$script:PendingSync['FabMode']=$false
$privateResult=Invoke-CafeWebApplyGraphics -ProfileName FabMode
if($privateResult.state -cne 'COMPLETED' -or $script:GraphicsPresetRevision -ne 8 -or $script:HomePlayGateChecks -ne 1){
    throw 'Private Apply Graphics used the wrong revision or failed to recheck desktop safety.'
}
$env:CAFE_HOME_PLAY_V2_REVISION=$null

Reset-ProfileActionTest
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or -not $result.result.data.executionOutcomeKnown -or $script:ApplyCalls -ne 1 -or
   $script:SnapshotRequestedRevisions.Count -ne 1 -or $script:SnapshotRequestedRevisions[0] -ne 3){throw 'Normal web profile apply did not use the backend-pinned immutable revision.'}
if(@($result.result.steps|Where-Object{$_.name -eq 'Logitech live DPI' -and $_.status -eq 'SUCCESS'}).Count -ne 1){throw 'Verified synchronous Logitech live DPI was not reported as applied.'}

Reset-ProfileActionTest
$result=Invoke-CafeWebApplyGraphics -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or $script:SnapshotRequestedRevisions.Count -ne 1 -or
   $script:SnapshotRequestedRevisions[0] -ne 3 -or $script:GraphicsPresetRevision -ne 3){
    throw 'Web graphics apply did not use the exact backend-pinned profile and graphics revision.'
}

Reset-ProfileActionTest
$script:PendingSync['FabMode']=$true
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'SKIPPED' -or $script:SnapshotCalls -ne 0 -or $script:ApplyCalls -ne 0){throw 'Pending local profile changes did not fail closed before action.'}

Reset-ProfileActionTest
$script:PendingSync['FabMode']=$true
$script:PendingSync['ArliMode']=$true
$env:CAFE_WEB_RUNNER_UPDATED='1'
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or $script:SnapshotCalls -ne 2 -or $script:QueueClearCalls -ne 2 -or
   $script:SnapshotImportCalls -ne 2 -or $script:SaveSettingsCalls -ne 1 -or $script:ResetMarkerCompleteCalls -ne 1 -or $script:PendingSync['FabMode'] -or $script:PendingSync['ArliMode'] -or $script:ApplyCalls -ne 1){
    throw 'After runner update, all pending local profiles were not reset to verified backend revisions before applying.'
}

Reset-ProfileActionTest
$env:CAFE_WEB_RUNNER_UPDATED='1'
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or $script:SnapshotCalls -ne 1 -or $script:ResetMarkerCompleteCalls -ne 1 -or $script:SaveSettingsCalls -ne 0){
    throw 'The one-time update marker was not consumed when there were no local edits to discard.'
}

Reset-ProfileActionTest
$script:SteamAvailable=$false
$script:SteamUser=0
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or $script:ApplyCalls -ne 1){throw 'Web Apply Profile did not continue when Steam was signed out.'}

Reset-ProfileActionTest
$script:SteamPath=$null
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'SKIPPED' -or $script:ApplyCalls -ne 0){throw 'Missing Steam installation did not stop web profile apply safely.'}

Reset-ProfileActionTest
$script:ThrowSnapshot=$true
$script:PendingSync['FabMode']=$true
$script:PendingSync['ArliMode']=$true
$env:CAFE_WEB_RUNNER_UPDATED='1'
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode
if($result.state -cne 'FAILED' -or -not $result.result.data.executionOutcomeKnown -or $script:ApplyCalls -ne 0 -or
   $script:SnapshotCalls -ne 2 -or $script:SnapshotImportCalls -ne 0 -or $script:PendingSync['FabMode'] -ne $true -or $script:PendingSync['ArliMode'] -ne $true){
    throw 'Backend outage did not preserve every local edit before profile changes.'
}

Reset-ProfileActionTest
$script:PendingSync['FabMode']=$true
$result=Invoke-CafeWebApplyGraphics -ProfileName FabMode
if($result.state -cne 'SKIPPED' -or $script:SnapshotCalls -ne 0){throw 'Pending local edits did not stop web graphics before helper execution.'}

$progressTestDirectory=Join-Path $env:TEMP ('CafeLauncher-WebProgressTest-'+[guid]::NewGuid().ToString('N'))
try{
    New-Item -ItemType Directory -Path $progressTestDirectory | Out-Null
    $env:CAFE_WEB_PROGRESS_DIR=$progressTestDirectory
    $script:CafeWebProgressSequence=0;$script:CafeWebProgressTimers=@{};$script:CafeWebCurrentProgressStage=$null
    Start-CafeWebProgressStage -Name 'Test local step' -Detail 'A mock action stage started.'
    Start-Sleep -Milliseconds 25
    Complete-CafeWebProgressStage -Name 'Test local step' -Status 'SUCCESS' -Detail 'Mock action stage finished.'
    $progressFiles=@(Get-ChildItem -LiteralPath $progressTestDirectory -Filter 'progress-*.json' | Sort-Object Name)
    if($progressFiles.Count -ne 2){throw 'The web action did not write a start and finish progress event.'}
    $started=Get-Content -LiteralPath $progressFiles[0].FullName -Raw|ConvertFrom-Json
    $finished=Get-Content -LiteralPath $progressFiles[1].FullName -Raw|ConvertFrom-Json
    if($started.status -cne 'RUNNING' -or $finished.status -cne 'SUCCESS' -or $finished.detail -notmatch 'Elapsed: [0-9.]+ seconds'){
        throw 'The web progress events did not include the stage result and elapsed time.'
    }
}finally{
    $env:CAFE_WEB_PROGRESS_DIR=''
    if(Test-Path -LiteralPath $progressTestDirectory){Remove-Item -LiteralPath $progressTestDirectory -Recurse -Force}
}

# Disabled PhysX and manual-only scaling remain visible but nonblocking;
# every other skipped, failed, pending, fallback or unverified effect blocks.
Reset-ProfileActionTest
$script:FixtureOptionalProfileSkips=$true
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode -LocalDashboardRevision 19
if($result.state -cne 'COMPLETED' -or $result.result.summary -notmatch 'current setting was left unchanged' -or
   @($result.result.steps|Where-Object{$_.status -ceq 'SKIPPED' -and $_.name -cin @('PhysX processor','Scaling override checkbox')}).Count -ne 2){
    throw 'Disabled optional NVIDIA effects must remain explicit and nonblocking.'
}
$script:PhysxOptionalEnvelope=$result
foreach($status in @('FAILED','PENDING','UNVERIFIED','FALLBACK','SKIPPED')){
    Reset-ProfileActionTest
    $script:FixtureOptionalProfileSkips=$true;$script:FixtureCriticalOutcome=$status
    # Even a known code on a different setting cannot authorize continuation.
    $script:FixtureCriticalReason='PhysXAutomationDisabled'
    $result=Invoke-CafeWebApplyProfile -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'PARTIAL'){throw ('Critical effect was obscured: '+$status)}
    $script:PhysxCriticalEnvelope=$result
}
if(Test-CafeNonblockingProfileSkip ([pscustomobject]@{Setting='PhysX processor';Status='UNVERIFIED';Reason='PhysXAutomationDisabled'})){throw 'Unverified PhysX must not be treated as disabled skip.'}
if(Test-CafeNonblockingProfileSkip ([pscustomobject]@{Setting='PhysX processor';Status='SKIPPED';Reason='PhysXAutomation'+[char]0xad+'Disabled'})){throw 'Near-match optional reason was accepted.'}
# The GUI-specific pin must not read a stale Runner revision or consume a
# Runner reset marker. Remote callers cannot supply the local pin.
Reset-ProfileActionTest
$env:CAFE_WEB_RUNNER_UPDATED='1'
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode -LocalDashboardRevision 19
if($result.state -cne 'COMPLETED' -or $script:SnapshotRequestedRevisions[0] -ne 19 -or $script:ResetMarkerCompleteCalls){throw 'Local profile pin inherited Runner reset or revision.'}
Reset-ProfileActionTest
$result=Invoke-CafeWebApplyGraphics -ProfileName FabMode -LocalDashboardRevision 19
if($result.state -cne 'COMPLETED' -or $script:GraphicsPresetRevision -ne 19){throw 'Local graphics did not use exact pin.'}
Reset-ProfileActionTest
$script:CafeHomePlayV2=$true
$result=Invoke-CafeWebApplyProfile -ProfileName FabMode -LocalDashboardRevision 19
if($result.state -cne 'FAILED' -or $script:ApplyCalls -or $script:SnapshotCalls){throw 'Remote route accepted local pin.'}
$script:CafeHomePlayV2=$false
function Test-FaceitAutomationEnabled {return $script:DoAllFaceitAllowed}
function Reset-DoAllTest {
    $script:DoAllActualApplyFixture=$null
    $script:DoAllFaceitAllowed=$true
    $script:DoAllSetupCase=''
    $script:DoAllSteamUserId=123456;$script:DoAllCs2=$false;$script:DoAllWebsiteChangeSteam=$false;$script:DoAllWebsiteStartCs2=$false;$script:DoAllProofRefCalls=0
    $script:DoAllAC=@('ready','ready')
    $script:DoAllWebsite=@(0)
    $script:LogfcInvocations=0
    $script:DoAllLoginState='FAILED';$script:DoAllLoginKnown=$true
    $script:DoAllLoginProof=$null;$script:DoAllLoginWebsiteStep=$false
    $script:DoAllLoginReason='faceit_ac_unverified'
    $script:DoAllOrder=New-Object 'System.Collections.Generic.List[string]'
    $script:DoAllPins=New-Object 'System.Collections.Generic.List[string]'
    $script:DoAllStates=@{'Apply Profile'='COMPLETED';'Game Graphics'='COMPLETED';'Play + Settings'='COMPLETED'}
    $script:CafeWebCurrentProgressStage=$null
}
function Test-CafeHomeCS2Session { return $script:DoAllCs2 }
function Get-CafeWebActiveSteamUserId { return [long]$script:DoAllSteamUserId }
function Wait-CafeDoAllSteamSession {
    @{Status=$(if($script:DoAllSteamUserId){'ready'}else{'waiting-for-sign-in'});UserId=$script:DoAllSteamUserId}
}
function Get-CafeDoAllAntiCheatState {
    param($Context)
    if($Context.Expected -cne 'FixtureFab'){throw 'Different profile passed to AC verifier.'}
    $value=$script:DoAllAC[0];$script:DoAllAC=@($script:DoAllAC | Select-Object -Skip 1);return $value
}
function Get-FaceitExpectedAccount { param($ProfileName); if($ProfileName -cne 'FabMode'){throw 'Unexpected profile'}; if($script:DoAllSetupCase -eq 'expected'){return ''}; 'FixtureFab' }
function Get-ChromePath { if($script:DoAllSetupCase -eq 'chrome'){return}; 'fixture-chrome.exe' }
function Get-FaceitPortableRuntimePath { if($script:DoAllSetupCase -eq 'runtime'){return}; $PSCommandPath }
function Get-FaceitLoginHelperPath { param([switch]$ReadOnlyProbe); if(-not $ReadOnlyProbe){throw 'Probe scope lost'}; if($script:DoAllSetupCase -eq 'probe'){throw 'fixture sensitive path should never be reported'}; 'fixture-helper.ahk' }
function Find-App { if($script:DoAllSetupCase -eq 'anticheat'){return}; 'fixture-client.exe' }
function Get-FaceitWebsiteSessionResult {
    param($Runtime,$Helper,$Chrome,$Excluded,$Expected,$WaitMs,[switch]$ExistingOnly,[switch]$DistinguishWorkerTimeout)
    if(-not $ExistingOnly -or $Expected -cne 'FixtureFab'){throw 'Wrong website verification scope.'}
    $value=$script:DoAllWebsite[0];$script:DoAllWebsite=@($script:DoAllWebsite | Select-Object -Skip 1)
    if($script:DoAllWebsiteChangeSteam){$script:DoAllSteamUserId=999}
    if($script:DoAllWebsiteStartCs2){$script:DoAllCs2=$true}
    return $value
}
function Write-CafeHomeDoAllDetail {}
function Start-FaceitLogfc {
    param($ProfileName,[switch]$WebAction,[ref]$DoAllReason,[ref]$DoAllWebsiteProof,[long]$DoAllSteamUserId)
    $script:LogfcInvocations++
    $DoAllReason.Value=$script:DoAllLoginReason
    if($DoAllWebsiteProof){
        $script:DoAllProofRefCalls++
        $DoAllWebsiteProof.Value=$script:DoAllLoginProof
        if($DoAllSteamUserId -ne $script:DoAllSteamUserId){throw "Wrong Steam witness scope"}
    }
    $steps=@();if($script:DoAllLoginWebsiteStep){$steps=@(@{name='FACEIT website';status='SUCCESS';detail='fixture'})}
    New-CafeWebProfileActionEnvelope -State $script:DoAllLoginState -Summary 'fixture' -Steps $steps -ExecutionOutcomeKnown:$script:DoAllLoginKnown
}
function New-DoAllMockResult {
    param([string]$Name)
    if($Name -ceq 'Apply Profile' -and $script:DoAllActualApplyFixture){return $script:DoAllActualApplyFixture}
    $steps=@()
    if($Name -eq 'Apply Profile' -and $script:DoAllStates[$Name] -eq 'PARTIAL'){
        $steps=@([ordered]@{name='NVIDIA PhysX';status='PARTIAL';detail='Selection requires manual verification.'})
    }
    return [pscustomobject]@{state=$script:DoAllStates[$Name];result=[ordered]@{summary=($Name+' mock result');steps=$steps;data=[ordered]@{executionOutcomeKnown=$true}}}
}
function Invoke-CafeWebApplyProfile { param([string]$ProfileName,[int]$LocalDashboardRevision);$script:DoAllPins.Add($ProfileName+'|'+$LocalDashboardRevision);$script:DoAllOrder.Add('Apply Profile');return (New-DoAllMockResult 'Apply Profile') }
function Invoke-CafeWebApplyGraphics { param([string]$ProfileName,[int]$LocalDashboardRevision);$script:DoAllPins.Add($ProfileName+'|'+$LocalDashboardRevision);$script:DoAllOrder.Add('Game Graphics');return (New-DoAllMockResult 'Game Graphics') }
function Invoke-CafeWebPlayExec { param([string]$ProfileName,[int]$LocalDashboardRevision);$script:DoAllPins.Add($ProfileName+'|'+$LocalDashboardRevision);$script:DoAllOrder.Add('Play + Settings');return (New-DoAllMockResult 'Play + Settings') }

# Use the real Find-App/Test-Path implementation against disposable standard
# install directory shapes. The old shared preflight used a form feed here;
# native WinPS rejected the path before any helper or account verification.
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeFaceitPath-'+[guid]::NewGuid().ToString('N'))
$savedProgramFiles=$env:ProgramFiles
$savedProgramFilesX86=${env:ProgramFiles(x86)}
$mockFindApp=(Get-Command Find-App).ScriptBlock
$realFindApp=@($ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object{$_.Name -ceq 'Find-App'})
if($realFindApp.Count -ne 1){throw 'Expected exact Find-App definition.'}
try{
    Invoke-Expression $realFindApp[0].Extent.Text
    $env:ProgramFiles=Join-Path $fixture 'Program Files'
    ${env:ProgramFiles(x86)}=Join-Path $fixture 'Program Files (x86)'
    $dir64=Join-Path $env:ProgramFiles 'FACEIT AC'
    $dir32=Join-Path ${env:ProgramFiles(x86)} 'FACEIT AC'
    [void][IO.Directory]::CreateDirectory($dir64)
    [void][IO.Directory]::CreateDirectory($dir32)
    $file64=Join-Path $dir64 'faceitclient.exe'
    $file32=Join-Path $dir32 'faceitclient.exe'
    Reset-DoAllTest
    $missing=Confirm-CafeDoAllFaceit -ProfileName FabMode -SteamUserId 123456 -LocalDashboard
    if($missing.Status -cne 'faceit_setup_anticheat' -or $script:LogfcInvocations){throw 'Missing native AC path was not blocked.'}
    [IO.File]::WriteAllText($file32,'inert')
    Reset-DoAllTest
    $ready=Confirm-CafeDoAllFaceit -ProfileName FabMode -SteamUserId 123456 -LocalDashboard
    if($ready.Status -cne 'ready' -or $ready.Context.Client -cne $file32 -or $script:LogfcInvocations){throw 'Native x86 AC path was not accepted.'}
    [IO.File]::WriteAllText($file64,'inert')
    Reset-DoAllTest
    $ready=Confirm-CafeDoAllFaceit -ProfileName FabMode -SteamUserId 123456
    if($ready.Status -cne 'ready' -or $ready.Context.Client -cne $file64 -or $script:LogfcInvocations){throw 'Native ordinary AC path was not accepted.'}
    # The previous launcher body threw under this native terminating-error
    # fixture; keep that historical reproduction independent of current Find-App.
    function Find-AppHistorical {
        param([string[]]$Paths)
        foreach ($path in $Paths) {
            if ($path -and (Test-Path -LiteralPath $path)) {
                return $path
            }
        }
        return $null
    }
    $badPath=$dir64+[char]12+'aceitclient.exe'
    $rejected=$false
    try{[void](Find-AppHistorical -Paths @($badPath))}catch{$rejected=($_.Exception -is [ArgumentException] -and $_.CategoryInfo.Category -eq 'InvalidArgument')}
    if(-not $rejected){throw 'Historical malformed AC path did not reproduce failure.'}
    # The actual new native helper must skip that same malformed candidate,
    # emit no ErrorRecord and still return the later exact executable leaf.
    $onlyBad=@(Find-App -Paths @($badPath) 2>&1 | Where-Object {$null -ne $_})
    $later=@(Find-App -Paths @($badPath,$file64) 2>&1 | Where-Object {$null -ne $_})
    if($onlyBad.Count -ne 0 -or $later.Count -ne 1 -or $later[0] -isnot [string] -or $later[0] -cne $file64){throw 'Corrected native malformed path probe escaped an error or lost the later valid leaf.'}
}finally{
    $env:ProgramFiles=$savedProgramFiles
    ${env:ProgramFiles(x86)}=$savedProgramFilesX86
    Set-Item Function:Find-App -Value $mockFindApp
    if([IO.Directory]::Exists($fixture)){[IO.Directory]::Delete($fixture,$true)}
}

# Same invocation's exact website witness is bounded, not a generic AC-only bypass.
$ctx=@{Profile='FabMode';Expected='FixtureFab';Steam=123456L;Runtime='fixture';Helper='fixture';Chrome='fixture'}
function New-DoAllProofFixture { @{Profile='FabMode';Expected='FixtureFab';Steam=123456L;Tick=[Diagnostics.Stopwatch]::GetTimestamp()} }
foreach($case in @(
    @{Code=20;Proof='fresh';Expected='ready';AC='ready'},
    @{Code=21;Proof='fresh';Expected='faceit_wrong_account';AC='ready'},
    @{Code=-1;Proof='fresh';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='none';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='old';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='foreign';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='future';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='steam';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='ignored';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='changed-steam';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='started-cs2';Expected='faceit_website_unverified';AC='ready'},
    @{Code=20;Proof='fresh';Expected='faceit_ac_unverified';AC='faceit_ac_unverified'},
    @{Code=20;Proof='fresh';Expected='faceit_ac_not_connected';AC='faceit_ac_not_connected'}
)){
    Reset-DoAllTest
    $script:DoAllAC=@($case.AC);$script:DoAllWebsite=@([int]$case.Code)
    $proof=New-DoAllProofFixture
    switch($case.Proof){
        'none' {$proof=$null}
        'old' {$proof.Tick-=[long](61L*[Diagnostics.Stopwatch]::Frequency)}
        'foreign' {$proof.Expected='OtherFixture'}
        'future' {$proof.Tick+=[long](61L*[Diagnostics.Stopwatch]::Frequency)}
        'steam' {$proof.Steam=999L}
        'ignored' {$proof.Expected='Fixture'+[char]0xad+'Fab'}
        'changed-steam' {$script:DoAllWebsiteChangeSteam=$true}
        'started-cs2' {$script:DoAllWebsiteStartCs2=$true}
    }
    if((Get-CafeDoAllFaceitSession $ctx $proof) -cne $case.Expected){throw ('Incorrect same-run proof classification: '+$case.Proof+'/'+$case.Code)}
}

Reset-DoAllTest
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or (($script:DoAllOrder -join '|') -cne 'Apply Profile|Game Graphics|Play + Settings') -or
   (($result.result.steps.name -join '|') -cne 'Steam session|FACEIT verification|Apply Profile|Game Graphics|Play + Settings' -or $script:LogfcInvocations -ne 0)){
    throw 'Do All did not verify Steam and FACEIT before running the three profile actions in order.'
}

Reset-DoAllTest
$script:DoAllSteamUserId=0
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'SKIPPED' -or $script:DoAllOrder.Count -ne 0 -or
   $result.result.steps.Count -ne 1 -or $result.result.steps[0].name -cne 'Steam session' -or
   $result.result.steps[0].status -cne 'SKIPPED' -or $script:LogfcInvocations -ne 0){
    throw 'Do All must stop before profile changes when Steam has no active signed-in account.'
}

Reset-DoAllTest
$script:DoAllStates['Game Graphics']='FAILED'
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'PARTIAL' -or (($script:DoAllOrder -join '|') -cne 'Apply Profile|Game Graphics') -or
   $result.result.steps[-1].name -cne 'Game Graphics'){
    throw 'Do All did not stop before Play + Settings after Game Graphics failed.'
}

Reset-DoAllTest
$script:DoAllStates['Apply Profile']='PARTIAL'
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'PARTIAL' -or
   (($script:DoAllOrder -join '|') -cne 'Apply Profile|Game Graphics|Play + Settings') -or
   $result.result.steps[-3].detail -notmatch 'NVIDIA PhysX' -or
   $result.result.summary -match 'before playing'){
    throw 'Do All must finish later actions after a known partial result, identify the partial substep, and avoid saying to review before play after Play + Settings has run.'
}

Reset-DoAllTest
$script:DoAllWebsite=@(21)
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count -ne 0 -or $script:LogfcInvocations -ne 0 -or
   $script:CafeDoAllBlocker -cne 'faceit_wrong_account' -or $result.result.summary -notmatch 'different account'){
    throw 'Mismatched existing account must stop without writing settings or attempting sign-in.'
}

Reset-DoAllTest
$script:DoAllAC=@('faceit_ac_unverified','ready')
$script:DoAllLoginState='COMPLETED'
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or $script:LogfcInvocations -ne 1 -or $script:DoAllWebsite.Count -ne 1){throw 'Expected a single completed logFc, with final AC read and no extra website probe.'}

Reset-DoAllTest
$script:DoAllAC=@('faceit_ac_unverified','ready','ready')
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'COMPLETED' -or $script:LogfcInvocations -ne 1){throw 'A manually verified session should permit the sequence without another logFc.'}

Reset-DoAllTest
$script:DoAllAC=@('faceit_ac_unverified','ready')
$script:DoAllWebsite=@(21)
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'FAILED' -or $script:LogfcInvocations -ne 1 -or $script:DoAllOrder.Count -ne 0){throw 'Wrong account during manual recovery must stop.'}

Reset-DoAllTest
$script:DoAllAC=@('ready','faceit_ac_not_connected')
$result=Invoke-CafeWebDoAll -ProfileName FabMode
if($result.state -cne 'PARTIAL' -or $script:CafeDoAllBlocker -cne 'faceit_ac_not_connected' -or
   ($script:DoAllOrder -join '|') -cne 'Apply Profile|Game Graphics' -or $result.result.summary -notmatch 'CS2 was not launched'){
    throw 'AC must still be connected as the expected account before Play + Exec.'
}

# Use only scratch credential paths; dummy bytes must never be decrypted.
$credentialFixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeDoAllCredentials-'+[guid]::NewGuid().ToString('N'))
$script:GamingProfiles=@{FabMode=@{};ArliMode=@{}}
$script:FaceitCredentialCachePath=Join-Path $credentialFixture 'local'
$script:FaceitCredentialRepoPath=Join-Path $credentialFixture 'repo'
$fixtureRepoDir=Join-Path $script:FaceitCredentialRepoPath 'credentials'
[void][IO.Directory]::CreateDirectory($script:FaceitCredentialCachePath)
[void][IO.Directory]::CreateDirectory($fixtureRepoDir)
try{
    # Test the exact launcher build, rather than overriding the production gate.
    if(-not (Test-CafeWebDoAllOptionalFaceitEnabled)){throw 'The approved launcher build must enable optional FACEIT for public Do All.'}
    foreach($otherProfile in @($false,$true)){
        if($otherProfile){[IO.File]::WriteAllText((Get-FaceitCredentialCacheFile -ProfileName ArliMode),'inert other-profile bytes')}
        Reset-DoAllTest
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
        if($result.state -cne 'COMPLETED' -or $script:LogfcInvocations -ne 0 -or $script:DoAllAC.Count -ne 2 -or
            ($script:DoAllOrder -join '|') -cne 'Apply Profile|Game Graphics|Play + Settings' -or
            $result.result.steps[1].status -cne 'SKIPPED' -or $result.result.summary -notmatch 'Anti-Cheat readiness was not verified'){
            throw 'Public Do All must skip FACEIT without selected-profile credentials, including when only another profile has them.'
        }
    }

    Reset-DoAllTest
    $script:DoAllSteamUserId=0
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
    if($result.state -cne 'SKIPPED' -or $script:DoAllOrder.Count){throw 'Missing FACEIT credentials cannot skip Steam preflight.'}

    Reset-DoAllTest
    $script:DoAllStates['Apply Profile']='PARTIAL'
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
    if($result.state -cne 'PARTIAL' -or $script:DoAllOrder.Count -ne 3 -or $result.result.steps[1].status -cne 'SKIPPED'){
        throw 'FACEIT skip must not cover up a partial profile result.'
    }

    # Local dashboard reuses optional skip, same immutable revision and
    # stop-on-partial rather than advancing after an uncertain local action.
    Reset-DoAllTest
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'COMPLETED' -or ($script:DoAllPins -join ',') -cne 'FabMode|19,FabMode|19,FabMode|19' -or
       $script:LogfcInvocations -ne 0 -or $result.result.steps[1].status -cne 'SKIPPED'){throw 'Local Do All lost selected profile or exact revision.'}
    Reset-DoAllTest
    $script:DoAllActualApplyFixture=$script:PhysxOptionalEnvelope
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'COMPLETED' -or $script:DoAllOrder.Count -ne 3 -or $script:LogfcInvocations -ne 0 -or
       $result.result.summary -notmatch 'PhysX selection was skipped; the current setting was left unchanged' -or
       $result.result.steps[2].status -cne 'SUCCESS' -or $result.result.steps[2].detail -notmatch 'PhysX selection was skipped'){
        throw 'Local Do All stopped or concealed explicit disabled PhysX skip.'
    }
    Reset-DoAllTest
    $script:DoAllActualApplyFixture=$script:PhysxCriticalEnvelope
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'PARTIAL' -or $script:DoAllOrder.Count -ne 1){throw 'Local Do All continued after an unverified critical effect.'}
    Reset-DoAllTest
    $script:DoAllStates['Apply Profile']='PARTIAL'
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'PARTIAL' -or $script:DoAllOrder.Count -ne 1){throw 'Local Do All continued after partial action.'}
    Reset-DoAllTest
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19 -PublicWebRunner
    if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count){throw 'Public route accepted local Do All pin.'}

    $cache=Get-FaceitCredentialCacheFile -ProfileName FabMode
    [IO.File]::WriteAllText($cache,'inert saved Home-only credential')
    Reset-DoAllTest
    $script:DoAllAC=@('faceit_ac_unverified','ready','ready')
    $script:DoAllWebsite=@(20)
    $script:DoAllLoginProof=New-DoAllProofFixture;$script:DoAllLoginWebsiteStep=$true
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'COMPLETED' -or $script:LogfcInvocations -ne 1 -or $script:DoAllOrder.Count -ne 3){throw 'Same-run website proof and later exact AC readiness did not permit local Do All.'}
    Reset-DoAllTest
    $script:DoAllAC=@('faceit_ac_unverified','ready')
    $script:DoAllWebsite=@(21)
    $script:DoAllLoginProof=New-DoAllProofFixture;$script:DoAllLoginWebsiteStep=$true
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'FAILED' -or $script:LogfcInvocations -ne 1 -or $script:DoAllOrder.Count -or $script:CafeDoAllBlocker -cne 'faceit_wrong_account'){throw 'Explicit website mismatch overrode same-run proof incorrectly.'}
    # No website SUCCESS step: even a plausible fresh witness is inadmissible.
    Reset-DoAllTest
    $script:DoAllAC=@('faceit_ac_unverified','ready','ready')
    $script:DoAllWebsite=@(20,21)
    $script:DoAllLoginProof=New-DoAllProofFixture
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count -or $script:CafeDoAllBlocker -cne 'faceit_wrong_account'){throw 'Uncorroborated local witness was accepted.'}
    # Public/remote behavior must not inherit the local-only witness route.
    Reset-DoAllTest
    $script:DoAllAC=@('faceit_ac_unverified','ready','ready')
    $script:DoAllWebsite=@(20,21)
    $script:DoAllLoginProof=New-DoAllProofFixture;$script:DoAllLoginWebsiteStep=$true
    $result=Invoke-CafeWebDoAll -ProfileName FabMode
    if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count -or $script:DoAllProofRefCalls -or $script:CafeDoAllBlocker -cne 'faceit_wrong_account'){throw 'Remote unexpectedly inherited the local witness route.'}
    # Explicit AC mismatch or unknown source result cannot be reclassified as later success.
    foreach($reason in @('faceit_wrong_account','unknown')){
        Reset-DoAllTest
        $script:DoAllAC=@('faceit_ac_unverified','ready','ready')
        $script:DoAllWebsite=@(0)
        $script:DoAllLoginProof=New-DoAllProofFixture;$script:DoAllLoginWebsiteStep=$true
        $script:DoAllLoginReason=$reason;$script:DoAllLoginKnown=($reason -ceq 'faceit_wrong_account')
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
        if($script:LogfcInvocations -ne 1 -or $script:DoAllOrder.Count -or $script:CafeDoAllBlocker -cne $reason -or $result.state -cne $(if($reason -ceq 'unknown'){'INTERRUPTED'}else{'FAILED'})){throw 'Explicit AC mismatch or unknown must not proceed.'}
    }
    foreach($case in @(
        @{Name='expected';Text='expected FACEIT name'},
        @{Name='chrome';Text='find or verify Chrome'},
        @{Name='runtime';Text='Portable AutoHotkey runtime'},
        @{Name='anticheat';Text='Anti-Cheat executable'},
        @{Name='probe';Text='session-check helper'}
    )){
        Reset-DoAllTest;$script:DoAllSetupCase=$case.Name
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
        if($result.state -cne 'FAILED' -or $result.result.data.executionOutcomeKnown -ne $true -or $script:DoAllOrder.Count -or $script:LogfcInvocations -or
           $script:CafeDoAllBlocker -cne ('faceit_setup_'+$case.Name) -or $result.result.summary -notmatch [regex]::Escape($case.Text) -or
           $result.result.summary -match 'fixture sensitive path'){throw ('Wrong local setup diagnosis: '+$case.Name)}
        Reset-DoAllTest;$script:DoAllSetupCase=$case.Name
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
        if($result.state -cne 'FAILED' -or $script:CafeDoAllBlocker -cne 'faceit_setup' -or $script:DoAllOrder.Count -or $script:LogfcInvocations){throw 'Remote setup reason contract changed.'}
    }
    Reset-DoAllTest;$script:DoAllAC=@('faceit_ac_unverified');$script:DoAllLoginReason='faceit_setup'
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count -or $script:LogfcInvocations -ne 1 -or
       $script:CafeDoAllBlocker -cne 'faceit_setup_login' -or $result.result.summary -notmatch 'could not start logFc'){throw 'Local login setup failure was not distinguished.'}
    Reset-DoAllTest
    $script:DoAllFaceitAllowed=$false
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -LocalDashboardRevision 19
    if($result.state -cne 'COMPLETED' -or $script:LogfcInvocations -ne 0 -or $result.result.steps[1].detail -notmatch 'disabled in this PC mode'){
        throw 'Internet Cafe mode must not use saved Home FACEIT credentials.'
    }
    [IO.File]::Delete($cache)

    # The same missing profile does not opt a private/Home caller into a skip.
    Reset-DoAllTest
    $script:DoAllWebsite=@(21)
    $result=Invoke-CafeWebDoAll -ProfileName FabMode
    if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count){throw 'Non-public Do All must retain FACEIT guard.'}

    $cache=Get-FaceitCredentialCacheFile -ProfileName FabMode
    [void][IO.Directory]::CreateDirectory($cache)
    Reset-DoAllTest
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
    if($result.state -cne 'FAILED' -or $result.result.steps[1].status -cne 'FAILED' -or $script:DoAllOrder.Count){
        throw 'An invalid credential path must not be treated as absent.'
    }
    [IO.Directory]::Delete($cache)
    [IO.Directory]::Delete($fixtureRepoDir)
    [IO.File]::WriteAllText($fixtureRepoDir,'inert wrong item type')
    Reset-DoAllTest
    $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
    if($result.state -cne 'FAILED' -or $script:DoAllOrder.Count){throw 'Malformed credential directory must not be treated as absent.'}
    [IO.File]::Delete($fixtureRepoDir)
    [void][IO.Directory]::CreateDirectory($fixtureRepoDir)

    foreach($candidate in @($cache,(Join-Path $fixtureRepoDir 'FabMode.json'))){
        [IO.File]::WriteAllText($candidate,'inert selected-profile bytes, never decrypt')
        Reset-DoAllTest
        $script:DoAllWebsite=@(21)
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
        if($result.state -cne 'FAILED' -or $script:CafeDoAllBlocker -cne 'faceit_wrong_account' -or $script:DoAllOrder.Count){
            throw 'A mismatched account with a saved local or cached repository credential must still stop.'
        }
        Reset-DoAllTest
        $script:DoAllAC=@('faceit_ac_unverified')
        $script:DoAllLoginReason='faceit_setup'
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
        if($result.state -cne 'FAILED' -or $script:LogfcInvocations -ne 1 -or $script:DoAllOrder.Count){
            throw 'A failed login with a saved selected-profile credential must not become a skip.'
        }
        Reset-DoAllTest
        $script:DoAllAC=@('ready','faceit_ac_not_connected')
        $result=Invoke-CafeWebDoAll -ProfileName FabMode -PublicWebRunner
        if($result.state -cne 'PARTIAL' -or ($script:DoAllOrder -join '|') -cne 'Apply Profile|Game Graphics'){
            throw 'A saved credential must retain the final Anti-Cheat guard.'
        }
        [IO.File]::Delete($candidate)
    }
}finally{
    # Delete only the GUID-named directory just created within the temp directory.
    $resolved=(Resolve-Path -LiteralPath $credentialFixture).Path
    if((Split-Path -Parent $resolved) -eq (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')){
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}

# Exercise actual local dashboard Do All entry separately: one no-cache
# verified revision, pending rejection and no remote authority.
$localDefs=@($ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-CafeDashboardDoAll'},$true))
if($localDefs.Count -ne 1){throw 'Local dashboard Do All entry missing.'}
$localFixture=New-Module -ArgumentList $localDefs[0].Extent.Text -ScriptBlock {
    param($definition)
    $script:CafeHomePlayV2=$false
    $script:pending=$false;$script:source='Backend';$script:revision=19;$script:calls=@();$script:seen=$null
    function Get-CafeWebPendingReason {param($ProfileName)if($script:pending){'pending'}}
    function Get-CafeWebActionSnapshot {param($ProfileName,[switch]$NoCache)
        if(-not $NoCache){throw 'Cached snapshot could be reused.'}
        $script:calls+=('snapshot|'+$ProfileName)
        @{Source=$script:source;Revision=$script:revision}
    }
    function Invoke-CafeWebDoAll {param($ProfileName,[int]$LocalDashboardRevision)
        $script:calls+=('doall|'+$ProfileName+'|'+$LocalDashboardRevision)
        @{state='COMPLETED'}
    }
    function Show-CafeProfileActionResult($Result){$script:seen=$Result.state}
    . ([scriptblock]::Create($definition))
}
& $localFixture {
    Invoke-CafeDashboardDoAll 'Provmode'
    if(($script:calls -join ',') -cne 'snapshot|Provmode,doall|Provmode|19' -or $script:seen -cne 'COMPLETED'){throw 'Local entry did not pin the selected profile.'}
    foreach($case in 'pending','mirror','invalid','remote'){
        $script:calls=@();$script:pending=$case -eq 'pending';$script:source=if($case -eq 'mirror'){'GitHubMirror'}else{'Backend'}
        $script:revision=if($case -eq 'invalid'){0}else{19};$script:CafeHomePlayV2=$case -eq 'remote'
        $blocked=$false;try{Invoke-CafeDashboardDoAll 'Provmode'}catch{$blocked=$true}
        if(-not $blocked -or @($script:calls|Where-Object {$_ -like 'doall|*'}).Count){throw "Local entry accepted $case"}
    }
}
$script:FaceitWaitRead=0
$script:FaceitLaunchCalls=0
$script:FaceitSleepSeconds=0
$script:FaceitStatuses=@(
    [pscustomobject]@{State='LOGGED_OUT';Reason='LOGIN_BUTTON';Detail='Sign in to FACEIT.'},
    [pscustomobject]@{State='LOGGED_IN';Reason='ACCOUNT_AND_CONNECTED';Detail='FACEIT is connected.'}
)
function Find-App { param([string[]]$Paths);$script:FaceitCandidatePaths=$Paths;return 'C:\Mock\faceitclient.exe' }
function Launch-App { param([string[]]$Paths,[string]$Name);$script:FaceitLaunchCalls++;$script:FaceitLaunchedPath=$Paths[0];$script:FaceitLaunchedName=$Name }
function Get-CafeFaceitAcLoginStatus { $status=$script:FaceitStatuses[$script:FaceitWaitRead];$script:FaceitWaitRead++;return $status }
function Start-Sleep { param([int]$Seconds);$script:FaceitSleepSeconds+=$Seconds }
$waitResult=& $script:OriginalCafeFaceitWait -TimeoutSeconds 600
if(-not $waitResult -or $script:FaceitWaitRead -ne 2 -or $script:FaceitLaunchCalls -ne 1 -or
   $script:FaceitLaunchedName -cne 'FACEIT Anti-Cheat' -or $script:FaceitLaunchedPath -cne 'C:\Mock\faceitclient.exe' -or
   $script:FaceitSleepSeconds -ne 2){
    throw 'The legacy FACEIT status helper must open the client once and wait for Connected.'
}

Add-Type -AssemblyName System.Windows.Forms
$logfcDefinition=$ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Start-FaceitLogfc'},$true)
Invoke-Expression $logfcDefinition[0].Extent.Text
$script:FaceitLogfcRunning=$false
$script:LogfcBrowserResults=@()
$script:LogfcCalls=New-Object 'System.Collections.Generic.List[string]'
function Get-FaceitAutomationSettings { @{WebsiteAutoLogin=$true;AntiCheatAutoLogin=$true} }
function Test-FaceitAutomationEnabled { $true }
function Get-FaceitExpectedAccount { param($ProfileName); if($ProfileName -ne 'BrileMode'){throw 'Wrong profile'}; 'FixtureBrile' }
function Get-ChromePath { 'fixture-chrome.exe' }
$script:FixtureLogfcRuntime=$PSCommandPath
function Get-FaceitPortableRuntimePath { $script:FixtureLogfcRuntime }
function Get-FaceitLoginHelperPath { 'fixture-helper.ahk' }
function Get-FaceitLoginStartUri { param($Purpose); 'https://www.faceit.com/en' }
function Start-Process { param($FilePath,$ArgumentList); $script:LogfcCalls.Add('Chrome') }
function Get-FaceitWebsiteSessionResult {
    param($Runtime,$Helper,$Chrome,$Excluded,$Expected,$WaitMs)
    if($Expected -ne 'FixtureBrile'){throw 'Wrong expected name'}
    $script:LogfcCalls.Add("Check:$WaitMs")
    $result=$script:LogfcBrowserResults[0]
    $script:LogfcBrowserResults=@($script:LogfcBrowserResults | Select-Object -Skip 1)
    return $result
}
function Get-FaceitCredentialRecord { param($ProfileName); $script:LogfcCalls.Add("Credentials:$ProfileName"); [pscustomobject]@{Login='fake';Password='fake'} }
function Invoke-FaceitCredentialTyping { param($Credential,$Purpose,$Stage,$LogfcChrome,$LogfcExcluded,[switch]$WebAction); if(-not $WebAction){throw 'Expected no dialogs'}; $script:LogfcCalls.Add('Submit'); $true }
function Start-FaceitAntiCheatForSelectedProfile {
    param($ProfileName,[switch]$FromLogfc,[switch]$WebAction,[ref]$LogfcDetail,[ref]$LogfcAntiCheatExit)
    if(-not $FromLogfc -or -not $WebAction){throw 'Expected web logFc mode'}
    $script:LogfcCalls.Add("AntiCheat:$ProfileName")
    if($script:LogfcAntiCheatExit -ceq 'throw'){throw 'Fixture AC exception'}
    if($script:LogfcAntiCheatExit -cne 'omit'){$LogfcAntiCheatExit.Value=$script:LogfcAntiCheatExit}
    return ($script:LogfcAntiCheatExit -is [int] -and $script:LogfcAntiCheatExit -eq 22)
}
foreach($fixture in @(
    @{Checks=@(0); State='COMPLETED'; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=24; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=21; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=-1; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=-2; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=0; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=99; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit='22'; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit=$null; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit='omit'; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(0); State='FAILED'; AcExit='throw'; Calls='Chrome,Check:4500,AntiCheat:BrileMode'},
    @{Checks=@(-1); State='FAILED'; Calls='Chrome,Check:4500'},
    @{Checks=@(-2); State='FAILED'; Calls='Chrome,Check:4500'},
    @{Checks=@(20,0); State='COMPLETED'; Calls='Chrome,Check:4500,Credentials:BrileMode,Submit,Check:90000,AntiCheat:BrileMode'},
    @{Checks=@(21); State='FAILED'; Calls='Chrome,Check:4500'},
    @{Checks=@(20,20); State='FAILED'; Calls='Chrome,Check:4500,Credentials:BrileMode,Submit,Check:90000'}
)){
    $script:LogfcBrowserResults=$fixture.Checks
    $script:LogfcCalls.Clear()
    $proof=$null
    $script:DoAllSteamUserId=123456;$script:DoAllCs2=$false;$script:LogfcAntiCheatExit=if($fixture.ContainsKey('AcExit')){$fixture.AcExit}else{22};$reason=''
    $outcome=Start-FaceitLogfc -ProfileName 'BrileMode' -WebAction -DoAllReason ([ref]$reason) -DoAllWebsiteProof ([ref]$proof) -DoAllSteamUserId 123456
    if($fixture.ContainsKey('AcExit') -and $fixture.AcExit -eq 21 -and $reason -cne 'faceit_wrong_account'){throw 'Actual logFc lost explicit AC wrong-account.'}
    if($fixture.Checks[-1] -eq 0 -and ($script:LogfcAntiCheatExit -isnot [int] -or $script:LogfcAntiCheatExit -notin @(16,17,20,21,22,23,24)) -and $outcome.result.data.executionOutcomeKnown){throw 'Unknown AC outcome reported as known.'}
    if(($fixture.Checks[-1] -eq 0) -ne [bool](Test-CafeDoAllWebsiteProof @{Profile='BrileMode';Expected='FixtureBrile';Steam=123456L} $proof)){throw 'Producer issued wrong same-run website proof.'}
    if($outcome.state -cne $fixture.State -or ($script:LogfcCalls -join ',') -cne $fixture.Calls){
        throw ('Unexpected web logFc result: '+$outcome.state+' '+($script:LogfcCalls -join ','))
    }
}
'Web profile action checks passed: Do All, profile actions, and shared logFc account verification, ordered sign-in, and mismatch/timeout stops.'
$resolvedTarget=(Resolve-Path -LiteralPath $script:TargetRoot).Path
$testTemp=(Resolve-Path -LiteralPath $env:TEMP).Path.TrimEnd('\')+'\'
if(-not $resolvedTarget.StartsWith($testTemp,[StringComparison]::OrdinalIgnoreCase) -or $resolvedTarget -ieq $testTemp.TrimEnd('\')){throw 'Refusing non-fixture cleanup.'}
Remove-Item -LiteralPath $resolvedTarget -Recurse -Force
