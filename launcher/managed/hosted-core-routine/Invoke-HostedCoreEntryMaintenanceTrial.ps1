#Requires -Version 5.1
# Reviewed hosted fixture helper only, not a standalone production entry.
function Invoke-HostedCoreEntryMaintenanceTrial {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$OldSetup,[Parameter(Mandatory)][hashtable]$NewSetup,
        [Parameter(Mandatory)][string]$TrustedMaintenanceModule,
        [Parameter(Mandatory)][string]$EnrollmentVersion,[Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$EnrollmentSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,[switch]$RetainVerifiedUpgrade)
    $ErrorActionPreference='Stop'
    if($RetainVerifiedUpgrade){
        if($EnrollmentVersion -cne '2026.12.24.6' -or $OldSetup.Version -cne '2026.12.24.6' -or $NewSetup.Version -cne '2026.12.24.8'){throw 'Wrong retained recovery fixture coordinates.'}
    }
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
