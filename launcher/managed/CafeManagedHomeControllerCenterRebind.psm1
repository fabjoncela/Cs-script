#Requires -Version 5.1
# New six-target transaction, review-only. Do not call it from the existing
# v2 controller or change its auto guard until complete independent review.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security
function Get-CafeCenterRebindV3Targets([string]$Root){
    $area=[IO.Path]::GetDirectoryName($Root)
    return @((Join-Path $Root 'entry\CafeManagedUpdateHost.exe'),(Join-Path $Root 'github-home-active.v1'),
        (Join-Path $Root 'github-home-signin-recovery.v1'),(Join-Path $Root 'github-home-update-state.v1'),
        (Join-Path $area 'ControlCenter\home-control.v1'),(Join-Path $area 'ControlCenter\home-auto-rebind-consent.v1'))
}
function Assert-CafeCenterRebindV3Locks([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center){
    $expected=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\install.lock'
    if(-not $Handoff -or -not $Handoff.CanWrite -or $Handoff.Name -ine (Join-Path $Root 'github-home-handoff.lock') -or
       -not $Center -or -not $Center.CanWrite -or $Center.Name -ine $expected){throw 'Exact ordered Home and Center locks required.'}
}
function Get-CafeCenterV3Digest([byte[]]$Bytes){return (& $script:Core {param($b) Get-CafeManagedSHA $b} $Bytes)}
function Read-CafeCenterV3Bytes([string]$Path,[int]$Limit){return ,(& $script:Core {param($p,$n) ,(Read-CafeManagedBytes $p $n)} $Path $Limit)}
function Protect-CafeCenterV3Record([string]$Root,$Record){
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerRebind-v3|'+$Root.ToUpperInvariant())
    return ,([Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $Record -Depth 5 -Compress)),
        $entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Read-CafeCenterV3Record([string]$Root,[string]$Path){
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerRebind-v3|'+$Root.ToUpperInvariant())
    $raw=[Security.Cryptography.ProtectedData]::Unprotect((Read-CafeCenterV3Bytes $Path 14MB),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $r=ConvertFrom-Json -InputObject ($script:Utf8.GetString($raw))
    if($r.schema -ne 3 -or @($r.PSObject.Properties).Count -ne 8 -or $r.id -cnotmatch '\A[a-f0-9]{32}\z' -or
       $r.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $r.pair -cnotmatch '\A[a-f0-9]{64}\z' -or $r.companion -cnotmatch '\A[a-f0-9]{64}\z' -or
       -not $r.route -or $r.route.Length -gt 128KB -or $r.capabilities -cne 'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate' -or
       @($r.items).Count -ne 6){throw 'Unexpected six-file review schema.'}
    for($i=0;$i -lt 6;$i++){
        $item=$r.items[$i]
        if(@($item.PSObject.Properties).Count -ne 3 -or $item.before -cnotmatch '\A[a-f0-9]{64}\z' -or $item.after -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Unexpected reviewed target identity.'
        }
        $old=[Convert]::FromBase64String($item.old);$limit=if($i -eq 0){8MB}elseif($i -ge 4){8KB}else{1MB}
        if($old.Length -lt 1 -or $old.Length -gt $limit -or (Get-CafeCenterV3Digest $old) -cne $item.before){throw 'Reviewed rollback bytes changed.'}
    }
    return $r
}
function Write-CafeCenterV3File([string]$Path,[byte[]]$Bytes,[string]$Expected=''){
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Path
    $temp=Join-Path ([IO.Path]::GetDirectoryName($Path)) ('.rebind-v3-'+[guid]::NewGuid().ToString('N'))
    $owned=$false
    try{
        $f=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
        try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
        if($Expected){
            if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $Path 8MB)) -cne $Expected){throw 'Reviewed target changed at replace.'}
            [IO.File]::Replace($temp,$Path,[NullString]::Value)
        }else{[IO.File]::Move($temp,$Path)}
        $owned=$false
    }finally{if($owned){[IO.File]::Delete($temp)}}
}
function Get-CafeCenterV3Position([string]$Root,$Review){
    $targets=Get-CafeCenterRebindV3Targets $Root
    $positions=@()
    for($i=0;$i -lt 6;$i++){
        $actual=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[$i] 8MB)
        if($actual -ceq $Review.items[$i].before){$positions+='Old'}
        elseif($actual -ceq $Review.items[$i].after){$positions+='New'}
        else{return 'Unknown'}
    }
    if(@($positions|Where-Object {$_ -ceq 'New'}).Count -eq 6){return 'AllNew'}
    if(@($positions|Where-Object {$_ -ceq 'Old'}).Count -eq 6){return 'AllOld'}
    return 'MixedKnown'
}
function Test-CafeCenterV3ReviewGate([string]$Root,$Review,[string]$Owner,[string]$Pair,[string]$Route,[scriptblock]$Gate){
    try{
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or $Review.owner -cne $Owner -or $Review.pair -cne $Pair -or $Review.route -cne $Route){return $false}
        $area=[IO.Path]::GetDirectoryName($Root)
        $p=Join-Path $area 'HomeRemote\Device.json'
        $revoke=Join-Path $area 'HomeRemote\UnpairPending'
        & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $revoke
        return (-not [IO.File]::Exists($revoke) -and (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $p 64KB)) -ceq $Pair -and
            (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path $area 'ControlCenter\CafeControlCenter.ps1') 128KB)) -ceq $Review.companion)
    }catch{return $false}
}
# A v3 plan is created only by the independently verified candidate/consent
# adapter. Exact six before/after digests are checked again here; the file
# transaction receives no path input and cannot affect extra local records.
function Stage-CafeCenterRebindV3([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,$Plan,[scriptblock]$Gate){
    try{
        if($Plan -is [Collections.IDictionary] -and $Plan.Contains('CompatibilityPersistenceRequired')){return 'V3CompatibilityPersistenceRequired'}
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        if($Plan.Status -cne 'ExactSameCapabilityRebindPlan' -or @($Plan.Before).Count -ne 6 -or @($Plan.Replacement).Count -ne 6){return 'V3PlanNotVerified'}
        $targets=Get-CafeCenterRebindV3Targets $Root
        $journal=Join-Path $Root 'github-home-controller-rebind.v3'
        $marker=Join-Path $Root 'github-home-handoff.pending'
        foreach($path in @($journal,$marker,(Join-Path $Root 'github-home-controller-rebind.v2'),(Join-Path $Root 'github-home-controller-rebind.v4'))){
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $path
            if([IO.File]::Exists($path)){return 'V3RecoveryRequired'}
        }
        $items=@()
        for($i=0;$i -lt 6;$i++){
            $limit=if($i -eq 0){8MB}elseif($i -ge 4){8KB}else{1MB}
            $old=Read-CafeCenterV3Bytes $targets[$i] $limit
            $new=[byte[]]$Plan.Replacement[$i]
            $oldHash=Get-CafeCenterV3Digest $old;$newHash=Get-CafeCenterV3Digest $new
            if($new.Length -lt 1 -or $new.Length -gt $limit -or $oldHash -cne $Plan.Before[$i] -or $oldHash -ceq $newHash){return 'V3PlanNotVerified'}
            $items+=,@{old=[Convert]::ToBase64String($old);before=$oldHash;after=$newHash}
        }
        $review=[ordered]@{schema=3;id=[guid]::NewGuid().ToString('N');owner=$Plan.Owner;pair=$Plan.Pair;route=$Plan.Route;
            capabilities=$Plan.Capabilities;companion=$Plan.CompanionDigest;items=$items}
        if(-not(Test-CafeCenterV3ReviewGate $Root $review $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V3Deferred'}
        Write-CafeCenterV3File $journal (Protect-CafeCenterV3Record $Root $review)
        $verified=Read-CafeCenterV3Record $Root $journal
        if($verified.id -cne $review.id){return 'V3RecoveryRequired'}
        Write-CafeCenterV3File $marker ($script:Utf8.GetBytes('controller-rebind-v3:'+ $review.id))
        for($i=0;$i -lt 6;$i++){
            if(-not(Test-CafeCenterV3ReviewGate $Root $review $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V3RecoveryRequired'}
            Write-CafeCenterV3File $targets[$i] ([byte[]]$Plan.Replacement[$i]) $review.items[$i].before
        }
        if((Get-CafeCenterV3Position $Root $review) -cne 'AllNew' -or
           -not(Test-CafeCenterV3ReviewGate $Root $review $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V3RecoveryRequired'}
        if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne ('controller-rebind-v3:'+$review.id)){return 'V3RecoveryRequired'}
        [IO.File]::Delete($marker)
        return 'V3ControllerStagedForHealthCheck'
    }catch{return 'V3RecoveryRequired'}
}
function Restore-CafeCenterRebindV3([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,
    [string]$Owner,[string]$Pair,[string]$Route,[string]$Previous,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $journal=Join-Path $Root 'github-home-controller-rebind.v3'
        $marker=Join-Path $Root 'github-home-handoff.pending'
        $review=Read-CafeCenterV3Record $Root $journal
        if($review.items[0].before -cne $Previous -or -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){return 'V3RecoveryRequired'}
        if((Get-CafeCenterV3Position $Root $review) -ceq 'Unknown'){return 'V3RecoveryRequired'}
        $expectedMarker='controller-rebind-v3:'+$review.id
        if([IO.File]::Exists($marker)){
            if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne $expectedMarker){return 'V3RecoveryRequired'}
        }else{Write-CafeCenterV3File $marker ($script:Utf8.GetBytes($expectedMarker))}
        $targets=Get-CafeCenterRebindV3Targets $Root
        # Restore in reverse order so the old binding and old consent are in
        # place before the previous executable can become usable again.
        for($i=5;$i -ge 0;$i--){
            if(-not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){return 'V3RecoveryRequired'}
            $actual=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[$i] 8MB)
            if($actual -ceq $review.items[$i].before){continue}
            if($actual -cne $review.items[$i].after){return 'V3RecoveryRequired'}
            Write-CafeCenterV3File $targets[$i] ([Convert]::FromBase64String($review.items[$i].old)) $actual
        }
        if((Get-CafeCenterV3Position $Root $review) -cne 'AllOld' -or -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){
            return 'V3RecoveryRequired'
        }
        # Keep journal until the marker is deleted. Interrupted archive can
        # repeat exact AllOld restore; old boot is separately health-tested.
        if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne $expectedMarker){return 'V3RecoveryRequired'}
        [IO.File]::Delete($marker)
        $archive=Join-Path $Root ('github-home-controller-restored-'+$review.items[0].after+'.v3')
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
        [IO.File]::Move($journal,$archive)
        return 'V3PreviousControllerRestored'
    }catch{return 'V3RecoveryRequired'}
}
function Confirm-CafeCenterRebindV3([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,
    [string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[scriptblock]$FreshHealthGate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $journal=Join-Path $Root 'github-home-controller-rebind.v3'
        $marker=Join-Path $Root 'github-home-handoff.pending'
        $review=Read-CafeCenterV3Record $Root $journal
        if([IO.File]::Exists($marker) -or $review.items[0].after -cne $Controller -or
           (Get-CafeCenterV3Position $Root $review) -cne 'AllNew' -or
           -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $FreshHealthGate)){return 'V3RecoveryRequired'}
        $archive=Join-Path $Root ('github-home-controller-rebind-history-'+$Controller+'.v3')
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
        [IO.File]::Move($journal,$archive)
        return 'V3ControllerConfirmed'
    }catch{return 'V3RecoveryRequired'}
}
# Prepare only exact same-capability records from protected schema5 binding
# and the separate owner opt-in. This primitive requires independent proof
# review of the companion and candidate before a plan can be constructed.
function Open-CafeCenterV3Binding([string]$Root,[string]$Owner,[string]$Pair,[string]$Controller){
    try{
        $area=[IO.Path]::GetDirectoryName($Root)
        $paths=Get-CafeCenterRebindV3Targets $Root
        $binding=Read-CafeCenterV3Bytes $paths[4] 8KB
        $consent=Read-CafeCenterV3Bytes $paths[5] 8KB
        $bindingEntropy=$script:Utf8.GetBytes('CafeControlCenterHomeBinding-v1|'+$area.ToUpperInvariant())
        $consentEntropy=$script:Utf8.GetBytes('CafeControlCenterAutoRebindConsent-v1|'+$area.ToUpperInvariant())
        $b=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($binding,$bindingEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
        $c=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($consent,$consentEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
        $caps='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
        if($b.schema -ne 5 -or @($b.PSObject.Properties).Count -ne 6 -or $b.owner -cne $Owner -or $b.pair -cne $Pair -or
           $b.controller -cne $Controller -or $b.scope -cne 'verified-local-home-controls' -or $b.capabilities -cne $caps -or
           $c.schema -ne 1 -or @($c.PSObject.Properties).Count -ne 7 -or $c.owner -cne $Owner -or $c.pair -cne $Pair -or
           $c.controller -cne $Controller -or $c.binding -cne (Get-CafeCenterV3Digest $binding) -or
           $c.scope -cne 'same-capability-verified-controller-rebind' -or $c.capabilities -cne $caps){return}
        return @{Binding=$b;Consent=$c;Before=@((Get-CafeCenterV3Digest $binding),(Get-CafeCenterV3Digest $consent));
            BindingEntropy=$bindingEntropy;ConsentEntropy=$consentEntropy;Capabilities=$caps}
    }catch{return}
}
# BEGIN SHARED CONTROLLER INVENTORY CONTRACT
# A fresh process is required for a different independently held controller.
$script:CafeCenterReviewedReflection=@{}
function Get-CafeCenterReviewedControllerResources {
    param([ValidateSet('Legacy41','Auto49')][string]$Contract)
    $leafNames=@(
        'CafeHomeStartBrokerEnrollment.psm1','CafeHomeStarterNative.psm1',
        'CafeManagedBootstrapProvision.psm1','CafeManagedCore.psm1','CafeManagedDesktop.psm1','CafeManagedGitHub.psm1',
        'CafeManagedGitHubHomeSignIn.psm1','CafeManagedGitHubHomeUpdateState.psm1','CafeManagedGitHubReleaseLocator.psm1',
        'CafeManagedGitHubRuntimeAttestation.psm1','CafeManagedGitHubStarterActivation.psm1',
        'CafeManagedGitHubStarterControllerTrial.psm1','CafeManagedGitHubStarterFirstEnrollment.psm1',
        'CafeManagedGitHubStarterHeartbeat.psm1','CafeManagedGitHubStarterLegacyFence.psm1',
        'CafeManagedGitHubStarterNativeProbe.psm1','CafeManagedGitHubStarterQuitLifecycle.psm1',
        'CafeManagedGitHubStarterReviewState.psm1','CafeManagedGitHubStarterServeEnrollment.psm1',
        'CafeManagedGitHubStarterSignInTask.psm1','CafeManagedHomeCleanEnrollment.psm1',
        'CafeManagedHomeDesktopShortcutRoute.psm1','CafeManagedHomeDesktopTransition.psm1',
        'CafeManagedHomeInstallPreflight.psm1','CafeManagedHomeNativeRouteEvidence.psm1',
        'CafeManagedHomeOwnerExclusion.psm1','CafeManagedHomeRouteFinalization.psm1',
        'CafeManagedHomeScheduledRoute.psm1','CafeManagedHomeSessionObservation.psm1',
        'CafeManagedHomeSetupTransaction.psm1','CafeManagedHomeSignInRoute.psm1',
        'CafeManagedHomeSignInTaskRoute.psm1','CafeManagedInstallerAttestation.psm1',
        'CafeManagedMigration.psm1','CafeManagedSetup.psm1','CafeManagedSupervisor.psm1',
        'CafeManagedTaskApply.psm1','CafeManagedTaskPlan.psm1','CafeManagedWindowsLifecycle.psm1',
        'Invoke-CafeManagedHomeController.ps1','Maintenance.v2'
    )
    if($Contract -ceq 'Auto49'){$leafNames+=@(
        'CafeHomeControllerMaintenanceNativeAdapter.psm1','CafeHomeControllerMaintenanceWitness.psm1',
        'CafeManagedHomeControllerAutoConfirmation.psm1','CafeManagedHomeControllerAutoState.psm1',
        'CafeManagedHomeControllerAutoUpdatePlan.psm1','CafeManagedHomeControllerCenterRebind.psm1',
        'CafeManagedHomeControllerHeldReview.psm1','CafeManagedHomeControllerHelperProvision.psm1'
    )}
    foreach($leaf in $leafNames){'CafeHomeController.'+$leaf}
}
function Test-CafeCenterReviewedControllerInventory {
    param([ValidateSet('Legacy41','Auto49')][string]$Contract,[string[]]$Names)
    $expected=@(Get-CafeCenterReviewedControllerResources $Contract)
    if($Names.Count -ne $expected.Count){return $false}
    foreach($name in $Names){if($name -cnotin $expected){return $false}}
    foreach($name in $expected){if(@($Names|Where-Object{$_ -ceq $name}).Count -ne 1){return $false}}
    return $true
}
function Test-CafeCenterReviewedControllerResourceContract {
    param([IO.FileStream]$Held,$IndependentlyApprovedContract,$VerifiedIdentity,[ref]$Assembly)
    try{
        # The caller must supply two independently authenticated records,
        # not let the candidate or its declared version choose the profile.
        # This review routine cannot establish their provenance or authorize
        # a controller. Do not connect before exact proof and release policy.
        $a=$IndependentlyApprovedContract;$v=$VerifiedIdentity
        if($a.Contract -cnotin @('Legacy41','Auto49') -or $a.ControllerVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
           $a.ControllerSource -cnotmatch '\A[a-f0-9]{40}\z' -or $a.ControllerDigest -cnotmatch '\A[a-f0-9]{64}\z' -or
           $a.CompanionDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $a.ControllerVersion -cne $v.ControllerVersion -or
           $a.ControllerSource -cne $v.ControllerSource -or $a.ControllerDigest -cne $v.ControllerDigest -or $a.CompanionDigest -cne $v.CompanionDigest){return $false}
        if(-not $Held.CanRead -or $Held.CanWrite -or $Held.Length -lt 1 -or $Held.Length -gt 8MB){return $false}
        $Held.Position=0;$image=[byte[]]::new([int]$Held.Length)
        for($offset=0;$offset -lt $image.Length;$offset+=$n){$n=$Held.Read($image,$offset,$image.Length-$offset);if($n -lt 1){return $false}}
        $Held.Position=0
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($image)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($digest -cne $a.ControllerDigest){return $false}
        if(-not $script:CafeCenterReviewedReflection.ContainsKey($digest)){
            if($script:CafeCenterReviewedReflection.Count){return $false}
            $script:CafeCenterReviewedReflection[$digest]=[Reflection.Assembly]::ReflectionOnlyLoad($image)
        }
        $asm=$script:CafeCenterReviewedReflection[$digest]
        $names=@($asm.GetManifestResourceNames())
        if(-not(Test-CafeCenterReviewedControllerInventory $a.Contract $names)){return $false}
        $total=0L
        foreach($name in $names){
            $stream=$asm.GetManifestResourceStream($name)
            if(-not $stream){return $false}
            try{
                if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return $false}
                $total+=$stream.Length;if($total -gt 8MB){return $false}
                if($name -ceq 'CafeHomeController.Maintenance.v2'){
                    $marker=[Text.Encoding]::UTF8.GetBytes('CafeHomeControllerMaintenanceV2')
                    if($stream.Length -ne $marker.Length){return $false}
                    $actual=[byte[]]::new($marker.Length)
                    for($i=0;$i -lt $actual.Length;$i+=$n){$n=$stream.Read($actual,$i,$actual.Length-$i);if($n -lt 1){return $false}}
                    if([Convert]::ToBase64String($actual) -cne [Convert]::ToBase64String($marker)){return $false}
                }
            }finally{$stream.Dispose()}
        }
        if($Assembly){$Assembly.Value=$asm}
        return $true
    }catch{return $false}
}
function Get-CafeCenterReviewedInventoryDigest([ValidateSet('Legacy41','Auto49')][string]$Contract){
    [string[]]$names=@(Get-CafeCenterReviewedControllerResources $Contract)
    [Array]::Sort($names,[StringComparer]::Ordinal)
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes(($names -join [string][char]10)+[char]10)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
# END SHARED CONTROLLER INVENTORY CONTRACT

# Check the actual independently held resource inventory and exact local
# companion bytes. Do not invoke the candidate controller or arbitrary code.
function Test-CafeCenterV3CandidateContract([IO.FileStream]$Candidate,$VerifiedCandidate,$VerifiedCompanion,$Approval){
    try{
        # Only a future trusted, independent proof/owner enrollment adapter
        # may produce this result. No caller or local text chooses a profile.
        if($Approval.Status -cne 'IndependentControllerCompanionCompatibilityVerifiedHeld' -or $Approval.Schema -ne 2){return $false}
        $controller=$Approval.controllerIdentity;$companion=$Approval.selectedCompanion
        if($controller.inventoryProfile -cne 'Auto49' -or $controller.inventorySha256 -cne (Get-CafeCenterReviewedInventoryDigest 'Auto49') -or
           $controller.version -cne $VerifiedCandidate.Version -or $controller.source -cne $VerifiedCandidate.SourceSha -or
           $controller.sha256 -cne $VerifiedCandidate.ControllerSha -or $controller.proofSha256 -cne $VerifiedCandidate.ControllerProofSha256 -or
           $controller.proofSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           $companion.family -cne 'ControlCenter' -or $companion.version -cne $VerifiedCompanion.Version -or
           $companion.source -cne $VerifiedCompanion.SourceSha -or $companion.sha256 -cne $VerifiedCompanion.Digest -or
           $companion.proofSha256 -cne $VerifiedCompanion.ProofSha256 -or
           $companion.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
           $companion.source -cnotmatch '\A[a-f0-9]{40}\z' -or $companion.proofSha256 -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
        $lease=$VerifiedCompanion.Lease;$proof=$VerifiedCompanion.ProofLease
        if(-not $lease.CanRead -or $lease.CanWrite -or $lease.Length -lt 1 -or $lease.Length -gt 128KB -or
           -not $proof.CanRead -or $proof.CanWrite -or $proof.Length -lt 1 -or $proof.Length -gt 4MB){return $false}
        $lease.Position=0;$proof.Position=0
        $textBytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $lease
        $proofBytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $proof
        $lease.Position=0;$proof.Position=0
        if((Get-CafeCenterV3Digest $textBytes) -cne $companion.sha256 -or (Get-CafeCenterV3Digest $proofBytes) -cne $companion.proofSha256){return $false}
        $contract=@{Contract=$controller.inventoryProfile;ControllerVersion=$controller.version;ControllerSource=$controller.source;
            ControllerDigest=$controller.sha256;CompanionDigest=$companion.sha256}
        $identity=@{ControllerVersion=$VerifiedCandidate.Version;ControllerSource=$VerifiedCandidate.SourceSha;
            ControllerDigest=$VerifiedCandidate.ControllerSha;CompanionDigest=$VerifiedCompanion.Digest}
        $asm=$null
        if(-not(Test-CafeCenterReviewedControllerResourceContract $Candidate $contract $identity ([ref]$asm)) -or -not $asm){return $false}
        # This source alone does not prove the companion actually enforces
        # the same profile; the independent exact receipt pins its shipped bytes.
        $stream=$asm.GetManifestResourceStream('CafeHomeController.CafeManagedGitHubHomeSignIn.psm1')
        try{
            if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return $false}
            $reader=[IO.StreamReader]::new($stream,$script:Utf8,$false)
            try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}
        }finally{if($stream){$stream.Dispose()}}
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors){return $false}
        $required=@('Open-CafeCommittedGitHubHomeAtSignIn','Invoke-CafeCommittedGitHubHomeDesktop','Request-CafeCommittedGitHubHomeLocalStart',
            'Request-CafeCommittedGitHubHomeLocalQuit','Request-CafeCommittedGitHubHomeLocalControl','Set-CafeLocalControllerMaintenanceConsent',
            'Set-CafeCommittedGitHubHomeStartupPreference','Read-CafeVerifiedGitHubHomeTray')
        foreach($name in $required){
            $fn=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
            if($fn.Count -ne 1){return $false}
        }
        # Require review of actual API export/ValidateSet contract and
        # fixture execution before production use. This is a static guard.
        $localControl=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Request-CafeCommittedGitHubHomeLocalControl'},$true)
        foreach($action in @('Pause','Resume','CheckUpdate')){if($localControl.Extent.Text -notmatch ("'"+$action+"'")){return $false}}
        return $true
    }catch{return $false}
}
function New-CafeCenterV3Plan([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,
    [string]$Owner,[string]$Pair,[string]$Route,[string]$Previous,$FourTargetPlan,$VerifiedCandidate,$VerifiedCompanion,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or $VerifiedCandidate.Status -cne 'ControllerMaintenanceInputsVerifiedHeld' -or
           $VerifiedCompanion.Status -cne 'IndependentCompanionProofVerifiedHeld' -or
           @($FourTargetPlan.Before).Count -ne 4 -or @($FourTargetPlan.Replacement).Count -ne 4){return}
        $candidate=$VerifiedCandidate.ControllerSha
        if($candidate -ceq $Previous -or $candidate -cnotmatch '\A[a-f0-9]{64}\z' -or
           $FourTargetPlan.Before[0] -cne $Previous -or (Get-CafeCenterV3Digest ([byte[]]$FourTargetPlan.Replacement[0])) -cne $candidate){return}
        $candidateLease=@($VerifiedCandidate.Handles|Where-Object {$_.Name -ieq (Join-Path $VerifiedCandidate.Directory 'CafeManagedUpdateHost.exe')})
        $proofLease=@($VerifiedCandidate.Handles|Where-Object {$_.Name -ieq (Join-Path $VerifiedCandidate.Directory 'controller-proof.jsonl')})
        $slot=Join-Path ([IO.Path]::GetDirectoryName($Root)) ('ControlCenter\Slots\'+$VerifiedCompanion.Digest)
        $approval=$VerifiedCompanion.Compatibility
        $current=Open-CafeCenterV3Binding $Root $Owner $Pair $Previous
        if(-not $current -or $approval.owner -cne $Owner -or $approval.pair -cne $Pair -or
           $approval.previousController -cne $Previous -or $approval.binding -cne $current.Before[0] -or
           $approval.capabilities -cne $current.Capabilities -or
           $candidateLease.Count -ne 1 -or $proofLease.Count -ne 1 -or
           $VerifiedCompanion.Lease.Name -ine (Join-Path $slot 'CafeControlCenter.ps1') -or
           $VerifiedCompanion.ProofLease.Name -ine (Join-Path $slot 'control-center-proof.jsonl')){return}
        $cp=$proofLease[0]
        if(-not $cp.CanRead -or $cp.CanWrite -or $cp.Length -lt 1 -or $cp.Length -gt 4MB){return}
        $cp.Position=0;$cpBytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $cp;$cp.Position=0
        if((Get-CafeCenterV3Digest $cpBytes) -cne $VerifiedCandidate.ControllerProofSha256 -or
           -not(Test-CafeCenterV3CandidateContract $candidateLease[0] $VerifiedCandidate $VerifiedCompanion $approval)){return}
        $binding=[ordered]@{schema=5;owner=$Owner;scope='verified-local-home-controls';controller=$candidate;pair=$Pair;capabilities=$current.Capabilities}
        $bindingBytes=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $binding -Compress)),$current.BindingEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $consent=[ordered]@{schema=1;owner=$Owner;pair=$Pair;controller=$candidate;binding=(Get-CafeCenterV3Digest $bindingBytes);
            scope='same-capability-verified-controller-rebind';capabilities=$current.Capabilities}
        $consentBytes=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $consent -Compress)),$current.ConsentEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $before=@($FourTargetPlan.Before)+@($current.Before)
        $replacement=@($FourTargetPlan.Replacement);$replacement+=,([byte[]]$bindingBytes);$replacement+=,([byte[]]$consentBytes)
        return @{Status='ExactSameCapabilityRebindPlan';CompatibilityPersistenceRequired=$true;Owner=$Owner;Pair=$Pair;Route=$Route;Capabilities=$current.Capabilities;CompanionDigest=$VerifiedCompanion.Digest;Before=$before;Replacement=$replacement}
    }catch{return}
}
# Review-only candidate boot routing: exact six verified bytes and the same
# installed compatible companion must still match. No fallback if the
# journal exists but is malformed/partial, and no dispatch until health.
function Open-CafeCenterV3BootReview([string]$Root,[IO.FileStream]$Handoff,[string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[scriptblock]$Gate){
    $center=$null;$keep=$false
    try{
        $path=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\install.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        $center=[IO.FileStream]::new($path,'Open','ReadWrite','None')
        Assert-CafeCenterRebindV3Locks $Root $Handoff $center
        $file=Join-Path $Root 'github-home-controller-rebind.v3'
        $review=Read-CafeCenterV3Record $Root $file
        if($review.items[0].after -cne $Controller -or (Get-CafeCenterV3Position $Root $review) -cne 'AllNew' -or
           -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){return}
        $keep=$true
        return @{Review=$review;CenterLock=$center;Owner=$Owner;Pair=$Pair;Route=$Route;Controller=$Controller}
    }catch{return}
    finally{if(-not $keep -and $center){$center.Dispose()}}
}
# V4 strict slot review transaction. One additional protected selection and
# one consumed compatibility receipt accompany the six original targets.
# No native activation caller exists. V3 still refuses strict plans.
function Get-CafeCenterV4Targets([string]$Root){
    $area=[IO.Path]::GetDirectoryName($Root)
    return @(Get-CafeCenterRebindV3Targets $Root)+@((Join-Path $area 'ControlCenter\independent-selection.v1'),(Join-Path $area 'ControlCenter\home-auto-compatibility.v2'))
}
function Get-CafeCenterV4Entropy([string]$Root,[string]$Owner,[string]$Kind){
    $area=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter'
    $domain=switch -CaseSensitive ($Kind){'Selection'{'CafeControlCenterIndependentSelection-v1'}; 'Approval'{'CafeControlCenterAutoCompatibility-v2'}; 'Journal'{'CafeHomeControllerRebind-v4'}; default{throw 'Unknown protected record.'}}
    return ,$script:Utf8.GetBytes($domain+'|'+$area.ToUpperInvariant()+'|'+$Owner)
}
function Protect-CafeCenterV4([string]$Root,[string]$Owner,[string]$Kind,$Object){
    return ,([Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json -InputObject $Object -Compress -Depth 12)),(Get-CafeCenterV4Entropy $Root $Owner $Kind),[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Read-CafeCenterV4([string]$Root,[string]$Owner,[string]$Kind,[byte[]]$Sealed){
    $bytes=[Security.Cryptography.ProtectedData]::Unprotect($Sealed,(Get-CafeCenterV4Entropy $Root $Owner $Kind),[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{return (ConvertFrom-Json -InputObject ($script:Utf8.GetString($bytes)))}finally{[Array]::Clear($bytes,0,$bytes.Length)}
}
function Test-CafeCenterV4Fields($Object,[string[]]$Names){
    if($Object -is [Collections.IDictionary]){$fields=@($Object.Keys)}elseif($Object -is [pscustomobject]){$fields=@($Object.PSObject.Properties.Name)}else{return $false}
    if($fields.Count -ne $Names.Count){return $false}
    foreach($field in $fields){if($field -cnotin $Names){return $false}}
    return $true
}
function Get-CafeCenterV4Limit([int]$Index){if($Index -eq 0){return 8MB};if($Index -ge 6){return 64KB};if($Index -ge 4){return 8KB};return 1MB}
function Get-CafeCenterV4ShortcutPath([string]$Root){
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $programs=[Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
    if(-not $local -or -not $programs -or $Root -ine (Join-Path $local 'CafeLauncher\Managed')){return}
    return (Join-Path $programs 'Cafe Control Center.lnk')
}
# Same-byte Home-to-independent proof adoption must not invent a shortcut
# change. Accept equal shortcut digests only for this exact provenance
# transition, re-reading the actual bounded retained proof and slot bytes.
# The prior Home-family proof must already be authenticated and bound by
# the independent owner enrollment producer; this checks preservation, not
# an untrusted JSON proof assertion or a new enrollment.
function Test-CafeCenterV4SameByteAdoption([string]$Root,$Selection){
    $leases=@()
    try{
        $old=$Selection.previous;$a=$Selection.active
        if($old.family -cne 'Home' -or $a.family -cne 'ControlCenter' -or
           $old.version -cnotmatch '\A20[0-9]{2}\.[0-9]{1,2}\.[0-9]{1,2}\.[0-9]+\z' -or
           [version]$old.version -ge [version]$a.version -or $old.source -ceq $a.source -or
           $old.companion -cne $a.companion -or $old.proof -ceq $a.proof -or
           $Selection.previousShortcut -cne $Selection.shortcut){return $false}
        $slot=Join-Path ([IO.Path]::GetDirectoryName($Root)) ('ControlCenter\Slots\'+$a.companion)
        $prior=Join-Path $slot ('HomeBaseline\'+$old.version+'\control-center-proof.jsonl')
        $shortcut=Get-CafeCenterV4ShortcutPath $Root
        if(-not $shortcut){return $false}
        $paths=@((Join-Path $slot 'CafeControlCenter.ps1'),(Join-Path $slot 'control-center-proof.jsonl'),$prior,$shortcut)
        $limits=@(128KB,4MB,4MB,128KB)
        $expected=@($a.companion,$a.proof,$old.proof,$Selection.shortcut)
        for($i=0;$i -lt $paths.Count;$i++){
            & $script:Core {param($p) Assert-CafeManagedPath $p} $paths[$i]
            $leases+=,[IO.FileStream]::new($paths[$i],'Open','Read','Read')
        }
        for($i=0;$i -lt $leases.Count;$i++){
            $h=$leases[$i]
            if($h.Length -lt 1 -or $h.Length -gt $limits[$i]){return $false}
            $bytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $h
            if((Get-CafeCenterV3Digest $bytes) -cne $expected[$i]){return $false}
        }
        return $true
    }catch{return $false}finally{foreach($lease in $leases){$lease.Dispose()}}
}
function Test-CafeCenterV4Selection([string]$Root,$Selection,$Approved,[string]$Owner,[string]$Binding){
    try{
        if(-not(Test-CafeCenterV4Fields $Selection @('schema','scope','owner','mode','verifier','root','active','previous','previousShortcut','high','binding','shortcut','pending')) -or
           $Selection.schema -ne 1 -or $Selection.scope -cne 'CafeControlCenterIndependentSelection' -or $Selection.owner -cne $Owner -or
           $Selection.mode -cne 'Home' -or $Selection.binding -cne $Binding -or $null -ne $Selection.pending -or
           $Selection.verifier -cnotmatch '\A[a-f0-9]{64}\z' -or $Selection.root -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Selection.shortcut -cnotmatch '\A[a-f0-9]{64}\z' -or [version]$Selection.high -lt [version]$Selection.active.version){return $false}
        $a=$Selection.active;$c=$Approved.selectedCompanion
        if(-not(Test-CafeCenterV4Fields $a @('family','version','source','companion','proof')) -or
           $a.family -cne 'ControlCenter' -or $a.version -cne $c.version -or $a.source -cne $c.source -or $a.companion -cne $c.sha256 -or $a.proof -cne $c.proofSha256){return $false}
        if($Selection.previous){
            $old=$Selection.previous
            if(-not(Test-CafeCenterV4Fields $old @('family','version','source','companion','proof')) -or $old.family -cnotin @('Home','ControlCenter') -or
               $old.source -cnotmatch '\A[a-f0-9]{40}\z' -or $old.companion -cnotmatch '\A[a-f0-9]{64}\z' -or $old.proof -cnotmatch '\A[a-f0-9]{64}\z' -or
               [version]$old.version -gt [version]$Selection.high -or $Selection.previousShortcut -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
            if($old.companion -ceq $a.companion){
                if(-not(Test-CafeCenterV4SameByteAdoption $Root $Selection)){return $false}
            }elseif($Selection.previousShortcut -ceq $Selection.shortcut){return $false}
        }elseif($Selection.previousShortcut){return $false}
        return $true
    }catch{return $false}
}
# Independent selection enrollment owns the same pair/Center context.
# Even exact controller recovery must not overwrite a pending enrollment.
function Test-CafeCenterV4IndependentEnrollmentIdle([string]$Root){
    try{
        $marker=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\independent-enrollment.pending.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $marker
        return (-not [IO.File]::Exists($marker) -and -not [IO.Directory]::Exists($marker))
    }catch{return $false}
}
function New-CafeCenterV4Plan([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,[string]$Owner,[string]$Pair,[string]$Route,
    [string]$Previous,$FourTargetPlan,$VerifiedCandidate,$VerifiedCompanion,[scriptblock]$Gate){
    try{
        if(-not(Test-CafeCenterV4IndependentEnrollmentIdle $Root)){return}
        $six=New-CafeCenterV3Plan $Root $Handoff $Center $Owner $Pair $Route $Previous $FourTargetPlan $VerifiedCandidate $VerifiedCompanion $Gate
        if(-not $six -or -not $six.CompatibilityPersistenceRequired){return}
        $paths=Get-CafeCenterV4Targets $Root
        $selectionBytes=Read-CafeCenterV3Bytes $paths[6] 64KB;$approvalBytes=Read-CafeCenterV3Bytes $paths[7] 64KB
        $selectionHash=Get-CafeCenterV3Digest $selectionBytes;$approvalHash=Get-CafeCenterV3Digest $approvalBytes
        $selection=Read-CafeCenterV4 $Root $Owner Selection $selectionBytes
        $approval=Read-CafeCenterV4 $Root $Owner Approval $approvalBytes
        $external=$VerifiedCompanion.Compatibility
        if(-not(Test-CafeCenterV4Fields $approval @('Status','Schema','owner','pair','previousController','binding','capabilities','controllerIdentity','selectedCompanion','selectionSha256','legacyCanonicalSha256','routeSha256')) -or
           $approval.Status -cne 'IndependentControllerCompanionCompatibilityVerifiedHeld' -or $approval.Schema -ne 2 -or
           $approval.owner -cne $Owner -or $approval.pair -cne $Pair -or $approval.previousController -cne $Previous -or
           $approval.binding -cne $six.Before[4] -or $approval.capabilities -cne $six.Capabilities -or $approval.selectionSha256 -cne $selectionHash -or
           $approval.routeSha256 -cne (Get-CafeCenterV3Digest ($script:Utf8.GetBytes($Route))) -or
           $approval.legacyCanonicalSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not(Test-CafeCenterV4Fields $approval.controllerIdentity @('version','source','sha256','proofSha256','inventoryProfile','inventorySha256')) -or
           -not(Test-CafeCenterV4Fields $approval.selectedCompanion @('family','version','source','sha256','proofSha256'))){return}
        foreach($name in @('version','source','sha256','proofSha256','inventoryProfile','inventorySha256')){
            if($approval.controllerIdentity.$name -cne $external.controllerIdentity.$name){return}
        }
        foreach($name in @('family','version','source','sha256','proofSha256')){if($approval.selectedCompanion.$name -cne $external.selectedCompanion.$name){return}}
        if($VerifiedCompanion.CompatibilityReceiptSha256 -cne $approvalHash -or $VerifiedCompanion.SelectionReceiptSha256 -cne $selectionHash -or
           -not(Test-CafeCenterV4Selection $Root $selection $approval $Owner $six.Before[4])){return}
        $legacy=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\CafeControlCenter.ps1'
        if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $legacy 128KB)) -cne $approval.legacyCanonicalSha256){return}
        # Same companion selection, same capabilities; change only binding.
        # The separate exact candidate approval is consumed, not repinned
        # into another controller's consent.
        $selection.binding=Get-CafeCenterV3Digest $six.Replacement[4]
        $selected=Protect-CafeCenterV4 $Root $Owner Selection $selection
        $approval.Status='ConsumedControllerCompanionCompatibility'
        $approval|Add-Member NoteProperty resultBinding $selection.binding
        $approval|Add-Member NoteProperty resultSelection (Get-CafeCenterV3Digest $selected)
        $consumed=Protect-CafeCenterV4 $Root $Owner Approval $approval
        $before=@($six.Before)+@($selectionHash,$approvalHash)
        $after=@($six.Replacement);$after+=,([byte[]]$selected);$after+=,([byte[]]$consumed)
        return @{Status='StrictV4ReviewPlanOnly';Owner=$Owner;Pair=$Pair;Route=$Route;Capabilities=$six.Capabilities;
            Compatibility=@{legacy=$approval.legacyCanonicalSha256;controller=$approval.controllerIdentity;companion=$approval.selectedCompanion};Before=$before;Replacement=$after}
    }catch{return}
}
function Read-CafeCenterV4Journal([string]$Root,[string]$Owner,[string]$Path){
    $r=Read-CafeCenterV4 $Root $Owner Journal (Read-CafeCenterV3Bytes $Path 15MB)
    if(-not(Test-CafeCenterV4Fields $r @('schema','id','owner','pair','route','capabilities','compatibility','items')) -or
       $r.schema -ne 4 -or $r.id -cnotmatch '\A[a-f0-9]{32}\z' -or $r.owner -cne $Owner -or
       $r.pair -cnotmatch '\A[a-f0-9]{64}\z' -or -not $r.route -or $r.route.Length -gt 128KB -or
       $r.capabilities -cne 'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate' -or @($r.items).Count -ne 8){throw 'Invalid strict controller journal.'}
    $c=$r.compatibility
    $native=$c.PSObject.Properties['nativeClaim']
    if($native -and $native.Value -cnotmatch '\A[a-f0-9]{32}\z'){throw 'Invalid strict native claim identity.'}
    $fields=if($native){@('legacy','controller','companion','nativeClaim')}else{@('legacy','controller','companion')}
    if(-not(Test-CafeCenterV4Fields $c $fields) -or $c.legacy -cnotmatch '\A[a-f0-9]{64}\z' -or
       -not(Test-CafeCenterV4Fields $c.controller @('version','source','sha256','proofSha256','inventoryProfile','inventorySha256')) -or
       -not(Test-CafeCenterV4Fields $c.companion @('family','version','source','sha256','proofSha256')) -or
       $c.controller.sha256 -cne $r.items[0].after -or $c.controller.inventoryProfile -cne 'Auto49' -or $c.controller.inventorySha256 -cne (Get-CafeCenterReviewedInventoryDigest Auto49) -or
       $c.companion.family -cne 'ControlCenter'){throw 'Invalid strict compatibility journal.'}
    foreach($identity in @($c.controller,$c.companion)){
        if($identity.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
           $identity.source -cnotmatch '\A[a-f0-9]{40}\z' -or $identity.sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $identity.proofSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid exact journal identity.'}
    }
    for($i=0;$i -lt 8;$i++){
        $item=$r.items[$i]
        if(-not(Test-CafeCenterV4Fields $item @('before','after','old')) -or $item.before -cnotmatch '\A[a-f0-9]{64}\z' -or $item.after -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unexpected strict journal target.'}
        $bytes=[Convert]::FromBase64String($item.old)
        if($bytes.Length -lt 1 -or $bytes.Length -gt (Get-CafeCenterV4Limit $i) -or (Get-CafeCenterV3Digest $bytes) -cne $item.before){throw 'Strict rollback bytes changed.'}
    }
    return $r
}
function Get-CafeCenterV4Position([string]$Root,$Review){
    $paths=Get-CafeCenterV4Targets $Root;$old=0;$new=0
    for($i=0;$i -lt 8;$i++){
        $hash=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $paths[$i] (Get-CafeCenterV4Limit $i))
        if($hash -ceq $Review.items[$i].before){$old++}elseif($hash -ceq $Review.items[$i].after){$new++}else{return 'Unknown'}
    }
    if($old -eq 8){return 'AllOld'};if($new -eq 8){return 'AllNew'};return 'MixedKnown'
}
function Test-CafeCenterV4Gate([string]$Root,$Review,[string]$Owner,[string]$Pair,[string]$Route,[scriptblock]$Gate,[switch]$Restore){
    try{
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or $Review.owner -cne $Owner -or $Review.pair -cne $Pair -or $Review.route -cne $Route){return $false}
        if(-not(Test-CafeCenterV4IndependentEnrollmentIdle $Root)){return $false}
        $area=[IO.Path]::GetDirectoryName($Root);$c=$Review.compatibility
        $revoke=Join-Path $area 'HomeRemote\UnpairPending'
        & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $revoke
        if([IO.File]::Exists($revoke) -or (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path $area 'HomeRemote\Device.json') 64KB)) -cne $Pair -or
           (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path $area 'ControlCenter\CafeControlCenter.ps1') 128KB)) -cne $c.legacy){return $false}
        # Never require candidate-only proof to restore exact old known
        # bytes. Neither unknown target data nor changed legacy/pair/route
        # permits restore; slot and proof files are never rewritten.
        if($Restore){return $true}
        $slot=Join-Path $area ('ControlCenter\Slots\'+$c.companion.sha256)
        $candidateProof=Join-Path $Root ('controller-maintenance-review\'+$c.controller.version+'\controller-proof.jsonl')
        return ((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path $slot 'CafeControlCenter.ps1') 128KB)) -ceq $c.companion.sha256 -and
            (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path $slot 'control-center-proof.jsonl') 4MB)) -ceq $c.companion.proofSha256 -and
            (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $candidateProof 4MB)) -ceq $c.controller.proofSha256)
    }catch{return $false}
}
function Test-CafeCenterV4Records([string]$Root,$Review,[byte[]]$NewSelection,[byte[]]$NewApproval){
    try{
        $owner=$Review.owner;$compat=$Review.compatibility
        $oldSelection=Read-CafeCenterV4 $Root $owner Selection ([Convert]::FromBase64String($Review.items[6].old))
        $oldApproval=Read-CafeCenterV4 $Root $owner Approval ([Convert]::FromBase64String($Review.items[7].old))
        $newSelectionValue=Read-CafeCenterV4 $Root $owner Selection $NewSelection
        $newApprovalValue=Read-CafeCenterV4 $Root $owner Approval $NewApproval
        if(-not(Test-CafeCenterV4Fields $oldApproval @('Status','Schema','owner','pair','previousController','binding','capabilities','controllerIdentity','selectedCompanion','selectionSha256','legacyCanonicalSha256','routeSha256')) -or
           $oldApproval.Status -cne 'IndependentControllerCompanionCompatibilityVerifiedHeld' -or $oldApproval.Schema -ne 2 -or
           $oldApproval.owner -cne $owner -or $oldApproval.pair -cne $Review.pair -or $oldApproval.previousController -cne $Review.items[0].before -or
           $oldApproval.binding -cne $Review.items[4].before -or $oldApproval.capabilities -cne $Review.capabilities -or
           $oldApproval.routeSha256 -cne (Get-CafeCenterV3Digest ($script:Utf8.GetBytes($Review.route))) -or
           $oldApproval.legacyCanonicalSha256 -cne $compat.legacy -or $oldApproval.selectionSha256 -cne $Review.items[6].before -or
           (Get-CafeCenterV3Digest $NewSelection) -cne $Review.items[6].after -or (Get-CafeCenterV3Digest $NewApproval) -cne $Review.items[7].after -or
           -not(Test-CafeCenterV4Selection $Root $oldSelection $oldApproval $owner $Review.items[4].before) -or
           -not(Test-CafeCenterV4Selection $Root $newSelectionValue $oldApproval $owner $Review.items[4].after)){return $false}
        foreach($name in @('version','source','sha256','proofSha256','inventoryProfile','inventorySha256')){if($oldApproval.controllerIdentity.$name -cne $compat.controller.$name){return $false}}
        foreach($name in @('family','version','source','sha256','proofSha256')){if($oldApproval.selectedCompanion.$name -cne $compat.companion.$name){return $false}}
        # Compare the entire exact old record transformed only as allowed;
        # no stale selection, mutable permissions, or additional fields.
        $oldSelection.binding=$Review.items[4].after
        $oldApproval.Status='ConsumedControllerCompanionCompatibility'
        $oldApproval|Add-Member NoteProperty resultBinding $Review.items[4].after
        $oldApproval|Add-Member NoteProperty resultSelection $Review.items[6].after
        return ((ConvertTo-Json $oldSelection -Depth 12 -Compress) -ceq (ConvertTo-Json $newSelectionValue -Depth 12 -Compress) -and
            (ConvertTo-Json $oldApproval -Depth 12 -Compress) -ceq (ConvertTo-Json $newApprovalValue -Depth 12 -Compress))
    }catch{return $false}
}
function Stage-CafeCenterV4Review([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,$Plan,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        if($Plan.Status -cne 'StrictV4ReviewPlanOnly' -or @($Plan.Before).Count -ne 8 -or @($Plan.Replacement).Count -ne 8){return 'V4PlanNotVerified'}
        $journal=Join-Path $Root 'github-home-controller-rebind.v4';$marker=Join-Path $Root 'github-home-handoff.pending'
        foreach($path in @($journal,$marker,(Join-Path $Root 'github-home-controller-rebind.v2'),(Join-Path $Root 'github-home-controller-rebind.v3'))){
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $path
            if([IO.File]::Exists($path)){return 'V4RecoveryRequired'}
        }
        $paths=Get-CafeCenterV4Targets $Root;$items=@()
        for($i=0;$i -lt 8;$i++){
            $limit=Get-CafeCenterV4Limit $i;$old=Read-CafeCenterV3Bytes $paths[$i] $limit;$new=[byte[]]$Plan.Replacement[$i]
            $before=Get-CafeCenterV3Digest $old;$after=Get-CafeCenterV3Digest $new
            if($new.Length -lt 1 -or $new.Length -gt $limit -or $before -cne $Plan.Before[$i] -or $before -ceq $after){return 'V4PlanNotVerified'}
            $items+=,@{old=[Convert]::ToBase64String($old);before=$before;after=$after}
        }
        $r=[ordered]@{schema=4;id=[guid]::NewGuid().ToString('N');owner=$Plan.Owner;pair=$Plan.Pair;route=$Plan.Route;capabilities=$Plan.Capabilities;compatibility=$Plan.Compatibility;items=$items}
        if(-not(Test-CafeCenterV4Records $Root $r ([byte[]]$Plan.Replacement[6]) ([byte[]]$Plan.Replacement[7]))){return 'V4PlanNotVerified'}
        if(-not(Test-CafeCenterV4Gate $Root $r $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V4Deferred'}
        Write-CafeCenterV3File $journal (Protect-CafeCenterV4 $Root $Plan.Owner Journal $r)
        $r=Read-CafeCenterV4Journal $Root $Plan.Owner $journal
        Write-CafeCenterV3File $marker ($script:Utf8.GetBytes('controller-rebind-v4:'+$r.id))
        for($i=0;$i -lt 8;$i++){
            if(-not(Test-CafeCenterV4Gate $Root $r $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V4RecoveryRequired'}
            Write-CafeCenterV3File $paths[$i] ([byte[]]$Plan.Replacement[$i]) $r.items[$i].before
        }
        if((Get-CafeCenterV4Position $Root $r) -cne 'AllNew' -or -not(Test-CafeCenterV4Gate $Root $r $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V4RecoveryRequired'}
        # Keep pending marker until the candidate-specific boot adapter
        # receives the one-use claim and actual health authority. Review
        # fixtures only call the explicit Verify/Confirm source below.
        return 'V4StagedAwaitingVerifiedTrial'
    }catch{return 'V4RecoveryRequired'}
}
# Native one-use core (private). Only a future verified native caller may
# enter this after the actual parked helper and compatibility preflight.
# Fixture calls it with disposable DPAPI claim/receipt and both real locks.
function Invoke-CafeCenterV4ClaimedStage([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,$Plan,[string]$ClaimId,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        if($Plan.Status -cne 'StrictV4ReviewPlanOnly' -or @($Plan.Before).Count -ne 8 -or @($Plan.Replacement).Count -ne 8 -or
           $ClaimId -cnotmatch '\A[a-f0-9]{32}\z'){return 'V4NativeClaimRejected'}
        $identity=$Plan.Compatibility.controller;$paths=Get-CafeCenterV4Targets $Root
        if((Get-CafeCenterV3Digest ([byte[]]$Plan.Replacement[0])) -cne $identity.sha256){return 'V4NativeClaimRejected'}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4')){
            $barrier=Join-Path $Root $leaf
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $barrier
            if([IO.File]::Exists($barrier) -or [IO.Directory]::Exists($barrier)){return 'V4RecoveryRequired'}
        }
        for($i=0;$i -lt 8;$i++){
            if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $paths[$i] (Get-CafeCenterV4Limit $i))) -cne $Plan.Before[$i]){return 'V4NativeClaimRejected'}
        }
        $pre=@{owner=$Plan.Owner;pair=$Plan.Pair;route=$Plan.Route;compatibility=$Plan.Compatibility}
        if(-not(Test-CafeCenterV4Gate $Root $pre $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V4NativeClaimRejected'}
        $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoState.psm1') -DisableNameChecking -PassThru
        $used=& $state {
            param($r,$h,$id,$o,$p,$prev,$route,$v,$s,$d)
            Use-CafeControllerAutoClaimForStage $r $h $id $o $p $prev $route $v $s $d
        } $Root $Handoff $ClaimId $Plan.Owner $Plan.Pair $Plan.Before[0] $Plan.Route $identity.version $identity.source $identity.sha256
        if($used -isnot [bool] -or -not $used){return 'V4NativeClaimRejected'}
        # The authenticated StageUsed receipt is durable. From here on,
        # either this exact journal completes or recovery remains required;
        # never consume/retry the same claim or an ordinary Quit.
        $Plan.Compatibility.nativeClaim=$ClaimId
        $result=Stage-CafeCenterV4Review $Root $Handoff $Center $Plan $Gate
        if($result -cne 'V4StagedAwaitingVerifiedTrial'){return 'V4NativeClaimConsumedRecoveryRequired'}
        return $result
    }catch{return 'V4NativeStageNotVerified'}
}
function Test-CafeCenterV4BootReview([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,[string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $r=Read-CafeCenterV4Journal $Root $Owner (Join-Path $Root 'github-home-controller-rebind.v4')
        if($r.items[0].after -cne $Controller -or (Get-CafeCenterV4Position $Root $r) -cne 'AllNew' -or
           $script:Utf8.GetString((Read-CafeCenterV3Bytes (Join-Path $Root 'github-home-handoff.pending') 128)) -cne ('controller-rebind-v4:'+$r.id) -or
           -not(Test-CafeCenterV4Gate $Root $r $Owner $Pair $Route $Gate)){return}
        $paths=Get-CafeCenterV4Targets $Root
        if(-not(Test-CafeCenterV4Records $Root $r (Read-CafeCenterV3Bytes $paths[6] 64KB) (Read-CafeCenterV3Bytes $paths[7] 64KB))){return}
        return $r
    }catch{return}
}
function Confirm-CafeCenterV4Review([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,[string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[scriptblock]$FreshHealthGate){
    try{
        $r=Test-CafeCenterV4BootReview $Root $Handoff $Center $Owner $Pair $Route $Controller $FreshHealthGate
        if(-not $r){return 'V4RecoveryRequired'}
        # Health authority is mocked in source tests; actual native adapter
        # and one-use claim still required before calling this function.
        $archive=Join-Path $Root ('github-home-controller-rebind-history-'+$Controller+'.v4')
        & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $archive
        if([IO.File]::Exists($archive)){return 'V4RecoveryRequired'}
        # Move archive first; pending marker remains on interruption, so
        # neither legacy nor future normal startup can assume confirmation.
        [IO.File]::Move((Join-Path $Root 'github-home-controller-rebind.v4'),$archive)
        [IO.File]::Delete((Join-Path $Root 'github-home-handoff.pending'))
        return 'V4ControllerConfirmedReviewOnly'
    }catch{return 'V4RecoveryRequired'}
}
function Restore-CafeCenterV4Review([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,[string]$Owner,[string]$Pair,[string]$Route,[string]$Previous,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $journal=Join-Path $Root 'github-home-controller-rebind.v4';$marker=Join-Path $Root 'github-home-handoff.pending'
        $r=Read-CafeCenterV4Journal $Root $Owner $journal
        if($r.items[0].before -cne $Previous -or (Get-CafeCenterV4Position $Root $r) -ceq 'Unknown' -or -not(Test-CafeCenterV4Gate $Root $r $Owner $Pair $Route $Gate -Restore)){return 'V4RecoveryRequired'}
        $expected='controller-rebind-v4:'+$r.id
        if([IO.File]::Exists($marker)){if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne $expected){return 'V4RecoveryRequired'}}else{Write-CafeCenterV3File $marker ($script:Utf8.GetBytes($expected))}
        $paths=Get-CafeCenterV4Targets $Root
        for($i=7;$i -ge 0;$i--){
            if(-not(Test-CafeCenterV4Gate $Root $r $Owner $Pair $Route $Gate -Restore)){return 'V4RecoveryRequired'}
            $hash=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $paths[$i] (Get-CafeCenterV4Limit $i))
            if($hash -ceq $r.items[$i].before){continue}
            if($hash -cne $r.items[$i].after){return 'V4RecoveryRequired'}
            Write-CafeCenterV3File $paths[$i] ([Convert]::FromBase64String($r.items[$i].old)) $hash
        }
        if((Get-CafeCenterV4Position $Root $r) -cne 'AllOld' -or -not(Test-CafeCenterV4Gate $Root $r $Owner $Pair $Route $Gate -Restore)){return 'V4RecoveryRequired'}
        $archive=Join-Path $Root ('github-home-controller-restored-'+$r.items[0].after+'.v4')
        & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $archive
        if([IO.File]::Exists($archive)){return 'V4RecoveryRequired'}
        [IO.File]::Move($journal,$archive);[IO.File]::Delete($marker)
        return 'V4PreviousControllerRestoredReviewOnly'
    }catch{return 'V4RecoveryRequired'}
}
# Exact archive/marker interruption recovery, review-only; never replay a
# launch or infer fresh health from an archive. Actual adapter must present
# the separate one-use claim and authenticated fresh candidate/old witness.
function Complete-CafeCenterV4InterruptedArchive([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,[string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[string]$Candidate,[scriptblock]$FreshHealthGate,[switch]$Restored){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        if($Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Candidate -cnotmatch '\A[a-f0-9]{64}\z'){return 'V4RecoveryRequired'}
        $journal=Join-Path $Root 'github-home-controller-rebind.v4';$marker=Join-Path $Root 'github-home-handoff.pending'
        if([IO.File]::Exists($journal) -or -not [IO.File]::Exists($marker)){return 'V4RecoveryRequired'}
        $archive=Join-Path $Root $(if($Restored){'github-home-controller-restored-'+$Candidate+'.v4'}else{'github-home-controller-rebind-history-'+$Candidate+'.v4'})
        $r=Read-CafeCenterV4Journal $Root $Owner $archive
        if($r.items[0].after -cne $Candidate -or $script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne ('controller-rebind-v4:'+$r.id)){return 'V4RecoveryRequired'}
        if($Restored){
            if($r.items[0].before -cne $Controller -or (Get-CafeCenterV4Position $Root $r) -cne 'AllOld' -or -not(Test-CafeCenterV4Gate $Root $r $Owner $Pair $Route $FreshHealthGate -Restore)){return 'V4RecoveryRequired'}
        }else{
            if($Controller -cne $Candidate -or (Get-CafeCenterV4Position $Root $r) -cne 'AllNew' -or -not(Test-CafeCenterV4Gate $Root $r $Owner $Pair $Route $FreshHealthGate)){return 'V4RecoveryRequired'}
            $targets=Get-CafeCenterV4Targets $Root
            if(-not(Test-CafeCenterV4Records $Root $r (Read-CafeCenterV3Bytes $targets[6] 64KB) (Read-CafeCenterV3Bytes $targets[7] 64KB))){return 'V4RecoveryRequired'}
        }
        [IO.File]::Delete($marker)
        return 'V4ExactArchiveFinalizedReviewOnly'
    }catch{return 'V4RecoveryRequired'}
}
Export-ModuleMember -Function @()