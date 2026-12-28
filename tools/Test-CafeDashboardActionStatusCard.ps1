#Requires -Version 5.1
# Disposable UI layout and action-result projection. No launcher entry point, app, network or profile action.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$source=[IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot -Parent) 'cafe.bat'))
$marker=[regex]::Match($source,'(?m)^# POWERSHELL_GUI\r?\n')
$t=$null;$e=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source.Substring($marker.Index+$marker.Length),[ref]$t,[ref]$e)
if(-not $marker.Success -or $e.Count){throw 'Launcher parse failed.'}
function Check($condition,[string]$message){if(-not $condition){throw $message}}
foreach($name in @('New-CafeLabel','Test-CafeNonblockingProfileSkip','Get-CafeDashboardEvidenceState','Set-CafeDashboardCardText','Update-CafeDashboardActionCardObservation','Test-CafeDashboardSuccessCompletionPresented','Invoke-CafeProfileDashboardAction')){
    $defs=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object{$_.Name -ceq $name})
    Check ($defs.Count -eq 1) ('Missing unique function '+$name)
    $definition=$defs[0].Extent.Text
    if($name -ceq 'Invoke-CafeProfileDashboardAction'){
        $errorDialog='[void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,''CafeLauncher'',''OK'',''Warning'')'
        Check ([regex]::Matches($definition,[regex]::Escape($errorDialog)).Count -eq 1) 'Dispatcher error dialog seam is not unique.'
        # Fail the fixture rather than opening a blocking modal on a regression.
        $definition=$definition.Replace($errorDialog,'throw')
    }
    . ([scriptblock]::Create($definition))
}
$present=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-CafeProfileActionResult'},$true))
Check ($present.Count -eq 1) 'Missing result presenter.'
$presentText=$present[0].Extent.Text
$summaryLog=$presentText.IndexOf('Write-Log ($Result.state')
$stepLog=$presentText.IndexOf('foreach($step in @($Result.result.steps))')
$suppress=$presentText.IndexOf('if(Test-CafeDashboardSuccessCompletionPresented')
$dialog=$presentText.IndexOf('MessageBox]::Show')
Check ($summaryLog -ge 0 -and $stepLog -gt $summaryLog -and $suppress -gt $stepLog -and $dialog -gt $suppress) 'Completion guard bypassed result logs or warning dialog.'
$creation=@($ast.EndBlock.Statements|Where-Object{$_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text.Contains('$actionCardTitle=New-CafeLabel')})
Check ($creation.Count -eq 1) 'Missing exact card initializer.'
$WHITE=[Drawing.Color]::White;$MUTED=[Drawing.Color]::Gray
$script:DashboardPalette=@{ProfileCard=[Drawing.Color]::FromArgb(24,32,44);Muted=$MUTED}
$script:CafeHomePlayV2=$false
$script:DashboardActionCardStatus=$null
$oldManaged=$env:CAFE_MANAGED_LAUNCH;$oldShared=$env:CAFE_SHARED_VERIFIED_PAYLOAD;$oldHome=$env:CAFE_HOME_MANAGED_VERSION;$oldWeb=$env:CAFE_WEB_ACTION
$env:CAFE_MANAGED_LAUNCH='1';$env:CAFE_SHARED_VERIFIED_PAYLOAD=$null;$env:CAFE_HOME_MANAGED_VERSION=$null;$env:CAFE_WEB_ACTION=$null
$detailGrid=[Windows.Forms.TableLayoutPanel]::new()
try{
    $detailGrid.Size=[Drawing.Size]::new(850,220);$detailGrid.ColumnCount=1;$detailGrid.RowCount=2
    [void]$detailGrid.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100));[void]$detailGrid.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',32))
    $detail=[Windows.Forms.Label]::new();$detail.Dock='Fill';$hint=[Windows.Forms.Label]::new();$hint.Dock='Fill'
    $detailGrid.Controls.Add($detail,0,0);$detailGrid.Controls.Add($hint,0,1)
    . ([scriptblock]::Create($creation[0].Extent.Text))
    $detailGrid.PerformLayout();$actionCard.PerformLayout()
    Check ($detail.Right -le $actionCard.Left -and $hint.Right -le $actionCard.Left -and $actionCard.Width -ge 260) 'Card overlaps profile data or does not fit minimum width.'
    Check ($script:DashboardActionCardLast.Height -gt 35 -and $script:DashboardActionCardLast.Bottom -le $actionCard.Height) 'Last result clipped at minimum fixture height.'
    # Header uses one actual native row, title left/state right, while all
    # other existing text spans the full width; no reduced body hit area.
    Check ($actionCard.GetRow($actionCardTitle) -eq 0 -and $actionCard.GetColumn($actionCardTitle) -eq 0 -and $actionCard.GetRow($script:DashboardActionCardStatus) -eq 0 -and $actionCard.GetColumn($script:DashboardActionCardStatus) -eq 1) 'Action title/state do not share the header row.'
    Check ($actionCardTitle.Top -eq $script:DashboardActionCardStatus.Top -and $actionCardTitle.Right -le $script:DashboardActionCardStatus.Left -and $script:DashboardActionCardStatus.TextAlign -eq [Drawing.ContentAlignment]::MiddleRight) 'Header controls overlap or state is not right-aligned.'
    foreach($label in @($script:DashboardActionCardAction,$script:DashboardActionCardStep,$script:DashboardActionCardLast)){Check ($actionCard.GetColumnSpan($label) -eq 2 -and $label.Left -eq $actionCardTitle.Left -and $label.Right -eq $script:DashboardActionCardStatus.Right) 'Body is not full width.'}
    foreach($state in 'READY','RUNNING','FAILED','COMPLETED','PARTIAL'){
        $width=[Windows.Forms.TextRenderer]::MeasureText($state,$script:DashboardActionCardStatus.Font).Width
        Check ($width -le $script:DashboardActionCardStatus.Width) ('State text does not fit minimum card header: '+$state)
    }
    Check ([Windows.Forms.TextRenderer]::MeasureText($actionCardTitle.Text,$actionCardTitle.Font).Width -le $actionCardTitle.Width) 'Action title does not fit minimum header.'
    Check ($script:DashboardActionCardStatus.Text -ceq 'READY') 'Initial card not ready.'
    $applied=@([pscustomobject]@{Status='APPLIED';Setting='fixture';Reason=''})
    $failed=@([pscustomobject]@{Status='FAILED';Step='fixture'})
    Check ((Get-CafeDashboardEvidenceState -Steps @() -Outcomes @()).State -ceq 'PARTIAL') 'Missing evidence became completed.'
    Check ((Get-CafeDashboardEvidenceState -Steps @() -Outcomes $applied).State -ceq 'PARTIAL') 'Missing step evidence became completed.'
    Check ((Get-CafeDashboardEvidenceState -Steps $failed -Outcomes @()).State -ceq 'FAILED') 'Failed evidence not failed.'
    Check ((Get-CafeDashboardEvidenceState -Steps $failed -Outcomes $applied).State -ceq 'PARTIAL') 'Mixed effects not partial.'
    Check ((Get-CafeDashboardEvidenceState -Steps @([pscustomobject]@{Status='PENDING'}) -Outcomes $applied).State -ceq 'PARTIAL') 'Pending effect reported completed.'
    Check ((Get-CafeDashboardEvidenceState -Steps @([pscustomobject]@{Status='SUCCESS'}) -Outcomes $applied).State -ceq 'COMPLETED') 'Verified effects not completed.'
    $script:DashboardActionCardState=@{Profile='FabMode';Action='Apply';Finished=$false}
    Update-CafeDashboardActionCardObservation ApplyStep FabMode RUNNING 'Mouse'
    Check ($script:DashboardActionCardStatus.Text -ceq 'RUNNING' -and $script:DashboardActionCardStep.Text -ceq 'Mouse | RUNNING') 'Running step omitted.'
    Update-CafeDashboardActionCardObservation GraphicsFinal FabMode COMPLETED 'Wrong action same profile'
    Check ($script:DashboardActionCardStatus.Text -ceq 'RUNNING') 'Unrelated same-profile action finalized card.'
    Update-CafeDashboardActionCardObservation PlayStep FabMode RUNNING 'Wrong step'
    Check ($script:DashboardActionCardStep.Text -ceq 'Mouse | RUNNING') 'Unrelated same-profile action overwrote progress.'
    Update-CafeDashboardActionCardObservation ApplyFinal OliMode COMPLETED 'Wrong profile'
    Check ($script:DashboardActionCardStatus.Text -ceq 'RUNNING') 'Unrelated profile overwrote card.'
    Update-CafeDashboardActionCardObservation ApplyFinal FabMode PARTIAL 'Pending mouse read-back'
    Check ($script:DashboardActionCardStatus.Text -ceq 'PARTIAL' -and $script:DashboardActionCardLast.Text -match 'Pending mouse') 'Partial result not retained.'
    Update-CafeDashboardActionCardObservation ApplyFinal FabMode COMPLETED 'Late result'
    Check ($script:DashboardActionCardStatus.Text -ceq 'PARTIAL') 'Late result overwrote terminal state.'
    $priorCardState=$script:DashboardActionCardState
    $script:DashboardActionCardState=@{Profile='FabMode';Action='Apply';Finished=$false}
    Set-CafeDashboardCardText 'RUNNING' 'New action' ''
    Update-CafeDashboardActionCardObservation ApplyFinal FabMode COMPLETED 'Old context' $priorCardState
    Check ($script:DashboardActionCardStatus.Text -ceq 'RUNNING') 'Prior same action/profile context finalized new action.'
    $script:DashboardActionCardState=@{Profile='FabMode';Action='DoAll';Finished=$false}
    Update-CafeDashboardActionCardObservation WebStep DoAll RUNNING 'Steam'
    Check ($script:DashboardActionCardStatus.Text -ceq 'RUNNING' -and $script:DashboardActionCardLast.Text -match 'Pending mouse') 'Previous result lost during run.'
    Update-CafeDashboardActionCardObservation Envelope DoAll SKIPPED 'Stopped before launch'
    Check ($script:DashboardActionCardStatus.Text -ceq 'PARTIAL') 'Skipped action incorrectly shown as completed.'
    # Success-only Do All must already be rendered by this exact card; this
    # fixture never invokes a MessageBox or any real profile action.
    $names=@('Steam session','FACEIT verification','Apply Profile','Game Graphics','Play + Settings')
    $cleanDoAllSummary='Do All completed in order: Apply Profile, Game Graphics, then Play + Settings.'
    $envelope=[pscustomobject]@{schemaVersion=1;state='COMPLETED';result=@{summary=$cleanDoAllSummary;steps=@($names|ForEach-Object{@{name=$_;status='SUCCESS';detail='Confirmed fixture'}});data=@{executionOutcomeKnown=$true}}}
    $script:DashboardActionCardState=@{Profile='FabMode';Action='DoAll';Finished=$false}
    $completionContext=$script:DashboardActionCardState
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Incomplete card hid the result dialog.'
    Update-CafeDashboardActionCardObservation Envelope DoAll COMPLETED $cleanDoAllSummary
    Check (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary) 'Managed Core success retained a redundant popup.'
    $env:CAFE_MANAGED_LAUNCH=$null;$env:CAFE_HOME_MANAGED_VERSION='fixture'
    Check (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary) 'Managed Home success retained a redundant popup.'
    $env:CAFE_HOME_MANAGED_VERSION=$null;$env:CAFE_SHARED_VERIFIED_PAYLOAD='1'
    Check (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary) 'Verified managed payload success retained a redundant popup.'
    $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Portable success popup removed.'
    $env:CAFE_MANAGED_LAUNCH='1'
    $env:CAFE_WEB_ACTION='do-all'
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Web Runner result behavior changed.'
    $env:CAFE_WEB_ACTION=$null;$script:CafeHomePlayV2=$true
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Remote Home action result behavior changed.'
    $script:CafeHomePlayV2=$false
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope Repeek $completionContext $cleanDoAllSummary)) 'Do All envelope hid a different Repeek dialog.'
    foreach($state in 'FAILED','PARTIAL','INTERRUPTED','SKIPPED'){
        $envelope.state=$state
        Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Non-success result popup removed.'
    }
    $envelope.state='COMPLETED'
    $envelope.result.data.executionOutcomeKnown=$false
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Unknown outcome popup removed.'
    $envelope.result.data.executionOutcomeKnown='true'
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Malformed outcome popup removed.'
    $envelope.result.data.executionOutcomeKnown=$true
    $envelope.result.steps[1].status='SKIPPED'
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $cleanDoAllSummary)) 'Unverified FACEIT readiness warning popup removed.'
    $envelope.result.steps[1].status='SUCCESS'
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext 'Wrong summary')) 'Missing rendered result hid the popup.'
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll @{Action='DoAll';Finished=$true} $cleanDoAllSummary)) 'Stale card context hid the popup.'
    $physxDoAllSummary=$cleanDoAllSummary+' Automatic PhysX selection was skipped; the current setting was left unchanged.'
    $envelope.result.summary=$physxDoAllSummary
    $script:DashboardActionCardState=@{Profile='FabMode';Action='DoAll';Finished=$false}
    $completionContext=$script:DashboardActionCardState
    Update-CafeDashboardActionCardObservation Envelope DoAll COMPLETED $physxDoAllSummary
    Check ($physxDoAllSummary.Length -le 160 -and (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $physxDoAllSummary)) 'Known disabled PhysX informational note kept redundant popup or was clipped.'
    $unexpectedDoAllSummary=$cleanDoAllSummary+' Unexpected warning.'
    $envelope.result.summary=$unexpectedDoAllSummary
    $script:DashboardActionCardState=@{Profile='FabMode';Action='DoAll';Finished=$false}
    $completionContext=$script:DashboardActionCardState
    Update-CafeDashboardActionCardObservation Envelope DoAll COMPLETED $unexpectedDoAllSummary
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $envelope DoAll $completionContext $unexpectedDoAllSummary)) 'Unexpected completion warning popup removed.'
    $envelope.result.summary=$cleanDoAllSummary
    foreach($message in @('Repeek ready. General and Match Ready are both enabled. No separate settings tab was opened.',
                          'Repeek ready. Both switches are enabled, and the settings tab opened by rdyrepeek was closed.')){
        $repeek=[pscustomobject]@{state='COMPLETED';result=@{summary=$message;steps=@(@{name='Set up Repeek';status='SUCCESS';detail=$message});data=@{executionOutcomeKnown=$true}}}
        $script:DashboardActionCardState=@{Profile='FabMode';Action='Repeek';Finished=$false}
        $repeekContext=$script:DashboardActionCardState
        Update-CafeDashboardActionCardObservation Envelope Repeek COMPLETED $message
        Check (Test-CafeDashboardSuccessCompletionPresented $repeek Repeek $repeekContext $message) 'Clean Repeek completion kept a redundant popup.'
        $env:CAFE_MANAGED_LAUNCH=$null;$env:CAFE_HOME_MANAGED_VERSION='fixture'
        Check (Test-CafeDashboardSuccessCompletionPresented $repeek Repeek $repeekContext $message) 'Clean Managed Home Repeek kept a redundant popup.'
        $env:CAFE_HOME_MANAGED_VERSION=$null
        Check (-not (Test-CafeDashboardSuccessCompletionPresented $repeek Repeek $repeekContext $message)) 'Portable Repeek popup removed.'
        $env:CAFE_MANAGED_LAUNCH='1';$env:CAFE_WEB_ACTION='rdyrepeek'
        Check (-not (Test-CafeDashboardSuccessCompletionPresented $repeek Repeek $repeekContext $message)) 'Runner Repeek popup behavior changed.'
        $env:CAFE_WEB_ACTION=$null
        $repeek.result.data.executionOutcomeKnown=$false
        Check (-not (Test-CafeDashboardSuccessCompletionPresented $repeek Repeek $repeekContext $message)) 'Uncertain Repeek popup removed.'
    }
    $message='Repeek ready. Both switches are enabled. Settings tab closure could not be verified; check Chrome.'
    $repeek=[pscustomobject]@{state='COMPLETED';result=@{summary=$message;steps=@(@{name='Set up Repeek';status='SUCCESS';detail=$message});data=@{executionOutcomeKnown=$true}}}
    $script:DashboardActionCardState=@{Profile='FabMode';Action='Repeek';Finished=$false}
    $repeekContext=$script:DashboardActionCardState
    Update-CafeDashboardActionCardObservation Envelope Repeek COMPLETED $message
    Check (-not (Test-CafeDashboardSuccessCompletionPresented $repeek Repeek $repeekContext $message)) 'Repeek closure-unverified warning popup removed.'
    $script:DashboardActionCardState=@{Profile='FabMode';Action='Capture';Finished=$false}
    Update-CafeDashboardActionCardObservation Capture FabMode PARTIAL 'Staged not saved'
    Check ($script:DashboardActionCardStatus.Text -ceq 'RUNNING' -and $script:DashboardActionCardState.CaptureState -ceq 'PARTIAL') 'Capture draft inferred saved.'
    # Exercise the actual click dispatcher with side effects stubbed and actual inert controls.
    $script:ProfileDashboardBusy=$false
    $script:GamingProfiles=@{FabMode=@{}}
    $script:ProfileSelector=[Windows.Forms.ComboBox]::new()
    [void]$script:ProfileSelector.Items.Add('FabMode');$script:ProfileSelector.SelectedItem='FabMode'
    $button=[Windows.Forms.Button]::new();$button.Tag='Apply';$button.Text='Apply profile'
    $script:ProfileDashboardButtons=@{Apply=$button}
    $script:FixtureCalls=0
    function Write-Log {param($Message,$Level) throw ('Unexpected dispatcher fixture exception: '+$Message)}
    function Update-SelectedProfileCard {param($Name)}
    function Invoke-GamingProfile {param($ProfileName,$DashboardObserver) $script:FixtureCalls++; & $DashboardObserver 'ApplyStep' $ProfileName 'RUNNING' 'Apply'}
    try{
        Invoke-CafeProfileDashboardAction $button
        Check ($script:FixtureCalls -eq 1 -and $script:DashboardActionCardStatus.Text -ceq 'PARTIAL') 'No-evidence button return falsely completed or stayed running.'
        Check ($button.Enabled -and $button.Text -ceq 'Apply profile' -and $script:ProfileSelector.Enabled -and -not $script:ProfileDashboardBusy -and $null -eq $script:DashboardActionCardObserver) 'Existing button state or observation not restored.'
        function Invoke-GamingProfile {param($ProfileName,$DashboardObserver) $script:FixtureCalls++; & $DashboardObserver 'ApplyFinal' $ProfileName 'COMPLETED' 'Confirmed fixture'}
        Invoke-CafeProfileDashboardAction $button
        Check ($script:FixtureCalls -eq 2 -and $script:DashboardActionCardStatus.Text -ceq 'COMPLETED') 'Verified action not rendered through actual dispatcher.'

        # Extract the exact presenter and replace only its one static dialog
        # call with an inert recorder. A regression cannot hang hosted CI.
        $modalLine='[void][System.Windows.Forms.MessageBox]::Show($message,''CafeLauncher'',''OK'',''Information'')'
        Check ([regex]::Matches($presentText,[regex]::Escape($modalLine)).Count -eq 1) 'Presenter dialog seam is not unique.'
        . ([scriptblock]::Create($presentText.Replace($modalLine,'Record-CafeFixtureDialog $message')))
        $script:FixtureDialogs=[Collections.Generic.List[string]]::new()
        $script:FixtureLogs=[Collections.Generic.List[string]]::new()
        function Record-CafeFixtureDialog([string]$Message){$script:FixtureDialogs.Add($Message)}
        function Write-Log {param($Message,$Level) $script:FixtureLogs.Add([string]$Message)}
        function Invoke-CafeDashboardDoAll([string]$Name){Show-CafeProfileActionResult $script:FixtureEnvelope -CardAction DoAll}
        function Invoke-CafeWebRdyRepeek {return $script:FixtureEnvelope}
        function Refresh-SelectedProfileCard {param($Name)}
        function Invoke-GraphicsOnly {param($ModeName,$DashboardObserver)& $DashboardObserver 'GraphicsFinal' ('Graphics '+$ModeName) 'COMPLETED' 'Confirmed graphics'}
        function Start-CS2WithProfileCfg {param($ProfileName,$DashboardObserver)& $DashboardObserver 'PlayFinal' $ProfileName 'PARTIAL' 'Launch requested; not verified'}
        function Start-FaceitLogfc {param($ProfileName,$Button,$DashboardObserver)& $DashboardObserver 'LogFcFinal' $ProfileName 'COMPLETED' 'Expected account connected.'}
        function Show-ProfileEditor {param($ProfileName,[switch]$CaptureOnOpen,$DashboardObserver)& $DashboardObserver 'Capture' $ProfileName 'PARTIAL' 'Staged, not saved'}
        function Check-Restored([string]$Tag){
            Check ($button.Enabled -and $button.Text -ceq $Tag -and $script:ProfileSelector.Enabled -and -not $script:ProfileDashboardBusy -and $null -eq $script:DashboardActionCardObserver -and $null -eq $script:DashboardActionCardState) ('Dispatcher did not release controls for '+$Tag)
        }
        foreach($tag in 'Graphics','Play','LogFc','Capture'){
            $button.Tag=$tag;$button.Text=$tag;$script:ProfileDashboardButtons=@{};$script:ProfileDashboardButtons[$tag]=$button
            Invoke-CafeProfileDashboardAction $button
            Check-Restored $tag
            $expectedState=if($tag -cin @('Graphics','LogFc')){'COMPLETED'}else{'PARTIAL'}
            Check ($script:DashboardActionCardStatus.Text -ceq $expectedState) ('Card evidence lost for '+$tag)
        }
        Check ($script:FixtureDialogs.Count -eq 0) 'Previously nonmodal action acquired a popup.'
        $button.Tag='DoAll';$button.Text='DoAll';$script:ProfileDashboardButtons=@{DoAll=$button}
        $envelope.result.summary=$cleanDoAllSummary
        $script:FixtureEnvelope=$envelope
        Invoke-CafeProfileDashboardAction $button
        Check-Restored 'DoAll'
        Check ($script:FixtureDialogs.Count -eq 0 -and $script:FixtureLogs.Count -eq 6 -and $script:FixtureLogs[0] -ceq ('COMPLETED: '+$cleanDoAllSummary)) 'Confirmed Do All did not release controls with full logs and no modal.'
        $envelope.result.summary=$physxDoAllSummary
        Invoke-CafeProfileDashboardAction $button
        Check-Restored 'DoAll'
        Check ($script:FixtureDialogs.Count -eq 0 -and $script:DashboardActionCardLast.Text -ceq ('Last result: '+$physxDoAllSummary)) 'Known disabled PhysX note was clipped or modal.'
        $envelope.result.summary=$unexpectedDoAllSummary
        Invoke-CafeProfileDashboardAction $button
        Check-Restored 'DoAll'
        Check ($script:FixtureDialogs.Count -eq 1) 'Unexpected Do All warning did not reach modal recorder.'
        $button.Tag='Repeek';$button.Text='Repeek';$script:ProfileDashboardButtons=@{Repeek=$button}
        $cleanRepeek='Repeek ready. Both switches are enabled, and the settings tab opened by rdyrepeek was closed.'
        $script:FixtureEnvelope=[pscustomobject]@{schemaVersion=1;state='COMPLETED';result=@{summary=$cleanRepeek;steps=@(@{name='Set up Repeek';status='SUCCESS';detail=$cleanRepeek});data=@{executionOutcomeKnown=$true}}}
        $beforeLogs=$script:FixtureLogs.Count
        Invoke-CafeProfileDashboardAction $button
        Check-Restored 'Repeek'
        Check ($script:FixtureDialogs.Count -eq 1 -and $script:FixtureLogs.Count -eq ($beforeLogs+2) -and $script:DashboardActionCardStatus.Text -ceq 'COMPLETED') 'Confirmed Repeek stuck or lost result/logs.'
        $script:FixtureEnvelope.result.summary=$message
        $script:FixtureEnvelope.result.steps[0].detail=$message
        Invoke-CafeProfileDashboardAction $button
        Check-Restored 'Repeek'
        Check ($script:FixtureDialogs.Count -eq 2) 'Repeek closure warning was suppressed.'
    }finally{$button.Dispose();$script:ProfileSelector.Dispose()}
    $env:CAFE_MANAGED_LAUNCH=$null
    $detailGrid.Controls.Remove($actionCard);$actionCard.Dispose()
    $script:DashboardActionCardStatus=$null
    . ([scriptblock]::Create($creation[0].Extent.Text))
    Check ($null -eq $script:DashboardActionCardStatus) 'Portable UI acquired managed status card.'
    $env:CAFE_MANAGED_LAUNCH='1';$env:CAFE_WEB_ACTION='do-all'
    . ([scriptblock]::Create($creation[0].Extent.Text))
    Check ($null -eq $script:DashboardActionCardStatus) 'Headless runner acquired desktop status card.'
    Write-Output 'Managed Cafe action status card: layout, evidence, isolation and no false completion checks passed.'
}finally{
    $detailGrid.Dispose()
    $env:CAFE_MANAGED_LAUNCH=$oldManaged;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$oldShared;$env:CAFE_HOME_MANAGED_VERSION=$oldHome;$env:CAFE_WEB_ACTION=$oldWeb
}
