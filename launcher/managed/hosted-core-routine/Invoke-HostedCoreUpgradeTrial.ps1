
function Invoke-HostedCoreUpgradeTrial([string]$Scenario,[string]$BeforeVersion,[string]$BeforeSource,[string]$NextVersion,[string]$NextSource,
                                      [string]$RepoPath,[string]$TestInputs,[string]$Owner,[hashtable]$TrustInputs,
                                      [string]$PriorRollbackMode,[string]$PriorEntrySha256) {
    if($Scenario -cnotin @('Update','Rollback') -or $NextSource -cnotmatch '\A[a-f0-9]{40}\z'){
        throw 'Expected an approved hosted two-release trial.'
    }
    if([version]$NextVersion -le [version]$BeforeVersion){throw 'Expected higher independently verified Core version.'}
    $trustSetup=Join-Path $TestInputs 'next-setup'
    $nextRuntime=Join-Path $TestInputs 'next-runtime'
    $ta=$TrustInputs.Clone();$ta.Version=$nextVersion
    $nextProof=Invoke-CafeTrustedCoreSetupUpdate @ta -ArchivePath (Join-Path $trustSetup 'cafe-core-setup.zip') -ProofPath (Join-Path $trustSetup 'core-setup-proof.jsonl') -ApprovedSourceSha $NextSource
    if($nextProof.Status -cne 'CoreSetupProofVerifiedNotInstalled'){throw 'Next setup proof was not independently verified.'}
    Write-Host 'PHASE: genuine next Core release proof verified'
    $update=@{Family='Core';Version=$nextVersion;MinimumVersion=$BeforeVersion;SourceSha=$NextSource;ReleaseDirectory=$nextRuntime}
    foreach($key in $ta.Keys){if($key -cne 'Version'){$update[$key]=$ta[$key]}}
    $rt=Import-Module -Name (Join-Path $RepoPath 'launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking -PassThru
    $slot=& $rt {
        param($p)
        $approved=Open-CafeGitHubRuntimeInputs @p
        $destination=Get-CafePublishedRuntimeIntakeRoot 'Core'
        Write-CafeVerifiedRuntimeStage $destination $approved $p $true
    } $update
    if($slot.Status -cne 'ProofVerifiedSlotNotActivated' -or $slot.Version -cne $nextVersion -or
       $slot.SourceSha -cne $NextSource -or [IO.File]::Exists((Join-Path $slot.Directory 'HomeRemote.ps1'))){
        throw 'Staged next Core slot was not authenticated or included Home.'
    }
    $managed=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed'
    $entryPath=Join-Path $managed 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'
    $priorLease=$null
    try{
    if($PriorRollbackMode){
        if($Scenario -cne 'Rollback' -or $PriorRollbackMode -cnotin @('LegacyReopenV1','DispatchRetainV1') -or $PriorEntrySha256 -cnotmatch '\A[a-f0-9]{64}\z' -or ([IO.File]::GetAttributes($entryPath) -band [IO.FileAttributes]::ReparsePoint)){throw 'Wrong installed prior rollback identity.'}
        $priorLease=[IO.FileStream]::new($entryPath,'Open','Read','Read')
        if($priorLease.Length -lt 1 -or $priorLease.Length -gt 256KB -or (Get-FileHash -InputStream $priorLease -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PriorEntrySha256){throw 'Installed prior rollback member did not match supervisor verified setup.'}
    }
    $desk=Import-Module -Name $entryPath -DisableNameChecking -PassThru
    $ipath=Join-Path $managed 'github-core\trust'
    $approval=@{Family='Core';Version=$BeforeVersion;MinimumVersion='2026.12.19.14';ApprovedSourceSha=$BeforeSource;
        VerifierPath=(Join-Path $ipath 'gh.exe');TrustedRootPath=(Join-Path $ipath 'trusted-root.jsonl');
        IndependentVerifierSha256=$TrustInputs.IndependentVerifierSha256;IndependentRootSha256=$TrustInputs.IndependentRootSha256}
    $watcher=(Get-Item Function:\Start-HostedCoreWindowObserver).ScriptBlock
    $result=& $desk {
        param($store,$ownerSid,$p,$version,$source,$caseName,$observer,$expectedPriorMode)
        $state=New-CoreStateContext $store $p $ownerSid
        $initial=Read-CoreState $state
        # The retained entry owns rollback semantics. Newer immutable entries report
        # an actual parent dispatch witness; a dispatched child failure must not
        # auto-reopen a different window. Historical entries retain their old test.
        $dispatchAware=(Get-Command Invoke-CoreLauncherChild -CommandType Function).Parameters.ContainsKey('DispatchOutcome')
        if($expectedPriorMode -and (($expectedPriorMode -ceq 'DispatchRetainV1') -ne $dispatchAware)){throw 'Installed prior rollback capability differs from verified setup projection.'}
        if((($p.Version -ceq '2026.12.27.3' -and $p.ApprovedSourceSha -ceq '0b714a60df57955614bf17aba59e5b1bd0802832') -or ($p.Version -ceq '2026.12.28.2' -and $p.ApprovedSourceSha -ceq 'b32b7c1bc2d9e2c480c648de003afd355829b31d')) -and -not $dispatchAware){
            throw 'Exact prior did not expose its reviewed dispatch witness.'
        }
        $case=@{TrialCount=0;FailedLaunch=$false;FailedDispatch='Unknown'}
        $observed=[Collections.Generic.List[string]]::new()
        $controller=[IO.FileStream]::new((Join-Path $store 'github-core-desktop.lock'),'OpenOrCreate','ReadWrite','None')
        try{
            $answer=Invoke-CoreDesktopSelection $state $p {
                param($policy,$v,$s) Open-CoreDesktopSlot $policy $v $s
            } {
                param($policy,$high)
                if((Get-CoreVersion $version) -le (Get-CoreVersion $high)){return 'UpToDate'}
                # Substitute only delivery. Boot and updates reopen and verify the
                # actual official staged proof, then run the normal selection code.
                Open-CoreDesktopSlot $policy $version $source
            } {
                param($old,$new)
                $case.TrialCount++
                return $true # explicit Yes for this disposable fixture
            } {
                param($selected,[ref]$dispatch)
                if($caseName -ceq 'Rollback' -and $selected.Version -ceq $version){
                    # Induce a real failed CreateFile in the exact verified child
                    # without altering its binary, proofs, or the production locator.
                    $testLock=Join-Path $store 'hosted-failed-trial-window.lock'
                    $held=[IO.FileStream]::new($testLock,'OpenOrCreate','ReadWrite','None')
                    try{
                        if($dispatchAware){
                            if(-not $dispatch){throw 'The verified parent did not supply a dispatch witness.'}
                            if(Invoke-CoreLauncherChild $selected $testLock -DispatchOutcome $dispatch){throw 'Expected a real Windows window-lock failure.'}
                            $case.FailedDispatch=$dispatch.Value
                        }else{
                            if(Invoke-CoreLauncherChild $selected $testLock){throw 'Expected a real Windows window-lock failure.'}
                        }
                    }
                    finally{$held.Dispose()}
                    $case.FailedLaunch=$true
                    return $false
                }
                $watch=& $observer $selected.LauncherPath $ownerSid
                try{
                    if(-not (Invoke-CoreLauncherChild $selected (Join-Path $store 'github-core-live-window.lock')) -or
                       (Receive-Job -Job $watch -Wait) -cne 'ObservedVerifiedCafeWindow'){throw 'Verified desktop did not run and close.'}
                    $observed.Add($selected.Version)
                    return $true
                }finally{Remove-Job -Job $watch -Force}
            } {$true}
            $selected=Read-CoreState $state
            if($caseName -ceq 'Update'){
                if($answer -cne 'Updated' -or $selected.Active -cne $version -or $selected.Source -cne $source -or
                   $selected.Previous -cne $p.Version -or $selected.PreviousSource -cne $p.ApprovedSourceSha -or
                   $selected.High -cne $version -or ($observed -join ',') -cne $version -or $case.TrialCount -ne 1){
                    throw 'After Yes the newly verified UI/version was not committed.'
                }
                return 'PASS: genuine newer Core UI launched and confirmed with prior verified version retained.'
            }
            if($dispatchAware){
                if($answer -cne 'PreviousKeptNoReopen' -or $case.FailedDispatch -cne 'Dispatched' -or
                   -not $case.FailedLaunch -or $case.TrialCount -ne 1 -or $observed.Count -ne 0 -or
                   $selected.Active -cne $p.Version -or $selected.Source -cne $p.ApprovedSourceSha -or
                   $selected.Previous -cne $initial.Previous -or $selected.PreviousSource -cne $initial.PreviousSource -or
                   $selected.High -cne $version){throw 'Dispatched failed launch did not preserve the exact prior selection without automatic reopen.'}
                Write-Host 'PHASE: actual dispatched Core failure retained prior and did not reopen'
                # Deliberate distinct next invocation after the failed child has
                # exited and its lock has been released. End the first desktop
                # lease, then acquire a fresh one. Never retry the candidate.
                $controller.Dispose();$controller=$null
                $controller=[IO.FileStream]::new((Join-Path $store 'github-core-desktop.lock'),'OpenOrCreate','ReadWrite','None')
                $again=Invoke-CoreDesktopSelection $state $p {
                    param($policy,$v,$s) Open-CoreDesktopSlot $policy $v $s
                } {
                    param($policy,$high)
                    if($high -cne $version){throw 'Rollback lost its attempted floor.'}
                    return 'UpToDate'
                } {throw 'Failed version unexpectedly prompted again.'} {
                    param($selected)
                    if($selected.Version -cne $p.Version -or $selected.SourceSha -cne $p.ApprovedSourceSha){throw 'Distinct invocation did not select the exact prior.'}
                    $watch=& $observer $selected.LauncherPath $ownerSid
                    try{
                        if(-not (Invoke-CoreLauncherChild $selected (Join-Path $store 'github-core-live-window.lock')) -or
                           (Receive-Job -Job $watch -Wait) -cne 'ObservedVerifiedCafeWindow'){throw 'Distinct prior verified desktop did not run and close.'}
                        $observed.Add($selected.Version)
                        return $true
                    }finally{Remove-Job -Job $watch -Force}
                } {$true}
                $after=Read-CoreState $state
                if($again -cne 'Closed' -or ($observed -join ',') -cne $p.Version -or $case.TrialCount -ne 1 -or
                   $after.Active -cne $p.Version -or $after.Source -cne $p.ApprovedSourceSha -or $after.High -cne $version -or
                   $after.Previous -cne $initial.Previous -or $after.PreviousSource -cne $initial.PreviousSource){
                    throw 'Distinct prior invocation changed selection, floor, or retried the failed runtime.'
                }
                return 'PASS: dispatched failure retained prior without reopen, distinct invocation reopened exact verified prior without retry.'
            }
            if($answer -cne 'PreviousKept' -or -not $case.FailedLaunch -or $case.TrialCount -ne 1 -or
               $selected.Active -cne $p.Version -or $selected.Source -cne $p.ApprovedSourceSha -or $selected.High -cne $version -or
               ($observed -join ',') -cne $p.Version){throw 'Failed launch did not restore the real previous Cafe UI.'}
            $again=Invoke-CoreDesktopSelection $state $p {
                param($policy,$v,$s) Open-CoreDesktopSlot $policy $v $s
            } {
                param($policy,$high)
                if($high -cne $version){throw 'Rollback lost its attempted floor.'}
                return 'UpToDate'
            } {throw 'Failed version unexpectedly prompted again.'} {
                param($selected)
                return ($selected.Version -ceq $p.Version -and $selected.SourceSha -ceq $p.ApprovedSourceSha)
            } {$true}
            if($again -cne 'Closed'){throw 'Previous proof could not be reopened after failure.'}
            return 'PASS: genuine next Core failed its Windows launch and the prior verified UI reopened without retry.'
        }finally{if($controller){$controller.Dispose()}}
    } $managed $Owner $approval $nextVersion $NextSource $Scenario $watcher $PriorRollbackMode
    }finally{if($priorLease){$priorLease.Dispose()}}
    Write-Host $result
}
