#Requires -Version 5.1
# Keep this off in CI; this is for transport and proof intake review only.
param([switch]$RuntimeIntakeOnly)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).ProviderPath
$producer=Join-Path $repo 'home-remote/managed/Release-Package.ps1'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -Force -PassThru -DisableNameChecking
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeGitHubRuntimeFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($temp)
function Reject([scriptblock]$Action,[string]$Label){
    $failed=$false
    try{$null=& $Action}catch{$failed=$true}
    if(-not $failed){throw "Accepted invalid fixture: $Label"}
}
# Reverse the family-specific lazy Tools transform using raw source regions and
# the checked-in template. Reject missing/extra transformed evidence; every
# other original byte must survive the existing raw reconstruction below.
function Undo-ExactCoreLazyTools([string]$Text,[ValidateSet('Core','Home')][string]$Family){
    $raw=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'));$lf=[string][char]13+[string][char]10
    function Raw-Region([string]$start,[string]$end){
        $at=$raw.IndexOf($start,[StringComparison]::Ordinal);$last=$raw.IndexOf($end,[StringComparison]::Ordinal)+$end.Length
        if($at -lt 0 -or $last -le $at){throw 'Missing raw Tools region.'};$raw.Substring($at,$last-$at)
    }
    $gridOriginal=Raw-Region '$toolsGrid=New-Object System.Windows.Forms.TableLayoutPanel' '$utilities.Controls.Add($toolsGrid)'
    $actionOriginal=Raw-Region '$script:DashboardActionTilesTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Dashboard action tiles'' -Group Later' 'Complete-CafeTimingOperation -Id $script:DashboardActionTilesTimingId -Outcome ''Success'''
    $toolsOriginal=Raw-Region '$script:DashboardToolsTilesTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Tools & Apps tiles'' -Group Later' 'Complete-CafeTimingOperation -Id $script:DashboardDpiControlsTimingId -Outcome ''Success'''
    $gridRows=@(foreach($row in $gridOriginal.Split("`n")){
        $line=$row.TrimEnd([char]13)
        if($line -ceq '$script:ToolsFlow=New-Object System.Windows.Forms.FlowLayoutPanel'){$line='$toolsFlow=New-Object System.Windows.Forms.FlowLayoutPanel'}
        if($line -ceq '$utilities.Controls.Add($toolsGrid)'){continue}
        if($line -ceq '$toolsGrid.Controls.Add((New-CafeLabel -Text ''TOOLS & APPLICATIONS   |   Separate from profiles'' -FontSize 13 -Strong),0,0)'){
            $line.Replace('New-CafeLabel','New-CafeCoreToolsLabel');continue
        }
        $line
        if($line -cmatch '^\$(toolsGrid|toolsFlow)=New-Object '){'$script:CafeCoreToolsOwned.Add($'+$Matches[1]+')'}
    })
    function Later-Rows([string]$region){
        @(foreach($rawRow in $region.Split("`n")){
            $row=$rawRow.TrimEnd([char]13).Replace('-Group Startup','-Group Later');$row
            if($row -cmatch '^Complete-CafeTimingOperation -Id (\$script:Dashboard(?:ActionTiles|ToolsTiles|DpiControls)TimingId) -Outcome ''Success''$'){$Matches[1]+'=0'}
            if($row -cmatch '^(\$(?:manualDpiPanel|manualDpiLabel|script:ManualDpiInput|script:ManualDpiChangeButton))=New-Object '){'$script:CafeCoreToolsOwned.Add('+$Matches[1]+')'}
        }) -join $lf
    }
    $template=([IO.File]::ReadAllText((Join-Path $repo 'launcher/managed/CafeCoreLazyToolsTemplate.txt')).TrimEnd([char]13,[char]10) -replace '\r?\n',$lf)
    $marker='# POWERSHELL_GUI'+$lf;$at=$raw.IndexOf($marker,[StringComparison]::Ordinal)
    if($at -lt 0){throw 'Raw Tools helper marker missing.'}
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($at+$marker.Length),[ref]$tokens,[ref]$errors)
    $label=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-CafeLabel'})
    if($errors.Count -or $label.Count -ne 1){throw 'Raw Tools label helper differs.'}
    $labelRows=foreach($row in $label[0].Extent.Text.Split("`n")){
        $line=$row.TrimEnd([char]13)
        if($line -ceq 'function New-CafeLabel {'){'function New-CafeCoreToolsLabel {';continue}
        $line;if($line.Trim() -ceq '$label=New-Object System.Windows.Forms.Label'){'    $script:CafeCoreToolsOwned.Add($label)'}
    }
    $expect=$template.Replace('@@LABEL@@',($labelRows -join $lf)).Replace('@@GRID@@',($gridRows -join $lf)).Replace('@@ACTIONS@@',(Later-Rows $actionOriginal)).Replace('@@TOOLS@@',(Later-Rows $toolsOriginal))
    $state=@('# CAFE_ATTESTED_CORE_TOOLS_STATE_V1','$script:CafeCoreToolsReady=$false;$script:CafeCoreToolsBuilding=$false;$script:CafeCoreToolsCleanupFailed=$false','$script:CafeCoreToolsOwned=$null;$script:toolsFlow=$null;$script:ManualDpiInput=$null;$script:ManualDpiChangeButton=$null','# END_CAFE_ATTESTED_CORE_TOOLS_STATE_V1') -join $lf
    if($Family -ceq 'Home'){
        $expect=$expect.Replace('CAFE_ATTESTED_CORE_LAZY_TOOLS_V1','CAFE_ATTESTED_HOME_LAZY_TOOLS_V1')
        $state=$state.Replace('CAFE_ATTESTED_CORE_TOOLS_STATE_V1','CAFE_ATTESTED_HOME_TOOLS_STATE_V1')
    }
    $remove=[ordered]@{};$remove[$expect]=$actionOriginal;$remove[$state]=$gridOriginal;$remove[('# '+$Family+' Tools controls constructed on first tab selection.')]=$toolsOriginal
    $remove[$lf+"`tif(`$script:CafeCoreToolsBuilding -and -not `$EditProfile){`$script:CafeCoreToolsOwned.Add(`$button)}"]=''
    foreach($key in $remove.Keys){$matches=[regex]::Matches($Text,[regex]::Escape($key)).Count;if($matches -ne 1){throw ('Exact Core lazy Tools bytes or multiplicity differs: '+$matches+' matches for '+$key.Substring(0,[Math]::Min(120,$key.Length)))};$Text=$Text.Replace($key,$remove[$key])}
    return $Text
}
# Independently reconstruct exact Core Settings transform. This reverses
# only the known hidden UI region; all other managed/raw comparisons remain.
function Undo-ExactCoreLazySettings([string]$Text){
    $raw=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'));$nl=[string][char]13+[string][char]10
    $start='$settingsLayout=New-Object System.Windows.Forms.TableLayoutPanel'
    $end='$tabs.Add_Selecting({param($s,$e)if($e.TabPage -eq $script:FaceitSettingsTab){$e.Cancel=$true;try{Update-FaceitSettingsPanel;$e.Cancel=$false}catch{Write-Log ''Settings check failed.'' ''WARN''}}})'
    $at=$raw.IndexOf($start,[StringComparison]::Ordinal);$last=$raw.IndexOf($end,[StringComparison]::Ordinal)
    if($at -lt 0 -or $last -le $at){throw 'Raw Settings region missing.'}
    $original=$raw.Substring($at,$last+$end.Length-$at)
    $region=$raw.Substring($at,$last-$at).TrimEnd([char]13,[char]10)
    $names=[Collections.Generic.List[string]]::new();$count=0
    $rows=foreach($r in $region.Split([char]10)){
        $line=$r.TrimEnd([char]13)
        if($line -ceq '$script:FaceitSettingsTab.Controls.Add($settingsLayout)'){continue}
        if($line.EndsWith('{Save-FaceitSettingsFromUi})',[StringComparison]::Ordinal)){$line.Replace('{Save-FaceitSettingsFromUi}','{if(-not $script:CafeCoreSettingsBuilding){Save-FaceitSettingsFromUi}}');continue}
        if($line -ceq '$script:FaceitCredentialProfileCombo.Add_SelectedIndexChanged({'){$line;'    if($script:CafeCoreSettingsBuilding){return}';continue}
        if($line -ceq '  if($managedUpdateButton.Visible){$a.UpdateCafe={$managedUpdateButton.PerformClick()}.GetNewClosure()}'){
            '  $managedUpdateButton=$script:CafeCoreSettingsManagedUpdateButton';$line;continue
        }
        if($line -cmatch '^(\$(?:script:)?[A-Za-z][A-Za-z0-9]*)=(New-Object System\.Windows\.Forms\.[A-Za-z]+|\[Windows\.Forms\.Button\]::new\(\)|New-CafeLabel.*)$'){
            $var=$Matches[1];$count++
            if($var.StartsWith('$script:',[StringComparison]::Ordinal)){$names.Add("'"+$var.Substring(8)+"'")}
            if($Matches[2].StartsWith('New-CafeLabel',[StringComparison]::Ordinal)){$line.Replace('=New-CafeLabel','=New-CafeCoreSettingsLabel');continue}
            $line;'$script:CafeCoreSettingsOwned.Add('+$var+')'
            if($var -ceq '$managedUpdateButton'){'$script:CafeCoreSettingsManagedUpdateButton=$managedUpdateButton'}
        }else{$line}
    }
    if($count -ne 33 -or $names.Count -ne 18){throw 'Raw Settings allocation inventory differs.'}
    $marker='# POWERSHELL_GUI'+$nl;$offset=$raw.IndexOf($marker,[StringComparison]::Ordinal)
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    $labels=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-CafeLabel'})
    if($errors.Count -or $labels.Count -ne 1){throw 'Raw Settings label helper differs.'}
    $labelRows=foreach($r in $labels[0].Extent.Text.Split([char]10)){
        $line=$r.TrimEnd([char]13)
        if($line -ceq 'function New-CafeLabel {'){'function New-CafeCoreSettingsLabel {';continue}
        $line;if($line.Trim() -ceq '$label=New-Object System.Windows.Forms.Label'){'    $script:CafeCoreSettingsOwned.Add($label)'}
    }
    $template=([IO.File]::ReadAllText((Join-Path $repo 'launcher/managed/CafeCoreLazySettingsTemplate.txt')).TrimEnd([char]13,[char]10) -replace '\r?\n',$nl)
    $expect=$template.Replace('@@LABEL@@',($labelRows -join $nl)).Replace('@@CONTROLS@@',($rows -join $nl)).Replace('@@NAMES@@',($names -join ','))
    if([regex]::Matches($Text,[regex]::Escape($expect)).Count -ne 1){throw 'Exact Core Settings source or multiplicity differs.'}
    return $Text.Replace($expect,$original)
}
# Strip only the independently reconstructed exact startup worker insertion.
# Keep all existing version, Home Settings and raw-byte isolation assertions.
function Undo-ExactManagedFcSplash([string]$Text){
    $nl=[string][char]13+[string][char]10
    $resource=[IO.File]::ReadAllText((Join-Path $repo 'launcher\managed\CafeManagedFcSplash.cs'),[Text.UTF8Encoding]::new($false,$true)).TrimEnd([char]13,[char]10) -replace '\r?\n',$nl
    $block='// CAFE_ATTESTED_MANAGED_FC_SPLASH_V1'+$nl+$resource+$nl+'// END_CAFE_ATTESTED_MANAGED_FC_SPLASH_V1'+$nl
    $start='try{if([Environment]::UserInteractive -and [Threading.Thread]::CurrentThread.GetApartmentState() -eq ''STA'' -and ($env:CAFE_MANAGED_LAUNCH -ceq ''1'' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq ''1'') -and -not ($env:CAFE_LAUNCHER_TEST_MODE -or $env:CAFE_WEB_ACTION -or $env:CAFE_WEB_REQUEST_ID -or $env:CAFE_WEB_PROGRESS_DIR -or $env:CAFE_HOME_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION) -and -not [Windows.Forms.SystemInformation]::HighContrast){[CafeManagedFcSplash]::Start()}}catch{}'+$nl
    $stop='$form.Add_Paint({try{[CafeManagedFcSplash]::Cancel()}catch{}});$form.Add_FormClosed({try{[CafeManagedFcSplash]::Cancel()}catch{}})'+$nl
    foreach($piece in @($block,$start,$stop)){
        if([regex]::Matches($Text,[regex]::Escape($piece)).Count -ne 1){throw 'Missing, modified or duplicate managed FC splash.'}
        $Text=$Text.Replace($piece,'')
    }
    return $Text
}
function Undo-ExactStartupWorker([string]$Text,[ValidateSet('Core','Home')][string]$Family){
    $Text=Undo-ExactManagedFcSplash $Text
    if($Family -ceq 'Core'){
        if(-not $Text.Contains('Mark-CafeCoreStartupTiming ''PayloadEntry''') -or $Text.Contains('# CAFE_ATTESTED_HOME_LAZY_TOOLS_V1')){throw 'Core startup family markers differ.'}
        $Text=Undo-ExactCoreLazySettings $Text
    }elseif($Text.Contains('Mark-CafeCoreStartupTiming') -or $Text.Contains('# CAFE_ATTESTED_CORE_LAZY_TOOLS_V1') -or $Text.Contains('# CAFE_ATTESTED_CORE_LAZY_SETTINGS_V1')){
        throw 'Core-only startup transform leaked into Home.'
    }
    $Text=Undo-ExactCoreLazyTools $Text $Family
    $lf=[string][char]13+[string][char]10
    $tokens=$null;$errs=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'launcher\managed\CafeManagedStartupProfileWorker.ps1'),[ref]$tokens,[ref]$errs)
    if($errs.Count){throw 'Startup worker fixture parse failed.'}
    $names=@('Initialize-CafeManagedStartupReadType','Get-CafeManagedCancellableStartupHttpBytes','Stop-CafeManagedStartupProfileWorker','Start-CafeInitialProfileRefresh','Complete-CafeInitialProfileRefresh')
    $defs=@($ast.EndBlock.Statements)
    if($defs.Count -ne $names.Count){throw 'Unexpected startup worker fixture inventory.'}
    $pieces=foreach($name in $names){
        $found=@($defs|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
        if($found.Count -ne 1){throw 'Missing startup worker fixture definition.'}
        $found[0].Extent.Text -replace '\r?\n',$lf
    }
    $block='# CAFE_ATTESTED_STARTUP_READ_V1'+$lf+($pieces -join ($lf+$lf))+$lf+'# END_CAFE_ATTESTED_STARTUP_READ_V1'+$lf
    $rewrites=[ordered]@{}
    $rewrites[$block]=''
    $rewrites['function Start-CafeProcessInitialProfileRefresh {']='function Start-CafeInitialProfileRefresh {'
    $rewrites['function Complete-CafeProcessInitialProfileRefresh {']='function Complete-CafeInitialProfileRefresh {'
    $rewrites['if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileInvalid=$true;$script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose();Stop-CafeManagedStartupProfileWorker $script:StartupProfileJob;Remove-Variable StartupProfileJob -Scope Script}']='if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose();Remove-Job $script:StartupProfileJob -Force}'
    # Reverse only exact managed Core diagnostic hooks (the Home/portable
    # package comparison must remain byte-for-byte outside its own inserts).
    if($Text.Contains('Mark-CafeCoreStartupTiming ''PayloadEntry''')){
        $compile="Add-Type -Language CSharp -TypeDefinition @'"+$lf+'using System;'+$lf+'using System.Collections.Concurrent;'
        $rewrites['if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''StartupCompileStart''}'+$lf+$compile]=$compile
        $end="'@"+$lf+'[System.Windows.Forms.Application]::EnableVisualStyles()'
        $rewrites["'@"+$lf+'if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''StartupCompileEnd''}'+$lf+'[System.Windows.Forms.Application]::EnableVisualStyles()']=$end
        $layout='$script:DashboardLayoutTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Dashboard layout'' -Group Startup'
        $rewrites[$layout+$lf+'if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''DashboardLayoutStart''}']=$layout
        $layoutEnd='Complete-CafeTimingOperation -Id $script:DashboardLayoutTimingId -Outcome ''Success'''
        $rewrites['if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''DashboardLayoutEnd''}'+$lf+$layoutEnd]=$layoutEnd
        $rewrites['if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''PayloadEntry''}'+$lf+'# BEGIN CAFE PORTABLE MANAGED REDIRECT']='# BEGIN CAFE PORTABLE MANAGED REDIRECT'
        $rewrites['$form.Add_Shown({'+$lf+'    if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''Shown''}'+$lf+'    Complete-CafeTimingOperation -Id $script:CafeLauncherInitializationTimingId -Outcome ''Success''']='$form.Add_Shown({'+$lf+'    Complete-CafeTimingOperation -Id $script:CafeLauncherInitializationTimingId -Outcome ''Success'''
        $rewrites['$form.Add_Paint({if($null -eq [CafeTimingTrace]::DashboardReadyMs){if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''Paint''};[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()}})']='$form.Add_Paint({if($null -eq [CafeTimingTrace]::DashboardReadyMs){[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()}})'
        $rewrites['function Complete-CafeStartupPart([bool]$Profile){'+$lf+'    if($Profile -and (Test-Path Function:Mark-CafeCoreStartupTiming)){Mark-CafeCoreStartupTiming ''ProfileSettled''}']='function Complete-CafeStartupPart([bool]$Profile){'
        $rewrites['if([CafeTimingTrace]::StartupIsComplete -and $footer -and -not $footer.IsDisposed){$footer.Text=''  CAFE | Checks finished | %TEMP%\CafeLauncher.log'';if(Test-Path Function:Set-CafeCoreStartupTimingAccessible){Mark-CafeCoreStartupTiming ''ChecksSettled'';Set-CafeCoreStartupTimingAccessible $footer $script:CloudReadSource}}']='if([CafeTimingTrace]::StartupIsComplete -and $footer -and -not $footer.IsDisposed){$footer.Text=''  CAFE | Checks finished | %TEMP%\CafeLauncher.log''}'
    }
    if(-not $Text.Contains('# CAFE_ATTESTED_MANAGED_LAZY_NATIVE_V1') -or -not $Text.Contains('# CAFE_ATTESTED_MANAGED_LAZY_EDITOR_V1')){throw 'Managed deferred native/editor insertions missing.'}
    if($Text.Contains('# CAFE_ATTESTED_MANAGED_LAZY_NATIVE_V1')){
        $raw=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
        $start='$script:NativeHelperInitializationTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Display and NVIDIA helper initialization'' -Group Startup'
        $end='Complete-CafeTimingOperation -Id $script:NativeHelperInitializationTimingId -Outcome ''Success'''
        $at=$raw.IndexOf($start,[StringComparison]::Ordinal);$finish=$raw.IndexOf($end,$at,[StringComparison]::Ordinal)+$end.Length
        if($at -lt 0 -or $finish -le $at){throw 'Missing raw native helper fixture.'}
        $original=$raw.Substring($at,$finish-$at)
        $a=[Management.Automation.Language.Parser]::ParseInput($original,[ref]$tokens,[ref]$errs);$stmts=@($a.EndBlock.Statements)
        if($errs.Count -or $stmts.Count -ne 5){throw 'Unexpected native helper fixture syntax.'}
        $expected=@('# CAFE_ATTESTED_MANAGED_LAZY_NATIVE_V1','$script:CafeDeferredNativeAttempts=@{}','function Initialize-CafeDeferredNativeHelper {','param([ValidateSet(''Display'',''Color'',''NvApi'')][string]$Kind)','if($script:CafeDeferredNativeAttempts.ContainsKey($Kind)){return}','$script:CafeDeferredNativeAttempts[$Kind]=$true','$timing=Start-CafeTimingOperation -Type ''Local'' -Name (''Native helper on demand: ''+$Kind) -Group Later','switch($Kind){')
        $names=@('Display','Color','NvApi')
        foreach($i in 0..2){
            if($stmts[$i+1] -isnot [Management.Automation.Language.TryStatementAst]){throw 'Native fixture missing exact original try block.'}
            $expected+=@(("'"+$names[$i]+"' {"),($stmts[$i+1].Extent.Text -replace '\r?\n',$lf),'}')
        }
        $expected+=@('}','$typeName=switch($Kind){''Display''{''FabDisplayNative''};''Color''{''FabDisplayColorNative''};''NvApi''{''FabNvApi''}}','Complete-CafeTimingOperation -Id $timing -Outcome $(if($typeName -as [type]){''Success''}else{''Failed''})','}','# END_CAFE_ATTESTED_MANAGED_LAZY_NATIVE_V1')
        $rewrites[($expected -join $lf)]=$original
        $rewrites['function Start-ColorWatch {'+$lf+'    Initialize-CafeDeferredNativeHelper NvApi']='function Start-ColorWatch {'
        $scan='function Get-NvidiaCompatibilityScan {'+$lf+'    param([int]$Width=1920,[int]$Height=1080,[int]$RefreshHz=360)'
        $rewrites[$scan+$lf+'    Initialize-CafeDeferredNativeHelper Display'+$lf+'    Initialize-CafeDeferredNativeHelper NvApi']=$scan
        $rewrites['function Apply-NvidiaDesktopColorSettings {'+$lf+'    Initialize-CafeDeferredNativeHelper Color']='function Apply-NvidiaDesktopColorSettings {'
    }
    if($Text.Contains('# CAFE_ATTESTED_MANAGED_LAZY_EDITOR_V1')){
        $raw=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
        $marker='# POWERSHELL_GUI'+$lf
        $at=$raw.IndexOf($marker,[StringComparison]::Ordinal)
        if($at -lt 0){throw 'Missing raw launcher marker.'}
        $a=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($at+$marker.Length),[ref]$tokens,[ref]$errs)
        $nodes=@($a.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.IfStatementAst] -and
            $_.Extent.Text.StartsWith("if (-not ('CafeEditorScrollComboBox' -as [type])) {",[StringComparison]::Ordinal)})
        if($errs.Count -or $nodes.Count -ne 1 -or $nodes[0].Clauses.Count -ne 1 -or $nodes[0].ElseClause){throw 'Exact raw editor block unavailable.'}
        $original=$nodes[0].Extent.Text
        $expected=@(
            '# CAFE_ATTESTED_MANAGED_LAZY_EDITOR_V1',
            '$script:CafeDeferredEditorAttempted=$false',
            'function Initialize-CafeDeferredEditorHelper {',
            '$typeNames=@(''CafeEditorScrollComboBox'',''CafeEditorScrollNumericUpDown'',''CafeEditorScrollTextBox'',''CafeEditorWheelScroll'',''CafeProfileEditorWheelMessageFilter'')',
            'if(-not @($typeNames|Where-Object {-not ($_ -as [type])}).Count){return}',
            'if($script:CafeDeferredEditorAttempted){throw ''Profile editor UI helper is unavailable. Restart Cafe to retry.''}',
            '$script:CafeDeferredEditorAttempted=$true',
            '$timing=Start-CafeTimingOperation -Type ''Local'' -Name ''Profile editor UI helper on demand'' -Group Later',
            'try{',
            $original,
            'if(@($typeNames|Where-Object {-not ($_ -as [type])}).Count){throw ''Editor helper types missing.''}',
            'Complete-CafeTimingOperation -Id $timing -Outcome ''Success''',
            '}catch{',
            'Complete-CafeTimingOperation -Id $timing -Outcome ''Failed''',
            'Write-Log (''Profile editor UI helper initialization failed: ''+$_.Exception.Message) ''ERROR''',
            'throw ''Profile editor UI helper is unavailable. Restart Cafe to retry.''',
            '}',
            '}',
            '# END CAFE_ATTESTED_MANAGED_LAZY_EDITOR_V1'
        )
        $rewrites[($expected -join $lf)]=$original
        $caller='function Show-ProfileEditor {'+$lf+'    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$CaptureOnOpen,[scriptblock]$DashboardObserver)'+$lf+'    if(-not $script:GamingProfiles.Contains($ProfileName)){throw "Unknown profile: $ProfileName"}'
        $rewrites[$caller+$lf+'    Initialize-CafeDeferredEditorHelper']=$caller
    }
    foreach($key in $rewrites.Keys){
        if([regex]::Matches($Text,[regex]::Escape($key)).Count -ne 1){throw 'Unexpected startup injection bytes or multiplicity.'}
        $Text=$Text.Replace($key,$rewrites[$key])
    }
    $Text
}
try{
    & (Join-Path $PSScriptRoot 'Test-CafeManagedFcSplash.ps1')
    $fixtures=@{}
    foreach($family in @('Core','Home')){
        $path=Join-Path $temp $family
        $output=& $producer -SourceDirectory $repo -OutputDirectory $path -PrepareAttestation -CoreOnly:($family -ceq 'Core')
        if($output.Status -cne 'NeedsGitHubAttestation' -or @(Get-ChildItem -LiteralPath $path -Force).Count -ne 2){throw 'Unexpected unsigned preparation output.'}
        $actual=$output.Version
        $policy=& $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v '2025.01.01.1' ('1'*40)} $family $actual
        if($policy.sourceRef -cne ('refs/tags/'+$output.Tag) -or $policy.repository -cne 'fabjoncela/Cs-script' -or
           $policy.workflow -cne '.github/workflows/cafe-managed-github-release.yml' -or $policy.signerSha -cne ('1'*40)){throw 'Policy identity mismatch.'}
        $manifest=[IO.File]::ReadAllBytes((Join-Path $path ($policy.stem+'.manifest.json')))
        $package=[IO.File]::ReadAllBytes((Join-Path $path ($policy.stem+'.zip')))
        $null=& $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $manifest $package $policy $actual
        $fixtures[$family]=@{Manifest=$manifest;Package=$package;Policy=$policy;Version=$actual}
        Reject { & $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v $v ('1'*40)} $family $actual } 'equal version'
        Reject { & $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v '2099.01.01.1' ('1'*40)} $family $actual } 'older version'
        Reject { & $m {param($f,$v) Get-CafeGitHubRuntimePolicy $f $v '' 'invalid'} $family $actual } 'invalid source SHA'
        Reject { & $m {param($a,$b,$p) Assert-CafeRuntimeInventory $a $b $p '2099.01.01.1'} $manifest $package $policy } 'wrong release version'
        $tampered=[byte[]]$package.Clone()
        $tampered[0]=$tampered[0] -bxor 1
        Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $manifest $tampered $policy $actual } 'tampered ZIP'
        $bad=[byte[]]$manifest.Clone()
        $bad[0]=[byte][char]'['
        Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $bad $package $policy $actual } 'tampered manifest'
    }
    foreach($family in @('Core','Home')){
        $actual=$fixtures[$family]
        $wrong=if($family -ceq 'Core'){$fixtures.Home.Policy}else{$fixtures.Core.Policy}
        Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $actual.Manifest $actual.Package $wrong $actual.Version } 'cross-family substitution'
    }
    $sourceBat=Join-Path $repo 'cafe.bat'
    $before=(Get-FileHash -LiteralPath $sourceBat).Hash
    $coreNext='2098.01.01.2'
    $baseVersion=$fixtures.Core.Version
    $coreDir=Join-Path $temp 'isolated-core-package'
    $coreOffer=& $producer -SourceDirectory $repo -OutputDirectory $coreDir -PrepareAttestation -CoreOnly -CorePackageVersion $coreNext
    if($coreOffer.Status -cne 'NeedsGitHubAttestation' -or $coreOffer.Version -cne $coreNext -or
       $coreOffer.Tag -cne ('cafe-github-core-v'+$coreNext) -or (Get-FileHash -LiteralPath $sourceBat).Hash -cne $before){
        throw 'A separate Core version changed the regular Cafe source or used the wrong tag.'
    }
    $newCoreManifest=[IO.File]::ReadAllBytes((Join-Path $coreDir 'cafe-core-runtime.manifest.json'))
    $newCoreZip=[IO.File]::ReadAllBytes((Join-Path $coreDir 'cafe-core-runtime.zip'))
    $newCorePolicy=& $m {param($v,$floor) Get-CafeGitHubRuntimePolicy 'Core' $v $floor ('1'*40)} $coreNext $baseVersion
    $newCore=& $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $newCoreManifest $newCoreZip $newCorePolicy $coreNext
    $marker='# CAFE_RELEASE='+$coreNext
    $newCoreText=Undo-ExactStartupWorker ([Text.Encoding]::UTF8.GetString($newCore['cafe.bat'])) Core
    if($newCore.Count -ne 1 -or $newCoreText.Replace($marker,('# CAFE_RELEASE='+$baseVersion)) -cne [IO.File]::ReadAllText($sourceBat)){
        throw 'A separate Core package version changed unrelated launcher bytes.'
    }
    Reject { & $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $newCoreManifest $newCoreZip $newCorePolicy $baseVersion } 'separate Core package with mismatched version'
    Reject { & $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'old-core-override') -PrepareAttestation -CoreOnly -CorePackageVersion $baseVersion } 'equal Core override version'
    Reject { & $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'downgraded-core-override') -PrepareAttestation -CoreOnly -CorePackageVersion '2020.01.01.1' } 'downgraded Core override version'
    Reject { & $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'cross-family-core-override') -PrepareAttestation -CorePackageVersion $coreNext } 'Core version on a Home build'
    Reject { & $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'dual-family-override') -PrepareAttestation -CoreOnly -CorePackageVersion $coreNext -HomePackageVersion $coreNext } 'both family overrides on one package'
    Reject { & $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'detached-core-override') -PrepareDetached -PublicKeyPath $sourceBat -CoreOnly -CorePackageVersion $coreNext } 'override on the legacy preparation route'
    'PASS: exact separate Core version, preserved portable BAT bytes, no Home payload, and strict family/version checks.'
    $isolated=Join-Path $temp 'isolated-home'
    $next='2098.01.01.1'
    $offer=& $producer -SourceDirectory $repo -OutputDirectory $isolated -PrepareAttestation -HomePackageVersion $next
    if($offer.Version -cne $next -or $offer.Tag -cne ('cafe-github-home-v'+$next) -or (Get-FileHash -LiteralPath $sourceBat).Hash -cne $before){throw 'A Home pilot changed the regular Cafe source or used the wrong tag.'}
    $manifest=[IO.File]::ReadAllBytes((Join-Path $isolated 'cafe-home-runtime.manifest.json'))
    $zip=[IO.File]::ReadAllBytes((Join-Path $isolated 'cafe-home-runtime.zip'))
    $policy=& $m {param($v) Get-CafeGitHubRuntimePolicy 'Home' $v '2025.01.01.1' ('1'*40)} $next
    $built=& $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $manifest $zip $policy $next
    $candidateBat=[Text.Encoding]::UTF8.GetString($built['cafe.bat'])
    $sourceText=[IO.File]::ReadAllText($sourceBat)
    $restored=(Undo-ExactStartupWorker $candidateBat Home).Replace('# CAFE_RELEASE='+$next,('# CAFE_RELEASE='+$fixtures.Home.Version))
    Reject {Undo-ExactStartupWorker ($candidateBat.Replace('ShowWindow(window,4)','ShowWindow(window,5)')) Home} 'changed native FC visual bytes'
    Reject {Undo-ExactStartupWorker ($candidateBat.Replace('// CAFE_ATTESTED_MANAGED_FC_SPLASH_V1','// CHANGED_SPLASH')) Home} 'missing native FC marker'
    Reject {Undo-ExactStartupWorker $candidateBat Core} 'Home Tools cannot be reconstructed as Core'
    Reject {Undo-ExactStartupWorker ($candidateBat.Replace('# CAFE_ATTESTED_HOME_LAZY_TOOLS_V1','# CAFE_ATTESTED_CORE_LAZY_TOOLS_V1')) Home} 'wrong Home Tools marker'
    Reject {Undo-ExactStartupWorker ($candidateBat.Replace('New-Tile "Steam" 1 { Start-DetectedSteam }','New-Tile "Steam" 1 { Show-PCDiagnostics }')) Home} 'changed Home Tools callback'
    $begin='# CAFE_GITHUB_HOME_STARTER_SETTINGS_PAYLOAD'
    $end='# END_CAFE_GITHUB_HOME_STARTER_SETTINGS_PAYLOAD'
    $strip='(?ms)'+[regex]::Escape($begin)+'\r\n.*?^'+[regex]::Escape($end)+'\r\n'
    $diffMarker=($begin+([string][char]13+[string][char]10))
    if([regex]::Matches($restored,$strip).Count -ne 1 -or
       [regex]::Replace($restored,$strip,$diffMarker) -cne $sourceText){
        throw 'Home build changed outside the release version and fixed Settings payload.'
    }
    foreach($definition in @('Show-CafeManagedHomeStarterSettings','Invoke-CafeManagedHomeStarterMaintenance','Invoke-CafeManagedStarterLocalRetirement')){
        if($candidateBat -cnotmatch ('(?m)^function '+[regex]::Escape($definition)+'\b')){throw "Missing packaged Settings method: $definition"}
    }
    if($candidateBat -cmatch '(?m)^function Open-CafeHomeStarterPilotControl\b'){throw 'Packaged the legacy Settings enrollment entry.'}
    $coreFixture=$fixtures.Core
    $coreFiles=& $m {param($a,$b,$p,$v) Assert-CafeRuntimeInventory $a $b $p $v} $coreFixture.Manifest $coreFixture.Package $coreFixture.Policy $coreFixture.Version
    if((Undo-ExactStartupWorker ([Text.Encoding]::UTF8.GetString($coreFiles['cafe.bat'])) Core) -cne $sourceText){throw 'Core build changed its source or gained Home-only Settings.'}
    & {
        $tokens=$null;$errs=$null
        $payload=$candidateBat.Substring([regex]::Match($candidateBat,'(?m)^# POWERSHELL_GUI\r?$').Index)
        $ast=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$tokens,[ref]$errs)
        if($errs.Count){throw 'Packaged Settings payload does not parse.'}
        foreach($name in @('Test-CafeManagedStarterSettingsAvailable','Show-CafeManagedHomeStarterSettings','Invoke-CafeManagedHomeStarterMaintenance')){
            $found=@($ast.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
            if($found.Count -ne 1){throw "Expected one packaged entry: $name"}
            . ([scriptblock]::Create($found[0].Extent.Text))
        }
        $beforeTest=$env:CAFE_LAUNCHER_TEST_MODE
        $beforeManaged=$env:CAFE_MANAGED_LAUNCH
        $beforeShared=$env:CAFE_SHARED_VERIFIED_PAYLOAD
        $beforeFaceit=Get-Variable FaceitDeviceSettings -Scope Script -ErrorAction SilentlyContinue
        $beforeCafeTest=Get-Variable CafeLauncherTestMode -Scope Script -ErrorAction SilentlyContinue
        try{
            $env:CAFE_LAUNCHER_TEST_MODE=$null
            $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
            $env:CAFE_MANAGED_LAUNCH='1'
            $script:FaceitDeviceSettings=@{Environment='HomePC'}
            $script:CafeLauncherTestMode=$false
            if(Test-CafeManagedStarterSettingsAvailable){throw 'A managed marker alone exposed Settings.'}
            $gateState=@{Ready=$false}
            function Test-CafeGitHubHomeSettingsLaunch {return $gateState.Ready}
            if((Invoke-CafeManagedHomeStarterMaintenance $null Probe) -cne 'Unavailable'){throw 'Failed route entered Settings.'}
            $gateState.Ready=$true
            if(-not (Test-CafeManagedStarterSettingsAvailable)){throw 'Verified Home route did not expose the Settings button.'}
            $script:FaceitDeviceSettings.Environment='InternetCafe'
            if(Test-CafeManagedStarterSettingsAvailable){throw 'Core mode exposed Settings.'}
            $script:FaceitDeviceSettings.Environment='HomePC'
            $env:CAFE_SHARED_VERIFIED_PAYLOAD='1'
            if(Test-CafeManagedStarterSettingsAvailable){throw 'Shared portable launch exposed Settings.'}
            $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
            $env:CAFE_LAUNCHER_TEST_MODE='1'
            if(Test-CafeManagedStarterSettingsAvailable){throw 'Test launcher exposed Settings.'}
        }finally{
            $env:CAFE_LAUNCHER_TEST_MODE=$beforeTest
            $env:CAFE_MANAGED_LAUNCH=$beforeManaged
            $env:CAFE_SHARED_VERIFIED_PAYLOAD=$beforeShared
            if($beforeFaceit){$script:FaceitDeviceSettings=$beforeFaceit.Value}else{Remove-Variable FaceitDeviceSettings -Scope Script}
            if($beforeCafeTest){$script:CafeLauncherTestMode=$beforeCafeTest.Value}else{Remove-Variable CafeLauncherTestMode -Scope Script}
        }
    }
    Reject {& $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'wrong-core') -PrepareAttestation -CoreOnly -HomePackageVersion $next} 'core cannot change version with Home option'
    Reject {& $producer -SourceDirectory $repo -OutputDirectory (Join-Path $temp 'wrong-age') -PrepareAttestation -HomePackageVersion $fixtures.Home.Version} 'Home package cannot reuse source version'
    # Regression: the old signing route must still require an authentic RSA
    # signature and reject an attestation-preparation directory.
    $key=[Security.Cryptography.RSA]::Create(2048)
    try{
        $private=Join-Path $temp 'fixture-private.xml'
        $public=Join-Path $temp 'fixture-public.xml'
        [IO.File]::WriteAllText($private,$key.ToXmlString($true))
        [IO.File]::WriteAllText($public,$key.ToXmlString($false))
        foreach($family in @('Core','Home')){
            $core=$family -ceq 'Core'
            Reject {& $producer -ReleaseDirectory (Join-Path $temp $family) -PublicKeyPath $public -CoreOnly:$core} 'old route accepted unattested preparation'
            $signed=Join-Path $temp ('signed-'+$family)
            $result=& $producer -SourceDirectory $repo -OutputDirectory $signed -SigningKeyPath $private -PublicKeyPath $public -CoreOnly:$core
            $verified=& $producer -ReleaseDirectory $signed -PublicKeyPath $public -CoreOnly:$core
            if($verified.version -cne $result.version){throw 'Legacy signer lost version identity.'}
        }
    }finally{$key.Dispose()}
    # Confirm the native verifier reads the exact held byte stream.
    $bytes=[byte[]]@(0,1,2,255)
    $stream=[IO.MemoryStream]::new($bytes,$false)
    try{
        $got=& $m {param($s) Get-CafeRuntimeBytes $s} $stream
        if($got.Length -ne 4 -or $got[3] -ne 255){throw 'Held stream was not read accurately.'}
    }finally{$stream.Dispose()}
    'PASS: both exact runtime package inventories, independent tag identities, invalid commit, downgrade/equal version, tampered/cross-family payload rejection and legacy RSA route regression. No cryptographic GitHub proof or installation simulated.'
    if($env:OS -ceq 'Windows_NT'){
        $trust=Join-Path $temp 'trust'
        $null=[IO.Directory]::CreateDirectory($trust)
        $exe=Join-Path $trust 'gh.exe'
        $root=Join-Path $trust 'trusted-root.jsonl'
        [IO.File]::WriteAllText($exe,'inert unsigned fixture')
        [IO.File]::WriteAllText($root,'fixture root')
        $dir=Join-Path $temp 'Core'
        $proof=Join-Path $dir 'runtime-proof.jsonl'
        [IO.File]::WriteAllText($proof,'fixture proof')
        $args=@{Family='Core';Version=$fixtures.Core.Version;MinimumVersion='2025.01.01.1';SourceSha=('1'*40);
            ReleaseDirectory=$dir;VerifierPath=$exe;TrustedRootPath=$root;
            IndependentVerifierSha256=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant();
            IndependentRootSha256=(Get-FileHash -LiteralPath $root).Hash.ToLowerInvariant()}
        Reject {Test-CafeGitHubRuntimeRelease @args} 'unsigned verifier'
        $trustModule=& $m {$script:TrustModule}
        & $trustModule {
            function script:Get-AuthenticodeSignature {param($LiteralPath) @{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}}
            function script:Invoke-CafeRuntimeAttestationVerifierPair {
                param($Verifier,$Policy,$Manifest,$Package,$Root,$Proof,$Folder)
                if($Manifest -ceq $Package){throw 'Runtime proof subjects must be separate.'}
                foreach($subject in @($Manifest,$Package)){
                    $arguments=Get-CafeAttestationArguments $Policy $subject $Root $Proof
                    foreach($required in @('fabjoncela/Cs-script','fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml','--signer-digest','--source-digest','--deny-self-hosted-runners','https://token.actions.githubusercontent.com','https://slsa.dev/provenance/v1',('"'+$subject+'"'))){
                        if($arguments -cnotcontains $required){throw 'Missing proof argument.'}
                    }
                }
                return $true
            }
        }
        if((Test-CafeGitHubRuntimeRelease @args).Status -cne 'VerifiedReviewOnly'){throw 'Mocked proof did not reach inventory check.'}
        $accepted=& $m {param($inputs) Open-CafeGitHubRuntimeInputs @inputs} $args
        if($accepted.ManifestBytes -isnot [byte[]] -or $accepted.PackageBytes -isnot [byte[]] -or $accepted.ProofBytes -isnot [byte[]] -or
           [Convert]::ToBase64String($accepted.ManifestBytes) -cne [Convert]::ToBase64String($fixtures.Core.Manifest) -or
           [Convert]::ToBase64String($accepted.PackageBytes) -cne [Convert]::ToBase64String($fixtures.Core.Package) -or
           [Text.Encoding]::UTF8.GetString($accepted.ProofBytes) -cne 'fixture proof'){
            throw 'The internal verifier did not return the exact held package, manifest, and proof bytes.'
        }
        if((Get-Command Open-CafeGitHubRuntimeInputs -ErrorAction SilentlyContinue) -or
           (Test-CafeGitHubRuntimeRelease @args).PSObject.Properties.Name -contains 'PackageBytes'){
            throw 'The internal verified-input reader must not be exposed as a public installer or receipt.'
        }

        # Persistence never activates an update. The copied artifacts must
        # still pass policy independently; a prior receipt or folder is no proof.
        $stageRoot=Join-Path $temp ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($stageRoot)
        $stage=Save-CafeGitHubRuntimeReviewStage @args -ReviewDirectory $stageRoot
        if($stage.Status -cne 'ProofVerifiedStagedNotActivated' -or
           (Test-Path -LiteralPath (Join-Path $stageRoot 'current.json')) -or
           (Test-Path -LiteralPath (Join-Path $stage.Directory 'cafe.bat')) -or
           (Test-Path -LiteralPath (Join-Path $stage.Directory 'HomeRemote.ps1')) -or
           @(Get-ChildItem -LiteralPath $stage.Directory -Force).Count -ne 3){throw 'Stage is not an inert exact package inventory.'}
        Reject {Save-CafeGitHubRuntimeReviewStage @args -ReviewDirectory $stageRoot} 'attempt to overwrite an existing verified stage'
        Reject {Save-CafeGitHubRuntimeReviewStage @args -ReviewDirectory $temp} 'non-review destination'
        $readArgs=$args.Clone()
        $readArgs.ReleaseDirectory=$stage.Directory
        if((Test-CafeGitHubRuntimeRelease @readArgs).Status -cne 'VerifiedReviewOnly'){throw 'Could not reverify a persisted stage.'}
        [IO.File]::AppendAllText((Join-Path $stage.Directory 'cafe-core-runtime.zip'),'tamper')
        Reject {Test-CafeGitHubRuntimeRelease @readArgs} 'modified persisted stage'
        $readyCount=@(Get-ChildItem -LiteralPath $stageRoot -Force).Count
        if($readyCount -ne 1){throw 'Collision or refusal left unexpected staging files.'}
        $stageRoot=Join-Path $temp ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($stageRoot)
        foreach($family in @('Core','Home')){
            $familyArgs=$args.Clone()
            $familyArgs.Family=$family
            $familyArgs.Version=$fixtures[$family].Version
            $familyArgs.ReleaseDirectory=Join-Path $temp $family
            [IO.File]::WriteAllText((Join-Path $familyArgs.ReleaseDirectory 'runtime-proof.jsonl'),'fixture proof')
            $slot=Save-CafeGitHubRuntimePilotSlot @familyArgs -ReviewDirectory $stageRoot
            $check=$familyArgs.Clone()
            $check.Remove('ReleaseDirectory')
            $check.SlotDirectory=$slot.Directory
            if((Test-CafeGitHubRuntimePilotSlot @check).Status -cne 'ProofVerifiedSlotNotActivated' -or
               (Test-Path -LiteralPath (Join-Path $slot.Directory 'HomeRemote.ps1')) -ne ($family -ceq 'Home') -or
               (Test-Path -LiteralPath (Join-Path $stageRoot 'current.json'))){throw 'Wrong isolated runtime slot family or state.'}
            Reject {Save-CafeGitHubRuntimePilotSlot @familyArgs -ReviewDirectory $stageRoot} 'existing materialized slot'
            $exeFile=Join-Path $slot.Directory 'cafe.bat'
            $bytes=[IO.File]::ReadAllBytes($exeFile)
            $original=$bytes[0]
            $bytes[0]=$bytes[0] -bxor 1
            [IO.File]::WriteAllBytes($exeFile,$bytes)
            Reject {Test-CafeGitHubRuntimePilotSlot @check} 'changed extracted bytes with unchanged proof'
            $bytes[0]=$original
            [IO.File]::WriteAllBytes($exeFile,$bytes)
            [IO.File]::WriteAllText((Join-Path $slot.Directory 'extra.ps1'),'inert fixture')
            Reject {Test-CafeGitHubRuntimePilotSlot @check} 'extra unapproved extracted file'
        }
        # Real on-disk transactions for three generated Home versions; the
        # verifier is still the disposable fixture above, never production trust.
        $selection=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubPilotSelection.psm1') -PassThru -DisableNameChecking
        $slotRoot=Join-Path $temp ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($slotRoot)
        $fakeSource=Join-Path $temp 'version-fixture'
        $null=[IO.Directory]::CreateDirectory((Join-Path $fakeSource 'home-remote'))
        Copy-Item -LiteralPath (Join-Path $repo 'home-remote/HomeRemote.ps1') -Destination (Join-Path $fakeSource 'home-remote/HomeRemote.ps1')
        foreach($leaf in @('home-remote/managed/CafeManagedHomeStarterSettings.ps1',
                           'launcher/managed/CafeManagedStartupProfileWorker.ps1',
                           'launcher/managed/CafeManagedFcSplash.cs',
                           'launcher/managed/CafeCoreLazyToolsTemplate.txt',
                           'home-remote/start-broker-review/Open-CafeHomeStarterPilotSettings.ps1')){
            $copy=Join-Path $fakeSource $leaf
            $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($copy))
            Copy-Item -LiteralPath (Join-Path $repo $leaf) -Destination $copy
        }
        $enc=[Text.UTF8Encoding]::new($false,$true)
        $bat=$enc.GetString([IO.File]::ReadAllBytes((Join-Path $repo 'cafe.bat')))
        $versions=@('2027.01.01.1','2027.01.01.2','2027.01.01.3')
        $sources=@{}
        foreach($v in $versions){
            $sources[$v]='1'*40
            $body=[regex]::Replace($bat,'(?m)^# CAFE_RELEASE=[^\r\n]+',('# CAFE_RELEASE='+$v))
            [IO.File]::WriteAllBytes((Join-Path $fakeSource 'cafe.bat'),$enc.GetBytes($body))
            $build=Join-Path $temp ('build-'+$v)
            $null=& $producer -SourceDirectory $fakeSource -OutputDirectory $build -PrepareAttestation
            [IO.File]::WriteAllText((Join-Path $build 'runtime-proof.jsonl'),'fixture proof')
            $slotArgs=$args.Clone()
            $slotArgs.Family='Home'
            $slotArgs.Version=$v
            $slotArgs.ReleaseDirectory=$build
            $null=Save-CafeGitHubRuntimePilotSlot @slotArgs -ReviewDirectory $slotRoot
        }
        $selectArgs=$args.Clone()
        foreach($keyName in @('Family','Version','SourceSha','ReleaseDirectory')){$selectArgs.Remove($keyName)}
        $selectArgs.Family='Home'
        $selectArgs.ScratchRoot=$slotRoot
        $selectArgs.IndependentSources=$sources
        $start=Update-CafeGitHubPilotSelection @selectArgs -Operation Initialize -Version $versions[0]
        if($start.Status -cne 'DisposableSelectionOnly' -or $start.Confirmed -cne $versions[0]){throw 'Initial pilot selection failed.'}
        $next=Update-CafeGitHubPilotSelection @selectArgs -Operation Begin -Version $versions[1]
        if($next.Confirmed -cne $versions[0] -or $next.Pending -cne $versions[1]){throw 'Pending slot displaced the fallback.'}
        Reject {Update-CafeGitHubPilotSelection @selectArgs -Operation Begin -Version $versions[2]} 'second unfinished candidate'
        [IO.File]::AppendAllText((Join-Path $slotRoot ('cafe-home-runtime-'+$versions[1]+'/HomeRemote.ps1')),'tampered')
        Reject {Update-CafeGitHubPilotSelection @selectArgs -Operation ConfirmFixture -Version $versions[1]} 'confirm a modified candidate'
        $back=Update-CafeGitHubPilotSelection @selectArgs -Operation Rollback -Version $versions[1]
        if($back.Confirmed -cne $versions[0] -or $back.Pending -or $back.HighWater -cne $versions[1]){throw 'Rollback lost the confirmed fallback or high-water mark.'}
        Reject {Update-CafeGitHubPilotSelection @selectArgs -Operation Begin -Version $versions[1]} 'retry below high-water mark'
        $null=Update-CafeGitHubPilotSelection @selectArgs -Operation Begin -Version $versions[2]
        if(-not $RuntimeIntakeOnly){
            $case=@{Child=$null;Mode='stale';Reads=0;Digest='';Started=0L;Requested=0L;TicketUtc=0L;TicketReady=$false}
            $exe51=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
            $restart={
                param($release,$requested)
                $case.Requested=$requested;$case.TicketReady=$false;$case.TicketUtc=0L
                $case.Digest=(Get-FileHash -LiteralPath $release.AgentPath).Hash.ToLowerInvariant()
                # The fixture uses native Windows creation ticks, which can
                # round down relative to the supervisor's request timestamp.
                Start-Sleep -Milliseconds 50
                $case.Child=Start-Process -FilePath $exe51 -ArgumentList '-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 20"' -WindowStyle Hidden -PassThru
                $case.Started=$case.Child.StartTime.ToUniversalTime().Ticks
                # Native Process.StartTime can briefly be a few milliseconds
                # ahead of UtcNow on the hosted clock. Wait for genuine UTC to
                # catch up (plus a small sampling margin), never alter ticks.
                $clock=[Diagnostics.Stopwatch]::StartNew()
                do{
                    $case.TicketUtc=[datetime]::UtcNow.Ticks
                    if($case.TicketUtc -ge ($case.Started+[TimeSpan]::FromMilliseconds(50).Ticks)){break}
                    if($case.Child.HasExited -or $clock.Elapsed.TotalSeconds -ge 2){break}
                    Start-Sleep -Milliseconds 10
                }while($true)
                $case.TicketReady=($case.Started -ge $requested -and $case.TicketUtc -ge ($case.Started+[TimeSpan]::FromMilliseconds(50).Ticks) -and -not $case.Child.HasExited)
                if(-not $case.TicketReady){throw 'Native fixture process clock did not settle before ticket return.'}
                [pscustomobject]@{ProcessId=$case.Child.Id;ProcessStartedUtcTicks=$case.Started}
            }.GetNewClosure()
            $health={
                param($release)
                if($case.Child.HasExited){return}
                $case.Reads++
                $poll=[datetime]::UtcNow.Ticks
                $pidValue=$case.Child.Id
                $digest=$case.Digest
                if($case.Mode -ceq 'stale' -or $case.Reads -eq 1){$poll=$case.Started-1}
                elseif($case.Reads -eq 2){$pidValue++}
                elseif($case.Reads -eq 3){$digest='0'*64}
                [pscustomobject]@{BuildVersion=$release.Version;AgentSha256=$digest;Connected=$true;
                    ProcessId=$pidValue;ProcessStartedUtcTicks=$case.Started;LastSuccessfulPollUtcTicks=$poll}
            }.GetNewClosure()
            $adapter=@{RestartExpected=$restart;ReadHealth=$health}
            try{
                Reject {Update-CafeGitHubPilotSelection @selectArgs -Operation ConfirmFixture -Version $versions[2] -FixtureLifecycle $adapter} 'stale check-in'
                if(-not $case.TicketReady -or $case.Reads -lt 1){throw ('Stale fixture did not reach native health validation. Ready={0}; reads={1}; creationMinusRequestTicks={2}; ticketUtcMinusCreationTicks={3}' -f $case.TicketReady,$case.Reads,($case.Started-$case.Requested),($case.TicketUtc-$case.Started))}
                $still=Update-CafeGitHubPilotSelection @selectArgs -Operation Read
                if($still.Confirmed -cne $versions[0] -or $still.Pending -cne $versions[2]){throw 'Failed health prematurely committed the upgrade.'}
            }finally{
                if($case.Child){try{if(-not $case.Child.HasExited){$case.Child.Kill()};$null=$case.Child.WaitForExit(5000)}finally{$case.Child.Dispose();$case.Child=$null}}
            }
            $case.Mode='healthy'
            $case.Reads=0
            try{
                try{$confirmed=Update-CafeGitHubPilotSelection @selectArgs -Operation ConfirmFixture -Version $versions[2] -FixtureLifecycle $adapter}
                catch{throw ('Healthy fixture confirmation refused. Ready={0}; reads={1}; creationMinusRequestTicks={2}; ticketUtcMinusCreationTicks={3}' -f $case.TicketReady,$case.Reads,($case.Started-$case.Requested),($case.TicketUtc-$case.Started))}
                if($case.Reads -lt 4 -or $confirmed.Confirmed -cne $versions[2] -or $confirmed.Pending -or $confirmed.HighWater -cne $versions[2]){throw 'Confirmation ignored process identity or fresh check-in.'}
            }finally{
                if($case.Child){try{if(-not $case.Child.HasExited){$case.Child.Kill()};$null=$case.Child.WaitForExit(5000)}finally{$case.Child.Dispose();$case.Child=$null}}
            }
            'PASS: disposable Windows worker PID and start time; stale, wrong-process and wrong-build health rejected before confirmation. No paired agent or task changed.'
        }
        & $m {
            param($folder)
            $script:FixturePublishedFolder=$folder
            $script:FixturePublishedMismatch=$false
            function script:Resolve-CafeImmutableGitHubRuntime {
                param($Family,$Version,$MinimumVersion)
                $assets=@{}
                foreach($name in @('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl')){
                    $file=Get-Item -LiteralPath (Join-Path $script:FixturePublishedFolder $name)
                    $hash=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant()
                    if($script:FixturePublishedMismatch -and $name -ceq 'runtime-proof.jsonl'){$hash='0'*64}
                    $assets[$name]=@{Bytes=$file.Length;Sha256=$hash;
                        Uri=[uri]('https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-core-v'+$Version+'/'+$name)}
                }
                [pscustomobject]@{SourceSha=('1'*40);Tag=('cafe-github-core-v'+$Version);Assets=$assets;Version=$Version}
            }
        } $dir
        $publishedArgs=$args.Clone()
        $publishedArgs.Remove('SourceSha')
        if((Test-CafePublishedGitHubRuntime @publishedArgs).Status -cne 'PublishedProofVerifiedNotInstalled'){
            throw 'Immutable release metadata and verified bytes did not compose.'
        }
        & $m {$script:FixturePublishedMismatch=$true}
        Reject {Test-CafePublishedGitHubRuntime @publishedArgs} 'proof bytes differ from immutable published assets'
        $publishedIntake=Join-Path $temp ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($publishedIntake)
        & $m {
            param($path)
            $script:FixturePublishedIntake=$path
            function script:Get-CafePublishedRuntimeIntakeRoot([string]$Family) {
                if($Family -cne 'Core'){throw 'Wrong intake family.'}
                return $script:FixturePublishedIntake
            }
        } $publishedIntake
        Reject {Save-CafePublishedGitHubRuntime @publishedArgs} 'do not stage metadata-mismatched files'
        if(@([IO.Directory]::EnumerateFileSystemEntries($publishedIntake)).Count){throw 'Rejected published candidate wrote an intake file.'}
        & $m {$script:FixturePublishedMismatch=$false}
        $intake=Save-CafePublishedGitHubRuntime @publishedArgs
        if($intake.Status -cne 'PublishedProofStagedNotInstalled' -or
           -not [IO.File]::Exists((Join-Path $intake.Directory 'cafe.bat')) -or
           [IO.File]::Exists((Join-Path $intake.Directory 'HomeRemote.ps1')) -or
           [IO.File]::Exists((Join-Path $publishedIntake 'current.json'))){throw 'Published intake modified installation state or used the wrong family.'}
        Reject {Save-CafePublishedGitHubRuntime @publishedArgs} 'published intake must not overwrite an existing slot'
        $openArgs=$publishedArgs.Clone()
        $openArgs.Remove('ReleaseDirectory')
        $openArgs.ApprovedSourceSha='1'*40
        $heldSlot=Open-CafePublishedGitHubRuntimeSlot @openArgs
        try{
            if($heldSlot.Status -cne 'RetainedProofVerifiedHeld' -or $heldSlot.AgentPath -or
               $heldSlot.LauncherPath -ine (Join-Path $intake.Directory 'cafe.bat')){throw 'Wrong retained slot identity.'}
            $launcherHash=(Get-FileHash -LiteralPath $heldSlot.LauncherPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if($heldSlot.LauncherSha256 -cne $launcherHash){throw 'Retained slot returned an incorrect verified launcher pin.'}
            Reject {[IO.File]::AppendAllText($heldSlot.LauncherPath,'modified')} 'cannot modify held launcher'
            $leaves=@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl','cafe.bat')
            if($heldSlot.Handles.Count -ne $leaves.Count){throw 'Wrong retained proof/payload lease count.'}
            foreach($leaf in $leaves){
                $path=Join-Path $intake.Directory $leaf
                $lease=@($heldSlot.Handles|Where-Object {$_.Name -ieq $path})
                if($lease.Count -ne 1 -or -not $lease[0].CanRead -or $lease[0].CanWrite -or $lease[0].Position -ne 0){throw 'Exact retained input is not held at start.'}
                Reject {[IO.File]::AppendAllText($path,'modified')} ('cannot modify held '+$leaf)
            }
        }finally{$heldSlot.Dispose()}
        [IO.File]::AppendAllText($heldSlot.LauncherPath,'modified')
        Reject {Open-CafePublishedGitHubRuntimeSlot @openArgs} 'retained proof does not approve changed extracted launcher'

        Reject {& $m {
            Read-CafeGitHubUpdateAsset ([uri]'https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-home-v2026.12.23.2/cafe-home-runtime.zip') 1 'Core'
        }} 'Core download refused an otherwise valid Home route before network access'
        Reject {& $m {
            Read-CafeGitHubUpdateAsset ([uri]'https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-core-v2026.12.22.2/cafe-home-runtime.zip') 1 'Core'
        }} 'Core download refused a Home asset on the Core tag'
        # Exercise the Core offer/downloader seam using an isolated local
        # store. Supply only mock transport and proof, not live update control.
        $coreUpdateIntake=Join-Path $temp 'CoreUpdateIntake'
        $null=[IO.Directory]::CreateDirectory($coreUpdateIntake)
        & $m {
            param($intake,$version)
            $script:FixturePublishedIntake=$intake
            $script:CoreUpdateVersion=$version
            $script:CorruptCoreDownload=$true
            $script:CoreFixtureDownloads=0
            function script:Find-CafeGitHubCoreUpdate([string]$HighWaterVersion) {
                if([version]$HighWaterVersion -ge [version]$script:CoreUpdateVersion){return}
                Resolve-CafeImmutableGitHubRuntime -Family Core -Version $script:CoreUpdateVersion -MinimumVersion $HighWaterVersion
            }
            function script:Read-CafeGitHubUpdateAsset([uri]$Uri,[long]$Length,[string]$Family) {
                if($Family -cne 'Core' -or $Uri.AbsolutePath -cnotmatch '/cafe-github-core-v[0-9.]+/'){
                    throw 'Unexpected Core download family or route.'
                }
                $script:CoreFixtureDownloads++
                $data=[IO.File]::ReadAllBytes((Join-Path $script:FixturePublishedFolder ([IO.Path]::GetFileName($Uri.AbsolutePath))))
                if($script:CorruptCoreDownload){$data[0]=$data[0] -bxor 1}
                return ,$data
            }
        } $coreUpdateIntake $args.Version
        $coreUpdate=@{HighWaterVersion=$args.MinimumVersion;VerifierPath=$exe;TrustedRootPath=$root;
            IndependentVerifierSha256=$args.IndependentVerifierSha256;IndependentRootSha256=$args.IndependentRootSha256}
        $corruptRejected=$false
        try{$null=Save-CafeGitHubCoreUpdateCandidate @coreUpdate}catch{
            if($_.Exception.Message -cne 'Download differs from the immutable release.'){throw}
            $corruptRejected=$true
        }
        if(-not $corruptRejected){throw 'Core intake accepted a corrupt download.'}
        if(@([IO.Directory]::EnumerateFileSystemEntries($coreUpdateIntake)).Count -or
           (& $m {$script:CoreFixtureDownloads}) -ne 1){throw 'Failed Core downloads did not clean up.'}
        & $m {$script:CorruptCoreDownload=$false;$script:CoreFixtureDownloads=0}
        $coreCandidate=Save-CafeGitHubCoreUpdateCandidate @coreUpdate
        try{
            if($coreCandidate.Status -cne 'RetainedProofVerifiedHeld' -or $coreCandidate.Family -cne 'Core' -or
               $coreCandidate.Version -cne $args.Version -or $coreCandidate.AgentPath -or
               [IO.File]::Exists((Join-Path (Split-Path $coreCandidate.LauncherPath) 'HomeRemote.ps1')) -or
               [IO.File]::Exists((Join-Path $coreUpdateIntake 'current.json')) -or
               (& $m {$script:CoreFixtureDownloads}) -ne 3){throw 'Core update staged extra files or changed the active store.'}
            Reject {[IO.File]::AppendAllText($coreCandidate.LauncherPath,'modified')} 'cannot modify held Core candidate'
        }finally{$coreCandidate.Dispose()}
        $coreRetry=Save-CafeGitHubCoreUpdateCandidate @coreUpdate
        try{
            if($coreRetry.Status -cne 'RetainedProofVerifiedHeld' -or (& $m {$script:CoreFixtureDownloads}) -ne 3){
                throw 'A cached Core candidate was not reverified without download.'
            }
        }finally{$coreRetry.Dispose()}
        $coreUpdate.HighWaterVersion=$args.Version
        if((Save-CafeGitHubCoreUpdateCandidate @coreUpdate) -cne 'UpToDate' -or
           (& $m {$script:CoreFixtureDownloads}) -ne 3){throw 'Failure to honor the Core high-water floor.'}
        'PASS: Core-only candidate intake, held proof and launcher, changed download rejected, no active pointer or Home payload.'

        $homeSrc=Join-Path $temp 'Home'
        [IO.File]::WriteAllText((Join-Path $homeSrc 'runtime-proof.jsonl'),'fixture proof')
        $homeIntake=Join-Path $temp 'HomeUpdateIntake'
        $null=[IO.Directory]::CreateDirectory($homeIntake)
        & $m {
            param($source,$intake,$version)
            $script:HomeAssetSource=$source
            $script:HomeIntakeFixture=$intake
            $script:HomeUpdateVersion=$version
            $script:CorruptDownload=$true
            function script:Resolve-CafeImmutableGitHubRuntime($Family,$Version,$MinimumVersion) {
                if($Family -cne 'Home' -or $Version -cne $script:HomeUpdateVersion -or $MinimumVersion -cne '2025.01.01.1'){throw 'Unexpected fixture offer.'}
                $assets=@{}
                foreach($name in @('cafe-home-runtime.manifest.json','cafe-home-runtime.zip','runtime-proof.jsonl')){
                    $file=Get-Item -LiteralPath (Join-Path $script:HomeAssetSource $name)
                    $assets[$name]=@{Bytes=$file.Length;Sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant();
                        Uri=[uri]('https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-home-v'+$Version+'/'+$name)}
                }
                [pscustomobject]@{SourceSha=('1'*40);Tag=('cafe-github-home-v'+$Version);Assets=$assets;Version=$Version}
            }
            function script:Find-CafeGitHubHomeUpdate($CurrentVersion) {
                if($CurrentVersion -ceq $script:HomeUpdateVersion){return}
                Resolve-CafeImmutableGitHubRuntime -Family Home -Version $script:HomeUpdateVersion -MinimumVersion $CurrentVersion
            }
            function script:Get-CafePublishedRuntimeIntakeRoot([string]$Family,[switch]$ReadOnly) {
                if($Family -cne 'Home'){throw 'Wrong update intake family.'}
                $script:HomeIntakeFixture
            }
            function script:Read-CafeGitHubUpdateAsset([uri]$Uri,[long]$Length,[string]$Family) {
                if($Family -cne 'Home'){throw 'Wrong Home download family.'}
                $data=[IO.File]::ReadAllBytes((Join-Path $script:HomeAssetSource ([IO.Path]::GetFileName($Uri.AbsolutePath))))
                if($script:CorruptDownload){$data[0]=$data[0] -bxor 1}
                return ,$data
            }
        } $homeSrc $homeIntake $fixtures.Home.Version
        $update=@{CurrentVersion='2025.01.01.1';VerifierPath=$exe;TrustedRootPath=$root;
            IndependentVerifierSha256=$args.IndependentVerifierSha256;IndependentRootSha256=$args.IndependentRootSha256}
        Reject {Save-CafeGitHubHomeUpdateCandidate @update} 'corrupt downloaded asset'
        if(@([IO.Directory]::EnumerateFileSystemEntries($homeIntake)).Count){throw 'An unsuccessful download left a slot or scratch files.'}
        & $m {$script:CorruptDownload=$false}
        $homeSlot=Save-CafeGitHubHomeUpdateCandidate @update
        try{
            if($homeSlot.Status -cne 'RetainedProofVerifiedHeld' -or $homeSlot.Version -cne $fixtures.Home.Version -or -not $homeSlot.AgentPath){
                throw 'Expected an attested Home update slot with held payloads.'
            }
        }finally{$homeSlot.Dispose()}
        if(@([IO.Directory]::EnumerateFileSystemEntries($homeIntake)).Count -ne 1){throw 'Update staging wrote outside its single candidate slot.'}
        $retry=Save-CafeGitHubHomeUpdateCandidate @update
        try{if($retry.Status -cne 'RetainedProofVerifiedHeld'){throw 'A staged immutable candidate did not reverify.'}}finally{$retry.Dispose()}
        [IO.File]::AppendAllText($homeSlot.AgentPath,'modified')
        Reject {Save-CafeGitHubHomeUpdateCandidate @update} 'locally modified Home candidate'
        $update.CurrentVersion=$fixtures.Home.Version
        if((Save-CafeGitHubHomeUpdateCandidate @update) -cne 'UpToDate'){throw 'Update staging did not skip the installed version.'}

        [IO.File]::AppendAllText($exe,'modified')
        Reject {Test-CafeGitHubRuntimeRelease @args} 'modified verifier'
        [IO.File]::WriteAllText($exe,'inert unsigned fixture')
        & $trustModule {function script:Invoke-CafeRuntimeAttestationVerifierPair {return $false}}
        Reject {Test-CafeGitHubRuntimeRelease @args} 'invalid proof'
        'PASS: Windows native file/pin boundary with mocked proof success and failure (not a cryptographic proof).'
    }
}finally{
    $own=Get-Item -LiteralPath $temp -ErrorAction SilentlyContinue
    if($own -and $own.Name -cmatch '^CafeGitHubRuntimeFixture-[a-f0-9]{32}$' -and
       $own.Parent.FullName.TrimEnd('\','/') -ieq ([IO.Path]::GetTempPath().TrimEnd('\','/')) -and
       ($own.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $own.FullName -Recurse -Force}
}
