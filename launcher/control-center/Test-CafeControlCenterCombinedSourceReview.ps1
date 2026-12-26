#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
function Check($Value,[string]$Message){if(-not $Value){throw $Message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterCombinedFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'ControlCenter'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'HomeRemote'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'Managed'))
[IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"HomePC"}')
$view=$null
try{
    $dir=Join-Path $root 'source'
    $built=& (Join-Path $PSScriptRoot 'New-CafeControlCenterCombinedSourceReview.ps1') -OutputDirectory $dir
    Check ($built.Status -ceq 'SourceReviewOnlyNoAdmission') 'Unexpected combined admission'
    $path=Join-Path $dir 'CafeControlCenterCombined-ReviewOnly.ps1'
    $denied=$false;try{& $path}catch{$denied=$_.Exception.Message -ceq 'Review-only Center source is not installable.'}
    Check $denied 'Combined source allowed normal launch'
    . $path -NoShow
    Check (-not(Get-CafeCenterIndependentHomeStatusAdmissionReview)) 'Unexpected native admission'
    foreach($name in @('Open-CafeCenterCore46RepairHeldFile','Test-CafeCenterCore46RepairIdle','Receive-CafeCenterCore46RepairAsset','Read-CafeCenterCore46RepairTerminal','Invoke-CafeCenterCore46RepairHandoff')){
        Check (-not(Get-Command $name -CommandType Function -ErrorAction SilentlyContinue)) 'Operational repair function escaped eligibility closure'
    }
    Check ((Get-CafeCenterCore46RepairEligibility $root) -ceq 'CoreRepairUnavailable') 'Foreign root eligible'
    $owner='S-1-5-21-1-2-3-4'
    $catalog=Get-CafeCenterCore46RepairCatalog
    $plan=@{Owner=$owner;Version=$catalog.Version;Source=$catalog.Source;Minimum=$catalog.Minimum;GhPin=$catalog.GhPin;RootPin=$catalog.RootPin;Pins=$catalog.Pins.Clone()}
    Check (Test-CafeCenterCore46RepairPlan $plan $owner) 'Exact inert plan denied'
    $plan.Pins['launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1']='0'*64
    Check (-not(Test-CafeCenterCore46RepairPlan $plan $owner)) 'Different closure eligible'
    function Get-CafeCenterCore46RepairEligibility {throw 'Home must not probe Core repair eligibility'}
    function Get-CafeCenterHeldHomeStatusReview {throw 'Unadmitted native transport called'}
    function Read-CafeCenterFixedHomeStatusProcess {throw 'Unadmitted native launch called'}
    $fixture=@{Count=0}
    $view=New-CafeCenterForm -Root $root -Actions @{StartAgent={$fixture.Count++;'ManagedStartRequested'}.GetNewClosure()}
    $flags=[Reflection.BindingFlags]'Instance,NonPublic'
    $onShown=[Windows.Forms.Form].GetMethod('OnShown',$flags)
    $onTick=[Windows.Forms.Timer].GetMethod('OnTick',$flags)
    $onClick=[Windows.Forms.Control].GetMethod('OnClick',$flags)
    $getState=[Windows.Forms.Control].GetMethod('GetState',$flags)
    function Drain {
        $watch=[Diagnostics.Stopwatch]::StartNew()
        while($view.Model.Job -and $watch.ElapsedMilliseconds -lt 6000){
            Start-Sleep -Milliseconds 30
            $null=$onTick.Invoke($view.StatusTimer,@([EventArgs]::Empty))
        }
        Check (-not $view.Model.Job -and -not $view.Model.Stale) 'Combined status did not drain'
    }
    Check ($view.Cards.Count -eq 1 -and $view.Cards.cafe.Health.Text -ceq 'Status: Not checked' -and -not $view.Model.Job) 'First paint changed'
    $view.Form.CreateControl()
    $null=$onShown.Invoke($view.Form,@([EventArgs]::Empty));Drain
    Check ($view.Cards.Count -eq 4 -and $view.DeepCheck.Text -ceq 'Verify Home versions' -and $getState.Invoke($view.DeepCheck,@([int]2)) -and $view.Buttons.ContainsKey('StartAgent') -and -not $view.Buttons.ContainsKey('RepairCoreShortcut')) 'Home control routing changed'
    $null=$onClick.Invoke($view.DeepCheck,@([EventArgs]::Empty));Drain
    Check (@($view.Model.Rows|Where-Object Version -cne 'Unknown').Count -eq 0) 'Unadmitted Home status claimed version'
    $null=$onClick.Invoke($view.Buttons.StartAgent,@([EventArgs]::Empty));Drain
    $rows=@(Get-CafeCenterActivity -Root $root)
    Check ($fixture.Count -eq 1 -and $rows.Count -eq 1 -and $rows[0].Outcome -ceq 'Requested' -and $rows[0].Build -ceq 'Not verified') 'Original action or closed Activity changed'
    $file=Join-Path $root 'ControlCenter\activity.v1.json'
    $forged=[ordered]@{Utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ');Component='Home Agent';Action='CheckAgentUpdate';Outcome='Confirmed';Stage='Local result';Build='Not verified'}
    [IO.File]::WriteAllText($file,(@{Schema=1;Records=@($forged)}|ConvertTo-Json -Depth 4))
    Check (@(Get-CafeCenterActivity -Root $root).Count -eq 0) 'Invalid Activity result accepted'
    # New review composition must preserve Core separation and no controls
    # granted from Home/Activity status. Change only disposable fixture mode.
    [IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"InternetCafe"}')
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty));Drain
    Check ($view.Cards.Count -eq 1 -and $view.DeepCheck.Text -ceq 'Verify Core version' -and -not $getState.Invoke($view.DeepCheck,@([int]2)) -and -not $view.Buttons.ContainsKey('StartAgent')) 'Core mode controls changed'
    # Positive mapping is an inert fixture only, not true Core enrollment.
    function Get-CafeCenterVerifiedStatus {param($Root,$Now) New-CafeCenterStatusRow 'cafe' 'Managed Cafe' 'Verified stable entry' 'Not confirmed' 'Foreground launch' 'CoreEntryVerified' -Now $Now}
    function Get-CafeCenterVerifiedCoreRuntimeStatus {return [pscustomobject]@{Status='CoreRuntimeVerified';Version='2026.12.24.6'}}
    function Get-CafeCenterCore46RepairEligibility {return 'Core46RepairEligible'}
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty));Drain
    Check ($view.DeepCheck.Text -ceq 'Verify Core version' -and $getState.Invoke($view.DeepCheck,@([int]2))) 'Core deep button lost'
    $null=$onClick.Invoke($view.DeepCheck,@([EventArgs]::Empty));Drain
    Check ($view.Cards.cafe.Health.Text -match 'Core repair eligibility \(review only\): Exact entry eligible' -and $view.Model.Rows[0].Version -ceq '2026.12.24.6' -and $view.Buttons.Count -eq 0) 'Review-only eligibility projection or controls changed'
    'PASS: combined review-only normal launch refusal; canonical WinForms first paint, Home deep-check Unknown, original fixed action and closed Activity, regular Core separation.'
}finally{
    if($view){
        $view.StatusTimer.Stop()
        if($view.Model.Job){
            $null=Read-CafeCenterStatusJob $view.Model.Job -Cancel
            $watch=[Diagnostics.Stopwatch]::StartNew()
            while(-not $view.Model.Job.Finished -and $watch.ElapsedMilliseconds -lt 6000){Start-Sleep -Milliseconds 30;$null=Read-CafeCenterStatusJob $view.Model.Job -Cancel}
        }
        $view.StatusTimer.Dispose();$view.Form.Dispose()
    }
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterCombinedFixture-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
