#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$FirstSource,
      [Parameter(Mandatory)][ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$FirstVersion,
      [ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$NextVersion,
      [ValidateSet('Setup','Update','Rollback','EntryMaintenance','BackgroundDecline','BackgroundAccept','BackgroundRollback','BackgroundRecoveryRestore','StatusAcceptance','RepairHandoff')][string]$Scenario='Setup',[string]$NextSource,[switch]$Published,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$OldSetupSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$NewSetupSha256,
      [ValidatePattern('\A[a-f0-9]{40}\z')][string]$CompanionSource,[ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$CompanionVersion,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$CompanionSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$CompanionProofSha256,
      [ValidatePattern('\A[a-f0-9]{40}\z')][string]$RepairSource,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$RepairSha256,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$RepairProofSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$RestoreSha256,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$RestoreProofSha256,[switch]$IndependentStartupReview,[switch]$MatchedStartupReview,[switch]$DiagnosticStagesReview,[switch]$CombinedFunctionalReview,[switch]$Post370ComparisonReview,[switch]$SplashComparisonReview,[switch]$ManagedSplashComparisonReview,[switch]$Manual282Review,[switch]$Manual284Review,[switch]$Published291Review,[switch]$Entry273Review,[switch]$Repair273Review,
      [ValidateSet('LegacyReopenV1','DispatchRetainV1')][string]$PriorRollbackMode,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$PriorEntrySha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$background=$Scenario -cin @('BackgroundDecline','BackgroundAccept','BackgroundRollback','BackgroundRecoveryRestore')
function Start-HostedCoreWindowObserver([string]$ExpectedBat,[string]$OwnerSid,[string]$TimingStamp) {
    Start-Job -ScriptBlock {
        param($expected,$sid,$timing)
        # .5 had a genuine synchronous verified update offer before its launcher window.
        # The test intentionally retains .5. Only an exact known default-No dialog
        # belonging to the already verified disposable startup owner may be declined.
        $legacyOffer=$expected -match '\\cafe-core-runtime-2026\.12\.24\.5\\cafe\.bat\z'
        $observed=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        function Write-LegacyPhase([string]$name){
            if($legacyOffer -and $observed.Add($name)){Write-Host ('LEGACY-STARTUP: '+$name)}
        }
        if($legacyOffer){
            Write-LegacyPhase 'ObserverEntered'
            Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CafeRetainedFiveConsent {
    [DllImport("user32.dll",SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr h,uint m,IntPtr w,IntPtr l,uint flags,uint timeout,out UIntPtr result);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
}
"@
            Write-LegacyPhase 'UIAutomationLoaded'
        }
        $declinedLegacy=$false
        $clock=[Diagnostics.Stopwatch]::StartNew()
        while($clock.Elapsed.TotalSeconds -lt 95){
            $all=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)
            foreach($row in $all){
                if($row.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){continue}
                try{$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}catch{continue}
                if($body.Contains('Start-CafeGitHubCoreDesktop') -and
                   (Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -ceq $sid){
                    Write-LegacyPhase 'ExpectedStartupOwnerSeen'
                    if($legacyOffer -and -not $declinedLegacy){
                        $filter=[Windows.Automation.AndCondition]::new([Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$row.ProcessId),[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,'Verified Cafe Update'))
                        $offer=[Windows.Automation.AutomationElement]::RootElement.FindFirst([Windows.Automation.TreeScope]::Children,$filter)
                        if($offer -and -not $offer.Current.IsOffscreen){
                            Write-LegacyPhase 'KnownOfferWindowSeen'
                            $expectedTexts=@(foreach($v in @('2026.12.24.6','2026.12.24.8')){"Update managed Cafe from 2026.12.24.5 to $v and open it? Choose No to open the current copy."})
                            $items=@($offer.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition))
                            $textMatches=@($items|Where-Object {$_.Current.Name -cin $expectedTexts})
                            $no=@($items|Where-Object {$_.Current.Name -ceq 'No' -and $_.Current.AutomationId -ceq '7' -and $_.Current.IsEnabled -and -not $_.Current.IsOffscreen})
                            $yes=@($items|Where-Object {$_.Current.Name -ceq 'Yes' -and $_.Current.AutomationId -ceq '6' -and $_.Current.IsEnabled -and -not $_.Current.IsOffscreen})
                            $handle=[IntPtr]$offer.Current.NativeWindowHandle;$pidWitness=[uint32]0;$default=[UIntPtr]::Zero
                            $null=[CafeRetainedFiveConsent]::GetWindowThreadProcessId($handle,[ref]$pidWitness)
                            $sent=[CafeRetainedFiveConsent]::SendMessageTimeout($handle,0x400,[IntPtr]::Zero,[IntPtr]::Zero,2,1000,[ref]$default)
                            if($textMatches.Count -eq 1 -and $no.Count -eq 1 -and $yes.Count -eq 1){Write-LegacyPhase 'ExactOfferTextAndControlsSeen'}
                            if($pidWitness -eq $row.ProcessId -and $sent -ne [IntPtr]::Zero -and $default.ToUInt64() -eq 0x534B0007){Write-LegacyPhase 'OwnerAndDefaultNoConfirmed'}
                            if($textMatches.Count -eq 1 -and $no.Count -eq 1 -and $yes.Count -eq 1 -and $pidWitness -eq $row.ProcessId -and $sent -ne [IntPtr]::Zero -and $default.ToUInt64() -eq 0x534B0007){
                                $no[0].GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
                                $declinedLegacy=$true
                                Write-LegacyPhase 'ExactNoInvoked'
                                Write-Host 'PHASE: actual exact .5 legacy update offer declined'
                            }
                            continue
                        }
                    }
                    $startup=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                    if($startup -and $startup.MainWindowTitle -ceq 'Cafe' -and $startup.CloseMainWindow()){
                        return 'CoreBootstrapErrorWindow'
                    }
                }
                if(-not $body.Contains($expected) -or -not $body.Contains('$env:CAFE_MANAGED_LAUNCH=')){continue}
                if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $sid){continue}
                Write-LegacyPhase 'ExpectedRetainedPayloadSeen'
                $gui=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                if($gui -and $gui.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center' -and $gui.MainWindowHandle){
                    Write-LegacyPhase 'ActualMainWindowSeen'
                    $visibleTime=[Diagnostics.Stopwatch]::GetTimestamp()
                    if($gui.CloseMainWindow()){
                        if($timing){
                            $start=[long][IO.File]::ReadAllText($timing)
                            $milliseconds=[long](($visibleTime-$start)*1000/[Diagnostics.Stopwatch]::Frequency)
                            if($start -le 0 -or $milliseconds -lt 0 -or $milliseconds -gt 95000){throw 'Invalid bounded window timing'}
                            return [pscustomobject]@{Status='ObservedVerifiedCafeWindow';Milliseconds=$milliseconds}
                        }
                        return 'ObservedVerifiedCafeWindow'
                    }
                }
            }
            Start-Sleep -Milliseconds 200
        }
        Write-LegacyPhase 'ObserverDeadlineReached'
    } -ArgumentList $ExpectedBat,$OwnerSid,$TimingStamp
}
$phase='standard user identity'
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $p=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.User.Value -cne $ExpectedSid -or $p.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Expected non-admin interactive Windows identity.'
        }
    }finally{$p.Dispose();$id.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){
        if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){
            [Environment]::SetEnvironmentVariable($key,$null,'Process')
        }
    }
    if($SplashComparisonReview){$phase='standard user profile'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    if(-not $local -or -not $desktop -or $local -notmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z'){
        throw 'The standard user does not own a clean throwaway profile.'
    }
    if($Published291Review -and ($Manual282Review -or $Manual284Review -or $Entry273Review -or $Repair273Review -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or $SplashComparisonReview -or $ManagedSplashComparisonReview -or
       $Scenario -cnotin @('Update','Rollback') -or -not $Published -or
       $FirstVersion -cne '2026.12.28.4' -or $FirstSource -cne 'b06dada5f4ddfb99d2c0775122f2371801d10ba8' -or
       $NextVersion -cne '2026.12.29.1' -or $NextSource -cne '1e6552b007500252e623d8bafd2402e7745ea643' -or
       ($Scenario -ceq 'Rollback' -and (-not $PriorRollbackMode -or -not $PriorEntrySha256)))){
        throw 'Wrong exact published Core 29.1 standard-user acceptance inputs.'
    }
    if($CombinedFunctionalReview -and (-not $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $Scenario -cnotin @('Update','Rollback') -or -not $Published -or $FirstVersion -cne '2026.12.24.8' -or $FirstSource -cne '8a22583c9fc90ba2295300de1d1a23c18636175c' -or $NextVersion -cne '2026.12.25.3' -or $NextSource -cne 'e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea')){throw 'Wrong exact combined Core functional reviewer'}
    $lazyToolsReview=$FirstVersion -ceq '2026.12.26.3' -and $FirstSource -ceq '8c127422582ccfcbebfbd13122978ac5445adf22'
    $lazySettingsReview=$FirstVersion -ceq '2026.12.26.4' -and $FirstSource -ceq 'f5965f5388204b7ad6e7909cc6d5fa71f897e79b'
    if($Manual282Review -and ($SplashComparisonReview -or $Manual284Review -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
       $Scenario -cnotin @('Setup','Update','Rollback') -or
       ($Scenario -ceq 'Setup' -and ($Published -or $FirstVersion -cne '2026.12.28.2' -or $FirstSource -cne 'b32b7c1bc2d9e2c480c648de003afd355829b31d')) -or
       ($Scenario -cne 'Setup' -and (-not $Published -or $FirstVersion -cne '2026.12.27.3' -or $FirstSource -cne '0b714a60df57955614bf17aba59e5b1bd0802832' -or $NextVersion -cne '2026.12.28.2' -or $NextSource -cne 'b32b7c1bc2d9e2c480c648de003afd355829b31d')))){
        throw 'Wrong exact manual Core 28.2 review inputs.'
    }
    if($Manual284Review -and ($SplashComparisonReview -or $Manual282Review -or $Entry273Review -or $Repair273Review -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
       $Scenario -cnotin @('Setup','Update','Rollback') -or
       ($Scenario -ceq 'Setup' -and ($Published -or $FirstVersion -cne '2026.12.28.4' -or $FirstSource -cne 'b06dada5f4ddfb99d2c0775122f2371801d10ba8')) -or
       ($Scenario -cne 'Setup' -and (-not $Published -or $FirstVersion -cne '2026.12.28.2' -or $FirstSource -cne 'b32b7c1bc2d9e2c480c648de003afd355829b31d' -or $NextVersion -cne '2026.12.28.4' -or $NextSource -cne 'b06dada5f4ddfb99d2c0775122f2371801d10ba8')))){
        throw 'Wrong exact manual Core 28.4 review inputs.'
    }
    if(($lazyToolsReview -or ($lazySettingsReview -and -not $Manual282Review)) -and (-not $IndependentStartupReview -or -not $DiagnosticStagesReview -or -not $Post370ComparisonReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Scenario -cne 'Setup' -or $Published)){throw 'Wrong exact lazy tab comparison reviewer.'}
    # The trusted hosted supervisor already checked owner/attempt before
    # creating this fresh alternate-credential process. Windows deliberately
    # creates its own environment. Only exact role/source/mode and genuine
    # standard-user identity/profile/proof belong to this child.
    if($SplashComparisonReview){$phase='splash comparison role'}
    $splashCandidateSource='75374d24dc44967bd4273fb01dd5d3f04715636a' # Exact merged splash candidate source.
    $inlineSplashSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8' # Independently verified Core28.4 retained build.
    if($ManagedSplashComparisonReview -and (-not $SplashComparisonReview -or -not $Post370ComparisonReview -or -not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Manual282Review -or $Manual284Review -or $Entry273Review -or $Repair273Review -or
   $Scenario -cne 'Setup' -or
   -not (($Published -and $FirstVersion -ceq '2026.12.28.4' -and $FirstSource -ceq 'b06dada5f4ddfb99d2c0775122f2371801d10ba8') -or
         (-not $Published -and $FirstVersion -ceq '2026.12.29.1' -and $FirstSource -ceq '1e6552b007500252e623d8bafd2402e7745ea643')))){throw 'Wrong exact Core 29.1 managed splash comparison reviewer.'}
    if($SplashComparisonReview -and -not $ManagedSplashComparisonReview -and ($splashCandidateSource -cnotmatch '\A[a-f0-9]{40}\z' -or -not $Post370ComparisonReview -or -not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Manual282Review -or $Manual284Review -or $Entry273Review -or $Repair273Review -or
       $Scenario -cne 'Setup' -or
       -not (($Published -and $FirstVersion -ceq '2026.12.28.2' -and $FirstSource -ceq 'b32b7c1bc2d9e2c480c648de003afd355829b31d') -or
             (-not $Published -and $FirstVersion -ceq '2026.12.28.3' -and $FirstSource -ceq $splashCandidateSource) -or
             (-not $Published -and $FirstVersion -ceq '2026.12.28.4' -and $inlineSplashSource -cmatch '\A[a-f0-9]{40}\z' -and $FirstSource -ceq $inlineSplashSource)))){throw 'Wrong exact Core splash comparison reviewer.'}
    if($SplashComparisonReview){$phase='standard user profile'}
    if($Post370ComparisonReview -and -not $SplashComparisonReview -and (-not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Scenario -cne 'Setup' -or
       -not (($Published -and $FirstVersion -ceq '2026.12.25.3' -and $FirstSource -ceq 'e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea') -or
             (-not $Published -and (($FirstVersion -ceq '2026.12.26.1' -and $FirstSource -ceq '2a20e9f41fdb992a6cea383fd09bf736663f08a9') -or $lazyToolsReview -or $lazySettingsReview))))){throw 'Wrong exact Post370 comparison reviewer.'}
    $compileLayoutReview=$FirstVersion -ceq '2026.12.26.2' -and $FirstSource -ceq 'c097715a23a9bccab2628000fdd68d9982bd74cf'
    if($compileLayoutReview -and (-not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $Post370ComparisonReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Scenario -cne 'Setup' -or $Published)){throw 'Wrong exact compile/layout diagnostic Setup reviewer.'}
    if($DiagnosticStagesReview -and -not $Post370ComparisonReview -and -not $compileLayoutReview -and (-not $IndependentStartupReview -or $MatchedStartupReview -or $Scenario -cne 'Setup' -or $Published -or -not (($FirstVersion -ceq '2026.12.25.2' -and $FirstSource -ceq 'f895bb77a3779f3283b8db49dcd044bd4a76672d') -or ($FirstVersion -ceq '2026.12.25.3' -and $FirstSource -ceq 'e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea')))){throw 'Wrong exact diagnostic-stage Setup reviewer'}
    if($MatchedStartupReview -and (-not $IndependentStartupReview -or $Scenario -cne 'Update' -or -not $Published -or $FirstVersion -cne '2026.12.24.8' -or $FirstSource -cne '8a22583c9fc90ba2295300de1d1a23c18636175c' -or $NextVersion -cne '2026.12.25.1' -or $NextSource -cne '2073358624a6a95c0b1f8de0da93d0ad3519f7ec')){throw 'Wrong exact matched startup reviewer'}
    if($background -and (-not $Published -or $FirstVersion -cne '2026.12.24.6' -or $NextVersion -cne '2026.12.24.8' -or
       $NextSource -cnotmatch '\A[a-f0-9]{40}\z' -or $NextSource -ceq $FirstSource -or -not $OldSetupSha256 -or -not $NewSetupSha256)){
        throw 'Wrong background acceptance fixture versions or proof coordinates.'
    }
    if($Scenario -ceq 'StatusAcceptance' -and (-not $Published -or $FirstVersion -cne '2026.12.24.6' -or $FirstSource -cne 'd0f715540e22993ba20dcfc0cc760745d97ca7f1' -or
       -not $CompanionVersion -or [version]$CompanionVersion -le [version]'2026.12.24.18' -or -not $CompanionSource -or $CompanionSource -ceq $FirstSource -or -not $CompanionSha256 -or -not $CompanionProofSha256)){
        throw 'Wrong companion status fixture proof coordinates.'
    }
    if($Repair273Review -and (-not $Published -or $Scenario -cne 'RepairHandoff' -or $Entry273Review -or $Manual282Review -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
       $FirstVersion -cne '2026.12.26.10' -or $FirstSource -cne 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -or
       $RepairSource -cne 'a1c1e4e56539af55f92d3adf8cf2d95a1efbf3df' -or
       $RepairSha256 -cne 'db057c218276123f483594cdc5d33bab004ddbcad4977b30b6ff079e540432d8' -or $RepairProofSha256 -cne '4f141cf9f8ec3c5e7cde811e434628991844bed3ea54776cb23ef68ef29ca1fb' -or
       $RestoreSha256 -cne '5bf083e827d0aaae1fcb06d161c8b052b096219f1269ee82d69337b88be3a98d' -or $RestoreProofSha256 -cne '304bef92b0a3f6d2025c28f78c30ff4f8f5a872f517ac04dd3dd28f6f0fae6fa')){throw 'Wrong exact Core 27.3 repair handoff proof coordinates.'}
    if($Scenario -ceq 'RepairHandoff' -and -not $Repair273Review -and (-not $Published -or -not (($FirstVersion -ceq '2026.12.24.6' -and $FirstSource -ceq 'd0f715540e22993ba20dcfc0cc760745d97ca7f1') -or ($FirstVersion -ceq '2026.12.24.5' -and $FirstSource -ceq '9d8281df616ec13e469eecd5aeff0606e859205e')) -or -not $RepairSource -or -not $RepairSha256 -or -not $RepairProofSha256 -or -not $RestoreSha256 -or -not $RestoreProofSha256)){
        throw 'Wrong repair handoff fixture proof coordinates.'
    }
    if([bool]$PriorRollbackMode -ne [bool]$PriorEntrySha256 -or ($PriorRollbackMode -and (-not $Published -or $Scenario -cne 'Rollback' -or $Manual282Review -or $Manual284Review -or $SplashComparisonReview -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or $Entry273Review -or $Repair273Review))){throw 'Wrong proof-bound routine Rollback inputs.'}
    $env:LOCALAPPDATA=$local
    if(-not [IO.Directory]::Exists($desktop)){$null=[IO.Directory]::CreateDirectory($desktop)}
    $parent=Join-Path $local 'CafeLauncher'
    $managed=Join-Path $parent 'Managed'
    if([IO.Directory]::Exists($parent) -or [IO.File]::Exists((Join-Path $desktop 'Cafe.lnk'))){throw 'Nonempty disposable profile.'}
    Write-Host 'PHASE: fresh Windows standard user'
    $phase='independent setup and runtime proof'
    $trust=Join-Path $local 'CafeIndependentTestVerifier'
    $null=[IO.Directory]::CreateDirectory($trust)
    foreach($leaf in @('gh.exe','trusted-root.jsonl')){
        Copy-Item -LiteralPath (Join-Path (Join-Path $PSScriptRoot 'independent-trust') $leaf) -Destination $trust
    }
    $repo=Join-Path $PSScriptRoot 'trusted-checkout'
    Import-Module -Name (Join-Path $repo 'launcher\managed\CafeManagedGitHubCoreSetup.psm1') -DisableNameChecking
    $source=$FirstSource
    $version=$FirstVersion
    $setup=Join-Path $PSScriptRoot 'setup'
    $inputs=@{ArchivePath=(Join-Path $setup 'cafe-core-setup.zip');ProofPath=(Join-Path $setup 'core-setup-proof.jsonl');
        Version=$version;ApprovedSourceSha=$source;VerifierPath=(Join-Path $trust 'gh.exe');
        TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
        IndependentVerifierSha256='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';
        IndependentRootSha256='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'}
    $verified=Invoke-CafeTrustedCoreSetupUpdate @inputs
    if($verified.Status -cne 'CoreSetupProofVerifiedNotInstalled' -or $verified.SourceSha -cne $source){
        throw 'Genuine setup proof did not verify before attempt.'
    }
    Write-Host 'PHASE: genuine setup proof verified'
    $phase='decline made no changes'
    $runtime=Join-Path $PSScriptRoot 'runtime'
    $pilot=@{}
    if(-not $Published){$pilot.ApprovedUnpublishedPilot=$true}
    $decline=Invoke-CafeTrustedCoreSetupUpdate @inputs @pilot -Install -WhatIf -ReleaseDirectory $runtime -MinimumVersion '2026.12.19.14'
    if($decline -cne 'NotApproved' -or [IO.Directory]::Exists($parent)){throw 'A declined setup would have written profile state.'}
    # Explicit test approval is supplied by the reviewed hosted test caller only.
    # This never relaxes the genuine proof or non-admin runtime checks.
    $phase='real standard user install'
    $fresh=Invoke-CafeTrustedCoreSetupUpdate @inputs @pilot -Install -Confirm:$false -ReleaseDirectory $runtime -MinimumVersion '2026.12.19.14'
    if($fresh.Status -cne 'Installed' -or $fresh.Shortcut -cne 'Created' -or $fresh.Runtime -cne $version){
        throw 'Independently verified setup did not return a completed standard-user install.'
    }
    $link=Join-Path $desktop 'Cafe.lnk'
    $entry=Join-Path $managed 'entry\cafe.bat'
    $expectedBat=Join-Path $parent ('GitHubRuntimeIntake\Core\cafe-core-runtime-'+$version+'\cafe.bat')
    if(-not [IO.File]::Exists($expectedBat) -or -not [IO.File]::Exists($entry) -or [IO.Directory]::Exists((Join-Path $parent 'HomeRemote'))){
        throw 'Wrong Core route state or unexpected Home payload.'
    }
    $shell=New-Object -ComObject WScript.Shell
    $shortcut=$shell.CreateShortcut($link)
    try{if($shortcut.TargetPath -ine $entry -or $shortcut.Arguments){throw 'Shortcut points outside its managed Core entry.'}}
    finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut);[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    Write-Host 'PHASE: verified installer wrote actual Cafe shortcut'
    $phase='real Core desktop startup'
    if($SplashComparisonReview){
        # The first actual shortcut opening after verified install is sampled.
        # Do not launch a pre-measurement window that would warm this profile.
        if($link -match '[%!?^&"]'){throw 'Unsafe fixture shortcut path.'}
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1')
        Measure-HostedCoreMatchedWindow $link $expectedBat $ExpectedSid $version 1 -RequireStages -Post370Comparison -SplashComparison -ManagedSplashComparison:$ManagedSplashComparisonReview
    }else{
    $timingStamp=if($IndependentStartupReview){Join-Path $local ("CafeFirstWindow-"+[guid]::NewGuid().ToString("N")+".stamp")}else{$null}
    $watch=Start-HostedCoreWindowObserver $expectedBat $ExpectedSid $timingStamp
    $proc=$null
    try{
        if($link -match '[%!?^&"]'){throw 'Unsafe fixture shortcut path.'}
        $info=[Diagnostics.ProcessStartInfo]::new($link)
        $info.UseShellExecute=$true
        $info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
        $info.WorkingDirectory=[IO.Path]::GetDirectoryName($link)
        # Use the actual installed .lnk, not a private shortcut to the
        # controller. Windows must resolve the stored target as it normally does.
        if($timingStamp){[IO.File]::WriteAllText($timingStamp,[string][Diagnostics.Stopwatch]::GetTimestamp())}
        $proc=[Diagnostics.Process]::Start($info)
        if($proc -and -not $proc.WaitForExit(105000)){
            if($version -ceq '2026.12.24.5' -and $Scenario -ceq 'RepairHandoff'){
                # Do not print unknown job output or process commands. Only typed,
                # bounded milestones from the disposable observer are diagnostic.
                $allowed=@('ObserverEntered','UIAutomationLoaded','ExpectedStartupOwnerSeen','KnownOfferWindowSeen',
                    'ExactOfferTextAndControlsSeen','OwnerAndDefaultNoConfirmed','ExactNoInvoked',
                    'ExpectedRetainedPayloadSeen','ActualMainWindowSeen','ObserverDeadlineReached')
                foreach($entry in @($watch.ChildJobs[0].Information)){
                    $message=[string]$entry.MessageData.Message
                    if($message.StartsWith('LEGACY-STARTUP: ') -and $message.Substring(16) -cin $allowed){Write-Host ('PHASE: legacy startup '+$message.Substring(16))}
                }
                $state=[string]$watch.State
                if($state -cin @('Running','Completed','Failed','Stopped','Blocked','NotStarted','Disconnected','Suspended','Suspending','Stopping')){Write-Host ('PHASE: legacy startup ObserverState '+$state)}
                if(@($watch.ChildJobs[0].Error).Count -gt 0){Write-Host 'PHASE: legacy startup ObserverErrorPresent'}
            }
            throw 'Managed desktop did not finish.'
        }
        $observation=Receive-Job -Job $watch -Wait
        if($timingStamp -and $observation -and $observation.PSObject.Properties['Status'] -and $observation.Status -ceq 'ObservedVerifiedCafeWindow'){
            $ms=[long]$observation.Milliseconds
            if($ms -lt 0 -or $ms -gt 95000){throw 'Invalid observed first-window timing'}
            Write-Host ('PHASE: exact first visible window '+$version+' observed in '+$ms+' ms')
            $observation=$observation.Status
        }
        if($observation -ceq 'CoreBootstrapErrorWindow'){
            $phase='verified desktop bootstrap displayed its error'
            . (Join-Path $PSScriptRoot 'Get-HostedCoreBootstrapDiagnostic.ps1')
            Test-HostedCoreBootstrapFailure $managed $expectedBat $ExpectedSid $version $source $inputs
        }
        elseif(-not $observation){$phase='no managed UI was observed'}
        if(($proc -and $proc.ExitCode -ne 0) -or $observation -cne 'ObservedVerifiedCafeWindow'){
            throw 'Real verified Cafe window could not be confirmed.'
        }
    }finally{
        if($proc){if(-not $proc.HasExited){$proc.Kill()};$proc.Dispose()}
        Remove-Job -Job $watch -Force
        if($timingStamp -and [IO.File]::Exists($timingStamp)){[IO.File]::Delete($timingStamp)}
    }
    }
    if($Published){Write-Host 'PASS: public immutable Core release enrolled, Desktop shortcut created and verified Cafe window opened.'}
    else{Write-Host 'PASS: genuine Core setup, current-user Cafe shortcut and real managed Cafe window.'}
    if($DiagnosticStagesReview){
        $phase='exact diagnostic stage measurement'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1')
        foreach($i in $(if($SplashComparisonReview){2,3}else{1,2,3})){Measure-HostedCoreMatchedWindow $link $expectedBat $ExpectedSid $version $i -RequireStages -Post370Comparison:$Post370ComparisonReview -SplashComparison:$SplashComparisonReview -ManagedSplashComparison:$ManagedSplashComparisonReview -RequireCompileLayout:($compileLayoutReview -or $lazyToolsReview -or $lazySettingsReview)}
    }

    if($Scenario -ceq 'EntryMaintenance' -or $background){
        $phase='genuine stable Core entry upgrade and restore'
        if($Entry273Review -and ($Scenario -cne 'EntryMaintenance' -or -not $Published -or $version -cne '2026.12.26.10' -or $source -cne 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -or $NextVersion -cne '2026.12.27.3' -or $NextSource -cne '0b714a60df57955614bf17aba59e5b1bd0802832' -or $OldSetupSha256 -cne '2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05' -or $NewSetupSha256 -cne '2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154')){throw 'Wrong exact 27.3 hosted entry coordinates.'}
        if(-not $Published -or (-not $background -and -not $Entry273Review -and ($version -cne '2026.12.24.5' -or $NextVersion -cne '2026.12.24.6')) -or ($background -and ($version -cne '2026.12.24.6' -or $NextVersion -cne '2026.12.24.8'))){throw 'Wrong stable-entry acceptance versions.'}
        $old=$inputs.Clone();$old.IndependentArchiveSha256=$OldSetupSha256
        $next=$inputs.Clone();$next.Version=$NextVersion;$next.ApprovedSourceSha=$NextSource
        $next.ArchivePath=Join-Path $PSScriptRoot 'next-setup\cafe-core-setup.zip';$next.ProofPath=Join-Path $PSScriptRoot 'next-setup\core-setup-proof.jsonl'
        $next.IndependentArchiveSha256=$NewSetupSha256
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreEntryMaintenanceTrial.ps1')
        $maintenance=Join-Path $PSScriptRoot 'trusted-maintenance\launcher\managed\CafeManagedCoreEntryMaintenance.psm1'
        Invoke-HostedCoreEntryMaintenanceTrial -OldSetup $old -NewSetup $next -TrustedMaintenanceModule $maintenance -EnrollmentVersion $version -MinimumVersion '2026.12.19.14' -EnrollmentSourceSha $source -ExpectedSid $ExpectedSid -RetainVerifiedUpgrade:($background -and $Scenario -cne 'BackgroundRecoveryRestore') -Entry273Review:$Entry273Review
    }
    if($background -and $Scenario -cne 'BackgroundRecoveryRestore'){
        $phase='genuine visible background Core offer trial'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreBackgroundOfferTrial.ps1')
        $tp=@{VerifierPath=$inputs.VerifierPath;TrustedRootPath=$inputs.TrustedRootPath;
            IndependentVerifierSha256=$inputs.IndependentVerifierSha256;IndependentRootSha256=$inputs.IndependentRootSha256}
        Invoke-HostedCoreBackgroundOfferTrial $Scenario $version $source $NextVersion $NextSource $repo $PSScriptRoot $ExpectedSid $tp
    }elseif($Repair273Review){
        $phase='genuine attended Core 27.3 repair handoff trial'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreRepair273HandoffTrial.ps1')
        Invoke-HostedCoreRepair273HandoffTrial -ExpectedSid $ExpectedSid -FixtureRoot $PSScriptRoot
    }elseif($Scenario -ceq 'RepairHandoff'){
        $phase='genuine attended repair handoff trial'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreRepairHandoffTrial.ps1')
        Invoke-HostedCoreRepairHandoffTrial -OriginalSetup $FirstVersion -ExpectedSid $ExpectedSid -FixtureRoot $PSScriptRoot -ApprovedSource $RepairSource -RepairSha256 $RepairSha256 -RepairProofSha256 $RepairProofSha256 -RestoreSha256 $RestoreSha256 -RestoreProofSha256 $RestoreProofSha256
    }elseif($Scenario -ceq 'StatusAcceptance'){
        $phase='genuine companion status and retained proof trial'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreCompanionStatusTrial.ps1')
        Invoke-HostedCoreCompanionStatusTrial -ExpectedSid $ExpectedSid -FixtureRoot $PSScriptRoot -CompanionVersion $CompanionVersion -CompanionSource $CompanionSource -CompanionSha256 $CompanionSha256 -CompanionProofSha256 $CompanionProofSha256
    }elseif($Scenario -cin @('Update','Rollback')){
        $phase='genuine two-version Core trial'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreUpgradeTrial.ps1')
        $tp=@{VerifierPath=$inputs.VerifierPath;TrustedRootPath=$inputs.TrustedRootPath;
            IndependentVerifierSha256=$inputs.IndependentVerifierSha256;IndependentRootSha256=$inputs.IndependentRootSha256}
        if($MatchedStartupReview){
            . (Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1')
            foreach($i in 1,2,3){Measure-HostedCoreMatchedWindow $link $expectedBat $ExpectedSid $version $i}
        }
        Invoke-HostedCoreUpgradeTrial $Scenario $version $source $NextVersion $NextSource $repo $PSScriptRoot $ExpectedSid $tp -PriorRollbackMode $PriorRollbackMode -PriorEntrySha256 $PriorEntrySha256 -Published291Review:$Published291Review
        if($MatchedStartupReview){
            $nextBat=Join-Path $parent ('GitHubRuntimeIntake\Core\cafe-core-runtime-'+$NextVersion+'\cafe.bat')
            foreach($i in 1,2,3){Measure-HostedCoreMatchedWindow $link $nextBat $ExpectedSid $NextVersion $i}
            # Hold the exact retained candidate file read-only and exclusively. The actual
            # installed shortcut must refuse unavailable active proof and reopen independently
            # verified previous bytes; no runtime, proof or state is edited by the fixture.
            $candidateDigest=(Get-FileHash -Algorithm SHA256 -LiteralPath $nextBat).Hash
            $held=[IO.FileStream]::new($nextBat,'Open','Read','None')
            try{Measure-HostedCoreMatchedWindow $link $expectedBat $ExpectedSid $version 4}finally{$held.Dispose()}
            if((Get-FileHash -Algorithm SHA256 -LiteralPath $nextBat).Hash -cne $candidateDigest){throw 'Matched rollback modified candidate bytes'}
            $desk=Import-Module -Name (Join-Path $managed 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -DisableNameChecking -PassThru
            $ipath=Join-Path $managed 'github-core\trust'
            $policy=@{Family='Core';Version=$version;MinimumVersion='2026.12.19.14';ApprovedSourceSha=$source;VerifierPath=(Join-Path $ipath 'gh.exe');TrustedRootPath=(Join-Path $ipath 'trusted-root.jsonl');IndependentVerifierSha256=$tp.IndependentVerifierSha256;IndependentRootSha256=$tp.IndependentRootSha256}
            $state=& $desk {param($store,$policy,$owner) Read-CoreState (New-CoreStateContext $store $policy $owner)} $managed $policy $ExpectedSid
            if($state.Active -cne $version -or $state.Source -cne $source -or $state.High -cne $NextVersion -or $state.Previous){throw 'Matched rollback state did not retain prior exact source or attempted floor'}
            Write-Host 'PASS: exact matched verified active slot unavailable and retained baseline reopened without retry.'
        }
    }
}catch{
    Write-Host ('FAIL: '+$phase)
    exit 1
}
