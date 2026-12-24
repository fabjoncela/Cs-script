#Requires -Version 5.1
# Private fresh-check-in finalizer. Every file operation uses the already
# captured verified controller commands; no ambient script module state.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Complete-CafeControllerAutoConfirmedArchive($Context,[IO.FileStream]$Lock,$Review,[string]$Route,[string]$Controller,
    [scriptblock]$StillOwns,$Commands,[switch]$Restored){
    try{
        $root=$Context.Root
        if(-not $Lock.CanWrite -or $Lock.Name -ine (Join-Path $root 'github-home-handoff.lock')){return 'AutoConfirmationLockLost'}
        $claimPath=Join-Path $root 'github-home-controller-claim.v1'
        & $Commands.Assert $claimPath -MayBeMissing
        if(-not [IO.File]::Exists($claimPath)){return 'NoAutoClaim'}
        # Called only after the exact new controller accepted a fresh
        # no-job paired health poll, matching and archiving the review.
        $schema=[int]$Review.schema
        $count=if($schema -eq 2){4}elseif($schema -eq 3 -and $Commands.ContainsKey('V3') -and $Commands.V3){6}elseif($schema -eq 4 -and $Commands.ContainsKey('V4') -and $Commands.V4){8}else{0}
        if(-not (& $Commands.Gate $StillOwns) -or $count -eq 0 -or
           $Review.items.Count -ne $count -or $Review.route -cne $Route){return 'AutoConfirmationReviewMismatch'}
        $candidateSha=$Review.items[0].after
        if($Restored){
            if($Review.items[0].before -cne $Controller){return 'AutoConfirmationReviewMismatch'}
            $archive=Join-Path $root ('github-home-controller-restored-'+$candidateSha+'.v'+$schema)
        }else{
            if($candidateSha -cne $Controller){return 'AutoConfirmationReviewMismatch'}
            $archive=Join-Path $root ('github-home-controller-rebind-history-'+$Controller+'.v'+$schema)
        }
        & $Commands.Assert $archive
        $archived=& $Commands.ReadReview $Context $archive $Commands
        if($archived.id -cne $Review.id -or $archived.schema -ne $schema -or $archived.items.Count -ne $count -or
           $archived.route -cne $Route -or $archived.items[0].after -cne $candidateSha){return 'AutoConfirmationArchiveMismatch'}
        if($Restored){
            if($schema -eq 3 -and -not (& $Commands.V3RestoredMatch $Context $archived $Route $Controller)){return 'AutoConfirmationArchiveMismatch'}
            if($schema -eq 4 -and -not (& $Commands.V4RestoredMatch $Context $archived $Route $Controller)){return 'AutoConfirmationArchiveMismatch'}
            if($archived.items[0].before -cne $Controller -or (& $Commands.PairDigest $Context $Commands) -cne $archived.pair){return 'AutoConfirmationArchiveMismatch'}
            $targets=& $Commands.Targets $Context $schema
            for($i=0;$i -lt $targets.Count;$i++){
                $oldBytes=[Convert]::FromBase64String($archived.items[$i].old)
                if((& $Commands.Hash $oldBytes) -cne $archived.items[$i].before -or
                   (& $Commands.Hash (& $Commands.Read $targets[$i] 8MB)) -cne $archived.items[$i].before){return 'AutoConfirmationArchiveMismatch'}
            }
        }elseif(-not (& $Commands.MatchReview $Context $archived $Route $Controller $Commands)){
            return 'AutoConfirmationArchiveMismatch'
        }
        # These local nested functions are deliberately scope-independent.
        $encoding=[Text.UTF8Encoding]::new($false,$true)
        Add-Type -AssemblyName System.Security
        function ReadLocalAuto($path,$kind){
            $sealed=& $Commands.Read $path 16KB
            $entropy=$encoding.GetBytes('CafeHomeControllerAuto-'+$kind+'-v1|'+$root.ToUpperInvariant())
            $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            ConvertFrom-Json -InputObject ($encoding.GetString($clear))
        }
        $claim=ReadLocalAuto $claimPath 'Intent'
        if($schema -eq 4 -and ($archived.compatibility.nativeClaim -cne $claim.Id -or $Review.compatibility.nativeClaim -cne $claim.Id -or
           $archived.compatibility.controller.version -cne $claim.CandidateVersion -or $archived.compatibility.controller.source -cne $claim.CandidateSource -or
           $archived.compatibility.controller.sha256 -cne $claim.CandidateSha)){return 'AutoConfirmationClaimMismatch'}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $identity.User.Value -cne $claim.Owner){return 'AutoConfirmationClaimMismatch'}}
        finally{$identity.Dispose()}
        if($claim.Schema -ne 1 -or $claim.Status -cne 'LocalHandoffPlanOnly' -or
           $claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $claim.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $claim.Pair -cne $archived.pair -or $claim.CurrentSha -cne $archived.items[0].before -or
           $claim.CandidateSha -cne $candidateSha -or $claim.Selection -cne $archived.items[3].before -or
           $claim.Route -cne (& $Commands.Hash ($encoding.GetBytes($Route))) -or
           [version]$claim.CandidateVersion -le [version]$claim.CurrentHigh -or
           $claim.CandidateSource -cnotmatch '\A[a-f0-9]{40}\z'){return 'AutoConfirmationClaimMismatch'}
        # Require the consumed stage and distinct graceful worker ACK, never
        # ordinary Quit or a health statement from an unrelated controller.
        $stage=ReadLocalAuto (Join-Path $root ('github-home-controller-stage-used-'+$claim.Id+'.v1')) 'StageUsed'
        $ack=ReadLocalAuto (Join-Path $root ('github-home-controller-ack-'+$claim.Id+'.v1')) 'MaintenanceAck'
        if($stage.Schema -ne 1 -or $ack.Schema -ne 1 -or $stage.Id -cne $claim.Id -or $ack.Id -cne $claim.Id -or
           $stage.Owner -cne $claim.Owner -or $ack.Owner -cne $claim.Owner -or $stage.Pair -cne $claim.Pair -or $ack.Pair -cne $claim.Pair -or
           $stage.Previous -cne $claim.CurrentSha -or $ack.Controller -cne $claim.CurrentSha -or
           $stage.Candidate -cne $candidateSha -or $ack.Candidate -cne $candidateSha -or
           $ack.Reason -cne 'ControllerMaintenance' -or $ack.Accepted -lt $claim.Issued -or
           $stage.Started -lt $ack.Accepted -or $stage.Started -gt ($claim.Issued+[TimeSpan]::FromMinutes(5).Ticks)){return 'AutoConfirmationStageMismatch'}
        $statePath=Join-Path $root 'github-home-controller-selection.v1'
        $state=ReadLocalAuto $statePath 'Selection'
        if($state.Schema -ne 1 -or $state.Owner -cne $claim.Owner -or $state.Pair -cne $claim.Pair -or
           $state.High -cne $claim.CandidateVersion){return 'AutoConfirmationSelectionMismatch'}
        $pending=$state.Pending
        if($pending){
            if($state.Digest -cne $claim.CurrentSha -or $state.Version -cne $claim.CurrentVersion -or
               $state.SourceSha -cne $claim.CurrentSource -or $pending.Id -cne $claim.Id -or
               $pending.Version -cne $claim.CandidateVersion -or $pending.Source -cne $claim.CandidateSource -or
               $pending.Digest -cne $candidateSha){return 'AutoConfirmationSelectionMismatch'}
        }else{
            $finalVersion=if($Restored){$claim.CurrentVersion}else{$claim.CandidateVersion}
            $finalSource=if($Restored){$claim.CurrentSource}else{$claim.CandidateSource}
            if($state.Digest -cne $Controller -or $state.Version -cne $finalVersion -or $state.SourceSha -cne $finalSource){
                return 'AutoConfirmationSelectionMismatch'
            }
        }
        # A crash after successful archive and state replacement but before
        # moving the claim may only finish this exact same receipt. It cannot
        # advance the floor again or manufacture another health result.
        $attempt=Join-Path $root ('github-home-controller-attempt-'+$claim.Id+'.v1')
        & $Commands.Assert $attempt -MayBeMissing
        if([IO.File]::Exists($attempt) -or -not (& $Commands.Gate $StillOwns) -or
           (& $Commands.PairDigest $Context $Commands) -cne $claim.Pair){return 'AutoConfirmationFinalGateRejected'}
        if($pending){
            if(-not $Restored){$state.Digest=$Controller;$state.Version=$claim.CandidateVersion;$state.SourceSha=$claim.CandidateSource}
            $state.Pending=$null
            $entropy=$encoding.GetBytes('CafeHomeControllerAuto-Selection-v1|'+$root.ToUpperInvariant())
            $sealed=[Security.Cryptography.ProtectedData]::Protect($encoding.GetBytes((ConvertTo-Json $state -Depth 5 -Compress)),
                $entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            $temp=Join-Path $root ('.controller-auto-confirm-'+[guid]::NewGuid().ToString('N'))
            $owned=$false
            try{
                $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
                try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
                [IO.File]::Replace($temp,$statePath,[NullString]::Value);$owned=$false
            }finally{if($owned){[IO.File]::Delete($temp)}}
        }
        [IO.File]::Move($claimPath,$attempt)
        if($Restored){return 'AutoRestorationCommitted'}
        return 'AutoConfirmationCommitted'
    }catch{return 'AutoConfirmationRecoveryRequired'}
}
Export-ModuleMember -Function @()
