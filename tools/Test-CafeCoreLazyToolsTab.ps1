#Requires -Version 5.1
# Exact generated managed UI source, hidden native WinForms fixture only.
param([Parameter(Mandatory)][string]$ManagedPayloadPath,[ValidateSet('core','home')][string]$Family='core',[string]$BaselinePayloadPath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$raw=[IO.File]::ReadAllText($ManagedPayloadPath)
$marker='# POWERSHELL_GUI'+[char]13+[char]10;$at=$raw.IndexOf($marker,[StringComparison]::Ordinal)
$familyMark=$Family.ToUpperInvariant()
$otherMark=if($Family -ceq 'home'){'CORE'}else{'HOME'}
if($at -lt 0 -or -not $raw.Contains("# CAFE_ATTESTED_${familyMark}_LAZY_TOOLS_V1") -or $raw.Contains("# CAFE_ATTESTED_${otherMark}_LAZY_TOOLS_V1")){throw 'Not an exact generated managed family payload.'}
$tokens=$null;$errs=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($at+$marker.Length),[ref]$tokens,[ref]$errs)
if($errs.Count){throw 'Generated Core Tools source parse failed.'}
$defs=@('New-CafeLabel','Style-CafeButton','New-Tile','Initialize-CafeCoreToolsTab')
foreach($name in $defs){
    $found=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
    if($found.Count -ne 1){throw 'Missing exact fixture definition.'}
    $text=$found[0].Extent.Text
    if($name -ceq 'Style-CafeButton'){$text=$text.Replace('function Style-CafeButton {','function Style-CafeButtonOriginal {')}
    . ([scriptblock]::Create($text))
}
$stateStart="# CAFE_ATTESTED_${familyMark}_TOOLS_STATE_V1"+[Environment]::NewLine
$stateEnd="# END_CAFE_ATTESTED_${familyMark}_TOOLS_STATE_V1";$a=$raw.IndexOf($stateStart,[StringComparison]::Ordinal);$b=$raw.IndexOf($stateEnd,[StringComparison]::Ordinal)
if($a -lt 0 -or $b -le $a){throw 'Missing exact deferred Tools state.'}
$state=[scriptblock]::Create($raw.Substring($a+$stateStart.Length,$b-$a-$stateStart.Length))
$event=@($ast.EndBlock.Statements|Where-Object {$_.Extent.Text.StartsWith('$tabs.Add_Selecting(', [StringComparison]::Ordinal) -and $_.Extent.Text.Contains('Initialize-CafeCoreToolsTab')})
if($event.Count -ne 1 -or @($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.PipelineAst] -and $_.Extent.Text -match '^New-Tile '}).Count){throw 'Tools buttons remain eager or first selection handler missing.'}
$selecting=[scriptblock]::Create($event[0].Extent.Text)
$WHITE=[Drawing.Color]::White;$MUTED=[Drawing.Color]::Gray;$BLUE=[Drawing.Color]::Blue;$PANEL=[Drawing.Color]::DarkGray;$BG=[Drawing.Color]::Black
$script:FixtureButtonCount=0;$script:FixtureFailAt=3;$script:FailedButton=$null;$script:FixtureTiming=@{};$script:FixtureTimingId=0;$script:FixtureMeasureBaseline=$false
$global:CafeLazyToolsFixtureCalls=[Collections.Generic.List[string]]::new();$global:CafeLazyToolsFixtureForm=$null
function Write-Log($Message,$Level){if($Level -ceq 'ERROR'){throw ('Fixture callback error: '+$Message)}}
function Style-CafeButton($Button,[switch]$Primary){
    $script:FixtureButtonCount++
    if($script:FixtureFailAt -eq $script:FixtureButtonCount){$script:FailedButton=$Button;throw 'Fixture construction interruption.'}
    Style-CafeButtonOriginal -Button $Button -Primary:$Primary
}
function Start-CafeTimingOperation($Type,$Name,$Group){
    $expectedGroup=if($script:FixtureMeasureBaseline){'Startup'}else{'Later'}
    if($Type -cne 'Local' -or $Group -cne $expectedGroup){throw 'Unexpected Tools timing operation.'}
    $script:FixtureTimingId++;$script:FixtureTiming[$script:FixtureTimingId]='Pending';return $script:FixtureTimingId
}
function Complete-CafeTimingOperation($Id,$Outcome){
    if($script:FixtureTiming[$Id] -cne 'Pending'){throw 'Timing completed twice.'};$script:FixtureTiming[$Id]=$Outcome
}
# Never launch applications, access profiles, hardware, or update anything.
function Launch-ProfileApps {$global:CafeLazyToolsFixtureCalls.Add('Launch all')}
function Start-DetectedSteam {$global:CafeLazyToolsFixtureCalls.Add('Steam')}
function Show-CafeWorkshopCleanupDialog {$global:CafeLazyToolsFixtureCalls.Add('Workshop')}
function Start-CafeFaceitAntiCheatTile {$global:CafeLazyToolsFixtureCalls.Add('AC')}
function Start-FaceitWebsiteForSelectedProfile {$global:CafeLazyToolsFixtureCalls.Add('FACEIT')}
function Open-Spotify {$global:CafeLazyToolsFixtureCalls.Add('Spotify')}
function Open-GHub {$global:CafeLazyToolsFixtureCalls.Add('G HUB')}
function Open-MousePointerOptions {$global:CafeLazyToolsFixtureCalls.Add('Mouse')}
function Open-NvidiaControlPanel {$global:CafeLazyToolsFixtureCalls.Add('NVIDIA')}
function Show-PCDiagnostics {$global:CafeLazyToolsFixtureCalls.Add('Diagnostics')}
function Check-CafeLauncherUpdates([switch]$Manual,$Window){if(-not $Manual -or -not [object]::ReferenceEquals($Window,$global:CafeLazyToolsFixtureForm)){throw 'Wrong manual update window'};$global:CafeLazyToolsFixtureCalls.Add('Update')}
function Show-CafeStartupApiTimings {$global:CafeLazyToolsFixtureCalls.Add('Timings')}
function ConvertTo-ManualLogitechDPI($Text){if($Text -cne '800'){throw 'Unexpected fixture input'};return 800}
function Invoke-LogitechDpiButton($DPI){$global:CafeLazyToolsFixtureCalls.Add(('DPI '+$DPI))}
function New-FixtureForm {
    $f=[Windows.Forms.Form]::new();$t=[Windows.Forms.TabControl]::new();$d=[Windows.Forms.TabPage]::new('Dashboard');$u=[Windows.Forms.TabPage]::new('Tools & Apps')
    $settings=[Windows.Forms.TabPage]::new('Settings');$sentinel=[Windows.Forms.Label]::new();$sentinel.Text='Inert Settings/Starter sentinel';$settings.Controls.Add($sentinel)
    $t.TabPages.Add($d);$t.TabPages.Add($u);$t.TabPages.Add($settings);$f.Controls.Add($t);$null=$t.Handle
    [pscustomobject]@{Form=$f;Tabs=$t;Dashboard=$d;Tools=$u;Settings=$settings;Sentinel=$sentinel}
}
$f=New-FixtureForm;$form=$f.Form;$tabs=$f.Tabs;$dashboard=$f.Dashboard;$utilities=$f.Tools;$global:CafeLazyToolsFixtureForm=$form
try{
    . $state;. $selecting
    if($tabs.SelectedTab -ne $dashboard -or $utilities.Controls.Count -or $script:ManualDpiInput -or $script:FixtureTiming.Count){throw 'Hidden Tools eagerly constructed.'}
    $tabs.SelectedTab=$f.Settings
    if($tabs.SelectedTab -ne $f.Settings -or $f.Settings.Controls.Count -ne 1 -or $f.Settings.Controls[0] -ne $f.Sentinel -or $utilities.Controls.Count -or $script:FixtureTiming.Count){throw 'Selecting Settings interfered with deferred Tools.'}
    $tabs.SelectedTab=$dashboard
    # Force the exact nested label helper to fail after allocating the header
    # but before attachment. Witness the real Label from a temporary native
    # New-Object forwarding shim, never replacing production construction.
    $script:HeaderWitness=$null;$priorWhite=$WHITE;$WHITE='not-a-color'
    function New-Object {
        $o=Microsoft.PowerShell.Utility\New-Object @args
        if($o -is [Windows.Forms.Label]){$script:HeaderWitness=$o};return $o
    }
    try{$tabs.SelectedTab=$utilities}finally{Remove-Item Function:\New-Object -ErrorAction Stop;$WHITE=$priorWhite}
    if($tabs.SelectedTab -ne $dashboard -or $utilities.Controls.Count -or -not $script:HeaderWitness -or -not $script:HeaderWitness.IsDisposed -or $script:CafeCoreToolsCleanupFailed -or $script:FixtureTiming.Count){throw 'Allocated unparented Tools header was not tracked and disposed.'}
    $tabs.SelectedTab=$utilities
    if($tabs.SelectedTab -ne $dashboard -or $utilities.Controls.Count -or $script:ManualDpiInput -or -not $script:FailedButton.IsDisposed -or $script:CafeCoreToolsCleanupFailed -or $script:CafeCoreToolsBuilding -or $script:CafeCoreToolsReady){throw 'Partial initialization did not cleanly cancel.'}
    if(@($script:FixtureTiming.Values|Where-Object {$_ -ceq 'Pending'}).Count){throw 'Failed Tools timing retained pending status.'}
    # A late second failure after the seven app buttons were completed must also clean every owned button.
    $script:FixtureFailAt=$script:FixtureButtonCount+12;$tabs.SelectedTab=$utilities
    if($tabs.SelectedTab -ne $dashboard -or $utilities.Controls.Count -or $script:ManualDpiInput -or -not $script:FailedButton.IsDisposed -or $script:CafeCoreToolsCleanupFailed -or $script:CafeCoreToolsBuilding -or $script:CafeCoreToolsReady -or @($script:FixtureTiming.Values|Where-Object {$_ -ceq 'Pending'}).Count){throw 'Late partial initialization did not cleanly cancel.'}
    $script:FixtureFailAt=0;$tabs.SelectedTab=$utilities
    if($tabs.SelectedTab -ne $utilities -or -not $script:CafeCoreToolsReady -or $utilities.Controls.Count -ne 1 -or $global:CafeLazyToolsFixtureCalls.Count){throw 'First selecting did not synchronously build exact controls or invoked an action.'}
    if($f.Settings.Controls.Count -ne 1 -or $f.Settings.Controls[0] -ne $f.Sentinel -or $f.Sentinel.IsDisposed){throw 'Tools construction touched unrelated Settings.'}
    $flow=$script:toolsFlow;$labels=@($flow.Controls|Where-Object {$_ -is [Windows.Forms.Button]}|ForEach-Object Text)
    $expected=@('LAUNCH ALL','Steam','Workshop Cleanup','FACEIT Anti-Cheat','FACEIT Matchmaking','Spotify','Logitech G HUB','Mouse Pointer Options','NVIDIA Control Panel','Detect PC','Check for Updates','Exit','Startup & API Timings')
    if(($labels -join '|') -cne ($expected -join '|') -or $flow.Controls.Count -ne 14 -or $flow.Controls[13] -isnot [Windows.Forms.Panel] -or $script:ManualDpiInput.Parent -ne $flow.Controls[13] -or $script:ManualDpiChangeButton.Parent -ne $flow.Controls[13]){throw 'Tools order or manual DPI panel changed.'}
    $tabs.SelectedTab=$dashboard;$tabs.SelectedTab=$utilities
    if(-not [object]::ReferenceEquals($script:toolsFlow,$flow) -or $flow.Controls.Count -ne 14 -or $utilities.Controls.Count -ne 1 -or $script:FixtureTiming.Count -ne 6){throw 'Tools repeated selection duplicated/reinitialized controls.'}
    # Native protected OnClick triggers the exact handlers without showing a
    # window. Mock callbacks verify script scope/closure and manual update form.
    $click=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
    foreach($button in @($flow.Controls|Where-Object {$_ -is [Windows.Forms.Button] -and $_.Text -cne 'Exit'})){$null=$click.Invoke($button,@([EventArgs]::Empty))}
    $script:ManualDpiInput.Text='800';$null=$click.Invoke($script:ManualDpiChangeButton,@([EventArgs]::Empty))
    if(($global:CafeLazyToolsFixtureCalls -join '|') -cne 'Launch all|Steam|Workshop|AC|FACEIT|Spotify|G HUB|Mouse|NVIDIA|Diagnostics|Update|Timings|DPI 800'){throw 'Original deferred callbacks did not retain correct action scope.'}
    # Hidden controls cannot receive focus; verify actual Enter event still
    # suppresses the key and delegates to the same button (not a new action).
    $key=[Windows.Forms.KeyEventArgs]::new([Windows.Forms.Keys]::Enter)
    $method=[Windows.Forms.Control].GetMethod('OnKeyDown',[Reflection.BindingFlags]'Instance,NonPublic')
    $null=$method.Invoke($script:ManualDpiInput,@($key));if(-not $key.SuppressKeyPress){throw 'Manual DPI Enter binding changed.'}
    $exit=@($flow.Controls|Where-Object {$_ -is [Windows.Forms.Button] -and $_.Text -ceq 'Exit'})[0]
    $null=$click.Invoke($exit,@([EventArgs]::Empty));if(-not $form.IsDisposed){throw 'Exit did not close the original form.'}
}finally{if(-not $form.IsDisposed){$form.Dispose()}}
$before=$script:FixtureTiming.Count;$f=New-FixtureForm;$form=$f.Form;$tabs=$f.Tabs;$dashboard=$f.Dashboard;$utilities=$f.Tools
try{. $state;. $selecting;$form.Dispose();if(Initialize-CafeCoreToolsTab){throw 'Disposed hidden form initialized Tools.'};if($script:FixtureTiming.Count -ne $before){throw 'Disposed form started Tools work.'}}
finally{if(-not $form.IsDisposed){$form.Dispose()}}

# Optional local, hidden construction-only timing against exact generated Home
# before this transform. Never executes the full launcher or opens any window.
if($BaselinePayloadPath){
    if($Family -cne 'home'){throw 'Timing reference is Home only.'}
    $baseRaw=[IO.File]::ReadAllText($BaselinePayloadPath)
    if($baseRaw.Contains('# CAFE_ATTESTED_HOME_LAZY_TOOLS_V1') -or $baseRaw.Contains('# CAFE_ATTESTED_CORE_LAZY_TOOLS_V1') -or -not $baseRaw.Contains('# END_CAFE_GITHUB_HOME_STARTER_SETTINGS_PAYLOAD')){throw 'Reference is not eager generated Home.'}
    $baseAt=$baseRaw.IndexOf($marker,[StringComparison]::Ordinal)
    $baseTokens=$null;$baseErrors=$null;$baseAst=[Management.Automation.Language.Parser]::ParseInput($baseRaw.Substring($baseAt+$marker.Length),[ref]$baseTokens,[ref]$baseErrors)
    $baseTile=@($baseAst.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-Tile'})
    if($baseErrors.Count -or $baseTile.Count -ne 1){throw 'Eager reference definition missing.'}
    $baseTileBlock=[scriptblock]::Create($baseTile[0].Extent.Text)
    function Get-BaseRegion($Start,$End){
        if([regex]::Matches($baseRaw,[regex]::Escape($Start)).Count -ne 1 -or [regex]::Matches($baseRaw,[regex]::Escape($End)).Count -ne 1){throw 'Ambiguous eager reference region.'}
        $startIndex=$baseRaw.IndexOf($Start,[StringComparison]::Ordinal);$endIndex=$baseRaw.IndexOf($End,[StringComparison]::Ordinal)+$End.Length
        if($endIndex -le $startIndex){throw 'Invalid eager reference region.'}
        [scriptblock]::Create($baseRaw.Substring($startIndex,$endIndex-$startIndex))
    }
    $baseGrid=Get-BaseRegion '$toolsGrid=New-Object System.Windows.Forms.TableLayoutPanel' '$toolsGrid.Controls.Add($toolsFlow,0,1)'
    $baseActions=Get-BaseRegion '$script:DashboardActionTilesTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Dashboard action tiles'' -Group Startup' 'Complete-CafeTimingOperation -Id $script:DashboardActionTilesTimingId -Outcome ''Success'''
    $baseTools=Get-BaseRegion '$script:DashboardToolsTilesTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Tools & Apps tiles'' -Group Startup' 'Complete-CafeTimingOperation -Id $script:DashboardDpiControlsTimingId -Outcome ''Success'''
    function Measure-HiddenTools([bool]$Eager){
        $f=New-FixtureForm;$form=$f.Form;$tabs=$f.Tabs;$dashboard=$f.Dashboard;$utilities=$f.Tools;$global:CafeLazyToolsFixtureForm=$form
        $script:FixtureTiming=@{};$script:FixtureTimingId=0;$script:FixtureFailAt=0;$script:FixtureMeasureBaseline=$Eager;$global:CafeLazyToolsFixtureCalls.Clear()
        try{
            if($Eager){
                . $baseTileBlock
                $watch=[Diagnostics.Stopwatch]::StartNew();. $baseGrid;. $baseActions;. $baseTools;$startup=$watch.Elapsed.TotalMilliseconds
                if($utilities.Controls.Count -ne 1 -or $toolsFlow.Controls.Count -ne 14){throw 'Eager reference did not construct exact Tools.'}
                $first=$null
            }else{
                $watch=[Diagnostics.Stopwatch]::StartNew();. $state;. $selecting;$startup=$watch.Elapsed.TotalMilliseconds
                if($utilities.Controls.Count){throw 'Candidate eagerly constructed Tools.'}
                $watch.Restart();$tabs.SelectedTab=$utilities;$first=$watch.Elapsed.TotalMilliseconds
                if($tabs.SelectedTab -ne $utilities -or $script:toolsFlow.Controls.Count -ne 14){throw 'Candidate first selection did not construct exact Tools.'}
            }
            if($global:CafeLazyToolsFixtureCalls.Count -or $f.Settings.Controls.Count -ne 1){throw 'Timing fixture invoked unrelated control/action.'}
            [pscustomobject]@{Startup=$startup;First=$first}
        }finally{$form.Dispose();$script:FixtureMeasureBaseline=$false}
    }
    $eager=@();$lazy=@();$first=@()
    for($i=0;$i -lt 5;$i++){
        if($i%2 -eq 0){$a=Measure-HiddenTools $true;$b=Measure-HiddenTools $false}else{$b=Measure-HiddenTools $false;$a=Measure-HiddenTools $true}
        $eager+=[Math]::Round($a.Startup,2);$lazy+=[Math]::Round($b.Startup,2);$first+=[Math]::Round($b.First,2)
    }
    $eagerMedian=@($eager|Sort-Object)[2];$lazyMedian=@($lazy|Sort-Object)[2];$firstMedian=@($first|Sort-Object)[2]
    Write-Output ('TIMING hidden Tools only ms: eager='+($eager -join ',')+'; lazy-registration='+($lazy -join ',')+'; first-select='+($first -join ',')+'; medians='+$eagerMedian+','+$lazyMedian+','+$firstMedian)
}
Remove-Variable CafeLazyToolsFixtureCalls,CafeLazyToolsFixtureForm -Scope Global -ErrorAction SilentlyContinue
('PASS: hidden '+$Family+' Tools first selecting, exact original action order/callbacks/manual DPI, cleanup/retry and closed form; no window or external action.')
