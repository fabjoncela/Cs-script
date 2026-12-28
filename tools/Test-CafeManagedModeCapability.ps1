Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
$path=Join-Path (Split-Path $PSScriptRoot -Parent) 'cafe.bat'
$lines=[IO.File]::ReadAllLines($path);$i=[array]::IndexOf($lines,'# POWERSHELL_GUI')
$t=$null;$e=$null;$ast=[Management.Automation.Language.Parser]::ParseInput(($lines[($i+1)..($lines.Length-1)] -join "`r`n"),[ref]$t,[ref]$e)
if($e){throw 'BAT syntax failed'}
function Assert($condition,$message){if(-not $condition){throw $message}}
foreach($name in 'Update-FaceitSettingsPanel','Save-FaceitSettingsFromUi','Open-CafeHomeRemoteSettings'){
    $f=$ast.Find({param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $name},$true)
    $source=$f.Extent.Text
    if($name -eq 'Save-FaceitSettingsFromUi'){
        # Replace only the visible refusal modal with an observable inert witness. All mode/state logic stays exact.
        $source=[regex]::Replace($source,'(?s)\[void\]\[System\.Windows\.Forms\.MessageBox\]::Show\(\s*''This managed Cafe installation needs the approved package for the other mode\. No settings were changed\.'',\s*''Cafe Mode''\)', '$script:Refusals++')
        if(-not $source.Contains('$script:Refusals++')){throw 'Expected modal not found'}
    }
    . ([scriptblock]::Create($source))
}
function Update-FaceitRuntimeStatus{}
function Update-FaceitCredentialStatus{}
function Test-CafeManagedStarterSettingsAvailable{return $false}
$script:FixtureManagedHome=$false
function Test-CafeManagedHomeLifecycleGuard{return $script:FixtureManagedHome}
function Save-FaceitDeviceSettings{$script:Saves++}
function Get-CafeHomeRemotePackageHash{throw 'Fixture reached legacy or verified package lookup'}
$script:FaceitDeviceSettings=@{Environment='InternetCafe';HomeFeatures=@{FaceitAutomation=@{}}}
$script:FaceitEnvironmentCombo=New-Object Windows.Forms.ComboBox
[void]$script:FaceitEnvironmentCombo.Items.Add('Internet Cafe');[void]$script:FaceitEnvironmentCombo.Items.Add('Home PC')
$script:FaceitEnvironmentCombo.SelectedIndex=0
foreach($n in 'CafeHomeRemoteButton','CafeCoreSetupButton','CafeManagedHomeStarterButton','FaceitAutomationEnabledCheck','FaceitWebsiteAutoLoginCheck','FaceitAntiCheatAutoLoginCheck','FaceitCredentialProfileCombo','FaceitLoginInput','FaceitPasswordInput','FaceitExpectedNameInput','FaceitSaveExpectedNameButton','FaceitSaveCredentialButton','FaceitDeleteCredentialButton','FaceitSyncCredentialButton','FaceitRuntimeButton'){
    Set-Variable -Scope Script -Name $n -Value ([pscustomobject]@{Enabled=$false;Visible=$false;Checked=$true})
}
$script:Refusals=0;$script:Saves=0
$script:FaceitEnvironmentCombo.Add_SelectedIndexChanged({Save-FaceitSettingsFromUi})
try{
    $env:CAFE_MANAGED_LAUNCH='1';$env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    $script:FaceitEnvironmentCombo.SelectedIndex=1
    Assert ($script:FaceitEnvironmentCombo.SelectedIndex -eq 0 -and $script:Refusals -eq 1 -and $script:Saves -eq 0) 'Managed mode selection was not restored exactly once without saving'
    Assert (-not $script:CafeHomeRemoteButton.Enabled -and -not $script:FaceitSaveCredentialButton.Enabled -and -not $script:FaceitRuntimeButton.Enabled) 'Rejected Home controls were enabled'
    try{Open-CafeHomeRemoteSettings;throw 'Unexpected Home route'}catch{Assert ($_.Exception.Message -eq 'Home Mode is not available in this Cafe installation.') 'Core entered package lookup'}
    $script:FaceitDeviceSettings.Environment='HomePC'
    try{Open-CafeHomeRemoteSettings;throw 'Unexpected unsupported managed Home route'}catch{Assert ($_.Exception.Message -eq 'Home Mode is not available in this Cafe installation.') 'No proof function but managed fallback allowed'}
    function Test-CafeGitHubHomeSettingsLaunch{return $true}
    try{Open-CafeHomeRemoteSettings;throw 'Unexpected Home completion'}catch{Assert ($_.Exception.Message -eq 'Fixture reached legacy or verified package lookup') 'Supported Home route refused before normal verification'}
    Remove-Item Function:Test-CafeGitHubHomeSettingsLaunch
    $env:CAFE_MANAGED_LAUNCH=$null
    try{Open-CafeHomeRemoteSettings;throw 'Unexpected legacy completion'}catch{Assert ($_.Exception.Message -eq 'Fixture reached legacy or verified package lookup') 'Legacy Home route refused'}
    $script:FaceitDeviceSettings.Environment='InternetCafe'
    $script:FixtureManagedHome=$true
    $script:FaceitEnvironmentCombo.SelectedIndex=1
    Assert ($script:FaceitEnvironmentCombo.SelectedIndex -eq 0 -and $script:Refusals -eq 2 -and $script:Saves -eq 0) 'Portable launcher bypassed enrolled Home mode guard'
    $script:FixtureManagedHome=$false
    $script:FaceitEnvironmentCombo.SelectedIndex=1
    Assert ($script:FaceitDeviceSettings.Environment -ceq 'HomePC' -and $script:Saves -eq 1 -and $script:CafeHomeRemoteButton.Enabled) 'Legacy mode selection no longer works'
    'PASS: exact extracted native mode event, guarded Home entry, legacy selection; no files/pairing/tasks changed.'
}finally{$script:FaceitEnvironmentCombo.Dispose()}
