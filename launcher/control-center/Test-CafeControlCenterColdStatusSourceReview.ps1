#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Native Windows PowerShell 5.1 required'}
function Check($value,[string]$message){if(-not $value){throw $message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterColdFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'HomeRemote'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'ControlCenter'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'Managed'))
[IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"HomePC"}')
$view=$null;$bitmap=$null;$graphic=$null;$event=$null;$job=$null
try{
    $dir=Join-Path $root 'generated'
    $b=& (Join-Path $PSScriptRoot 'New-CafeControlCenterColdStatusSourceReview.ps1') -OutputDirectory $dir
    Check ($b.Status -ceq 'SourceReviewOnlyNoAdmission') 'Unexpected generated authority'
    $path=Join-Path $dir 'CafeControlCenterCold-ReviewOnly.ps1'
    $denied=$false;try{& $path}catch{$denied=$_.Exception.Message -ceq 'Review-only Center source is not installable.'}
    Check $denied 'Normal launch allowed'
    . $path -NoShow
    Check (-not(Get-CafeCenterIndependentHomeStatusAdmissionReview)) 'Unexpected native admission'
    foreach($name in 'New-CafeCenterForm','Invoke-CafeCenterBoundHomeAction','Invoke-CafeCenterCoreOpen','Get-CafeCenterStandaloneActions','Invoke-CafeCenterCore46RepairHandoff'){
        Check (-not(Get-Command $name -CommandType Function -ErrorAction SilentlyContinue)) 'Operational callback escaped cold qualification'
    }
    function Get-CafeCenterHeldHomeStatusReview {throw 'Unadmitted native status launched'}
    function Read-CafeCenterFixedHomeStatusProcess {throw 'Unadmitted native launch'}
    $view=New-CafeCenterColdStatusShellReview $root
    $flags=[Reflection.BindingFlags]'Instance,NonPublic'
    $onShown=[Windows.Forms.Form].GetMethod('OnShown',$flags)
    $onPaint=[Windows.Forms.Control].GetMethod('OnPaint',$flags)
    $onTick=[Windows.Forms.Timer].GetMethod('OnTick',$flags)
    $onClick=[Windows.Forms.Control].GetMethod('OnClick',$flags)
    function Tick { $null=$onTick.Invoke($view.Timer,@([EventArgs]::Empty)) }
    function Drain {
        $sw=[Diagnostics.Stopwatch]::StartNew()
        while($view.Model.Job -and $sw.ElapsedMilliseconds -lt 6500){Start-Sleep -Milliseconds 30;Tick}
        Check (-not $view.Model.Job) 'Review worker failed to drain'
    }
    Check ($view.Status.Text -ceq 'Not checked / Unknown' -and -not $view.Action.Enabled -and -not $view.Model.Job) 'Initial shell performed status work'
    $null=$onShown.Invoke($view.Form,@([EventArgs]::Empty));Tick;Tick
    Check ($view.Model.Requests -eq 0 -and -not $view.Model.Job) 'Worker began before first paint'
    $bitmap=[Drawing.Bitmap]::new(500,240);$graphic=[Drawing.Graphics]::FromImage($bitmap)
    $event=[Windows.Forms.PaintEventArgs]::new($graphic,[Drawing.Rectangle]::new(0,0,500,240))
    $null=$onPaint.Invoke($view.Form,@($event));Check ($view.Model.Painted -and -not $view.Model.Job) 'Paint synchronously performed status work'
    Tick
    Check ($view.Model.Requests -eq 1 -and $view.Model.Job -and -not $view.Model.Job.Invocation -and -not $view.Action.Enabled) 'Cold runspace opened synchronously or enabled action'
    Drain
    Check ($view.Model.Finished -eq 1 -and $view.Model.Rows.Count -eq 4 -and @($view.Model.Capabilities).Count -eq 0 -and -not $view.Action.Enabled) 'Unbound Home claimed fresh capability or action'
    $rows=@($view.Model.Rows)
    $now=[DateTime]::UtcNow.Ticks
    Check (Test-CafeCenterColdCapabilityReview @() $rows $now) 'Fresh empty capability projection refused'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Core') $rows $now)) 'Core capability admitted on Home rows'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open','Start','Unpair') $rows $now)) 'Unknown capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open','Start','Open') $rows $now)) 'Duplicate capability admitted'
    Check (Test-CafeCenterColdCapabilityReview @('Home','Open','Start') $rows $now) 'Closed inert Home capability vector refused'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open','Start') $rows ($now+[TimeSpan]::FromSeconds(16).Ticks))) 'Stale capability evidence admitted'
    # Actual native opening cancellation must not invoke the worker and must
    # retain the one job until asynchronous open cleanup is complete.
    $job=Start-CafeCenterStatusJob -Root $root
    Check ($job -and -not $job.Invocation) 'Expected asynchronous opening'
    $r=Read-CafeCenterStatusJob $job -Cancel
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while(-not $job.Finished -and $watch.ElapsedMilliseconds -lt 6500){Start-Sleep -Milliseconds 30;$r=Read-CafeCenterStatusJob $job -Cancel}
    Check ($job.Finished -and -not $job.Invocation -and $r.Status -ceq 'Unavailable') 'Cancelled open started or failed to drain'
    $job=$null
    $job=Start-CafeCenterStatusJob -Root $root -Now ([DateTime]::UtcNow.AddSeconds(-20).Ticks)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while(-not $job.Finished -and $watch.ElapsedMilliseconds -lt 6500){Start-Sleep -Milliseconds 30;$r=Read-CafeCenterStatusJob $job}
    Check ($job.Finished -and $r.Status -ceq 'Unavailable') 'Expired row evidence was accepted'
    $job=$null
    [IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"InternetCafe"}')
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty))
    Check ($view.Model.Rows.Count -eq 0 -and -not $view.Action.Enabled) 'Refresh retained old actionable evidence'
    Tick;Drain
    Check ($view.Model.Requests -eq 2 -and $view.Model.Rows.Count -eq 1 -and @($view.Model.Capabilities).Count -eq 0 -and -not $view.Action.Enabled) 'Regular Core mode acquired Home capabilities'
    'PASS: inert first paint, async opening, one worker, cancellation, closed fresh capability projection, stale refusal, mode separation, no action authority.'
}finally{
    if($job -and -not $job.Finished){$sw=[Diagnostics.Stopwatch]::StartNew();while(-not $job.Finished -and $sw.ElapsedMilliseconds -lt 6500){$null=Read-CafeCenterStatusJob $job -Cancel;Start-Sleep -Milliseconds 30}}
    if($view){$view.Timer.Stop();if($view.Model.Job){$sw=[Diagnostics.Stopwatch]::StartNew();while(-not $view.Model.Job.Finished -and $sw.ElapsedMilliseconds -lt 6500){$null=Read-CafeCenterStatusJob $view.Model.Job -Cancel;Start-Sleep -Milliseconds 30}};$view.Timer.Dispose();$view.Form.Dispose()}
    if($event){$event.Dispose()};if($graphic){$graphic.Dispose()};if($bitmap){$bitmap.Dispose()}
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if(($job -and -not $job.Finished) -or ($view -and $view.Model.Job -and -not $view.Model.Job.Finished)){throw 'Fixture job cleanup unconfirmed; scratch retained'}
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterColdFixture-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
