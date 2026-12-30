#Requires -Version 5.1
# Fixed native read-only resource adapter. Never launch this loose script.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';$WarningPreference='SilentlyContinue'
if($args.Count){exit 64}
function Get-StarterPreservationDeferredStage($Value,[bool]$Final){
    # Closed diagnostic only. Never return arbitrary strings, arrays, exception
    # text, hashes, identities, paths or backend response details.
    $phase=if($Final){'Final'}else{'Local'}
    $known=@('NativeBootUnavailableNoAuthority','NativeOwnerUnavailableNoAuthority','NativeBootChangedNoAuthority','NativeFenceUnavailableNoAuthority','NativeControllerChangedNoAuthority','NativeQuiescenceUnavailableNoAuthority','NativeEvidenceUnavailableNoAuthority','NoAuthority','InventoryRefused','PublicEvidenceRefused','ProtectedEvidenceRefused','EvidenceChanged','EvidenceUnavailable','BackendObservationUnavailableNoAuthority','NativeQuiescenceSeedRejected','NativeQuiescenceAgentGateUnavailable','NativeQuiescenceRecoveryMarkerGateRefused','NativeQuiescenceBrokerGateRefused','NativeQuiescenceTaskPresent','NativeQuiescenceTaskUnknown','NativeQuiescenceMigrationGateRefused')
    $category=if($Value -is [string] -and $Value -cin $known){$Value}else{'Unknown'}
    return ('StarterPreservationDeferredNoAuthority:'+$phase+$category)
}
function Test-StarterPreservationDeferredStage($Value){
    return ($Value -is [string] -and $Value -cin @('StarterPreservationDeferredNoAuthority:OldStatus','StarterPreservationDeferredNoAuthority:HeldBoot','StarterPreservationDeferredNoAuthority:ConsentDeclined','StarterPreservationDeferredNoAuthority:ConsentMalformed','StarterPreservationDeferredNoAuthority:LocalNativeBootUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:LocalNativeOwnerUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:LocalNativeBootChangedNoAuthority','StarterPreservationDeferredNoAuthority:LocalNativeFenceUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:LocalNativeControllerChangedNoAuthority','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:LocalNativeEvidenceUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:LocalNoAuthority','StarterPreservationDeferredNoAuthority:LocalInventoryRefused','StarterPreservationDeferredNoAuthority:LocalPublicEvidenceRefused','StarterPreservationDeferredNoAuthority:LocalProtectedEvidenceRefused','StarterPreservationDeferredNoAuthority:LocalEvidenceChanged','StarterPreservationDeferredNoAuthority:LocalEvidenceUnavailable','StarterPreservationDeferredNoAuthority:LocalBackendObservationUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeBootUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeOwnerUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeBootChangedNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeFenceUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeControllerChangedNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:FinalNativeEvidenceUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:FinalNoAuthority','StarterPreservationDeferredNoAuthority:FinalInventoryRefused','StarterPreservationDeferredNoAuthority:FinalPublicEvidenceRefused','StarterPreservationDeferredNoAuthority:FinalProtectedEvidenceRefused','StarterPreservationDeferredNoAuthority:FinalEvidenceChanged','StarterPreservationDeferredNoAuthority:FinalEvidenceUnavailable','StarterPreservationDeferredNoAuthority:FinalBackendObservationUnavailableNoAuthority','StarterPreservationDeferredNoAuthority:LocalUnknown','StarterPreservationDeferredNoAuthority:FinalUnknown','StarterPreservationDeferredNoAuthority:OldStatusHomeStatusUnavailable','StarterPreservationDeferredNoAuthority:OldStatusHomeRecoveryRequired','StarterPreservationDeferredNoAuthority:OldStatusHomeRouteChanged','StarterPreservationDeferredNoAuthority:OldStatusHomeStateChanged','StarterPreservationDeferredNoAuthority:OldStatusVersionMismatch','StarterPreservationDeferredNoAuthority:HeldBootNotAuthorized','StarterPreservationDeferredNoAuthority:HeldBootRecoveryRequired','StarterPreservationDeferredNoAuthority:HeldBootNoGitHubEnrollment','StarterPreservationDeferredNoAuthority:HeldBootStartupRouteChanged','StarterPreservationDeferredNoAuthority:HeldBootRuntimeNotVerified','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceSeedRejected','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceAgentGateUnavailable','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceRecoveryMarkerGateRefused','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceBrokerGateRefused','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceTaskPresent','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceTaskUnknown','StarterPreservationDeferredNoAuthority:LocalNativeQuiescenceMigrationGateRefused','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceSeedRejected','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceAgentGateUnavailable','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceRecoveryMarkerGateRefused','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceBrokerGateRefused','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceTaskPresent','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceTaskUnknown','StarterPreservationDeferredNoAuthority:FinalNativeQuiescenceMigrationGateRefused'))
}
function Get-StarterPreservationAdmissionStage([string]$Gate,$Value){
    $reason='OldStatus'
    if($Gate -ceq 'OldStatus'){
        if($Value -is [string] -and $Value -cin @('HomeStatusUnavailable','HomeRecoveryRequired','HomeRouteChanged','HomeStateChanged','VersionMismatch')){$reason+=$Value}
    }elseif($Gate -ceq 'HeldBoot'){
        $reason='HeldBoot'
        if($Value -is [string] -and $Value -cin @('NotAuthorized','RecoveryRequired','NoGitHubEnrollment','StartupRouteChanged','RuntimeNotVerified')){$reason+=$Value}
    }
    return ('StarterPreservationDeferredNoAuthority:'+$reason)
}
function Invoke-StarterPreservationObservationSequence($Boot,[scriptblock]$Observe,[scriptblock]$Confirm){
    # Internal exact fixed observer wiring only. No caller-supplied argv,
    # interactive command, mutation or permission is admitted by this helper.
    $first=& $Observe $Boot $false
    if($first -isnot [string] -or $first -cne 'LocalNativeEvidenceVerifiedNoAuthority'){return (Get-StarterPreservationDeferredStage $first $false)}
    $approved=& $Confirm
    if($approved -isnot [bool]){return 'StarterPreservationDeferredNoAuthority:ConsentMalformed'}
    if(-not $approved){return 'StarterPreservationDeferredNoAuthority:ConsentDeclined'}
    $final=& $Observe $Boot $true
    if($final -is [string] -and $final -ceq 'StarterPreservationPreflightOnly'){return $final}
    return (Get-StarterPreservationDeferredStage $final $true)
}
function Invoke-StarterPreservationObserver {
    $leases=[Collections.Generic.List[IO.FileStream]]::new();$boot=$null
    try{
        $actor=[Security.Principal.WindowsIdentity]::GetCurrent();$process=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not $actor.IsAuthenticated -or $actor.IsSystem -or $process.SessionId -eq 0 -or
               ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'StarterPreservationRefusedNoAuthority'}
            $owner=$actor.User.Value
        }finally{$actor.Dispose();$process.Dispose()}
        $bundle=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'StarterPreservationRefusedNoAuthority'}
        $area=Join-Path $local 'CafeLauncher';$entry=Join-Path $area 'Managed\entry\CafeManagedUpdateHost.exe'
        $controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
        $source='555e0cb0227683f16892f19279eb5c94f964e2f0'
        $trust=Import-Module (Join-Path $bundle 'launcher/managed/CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
        $proof=Import-Module (Join-Path $bundle 'home-remote/managed/CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
        $signIn=Import-Module (Join-Path $bundle 'home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
        $review=Import-Module (Join-Path $bundle 'home-remote/managed/CafeStarterPreservationPreflightReview.psm1') -PassThru -DisableNameChecking
        $verifier=Join-Path $area 'GitHubTrust\Home\gh.exe';$trustedRoot=Join-Path $area 'GitHubTrust\Home\trusted-root.jsonl'
        $controllerProof=Join-Path $bundle 'proof/HomeController266/controller-proof.jsonl'
        function Hold-Exact([string]$Path,[string]$Name,[int]$Limit,[string]$Hash){
            $h=& $trust {param($p,$n,$l,$d,$rows) Hold-CafeAttestedInput $p $n $l $d $rows} $Path $Name $Limit $Hash $leases
            # Existing identity helper asserts single-link regular image/proof.
            if(-not [CafeBootstrapIdentity]::SingleRegular($h.SafeFileHandle)){throw 'Held verifier input refused.'}
            return $h
        }
        $null=& $proof {param($p) ,(Read-Artifact $p 8MB)} $entry
        $null=Hold-Exact $verifier 'gh.exe' 128MB '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
        $null=Hold-Exact $trustedRoot 'trusted-root.jsonl' 2MB '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
        $null=Hold-Exact $controllerProof 'controller-proof.jsonl' 4MB '2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1'
        $held=Hold-Exact $entry 'CafeManagedUpdateHost.exe' 8MB $controller
        if($held.Length -ne 1005568){return 'StarterPreservationRefusedNoAuthority'}
        $sig=Get-AuthenticodeSignature -LiteralPath $verifier
        if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){return 'StarterPreservationRefusedNoAuthority'}
        $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';sourceRef='refs/tags/cafe-github-home-v2026.12.26.6';sourceSha=$source;signerSha=$source}
        $valid=& $trust {param($v,$r,$e,$b,$p,$scratch) Invoke-CafeAttestationVerifier $v (Get-CafeAttestationArguments $p $e $r $b) $scratch} $verifier $trustedRoot $entry $controllerProof $policy $bundle
        if($valid -isnot [bool] -or -not $valid){return 'StarterPreservationRefusedNoAuthority'}
        # Optional old native status is corroboration, not boot authority. The
        # exact admitted source is used without a Center binding or mutation.
        . (Join-Path $bundle 'launcher/control-center/CafeControlCenterHomeStatusConsumerReview.ps1')
        . (Join-Path $bundle 'launcher/control-center/CafeControlCenterHomeStatusTransportReview.ps1')
        function Get-CafeCenterExactDigest([IO.FileStream]$h,[int]$max){& $review {param($f,$m) Get-CafeDormantEvidenceHash $f 1 $m} $h $max}
        $status=Read-CafeCenterFixedHomeStatusProcess $held $controller
        $old=ConvertFrom-CafeCenterHomeStatusReceipt $status $controller
        $oldSource=if($old){& $review {param($v) Get-CafeDormantReviewedHomeSource $v} $old.Version}
        if(-not $old -or $old.Status -cne 'HomeRuntimeVerified' -or $oldSource -isnot [string]){
            $oldCategory=if($old -and $old.Status -ceq 'HomeRuntimeVerified'){'VersionMismatch'}elseif($old){$old.Status}else{$null}
            return (Get-StarterPreservationAdmissionStage 'OldStatus' $oldCategory)
        }
        # Do not create a handoff lock or recovery state. An active old tray
        # holding the handoff is a refusal, never stopped by this host.
        $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $owner -AuthenticatedControllerSha256 $controller -InspectOnly -ExistingHandoffOnly
        if($boot -is [string] -or -not (& $review {param($b) Test-CafeDormantReviewedHomeBoot $b} $boot) -or
           $boot.Slot.Version -cne $old.Version -or $boot.Slot.SourceSha -cne $oldSource -or $boot.Slot.LauncherSha256 -cne $old.LauncherDigest){return (Get-StarterPreservationAdmissionStage 'HeldBoot' $boot)}
        $observe={param($b,[bool]$read) & $review {param($boot,$read) Invoke-CafeDormantPreservationOwnerPreflight $boot -ReadBackend:$read} $b $read}.GetNewClosure()
        $confirm={
            Add-Type -AssemblyName System.Windows.Forms
            $answer=[Windows.Forms.MessageBox]::Show('Verify the retained unfinished Home Starter and its current private registration without removing, enabling, changing, or updating any component? This is a read-only inspection, not permission to replace the Controller.','Cafe Starter preservation',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
            return ($answer -eq [Windows.Forms.DialogResult]::Yes)
        }
        return (Invoke-StarterPreservationObservationSequence $boot $observe $confirm)
    }catch{return 'StarterPreservationRefusedNoAuthority'}
    finally{
        if($boot -and $boot -isnot [string]){$boot.Dispose()};foreach($h in $leases){$h.Dispose()}
    }
}
$result=Invoke-StarterPreservationObserver
if($result -ceq 'StarterPreservationPreflightOnly'){[Console]::WriteLine($result);exit 0}
if(Test-StarterPreservationDeferredStage $result){[Console]::WriteLine($result);exit 71}
[Console]::WriteLine('StarterPreservationRefusedNoAuthority');exit 72
