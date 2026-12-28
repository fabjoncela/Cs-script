# Isolated normal (not signed-managed) sign-in handoff. No scheduler, network,
# real tray, credentials, app launch, or Windows user settings are touched.
$ErrorActionPreference='Stop'
$agent=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$tokens=$null;$errors=$null
$agentAst=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join "`n")}
foreach($name in @('Get-HomeAgentArguments','Get-HomeStagedAgentArguments','Get-HomeAgentTaskIdentity',
                   'Get-HomeAgentTaskDigest','Test-HomeAgentPackagePin','Save-HomeAgentStagedPackage',
                   'Start-HomeAgent','Get-HomeAgentStartWaitingText','Test-HomeSettingsManagedLifecycle')){
    $fn=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name
    },$true)
    if(-not $fn){throw "Missing sign-in handoff helper: $name"}
    . ([scriptblock]::Create($fn.Extent.Text))
}
function Assert-Handoff($actual,$expected,$case) {
    if($actual -cne $expected){throw "$($case): expected <$expected>, got <$actual>"}
}
function Test-HomeMode {$true}
$script:fixtureManaged=$false
function Test-HomeManagedEnrollmentGuard{return $script:fixtureManaged}
function Read-HomeAgentSnapshot {if($script:activeRun){return @{pid=123}}}
function Get-HomeStartupAccount {return @{Name='fixture';Sid='cafe-handoff-fixture-'+$PID}}
function Enter-HomeOwnerAgentMutex([string]$OwnerSid) {
    if($script:ownerBusy){return}
    return [Threading.Mutex]::new($true)
}
function Test-HomeStartupTaskOwner($TaskUser,$Account) {return ($TaskUser -ceq $Account.Name)}
function Test-HomeLegacyAgentInSession([string]$Arguments,$Account) {return $script:legacyRunning}
function Test-HomeAgentCS2Session {return $script:gameRunning}
function Get-ScheduledTask {
    [CmdletBinding()]param([string]$TaskName,[string]$TaskPath)
    return $script:task
}
function New-ScheduledTaskAction([string]$Execute,[string]$Argument) {
    return [pscustomobject]@{Execute=$Execute;Arguments=$Argument}
}
function Set-ScheduledTask {
    [CmdletBinding()]param([string]$TaskName,[string]$TaskPath,$Action)
    $script:setCalls++
    if($script:failTask){throw 'fixture scheduler failure'}
    if(-not $script:task){throw 'fixture scheduler had no task'}
    $script:task.Actions=@($Action)
}
function Start-Process {
    [CmdletBinding()]param([string]$FilePath,[string]$ArgumentList,[string]$WindowStyle)
    $script:launchCalls++
    if($script:failLaunch){throw 'fixture process creation failure'}
    $script:launchArgs=$ArgumentList
}
function Invoke-FixtureBootstrap([string]$Arguments,[int]$Exit,[string]$Observed) {
    [IO.File]::WriteAllText($env:CAFE_HANDOFF_LOG,'')
    $executable=if($PSVersionTable.PSEdition -eq 'Desktop'){'powershell.exe'}elseif($env:OS -eq 'Windows_NT'){'pwsh.exe'}else{'pwsh'}
    # An expected child failure must not become GitHub Actions' step exit code.
    $previousNativeExit=Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
    $previousNativeCode=if($previousNativeExit){$previousNativeExit.Value}
    try{
        & (Join-Path $PSHOME $executable) -NoProfile -EncodedCommand ($Arguments -split ' ')[-1]
        Assert-Handoff $LASTEXITCODE $Exit 'pinned bootstrap exit'
    }finally{
        if($previousNativeExit){$global:LASTEXITCODE=$previousNativeCode}
        else{Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue}
    }
    Assert-Handoff ([IO.File]::ReadAllText($env:CAFE_HANDOFF_LOG)) $Observed 'pinned bootstrap execution'
}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('cafe-home-handoff-'+[guid]::NewGuid().ToString('N'))
$savedLocal=$env:LOCALAPPDATA
$savedLog=$env:CAFE_HANDOFF_LOG
try{
    $env:LOCALAPPDATA=$temp
    $env:CAFE_HANDOFF_LOG=Join-Path $temp 'fixture.log'
    $root=Join-Path $temp 'CafeLauncher/HomeRemote'
    $configPath=Join-Path $root 'Device.json'
    $runName='CafeLauncherHomeRemote'
    $psExe='fixture-powershell'
    $script:setCalls=0
    $script:launchCalls=0
    $script:failTask=$false
    $script:failLaunch=$false
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    [IO.File]::WriteAllText($configPath,'fixture pairing and permissions')
    $flat=Join-Path $root 'HomeRemote.ps1'
    $oldBody='param($Mode,$PackageHash); [IO.File]::AppendAllText($env:CAFE_HANDOFF_LOG,"old")'
    [IO.File]::WriteAllText($flat,$oldBody)
    $old=(Get-FileHash -LiteralPath $flat).Hash.ToLowerInvariant()
    $oldArgs=Get-HomeAgentArguments $old -Legacy
    $script:task=@{Actions=@(New-ScheduledTaskAction $psExe $oldArgs);Principal=@{UserId='fixture'};Triggers=@('keep-me')}
    Invoke-FixtureBootstrap $oldArgs 0 'old'

    # Model the launcher's verified stage path. Legacy task still boots the
    # exact old bytes if the user signs out before activating the candidate.
    $candidate=Join-Path $temp 'verified.download'
    $newBody='param($Mode,$PackageHash); [IO.File]::AppendAllText($env:CAFE_HANDOFF_LOG,"new")'
    [IO.File]::WriteAllText($candidate,$newBody)
    # Reproduce the pre-fix failure by overwriting the flat path under
    # the old task: the guard refuses to run, leaving no agent at sign-in.
    [IO.File]::WriteAllText($flat,$newBody)
    Invoke-FixtureBootstrap $oldArgs 1 ''
    [IO.File]::WriteAllText($flat,$oldBody)
    $PackageHash=(Get-FileHash -LiteralPath $candidate).Hash.ToLowerInvariant()
    Save-HomeAgentStagedPackage $candidate $PackageHash
    $new=Join-Path $root ('HomeRemote-'+$PackageHash+'.ps1')
    Assert-Handoff ([IO.File]::ReadAllText($flat)) $oldBody 'legacy path left unchanged during stage'
    Invoke-FixtureBootstrap $oldArgs 0 'old'

    $script:fixtureManaged=$true
    Assert-Handoff (Start-HomeAgent -EnableSignIn) 'managed_requires_verified_start' 'managed enrollment refuses legacy handoff'
    $script:fixtureManaged=$false
    $script:activeRun=$true
    Assert-Handoff (Start-HomeAgent -EnableSignIn) 'agent_running' 'active agent gate'
    $script:activeRun=$false
    $script:ownerBusy=$true
    Assert-Handoff (Start-HomeAgent -EnableSignIn) 'agent_running' 'owner gate in another session'
    Assert-Handoff $script:setCalls 0 'owner gate preserves startup settings'
    Assert-Handoff $script:launchCalls 0 'owner gate avoids a second launch'
    $script:ownerBusy=$false
    $script:legacyRunning=$true
    Assert-Handoff (Start-HomeAgent -EnableSignIn) 'agent_running' 'legacy agent without a snapshot'
    $script:legacyRunning=$false
    $script:gameRunning=$true
    Assert-Handoff (Start-HomeAgent -EnableSignIn) 'cs2_running' 'CS2 gate'
    # Exercise the real status refresh without opening a dialog or starting a worker.
    $ui=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$refreshHomeStatus'
    },$true)
    if(-not $ui){throw 'Missing Home status refresh.'}
    $fixtureRefresh=& ([scriptblock]::Create($ui.Right.Extent.Text))
    $startWait=[pscustomobject]@{WaitingForGame=$true}
    $startAgent=[pscustomobject]@{Text='';Enabled=$true;Tag=[long]0}
    $saveAllowed=[pscustomobject]@{Enabled=$false}
    $install=[pscustomobject]@{Enabled=$false}
    $powerHistory=[pscustomobject]@{Text=''}
    $updateStatus=[pscustomobject]@{Text=''}
    $localStatus=[pscustomobject]@{Text=''}
    function Format-HomeWakeSummary {return 'not reported'}
    & $fixtureRefresh
    Assert-Handoff $startAgent.Text 'Waiting for CS2' 'visible block label'
    Assert-Handoff $startAgent.Enabled $false 'no repeat click while playing'
    Assert-Handoff $updateStatus.Text 'Waiting for CS2 to close. Your agent has not been switched.' 'reason stays beside button'
    $script:gameRunning=$false
    & $fixtureRefresh
    Assert-Handoff $startAgent.Text 'Start agent' 'start restored after CS2'
    Assert-Handoff $startAgent.Enabled $true 'retry enabled after exit'
    Assert-Handoff $updateStatus.Text 'CS2 is closed. Click Start agent to finish the update.' 'retry instruction'

    $script:gameRunning=$false
    Assert-Handoff $script:setCalls 0 'no startup changes while busy'
    Assert-Handoff $script:launchCalls 0 'no duplicate launch while busy'
    $script:task.Actions[0].Arguments=$oldArgs+' unrelated'
    $unrecognized=$false
    try{Start-HomeAgent -EnableSignIn}catch{$unrecognized=$true}
    Assert-Handoff $unrecognized $true 'unrecognized task rejected'
    Assert-Handoff $script:task.Actions[0].Arguments ($oldArgs+' unrelated') 'unrecognized task left alone'
    $script:task.Actions[0].Arguments=$oldArgs

    $script:failTask=$true
    $failed=$false
    try{Start-HomeAgent -EnableSignIn}catch{$failed=$true}
    Assert-Handoff $failed $true 'fixture scheduler outage'
    Assert-Handoff $script:task.Actions[0].Arguments $oldArgs 'old task preserved on registration failure'
    Assert-Handoff $script:launchCalls 0 'no launch after failed task change'
    $script:failTask=$false
    $script:failLaunch=$true
    $failed=$false
    try{Start-HomeAgent -EnableSignIn}catch{$failed=$true}
    Assert-Handoff $failed $true 'fixture launch failure'
    Assert-Handoff $script:task.Actions[0].Arguments $oldArgs 'old task restored on launch failure'
    $script:failLaunch=$false
    Assert-Handoff (Start-HomeAgent -EnableSignIn) 'started' 'retry successfully activates candidate'
    $newArgs=$script:task.Actions[0].Arguments
    $pins=Get-HomeAgentTaskIdentity $newArgs
    Assert-Handoff $pins.Digest $PackageHash 'new task pins new bytes'
    Assert-Handoff $pins.Previous $old 'new task retains pinned fallback'
    Assert-Handoff ($script:task.Triggers -join ',') 'keep-me' 'sign-in schedule was untouched'
    Assert-Handoff $script:launchArgs $newArgs 'manual Start and sign-in use the same verifier'
    Invoke-FixtureBootstrap $newArgs 0 'new'
    [IO.File]::WriteAllText($new,'throw "must never run"')
    Invoke-FixtureBootstrap $newArgs 0 'old'
    Save-HomeAgentStagedPackage $candidate $PackageHash
    Invoke-FixtureBootstrap $newArgs 0 'new'
    $throws='param($Mode,$PackageHash); throw "fixture startup exception"'
    [IO.File]::WriteAllText($candidate,$throws)
    $bad=(Get-FileHash -LiteralPath $candidate).Hash.ToLowerInvariant()
    Save-HomeAgentStagedPackage $candidate $bad
    Invoke-FixtureBootstrap (Get-HomeStagedAgentArguments $bad $old) 0 'old'
    [IO.File]::WriteAllText((Join-Path $root ('HomeRemote-'+$old+'.ps1')),'throw "must not run"')
    Invoke-FixtureBootstrap (Get-HomeStagedAgentArguments $bad $old) 1 ''
    Assert-Handoff ([IO.File]::ReadAllText($configPath)) 'fixture pairing and permissions' 'pairing unchanged'
    'Normal Home Agent sign-in handoff fixture passed.'
}finally{
    $env:LOCALAPPDATA=$savedLocal
    $env:CAFE_HANDOFF_LOG=$savedLog
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
