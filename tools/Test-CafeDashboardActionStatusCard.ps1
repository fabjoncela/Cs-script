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
foreach($name in @('New-CafeLabel','Test-CafeNonblockingProfileSkip','Get-CafeDashboardEvidenceState','Set-CafeDashboardCardText','Update-CafeDashboardActionCardObservation','Invoke-CafeProfileDashboardAction')){
    $defs=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object{$_.Name -ceq $name})
    Check ($defs.Count -eq 1) ('Missing unique function '+$name)
    . ([scriptblock]::Create($defs[0].Extent.Text))
}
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
