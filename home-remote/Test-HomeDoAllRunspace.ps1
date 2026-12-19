$ErrorActionPreference='Stop'
$parseErrors=$null
$agentPath=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$agent=[Management.Automation.Language.Parser]::ParseFile($agentPath,[ref]$null,[ref]$parseErrors)
if($parseErrors){throw 'Home Agent did not parse.'}
$definitions=foreach($name in @('Test-HomeAdvancedJob','Test-HomeV2JobFields','Test-HomeAgentDispatchAllowed','Start-HomeAdvancedAction','Read-HomeDoAllDetail','Invoke-HomeAgentWork')){
    $fn=$agent.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw ('Missing worker helper '+$name)}
    $definition=$fn.Extent.Text
    # Keep the fixture usable in PowerShell on Linux; Windows runs the exact worker.
    if($name -eq 'Start-HomeAdvancedAction' -and $env:OS -ne 'Windows_NT'){
        $definition=$definition.Replace('-NoProfile -STA -EncodedCommand','-NoProfile -EncodedCommand')
    }
    $definition
}
# Deliberately mirror the production worker: a fresh runspace gets only fixed
# locals, including configPath but not $root from the parent tray scope.
$entry=@'
param($locals,$state,$signal,$fixture)
$ErrorActionPreference='Stop'
foreach($key in $locals.Keys){Set-Variable -Name $key -Value $locals[$key]}
function Test-HomeRemoteLauncherPath([string]$Path,[switch]$Advanced,[switch]$DoAll) { return $true }
function Test-HomeMode { return $true }
function Test-HomeUnlockedDesktop { return $true }
function Test-HomeAgentCS2Session { return $false }
function Test-Path([string]$LiteralPath,[string]$PathType) { return ($LiteralPath -notlike '*.stage' -or [IO.File]::Exists($LiteralPath)) }
function Read-HomeConfig {
    @{Origin='https://home.test.ts.net';Token='not-a-token';Launcher=$fixture.Launcher;Allowed=@('do-all')}
}
function Invoke-HomeAgentPoll {
    if($state.Quitting){return @{Version=2;Answer=@{};Allowed=@()}}
    if($fixture.PollCount -ge 1){$state.Quitting=$true;return @{Version=2;Answer=@{};Allowed=@()}}
    $fixture.PollCount++
    $job=@{id='Z'*43;action='do-all';profile='FabMode';revision=17}
    return @{Version=2;Answer=@{job=$job};Allowed=@('do-all')}
}
function ConvertTo-HomeWakeSummary {}
function Write-HomeRemoteLog {}
function Set-CafeHomeAgentError($State,$Action,$Step,$Result,$ElapsedMs) {
    $fixture.DiagnosticStep=$Step
    $signal.Set() | Out-Null
}
function Call-Home($Origin,$Token,$Route,$Body) {
    if($Route -eq '/device/v2/do-all-progress'){
        $fixture.ProgressPosts++
        if($Body.id -cne ('Z'*43) -or ($fixture.ProgressPosts -eq 1 -and $Body.stage -ne 0)){
            throw 'Wrong Do All progress.'
        }
        $stageFile=[string]$start.EnvironmentVariables['CAFE_HOME_DO_ALL_STAGE']
        if([IO.Path]::GetDirectoryName($stageFile) -cne [IO.Path]::GetDirectoryName($configPath) -or
           [IO.Path]::GetFileName($stageFile) -cnotmatch '^do-all-[a-f0-9]{32}\.stage$'){
            throw 'Wrong progress path.'
        }
        if($fixture.ProgressPosts -gt 1){
            if($Body.ContainsKey('detail')){$fixture.Detail=$Body.detail}
            return [pscustomobject]@{stop=$false}
        }
        if(-not $fixture.RunChild){return @{stop=$true}}
        $response=[pscustomobject]@{stop=$false;do_all_reason_v1=[bool]$fixture.AdvertiseReason}
        if($fixture.DetailCapability){$response | Add-Member -NotePropertyName do_all_detail_v1 -NotePropertyValue $fixture.DetailCapability}
        return $response
    }
    if($Route -eq '/device/v2/result'){
        $fixture.ResultPosts++
        $fixture.Status=$Body.result
        $fixture.Reason=$Body['reason']
        if($Body.id -cne ('Z'*43) -or $Body.result -isnot [string]){throw 'Wrong result ID or payload type.'}
        $state.Quitting=$true
        return @{ok=$true}
    }
    throw 'Unexpected fixture endpoint.'
}
'@
$newline=[Environment]::NewLine
$wire=$entry+$newline+($definitions -join $newline)+$newline+'Invoke-HomeAgentWork $state $signal'
$testRoot=Join-Path ([IO.Path]::GetTempPath()) ('CafeDoAllTest-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($testRoot)
$dummyLauncher=Join-Path $testRoot 'CafeFixture.bat'
$realPs=Join-Path $PSHOME $(if($PSVersionTable.PSEdition -eq 'Desktop'){'powershell.exe'}elseif($env:OS -eq 'Windows_NT'){'pwsh.exe'}else{'pwsh'})
try{
foreach($case in @(
    @{Path=(Join-Path $testRoot 'Device.json');Result='skipped';MinProgress=1;Code=$null;Capability=$false;Reason=$null},
    @{Path='Device.json';Result='failed';MinProgress=0;Code=$null;Capability=$false;Reason=$null},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=1;Code=42;Capability=$true;Reason='faceit_wrong_account'},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=1;Code=42;Capability=$false;Reason=$null},
    @{Path=(Join-Path $testRoot 'Device.json');Result='partial';MinProgress=1;Code=54;Capability=$true;Reason='faceit_ac_not_connected'},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=2;Code=42;DetailCapability=$true;ChildDetail='steam_ready_after_launch';Detail='steam_ready_after_launch'},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=2;Code=42;ChildDetail='steam_ready_after_launch'},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=2;Code=42;DetailCapability='true';ChildDetail='steam_ready_after_launch'},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=2;Code=42;DetailCapability=$true;ChildDetail='waiting_faceit_ac'},
    @{Path=(Join-Path $testRoot 'Device.json');Result='failed';MinProgress=2;Code=42;DetailCapability=$true;ChildStage=1;ChildDetail='waiting_faceit_ac';Detail='waiting_faceit_ac'}
)){
    if($case.Code){
        $lines=@('@echo off','# CAFE_HOME_REMOTE_PLAY_V2','# POWERSHELL_GUI')
        if($case.ChildDetail){
            $lines+=('if ($env:CAFE_HOME_DO_ALL_DETAIL_V1 -eq "1") { [IO.File]::WriteAllText($env:CAFE_HOME_DO_ALL_STAGE+".detail","'+$case.ChildDetail+'") }')
            if($case.ChildStage){$lines+=('[IO.File]::WriteAllText($env:CAFE_HOME_DO_ALL_STAGE,"'+$case.ChildStage+'")')}
            $lines+='Start-Sleep -Milliseconds 1800'
        }
        $lines+=('exit '+$case.Code)
        [IO.File]::WriteAllText($dummyLauncher,($lines -join [Environment]::NewLine))
    }
    $runspace=[RunspaceFactory]::CreateRunspace()
    $runspace.Open()
    $worker=[PowerShell]::Create()
    $worker.Runspace=$runspace
    $signal=[Threading.AutoResetEvent]::new($false)
    try{
        $state=@{Paused=$false;Quitting=$false;Ready=$false;AdvancedBusy=$false}
        $fixture=@{ProgressPosts=0;ResultPosts=0;PollCount=0;Status=$null;DiagnosticStep=$null;Reason=$null
                   Launcher=$dummyLauncher;RunChild=[bool]$case.Code;AdvertiseReason=$case.Capability;DetailCapability=$case.DetailCapability;Detail=$null}
        $exe=if($case.Code){$realPs}else{'not-a-real-executable.exe'}
        $locals=@{actionsBasic=@();actionsAdvanced=@('do-all');configPath=$case.Path;psExe=$exe}
        $null=$worker.AddScript($wire).AddArgument($locals).AddArgument($state).AddArgument($signal).AddArgument($fixture).Invoke()
        if($worker.HadErrors -or $state.AdvancedBusy -or $fixture.ResultPosts -ne 1 -or
           $fixture.ProgressPosts -lt $case.MinProgress -or $fixture.Status -cne $case.Result -or $fixture.Reason -cne $case.Reason -or $fixture.Detail -cne $case.Detail){
            throw ('Invalid Do All terminal result in a fresh worker: '+(ConvertTo-Json -InputObject $fixture -Compress))
        }
    }finally{
        $signal.Dispose()
        $worker.Dispose()
        $runspace.Dispose()
    }
}
}finally{
    [IO.File]::Delete($dummyLauncher)
    [IO.Directory]::Delete($testRoot)
}
'Fresh tray runspace sent terminal results and used fixed Do All reasons only on compatible servers.'
