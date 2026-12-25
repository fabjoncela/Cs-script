#Requires -Version 5.1
# Called only after genuine Core .24.6 setup by a reviewed hosted standard-user supervisor.
# Never run against the installed user's profile. No task/command or Home credential is invoked.
function Invoke-HostedCoreCompanionStatusTrial {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,
          [Parameter(Mandatory)][string]$FixtureRoot,
          [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$CompanionVersion,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$CompanionSource,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$CompanionSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$CompanionProofSha256)
    Set-StrictMode -Version Latest
    $ErrorActionPreference='Stop'
    # Reject every ordinary/real Windows account before reading an input or touching a path.
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if($PSVersionTable.PSEdition -cne 'Desktop' -or $identity.User.Value -cne $ExpectedSid -or $identity.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
           $self.SessionId -eq 0 -or -not [Environment]::UserInteractive -or -not $local -or
           $local -cnotmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z' -or $env:LOCALAPPDATA -ine $local){
            throw 'Expected exact throwaway standard-user Windows profile.'
        }
    }finally{$self.Dispose();$identity.Dispose()}
    if([version]$CompanionVersion -le [version]'2026.12.24.18' -or $CompanionSource -ceq 'd0f715540e22993ba20dcfc0cc760745d97ca7f1'){
        throw 'Expected independently reviewed newer Home-family companion, not the Core baseline.'
    }
    $fixture=[IO.Path]::GetFullPath($FixtureRoot)
    $programData=[Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    if([IO.Path]::GetDirectoryName($fixture) -ine $programData -or [IO.Path]::GetFileName($fixture) -cnotmatch '\ACafeCoreHostedPilot-[a-f0-9]{32}\z'){
        throw 'Expected the reviewed supervisor input directory.'
    }
    function Assert-TestPath([string]$Path,[switch]$Directory){
        for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
            $a=[IO.File]::GetAttributes($cursor)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or (([bool]($a -band [IO.FileAttributes]::Directory)) -ne ($Directory -or $cursor -ine $Path))){throw 'Unexpected fixture path identity.'}
        }
    }
    function Digest([string]$Path){(Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()}
    function Assert-Status($Condition,[string]$Message){if(-not $Condition){throw $Message}}
    Write-Host 'PHASE: companion test disposable profile and fixture identity verified.'; $root=Join-Path $local 'CafeLauncher';$managed=Join-Path $root 'Managed';$homeDirectory=Join-Path $root 'HomeRemote'
    $entry=Join-Path $managed 'entry\cafe.bat';$state=Join-Path $managed 'github-core-state.v1'
    $runtime=Join-Path $root 'GitHubRuntimeIntake\Core\cafe-core-runtime-2026.12.24.6'
    $bat=Join-Path $runtime 'cafe.bat';$bundle=Join-Path $runtime 'cafe-core-runtime.zip';$manifest=Join-Path $runtime 'cafe-core-runtime.manifest.json'
    $proof=Join-Path $runtime 'runtime-proof.jsonl';$receipt=Join-Path $managed 'github-core-portable-redirect.v1'
    foreach($p in @($entry,$state,$bat,$bundle,$manifest,$proof,$receipt)){Assert-TestPath $p}
    if([IO.Directory]::Exists($homeDirectory) -or [IO.File]::Exists((Join-Path $managed 'github-home-active.v1'))){throw 'Unexpected Home components in disposable Core profile.'}
    if((Digest $bundle) -cne 'baeaa8d74891d2db39c4d4534bff63fe975e31e08a98eca69c1cf3c40e638523' -or
       (Digest $manifest) -cne 'bfba5e496fa6f76fc245fce69835d5ed104a4bb1903fcd2ea89a276e431f01df' -or
       (Digest $proof) -cne 'f561b0a4d6584e127fc84833db5bc80e4419653fdb82e2701f15b293d37fa0a5'){
        throw 'Installed disposable .24.6 retained public proof differs from approved input.'
    }
    Write-Host 'PHASE: companion test exact retained Core baseline verified.'; $before=@{};foreach($p in @($entry,$state,$bat,$bundle,$manifest,$proof,$receipt)){$before[$p]=Digest $p}
    $center=Join-Path $fixture 'companion\CafeControlCenter.ps1';$centerProof=Join-Path $fixture 'companion\control-center-proof.jsonl'
    $trust=Join-Path $local 'CafeIndependentTestVerifier';$gh=Join-Path $trust 'gh.exe';$trustedRoot=Join-Path $trust 'trusted-root.jsonl'
    $installer=Join-Path $fixture 'trusted-companion-checkout\launcher\control-center\CafeControlCenterInstall.psm1'
    foreach($p in @($center,$centerProof,$gh,$trustedRoot,$installer)){Assert-TestPath $p}
    if((Digest $center) -cne $CompanionSha256 -or (Digest $centerProof) -cne $CompanionProofSha256 -or
       (Digest $gh) -cne '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -or
       (Digest $trustedRoot) -cne '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'){
        throw 'Exact approved companion/proof or independent verifier input differs.'
    }
    # Read only bytes already verified by the existing independent companion proof policy.
    # The supervisor copies only the fixed installer closure from the exact reviewed commit.
    Write-Host 'PHASE: companion test exact candidate and verifier bytes verified, checking attestation.'; $m=Import-Module -Name $installer -PassThru -DisableNameChecking
    $bytes=& $m {param($v,$s,$c,$p,$gh,$root,$pin)
        if($script:ExpectedCompanion -cne $pin){throw 'Candidate differs from reviewed companion pin.'}
        ,(Read-CenterVerifiedAsset Home $v $s $c $p $gh $root '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' $pin)
    } $CompanionVersion $CompanionSource $center $centerProof $gh $trustedRoot $CompanionSha256
    if($bytes -isnot [byte[]] -or $bytes.Length -lt 1 -or $bytes.Length -gt 128KB){throw 'No exact proved companion bytes returned.'}
    Write-Host 'PHASE: companion test genuine attestation accepted, loading NoShow.'; . ([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($bytes))) -NoShow
    function Read-JobResult([switch]$Deep){
        $job=Start-CafeCenterStatusJob -Root $root -IncludeRetainedProof:$Deep
        if(-not $job){throw 'Status worker unavailable.'}
        $watch=[Diagnostics.Stopwatch]::StartNew()
        do{$result=Read-CafeCenterStatusJob $job;if($result.Status -cin @('Checking','Stopping')){Start-Sleep -Milliseconds 50}}while($result.Status -cin @('Checking','Stopping') -and $watch.Elapsed.TotalSeconds -lt 25)
        if(-not $job.Finished){throw 'Status worker did not drain within bound.'}
        if($result.Status -cne 'Checked' -or @($result.Rows).Count -ne 1 -or $result.Rows[0].Id -cne 'cafe'){throw 'Core status did not return exactly one Cafe row.'}
        return $result.Rows[0]
    }
    Write-Host 'PHASE: companion test fast status observation.'; $fast=Read-JobResult
    Assert-Status ($fast.ReasonCode -ceq 'CoreEntryVerified' -and $fast.Version -ceq 'Unknown' -and $fast.VersionState -ceq 'Unavailable' -and $fast.Update -ceq 'Not checked') 'Fast observation incorrectly claims active proof/update.'
    Write-Host 'PHASE: companion test deep retained runtime status.'; $deep=Read-JobResult -Deep
    Assert-Status ($deep.ReasonCode -ceq 'CoreRuntimeVerified' -and $deep.Version -ceq '2026.12.24.6' -and $deep.VersionState -ceq 'VerifiedRuntime' -and $deep.Update -ceq 'Not checked') 'Actual retained Core proof/version not reported.'
    $checked=[DateTime]::ParseExact($deep.CheckedUtc,'o',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)
    Assert-Status ((Get-CafeCenterStatusFreshness $deep $checked.Ticks) -and -not(Get-CafeCenterStatusFreshness $deep $checked.AddSeconds(16).Ticks)) 'Stale status classified as current.'
    Write-Host 'PASS: actual Core 24.6 fast entry, deep retained version, stale refusal and one Core row.'
    # Disable network transport for this disposable process only. Offline attestation must use the retained local trust root/bundle.
    $saved=@{};foreach($key in 'HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY'){$saved[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
    try{
        foreach($key in 'HTTP_PROXY','HTTPS_PROXY','ALL_PROXY'){[Environment]::SetEnvironmentVariable($key,'http://127.0.0.1:9','Process')}
        [Environment]::SetEnvironmentVariable('NO_PROXY',$null,'Process')
        Write-Host 'PHASE: companion test offline retained runtime status.'; $offline=Read-JobResult -Deep
        Assert-Status ($offline.ReasonCode -ceq 'CoreRuntimeVerified' -and $offline.Version -ceq '2026.12.24.6' -and $offline.Update -ceq 'Not checked') 'Retained proof unavailable with disposable process proxy blocked.'
    }finally{foreach($key in $saved.Keys){[Environment]::SetEnvironmentVariable($key,$saved[$key],'Process')}}
    # Tamper only the closed disposable runtime, then restore exact bytes and reverify. Never run tampered bytes.
    $original=[IO.File]::ReadAllBytes($bat)
    try{
        Write-Host 'PHASE: companion test disposable payload tamper refusal.'; [IO.File]::AppendAllText($bat,'fixture-tamper')
        $tampered=Read-JobResult -Deep
        Assert-Status ($tampered.Version -ceq 'Unknown' -and $tampered.VersionState -cne 'VerifiedRuntime') 'Tampered retained payload was shown as proved.'
    }finally{[IO.File]::WriteAllBytes($bat,$original)}
    $restored=Read-JobResult -Deep
    Assert-Status ($restored.Version -ceq '2026.12.24.6' -and $restored.VersionState -ceq 'VerifiedRuntime') 'Exact restored retained payload failed.'
    # A genuine installed Core route, not merely the synthetic protected fixture,
    # must support the exact independently proved companion's repair callback.
    # The standard-user/profile guards above run before this disposable link test.
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    Assert-Status ($desktop -and $profile -and [IO.Path]::GetFullPath($desktop).StartsWith($profile.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)) 'Disposable Desktop identity unavailable.'
    Assert-TestPath $desktop -Directory
    $link=Join-Path $desktop 'Cafe.lnk'
    $backup=Join-Path $desktop 'Cafe.review-original.lnk'
    Assert-TestPath $link
    Assert-Status (-not [IO.File]::Exists($backup) -and -not [IO.Directory]::Exists($backup)) 'Unexpected disposable backup.'
    $originalLink=Digest $link
    Assert-Status ((Invoke-CafeCenterCoreShortcutRepair $root) -ceq 'CoreShortcutAlreadyCurrent' -and (Digest $link) -ceq $originalLink) 'Actual existing shortcut not recognized without mutation.'
    $centerDir=Join-Path $root 'ControlCenter'
    if(-not [IO.Directory]::Exists($centerDir)){$null=[IO.Directory]::CreateDirectory($centerDir)}
    Assert-TestPath $centerDir -Directory
    Assert-Status (@(Get-CafeCenterActivity -Root $root).Count -eq 0) 'Unexpected preexisting Activity in disposable profile.'
    $actions=Get-CafeCenterStandaloneActions $root
    Assert-Status ($actions.Count -eq 2 -and $actions.ContainsKey('CoreOpen') -and $actions.ContainsKey('RepairCoreShortcut')) 'Exact Core action authority unavailable.'
    $view=$null;$foreignHash=$null;$recreatedHash=$null
    [IO.File]::Move($link,$backup)
    try{
        $foreign=[Text.UTF8Encoding]::new($false).GetBytes('Disposable foreign shortcut witness')
        $handle=[IO.FileStream]::new($link,'CreateNew','Write','None')
        try{$handle.Write($foreign,0,$foreign.Length);$handle.Flush($true)}finally{$handle.Dispose()}
        $foreignHash=Digest $link
        $view=New-CafeCenterForm -Root $root -Actions $actions
        $flags=[Reflection.BindingFlags]'Instance,NonPublic'
        $onShown=[Windows.Forms.Form].GetMethod('OnShown',$flags)
        $onTick=[Windows.Forms.Timer].GetMethod('OnTick',$flags)
        $onClick=[Windows.Forms.Control].GetMethod('OnClick',$flags)
        function Drain-RepairActivityStatus{
            $deadline=[Diagnostics.Stopwatch]::StartNew()
            while($view.Model.Job -and $deadline.ElapsedMilliseconds -lt 8000){
                Start-Sleep -Milliseconds 50
                $null=$onTick.Invoke($view.StatusTimer,@([EventArgs]::Empty))
            }
            Assert-Status (-not $view.Model.Job) 'Repair Activity status worker did not drain.'
        }
        $view.Form.CreateControl()
        $null=$onShown.Invoke($view.Form,@([EventArgs]::Empty))
        Drain-RepairActivityStatus
        Assert-Status ($view.Buttons.ContainsKey('RepairCoreShortcut') -and -not $view.Buttons.ContainsKey('StartAgent')) 'Incorrect Core-only action visibility.'
        $null=$onClick.Invoke($view.Buttons.RepairCoreShortcut,@([EventArgs]::Empty))
        Drain-RepairActivityStatus
        $rows=@(Get-CafeCenterActivity -Root $root)
        Assert-Status ((Digest $link) -ceq $foreignHash -and $rows.Count -eq 1 -and $rows[0].Action -ceq 'RepairCoreShortcut' -and $rows[0].Outcome -ceq 'Blocked' -and $view.Notice.Text -match 'Existing Desktop shortcut preserved') 'Foreign link or actual blocked Activity changed.'
        [IO.File]::Delete($link)
        $null=$onClick.Invoke($view.Buttons.RepairCoreShortcut,@([EventArgs]::Empty))
        Drain-RepairActivityStatus
        Assert-TestPath $link
        Assert-Status ((Invoke-CafeCenterCoreShortcutRepair $root) -ceq 'CoreShortcutAlreadyCurrent') 'Actual recreated link not recognized by exact publisher.'
        $recreatedHash=Digest $link
        $rows=@(Get-CafeCenterActivity -Root $root)
        Assert-Status ($rows.Count -eq 2 -and $rows[0].Action -ceq 'RepairCoreShortcut' -and $rows[0].Outcome -ceq 'Confirmed' -and $rows[1].Outcome -ceq 'Blocked' -and $view.Notice.Text -match 'Missing Desktop Cafe shortcut created') 'Actual repaired shortcut and Activity outcome mismatch.'
        Assert-Status ((Digest $backup) -ceq $originalLink) 'Original link backup changed.'
        Write-Host 'PASS: actual disposable Core restore/create-only shortcut callback, foreign conflict, Activity blocked/confirmed; no Home controls.'
    }finally{
        if($view){
            $view.StatusTimer.Stop()
            if($view.Model.Job){
                $null=Read-CafeCenterStatusJob $view.Model.Job -Cancel
                $watch=[Diagnostics.Stopwatch]::StartNew()
                while(-not $view.Model.Job.Finished -and $watch.ElapsedMilliseconds -lt 6000){Start-Sleep -Milliseconds 50;$null=Read-CafeCenterStatusJob $view.Model.Job -Cancel}
            }
            $view.StatusTimer.Dispose();$view.Form.Dispose()
        }
        # Restore only the exact original owned disposable link, never replace
        # arbitrary bytes. The hosted supervisor cleans the throwaway profile.
        if([IO.File]::Exists($link)){
            $h=Digest $link
            if($h -cne $foreignHash -and $h -cne $recreatedHash){throw 'Unexpected disposable link; refusing replacement.'}
            [IO.File]::Delete($link)
        }
        Assert-Status ((Digest $backup) -ceq $originalLink) 'Original disposable link unavailable.'
        [IO.File]::Move($backup,$link)
    }
    Assert-Status ((Digest $link) -ceq $originalLink) 'Original disposable shortcut restoration failed.'

    foreach($p in $before.Keys){Assert-Status ((Digest $p) -ceq $before[$p]) 'Status fixture changed the original route/proof/payload.'}
    Assert-Status (-not [IO.Directory]::Exists($homeDirectory) -and -not [IO.File]::Exists((Join-Path $managed 'github-home-active.v1'))) 'Status fixture created Home state.'
    Write-Host 'PASS: offline retained proof, tampered payload refusal, exact restoration and no Home state creation.'
}
