$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$errors=$null
$agent=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'HomeRemote.ps1'),[ref]$null,[ref]$errors)
if($errors){throw 'Home Agent did not parse.'}
foreach($name in @('Test-HomeReadinessFaceitProfile','Get-HomeReadinessReport','Add-HomeReadinessControls','Get-HomeAgentConnectionFreshness')){
    $fn=$agent.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw ('Missing readiness function '+$name)}
    . ([scriptblock]::Create($fn.Extent.Text))
}
$window=$null
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeReadinessTest-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
$configPath=Join-Path $fixture 'Pairing.fixture.json'
$settingsPath=Join-Path $fixture 'Settings.fixture.json'
$all=@('do-all','logfc','apply-profile','apply-graphics','play-exec')
function Write-PermissionFixture($Permissions){
    [IO.File]::WriteAllText($configPath,(ConvertTo-Json -InputObject @{
        launcher='C:\fixture\Cafe.bat'; allowed=$Permissions; secret='Fixture secret: never used'
    }))
}
function Test-HomeRemoteLauncherPath([string]$Path,[switch]$DoAll) { return $DoAll.IsPresent -and $Path -ceq 'C:\fixture\Cafe.bat' }
function Read-HomeAgentSnapshot {
    $ts=[DateTime]::UtcNow.Ticks
    return @{updated=($ts-($script:localAge*[TimeSpan]::TicksPerSecond))
             lastPoll=($ts-($script:pollAge*[TimeSpan]::TicksPerSecond))
             paused=$script:pause;connection=$script:connection;ready=$true}
}
function Get-HomeReadinessProcessState($Name) {return $script:processes[$Name]}
function Get-CafeSteamPrimaryCandidates([switch]$LocalOnly) {
    if(-not $LocalOnly){throw 'Readiness must use the local-only Steam lookup.'}
    if($script:steamFound){return 'C:\fixture\Steam\steam.exe'}
}
function Test-HomeReadinessSteamSession {return $script:steamSignIn}
function Show-HomeReadinessResult($Form,$Title,$Message) {
    $script:lastTitle=$Title
    $script:lastMessage=$Message
}
function Invoke-Readiness([int]$Index,[string]$Expected){
    $picker.SelectedIndex=$Index
    # Raise the real WinForms Click event without showing a window or changing
    # focus. The dialog renderer alone is stubbed to inspect actual button wiring.
    [void]$raiseClick.Invoke($button,@([EventArgs]::Empty))
    if($script:lastMessage -notlike "*$Expected*" -or $script:lastMessage -match 'PrivateFixtureAccount|Fixture secret|C:\\fixture'){
        throw ('Unexpected readiness result: '+$script:lastMessage)
    }
}
try{
    Write-PermissionFixture $all
    [IO.File]::WriteAllText($settingsPath,'{"FaceitAccountNames":{"ArliMode":"PrivateFixtureAccount"}}')
    $script:processes=@{cs2='closed';steam='running';faceitclient='running'}
    $script:steamSignIn=$true
    $script:steamFound=$true
    $script:pause=$false
    $script:connection='online'
    $script:localAge=0
    $script:pollAge=0
    $window=New-Object Windows.Forms.Form
    Add-HomeReadinessControls $window
    $picker=$window.Controls | Where-Object {$_ -is [Windows.Forms.ComboBox]}
    $button=$window.Controls | Where-Object {$_.Text -ceq 'Check Readiness'}
    $raiseClick=$button.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
    Invoke-Readiness 0 'Choose the same Cafe profile'
    Invoke-Readiness 2 'FACEIT readiness: Not verified'
    $script:localAge=9
    Invoke-Readiness 2 'The agent is not ready'
    $script:localAge=0
    $script:pollAge=13
    Invoke-Readiness 2 'The agent is not ready'
    $script:pollAge=0
    $script:connection='rejected'
    Invoke-Readiness 2 'The agent is not ready'
    $script:connection='online'
    if($script:lastTitle -cne 'Do All readiness - ArliMode'){throw 'Wrong selected profile title.'}
    Invoke-Readiness 3 'Check the FACEIT account name configured for this profile'
    $script:processes.faceitclient='closed'
    Invoke-Readiness 2 'FACEIT Anti-Cheat is not detected'
    $script:steamSignIn=$false
    Invoke-Readiness 2 'Steam is open, but sign-in is not verified'
    $script:processes.steam='closed'
    Invoke-Readiness 2 'cannot open it without the Open Steam permission'
    Write-PermissionFixture ($all+@('open-steam'))
    Invoke-Readiness 2 'Do All can try to open it; sign-in is not verified'
    $script:steamFound=$false
    Invoke-Readiness 2 'did not find it in the usual local locations'
    $script:processes.cs2='running'
    Invoke-Readiness 2 'Close CS2'
    $script:pause=$true
    Invoke-Readiness 2 'Resume Cafe Home Agent'
    Write-PermissionFixture @('do-all','apply-profile','apply-graphics','play-exec')
    Invoke-Readiness 2 'Enable FACEIT login (logFc)'
}finally{
    if($window){$window.Dispose()}
    foreach($file in @($configPath,$settingsPath)){[IO.File]::Delete($file)}
    [IO.Directory]::Delete($fixture)
}
'Home Agent Check Readiness button, blockers and privacy fixtures passed.'
