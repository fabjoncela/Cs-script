#Requires -Version 5.1
# Private exact fixed helper-to-existing-maintenance adapter. Only the
# independently verified native helper resource bundle may supply inputs.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Invoke-CafeEmbeddedControllerMaintenanceStageAndCheck([string]$Root,[IO.FileStream]$Handoff,$Record,$Claim,$Review,$PairWitness){
    try{
        # Review-only proofs cannot execute, even if their candidate or
        # metadata is otherwise exact. The future native entry must independently
        # verify operational helper capability and all exact held subjects.
        if($Review.Status -cne 'ControllerMaintenanceInputsVerifiedHeld' -or
           $Claim.Status -cne 'LocalHandoffPlanOnly' -or $Claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or
           $Claim.Owner -cne $Record.owner -or $Claim.CurrentSha -cne $Record.controller -or
           $Review.CurrentSha -cne $Claim.CurrentSha -or $Review.ControllerSha -cne $Claim.CandidateSha -or
           $Review.Version -cne $Claim.CandidateVersion -or $Review.SourceSha -cne $Claim.CandidateSource -or
           $Claim.Native.HelperSha -cne $Review.CurrentHelperSha -or
           $PairWitness.Owner -cne $Claim.Owner -or $PairWitness.Session -ne $Claim.SessionId -or
           $PairWitness.Original.Id -ne $Claim.Native.OriginalId -or $PairWitness.Original.Started -ne $Claim.Native.OriginalStarted -or
           $PairWitness.Worker.Id -ne $Claim.Native.WorkerId -or $PairWitness.Worker.Started -ne $Claim.Native.WorkerStarted -or
           -not $PairWitness.Original.Process.HasExited -or -not $PairWitness.Worker.Process.HasExited){return 'AutomaticMaintenanceNotAuthorized'}
        if(-not $Handoff.CanWrite -or $Handoff.Name -ine (Join-Path $Root 'github-home-handoff.lock')){return 'AutomaticMaintenanceNotAuthorized'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if($Root -ine (Join-Path $local 'CafeLauncher\Managed')){return 'AutomaticMaintenanceNotAuthorized'}
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{
            $current=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop
            $parent=Get-Process -Id ([int]$current.ParentProcessId) -ErrorAction Stop
            try{
                $expected=Join-Path $Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
                if($parent.Path -ine $expected -or $parent.SessionId -ne $Claim.SessionId -or
                   $self.SessionId -ne $Claim.SessionId -or
                   (Invoke-CimMethod -InputObject $current -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $Claim.Owner -or
                   (Get-FileHash -LiteralPath $expected).Hash.ToLowerInvariant() -cne $Review.CurrentHelperSha){
                    return 'AutomaticMaintenanceNotAuthorized'
                }
            }finally{$parent.Dispose()}
        }finally{$self.Dispose()}
        $task=Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\' -ErrorAction Stop
        $entry=Join-Path $Root 'entry\CafeManagedUpdateHost.exe'
        if($task.State -ne 'Ready' -or @($task.Actions).Count -ne 1 -or $task.Actions.Execute -ine $entry -or
           $task.Actions.Arguments -cne '--home-sign-in' -or (Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue)){
            return 'ControllerMaintenanceNotIdle'
        }
        # The fixed installer is an independently attested embedded resource,
        # not a path supplied by a release, the claim or the dashboard.
        $installer=Join-Path $PSScriptRoot 'Install-CafeGitHubHomeControllerUpgrade.ps1'
        if(-not [IO.File]::Exists($installer)){return 'AutomaticMaintenanceInstallerUnavailable'}
        $candidateDir=Join-Path $Root ('controller-maintenance-review\'+$Claim.CandidateVersion)
        if($Review.Directory -ine $candidateDir){return 'AutomaticMaintenanceNotAuthorized'}
        $argsForMaintenance=@{Operation='StageAndCheck';PairedUserSid=$Claim.Owner;BaselineVersion=$Record.version;
            BaselineSource=$Record.source;PreviousControllerSha256=$Claim.CurrentSha;ApprovedLegacyArgumentsSha256=$Record.legacy;
            ControllerPath=(Join-Path $candidateDir 'CafeManagedUpdateHost.exe');ControllerProofPath=(Join-Path $candidateDir 'controller-proof.jsonl');
            Version=$Claim.CandidateVersion;ApprovedSourceSha=$Claim.CandidateSource;
            IndependentVerifierSha256=$Record.verifier;IndependentRootSha256=$Record.root;
            AutomaticMaintenanceClaimId=$Claim.Id;UseLocalMaintenanceConsent=$true;ExplicitConsent=$true;Confirm=$false}
        # Release only the exact old installed-image leases and handoff lock
        # after successful parked checks. Candidate/proof and helper remain
        # held. Existing maintenance reacquires its real locks and authenticates
        # exact claim/selected state/route/pair, proof and standing consent.
        foreach($h in $Review.Handles){if($h.Name -ieq $entry){$h.Dispose()}}
        $PairWitness.ControllerImage.Dispose()
        $Handoff.Dispose()
        return (& $installer @argsForMaintenance)
    }catch{return 'AutomaticMaintenanceUnconfirmed'}
}
# Read-only ready handshake while the original controller still owns
# handoff lock. A readiness file never authorizes a Stage or ordinary Quit.
function Publish-CafeControllerHelperReady([string]$Root,$Claim,$PairWitness,[Diagnostics.Process]$HelperProcess,
    [string]$HelperSha,$Commands){
    try{
        if($Claim.Status -cne 'LocalHandoffPlanOnly' -or $Claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or
           $Claim.Native.HelperSha -cne $HelperSha -or $Claim.Owner -cne $PairWitness.Owner -or
           $Claim.Native.OriginalId -ne $PairWitness.Original.Id -or $Claim.Native.OriginalStarted -ne $PairWitness.Original.Started -or
           $Claim.Native.WorkerId -ne $PairWitness.Worker.Id -or $Claim.Native.WorkerStarted -ne $PairWitness.Worker.Started -or
           $PairWitness.Original.Process.HasExited -or $PairWitness.Worker.Process.HasExited -or
           $HelperProcess.HasExited -or $HelperProcess.SessionId -ne $Claim.SessionId){return $false}
        $path=Join-Path $Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
        if($HelperProcess.Path -ine $path){return $false}
        $null=$HelperProcess.Handle
        & $Commands.Assert $path
        if((& $Commands.Hash (& $Commands.Read $path 8MB)) -cne $HelperSha){return $false}
        $now=[DateTime]::UtcNow.Ticks
        if($Claim.Issued -gt $now -or $Claim.Issued -lt ($now-[TimeSpan]::FromMinutes(5).Ticks)){return $false}
        $record=[ordered]@{Schema=1;Id=$Claim.Id;Owner=$Claim.Owner;Pair=$Claim.Pair;Controller=$Claim.CurrentSha;
            Candidate=$Claim.CandidateSha;Session=$Claim.SessionId;OriginalId=$Claim.Native.OriginalId;OriginalStarted=$Claim.Native.OriginalStarted;
            WorkerId=$Claim.Native.WorkerId;WorkerStarted=$Claim.Native.WorkerStarted;HelperId=$HelperProcess.Id;
            HelperStarted=$HelperProcess.StartTime.ToUniversalTime().Ticks;HelperSha=$HelperSha;Issued=$now}
        Add-Type -AssemblyName System.Security
        $encoding=[Text.UTF8Encoding]::new($false,$true)
        $entropy=$encoding.GetBytes('CafeHomeControllerAuto-HelperReady-v1|'+$Root.ToUpperInvariant())
        $sealed=[Security.Cryptography.ProtectedData]::Protect($encoding.GetBytes((ConvertTo-Json $record -Compress)),
            $entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $ready=Join-Path $Root ('github-home-controller-helper-ready-'+$Claim.Id+'.v1')
        & $Commands.Assert $ready -MayBeMissing
        $temp=Join-Path $Root ('.helper-ready-'+[guid]::NewGuid().ToString('N'))
        $owned=$false
        try{
            $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
            try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
            [IO.File]::Move($temp,$ready);$owned=$false
        }finally{if($owned){[IO.File]::Delete($temp)}}
        return $true
    }catch{return $false}
}
function Test-CafeControllerHelperReady([string]$Root,$Claim,$Launch,[long]$NowTicks,$Commands){
    try{
        if($Claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $Launch.Status -cne 'HelperLaunchRequestedNotAcknowledged' -or
           $Launch.Id -cne $Claim.Id -or $Launch.HelperSha -cne $Claim.Native.HelperSha -or
           $Launch.Process -isnot [Diagnostics.Process] -or $Launch.Process.HasExited){return $false}
        $path=Join-Path $Root ('github-home-controller-helper-ready-'+$Claim.Id+'.v1')
        & $Commands.Assert $path -MayBeMissing
        if(-not [IO.File]::Exists($path)){return $false}
        Add-Type -AssemblyName System.Security
        $encoding=[Text.UTF8Encoding]::new($false,$true)
        $entropy=$encoding.GetBytes('CafeHomeControllerAuto-HelperReady-v1|'+$Root.ToUpperInvariant())
        $plain=[Security.Cryptography.ProtectedData]::Unprotect((& $Commands.Read $path 8KB),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $ready=ConvertFrom-Json -InputObject ($encoding.GetString($plain))
        if($ready.Schema -ne 1 -or $ready.Id -cne $Claim.Id -or $ready.Owner -cne $Claim.Owner -or $ready.Pair -cne $Claim.Pair -or
           $ready.Controller -cne $Claim.CurrentSha -or $ready.Candidate -cne $Claim.CandidateSha -or $ready.Session -ne $Claim.SessionId -or
           $ready.OriginalId -ne $Claim.Native.OriginalId -or $ready.OriginalStarted -ne $Claim.Native.OriginalStarted -or
           $ready.WorkerId -ne $Claim.Native.WorkerId -or $ready.WorkerStarted -ne $Claim.Native.WorkerStarted -or
           $ready.HelperId -ne $Launch.Process.Id -or $ready.HelperStarted -ne $Launch.Process.StartTime.ToUniversalTime().Ticks -or
           $ready.HelperSha -cne $Launch.HelperSha -or $ready.Issued -lt $Claim.Issued -or
           $ready.Issued -gt $NowTicks -or $NowTicks -gt ($Claim.Issued+[TimeSpan]::FromMinutes(5).Ticks)){return $false}
        $helperPath=Join-Path $Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
        & $Commands.Assert $helperPath
        return ($Launch.Process.Path -ieq $helperPath -and -not $Launch.Process.HasExited -and
            (& $Commands.Hash (& $Commands.Read $helperPath 8MB)) -ceq $Launch.HelperSha)
    }catch{return $false}
}
function Invoke-CafeNativeControllerMaintenanceHelperFromIntent {
    $helper=$null;$pairWitness=$null;$review=$null;$handoff=$null;$helperLease=$null
    try{
        # Fixed resource bundle and fixed path. No arguments, arbitrary
        # operation, alternate trust root, or external script input.
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local -or -not [Environment]::UserInteractive){return 'NativeHelperNotAuthorized'}
        $root=Join-Path $local 'CafeLauncher\Managed'
        $path=Join-Path $root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{
            $session=$self.SessionId
            if($session -le 0){return 'NativeHelperNotAuthorized'}
            $row=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop
            $helper=Get-Process -Id ([int]$row.ParentProcessId) -ErrorAction Stop
            if($helper.Path -ine $path -or $helper.SessionId -ne $session){return 'NativeHelperNotAuthorized'}
            $null=$helper.Handle
        }finally{$self.Dispose()}
        $core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
        $commands=& $core {@{Read=(Get-Command Read-CafeManagedBytes -CommandType Function);Hash=(Get-Command Get-CafeManagedSHA -CommandType Function);Assert=(Get-Command Assert-CafeManagedPath -CommandType Function)}}
        & $commands.Assert $path
        $helperLease=[IO.FileStream]::new($path,'Open','Read','Read')
        if($helperLease.Length -lt 64 -or $helperLease.Length -gt 8MB){return 'NativeHelperNotAuthorized'}
        $helperBytes=& $core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $helperLease
        $helperLease.Position=0
        $provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHelperProvision.psm1') -PassThru -DisableNameChecking
        # Review-only helper has no activation capability and returns here
        # before reading intent or modifying any installed state.
        if(-not (& $provision {param($b) Test-CafeControllerMaintenanceHelperActivationCapability $b} $helperBytes)){return 'HelperActivationCapabilityMissing'}
        $helperSha=& $commands.Hash $helperBytes
        $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
        $claim=& $stateModule {param($r) Read-CafeControllerAutoRecord $r (Get-CafeControllerIntentPath $r) 'Intent'} $root
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{if(-not $owner.IsAuthenticated -or $owner.IsSystem -or $owner.User.Value -cne $claim.Owner -or
            ([Security.Principal.WindowsPrincipal]::new($owner)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NativeHelperNotAuthorized'}}finally{$owner.Dispose()}
        if($claim.Schema -ne 1 -or $claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $claim.SessionId -ne $session -or
           $claim.Native.Schema -ne 1 -or $claim.Native.HelperSha -cne $helperSha -or
           $claim.Issued -gt [DateTime]::UtcNow.Ticks -or $claim.Issued -lt ([DateTime]::UtcNow.Ticks-[TimeSpan]::FromMinutes(5).Ticks)){return 'NativeHelperNotAuthorized'}
        $witness=Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceWitness.psm1') -PassThru -DisableNameChecking
        $pairWitness=& $witness {param($r,$c) Open-CafeControllerMaintenanceProcessPair $r $c.Owner $c.SessionId $c.Native.OriginalId $c.Native.OriginalStarted $c.Native.WorkerId $c.Native.WorkerStarted $c.CurrentSha} $root $claim
        if(-not $pairWitness){return 'NativeOriginalProcessNotVerified'}
        $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
        $snapshot=& $signIn {
            param($c)
            $context=Get-CafeHomeSignInJournalContext
            $r=Read-CafeGitHubHomeBootReceipt $context $c.Owner $c.CurrentSha
            $policy=@{Owner=$c.Owner;Version=$r.version;Controller=$c.CurrentSha;Legacy=$r.legacy}
            $journal=Read-CafeHomeSignInJournal $context $policy
            $route=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $c.Owner -ApprovedLegacyArgumentsSha256 $r.legacy -AuthenticatedControllerSha256 $c.CurrentSha -ExplicitConsent
            $pairBinding=Get-CafeGitHubHomeDesktopPair $context
            if((Get-CafeHomeSignInPosition $route $journal) -cne 'Managed' -or $pairBinding.PairTag -cne $c.Pair -or
               (Get-CafeControllerPairDigest $context) -cne $c.Pair -or
               -not (Test-CafeLocalControllerConsentReceipt $context $c.Owner $c.Pair) -or -not(Test-CafeControllerAutoPreservesControlCenter $context.Root)){return}
            @{Record=$r;ObservedRoute=$journal.after}
        } $claim
        if(-not $snapshot){return 'NativeHelperRouteNotVerified'}
        $current=& $stateModule {param($r) Read-CafeControllerAutoRecord $r (Get-CafeControllerStatePath $r) 'Selection'} $root
        $binding=& $stateModule {param($r) Read-CafeControllerAutoRecord $r (Join-Path $r 'github-home-controller-helper-binding.v1') 'HelperBinding'} $root
        if($current.Pending -or $current.Owner -cne $claim.Owner -or $current.Pair -cne $claim.Pair -or $current.Digest -cne $claim.CurrentSha -or
           $current.Version -cne $claim.CurrentVersion -or $current.SourceSha -cne $claim.CurrentSource -or $current.High -cne $claim.CurrentHigh -or
           $binding.Owner -cne $current.Owner -or $binding.Pair -cne $current.Pair -or $binding.ControllerSha -cne $current.Digest -or
           $binding.Version -cne $current.Version -or $binding.SourceSha -cne $current.SourceSha -or $binding.HelperSha -cne $helperSha -or
           $binding.HelperProofSha -cne $claim.Native.HelperProofSha){return 'NativeHelperBindingChanged'}
        $current|Add-Member NoteProperty HelperDigest $binding.HelperSha
        $current|Add-Member NoteProperty HelperProofDigest $binding.HelperProofSha
        $assets=@{};foreach($prop in $claim.Native.CandidateAssets.PSObject.Properties){$assets[$prop.Name]=$prop.Value}
        $candidate=@{Status='ControllerReleaseLocatedNotVerified';Family='HomeController';Version=$claim.CandidateVersion;SourceSha=$claim.CandidateSource;
            Tag=('cafe-github-home-controller-v'+$claim.CandidateVersion);BuildRef=('refs/tags/cafe-github-home-v'+$claim.CandidateVersion);Assets=$assets}
        $heldModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHeldReview.psm1') -PassThru -DisableNameChecking
        $review=& $heldModule {param($r,$record,$current,$c,$d) Open-CafeControllerMaintenanceHeldReview $r $record $current $c $d} $root $snapshot.Record $current $candidate (Join-Path $root ('controller-maintenance-review\'+$claim.CandidateVersion))
        if(-not $review -or $review.Status -cne 'ControllerMaintenanceInputsVerifiedHeldNotActivated' -or $review.CurrentHelperSha -cne $helperSha){return 'NativeHelperProofRejected'}
        # The actual operational helper was independently hash/proof verified
        # above, and candidate helper must also be an operational native image.
        $candidateHelper=@($review.Handles|Where-Object {$_.Name -ieq (Join-Path $review.Directory 'CafeHomeControllerMaintenanceHelper.exe')})
        if($candidateHelper.Count -ne 1){return 'NativeHelperProofRejected'}
        $candidateHelper[0].Position=0
        $nextBytes=& $core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $candidateHelper[0]
        $candidateHelper[0].Position=0
        if(-not (& $provision {param($b) Test-CafeControllerMaintenanceHelperActivationCapability $b} $nextBytes)){return 'CandidateHelperCapabilityMissing'}
        $candidateController=@($review.Handles|Where-Object {$_.Name -ieq (Join-Path $review.Directory 'CafeManagedUpdateHost.exe')})
        if($candidateController.Count -ne 1){return 'NativeHelperProofRejected'}
        $candidateController[0].Position=0
        $candidateBytes=& $core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $candidateController[0]
        $candidateController[0].Position=0
        if(-not (& $provision {param($b) Test-CafeControllerCandidateAuto49Capability $b} $candidateBytes)){return 'CandidateControllerCapabilityMissing'}
        $review.Status='ControllerMaintenanceInputsVerifiedHeld'
        if(-not (Publish-CafeControllerHelperReady $root $claim $pairWitness $helper $helperSha $commands)){return 'NativeHelperReadyRejected'}
        # Wait only for exact observed original processes; no force stop and
        # no action if ordinary Quit/Off produced no protected ACK.
        $limit=[DateTime]::new(($claim.Issued+[TimeSpan]::FromMinutes(5).Ticks),[DateTimeKind]::Utc)
        while([DateTime]::UtcNow -lt $limit -and (-not $pairWitness.Worker.Process.HasExited -or -not $pairWitness.Original.Process.HasExited)){
            Start-Sleep -Milliseconds 250
        }
        if(-not $pairWitness.Worker.Process.HasExited -or -not $pairWitness.Original.Process.HasExited){return 'NativeOriginalExitUnconfirmed'}
        $entry=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
        $readyUntil=[DateTime]::UtcNow.AddSeconds(10)
        do{
            $task=Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\' -ErrorAction Stop
            if(@($task.Actions).Count -ne 1 -or $task.Actions.Execute -ine $entry -or $task.Actions.Arguments -cne '--home-sign-in'){
                return 'NativeOriginalTaskNotReady'
            }
            if($task.State -eq 'Ready'){break}
            if($task.State -ne 'Running'){return 'NativeOriginalTaskNotReady'}
            Start-Sleep -Milliseconds 200
        }while([DateTime]::UtcNow -lt $readyUntil -and [DateTime]::UtcNow -lt $limit)
        if($task.State -ne 'Ready'){return 'NativeOriginalTaskNotReady'}
        $lockPath=Join-Path $root 'github-home-handoff.lock'
        & $commands.Assert $lockPath
        $handoff=[IO.FileStream]::new($lockPath,'Open','ReadWrite','None')
        # Re-observe exact installed state under lock, not the prior snapshot.
        $park=& $signIn {
            param($c)
            $context=Get-CafeHomeSignInJournalContext
            $r=Read-CafeGitHubHomeBootReceipt $context $c.Owner $c.CurrentSha
            $policy=@{Owner=$c.Owner;Version=$r.version;Controller=$c.CurrentSha;Legacy=$r.legacy}
            $journal=Read-CafeHomeSignInJournal $context $policy
            $route=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $c.Owner -ApprovedLegacyArgumentsSha256 $r.legacy -AuthenticatedControllerSha256 $c.CurrentSha -ExplicitConsent
            $pair=Get-CafeControllerPairDigest $context
            $pairBinding=Get-CafeGitHubHomeDesktopPair $context
            if($pairBinding.PairTag -cne $pair){return}
            $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
            $life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
            if((Get-CafeHomeSignInPosition $route $journal) -cne 'Managed' -or $pair -cne $c.Pair -or
               -not(Test-CafeLocalControllerConsentReceipt $context $c.Owner $pair) -or -not(Test-CafeManagedCS2Idle) -or
               -not(Test-CafeGitHubHomeDesktopFree $context.Root) -or -not(Test-CafeControllerReplacementPreservesStarter $context.Root $c.Owner) -or
               -not(Test-CafeControllerAutoPreservesControlCenter $context.Root) -or
               (& $sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession' -or
               -not (& $life {param($sid) Test-CafeInitialOwnerAgentGates $sid} $c.Owner)){return}
            foreach($barrier in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4')){
                if(Test-Path -LiteralPath (Join-Path $context.Root $barrier)){return}
            }
            @{Record=$r;ObservedRoute=$journal.after;Pair=$pair}
        } $claim
        if(-not $park){return 'NativeHelperParkedStateRejected'}
        $selection=& $stateModule {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $handoff
        $routeDigest=& $commands.Hash ([Text.Encoding]::UTF8.GetBytes($park.ObservedRoute))
        $selectionDigest=& $commands.Hash (& $commands.Read (Join-Path $root 'github-home-update-state.v1') 64KB)
        $parked=@{Mode='HomePC';Owner=$claim.Owner;Pair=$park.Pair;SessionId=$session;ControllerSha=$park.Record.controller;
            ControllerVersion=$selection.Version;ControllerSource=$selection.SourceSha;ControllerHigh=$selection.High;RouteDigest=$routeDigest;SelectionDigest=$selectionDigest;
            CandidateVersion=$candidate.Version;CandidateSource=$candidate.SourceSha;CandidateSha=$review.ControllerSha;
            OriginalProcessExited=$true;ExactTaskReady=$true;OwnerAndPairVerified=$true;StandingConsentVerified=$true;RouteVerified=$true;
            SingleInteractiveSession=$true;JobIdle=$true;DesktopIdle=$true;CS2Idle=$true;NoRetirementOrOffPending=$true;NoRecoveryPending=$true;
            CandidateStillProofVerified=$true;IntentUnconsumed=$true;ControllerSelectionStillAuthenticated=$true}
        # Protected claim requires the exact maintenance ACK and original
        # OS witnesses. Without ACK (ordinary Quit/Off) no Stage can start.
        $claimed=& $stateModule {param($r,$l,$p,$w) Claim-CafeControllerAutoIntentAfterExit $r $l $p $w.Original $w.Worker ([DateTime]::UtcNow.Ticks)} $root $handoff $parked $pairWitness
        return (Invoke-CafeEmbeddedControllerMaintenanceStageAndCheck $root $handoff $park.Record $claimed $review $pairWitness)
    }catch{return 'NativeHelperMaintenanceUnconfirmed'}
    finally{
        if($handoff){$handoff.Dispose()};if($review){$review.Dispose()};if($pairWitness){$pairWitness.Dispose()}
        if($helperLease){$helperLease.Dispose()};if($helper){$helper.Dispose()}
    }
}
Export-ModuleMember -Function @()
