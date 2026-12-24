# Compile into the verified Control Center; never execute the stable BAT to inspect it.
function Read-CafeCenterCoreEntryPlan([IO.FileStream]$Entry){
    if(-not $Entry.CanRead -or $Entry.CanWrite -or $Entry.Length -lt 1 -or $Entry.Length -gt 16KB){throw 'Core entry not held.'}
    $Entry.Position=0;$bytes=[byte[]]::new([int]$Entry.Length)
    for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$Entry.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){throw 'Short entry.'}}
    $Entry.Position=0
    $text=[Text.Encoding]::ASCII.GetString($bytes)
    $match=[regex]::Match($text,'\A@echo off\r\n"%SystemRoot%\\System32\\WindowsPowerShell\\v1\.0\\powershell\.exe" -NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand ([A-Za-z0-9+/=]+)\r\n@exit /b %ERRORLEVEL%\r\n\z')
    if(-not $match.Success){throw 'Unsupported entry format.'}
    $source=[Text.UnicodeEncoding]::new($false,$false,$true).GetString([Convert]::FromBase64String($match.Groups[1].Value))
    $errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Invalid stable entry.'}
    $pins=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [Management.Automation.Language.VariableExpressionAst] -and $n.Left.VariablePath.UserPath -ceq 'pins'},$true))
    if($pins.Count -ne 1){throw 'Unknown stable closure.'}
    $tables=@($pins[0].Right.FindAll({param($n)$n -is [Management.Automation.Language.HashtableAst]},$true))
    if($tables.Count -ne 1){throw 'Unknown stable closure.'}
    $values=$tables[0].SafeGetValue()
    $expected=@('launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1','launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1','launcher\managed\CafeManagedGitHubReleaseLocator.psm1','launcher\managed\CafeManagedInstallerAttestation.psm1','home-remote\managed\CafeManagedCore.psm1')
    if($values.Count -ne $expected.Count){throw 'Unknown stable closure.'}
    foreach($name in $values.Keys){if($name -cnotin $expected -or $values[$name] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unknown stable closure.'}}
    $calls=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Start-CafeGitHubCoreDesktop'},$true))
    if($calls.Count -ne 1 -or $calls[0].Redirections.Count -or $calls[0].CommandElements.Count -ne 13){throw 'Unknown stable enrollment.'}
    $args=@{};$elements=$calls[0].CommandElements
    for($i=1;$i -lt $elements.Count;$i+=2){
        if($elements[$i] -isnot [Management.Automation.Language.CommandParameterAst] -or $elements[$i].Argument -or $elements[$i+1] -isnot [Management.Automation.Language.StringConstantExpressionAst]){throw 'Nonliteral enrollment.'}
        $key=$elements[$i].ParameterName
        if($key -cnotin @('Owner','Version','MinimumVersion','Source','GhPin','RootPin') -or $args.ContainsKey($key)){throw 'Unknown enrollment.'}
        $args[$key]=$elements[$i+1].Value
    }
    if($args.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $args.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $args.MinimumVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $args.Source -cnotmatch '\A[a-f0-9]{40}\z' -or $args.GhPin -cnotmatch '\A[a-f0-9]{64}\z' -or $args.RootPin -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid enrollment.'}
    return @{Pins=$values;Owner=$args.Owner;Version=$args.Version;Minimum=$args.MinimumVersion;Source=$args.Source;GhPin=$args.GhPin;RootPin=$args.RootPin}
}
function Get-CafeCenterStateFileDigest([string]$Path){
    if(-not(Test-CafeCenterFile $Path)){throw 'State unavailable.'}
    $stream=[IO.FileStream]::new($Path,'Open','Read',([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try{return Get-CafeCenterExactDigest $stream 16KB}finally{$stream.Dispose()}
}
function Get-CafeCenterVerifiedCoreRuntimeStatus([string]$Root){
    # Separate background proof check, not the fast observation pass. This can
    # run the existing offline retained-attestation verifier, never the BAT,
    # runtime payload or update locator. No desktop lock/state write.
    $route=$null;$leases=[Collections.Generic.List[IO.FileStream]]::new();$module=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $Root -ine (Join-Path $local 'CafeLauncher')){return 'CoreStatusUnavailable'}
        $route=Get-CafeCenterCoreEntryTrust $Root
        if(-not $route){return 'CoreStatusUnavailable'}
        $plan=Read-CafeCenterCoreEntryPlan $route.EntryLease
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{if($plan.Owner -cne $identity.User.Value){return 'CoreStatusUnavailable'}}finally{$identity.Dispose()}
        $managed=Join-Path $Root 'Managed';$base=Join-Path $managed 'github-core';$state=Join-Path $managed 'github-core-state.v1';$journal=Join-Path $managed 'github-core-entry-maintenance.v1'
        if(Test-CafeCenterLocalPathPresent $journal){return 'CoreRecoveryRequired'}
        foreach($name in $plan.Pins.Keys){
            $path=Join-Path $base $name
            if(-not(Test-CafeCenterFile $path)){return 'CoreClosureUnverified'}
            $held=[IO.FileStream]::new($path,'Open','Read','Read');$leases.Add($held)
            if((Get-CafeCenterExactDigest $held 256KB) -cne $plan.Pins[$name]){return 'CoreClosureUnverified'}
        }
        $previous=Get-CafeCenterStateFileDigest $state
        # Verified fixed closure only; called inside a fresh isolated runspace.
        $module=Import-Module (Join-Path $base 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking
        $proof=& $module {
            param($Root,$Managed,$Base,$Plan)
            Assert-CoreMode $Root
            $policy=@{Family='Core';Version=$Plan.Version;MinimumVersion=$Plan.Minimum;ApprovedSourceSha=$Plan.Source;
                VerifierPath=(Join-Path $Base 'trust\gh.exe');TrustedRootPath=(Join-Path $Base 'trust\trusted-root.jsonl');IndependentVerifierSha256=$Plan.GhPin;IndependentRootSha256=$Plan.RootPin}
            $selected=Read-CoreState (New-CoreStateContext $Managed $policy $Plan.Owner)
            $slot=Open-CoreDesktopSlot $policy $selected.Active $selected.Source
            try{
                if($slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Family -cne 'Core' -or $slot.Version -cne $selected.Active -or $slot.SourceSha -cne $selected.Source){return 'CoreRuntimeUnverified'}
                Assert-CoreMode $Root
                return [pscustomobject]@{Status='CoreRuntimeVerified';Version=$slot.Version;Digest=$slot.LauncherSha256}
            }finally{if($slot){$slot.Dispose()}}
        } $Root $managed $base $plan
        if((Get-CafeCenterStateFileDigest $state) -cne $previous -or (Test-CafeCenterLocalPathPresent $journal)){return 'CoreStateChanged'}
        return $proof
    }catch{return 'CoreStatusUnavailable'}
    finally{if($module){Remove-Module $module -Force -ErrorAction SilentlyContinue};foreach($h in $leases){$h.Dispose()};if($route){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}}
}
