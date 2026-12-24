#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenter.ps1') -NoShow
function Check($value,$message){if(-not $value){throw $message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterIntegratedFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'ControlCenter'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'HomeRemote'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'Managed'))
[IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"HomePC"}')
$fixture=@{Count=0}
$view=New-CafeCenterForm -Root $root -Actions @{StartAgent={$fixture.Count++;'ManagedStartRequested'}.GetNewClosure()}
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
$onShown=[Windows.Forms.Form].GetMethod('OnShown',$flags)
$onTick=[Windows.Forms.Timer].GetMethod('OnTick',$flags)
$onClick=[Windows.Forms.Control].GetMethod('OnClick',$flags)
function Drain-Status {
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while($view.Model.Job -and $watch.ElapsedMilliseconds -lt 6000){
        Start-Sleep -Milliseconds 30
        $null=$onTick.Invoke($view.StatusTimer,@([EventArgs]::Empty))
    }
    Check (-not $view.Model.Job) 'Integrated UI status did not drain.'
}
try{
    Check ($view.Cards.Count -eq 1 -and $view.Cards.cafe.Health.Text -ceq 'Status: Not checked' -and -not $view.Model.Job) 'First paint started proof or claimed status.'
    $view.Form.CreateControl()
    $null=$onShown.Invoke($view.Form,@([EventArgs]::Empty))
    Check ([bool]$view.Model.Job) 'Shown did not schedule real status worker.'
    Drain-Status
    Check ($view.Cards.Count -eq 4 -and $view.Cards.controller.Health.Text -match 'approval or exact image unavailable' -and $view.Cards.agent.Health.Text -match 'Pairing not confirmed') 'Unsupported Home proof not rendered truthfully.'
    Check ($view.Buttons.ContainsKey('StartAgent') -and -not $view.Buttons.ContainsKey('RepairCoreShortcut')) 'Unbound capability inferred.'
    $null=$onClick.Invoke($view.Buttons.StartAgent,@([EventArgs]::Empty))
    Check ($fixture.Count -eq 1 -and $view.Notice.Text -match 'start requested') 'Action or result message lost.'
    Drain-Status
    $rows=@(Get-CafeCenterActivity -Root $root)
    Check ($rows.Count -eq 1 -and $rows[0].Outcome -ceq 'Requested' -and $rows[0].Build -ceq 'Not verified' -and $view.Notice.Text -match 'start requested') 'Action log or persistent notice misrepresented.'
    $view.Model.Rows[0].CheckedUtc=[DateTime]::UtcNow.AddSeconds(-16).ToString('o')
    $null=$onTick.Invoke($view.StatusTimer,@([EventArgs]::Empty))
    Check ($view.Model.Stale -and $view.Cards.cafe.Health.Text -match 'Stale observation') 'Stale readings were not labelled.'
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty))
    Check ([bool]$view.Model.Job) 'Manual refresh did not schedule.'
    $initial=$view.Model.Job
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty))
    Check ([object]::ReferenceEquals($initial,$view.Model.Job) -or -not $view.Model.Job) 'Cancellation overlapped replacement worker.'
    Drain-Status
    Check (@(Get-CafeCenterActivity -Root $root).Count -eq 1) 'Status refresh/cancel logged an action.'
    # Test stale-but-recent synthetic proof only in this disposable UI fixture;
    # a cancelled newer observation must not attribute a previously verified build.
    $agentRow=$view.Model.Rows[1]
    $agentRow.VersionState='VerifiedRuntime';$agentRow.Version='2026.12.24.17';$agentRow.CheckedUtc=[DateTime]::UtcNow.ToString('o')
    $view.Model.Stale=$true
    $null=$onClick.Invoke($view.Buttons.StartAgent,@([EventArgs]::Empty))
    Drain-Status
    $rows=@(Get-CafeCenterActivity -Root $root)
    Check ($rows.Count -eq 2 -and $rows[0].Build -ceq 'Not verified') 'Cancelled stale observation attributed verified build.'

    Check ((Get-CafeCenterActivityResult RepairCoreShortcut CoreShortcutCreated).Outcome -ceq 'Confirmed') 'Verified create-only outcome not recorded.'
    Check ((Get-CafeCenterActivityResult RepairCoreShortcut CoreShortcutConflict).Outcome -ceq 'Blocked') 'Foreign shortcut outcome not blocked.'
    Check ((Get-CafeCenterActivityResult StartAgent CoreShortcutCreated).Outcome -ceq 'Unconfirmed') 'Mismatched action falsely confirmed.'
    'PASS: integrated first paint, real fixed runspace status, Home proof unavailable, exact action callback/log, stale and cancellation. No live changes.'
}finally{
    $view.StatusTimer.Stop()
    if($view.Model.Job){
        $null=Read-CafeCenterStatusJob $view.Model.Job -Cancel
        $limit=[Diagnostics.Stopwatch]::StartNew()
        while(-not $view.Model.Job.Finished -and $limit.ElapsedMilliseconds -lt 6000){Start-Sleep -Milliseconds 50;$null=Read-CafeCenterStatusJob $view.Model.Job -Cancel}
    }
    $view.StatusTimer.Dispose();$view.Form.Dispose()
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterIntegratedFixture-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
