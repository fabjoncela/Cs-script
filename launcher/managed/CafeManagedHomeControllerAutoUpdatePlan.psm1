#Requires -Version 5.1
# Pure review-only planning gates; no I/O, process start, task or approval.
# The eventual private native adapter must create these inputs from held
# verified files, protected state and current Windows observations, never
# from dashboard data or script arguments.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
function Get-CafeControllerAutoEligibility($Snapshot){
    try{
        foreach($guard in @('OwnerAndPairVerified','StandingConsentVerified','RouteVerified','SingleInteractiveSession','AgentReady','JobIdle',
            'DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending')){
            if($Snapshot[$guard] -isnot [bool] -or -not $Snapshot[$guard]){return 'GuardNotVerified'}
        }
        if($Snapshot.Mode -cne 'HomePC' -or $Snapshot.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Snapshot.Pair -cnotmatch '\A[a-f0-9]{64}\z' -or $Snapshot.ControllerSha -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Snapshot.RouteDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $Snapshot.SelectionDigest -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Snapshot.SessionId -isnot [int] -or $Snapshot.SessionId -lt 1){return 'NotEligible'}
        return 'Eligible'
    }catch{return 'NotEligible'}
}
function New-CafeHomeControllerAutoPlan {
    param($Snapshot,$ControllerSelection,$Candidate,$Proof,[long]$NowTicks)
    try{
        if((Get-CafeControllerAutoEligibility $Snapshot) -cne 'Eligible'){return @{Status='NotEligible'}}
        # This must be a separately authenticated controller identity and
        # replay floor; the baseline enrolled/runtime-selected version is NOT
        # the controller's semantic version.
        if(-not $ControllerSelection -or ($ControllerSelection.Authenticated -isnot [bool] -or -not $ControllerSelection.Authenticated) -or $ControllerSelection.Schema -ne 1 -or
           $ControllerSelection.Pending -or $ControllerSelection.Owner -cne $Snapshot.Owner -or
           $ControllerSelection.Pair -cne $Snapshot.Pair -or $ControllerSelection.Digest -cne $Snapshot.ControllerSha -or
           $ControllerSelection.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $NowTicks -le 0){
            return @{Status='ControllerSelectionReceiptRequired'}
        }
        $active=& $script:Core {param($v) Get-CafeManagedVersion $v} $ControllerSelection.Version
        $high=& $script:Core {param($v) Get-CafeManagedVersion $v} $ControllerSelection.High
        if($active -gt $high){return @{Status='ControllerSelectionReceiptRequired'}}
        if($Candidate.Status -cne 'ControllerReleaseLocatedNotVerified' -or $Candidate.Family -cne 'HomeController' -or
           $Candidate.Tag -cne ('cafe-github-home-controller-v'+$Candidate.Version) -or
           $Candidate.BuildRef -cne ('refs/tags/cafe-github-home-v'+$Candidate.Version) -or
           $Candidate.SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){
            return @{Status='ControllerCandidateRejected'}
        }
        $next=& $script:Core {param($v) Get-CafeManagedVersion $v} $Candidate.Version
        if($next -le $high){return @{Status='ControllerAlreadyAttempted'}}
        $expected=@{'CafeManagedUpdateHost.exe'=8MB;'controller-proof.jsonl'=4MB;'CafeHomeControllerMaintenanceHelper.exe'=8MB;'controller-maintenance-helper-proof.jsonl'=4MB}
        if($Candidate.Assets.Count -ne $expected.Count -or @($Candidate.Assets.Keys|Where-Object {$_ -cnotin $expected.Keys}).Count){return @{Status='ControllerCandidateRejected'}}
        foreach($name in $expected.Keys){
            $asset=$Candidate.Assets[$name]
            if(-not $asset -or $asset.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or ($asset.Bytes -isnot [int] -and $asset.Bytes -isnot [long]) -or $asset.Bytes -lt 1 -or $asset.Bytes -gt $expected[$name]){return @{Status='ControllerCandidateRejected'}}
        }
        $image=$Candidate.Assets['CafeManagedUpdateHost.exe']
        if($Proof.Status -cne 'HomeControllerProofVerified' -or ($Proof.MaintenanceV2 -isnot [bool] -or -not $Proof.MaintenanceV2) -or
           $Proof.Auto49CapabilityVerified -isnot [bool] -or -not $Proof.Auto49CapabilityVerified -or
           $Proof.ControllerProofSha256 -cne $Candidate.Assets['controller-proof.jsonl'].Sha256 -or
           $Proof.HelperSha256 -cne $Candidate.Assets['CafeHomeControllerMaintenanceHelper.exe'].Sha256 -or
           $Proof.HelperProofSha256 -cne $Candidate.Assets['controller-maintenance-helper-proof.jsonl'].Sha256 -or
           $Proof.Version -cne $Candidate.Version -or $Proof.SourceSha -cne $Candidate.SourceSha -or
           $Proof.ControllerSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $Proof.ControllerSha256 -cne $image.Sha256 -or
           $Proof.ControllerSha256 -ceq $Snapshot.ControllerSha){return @{Status='ControllerProofRequired'}}
        # Plan only; the private future adapter must seal this once under
        # CurrentUser DPAPI, hold exact files and preserve old-image authority.
        [ordered]@{Status='LocalHandoffPlanOnly';Schema=1;Id=[guid]::NewGuid().ToString('N');Issued=$NowTicks;
            Owner=$Snapshot.Owner;Pair=$Snapshot.Pair;SessionId=$Snapshot.SessionId;CurrentSha=$Snapshot.ControllerSha;
            CurrentVersion=$ControllerSelection.Version;CurrentSource=$ControllerSelection.SourceSha;CurrentHigh=$ControllerSelection.High;
            Route=$Snapshot.RouteDigest;Selection=$Snapshot.SelectionDigest;
            CandidateVersion=$Candidate.Version;CandidateSource=$Candidate.SourceSha;CandidateSha=$Proof.ControllerSha256}
    }catch{return @{Status='ControllerPlanRejected'}}
}
function Test-CafeHomeControllerAutoHandoffPlan {
    param($Plan,$ParkedSnapshot,[long]$NowTicks)
    try{
        # This is only a second comparison, not release/activation authority.
        # The future native adapter must prove a protected unconsumed intent,
        # held verified candidate, original process exit and exact task identity.
        if($Plan.Status -cne 'LocalHandoffPlanOnly' -or $Plan.Schema -ne 1 -or
           $Plan.Id -cnotmatch '\A[a-f0-9]{32}\z' -or
           $Plan.Issued -gt $NowTicks -or $Plan.Issued -lt ($NowTicks-[TimeSpan]::FromMinutes(5).Ticks) -or
           $ParkedSnapshot.OriginalProcessExited -isnot [bool] -or -not $ParkedSnapshot.OriginalProcessExited -or
           $ParkedSnapshot.ExactTaskReady -isnot [bool] -or -not $ParkedSnapshot.ExactTaskReady){return $false}
        foreach($guard in @('OwnerAndPairVerified','StandingConsentVerified','RouteVerified','SingleInteractiveSession','JobIdle','DesktopIdle','CS2Idle',
            'NoRetirementOrOffPending','NoRecoveryPending','CandidateStillProofVerified','IntentUnconsumed',
            'ControllerSelectionStillAuthenticated')){
            if($ParkedSnapshot[$guard] -isnot [bool] -or -not $ParkedSnapshot[$guard]){return $false}
        }
        return ($ParkedSnapshot.Mode -ceq 'HomePC' -and $ParkedSnapshot.Owner -ceq $Plan.Owner -and
            $ParkedSnapshot.Pair -ceq $Plan.Pair -and $ParkedSnapshot.SessionId -eq $Plan.SessionId -and
            $ParkedSnapshot.ControllerSha -ceq $Plan.CurrentSha -and $ParkedSnapshot.ControllerVersion -ceq $Plan.CurrentVersion -and
            $ParkedSnapshot.ControllerSource -ceq $Plan.CurrentSource -and $ParkedSnapshot.ControllerHigh -ceq $Plan.CurrentHigh -and
            $ParkedSnapshot.RouteDigest -ceq $Plan.Route -and $ParkedSnapshot.SelectionDigest -ceq $Plan.Selection -and
            $ParkedSnapshot.CandidateVersion -ceq $Plan.CandidateVersion -and $ParkedSnapshot.CandidateSource -ceq $Plan.CandidateSource -and
            $ParkedSnapshot.CandidateSha -ceq $Plan.CandidateSha)
    }catch{return $false}
}
Export-ModuleMember -Function New-CafeHomeControllerAutoPlan,Test-CafeHomeControllerAutoHandoffPlan
