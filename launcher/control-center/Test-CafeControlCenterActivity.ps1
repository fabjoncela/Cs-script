#Requires -Version 5.1
param([switch]$ReviewOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert($Condition,[string]$Message){if(-not $Condition){throw $Message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$root=Join-Path $parent ('CafeCenterActivityFixture-'+[Guid]::NewGuid().ToString('N'))
$dir=Join-Path $root 'ControlCenter'
$null=[IO.Directory]::CreateDirectory($dir)
$path=Join-Path $dir 'activity.v1.json'
try{
    if($ReviewOnly){
        $review=Join-Path $root 'review-source'
        $built=& (Join-Path $PSScriptRoot 'New-CafeControlCenterActivitySourceReview.ps1') -OutputDirectory $review
        Assert ($built.Status -ceq 'SourceReviewOnlyNoAdmission') 'Unexpected Activity source admission'
        $reviewPath=Join-Path $review 'CafeControlCenterActivity-ReviewOnly.ps1'
        $denied=$false;try{& $reviewPath}catch{$denied=$_.Exception.Message -ceq 'Review-only Center source is not installable.'}
        Assert $denied 'Review-only source allowed normal launch'
        . $reviewPath -NoShow
    }else{. (Join-Path $PSScriptRoot 'CafeControlCenter.ps1') -NoShow}
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 0) 'Absent history not empty'
    Assert (Write-CafeCenterActivity -Root $root -Action 'StartAgent' -Outcome 'ManagedStartRequested' -Build '2026.12.24.17') 'First write failed'
    $rows=@(Get-CafeCenterActivity -Root $root)
    Assert ($rows.Count -eq 1 -and $rows[0].Component -ceq 'Home Agent' -and $rows[0].Outcome -ceq 'Requested' -and $rows[0].Build -ceq '2026.12.24.17') 'Requested not confirmed; verified build should be retained'
    Assert (Write-CafeCenterActivity -Root $root -Action 'QuitAgent' -Outcome 'AgentQuitConfirmed') 'Second write failed'
    Assert (Write-CafeCenterActivity -Root $root -Action 'OpenCafe' -Outcome 'DeferredBusy') 'Deferred write failed'
    Assert (Write-CafeCenterActivity -Root $root -Action 'MaintenanceEnable' -Outcome 'BindingRequired') 'Blocked write failed'
    Assert (Write-CafeCenterActivity -Root $root -Action 'StarterSettings' -Outcome 'TOKEN-FIXTURE C:\Users\Someone\path' -Build 'raw-network-address') 'Unknown outcome write failed'
    Assert (Write-CafeCenterActivity -Root $root -Action 'CheckAgentUpdate' -Outcome 'SECRET-FIXTURE' -Failed) 'Error write failed'
    $rows=@(Get-CafeCenterActivity -Root $root)
    Assert (($rows.Outcome -join ',') -ceq 'Failed,Unconfirmed,Blocked,Deferred,Confirmed,Requested') 'Outcome projection inaccurate'
    Assert ($rows[1].Build -ceq 'Not verified') 'Raw build not rejected'
    Assert (([IO.File]::ReadAllText($path)) -notmatch 'TOKEN-FIXTURE|SECRET-FIXTURE|Someone|raw-network-address') 'Raw outcome or build leaked'
    Assert (-not (Write-CafeCenterActivity -Root $root -Action 'secret-action' -Outcome 'Confirmed')) 'Unknown action accepted'
    $lock=[IO.FileStream]::new((Join-Path $dir 'activity.v1.lock'),'Open','ReadWrite','None')
    try{Assert (-not (Write-CafeCenterActivity -Root $root -Action 'Refresh' -Outcome 'Closed')) 'Concurrent write not deferred'}finally{$lock.Dispose()}
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 6) 'Concurrent writer damaged history'
    Assert (Write-CafeCenterActivity -Root $root -Action StartAgent -Outcome Enabled) 'Mismatch projection failed'
    Assert (@(Get-CafeCenterActivity -Root $root)[0].Outcome -ceq 'Unconfirmed') 'Mismatched action falsely confirmed'
    [IO.File]::WriteAllText((Join-Path $dir 'activity.v1.next'),'abandoned-stage')
    for($i=0;$i -lt 65;$i++){Assert (Write-CafeCenterActivity -Root $root -Action 'Refresh' -Outcome 'unknown fixture') 'Bounded write failed'}
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 60 -and ([IO.FileInfo]::new($path)).Length -le 48KB) 'Retention limit not enforced'
    $old=[DateTime]::UtcNow.AddDays(-31).ToString('yyyy-MM-ddTHH:mm:ssZ');$new=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    $good=@{Utc=$new;Component='Managed Cafe';Action='OpenCafe';Outcome='Confirmed';Stage='Local result';Build='Not verified'}
    $aged=$good.Clone();$aged.Utc=$old
    $badComponent=$good.Clone();$badComponent.Component='TOKEN-FIXTURE'
    $extra=$good.Clone();$extra.Extra='secret'
    if($ReviewOnly){
    $wrongConfirm=$good.Clone();$wrongConfirm.Action='CheckAgentUpdate';$wrongConfirm.Component='Home Agent'
    $wrongStage=$good.Clone();$wrongStage.Stage='Awaiting verification'
    $wrongRequest=$good.Clone();$wrongRequest.Action='StartAgent';$wrongRequest.Component='Home Agent';$wrongRequest.Outcome='Requested'
    $wrongDeferred=$good.Clone();$wrongDeferred.Outcome='Deferred'
    $lowercase=[ordered]@{utc=$new;Component='Managed Cafe';Action='OpenCafe';Outcome='Confirmed';Stage='Local result';Build='Not verified'}
    [IO.File]::WriteAllText($path,(@{Schema=1;Records=@($aged,$badComponent,$extra,$wrongConfirm,$wrongStage,$wrongRequest,$wrongDeferred,$lowercase,$good)}|ConvertTo-Json -Depth 4))
    }else{
    [IO.File]::WriteAllText($path,(@{Schema=1;Records=@($aged,$badComponent,$extra,$good)}|ConvertTo-Json -Depth 4))
    }
    $rows=@(Get-CafeCenterActivity -Root $root)
    Assert ($rows.Count -eq 1 -and $rows[0].Action -ceq 'OpenCafe') 'Malformed or aged row returned'
    if($ReviewOnly){
    [IO.File]::WriteAllText($path,(@{Schema='1';Records=@($good)}|ConvertTo-Json -Depth 4))
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 0) 'String schema accepted'
    [IO.File]::WriteAllText($path,(@{schema=1;Records=@($good)}|ConvertTo-Json -Depth 4))
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 0) 'Case-shifted schema accepted'
    }
    [IO.File]::WriteAllText($path,('x'*50000))
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 0) 'Oversized history returned'
    Assert (Write-CafeCenterActivity -Root $root -Action 'Refresh' -Outcome $null) 'Malformed history recovery failed'
    Assert (@(Get-CafeCenterActivity -Root $root).Count -eq 1) 'History recovery did not produce one safe row'
    $mirror=Join-Path $root 'Mirror';$mirrorDir=Join-Path $mirror 'ControlCenter';$null=[IO.Directory]::CreateDirectory($mirrorDir);[IO.File]::Copy($path,(Join-Path $mirrorDir 'activity.v1.json'))
    $link=Join-Path $root 'redirect';$null=New-Item -ItemType Junction -Path $link -Target $mirror
    Assert (-not (Write-CafeCenterActivity -Root $link -Action 'Refresh' -Outcome 'Closed')) 'Redirected root allowed'
    Assert (@(Get-CafeCenterActivity -Root $link).Count -eq 0) 'Redirected root read allowed'
    [IO.Directory]::Delete($link)
    Assert (@(Get-ChildItem -LiteralPath $dir -File | Where-Object Name -ceq 'activity.v1.next').Count -eq 0) 'Staging files leaked'
    'PASS: local bounded Activity projection, retention, invalid inputs, record-only outcomes, lock contention, malformed/redirected files; no network or installed profile access.'
}finally{
    if([IO.Path]::GetFullPath($root).StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($root) -like 'CafeCenterActivityFixture-*'){Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue}
}
