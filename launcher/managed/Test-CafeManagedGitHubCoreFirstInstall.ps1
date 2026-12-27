#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -Force -DisableNameChecking
$base=Join-Path ([IO.Path]::GetTempPath()) ('CafeGitHubCoreInstallFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($base)
$parent=Join-Path $base 'CafeLauncher'
$desktop=Join-Path $base 'Desktop'
$null=[IO.Directory]::CreateDirectory($parent)
$null=[IO.Directory]::CreateDirectory($desktop)
$localInstaller=@{Version='2026.12.22.2';MinimumVersion='2026.12.19.14';ApprovedSourceSha=('1'*40);
                  IndependentVerifierSha256=('2'*64);IndependentRootSha256=('3'*64)}
try{
    $trust=@{'gh.exe'=[Text.Encoding]::ASCII.GetBytes('inert');'trusted-root.jsonl'=[Text.Encoding]::ASCII.GetBytes('inert')}
    $plan=& $m {param($e) New-CoreEntryPlan 'S-1-5-21-1-2-3-1001' $e} $localInstaller
    if($plan.Files.Count -ne 5 -or $plan.Digest -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unexpected Core controller closure.'}
    $portable=Join-Path $base 'cafe (4).bat'
    [IO.File]::WriteAllText($portable,'original portable BAT')
    $decline=Install-CafeGitHubCoreFirst @localInstaller -ReleaseDirectory $base -VerifierPath $portable -TrustedRootPath $portable -ExplicitConsent:$false
    if($decline -cne 'NotAuthorized'){throw 'First setup proceeded without explicit consent.'}
    & $m {param($r) Assert-CoreMode $r} $parent
    [IO.File]::WriteAllText((Join-Path $parent 'DeviceSettings.json'),'{"Environment":"HomePC"}')
    $blocked=$false
    try{& $m {param($r) Assert-CoreMode $r} $parent}catch{$blocked=$true}
    if(-not $blocked){throw 'Core setup accepted Home mode.'}
    [IO.File]::WriteAllText((Join-Path $parent 'DeviceSettings.json'),'{"Environment":"InternetCafe"}')
    $profile=Join-Path $parent 'Managed'
    $link=Join-Path $desktop 'Cafe.lnk'
    $deferred=& $m {param($r,$d,$p,$t,$a) Install-CoreRoutes $r $d 'S-1-5-21-1-2-3-1001' $p $t $a {$false}} $parent $desktop $localInstaller $trust $plan
    if($deferred.Status -cne 'DeferredBusy' -or (Test-Path -LiteralPath $profile) -or (Test-Path -LiteralPath $link) -or
       @(Get-ChildItem -LiteralPath $parent -Filter '.github-core-install-*').Count){throw 'Busy setup left an installed route or scratch files.'}
    $setup=& $m {param($r,$d,$p,$t,$a) Install-CoreRoutes $r $d 'S-1-5-21-1-2-3-1001' $p $t $a {$true}} $parent $desktop $localInstaller $trust $plan
    if($setup.Status -cne 'Installed' -or $setup.Shortcut -cne 'Created' -or [IO.File]::ReadAllText($portable) -cne 'original portable BAT' -or
       [IO.File]::Exists((Join-Path $profile 'shared-launch.json'))){throw 'Wrong first setup result, or portable route changed.'}
    $shell=New-Object -ComObject WScript.Shell
    $route=$shell.CreateShortcut($link)
    $entry=Join-Path $profile 'entry\cafe.bat'
    try{if($route.TargetPath -ine $entry -or $route.Arguments){throw 'Cafe shortcut points outside its stable entry.'}}
    finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($route);[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    if((Get-FileHash -LiteralPath $entry -Algorithm SHA256).Hash.ToLowerInvariant() -cne $plan.Digest){throw 'Published stable entry changed.'}
    # The committed receipt must identify the exact same stable entry, and
    # may not appear before a verified setup commits its root.
    $redirect=Join-Path $profile 'github-core-portable-redirect.v1'
    if(-not [IO.File]::Exists($redirect)){throw 'Committed Core redirect receipt missing.'}
    Add-Type -AssemblyName System.Security
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $clear=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($redirect),
        $utf8.GetBytes('CafeGitHubCorePortableRedirect-v1|'+$profile.ToUpperInvariant()),[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $binding=ConvertFrom-Json -InputObject $utf8.GetString($clear)
    if($binding.schema -ne 1 -or $binding.owner -cne 'S-1-5-21-1-2-3-1001' -or $binding.family -cne 'Core' -or
       $binding.entrySha256 -cne $plan.Digest){throw 'Core receipt does not bind the staged stable entry.'}
    $again=& $m {param($r,$d,$p,$t,$a) Install-CoreRoutes $r $d 'S-1-5-21-1-2-3-1001' $p $t $a {throw 'Existing root must remain untouched.'}} $parent $desktop $localInstaller $trust $plan
    if($again.Status -cne 'AlreadyProvisioned'){throw 'Existing managed store was not preserved.'}

    $other=Join-Path $base 'OtherCafeProfile'
    $null=[IO.Directory]::CreateDirectory($other)
    [IO.File]::WriteAllText($link,'unowned shortcut fixture')
    $collision=& $m {param($r,$d,$p,$t,$a) Install-CoreRoutes $r $d 'S-1-5-21-1-2-3-1001' $p $t $a {$true}} $other $desktop $localInstaller $trust $plan
    if($collision.Shortcut -cne 'ShortcutConflict' -or [IO.File]::ReadAllText($link) -cne 'unowned shortcut fixture'){
        throw 'First setup replaced another desktop shortcut.'
    }
    'PASS: independently pinned Core route assembly, real scratch Desktop shortcut, no consent/paired or busy mutation, portable fallback, existing store/link preservation.'

    & $m {
        param($r,$policy)
        $ctx=New-CoreStateContext $r $policy 'S-1-5-21-1-2-3-1001'
        $runs=[Collections.Generic.List[string]]::new()
        $case=@{Offer='2026.12.22.3';Mode='Decline';FailVersion='';FailOutcome='Unknown';Damaged='';Ask=0}
        $open={
            param($policy,$v,$sha)
            if($case.Damaged -ceq $v){throw 'fixture active slot is damaged'}
            $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';Version=$v;SourceSha=$sha}
            $slot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
            return $slot
        }
        $stage={
            param($policy,$floor)
            if($case.Mode -ceq 'Offline'){throw 'no network'}
            if([version]$case.Offer -le [version]$floor){return 'UpToDate'}
            & $open $policy $case.Offer ('4'*40)
        }
        $approve={param($old,$new) $case.Ask++;return ($case.Mode -ceq 'Approve')}
        $launch={
            param($slot,[ref]$dispatch)
            $runs.Add($slot.Version)
            if($case.FailVersion -ceq $slot.Version){if($dispatch){$dispatch.Value=$case.FailOutcome};if($case.FailOutcome -ceq 'Dispatched'){return $false};throw 'fixture launch failure'}
            return $true
        }
        $idle={$true}
        $first=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        if($first -cne 'Closed' -or (Read-CoreState $ctx).Active -cne $policy.Version -or
           ($runs -join ',') -cne $policy.Version -or $case.Ask -ne 1){throw 'No did not retain the installed version.'}
        $case.Mode='Approve';$runs.Clear()
        $second=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        $selected=Read-CoreState $ctx
        if($second -cne 'Updated' -or $selected.Active -cne $case.Offer -or $selected.Previous -cne $policy.Version -or
           ($runs -join ',') -cne $case.Offer){throw 'Yes did not confirm the exact Core update and retain its previous version.'}
        $case.Offer='2026.12.22.4';$case.FailVersion=$case.Offer;$runs.Clear()
        $failure=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        $selected=Read-CoreState $ctx
        if($failure -cne 'PreviousKeptNoReopen' -or $selected.Active -cne '2026.12.22.3' -or $selected.High -cne $case.Offer -or
           ($runs -join ',') -cne '2026.12.22.4'){throw 'An uncertain update must retain the prior selection without reopening it.'}
        $runs.Clear()
        $retry=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        if($retry -cne 'Closed' -or ($runs -join ',') -cne '2026.12.22.3' -or $case.Ask -ne 3){throw 'Failed runtime unexpectedly retried.'}
        $case.Offer='2026.12.22.5';$case.FailVersion=$case.Offer;$case.FailOutcome='Dispatched';$runs.Clear()
        $dispatched=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        if($dispatched -cne 'PreviousKeptNoReopen' -or ($runs -join ',') -cne $case.Offer -or (Read-CoreState $ctx).High -cne $case.Offer){throw 'An actually dispatched child failure reopened the prior UI.'}
        $case.Offer='2026.12.22.6';$case.FailVersion=$case.Offer;$case.FailOutcome='KnownPreDispatchFailure';$runs.Clear()
        $safe=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        if($safe -cne 'PreviousKept' -or ($runs -join ',') -cne '2026.12.22.6,2026.12.22.3' -or (Read-CoreState $ctx).High -cne $case.Offer){throw 'Known pre-dispatch failure lost the safe prior launch or floor.'}
        $case.Mode='Offline';$case.Damaged='2026.12.22.3';$case.FailVersion=$policy.Version;$runs.Clear()
        $failedPrior=$false
        try{$null=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle}catch{$failedPrior=$true}
        if(-not $failedPrior -or (Read-CoreState $ctx).Active -cne '2026.12.22.3' -or (Read-CoreState $ctx).Previous -cne $policy.Version){throw 'Unconfirmed prior launch overwrote protected selection.'}
        $case.FailVersion='';$runs.Clear()
        $offline=Invoke-CoreDesktopSelection $ctx $policy $open $stage $approve $launch $idle
        if($offline -cne 'Closed' -or ($runs -join ',') -cne $policy.Version -or
           (Read-CoreState $ctx).High -cne '2026.12.22.6'){throw 'Offline startup did not keep its verified prior route or high-water mark.'}
        [IO.File]::WriteAllText($ctx.Path,'altered')
        $rejected=$false
        try{$null=Read-CoreState $ctx}catch{$rejected=$true}
        if(-not $rejected){throw 'Altered protected state was accepted.'}
    } $profile $localInstaller
    'PASS: foreground No and Yes, second update, failed trial fallback, blocked repeat, offline prior slot fallback and altered selection.'

    & $m {
        param($fixture,$repo)
        $dir=Join-Path $fixture 'HeldCorePayload'
        $null=[IO.Directory]::CreateDirectory($dir)
        $bat=Join-Path $dir 'cafe.bat'
        $mark=Join-Path $dir 'opened'
        $window=Join-Path $dir 'window.lock'
        $encoding=[Text.UTF8Encoding]::new($false)
        # Real WinForms callbacks resolve the same helpers as portable Cafe:
        # an event's GetNewClosure must see the payload's script-scope code.
        $lines=@('@echo off','exit /b 64','# POWERSHELL_GUI',
            'Add-Type -AssemblyName System.Windows.Forms',
            'function Write-CafeFixtureProof { [IO.File]::WriteAllText((Join-Path (Split-Path $env:CAFE_SCRIPT) ''opened''),$env:CAFE_MANAGED_LAUNCH) }',
            '$button=[Windows.Forms.Button]::new()',
            '$button.Add_SizeChanged({Write-CafeFixtureProof}.GetNewClosure())',
            '$button.Width=$button.Width+7',
            '$button.Dispose()')
        [IO.File]::WriteAllText($bat,($lines -join ([string][char]13+[char]10)),$encoding)
        $read=[IO.FileStream]::new($bat,'Open','Read','Read')
        try{
            $sha=(Get-FileHash -LiteralPath $bat -Algorithm SHA256).Hash.ToLowerInvariant()
            $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';AgentPath=$null;
                LauncherPath=$bat;LauncherSha256=$sha;Handles=@($read)}
            $invalid=Join-Path $dir 'invalid-payload.bat'
            $badLines=@('@echo off','exit /b 64','# POWERSHELL_GUI','throw "fixture never executes"; (')
            [IO.File]::WriteAllText($invalid,($badLines -join [Environment]::NewLine),$encoding)
            $badRead=[IO.FileStream]::new($invalid,'Open','Read','Read')
            try{
                $badSlot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';AgentPath=$null;
                    LauncherPath=$invalid;LauncherSha256=(Get-FileHash -LiteralPath $invalid).Hash.ToLowerInvariant();Handles=@($badRead)}
                $rejected=$false
                try{$null=Get-CoreLauncherScript $badSlot}catch{$rejected=$true}
                if(-not $rejected){throw 'Malformed verified Core syntax was accepted.'}
            }finally{$badRead.Dispose()}
            $payload=Get-CoreLauncherScript $slot
            $expected=$lines[3..($lines.Length-1)] -join [Environment]::NewLine
            if($payload -isnot [string] -or $payload -cne $expected){throw 'Verified source preflight did not return identical text.'}
            if(-not (Invoke-CoreLauncherChild $slot $window) -or [IO.File]::ReadAllText($mark) -cne '1'){
                throw 'Verified foreground child did not start from the retained byte identity.'
            }
            [IO.File]::Delete($mark)
            $busy=[IO.FileStream]::new($window,'OpenOrCreate','ReadWrite','None')
            try{
                $dispatch='Unknown'
                if((Invoke-CoreLauncherChild $slot $window -DispatchOutcome ([ref]$dispatch)) -or $dispatch -cne 'Dispatched' -or [IO.File]::Exists($mark)){
                    throw 'A surviving desktop child lease did not prevent a second launch.'
                }
            }finally{$busy.Dispose()}
        }finally{$read.Dispose()}
        $manualBat=Join-Path $dir 'manual.bat'
        # Execute the real Settings callback inside the actual guarded child.
        # Substitute only its dialog UI with an inert Yes/OK response and the
        # process lookup with an empty disposable observation. No real Cafe
        # window, process, profile or network is used. The native WinForms event,
        # HOME automatic variable, callback scope and verified wrapper remain real.
        $stock=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
        $marker='# POWERSHELL_GUI'+[Environment]::NewLine
        $tokens=$null;$parseErrors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($stock.Substring($stock.IndexOf($marker)+$marker.Length),[ref]$tokens,[ref]$parseErrors)
        if($parseErrors.Count){throw 'Real launcher GUI failed parsing.'}
        $fn=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Request-CafeManagedUpdateNow'},$true))
        if($fn.Count -ne 1){throw 'Actual managed-update callback could not be isolated.'}
        $handler='$managedUpdateButton.Add_Click({Request-CafeManagedUpdateNow $form})'
        if(-not $stock.Contains($handler)){throw 'Settings callback changed; update the fixture.'}
        $callback=$fn[0].Extent.Text
        if(([regex]::Matches($callback,'\[Windows\.Forms\.MessageBox\]::Show')).Count -ne 4){throw 'Dialog call boundary changed.'}
        $callback=$callback.Replace('[Windows.Forms.MessageBox]','[CafeManualUpdateFixtureDialog]')
        $manualLines=@('@echo off','exit /b 64','# POWERSHELL_GUI',
            'Add-Type -AssemblyName System.Windows.Forms',
            'class CafeManualUpdateFixtureDialog { static [string] Show([object]$form,[string]$msg,[string]$title,[string]$buttons,[string]$icon,[string]$default) { if($title -cne "Update Managed Cafe" -or $default -cne "Button2"){throw "Wrong consent dialog."};return "Yes" } static [string] Show([string]$msg,[string]$title) {return "OK"} }',
            'function Get-Process { param($Name,$ErrorAction) if($Name -cne "cs2"){throw "Unexpected process lookup."} }',
            'function Write-Log {param($message)}',
            '$script:CafeLauncherTestMode=$false',
            '$script:FaceitDeviceSettings=@{Environment="InternetCafe"}',
            '$savedHome=$HOME',
            '$form=[pscustomobject]@{IsDisposed=$false;Closed=$false}',
            '$form|Add-Member ScriptMethod Close {$this.Closed=$true}',
            $callback,
            '$b=[Windows.Forms.Button]::new()',
            '$b.Add_SizeChanged({Request-CafeManagedUpdateNow $form})',
            '$b.Width=$b.Width+9',
            '$b.Dispose()',
            'if($HOME -cne $savedHome){throw "Automatic HOME changed."}',
            'if(-not $form.Closed){throw "Actual callback did not close after verified request."}')
        [IO.File]::WriteAllText($manualBat,($manualLines -join [Environment]::NewLine),$encoding)
        $manualRead=[IO.FileStream]::new($manualBat,'Open','Read','Read')
        try{
            $manualSlot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';AgentPath=$null;
                LauncherPath=$manualBat;LauncherSha256=(Get-FileHash -LiteralPath $manualBat -Algorithm SHA256).Hash.ToLowerInvariant();Handles=@($manualRead)}
            $calls=@{Count=0}
            Invoke-CoreManualRecheckLoop {
                param($manual)
                $calls.Count++
                if($calls.Count -eq 1){
                    if(-not (Invoke-CoreLauncherChild $manualSlot $window $manual) -or -not $manual.Requested){throw 'Verified Core child failed to request a fresh cycle.'}
                }elseif(-not $manual.Repeat){throw 'The next cycle did not recognize explicit manual check.'}
            } {$true}
            if($calls.Count -ne 2){throw 'Manual check did not run exactly one fresh cycle.'}
            $calls.Count=0
            Invoke-CoreManualRecheckLoop {param($manual) $calls.Count++;$manual.Requested=$true} {$false}
            if($calls.Count -ne 1){throw 'Manual check ignored a busy gate.'}
            $refused=@{Allowed=$false;Requested=$false}
            if((Invoke-CoreLauncherChild $manualSlot $window $refused) -or $refused.Requested){throw 'Disabled request advanced the Core cycle.'}
        }finally{$manualRead.Dispose()}
    } $base ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..')))
    'PASS: real isolated Windows PowerShell child runs only the held Core payload and respects the desktop lease.'
}finally{
    $own=Get-Item -LiteralPath $base
    if($own -and $own.Name -cmatch '\ACafeGitHubCoreInstallFixture-[a-f0-9]{32}\z' -and
       $own.Parent.FullName.TrimEnd('\') -ieq [IO.Path]::GetTempPath().TrimEnd('\') -and
       -not ($own.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $own.FullName -Recurse -Force
    }
}
