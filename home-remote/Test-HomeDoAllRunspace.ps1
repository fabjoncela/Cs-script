$ErrorActionPreference='Stop'
$parseErrors=$null
$agentPath=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$agent=[Management.Automation.Language.Parser]::ParseFile($agentPath,[ref]$null,[ref]$parseErrors)
if($parseErrors){throw 'Home Agent did not parse.'}
$definitions=foreach($name in @('Test-HomeAdvancedJob','Test-HomeV2JobFields','Test-HomeAgentDispatchAllowed','Start-HomeAdvancedAction','Invoke-HomeAgentWork')){
    $fn=$agent.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw ('Missing worker helper '+$name)}
    $fn.Extent.Text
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
function Test-Path([string]$LiteralPath,[string]$PathType) { return $true }
function Read-HomeConfig {
    @{Origin='https://home.test.ts.net';Token='not-a-token';Launcher='C:\fixture\Cafe.bat';Allowed=@('do-all')}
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
        if($Body.stage -ne 0 -or $Body.id -cne ('Z'*43)){throw 'Wrong initial Do All progress.'}
        $stageFile=[string]$start.EnvironmentVariables['CAFE_HOME_DO_ALL_STAGE']
        if([IO.Path]::GetDirectoryName($stageFile) -cne [IO.Path]::GetDirectoryName($configPath) -or
           [IO.Path]::GetFileName($stageFile) -cnotmatch '^do-all-[a-f0-9]{32}\.stage$'){
            throw 'Wrong progress path.'
        }
        # Always stop before Process.Start; no local app or worker is launched.
        return @{stop=$true}
    }
    if($Route -eq '/device/v2/result'){
        $fixture.ResultPosts++
        $fixture.Status=$Body.result
        if($Body.id -cne ('Z'*43) -or $Body.result -isnot [string]){throw 'Wrong result ID or payload type.'}
        $state.Quitting=$true
        return @{ok=$true}
    }
    throw 'Unexpected fixture endpoint.'
}
'@
$newline=[Environment]::NewLine
$wire=$entry+$newline+($definitions -join $newline)+$newline+'Invoke-HomeAgentWork $state $signal'
foreach($case in @(@{Path='C:\fixture\Device.json';Result='skipped';Progress=1},
                     @{Path='Device.json';Result='failed';Progress=0})){
    $runspace=[RunspaceFactory]::CreateRunspace()
    $runspace.Open()
    $worker=[PowerShell]::Create()
    $worker.Runspace=$runspace
    $signal=[Threading.AutoResetEvent]::new($false)
    try{
        $state=@{Paused=$false;Quitting=$false;Ready=$false;AdvancedBusy=$false}
        $fixture=@{ProgressPosts=0;ResultPosts=0;PollCount=0;Status=$null;DiagnosticStep=$null}
        $locals=@{actionsBasic=@();actionsAdvanced=@('do-all');configPath=$case.Path;psExe='not-a-real-executable.exe'}
        $null=$worker.AddScript($wire).AddArgument($locals).AddArgument($state).AddArgument($signal).AddArgument($fixture).Invoke()
        if($worker.HadErrors -or $state.AdvancedBusy -or $fixture.ResultPosts -ne 1 -or
           $fixture.ProgressPosts -ne $case.Progress -or $fixture.Status -cne $case.Result){
            throw ('Invalid Do All terminal result in a fresh worker: '+(ConvertTo-Json -InputObject $fixture -Compress))
        }
    }finally{
        $signal.Dispose()
        $worker.Dispose()
        $runspace.Dispose()
    }
}
'Fresh tray runspace sent terminal results for Do All Stop before launch and invalid preflight.'
