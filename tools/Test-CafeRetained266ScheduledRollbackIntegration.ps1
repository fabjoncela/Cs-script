#Requires -Version 5.1
# Exact retained .26.6 source-only/disposable integration. No live task,
# agent, network, GitHub proof, or installation; release/proof adapters inert.
param([string]$Repository=(Split-Path -Parent $PSScriptRoot))
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Native Windows PowerShell 5.1 required.'}
$revision='555e0cb0227683f16892f19279eb5c94f964e2f0'
$pins=@{'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1'='331a30b1625606488f79c0cae28c0421ea4e7237';
    'home-remote/managed/CafeManagedGitHubHomeUpdateState.psm1'='cd2bdf80db8f69e2253faafe877872e7e1919677';'home-remote/HomeRemote.ps1'='232d0537f719401360c0d82bcc038055d1c9ba00'}
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath());$scratch=Join-Path $base ('CafeScheduledRollbackFixture-'+[guid]::NewGuid().ToString('N'))
$zip=Join-Path $scratch 'old.zip';$source=Join-Path $scratch 'source';$managedRoot=Join-Path $scratch 'Managed';$pairRoot=Join-Path $scratch 'HomeRemote'
$utf=[Text.UTF8Encoding]::new($false,$true)
foreach($leaf in $pins.Keys){if((git --no-replace-objects -C $Repository rev-parse ($revision+':'+$leaf)).Trim() -cne $pins[$leaf]){throw 'Fixed retained source unavailable.'}}
[void][IO.Directory]::CreateDirectory($scratch)
$controllerModule=$null;$runtimeModule=$null
try {
    git --no-replace-objects -C $Repository archive --format=zip "--output=$zip" $revision
    if($LASTEXITCODE -ne 0){throw 'Fixed source archive failed.'}
    Expand-Archive -LiteralPath $zip -DestinationPath $source
    foreach($leaf in $pins.Keys){
        $file=Join-Path $source $leaf;$text=$utf.GetString([IO.File]::ReadAllBytes($file)).Replace("`r`n","`n")
        [IO.File]::WriteAllText($file,$text,$utf)
        if((git --no-replace-objects -C $Repository hash-object --no-filters $file).Trim() -cne $pins[$leaf]){throw 'Retained source bytes differ.'}
    }
    [void][IO.Directory]::CreateDirectory($managedRoot);[void][IO.Directory]::CreateDirectory($pairRoot)
    [IO.File]::WriteAllText((Join-Path $pairRoot 'Device.json'),'synthetic pair only',$utf)
    $handoff=Join-Path $managedRoot 'github-home-handoff.lock';[IO.File]::WriteAllBytes($handoff,[byte[]]@())
    $managedSource=Join-Path $source 'home-remote/managed';$controllerPath=Join-Path $managedSource 'CafeManagedGitHubHomeSignIn.psm1'
    $statePath=Join-Path $managedSource 'CafeManagedGitHubHomeUpdateState.psm1';$agentPath=Join-Path $source 'home-remote/HomeRemote.ps1'
    $controllerModule=Import-Module $controllerPath -PassThru -DisableNameChecking;$stateModule=Import-Module $statePath -PassThru -DisableNameChecking
    # The actual boot-state selection branch executes under the mock external
    # boot adapter's genuine exclusive disposable handoff, not a mock journal.
    $text=[IO.File]::ReadAllText($controllerPath,$utf)
    $start=$text.IndexOf('        $pickVersion=$record.version',[StringComparison]::Ordinal)
    $end=$text.IndexOf('        $trust=@{Family=', $start,[StringComparison]::Ordinal)
    if($start -lt 0 -or $end -le $start){throw 'Exact boot selection branch missing.'}
    $bootSelection=$text.Substring($start,$end-$start).Replace('$PSScriptRoot',("'"+$managedSource+"'"))
    $errors=$null;$tokens=$null;$agentAst=[Management.Automation.Language.Parser]::ParseFile($agentPath,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Retained agent source failed to parse.'}
    $agentDefs=@(foreach($name in 'Request-HomeGitHubIdleYield','Enter-HomeIdleDesktopFence','Confirm-HomeGitHubTrayUpdate'){
        $n=$agentAst.Find({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -ceq $name},$true)
        if(-not $n){throw "Retained fixture dependency missing: $name"};$n.Extent.Text
    })
    $runtimePath=Join-Path $scratch 'FixtureRuntime.psm1';$catalogue=Join-Path $scratch 'fixture-release.json'
    [IO.File]::WriteAllText($runtimePath,@'
function Save-CafeGitHubHomeUpdateCandidate {
    param($CurrentVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256)
    if($IndependentVerifierSha256 -cne ('1'*64) -or $IndependentRootSha256 -cne ('2'*64) -or $VerifierPath -ine (Join-Path $TrustedRootPath 'fixture-release.json')){throw 'Unexpected fixture proof adapter input.'}
    $cfg=ConvertFrom-Json ([IO.File]::ReadAllText($VerifierPath));if([version]$cfg.Version -le [version]$CurrentVersion){return 'UpToDate'}
    $slot=Join-Path $TrustedRootPath ('slot-'+$cfg.Version);$a=Join-Path $slot 'HomeRemote.ps1';$b=Join-Path $slot 'cafe.bat'
    $held=@([IO.FileStream]::new($a,'Open','Read','Read'),[IO.FileStream]::new($b,'Open','Read','Read'))
    $out=@{Status='RetainedProofVerifiedHeld';Family='Home';Version=$cfg.Version;SourceSha=$cfg.Source;AgentPath=$a;LauncherPath=$b;LauncherSha256=(Get-FileHash -LiteralPath $b).Hash.ToLowerInvariant();Handles=$held}
    $out|Add-Member ScriptMethod Dispose {foreach($h in $this.Handles){$h.Dispose()}};return $out
}
Export-ModuleMember -Function Save-CafeGitHubHomeUpdateCandidate
'@,$utf)
    $versions=@('2026.12.26.6','2026.12.26.7','2026.12.26.8','2026.12.26.9')
    $sources=@{};for($i=0;$i -lt $versions.Count;$i++){
        $v=$versions[$i];$sources[$v]=([string]($i+6)*40);$slot=Join-Path $scratch ('slot-'+$v);[void][IO.Directory]::CreateDirectory($slot)
        [IO.File]::WriteAllLines((Join-Path $slot 'HomeRemote.ps1'),@('# CAFE_GITHUB_MANAGED_HOME_TRAY_V1','# CAFE_GITHUB_MANAGED_HOME_TRIAL_V1','# CAFE_GITHUB_MANAGED_HOME_IDLE_UPDATE_V1','# CAFE_GITHUB_MANAGED_HOME_SETTINGS_HANDOFF_V1'),$utf)
        [IO.File]::WriteAllText((Join-Path $slot 'cafe.bat'),(@('@echo off','# POWERSHELL_GUI','# CAFE_MANAGED_LAUNCH_V1',"'inert fixture'") -join "`r`n"),$utf)
    }
    $fixture=@{Root=$managedRoot;Scratch=$scratch;Handoff=$handoff;Catalogue=$catalogue;Versions=$versions;Sources=$sources;BootSelection=$bootSelection;AgentDefs=$agentDefs;
        Record=@{owner='S-1-5-21-1-2-3-1001';controller='a'*64;version=$versions[0];source=$sources[$versions[0]];autoUpdates=$true;verifierPath=$catalogue;rootPath=$scratch;verifier='1'*64;root='2'*64};
        Calls=[Collections.Generic.List[string]]::new();Boots=0;Closes=0;Yields=0;Case='';Target='';Scheduled=$false;FixturePolls=0;LastSelection=$null}
    $runtimeModule=& $controllerModule {
        param($f,$runtimePath)
        $script:Integration=$f
        $mock=Import-Module $runtimePath -PassThru -DisableNameChecking -Force
        if((Get-Command Save-CafeGitHubHomeUpdateCandidate -CommandType Function).Module.Path -ine $runtimePath){throw 'Fixture release adapter not selected.'}
        function script:New-CafeGitHubHomeManualUpdateSignal {return}
        function script:Get-CafeHomeStartupPreferenceFromBoot {return 'Enabled'}
        function script:Test-CafeManagedCS2Idle {return $true}
        function script:Enter-CafeManagedActivityFence($Root){[IO.FileStream]::new((Join-Path $Root 'activity.lock'),'OpenOrCreate','ReadWrite','None')}
        function script:Test-CafeGitHubHomeDesktopFree {return $true}
        function script:Open-CafeCommittedGitHubHomeAtSignIn {
            param($PairedUserSid,$AuthenticatedControllerSha256,[switch]$InspectOnly)
            $f=$script:Integration;$record=$f.Record;$context=@{Root=$f.Root};$routeLock=[IO.FileStream]::new($f.Handoff,'Open','ReadWrite','None')
            $keep=$false
            try{
                . ([scriptblock]::Create($f.BootSelection));$f.LastSelection=$pendingState
                $dir=Join-Path $f.Scratch ('slot-'+$pickVersion);$a=Join-Path $dir 'HomeRemote.ps1';$b=Join-Path $dir 'cafe.bat'
                $slot=@{Status='RetainedProofVerifiedHeld';Family='Home';Version=$pickVersion;SourceSha=$pickSource;AgentPath=$a;LauncherPath=$b;LauncherSha256=(Get-FileHash -LiteralPath $b).Hash.ToLowerInvariant();Handles=@([IO.FileStream]::new($a,'Open','Read','Read'),[IO.FileStream]::new($b,'Open','Read','Read'))}
                $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';Record=$record;Slot=$slot;HandoffLock=$routeLock;StillOwnsRoute={return $true};UpdateState=$pendingState;UpdateTrial=$null;ControllerReview=$null;Trace=$f}
                $boot|Add-Member ScriptMethod Dispose {foreach($h in $this.Slot.Handles){$h.Dispose()};$this.HandoffLock.Dispose();$this.Trace.Closes++}
                $keep=$true;$f.Boots++;return $boot
            }finally{if(-not $keep){$routeLock.Dispose()}}
        }
        function script:Invoke-CafeGitHubHomeTrayFromVerifiedBoot($Boot){
            $f=$script:Integration;$f.Calls.Add($Boot.Slot.Version)
            foreach($definition in $f.AgentDefs){. ([scriptblock]::Create($definition))}
            function Test-HomeUnlockedDesktop {return $true};function Test-HomeAgentCS2Session {return $false}
            function Test-HomeGitHubLauncherFence {return $true};function Enter-HomeManagedActivity($m){[IO.FileStream]::new((Join-Path $m.Root 'activity.lock'),'OpenOrCreate','ReadWrite','None')}
            function Write-HomeGitHubTrayTrialDiagnostic {}
            function Test-HomeGitHubAgentDispatch($m,[switch]$VerifyRelease){return [bool]$VerifyRelease}
            function Read-HomeConfig {return @{Origin='mock-only';Token='fixture-only'}}
            function Call-Home($Origin,$Token,$Route,$Payload){if($Origin -cne 'mock-only' -or $Token -cne 'fixture-only' -or $Route -cne '/device/v2/poll' -or $Payload.ready -ne $false -or @($Payload.allowed).Count){throw 'Unsafe fixture health call.'};$f.FixturePolls++;return @{job=$null}}
            $managed=@{Root=$f.Root;GitHubStartupOnly=$true;GitHubBoot=$Boot;Version=$Boot.Slot.Version}
            if($Boot.UpdateTrial){
                if($f.Case -ceq 'Uncertain'){return 'TrayExitUnconfirmed'}
                if($f.Case -ceq 'Definite'){$Boot.UpdateTrial.Confirm={return $false}}
                if(-not (Confirm-HomeGitHubTrayUpdate $managed $null)){return 'VerifiedTrayTrialFailed'}
                return 'VerifiedTrayClosed'
            }
            if($f.Scheduled){return 'VerifiedTrayClosed'}
            # Simulate publication only after the existing agent starts. The
            # real monitor discovers from this inert catalogue, not the net.
            $f.Scheduled=$true
            [IO.File]::WriteAllText($f.Catalogue,(@{Version=$f.Target;Source=$f.Sources[$f.Target]}|ConvertTo-Json -Compress))
            $monitor=New-CafeGitHubHomeIdleMonitor $Boot
            try{
                # Verify the real monotonic four-hour boundary, then advance
                # only the fixture timer to avoid actually waiting four hours.
                if((Get-CafeGitHubHomeUpdateCheckDisposition @{Pending=$null;Offered='';Next=[long]14400000;QuotaUntil=0} 14399999 $null) -cne 'Wait' -or
                   (Get-CafeGitHubHomeUpdateCheckDisposition @{Pending=$null;Offered='';Next=[long]14400000;QuotaUntil=0} 14400000 $null) -cne 'Scheduled'){throw 'Actual scheduled boundary changed.'}
                & $monitor.Poll.Module {if($monitor.Next -ne 14400000){throw 'Initial scheduled time changed.'};$monitor.Next=[long]0}
                $watch=[Diagnostics.Stopwatch]::StartNew();$offered=$false
                while(-not $offered -and $watch.ElapsedMilliseconds -lt 5000){$offered=& $monitor.Poll;Start-Sleep -Milliseconds 10}
                if(-not $offered){throw 'Exact scheduled worker did not offer fixture candidate.'}
                $Boot|Add-Member NoteProperty IdleUpdatePoll $monitor.Poll
                $state=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$true;ManagedInFlight=$false;AdvancedBusy=$false;YieldForUpdate=$false})
                $view=@{Enabled=$true};$wake=[Threading.AutoResetEvent]::new($false);$ctx=[pscustomobject]@{Exited=$false};$ctx|Add-Member ScriptMethod ExitThread {$this.Exited=$true}
                try{Request-HomeGitHubIdleYield $managed $state $view $wake $ctx;if(-not $ctx.Exited -or -not $state.YieldForUpdate -or -not $state.Quitting){throw 'Exact idle yield refused fixture offer.'};$f.Yields++}
                finally{$wake.Dispose()}
                return 'VerifiedTrayYieldForUpdate'
            }finally{& $monitor.Close}
        }
        return $mock
    } $fixture $runtimePath
    $active=$versions[0]
    foreach($case in 'Definite','Healthy','Uncertain'){
        $fixture.Case=$case;$fixture.Target=switch($case){Definite{$versions[1]} Healthy{$versions[2]} Uncertain{$versions[3]}}
        $fixture.Calls.Clear();$fixture.Scheduled=$false;$fixture.Boots=0;$fixture.Closes=0;$fixture.Yields=0;$fixture.FixturePolls=0
        [IO.File]::WriteAllText($catalogue,(@{Version=$active;Source=$sources[$active]}|ConvertTo-Json -Compress))
        $result=Invoke-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $fixture.Record.owner -AuthenticatedControllerSha256 $fixture.Record.controller
        $lease=[IO.FileStream]::new($handoff,'Open','ReadWrite','None')
        try{$selected=Update-CafeGitHubHomeSelection -Root $managedRoot -Lock $lease -Enrollment $fixture.Record -Operation Read}finally{$lease.Dispose()}
        if($fixture.Boots -ne 2 -or $fixture.Closes -ne 2 -or $fixture.Yields -ne 1 -or $selected.High -cne $fixture.Target){throw 'Scheduled route did not yield/reenter exactly once.'}
        if($case -ceq 'Definite'){
            if($result -cne 'VerifiedTrayClosed' -or $selected.Active -cne $active -or $selected.Pending -or $fixture.FixturePolls -ne 1 -or ($fixture.Calls -join ',') -cne "$active,$($fixture.Target),$active"){throw 'Definite failed scheduled trial did not restore prior exact selection.'}
        }elseif($case -ceq 'Healthy'){
            if($result -cne 'VerifiedTrayClosed' -or $selected.Active -cne $fixture.Target -or $selected.Pending -or $fixture.FixturePolls -ne 1 -or ($fixture.Calls -join ',') -cne "$active,$($fixture.Target)"){throw 'Healthy scheduled trial did not confirm exact selection.'};$active=$fixture.Target
        }else{
            if($result -cne 'TrayExitUnconfirmed' -or $selected.Active -cne $active -or $selected.Pending -cne $fixture.Target -or $fixture.FixturePolls -ne 0 -or ($fixture.Calls -join ',') -cne "$active,$($fixture.Target)"){throw 'Uncertain trial started another worker or lost protected pending state.'}
            $fixture.Calls.Clear();$fixture.Boots=0;$fixture.Closes=0;$fixture.Yields=0
            $again=Invoke-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $fixture.Record.owner -AuthenticatedControllerSha256 $fixture.Record.controller
            $lease=[IO.FileStream]::new($handoff,'Open','ReadWrite','None')
            try{$recovered=Update-CafeGitHubHomeSelection -Root $managedRoot -Lock $lease -Enrollment $fixture.Record -Operation Read}finally{$lease.Dispose()}
            if($again -cne 'VerifiedTrayClosed' -or $fixture.Boots -ne 1 -or $fixture.Closes -ne 1 -or $fixture.Yields -ne 0 -or $recovered.Active -cne $active -or $recovered.High -cne $fixture.Target -or $recovered.Pending -or ($fixture.Calls -join ',') -cne $active){throw 'Next exclusive boot failed to restore or replayed uncertain candidate.'}
        }
    }
    'PASS: exact retained .26.6 scheduled offer, guarded idle yield, actual protected trial/rollback/confirm, uncertain exit and next exclusive boot recovery without replay. Fixture proof/transport only.'
}finally{
    if($runtimeModule){Remove-Module $runtimeModule -ErrorAction SilentlyContinue};if($controllerModule){Remove-Module $controllerModule -ErrorAction SilentlyContinue}
    $resolved=[IO.Path]::GetFullPath($scratch)
    if($resolved -ine $scratch -or [IO.Path]::GetDirectoryName($resolved) -ine $base.TrimEnd([IO.Path]::DirectorySeparatorChar) -or [IO.Path]::GetFileName($resolved) -cnotmatch '\ACafeScheduledRollbackFixture-[a-f0-9]{32}\z'){throw 'Refusing unexpected fixture cleanup path.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
