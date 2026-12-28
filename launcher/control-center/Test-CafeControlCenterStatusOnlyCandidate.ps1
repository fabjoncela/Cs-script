#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Check($value,[string]$message){if(-not $value){throw $message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterStatusOnlyFixture-'+[guid]::NewGuid().ToString('N'))
$view=$null
try{
    $null=[IO.Directory]::CreateDirectory($root)
    $out=Join-Path $root 'subject'
    $receipt=& (Join-Path $PSScriptRoot 'New-CafeControlCenterStatusOnlyCandidate.ps1') -OutputDirectory $out
    $path=Join-Path $out 'CafeControlCenter.ps1'
    Check ($receipt.Status -ceq 'NeedsGitHubAttestationStatusOnly' -and $receipt.Bytes -eq 113793 -and $receipt.SHA256 -ceq '2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20') 'Exact status-only subject mismatch'
    Check (@(Get-ChildItem -LiteralPath $out -Force).Count -eq 1 -and (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $receipt.SHA256) 'Candidate closure mismatch'
    $denied=$false
    try{& $path -NoShow -LocalActions @{StartAgent={throw 'unexpected action'}}}catch{$denied=$_.FullyQualifiedErrorId -match 'NamedParameterNotFound'}
    Check $denied 'Status-only subject accepted a local action map'
    . $path -NoShow
    Check (-not (Get-CafeCenterIndependentHomeStatusAdmissionReview)) 'Native status admission unexpectedly present'
    $fixture=Join-Path $root 'home'
    foreach($name in @('ControlCenter','HomeRemote','Managed')){$null=[IO.Directory]::CreateDirectory((Join-Path $fixture $name))}
    [IO.File]::WriteAllText((Join-Path $fixture 'DeviceSettings.json'),'{"Environment":"HomePC"}')
    # Deliberately try both the alternate action map and dynamic resolver.
    function Get-CafeCenterStandaloneActions {throw 'Resolver must not run'}
    $view=New-CafeCenterForm -Root $fixture -Actions @{StartAgent={throw 'Unexpected action'}} -ResolveStandaloneActions
    Check ($view.Form.Text -ceq 'Cafe Control Center (status only)' -and $view.Model.Actions.Count -eq 0 -and $view.Buttons.Count -eq 0) 'Candidate did not discard operational callbacks'
    $flags=[Reflection.BindingFlags]'Instance,NonPublic'
    $onShown=[Windows.Forms.Form].GetMethod('OnShown',$flags);$onTick=[Windows.Forms.Timer].GetMethod('OnTick',$flags)
    $onClick=[Windows.Forms.Control].GetMethod('OnClick',$flags)
    function Drain {
        $watch=[Diagnostics.Stopwatch]::StartNew()
        while($view.Model.Job -and $watch.ElapsedMilliseconds -lt 6000){Start-Sleep -Milliseconds 30;$null=$onTick.Invoke($view.StatusTimer,@([EventArgs]::Empty))}
        Check (-not $view.Model.Job -and -not $view.Model.Stale) 'Status check did not settle'
    }
    $view.Form.CreateControl();$null=$onShown.Invoke($view.Form,@([EventArgs]::Empty));Drain
    Check ($view.Cards.Count -eq 4 -and $view.Buttons.Count -eq 0 -and $view.Model.Actions.Count -eq 0 -and $view.DeepCheck.Text -ceq 'Verify Home versions') 'Status-only Home layout escaped action fence'
    $null=$onClick.Invoke($view.DeepCheck,@([EventArgs]::Empty));Drain
    Check (@($view.Model.Rows|Where-Object Version -cne 'Unknown').Count -eq 0 -and $view.Buttons.Count -eq 0) 'Unadmitted Home version or control'
    [IO.File]::WriteAllText((Join-Path $fixture 'DeviceSettings.json'),'{"Environment":"InternetCafe"}')
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty));Drain
    Check ($view.Cards.Count -eq 1 -and $view.Buttons.Count -eq 0 -and $view.Model.Actions.Count -eq 0) 'Core status-only separation failed'
    'PASS exact same-family status-only subject, Home/Core UI and closed action map, Unknown until independent admission.'
}finally{
    if($view){
        $view.StatusTimer.Stop()
        if($view.Model.Job){$null=Read-CafeCenterStatusJob $view.Model.Job -Cancel}
        $view.StatusTimer.Dispose();$view.Form.Dispose()
    }
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterStatusOnlyFixture-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
