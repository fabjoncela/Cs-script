#Requires -Version 5.1
param([Parameter(Mandatory)][string]$ManagedPayloadPath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$raw=[IO.File]::ReadAllText($ManagedPayloadPath);$nl=[Environment]::NewLine
$marker='# POWERSHELL_GUI'+$nl;$at=$raw.IndexOf($marker,[StringComparison]::Ordinal)
if($at -lt 0 -or -not $raw.Contains('# CAFE_ATTESTED_CORE_LAZY_SETTINGS_V1')){throw 'Not exact generated Core Settings source.'}
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($at+$marker.Length),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Generated source did not parse.'}
foreach($name in @('Initialize-CafeCoreSettingsTab','Get-FaceitAutomationSettings','Update-FaceitSettingsPanel','Test-CafeManagedStarterSettingsAvailable','Style-CafeButton','Style-CafeDashboardButton','Update-CafeDashboardRoundedRegion','New-CafeRoundedPath')){
    $defs=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
    if($defs.Count -ne 1){throw 'Missing exact Settings fixture function.'}
    $text=$defs[0].Extent.Text
    if($name -ceq 'Style-CafeDashboardButton'){$text=$text.Replace('function Style-CafeDashboardButton {','function Style-CafeDashboardButtonOriginal {')}
    . ([scriptblock]::Create($text))
}
$start='# CAFE_ATTESTED_CORE_LAZY_SETTINGS_V1'+$nl;$a=$raw.IndexOf($start,[StringComparison]::Ordinal);$b=$raw.IndexOf('function Initialize-CafeCoreSettingsTab {',[StringComparison]::Ordinal)
if($a -lt 0 -or $b -le $a){throw 'Missing exact state.'}
$state=[scriptblock]::Create($raw.Substring($a+$start.Length,$b-$a-$start.Length))
$event=@($ast.EndBlock.Statements|Where-Object {$_.Extent.Text.StartsWith('$tabs.Add_Selecting(',[StringComparison]::Ordinal) -and $_.Extent.Text.Contains('Initialize-CafeCoreSettingsTab')})
if($event.Count -ne 1 -or @($ast.EndBlock.Statements|Where-Object {$_.Extent.Text.StartsWith('$settingsLayout=',[StringComparison]::Ordinal)}).Count){throw 'Settings construction remains eager or handler missing.'}
$select=[scriptblock]::Create($event[0].Extent.Text)
$WHITE=[Drawing.Color]::White;$MUTED=[Drawing.Color]::Gray;$BLUE=[Drawing.Color]::Blue;$PANEL=[Drawing.Color]::DarkGray;$BG=[Drawing.Color]::Black
$script:DashboardPalette=@{}
foreach($name in 'Text','Muted','Background','Surface','Primary','Accent','PrimaryHover','PrimaryPressed','Secondary','Border','SecondaryHover','SecondaryPressed'){$script:DashboardPalette[$name]=[Drawing.Color]::Gray}
$script:CafeLauncherTestMode=$false;$script:FaceitDeviceSettings=@{Environment='InternetCafe';HomeFeatures=@{FaceitAutomation=@{Enabled=$false;WebsiteAutoLogin=$false;AntiCheatAutoLogin=$false}}}
$script:GamingProfiles=[ordered]@{Before=@{}};$script:SelectedProfile='Before'
$script:SaveCalls=0;$script:RefreshCalls=0;$script:ReadExpected=0;$script:StyleCalls=0;$script:FailAt=0;$script:FailedControl=$null
$script:Timing=@{};$script:TimingId=0;$script:FailRefresh=$false;$script:FailCompletion=$false;$script:UpdateCalls=0;$script:CenterCalls=0;$script:UnexpectedActions=0
$script:Observation='old'
function Write-Log($Message,$Level){}
function Start-CafeTimingOperation($Type,$Name,$Group){if($Type -cne 'Local' -or $Name -cne 'Settings controls' -or $Group -cne 'Later'){throw 'Settings timing wrong.'};$script:TimingId++;$script:Timing[$script:TimingId]='Pending';return $script:TimingId}
function Complete-CafeTimingOperation($Id,$Outcome){if($script:FailCompletion -and $Outcome -ceq 'Success'){throw 'Fixture completion interruption'};if($script:Timing[$Id] -cne 'Pending'){throw 'Duplicate timing.'};$script:Timing[$Id]=$Outcome}
function Style-CafeDashboardButton($Button,[switch]$Primary){
    $script:StyleCalls++
    if($script:FailAt -eq $script:StyleCalls){$script:FailedControl=$Button;throw 'Fixture style interruption.'}
    Style-CafeDashboardButtonOriginal -Button $Button -Primary:$Primary
}
# Synthetic observations only. No real credentials, files, network, apps,
# Home route, save, or download may be touched.
function Get-FaceitExpectedAccount($ProfileName){$script:ReadExpected++;return ('Fixture-'+$ProfileName)}
function Update-FaceitRuntimeStatus {if($script:FailRefresh){throw 'Fixture unavailable status'};$script:FaceitRuntimeStatusLabel.Text=$script:Observation}
function Update-FaceitCredentialStatus {$script:RefreshCalls++;$script:FaceitCredentialStatusLabel.Text=$script:Observation}
function Save-FaceitSettingsFromUi {$script:SaveCalls++}
function Request-CafeManagedUpdateNow($Window){if(-not [object]::ReferenceEquals($Window,$form)){$script:UnexpectedActions++};$script:UpdateCalls++}
function Open-CafeHomeRemoteSettings {$script:UnexpectedActions++}
function Show-CafeManagedHomeStarterSettings {$script:UnexpectedActions++}
function Open-CafePinnedControlCenter($Actions){
    $script:CenterCalls++
    if($Actions.ContainsKey('HomeSettings') -or $Actions.ContainsKey('StarterSettings') -or -not $Actions.ContainsKey('UpdateCafe')){$script:UnexpectedActions++;return}
    & $Actions.UpdateCafe
}
function New-SettingsFixture {
    $f=[Windows.Forms.Form]::new();$t=[Windows.Forms.TabControl]::new();$d=[Windows.Forms.TabPage]::new('Dashboard');$s=[Windows.Forms.TabPage]::new('Settings')
    $t.TabPages.Add($d);$t.TabPages.Add($s);$f.Controls.Add($t);$null=$t.Handle
    [pscustomobject]@{Form=$f;Tabs=$t;Dashboard=$d;Settings=$s}
}
function Check($Condition,[string]$Message){if(-not $Condition){throw $Message}}
$oldManaged=$env:CAFE_MANAGED_LAUNCH;$oldShared=$env:CAFE_SHARED_VERIFIED_PAYLOAD
$env:CAFE_MANAGED_LAUNCH='1';$env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
$f=New-SettingsFixture;$form=$f.Form;$tabs=$f.Tabs;$dashboard=$f.Dashboard;$script:FaceitSettingsTab=$f.Settings
try{
    . $state;. $select
    Check ($tabs.SelectedTab -eq $dashboard -and $script:FaceitSettingsTab.Controls.Count -eq 0 -and -not $script:FaceitEnvironmentCombo -and $script:ReadExpected -eq 0 -and $script:RefreshCalls -eq 0 -and $script:SaveCalls -eq 0) 'Hidden Settings eagerly built/read/saved.'
    $script:GamingProfiles=[ordered]@{FreshA=@{};FreshB=@{}};$script:SelectedProfile='FreshB'
    $script:FaceitDeviceSettings.HomeFeatures.FaceitAutomation.WebsiteAutoLogin=$true
    # Allocated but unparented header must be disposed if label styling fails.
    $script:HeaderWitness=$null;$priorWhite=$WHITE;$WHITE='not-a-color'
    function New-Object {
        $o=Microsoft.PowerShell.Utility\New-Object @args
        if($o -is [Windows.Forms.Label]){$script:HeaderWitness=$o};return $o
    }
    try{$tabs.SelectedTab=$script:FaceitSettingsTab}finally{Remove-Item Function:\New-Object -ErrorAction Stop;$WHITE=$priorWhite}
    Check ($tabs.SelectedTab -eq $dashboard -and $script:HeaderWitness.IsDisposed -and -not $script:CafeCoreSettingsCleanupFailed -and $script:FaceitSettingsTab.Controls.Count -eq 0 -and $script:SaveCalls -eq 0) 'Header failure left partial Settings.'
    $script:FailAt=$script:StyleCalls+9;$tabs.SelectedTab=$script:FaceitSettingsTab
    Check ($tabs.SelectedTab -eq $dashboard -and $script:FailedControl.IsDisposed -and -not $script:CafeCoreSettingsCleanupFailed -and $script:FaceitSettingsTab.Controls.Count -eq 0 -and -not $script:FaceitCredentialProfileCombo -and $script:SaveCalls -eq 0) 'Late failure left partial Settings.'
    # Fault after all handlers are registered and layout attached: dispose
    # only owned controls without firing any save/change side effects.
    $script:FailAt=0;$script:FailCompletion=$true;$tabs.SelectedTab=$script:FaceitSettingsTab
    Check ($tabs.SelectedTab -eq $dashboard -and $script:FaceitSettingsTab.Controls.Count -eq 0 -and -not $script:CafeCoreSettingsCleanupFailed -and -not $script:FaceitEnvironmentCombo -and $script:SaveCalls -eq 0) 'Post-attachment failure changed settings or left controls.'
    $script:FailCompletion=$false;$script:FailRefresh=$true;$tabs.SelectedTab=$script:FaceitSettingsTab
    Check ($tabs.SelectedTab -eq $dashboard -and $script:CafeCoreSettingsReady -and $script:FaceitSettingsTab.Controls.Count -eq 1 -and $script:SaveCalls -eq 0) 'Refresh failure exposed unverified Settings or saved.'
    $layout=$script:CafeCoreSettingsLayout;$script:FailRefresh=$false;$script:Observation='fresh first'
    $tabs.SelectedTab=$script:FaceitSettingsTab
    Check ($tabs.SelectedTab -eq $script:FaceitSettingsTab -and [object]::ReferenceEquals($layout,$script:CafeCoreSettingsLayout) -and $script:FaceitCredentialStatusLabel.Text -ceq 'fresh first' -and $script:SaveCalls -eq 0) 'Fresh retry failed.'
    Check (($script:FaceitCredentialProfileCombo.Items -join '|') -ceq 'FreshA|FreshB' -and $script:FaceitCredentialProfileCombo.SelectedItem -ceq 'FreshB' -and $script:FaceitExpectedNameInput.Text -ceq 'Fixture-FreshB' -and $script:FaceitWebsiteAutoLoginCheck.Checked -and $script:FaceitPasswordInput.UseSystemPasswordChar) 'Settings profile/default/masking changed.'
    $flow=$layout.Controls|Where-Object {$_ -is [Windows.Forms.FlowLayoutPanel]}
    $order=@($flow.Controls|ForEach-Object {if($_ -is [Windows.Forms.FlowLayoutPanel]){'Environment'}elseif($_ -is [Windows.Forms.Label]){'Note'}else{$_.Text}})
    Check (($order -join '|') -ceq ('Environment|Update Managed Cafe|Home PC Remote Control|Switch to Managed Cafe|Home Starter Settings|Control Center|Home PC '+[char]0x2192+' FACEIT automation|Per-profile FACEIT credentials|Portable AutoHotkey v2|Note')) 'Settings order changed.'
    $getState=[Windows.Forms.Control].GetMethod('GetState',[Reflection.BindingFlags]'Instance,NonPublic')
    Check (-not $script:CafeHomeRemoteButton.Enabled -and -not $getState.Invoke($script:CafeCoreSetupButton,@([int]2)) -and -not $getState.Invoke($script:CafeManagedHomeStarterButton,@([int]2)) -and -not $script:FaceitCredentialProfileCombo.Enabled -and -not $script:FaceitRuntimeButton.Enabled) 'Core mode capability changed.'
    $tabs.SelectedTab=$dashboard;$script:Observation='fresh second';$tabs.SelectedTab=$script:FaceitSettingsTab
    Check ([object]::ReferenceEquals($layout,$script:CafeCoreSettingsLayout) -and $script:FaceitCredentialStatusLabel.Text -ceq 'fresh second' -and $script:RefreshCalls -eq 2 -and $script:SaveCalls -eq 0) 'Repeat selection reused stale status or saved.'
    # The original change handlers are attached only after initialization.
    $script:FaceitCredentialProfileCombo.SelectedItem='FreshA'
    Check ($script:FaceitExpectedNameInput.Text -ceq 'Fixture-FreshA' -and $script:RefreshCalls -eq 3 -and $script:SaveCalls -eq 0) 'Profile change callback lost.'
    $script:CafeCoreSettingsBuilding=$true
    try{$script:FaceitWebsiteAutoLoginCheck.Checked=$false;$script:FaceitCredentialProfileCombo.SelectedItem='FreshB'}finally{$script:CafeCoreSettingsBuilding=$false}
    Check ($script:SaveCalls -eq 0 -and $script:RefreshCalls -eq 3) 'Construction/cleanup notification saved or refreshed partial state.'
    $script:FaceitWebsiteAutoLoginCheck.Checked=$true
    Check ($script:SaveCalls -eq 1) 'Explicit change handler missing or duplicated.'
    $click=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
    $button=$script:CafeCoreSettingsManagedUpdateButton;$cc=@($flow.Controls|Where-Object Text -ceq 'Control Center')[0]
    $null=$click.Invoke($button,@([EventArgs]::Empty))
    # A hidden parent makes Visible false. Temporarily detach only our
    # synthetic button to exercise the exact Center captured callback.
    $flow.Controls.Remove($button)
    try{$null=$click.Invoke($cc,@([EventArgs]::Empty))}finally{$flow.Controls.Add($button);$flow.Controls.SetChildIndex($button,1)}
    Check ($script:UpdateCalls -eq 2 -and $script:CenterCalls -eq 1 -and $script:UnexpectedActions -eq 0) 'Managed update/Center callback scope changed.'
    Check (@($script:Timing.Values|Where-Object {$_ -ceq 'Pending'}).Count -eq 0) 'Pending Settings timing leaked.'
}finally{
    if(-not $form.IsDisposed){$form.Dispose()}
    $env:CAFE_MANAGED_LAUNCH=$oldManaged;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$oldShared
}
$f=New-SettingsFixture;$form=$f.Form;$tabs=$f.Tabs;$dashboard=$f.Dashboard;$script:FaceitSettingsTab=$f.Settings
try{. $state;. $select;$form.Dispose();Check (-not(Initialize-CafeCoreSettingsTab)) 'Disposed form constructed Settings.'}finally{if(-not $form.IsDisposed){$form.Dispose()}}
'PASS: native hidden Settings first selection, current synthetic profile/device defaults, masked input, order/mode guards, failure cleanup/retry, fresh refresh, original callbacks, no real credential access.'
