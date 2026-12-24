#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1') -Force -PassThru -DisableNameChecking
$dir=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreBackgroundFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
try{
    & $module {
        param($dir)
        $path=Join-Path $dir 'core.bat'
        $lock=Join-Path $dir 'window.lock'
        $opened=Join-Path $dir 'opened'
        $src='a'*40
        $newVersion='2026.12.24.6'
        $launcherSha='c'*64
        # Real nonblocking runspace worker and exact held entry lease, using
        # an inert local fake transport only. No GitHub calls or live setup.
        $fake=Join-Path $dir 'fixture-transport.psm1'
        [IO.File]::WriteAllText($fake,@'
function Save-CafeGitHubCoreUpdateCandidate($HighWaterVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256){
    Start-Sleep -Milliseconds 800
    return 'UpToDate'
}
Export-ModuleMember Save-CafeGitHubCoreUpdateCandidate
'@)
        $held=[Collections.Generic.List[IO.FileStream]]::new()
        $held.Add([IO.FileStream]::new($fake,'Open','Read','Read'))
        $policy=@{VerifierPath='inert';TrustedRootPath='inert';IndependentVerifierSha256=('1'*64);IndependentRootSha256=('2'*64)}
        $work=New-CoreBackgroundStageWorker $fake $policy '2026.12.24.5' $held
        if(-not $work){throw 'Separate background worker did not start.'}
        try{
            if((Read-CoreBackgroundStage $work).Status -cne 'Checking'){throw 'Optional stage did not run asynchronously.'}
            $blocked=$false
            try{$attempt=[IO.FileStream]::new($fake,'Open','ReadWrite','None');$attempt.Dispose()}catch{$blocked=$true}
            if(-not $blocked){throw 'Worker module lease did not protect exact input.'}
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do{$answer=Read-CoreBackgroundStage $work;if($answer.Status -ne 'Checking'){break};Start-Sleep -Milliseconds 25}while($clock.ElapsedMilliseconds -lt 8000)
            if($answer.Status -cne 'UpToDate'){throw 'Background worker result was not returned.'}
        }finally{Stop-CoreBackgroundStage $work}
        $reopen=[IO.FileStream]::new($fake,'Open','ReadWrite','None');$reopen.Dispose()
        $held=[Collections.Generic.List[IO.FileStream]]::new()
        $held.Add([IO.FileStream]::new($fake,'Open','Read','Read'))
        $work=New-CoreBackgroundStageWorker $fake $policy '2026.12.24.5' $held
        if(-not $work){throw 'Cancelable background worker did not start.'}
        Stop-CoreBackgroundStage $work
        $reopen=[IO.FileStream]::new($fake,'Open','ReadWrite','None');$reopen.Dispose()
        $fixtures=@(
            @{Reply='Available';Accept=$true;Expected='Available'},
            @{Reply='UpToDate';Accept=$false;Expected='UpToDate'},
            @{Reply='Mismatched';Accept=$false;Expected='Unavailable'},
            @{Reply='Busy';Accept=$false;Expected='Unavailable'}
        )
        foreach($case in $fixtures){
            $body=@'
$ErrorActionPreference='Stop'
[IO.File]::WriteAllText((Join-Path (Split-Path $env:CAFE_SCRIPT) 'opened'),'current UI initialized')
$clock=[Diagnostics.Stopwatch]::StartNew()
do{
    $offer=Get-CafeGitHubCoreBackgroundUpdateOffer
    if($offer.Status -ne 'Checking'){break}
    Start-Sleep -Milliseconds 20
}while($clock.ElapsedMilliseconds -lt 15000)
if($offer.Status -cne '__EXPECTED__'){throw 'Unexpected background response.'}
# Real hidden WinForms controls and timer callbacks, without opening a
# window or dialog on the test computer.
Add-Type -AssemblyName System.Windows.Forms
$form=[Windows.Forms.Form]::new();$label=[Windows.Forms.Label]::new()
$label.Text='Original dashboard subtitle';$form.Controls.Add($label)
try{
    Start-CafeGitHubCoreBackgroundUpdateBanner $form $label
    if($label.Text -cne 'Checking for verified Cafe updates...'){throw 'Pending check was not distinguished from UI readiness.'}
    $paint=[Diagnostics.Stopwatch]::StartNew()
    while($label.Text -eq 'Checking for verified Cafe updates...' -and $paint.ElapsedMilliseconds -lt 3000){
        [Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 25
    }
    $expectedBanner=if(__ACCEPT__){'Verified Cafe update 2026.12.24.6 available - click to update'}else{'Original dashboard subtitle'}
    if($label.Text -cne $expectedBanner){throw 'Incorrect terminal in-window banner.'}
}finally{$form.Dispose()}
if(__ACCEPT__){
    if(Request-CafeGitHubCoreBackgroundUpdate '2026.12.24.7' ('a'*40)){throw 'Mismatched version accepted.'}
    if(Request-CafeGitHubCoreBackgroundUpdate '2026.12.24.6' ('b'*40)){throw 'Mismatched source accepted.'}
    if(-not(Request-CafeGitHubCoreBackgroundUpdate '2026.12.24.6' ('a'*40))){throw 'Exact candidate acceptance rejected.'}
}elseif(Request-CafeGitHubCoreBackgroundUpdate '2026.12.24.6' ('a'*40)){throw 'Unavailable candidate accepted.'}
'@
            $body=$body.Replace('__EXPECTED__',$case.Expected).Replace('__ACCEPT__',$(if($case.Accept){'$true'}else{'$false'}))
            $source="@echo off`r`nexit /b 64`r`n# POWERSHELL_GUI`r`n# CAFE_CORE_BG_UPDATE_V1`r`n#"+('x'*9000)+"`r`n"+($body.Replace("`r`n","`n").Replace("`n","`r`n"))
            [IO.File]::WriteAllText($path,$source,[Text.UTF8Encoding]::new($false))
            [IO.File]::Delete($opened)
            $read=[IO.FileStream]::new($path,'Open','Read','Read')
            try{
                $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';AgentPath=$null;
                    LauncherPath=$path;LauncherSha256=(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant();Handles=@($read)}
                if(-not(Test-CoreBackgroundUpdateCapability $slot) -or $read.Position -ne 0){throw 'Verified new runtime capability was not found via bounded held header.'}
                $state=@{Polled=0;Started=$false;Stopped=$false;Opened=$false;Idle=0}
                $candidate=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';Version=$newVersion;SourceSha=$src;LauncherSha256=$launcherSha;Disposed=$false}
                $candidate|Add-Member -MemberType ScriptMethod -Name Dispose -Value {$this.Disposed=$true}
                $background=@{
                    Start={$state.Started=$true; return 'worker'}.GetNewClosure()
                    Poll={
                        param($work)
                        if($work -cne 'worker'){throw 'Wrong worker'}
                        $state.Polled++
                        if(-not [IO.File]::Exists($opened)){return [pscustomobject]@{Status='Checking'}}
                        $state.Opened=$true
                        if($case.Reply -ceq 'Busy'){return [pscustomobject]@{Status='Checking'}}
                        if($case.Reply -ceq 'UpToDate'){return [pscustomobject]@{Status='UpToDate'}}
                        return [pscustomobject]@{Status='Available';Version=$newVersion;Source=$src;LauncherSha256=$launcherSha}
                    }.GetNewClosure()
                    Open={
                        param($v,$s)
                        if($case.Reply -ceq 'Busy'){throw 'Busy fixture unexpectedly opened a candidate.'}
                        if($v -cne $newVersion -or $s -cne $src){throw 'Wrong proof coordinates.'}
                        if($case.Reply -ceq 'Mismatched'){$candidate.SourceSha='b'*40}
                        return $candidate
                    }.GetNewClosure()
                    Stop={param($work) $state.Stopped=$true}.GetNewClosure()
                    Idle={
                        $state.Idle++
                        return ($case.Reply -cne 'Busy' -or -not $state.Opened)
                    }.GetNewClosure()
                }
                $manual=@{Allowed=$true;Requested=$false;Accepted=$null}
                if(-not (Invoke-CoreLauncherChild $slot $lock $manual $background)){throw "Real child handoff failed for $($case.Reply)."}
                if(-not $state.Started -or -not $state.Stopped -or -not $state.Opened -or -not $state.Polled){throw 'Current window was not live before the background response or worker was not cleaned up.'}
                if($case.Accept){
                    if(-not $manual.Requested -or $manual.Accepted.Version -cne $newVersion -or $manual.Accepted.Source -cne $src -or $manual.Accepted.LauncherSha256 -cne $launcherSha -or -not $candidate.Disposed){throw 'Exact accepted candidate was not bound to the child exit.'}
                    $changed=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';Version=$newVersion;SourceSha=$src;LauncherSha256=('d'*64);Disposed=$false}
                    $changed|Add-Member -MemberType ScriptMethod -Name Dispose -Value {$this.Disposed=$true}
                    $blocked=$false
                    try{$null=Open-CoreAcceptedBackgroundCandidate $manual.Accepted $policy '2026.12.24.5' {param($p,$v,$s) $changed}.GetNewClosure()}catch{$blocked=$true}
                    if(-not $blocked -or -not $changed.Disposed){throw 'Post-consent changed verified runtime bytes were accepted.'}
                }elseif($manual.Requested -or $manual.Accepted){throw 'Unavailable/nonmatching candidate advanced the update loop.'}
                if($case.Reply -ceq 'Mismatched' -and -not $candidate.Disposed){throw 'Mismatching candidate lease leaked.'}
            }finally{$read.Dispose()}
        }
        # The new entry controller must not suppress the existing foreground
        # update prompt when its previously installed runtime lacks the hook.
        [IO.File]::WriteAllText($path,"@echo off`r`nexit /b 64`r`n# POWERSHELL_GUI`r`n# older verified payload"+('x'*9000))
        $read=[IO.FileStream]::new($path,'Open','Read','Read')
        try{
            $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';LauncherPath=$path;Handles=@($read)}
            if(Test-CoreBackgroundUpdateCapability $slot){throw 'Older retained runtime would lose its foreground update prompt.'}
        }finally{$read.Dispose()}
    } $dir
    'PASS: real verified child starts before background result, exact pipe-bound consent, stale or unavailable candidate rejected, worker and held candidate disposed.'
}finally{
    $item=Get-Item -LiteralPath $dir -ErrorAction SilentlyContinue
    if($item -and $item.Name -like 'CafeCoreBackgroundFixture-*' -and $item.Parent.FullName.TrimEnd('\','/') -ieq ([IO.Path]::GetTempPath()).TrimEnd('\','/') -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
