#Requires -Version 5.1
# Route-only acceptance. This never launches the app or reads credentials.
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $repo 'cafe.bat'))
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'Missing launcher script.'}
$errors=$null
$source=$lines[($marker+1)..($lines.Length-1)] -join "`n"
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$errors)
if($errors.Count){throw 'Launcher did not parse.'}
$tile=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $n.Name -ceq 'Start-CafeFaceitAntiCheatTile'},$true)
if(-not $tile -or $source -notmatch '(?s)New-Tile "FACEIT Anti-Cheat" 2 \{\s*Start-CafeFaceitAntiCheatTile\s*\}'){
    throw 'Tools & Apps button is not bound to the corrected route.'
}
. ([scriptblock]::Create($tile.Extent.Text))
$script:GamingProfiles=[ordered]@{FixtureProfile=@{}}
$script:SelectedProfile='FixtureProfile'
function Test-FaceitAutomationEnabled {return $script:enabled}
function Get-FaceitAutomationSettings {return @{WebsiteAutoLogin=$script:web;AntiCheatAutoLogin=$script:ac}}
function Start-FaceitLogfc([string]$ProfileName) {$script:path='both';$script:chosen=$ProfileName}
function Start-FaceitAntiCheatForSelectedProfile([string]$ProfileName) {$script:path='direct';$script:chosen=$ProfileName}
foreach($case in @(
    @($true,$true,$true,$false,'FixtureProfile','both'),
    @($true,$false,$true,$false,'FixtureProfile','direct'),
    @($true,$true,$false,$false,'FixtureProfile','direct'),
    @($false,$true,$true,$false,'FixtureProfile','direct'),
    @($true,$true,$true,$true,'FixtureProfile','none'),
    @($true,$true,$true,$false,'Unknown','direct')
)){
    $script:enabled=$case[0];$script:web=$case[1];$script:ac=$case[2]
    $script:FaceitLogfcRunning=$case[3];$script:SelectedProfile=$case[4]
    $script:path='none';$script:chosen=''
    Start-CafeFaceitAntiCheatTile
    if($script:path -cne $case[5] -or ($script:path -cne 'none' -and $script:chosen -cne $case[4])){
        throw ('FACEIT tile used incorrect route: '+$script:path)
    }
}
'PASS: desktop FACEIT tile selects browser-first sign-in only with both opt-ins.'
