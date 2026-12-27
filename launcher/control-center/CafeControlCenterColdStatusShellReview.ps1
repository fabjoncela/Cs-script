# Inert qualification shell, no action callback, no installer or authority.
# Do not use this shell as the live Control Center; it qualifies the timing
# and closed status-worker evidence boundary for a later trusted integration.
function New-CafeCenterColdStatusShellReview([string]$Root){
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form=[Windows.Forms.Form]::new();$form.Text='Review only';$form.Size=[Drawing.Size]::new(500,240)
    $status=[Windows.Forms.Label]::new();$status.AutoSize=$true;$status.Text='Not checked / Unknown';$status.SetBounds(12,12,440,30)
    $indicator=[Windows.Forms.Label]::new();$indicator.AutoSize=$true;$indicator.Text='No fresh capability evidence';$indicator.SetBounds(12,48,440,30)
    $action=[Windows.Forms.Button]::new();$action.Text='Review only - actions disabled';$action.SetBounds(12,84,280,32);$action.Enabled=$false
    $refresh=[Windows.Forms.Button]::new();$refresh.Text='Refresh status';$refresh.SetBounds(12,124,180,32)
    $form.Controls.AddRange(@($status,$indicator,$action,$refresh))
    $timer=[Windows.Forms.Timer]::new();$timer.Interval=150
    $model=@{Painted=$false;Pending=$true;Job=$null;Closing=$false;Rows=@();Capabilities=@();Requests=0;Finished=0}
    $start=Get-Command Start-CafeCenterStatusJob -CommandType Function
    $read=Get-Command Read-CafeCenterStatusJob -CommandType Function
    $fresh=Get-Command Test-CafeCenterColdCapabilityReview -CommandType Function
    $clear={
        $model.Rows=@();$model.Capabilities=@();$indicator.Text='No fresh capability evidence';$action.Enabled=$false
    }.GetNewClosure()
    $form.Add_Paint({$model.Painted=$true}.GetNewClosure())
    $form.Add_Shown({$timer.Start()}.GetNewClosure())
    $refresh.Add_Click({
        if($model.Job){$null=& $read $model.Job -Cancel;return}
        if(-not $model.Closing){& $clear;$model.Pending=$true}
    }.GetNewClosure())
    $timer.Add_Tick({
        if(-not $model.Job){
            if($model.Closing){$timer.Stop();$form.Close();return}
            if($model.Pending -and $model.Painted){
                $model.Pending=$false;& $clear;$status.Text='Checking fresh local evidence...'
                $model.Requests++;$model.Job=& $start -Root $Root
                if(-not $model.Job){$status.Text='Unavailable'}
            }elseif($model.Rows.Count -and -not (& $fresh $model.Capabilities $model.Rows ([DateTime]::UtcNow.Ticks))){
                & $clear;$status.Text='Unavailable/stale'
            }
            return
        }
        $r=& $read $model.Job -Cancel:$model.Closing
        if(-not $model.Job.Finished){return}
        $model.Job=$null;$model.Finished++
        if($model.Closing){$timer.Stop();$form.Close();return}
        if($r.Status -ceq 'Checked' -and (& $fresh $r.Capabilities $r.Rows ([DateTime]::UtcNow.Ticks))){
            $model.Rows=@($r.Rows);$model.Capabilities=@($r.Capabilities);$status.Text='Fresh local observation'
            if($model.Capabilities.Count){$indicator.Text='Observed fixed local capabilities: '+($model.Capabilities -join ',')}
        }else{& $clear;$status.Text='Unavailable'}
    }.GetNewClosure())
    $form.Add_FormClosing({
        param($sender,$e)
        if($model.Job){$e.Cancel=$true;$model.Closing=$true;$model.Pending=$false;& $clear;$null=& $read $model.Job -Cancel}
    }.GetNewClosure())
    $form.Add_FormClosed({$timer.Stop();$timer.Dispose()}.GetNewClosure())
    [pscustomobject]@{Form=$form;Model=$model;Timer=$timer;Status=$status;Indicator=$indicator;Action=$action;Refresh=$refresh}
}
