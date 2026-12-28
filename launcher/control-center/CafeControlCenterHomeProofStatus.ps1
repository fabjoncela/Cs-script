# Trusted controller module scope only. Integrate as fixed read-only status
# entry point into independently attested controller; not a loose module import.
function Get-CafeHomeHeldComponentStatus($Boot){
    # Existing authenticated live boot retains the exact active payload. No
    # extra handoff lock, launch, network polling or upgrade is requested.
    $agent=$null;$starter=$null;$fence=$null;$pair=$null;$receipt=$null;$slot=$null
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not $Boot.Slot -or
           $Boot.StillOwnsRoute -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute) -or
           ($Boot.PSObject.Properties['UpdateTrial'] -and $Boot.UpdateTrial) -or
           ($Boot.PSObject.Properties['ControllerReview'] -and $Boot.ControllerReview)){return 'HomeStatusUnavailable'}
        $held=$Boot.Slot
        $root=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if($root -ine (Join-Path $local 'CafeLauncher\Managed') -or $Boot.HandoffLock -isnot [IO.FileStream] -or -not $Boot.HandoffLock.CanWrite){return 'HomeStatusUnavailable'}
        if($Boot.HandoffLock.Name -ine (Join-Path $root 'github-home-handoff.lock') -or -not $Boot.Record -or -not (Test-CafeHomeHandoffOwner $Boot.Record.owner)){return 'HomeStatusUnavailable'}
        $ctx=Get-CafeHomeSignInJournalContext
        $record=Read-CafeGitHubHomeBootReceipt $ctx $Boot.Record.owner $Boot.Record.controller
        if((ConvertTo-Json $record -Compress) -cne (ConvertTo-Json $Boot.Record -Compress)){return 'HomeStatusUnavailable'}
        $homeRemote=Join-Path ([IO.Path]::GetDirectoryName($root)) 'HomeRemote'
        $pairPath=Join-Path $homeRemote 'Device.json'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $pairPath
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $paired=Get-CafeGitHubHomeDesktopPair $ctx
        if((Get-CafeControllerPairDigest $ctx) -cne $paired.PairTag){return 'HomeStatusUnavailable'}
        function Complete-HeldStatus($Agent,$Starter){
            $fresh=Read-CafeGitHubHomeBootReceipt $ctx $record.owner $record.controller
            if(-not (& $Boot.StillOwnsRoute) -or (ConvertTo-Json $record -Compress) -cne (ConvertTo-Json $fresh -Compress) -or
               (Get-CafeControllerPairDigest $ctx) -cne $paired.PairTag){return 'HomeStatusUnavailable'}
            return [pscustomobject]@{Status='HomeComponentsObserved';Runtime=$Agent;Starter=$Starter}
        }
        $expected=Join-Path $local ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$held.Version)
        $tray=Read-CafeVerifiedGitHubHomeTray $held $expected
        if($tray -is [string] -or $tray.Status -cne 'VerifiedPersistentTray'){return 'HomeStatusUnavailable'}
        $agent=[pscustomobject]@{Status='HomeRuntimeHeldVerified';Version=$held.Version;AgentDigest=$tray.AgentSha256;LauncherDigest=$held.LauncherSha256;ControllerDigest=$record.controller}
        $starter=[pscustomobject]@{Status='StarterProofUnavailable';Version='';Digest='';Receiver='NotConfirmed'}
        $starterRoot=Join-Path $root 'HomeStarter'
        $lockPath=Join-Path $starterRoot 'starter-update.lock';$approved=Join-Path $starterRoot 'starter-enrollment.v1'
        if(-not [IO.File]::Exists($approved)){return (Complete-HeldStatus $agent $starter)}
        $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
        $core=$script:Core
        if(& $stateModule {param($r,$h) Test-CafeStarterLocalOff $r $h} $starterRoot $homeRemote){
            $starter.Status='StarterOffOrLegacyBlocked'
            return (Complete-HeldStatus $agent $starter)
        }
        try{
            & $core {param($l,$p,$a) Assert-CafeManagedPath $l;Assert-CafeManagedPath $p;Assert-CafeManagedPath $a} $lockPath $pairPath $approved
            # Existing lock only. This read must never create component state.
            $fence=[IO.FileStream]::new($lockPath,'Open','ReadWrite','None')
            $receipt=[IO.FileStream]::new($approved,'Open','Read','Read')
            $en=& $stateModule {param($b,$f,$p,$r) Open-CafeStarterUpdateEnrollment $b $f $p $r} $Boot $fence $pair $receipt
            if(-not $en){return (Complete-HeldStatus $agent $starter)}
            $selection=& $stateModule {param($e) & $script:HomeUpdate {param($c) Invoke-UpdateTransition $c Read '' '' ''} $e.State} $en
            if($selection.Pending){$starter.Status='StarterRecoveryRequired';return (Complete-HeldStatus $agent $starter)}
            $slot=& $script:GitHubRuntime {param($r,$v,$b,$s) Open-CafeCommittedStarterRuntimeSlot $r $v '2026.12.23.1' $b $s} $starterRoot $selection.Active $Boot.Record $selection.Source
            if(-not $slot -or $slot.Version -cne $selection.Active -or $slot.SourceSha -cne $selection.Source -or
               -not (& $stateModule {param($s,$r) Test-CafeHeldStarterSlot $s $r} $slot $starterRoot) -or
               ($slot.Version -ceq $en.Receipt.version -and $slot.ExeSha -cne $en.Receipt.seedSha)){return (Complete-HeldStatus $agent $starter)}
            if(-not (& $Boot.StillOwnsRoute) -or (& $stateModule {param($r,$h) Test-CafeStarterLocalOff $r $h} $starterRoot $homeRemote)){return 'HomeStatusUnavailable'}
            $starter.Status='StarterRuntimeHeldVerified';$starter.Version=$slot.Version;$starter.Digest=$slot.ExeSha
            # Use existing same-logon/boot/native-process/digest heartbeat verifier.
            $identity=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterNative.psm1') -PassThru -DisableNameChecking
            $beatModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterHeartbeat.psm1') -PassThru -DisableNameChecking
            $id=& $identity {Get-CafeStarterCurrentIdentity}
            if($id.Owner -ceq $en.Receipt.owner){
                $context=@{Root=$starterRoot;Owner=$id.Owner;Controller=$en.Receipt.controller;PairTag=$en.Receipt.pairTag;Session=[int]$id.Session;Logon=$id.Logon;Boot=(& $identity {param($i) Get-CafeStarterBootScope $i} $id)}
                if(& $beatModule {param($c,$v,$h) Read-CafeStarterHeartbeat $c $v $h} $context $slot.Version $slot.ExeSha){$starter.Receiver='ExactFreshHeartbeat'}
            }
        }catch{$starter.Receiver='NotConfirmed'}
        if(-not (& $Boot.StillOwnsRoute)){return 'HomeStatusUnavailable'}
        if($starter.Status -ceq 'StarterRuntimeHeldVerified' -and (& $stateModule {param($r,$h) Test-CafeStarterLocalOff $r $h} $starterRoot $homeRemote)){
            $starter=[pscustomobject]@{Status='StarterOffOrLegacyBlocked';Version='';Digest='';Receiver='NotConfirmed'}
        }
        return (Complete-HeldStatus $agent $starter)
    }catch{return 'HomeStatusUnavailable'}
    finally{if($slot){$slot.Dispose()};foreach($h in @($receipt,$pair,$fence)){if($h){$h.Dispose()}}}
}

function Get-CafeHomeControllerReadOnlyStatus([string]$Owner,[string]$Controller,[IO.FileStream]$HeldController){
    # Standalone status host must pass an independently approved exact held
    # controller image, not merely a task name or self-reported version.
    $activity=$null;$pairFile=$null;$slot=$null
    try{
        if(-not (Test-CafeHomeHandoffOwner $Owner) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
           $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or -not $HeldController -or -not $HeldController.CanRead -or $HeldController.CanWrite){return 'HomeStatusUnavailable'}
        $ctx=Get-CafeHomeSignInJournalContext;$entry=Join-Path $ctx.Root 'entry\CafeManagedUpdateHost.exe'
        if($HeldController.Name -ine $entry -or $HeldController.Length -lt 1 -or $HeldController.Length -gt 32MB){return 'HomeStatusUnavailable'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$HeldController.Position=0;$actual=[BitConverter]::ToString($sha.ComputeHash($HeldController)).Replace('-','').ToLowerInvariant()}finally{$HeldController.Position=0;$sha.Dispose()}
        if($actual -cne $Controller){return 'HomeStatusUnavailable'}
        $activityPath=Join-Path $ctx.Root 'activity.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $activityPath
        # Existing lock only. A busy live action means defer, not offline.
        $activity=[IO.FileStream]::new($activityPath,'Open','ReadWrite','None')
        $pair=Get-CafeGitHubHomeDesktopPair $ctx
        $pairPath=Join-Path ([IO.Path]::GetDirectoryName($ctx.Root)) 'HomeRemote\Device.json'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $pairPath
        $pairFile=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        if((Get-CafeControllerPairDigest $ctx) -cne $pair.PairTag){return 'HomeStatusUnavailable'}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            $path=Join-Path $ctx.Root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
            if([IO.File]::Exists($path)){return 'HomeRecoveryRequired'}
        }
        $record=Read-CafeGitHubHomeBootReceipt $ctx $Owner $Controller
        $policy=@{Owner=$Owner;Version=$record.version;Controller=$Controller;Legacy=$record.legacy}
        $journal=Read-CafeHomeSignInJournal $ctx $policy
        $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $Owner -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $Controller -ExplicitConsent
        if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'HomeRouteChanged'}
        $version=$record.version;$source=$record.source
        $updated=$record.Contains('autoUpdates') -and $record.autoUpdates
        if($updated){
            $stateModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
            $selected=& $stateModule {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $ctx.Root $activity $record
            $version=$selected.Active;$source=$selected.Source
        }
        # Do not make the normal 1s polling/job path wait while verifying the
        # retained package. Reacquire the same gate and compare exact selection.
        $activity.Dispose();$activity=$null
        $trust=@{Family='Home';Version=$version;MinimumVersion=$record.minimumVersion;ApprovedSourceSha=$source;VerifierPath=$record.verifierPath;TrustedRootPath=$record.rootPath;IndependentVerifierSha256=$record.verifier;IndependentRootSha256=$record.root}
        $slot=Open-CafePublishedGitHubRuntimeSlot @trust
        if($slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Family -cne 'Home' -or $slot.Version -cne $version -or $slot.SourceSha -cne $source){return 'HomeStatusUnavailable'}
        $expected=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$version)
        $tray=Read-CafeVerifiedGitHubHomeTray $slot $expected
        if($tray -is [string] -or $tray.Status -cne 'VerifiedPersistentTray'){return 'HomeStatusUnavailable'}
        $activity=[IO.FileStream]::new($activityPath,'Open','ReadWrite','None')
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){if([IO.File]::Exists((Join-Path $ctx.Root $leaf))){return 'HomeRecoveryRequired'}}
        $again=Get-CafeGitHubHomeDesktopPair $ctx
        if($again.PairTag -cne $pair.PairTag -or $again.Origin -cne $pair.Origin -or (Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){return 'HomeRouteChanged'}
        $fresh=Read-CafeGitHubHomeBootReceipt $ctx $Owner $Controller
        if((ConvertTo-Json $record -Compress) -cne (ConvertTo-Json $fresh -Compress)){return 'HomeStateChanged'}
        if($updated){
            $after=& $stateModule {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $ctx.Root $activity $fresh
            if($after.Active -cne $version -or $after.Source -cne $source -or $after.High -cne $selected.High){return 'HomeStateChanged'}
        }
        return [pscustomobject]@{Status='HomeRuntimeVerified';Version=$slot.Version;AgentDigest=$tray.AgentSha256;LauncherDigest=$slot.LauncherSha256;ControllerDigest=$Controller}
    }catch{return 'HomeStatusUnavailable'}
    finally{if($slot){$slot.Dispose()};foreach($h in @($pairFile,$activity)){if($h){$h.Dispose()}}}
}


# The only interprocess read-only receipt. No owner, origin, route, pairing,
# path, raw exception, process id, credential, or controller semantic version.
function ConvertTo-CafeHomeControllerStatusReceipt($Result,[string]$ExpectedController){
    $closed=@('HomeStatusUnavailable','HomeRecoveryRequired','HomeRouteChanged','HomeStateChanged')
    $safe=[ordered]@{schema=1;status='HomeStatusUnavailable'}
    if($Result -is [string] -and $Result -cin $closed){$safe.status=$Result}
    elseif($Result -is [pscustomobject]){
        $keys=@($Result.PSObject.Properties.Name|Sort-Object)
        if(($keys -join ',') -ceq 'AgentDigest,ControllerDigest,LauncherDigest,Status,Version' -and
           $Result.Status -ceq 'HomeRuntimeVerified' -and $Result.Version -is [string] -and
           $Result.Version -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -and
           $ExpectedController -cmatch '\A[a-f0-9]{64}\z' -and $Result.ControllerDigest -ceq $ExpectedController -and
           $Result.AgentDigest -is [string] -and $Result.AgentDigest -cmatch '\A[a-f0-9]{64}\z' -and
           $Result.LauncherDigest -is [string] -and $Result.LauncherDigest -cmatch '\A[a-f0-9]{64}\z'){
            $safe.status='HomeRuntimeVerified';$safe.version=$Result.Version;$safe.agentDigest=$Result.AgentDigest
            $safe.launcherDigest=$Result.LauncherDigest;$safe.controllerDigest=$ExpectedController
        }
    }
    return (ConvertTo-Json -InputObject $safe -Compress)
}
