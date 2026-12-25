#Requires -Version 5.1
# Run only from the independently authenticated installer checkout.
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][ValidateSet('Stage','Restore','StageAndCheck')][string]$Operation,
    [Parameter(Mandatory)][string]$PairedUserSid,
    [Parameter(Mandatory)][string]$BaselineVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$BaselineSource,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PreviousControllerSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
    [string]$ControllerPath,
    [string]$ControllerProofPath,
    [string]$Version,
    [string]$ApprovedSourceSha,
    [string]$IndependentVerifierSha256,
    [string]$IndependentRootSha256,
    [switch]$UseLocalMaintenanceConsent,
    [ValidatePattern('\A[a-f0-9]{32}\z')][string]$AutomaticMaintenanceClaimId,
    [Parameter(Mandatory)][switch]$ExplicitConsent
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($AutomaticMaintenanceClaimId -and ($Operation -cne 'StageAndCheck' -or -not $UseLocalMaintenanceConsent)){return 'NotAuthorized'}
if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
if($Operation -ceq 'StageAndCheck' -and -not $UseLocalMaintenanceConsent -and [Console]::IsInputRedirected){return 'NotAuthorized'}
$approval=if($Operation -ceq 'StageAndCheck'){'Stage verified controller, test startup, and restore previous if trial exits unconfirmed'}else{$Operation}
if($UseLocalMaintenanceConsent){
    # Only the combined exact verified transaction can use standing local
    # consent. Never authorize arbitrary Stage/Restore or a WhatIf invocation.
    if($Operation -cne 'StageAndCheck' -or $WhatIfPreference){return 'NotAuthorized'}
    Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking
    if(-not (Test-CafeLocalControllerMaintenanceConsent -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $PreviousControllerSha256)){
        return 'LocalMaintenanceConsentRequired'
    }
    if($PSBoundParameters.ContainsKey('Confirm') -and $PSBoundParameters['Confirm'] -and
       -not $PSCmdlet.ShouldProcess('Paired Home controller',$approval)){return 'NotAuthorized'}
}elseif(-not $PSCmdlet.ShouldProcess('Paired Home controller',$approval)){return 'NotAuthorized'}
$proof=$null
if($Operation -cin @('Stage','StageAndCheck')){
    Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking
    if((Get-CafeCommittedGitHubHomeStartupPreference -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $PreviousControllerSha256) -cne 'Enabled'){return 'EnableHomeStartupFirst'}

    try{
        $core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
        $new=& $core {param($v) Get-CafeManagedVersion $v} $Version
        $old=& $core {param($v) Get-CafeManagedVersion $v} $BaselineVersion
        if($new -le $old){return 'ControllerVersionNotNewer'}
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeControllerInstall.psm1') -DisableNameChecking
        $verify=@{ControllerPath=$ControllerPath;ProofPath=$ControllerProofPath;Version=$Version;ApprovedSourceSha=$ApprovedSourceSha
            IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        $proof=Install-CafeGitHubHomeController @verify -VerifyOnly -ExplicitConsent -Confirm:$false
        if($proof -is [string] -or $proof.Status -cne 'HomeControllerProofVerified'){return 'ControllerNotVerified'}
    }catch{return 'ControllerNotVerified'}
}
$signInModule=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking -PassThru
$argsForRebind=@{Operation=$Operation;PairedUserSid=$PairedUserSid;BaselineVersion=$BaselineVersion;BaselineSource=$BaselineSource
    PreviousControllerSha256=$PreviousControllerSha256;ApprovedLegacyArgumentsSha256=$ApprovedLegacyArgumentsSha256}
if($proof){
    $argsForRebind.VerifiedController=@{Status=$proof.Status;ControllerSha256=$proof.ControllerSha256;ImageBytes=[byte[]]$proof.ImageBytes;MaintenanceV2=$proof.MaintenanceV2;Version=$proof.Version;SourceSha=$proof.SourceSha}
}
if($AutomaticMaintenanceClaimId){$argsForRebind.AutomaticMaintenanceClaimId=$AutomaticMaintenanceClaimId}
if($Operation -cne 'StageAndCheck'){
    return Invoke-CafePublishedHomeControllerRebind @argsForRebind -ExplicitConsent -Confirm:$false
}
# One exact, locally approved maintenance transaction; not an unattended
# installer for arbitrary controller bytes. Reuse the existing checks for
# both stage and restore. The task is never altered, stopped or recreated.
if(-not $proof.MaintenanceV2){return 'ControllerMaintenanceCapabilityMissing'}
Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceTransaction.psm1') -DisableNameChecking
# Explicit -Confirm lowers the inherited ConfirmPreference. Importing the
# Windows read-only process-query module otherwise prompts once per alias.
# Scope the normal preference to this standard module import, not maintenance.
$priorConfirmPreference=$ConfirmPreference
try {
    $ConfirmPreference='High'
    Import-Module CimCmdlets -ErrorAction Stop
} finally { $ConfirmPreference=$priorConfirmPreference }
$root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed'
$claimPath=Join-Path $root 'github-home-controller-claim.v1'
# Manual maintenance must not race an already protected automatic claim.
# Never silently restart an agent that was parked by a different operation.
if((Test-Path -LiteralPath $claimPath) -and -not $AutomaticMaintenanceClaimId){return 'AutomaticMaintenancePending'}
$entry=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
$review=Join-Path $root 'github-home-controller-rebind.v2'
$reviewV3=Join-Path $root 'github-home-controller-rebind.v3'
$reviewV4=Join-Path $root 'github-home-controller-rebind.v4'
$archive=Join-Path $root ('github-home-controller-rebind-history-'+$proof.ControllerSha256+'.v2')
$archiveV3=Join-Path $root ('github-home-controller-rebind-history-'+$proof.ControllerSha256+'.v3')
$agentStatus=Join-Path (Split-Path $root) 'HomeRemote\AgentStatus.json'
$taskName='CafeLauncherHomeRemote'
$taskPath='\'
$checkTask={
    $t=Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop
    if(@($t.Actions).Count -ne 1 -or $t.Actions.Execute -ine $entry -or $t.Actions.Arguments -cne '--home-sign-in'){throw 'Controller route changed.'}
    $t
}.GetNewClosure()
$before=& $checkTask
if($before.State -ne 'Ready' -or (Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue) -or
   (Test-Path -LiteralPath $review) -or (Test-Path -LiteralPath $reviewV3) -or (Test-Path -LiteralPath $reviewV4) -or (Test-Path -LiteralPath $archive) -or (Test-Path -LiteralPath $archiveV3)){return 'ControllerMaintenanceNotIdle'}
# Snapshot only fixed protected file hashes after the exact task is parked.
# A failed stage can restart the previous task only if every snapshot and
# both transaction barriers still prove the installed binding untouched.
$protectedPaths=@($entry,(Join-Path $root 'github-home-active.v1'),(Join-Path $root 'github-home-signin-recovery.v1'),
    (Join-Path $root 'github-home-update-state.v1'),(Join-Path (Split-Path $root) 'HomeRemote\Device.json'))
$beforeHashes=@{}
try{
    foreach($p in $protectedPaths){
        if($p -ieq (Join-Path $root 'github-home-update-state.v1') -and -not(Test-Path -LiteralPath $p)){$beforeHashes[$p]='Absent';continue}
        $item=Get-Item -LiteralPath $p -ErrorAction Stop
        if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe maintenance snapshot.'}
        $beforeHashes[$p]=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
    }
}catch{return 'ControllerMaintenanceSnapshotUnavailable'}
$pendingBarrier=Join-Path $root 'github-home-handoff.pending'
$tracking=@{StartedAt=[long]0;PriorRun=$null;RunningSeen=$false;StartError=$false;Deferred=$false}
$canRestartUnchanged={
    # Until the native automatic adapter can re-authenticate unchanged
    # claim/route/pair after a deferral, fail closed rather than restart an
    # owner-stopped agent. Exact successful Stage and normal Restore still
    # use the existing verified transaction.
    if($AutomaticMaintenanceClaimId){return $false}
    try{
        if((Test-Path -LiteralPath $review) -or (Test-Path -LiteralPath $reviewV3) -or (Test-Path -LiteralPath $reviewV4) -or (Test-Path -LiteralPath $pendingBarrier) -or
           (Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue)){return $false}
        $t=& $checkTask
        if($t.State -ne 'Ready'){return $false}
        foreach($p in $protectedPaths){
            if($beforeHashes[$p] -ceq 'Absent'){if(Test-Path -LiteralPath $p){return $false};continue}
            $item=Get-Item -LiteralPath $p -ErrorAction Stop
            if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
               (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -cne $beforeHashes[$p]){return $false}
        }
        if($AutomaticMaintenanceClaimId){
            # Only a genuinely claimed maintenance-specific ACK can issue
            # a no-mutation receipt. Ordinary Quit/Off never reaches here.
            # Reopen the exact current committed boot and route under lock.
            $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $PreviousControllerSha256 -InspectOnly
            if($boot -is [string]){return $false}
            try{
                $result=& $signInModule {
                    param($b,$id,$p,$hashes)
                    $ctx=@{Root=[IO.Path]::GetDirectoryName($b.HandoffLock.Name)}
                    $pair=(Get-CafeGitHubHomeDesktopPair $ctx).PairTag
                    if($b.Status -cne 'BootRuntimeVerifiedHeld' -or $b.ControllerReview -or $b.UpdateTrial -or
                       (Get-CafeHomeStartupPreferenceFromBoot $b Read) -cne 'Enabled' -or
                       -not(Test-CafeLocalControllerConsentReceipt $ctx $b.Record.owner $pair) -or
                       -not(Test-CafeControllerReplacementPreservesStarter $ctx.Root $b.Record.owner) -or
                       -not(Test-CafeManagedCS2Idle) -or -not(Test-CafeGitHubHomeDesktopFree $ctx.Root)){return $false}
                    $policy=@{Owner=$b.Record.owner;Version=$b.Record.version;Controller=$b.Record.controller;Legacy=$b.Record.legacy}
                    $route=(Read-CafeHomeSignInJournal (Get-CafeHomeSignInJournalContext) $policy).after
                    $state=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
                    $preference=Get-Command Get-CafeHomeStartupPreferenceFromBoot -CommandType Function
                    $unchanged={
                        if(-not (& $b.StillOwnsRoute) -or (& $preference $b Read) -cne 'Enabled'){return $false}
                        foreach($path in $hashes.Keys){
                            if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $hashes[$path]){return $false}
                        }
                        return $true
                    }.GetNewClosure()
                    $result=& $state {param($r,$l,$id,$o,$pair,$prev,$route,$p,$g)
                        New-CafeControllerAutoDeferredReceipt $r $l $id $o $pair $prev $route $p.Version $p.SourceSha $p.ControllerSha256 $g
                    } $ctx.Root $b.HandoffLock $id $b.Record.owner $pair $b.Record.controller $route $p $unchanged
                    return ($result -ceq 'AutoDeferralRecorded')
                } $boot $AutomaticMaintenanceClaimId $proof $beforeHashes
                if($result -is [bool] -and $result){$tracking.Deferred=$true;return $true}
                return $false
            }finally{$boot.Dispose()}
        }
        return $true
    }catch{return $false}
}.GetNewClosure()
$rebind=Get-Command Invoke-CafePublishedHomeControllerRebind -CommandType Function
$stage={
    if($UseLocalMaintenanceConsent -and -not (Test-CafeLocalControllerMaintenanceConsent -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $PreviousControllerSha256)){return 'LocalMaintenanceConsentRequired'}
    $argsForRebind.Operation='Stage'
    & $rebind @argsForRebind -ExplicitConsent -Confirm:$false
}.GetNewClosure()
$start={
    param($which)
    $wanted=if($which -ceq 'Candidate'){$proof.ControllerSha256}else{$PreviousControllerSha256}
    $tracking.StartedAt=[DateTime]::UtcNow.Ticks
    $tracking.PriorRun=$null
    $tracking.RunningSeen=$false
    $tracking.StartError=$false
    try{
        $t=& $checkTask
        if($t.State -ne 'Ready' -or (Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue) -or
           (Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant() -cne $wanted){return $false}
        if($AutomaticMaintenanceClaimId -and $which -ceq 'Previous' -and (Get-CafeCommittedGitHubHomeStartupPreference -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $wanted) -cne 'Enabled'){return $false}
        if($tracking.Deferred){
            $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $wanted -InspectOnly
            if($boot -is [string]){return $false}
            try{
                $ok=& $signInModule {
                    param($b,$id)
                    $ctx=@{Root=[IO.Path]::GetDirectoryName($b.HandoffLock.Name)}
                    $pair=(Get-CafeGitHubHomeDesktopPair $ctx).PairTag
                    if((Get-CafeHomeStartupPreferenceFromBoot $b Read) -cne 'Enabled' -or
                       -not(Test-CafeLocalControllerConsentReceipt $ctx $b.Record.owner $pair) -or
                       -not(Test-CafeControllerReplacementPreservesStarter $ctx.Root $b.Record.owner) -or
                       -not(Test-CafeManagedCS2Idle) -or -not(Test-CafeGitHubHomeDesktopFree $ctx.Root)){return $false}
                    $policy=@{Owner=$b.Record.owner;Version=$b.Record.version;Controller=$b.Record.controller;Legacy=$b.Record.legacy}
                    $route=(Read-CafeHomeSignInJournal (Get-CafeHomeSignInJournalContext) $policy).after
                    $state=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
                    $ready=& $state {param($r,$l,$o,$pair,$prev,$route) Test-CafeControllerAutoDeferredReceipt $r $l $o $pair $prev $route} $ctx.Root $b.HandoffLock $b.Record.owner $pair $b.Record.controller $route
                    return ($ready -and $ready.Id -ceq $id -and (& $b.StillOwnsRoute))
                } $boot $AutomaticMaintenanceClaimId
                if($ok -isnot [bool] -or -not $ok){return $false}
            }finally{$boot.Dispose()}
        }
        $tracking.PriorRun=(Get-ScheduledTaskInfo -TaskName $taskName -TaskPath $taskPath).LastRunTime
        Start-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop
        return $true
    }catch{$tracking.StartError=$true;return $false}
}.GetNewClosure()
$observe={
    param($which)
    try{
        $t=& $checkTask
        $wanted=if($which -ceq 'Candidate'){$proof.ControllerSha256}else{$PreviousControllerSha256}
        if((Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant() -cne $wanted){return 'Unexpected'}
        if($t.State -eq 'Running'){$tracking.RunningSeen=$true}
        $pending2=Test-Path -LiteralPath $review -PathType Leaf
        $pending3=Test-Path -LiteralPath $reviewV3 -PathType Leaf
        if($pending2 -and $pending3){return 'Unexpected'}
        $pending=$pending2 -or $pending3
        $archive2=Test-Path -LiteralPath $archive -PathType Leaf
        $archive3=Test-Path -LiteralPath $archiveV3 -PathType Leaf
        if($archive2 -and $archive3){return 'Unexpected'}
        $receipt=if($which -ceq 'Candidate'){(-not $pending -and ($archive2 -or $archive3))}else{-not $pending}
        if($receipt -and $t.State -eq 'Running' -and (Test-Path -LiteralPath $agentStatus -PathType Leaf)){
            try{
                $stat=Get-Content -LiteralPath $agentStatus -Raw | ConvertFrom-Json
                $now=[DateTime]::UtcNow.Ticks
                $controllers=@(Get-Process -Name CafeManagedUpdateHost -ErrorAction SilentlyContinue)
                $worker=Get-CimInstance Win32_Process -Filter ('ProcessId='+[int]$stat.pid) -Property ProcessId,ParentProcessId,Name -ErrorAction Stop
                if($controllers.Count -eq 1 -and $controllers[0].Path -ieq $entry -and $worker -and $worker.Name -ieq 'powershell.exe' -and $worker.ParentProcessId -eq $controllers[0].Id -and $stat.ready -eq $true -and $stat.connection -ceq 'online' -and
                   [long]$stat.lastPoll -ge $tracking.StartedAt -and [long]$stat.lastPoll -le $now -and
                   ($now-[long]$stat.lastPoll) -le [TimeSpan]::FromSeconds(15).Ticks -and
                   (Get-Process -Id ([int]$stat.pid) -ErrorAction SilentlyContinue)){return 'Healthy'}
            }catch{}
        }
        $info=Get-ScheduledTaskInfo -TaskName $taskName -TaskPath $taskPath
        # LastRunTime or an observed Running state proves a launch happened.
        # An explicit start failure may also be recovered if no process exists.
        if($t.State -eq 'Ready' -and -not (Get-Process -Name CafeManagedUpdateHost,cs2 -ErrorAction SilentlyContinue) -and
           ($tracking.RunningSeen -or $tracking.StartError -or ($tracking.PriorRun -and $info.LastRunTime -ne $tracking.PriorRun))){
            if($which -ceq 'Candidate' -and $pending){return 'ExitedPending'}
            if($which -ceq 'Previous'){return 'ExitedPending'}
        }
        return 'Waiting'
    }catch{return 'Unexpected'}
}.GetNewClosure()
$restore={
    $argsForRebind.Operation='Restore'
    $null=$argsForRebind.Remove('VerifiedController')
    $null=$argsForRebind.Remove('AutomaticMaintenanceClaimId')
    & $rebind @argsForRebind -ExplicitConsent -Confirm:$false
}.GetNewClosure()
Invoke-CafeControllerMaintenanceTransaction -Stage $stage -Observe $observe -Start $start -Restore $restore -CanRestartUnchanged $canRestartUnchanged
