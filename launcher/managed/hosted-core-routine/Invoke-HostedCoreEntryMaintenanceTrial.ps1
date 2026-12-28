#Requires -Version 5.1
# Reviewed hosted fixture helper only, not a standalone production entry.
function Invoke-HostedCoreEntryMaintenanceTrial {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$OldSetup,[Parameter(Mandatory)][hashtable]$NewSetup,
        [Parameter(Mandatory)][string]$TrustedMaintenanceModule,
        [Parameter(Mandatory)][string]$EnrollmentVersion,[Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$EnrollmentSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,[switch]$RetainVerifiedUpgrade,[switch]$Entry273Review)
    $ErrorActionPreference='Stop'
    if($RetainVerifiedUpgrade){
        if($EnrollmentVersion -cne '2026.12.24.6' -or $OldSetup.Version -cne '2026.12.24.6' -or $NewSetup.Version -cne '2026.12.24.8'){throw 'Wrong retained recovery fixture coordinates.'}
    }
    if($Entry273Review -and ($RetainVerifiedUpgrade -or $EnrollmentVersion -cne '2026.12.26.10' -or $EnrollmentSourceSha -cne 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -or
       $OldSetup.Version -cne '2026.12.26.10' -or $OldSetup.ApprovedSourceSha -cne 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -or $OldSetup.IndependentArchiveSha256 -cne '2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05' -or
       $NewSetup.Version -cne '2026.12.27.3' -or $NewSetup.ApprovedSourceSha -cne '0b714a60df57955614bf17aba59e5b1bd0802832' -or $NewSetup.IndependentArchiveSha256 -cne '2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154')){throw 'Wrong exact native 27.3 entry coordinates.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    $common=[Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    $who=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        if($who.User.Value -cne $ExpectedSid -or $who.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($who)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
           -not [Environment]::UserInteractive -or $local -notmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z' -or
           -not $TrustedMaintenanceModule.StartsWith($common.TrimEnd('\')+'\CafeCoreHostedPilot-',[StringComparison]::OrdinalIgnoreCase)){
            throw 'Hosted disposable fixture authority required.'
        }
    }finally{$who.Dispose()}
    $parent=Join-Path $local 'CafeLauncher';$root=Join-Path $parent 'Managed'
    $entry=Join-Path $root 'entry\cafe.bat';$selection=Join-Path $root 'github-core-state.v1'
    $link=Join-Path $desktop 'Cafe.lnk'
    $expectedBat=Join-Path $parent ('GitHubRuntimeIntake\Core\cafe-core-runtime-'+$EnrollmentVersion+'\cafe.bat')
    $oldHash=(Get-FileHash -LiteralPath $entry).Hash
    $selectionHash=(Get-FileHash -LiteralPath $selection).Hash
    $linkHash=(Get-FileHash -LiteralPath $link).Hash
    if([IO.Directory]::Exists((Join-Path $parent 'HomeRemote'))){throw 'Unexpected Home fixture state.'}
    if($OldSetup.VerifierPath -cne $NewSetup.VerifierPath -or $OldSetup.TrustedRootPath -cne $NewSetup.TrustedRootPath -or
       $OldSetup.IndependentVerifierSha256 -cne $NewSetup.IndependentVerifierSha256 -or $OldSetup.IndependentRootSha256 -cne $NewSetup.IndependentRootSha256){
        throw 'Fixture attempted trust changes.'
    }
    $module=Import-Module -Name $TrustedMaintenanceModule -PassThru -DisableNameChecking
    $args=@{Operation='Upgrade';OldSetupArchivePath=$OldSetup.ArchivePath;OldSetupProofPath=$OldSetup.ProofPath;OldSetupVersion=$OldSetup.Version;
        OldSetupSourceSha=$OldSetup.ApprovedSourceSha;IndependentOldSetupSha256=$OldSetup.IndependentArchiveSha256;
        NewSetupArchivePath=$NewSetup.ArchivePath;NewSetupProofPath=$NewSetup.ProofPath;NewSetupVersion=$NewSetup.Version;
        NewSetupSourceSha=$NewSetup.ApprovedSourceSha;IndependentNewSetupSha256=$NewSetup.IndependentArchiveSha256;
        EnrollmentVersion=$EnrollmentVersion;MinimumVersion=$MinimumVersion;EnrollmentSourceSha=$EnrollmentSourceSha;
        VerifierPath=$OldSetup.VerifierPath;TrustedRootPath=$OldSetup.TrustedRootPath;IndependentVerifierSha256=$OldSetup.IndependentVerifierSha256;
        IndependentRootSha256=$OldSetup.IndependentRootSha256;ExplicitConsent=$true;Confirm=$false}
    $check={
        if((Get-FileHash -LiteralPath $selection).Hash -cne $selectionHash -or (Get-FileHash -LiteralPath $link).Hash -cne $linkHash -or
           [IO.Directory]::Exists((Join-Path $parent 'HomeRemote'))){throw 'Stable-entry trial altered protected runtime or shortcut.'}
    }
    # Existing independently approved hosted child owns the native window
    # observer; do not replace it with a fabricated exit code or health flag.
    $open={
        $observer=Start-HostedCoreWindowObserver $expectedBat $ExpectedSid
        $proc=$null
        try{
            $info=[Diagnostics.ProcessStartInfo]::new($link);$info.UseShellExecute=$true
            $info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden;$info.WorkingDirectory=$desktop
            $proc=[Diagnostics.Process]::Start($info)
            if($proc -and -not $proc.WaitForExit(105000)){throw 'Hosted Core window did not finish.'}
            $observation=Receive-Job -Job $observer -Wait
            if($observation -cne 'ObservedVerifiedCafeWindow' -or ($proc -and $proc.ExitCode -ne 0)){throw 'Actual verified Core window not observed.'}
        }finally{
            if($proc){if(-not $proc.HasExited){$proc.Kill()};$proc.Dispose()}
            Remove-Job -Job $observer -Force
        }
    }
    $result=& $module {param($a) Invoke-CafeVerifiedCoreEntryMaintenance @a} $args
    if($result -cne 'CoreEntryUpgraded' -or (Get-FileHash -LiteralPath $entry).Hash -ceq $oldHash){throw 'Stable entry did not upgrade.'}
    & $check
    & $open
    & $check
    if($Entry273Review){
        # The independently verified installed new entry's private native witness,
        # exercised only with a held exact old runtime in this disposable account.
        # A deliberately invalid internal Manual shape fails preparation before
        # Process.Start. A separate locked-window case really dispatches and
        # fails. Neither is a production injection or permission to reopen.
        $desk=Import-Module -Name (Join-Path $root 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking -Force
        $trust=Join-Path $root 'github-core\trust'
        $policy=@{Family='Core';Version=$EnrollmentVersion;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$EnrollmentSourceSha;
            VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
            IndependentVerifierSha256=$OldSetup.IndependentVerifierSha256;IndependentRootSha256=$OldSetup.IndependentRootSha256}
        & $desk {
            param($p,$version,$source,$lock)
            $slot=Open-CoreDesktopSlot $p $version $source
            try{
                $dispatch='Unknown';$failed=$false
                try{[void](Invoke-CoreLauncherChild $slot $lock ([pscustomobject]@{InvalidPreparationShape=$true}) $null ([ref]$dispatch))}
                catch{$failed=$true}
                if(-not $failed -or $dispatch -cne 'KnownPreDispatchFailure'){throw 'Held verified payload did not report known pre-dispatch preparation failure.'}
                $hold=[IO.FileStream]::new($lock,'OpenOrCreate','ReadWrite','None')
                try{
                    $dispatch='Unknown'
                    if((Invoke-CoreLauncherChild $slot $lock $null $null ([ref]$dispatch)) -or $dispatch -cne 'Dispatched'){
                        throw 'Actually dispatched locked child was not classified as dispatched.'
                    }
                }finally{$hold.Dispose()}
            }finally{$slot.Dispose()}
        } $policy $EnrollmentVersion $EnrollmentSourceSha (Join-Path $root 'github-core-live-window.lock')
        & $check
        Write-Host 'PASS: exact installed Core 27.3 pre-Start witness and dispatched negative classification; selection unchanged.'
    }
    if($RetainVerifiedUpgrade){
        Write-Host 'PASS: exact corrected Core stable entry upgraded while retaining its verified runtime and shortcut.'
        return
    }
    $args.Operation='Restore'
    $result=& $module {param($a) Invoke-CafeVerifiedCoreEntryMaintenance @a} $args
    if($result -cne 'PreviousEntryRestored' -or (Get-FileHash -LiteralPath $entry).Hash -cne $oldHash){throw 'Exact prior stable entry not restored.'}
    & $check
    & $open
    & $check
    Write-Host 'PASS: exact attended Core stable entry upgrade and restore opened the existing verified runtime through its real shortcut.'
}
