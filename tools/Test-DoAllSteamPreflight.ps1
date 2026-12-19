# Safe fixtures; the production Steam process starter is shadowed.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=[IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'cafe.bat'))
$code=($source -split '(?m)^# POWERSHELL_GUI\r?\n',2)[1]
$tt=$null;$ee=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$tt,[ref]$ee)
if($ee.Count){throw 'Launcher syntax invalid.'}
$fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Wait-CafeDoAllSteamSession'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$fixture=Join-Path $env:TEMP ('CafeSteamFixture-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $fixture
$script:SteamFixture=Join-Path $fixture 'steam.exe'
[IO.File]::WriteAllText($script:SteamFixture,'fixture only, never executed')
function Confirm-CafeHomePlayLocalGate {}
function Test-CafeHomePlayConfiguration {$script:LaunchAllowed}
function Test-CafeHomeUnlockedDesktop {$true}
function Test-CafeHomeCS2Session {$script:Scenario -ceq 'game-active'}
function Get-CafeDoAllSteamClientState {$script:ClientState}
function Get-CafeWebActiveSteamUserId {$script:ActiveUser}
function Get-SteamExecutable {if($script:Scenario -cne 'missing'){$script:SteamFixture}}
function Write-CafeWebProgress {}
function Write-CafeHomeDoAllDetail([string]$Detail) {$script:DetailTrace+=@($Detail)}
function Start-Process {
    [CmdletBinding()]
    param($FilePath)
    if($FilePath -cne $script:SteamFixture){throw 'Unexpected executable.'}
    $script:Starts++
    if($script:Scenario -ceq 'launch-failure'){throw 'Fixture process launch error.'}
    $script:ClientState='running'
    $script:ActiveUser=21L
}
try{
    foreach($row in @(
        @('already-running','running',21L,$true,$false,'ready',0),
        @('cold-with-stale-id','closed',999L,$true,$false,'ready',1),
        @('paired-cold','closed',0L,$true,$true,'ready',1),
        @('manual-only','closed',999L,$false,$true,'open-not-allowed',0),
        @('other-window-session','other-session',999L,$true,$false,'other-session',0),
        @('waiting-sign-in','running',0L,$true,$false,'waiting-for-sign-in',0),
        @('game-active','closed',0L,$true,$true,'cs2',0),
        @('missing','closed',0L,$true,$false,'not-installed',0),
        @('launch-failure','closed',0L,$true,$false,'launch-unconfirmed',1)
    )){
        $script:Scenario=$row[0];$script:ClientState=$row[1];$script:ActiveUser=$row[2]
        $script:LaunchAllowed=$row[3];$script:CafeHomePlayV2=$row[4];$script:Starts=0;$script:DetailTrace=@()
        $result=Wait-CafeDoAllSteamSession -TimeoutSeconds 1
        if($result.Status -cne $row[5] -or $script:Starts -ne $row[6]){
            throw "Steam preflight failed $($row[0]): $($result.Status), $script:Starts starts."
        }
        if($row[5] -ceq 'ready' -and $result.UserId -ne 21L){throw 'Stale Steam user was accepted.'}
        $expectedDetail=switch -CaseSensitive ($row[0]){
            'already-running' {'steam_already_running'}
            'cold-with-stale-id' {'opening_steam,steam_started,steam_ready_after_launch'}
            'paired-cold' {'opening_steam,steam_started,steam_ready_after_launch'}
            'launch-failure' {'opening_steam'}
            default {''}
        }
        if(($script:DetailTrace -join ',') -cne $expectedDetail){throw ('Unexpected Steam detail: '+$row[0])}

    }
    $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Write-CafeHomeDoAllOutcome'},$true)
    . ([scriptblock]::Create($fn.Extent.Text))
    $script:CafeHomeDoAllStage=Join-Path $fixture 'fixture.stage'
    $script:CafeHomeDoAllOutcomesV1=$false
    $outcomeFile=$script:CafeHomeDoAllStage+'.outcome'
    try{
        Write-CafeHomeDoAllOutcome 1
        if([IO.File]::Exists($outcomeFile)){throw 'An old backend received unnegotiated outcome evidence.'}
        $script:CafeHomeDoAllOutcomesV1=$true
        Write-CafeHomeDoAllOutcome 0
        Write-CafeHomeDoAllOutcome 1
        Write-CafeHomeDoAllOutcome 8
        if([IO.File]::ReadAllText($outcomeFile) -cne '1'){throw 'Atomic outcome evidence replacement or bounds failed.'}
    }finally{
        if([IO.File]::Exists($outcomeFile)){[IO.File]::Delete($outcomeFile)}
        if([IO.File]::Exists($outcomeFile+'.tmp')){[IO.File]::Delete($outcomeFile+'.tmp')}
    }
    'Do All Steam preflight and bounded outcome fixtures passed (no actual launch or credential entry).'
}finally{
    Remove-Item -LiteralPath $script:SteamFixture -Force
    Remove-Item -LiteralPath $fixture -Force
}
