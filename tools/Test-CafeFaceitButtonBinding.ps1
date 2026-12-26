#Requires -Version 5.1
# Entry-point binding fixture only; no application start, login, or credentials.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'Missing Cafe PowerShell marker.'}
$tokens=$null
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput(($lines[($marker+1)..($lines.Length-1)] -join "`n"),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Cafe PowerShell did not parse.'}
foreach($name in @('Start-FaceitAntiCheatForSelectedProfile','Invoke-FaceitProfileLogin')){
    $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw ('Fixture could not load '+$name)}
    . ([scriptblock]::Create($fn.Extent.Text))
}
$script:SelectedProfile='FixtureProfile'
$script:GamingProfiles=[ordered]@{FixtureProfile=@{}}
$script:FaceitLogfcRunning=$false
$script:acAuto=$true
$script:launches=0
$script:typing=@()
function Get-FaceitAutomationSettings { @{AntiCheatAutoLogin=$script:acAuto;WebsiteAutoLogin=$false} }
function Test-FaceitAutomationEnabled { $true }
function Get-FaceitExpectedAccount {param($ProfileName) 'fixture'}
function Find-App {param($Paths) 'fixture:faceitclient.exe'}
function Start-Process {
    param($FilePath)
    if($FilePath -cne 'fixture:faceitclient.exe'){throw 'Unexpected start target.'}
    $script:launches++
}
function Write-Log { throw 'Unexpected logged failure.' }
function Invoke-FaceitCredentialTyping {
    param([string]$Purpose,[ref]$Stage,[string]$AntiCheatPath,[string]$ExpectedAccount,[switch]$WebAction,[ref]$LogfcDetail,[ref]$LogfcAntiCheatExit)
    if($Purpose -cne 'anticheat' -or $AntiCheatPath -cne 'fixture:faceitclient.exe' -or
       $ExpectedAccount -cne 'fixture' -or $Stage.Value -cne 'load_credential'){throw 'Unexpected sign-in parameters.'}
    $script:typing+=@(@{HasDetail=$PSBoundParameters.ContainsKey('LogfcDetail');Web=[bool]$WebAction})
    if($LogfcDetail){$LogfcDetail.Value='fixture result'}
    if($LogfcAntiCheatExit){$LogfcAntiCheatExit.Value=22}
    return $true
}
# The Tools & Apps tile calls this without any reference argument.
Start-FaceitAntiCheatForSelectedProfile
if($script:launches -ne 1 -or $script:typing.Count -ne 1 -or $script:typing[0].HasDetail -or $script:typing[0].Web){
    throw 'Desktop FACEIT button did not continue without a detail reference.'
}
$note='not written';$acExit=$null
$result=Start-FaceitAntiCheatForSelectedProfile -FromLogfc -WebAction -LogfcDetail ([ref]$note) -LogfcAntiCheatExit ([ref]$acExit)
if(-not $result -or $acExit -isnot [int] -or $acExit -ne 22 -or $note -cne 'fixture result' -or $script:launches -ne 2 -or
   $script:typing.Count -ne 2 -or -not $script:typing[1].HasDetail -or -not $script:typing[1].Web){
    throw 'logFc lost its original result reference or WebAction argument.'
}
$script:acAuto=$false
Start-FaceitAntiCheatForSelectedProfile
if($script:launches -ne 3 -or $script:typing.Count -ne 2){throw 'Manual-only mode attempted sign-in.'}
'PASS: desktop FACEIT tile, referenced logFc result, and manual-only mode (mock app).'
