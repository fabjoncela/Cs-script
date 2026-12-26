#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue'
# Native owner26.5 fixed resource adapter; never launch this loose script.
if($args.Count){exit 64}
$bundleRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$centerSource=Join-Path $bundleRoot 'launcher/control-center'
$install=Import-Module (Join-Path $centerSource 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$proof=Import-Module (Join-Path $centerSource 'CafeControlCenterIndependentProof.psm1') -PassThru -DisableNameChecking
$runtimeVerifier=Import-Module (Join-Path $bundleRoot 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$observation=Import-Module (Join-Path $centerSource 'CafeCenterOwner26_5NativeObservationReview.psm1') -PassThru -DisableNameChecking
. (Join-Path $centerSource 'CafeControlCenterHomeStatusConsumerReview.ps1')
. (Join-Path $centerSource 'CafeControlCenterHomeStatusTransportReview.ps1')
$Home265ControllerProofPath=Join-Path $bundleRoot 'proof/HomeController265/controller-proof.jsonl'
$LegacyHome17ProofPath=Join-Path $bundleRoot 'proof/Home17/control-center-proof.jsonl'
$SelectedHome19ProofPath=Join-Path $bundleRoot 'proof/Home19/control-center-proof.jsonl'
$Independent20ProofPath=Join-Path $bundleRoot 'proof/Independent20/control-center-proof.jsonl'
$ApprovedControllerSha256='313daeea84e1cdadc2ffc76fb8bd6632bb0896153869dd349ef17b20246a6d0f'
$ApprovedControllerProofSha256='0f913aa32c977e8e2d1b90f7ca11c0543d01842268bc3ce77323428146f3a7dd'
function Invoke-Owner265Preflight {
$trustModule=& $install {$script:Trust}
$utf=[Text.UTF8Encoding]::new($false,$true)
$repo='fabjoncela/Cs-script'
$legacy=[ordered]@{family='Home';version='2026.12.24.17';source='e1b31205b7c4f3648d8d0b21d524a42f2368a692';companion='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103';proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa'}
$old=[ordered]@{family='Home';version='2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'}
$new=[ordered]@{family='ControlCenter';version='2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';companion=$old.companion;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'}
$controllerVersion='2026.12.26.5';$controllerSource='5ae421f16225de9492b42e6a99bf45e3990c3bf6'
$runtimeVersion='2026.12.26.2';$runtimeSource='27cc506015b2625515b95ec8c9daf097b43bb4f7'
$verifierPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$legacyInventoryPin='782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25'
$paths=& $install {Assert-CenterCurrentUser}
$root=$paths.Root;$center=Join-Path $root 'ControlCenter';$managed=Join-Path $root 'Managed'
$stage='InitialOwner';$desktopLock=$null;$leases=[Collections.Generic.List[IO.FileStream]]::new();$owned=$null;$bound=$null;$handoff=$null;$activity=$null;$centerLock=$null;$actor=$null
function DigestBytes([byte[]]$Bytes){
    $h=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
}
function DigestHeld([IO.FileStream]$Stream){
    $Stream.Position=0;$h=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($h.ComputeHash($Stream)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose();$Stream.Position=0}
}
function Hold-Exact([string]$Path,[string]$Name,[int]$Limit,[string]$Hash){
    & $trustModule {param($p,$n,$l,$h,$holds) Hold-CafeAttestedInput $p $n $l $h $holds} $Path $Name $Limit $Hash $leases
}
function Hold-Local([string]$Path,[int]$Max){
    & $install {param($p) Assert-CenterInstallPath $p $false} $Path
    $file=[IO.FileStream]::new($Path,'Open','Read','Read');$leases.Add($file)
    if($file.Length -lt 1 -or $file.Length -gt $Max){throw 'Local exact input length rejected.'}
    return $file
}
function Check-Hash([IO.FileStream]$File,[string]$Expected){if((DigestHeld $File) -cne $Expected){throw 'Exact local authority changed.'}}
function Read-CommitSnapshot{
    & $install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $root
}
function Get-LegacyInventory([IO.FileStream]$ControllerFile){
    # Reflection-only; strict exact known resource names, no count fallback.
    $ControllerFile.Position=0;$bytes=[byte[]]::new([int]$ControllerFile.Length)
    for($n=0;$n -lt $bytes.Length;$n+=$got){$got=$ControllerFile.Read($bytes,$n,$bytes.Length-$n);if($got -lt 1){throw 'Truncated held controller.'}}
    $ControllerFile.Position=0
    $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($bytes)
    $names=[string[]]$assembly.GetManifestResourceNames()
    [Array]::Sort($names,[StringComparer]::Ordinal)
    $digest=DigestBytes ($utf.GetBytes(($names -join [char]10)+[char]10))
    if($names.Count -ne 41 -or $digest -cne $legacyInventoryPin){throw 'Unreviewed controller inventory.'}
    return $digest
}
function Read-ExactBoundCapabilities([IO.FileStream]$Binding,[byte[]]$Entropy,[string]$Owner,[string]$Controller,[string]$Pair){
    # Preserve the established canonical schema5 capability order, not the
    # helper's presentation list order. No new action can enter the review.
    if($Binding.Length -lt 1 -or $Binding.Length -gt 8192){throw 'Bound receipt length rejected.'}
    $Binding.Position=0;$sealed=[byte[]]::new([int]$Binding.Length)
    for($n=0;$n -lt $sealed.Length;$n+=$got){$got=$Binding.Read($sealed,$n,$sealed.Length-$n);if($got -lt 1){throw 'Truncated bound receipt.'}}
    $Binding.Position=0
    $capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
    $expected=[ordered]@{schema=5;owner=$Owner;scope='verified-local-home-controls';controller=$Controller;pair=$Pair;capabilities=$capabilities}
    Add-Type -AssemblyName System.Security
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{if($utf.GetString($clear) -cne (ConvertTo-Json $expected -Compress)){throw 'Exact existing schema5 scope rejected.'}}
    finally{[Array]::Clear($clear,0,$clear.Length)}
    return $capabilities
}
function Test-CafeCenterProducerDesktop([int]$Session) {
    try{
        if(-not ('CafeCenterProducerDesktop' -as [type])){
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class CafeCenterProducerDesktop {
    [StructLayout(LayoutKind.Sequential)]
    private struct SessionRow { public int SessionId; public IntPtr Name; public int State; }
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSEnumerateSessions(IntPtr server, int reserved, int version, out IntPtr rows, out int count);
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSQuerySessionInformation(IntPtr server, int session, int info, out IntPtr data, out int size);
    [DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr data);
    [DllImport("user32.dll")] private static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll")] private static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool GetUserObjectInformation(IntPtr obj, int index, StringBuilder text, int length, out int needed);
    public static bool IsOnlyActiveUnlocked(int requested) {
        IntPtr rows; int count;
        if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out rows, out count) || rows == IntPtr.Zero) return false;
        try {
            if (count < 1 || count > 1024) return false;
            int size = Marshal.SizeOf(typeof(SessionRow));
            bool found = false;
            for (int i = 0; i < count; i++) {
                var row = (SessionRow)Marshal.PtrToStructure(IntPtr.Add(rows, i * size), typeof(SessionRow));
                if (row.SessionId == 0 || row.State == 6 || row.State == 9) continue; // service, listener, down
                // Deliberately conservative: another active, disconnected,
                // or not-understood desktop defers, without reading its user.
                if (row.SessionId != requested || row.State != 0 || found) return false;
                found = true;
            }
            if (!found) return false;
        } finally { WTSFreeMemory(rows); }
        IntPtr data; int length;
        if (!WTSQuerySessionInformation(IntPtr.Zero, requested, 8, out data, out length) || data == IntPtr.Zero) return false;
        try { if (length < 4 || Marshal.ReadInt32(data) != 0) return false; }
        finally { WTSFreeMemory(data); }
        IntPtr desktop = OpenInputDesktop(0, false, 1);
        if (desktop == IntPtr.Zero) return false;
        try {
            var name = new StringBuilder(128); int needed;
            return GetUserObjectInformation(desktop, 2, name, name.Capacity * 2, out needed) &&
                String.Equals(name.ToString(), "Default", StringComparison.OrdinalIgnoreCase);
        } finally { CloseDesktop(desktop); }
    }
}
'@ -ErrorAction Stop
        }
        return [CafeCenterProducerDesktop]::IsOnlyActiveUnlocked($Session)
    }catch{return $false}
}

function Test-OwnerDesktop { if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return $false};$self=[Diagnostics.Process]::GetCurrentProcess();try{return (Test-CafeCenterProducerDesktop $self.SessionId)}finally{$self.Dispose()} }
function Test-NoIndependentState {
    foreach($leaf in @('independent-selection.v1','independent-enrollment.v1','independent-launch.pending','independent-enrollment.pending.v1')){
        $p=Join-Path $center $leaf
        & $install {param($x) Assert-CenterInstallPath $x $false -AllowMissing} $p
        if(& $install {param($x) Test-CenterInstallExists $x} $p){return $false}
    }
    return $true
}
try{
    if(-not(Test-OwnerDesktop)){return 'NativeOwner265DeferredNotActivated'}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    # Existing production selection or review recovery must be handled by
    # its trusted host, not recreated by this initial review.
    if(-not(Test-NoIndependentState)){return 'NativeOwner265DeferredNotActivated'}
    $stage='CompanionProofs'
    $verifier=Join-Path $root 'GitHubTrust\Home\gh.exe';$trustedRoot=Join-Path $root 'GitHubTrust\Home\trusted-root.jsonl'
    $null=Hold-Exact $verifier 'gh.exe' 128MB $verifierPin;$null=Hold-Exact $trustedRoot 'trusted-root.jsonl' 2MB $rootPin
    $sig=Get-AuthenticodeSignature -LiteralPath $verifier
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature required.'}
    $null=Hold-Exact $LegacyHome17ProofPath 'control-center-proof.jsonl' 4MB $legacy.proof
    $null=Hold-Exact $SelectedHome19ProofPath 'control-center-proof.jsonl' 4MB $old.proof
    $null=Hold-Exact $Independent20ProofPath 'control-center-proof.jsonl' 4MB $new.proof
    $null=Hold-Exact $Home265ControllerProofPath 'controller-proof.jsonl' 4MB $ApprovedControllerProofSha256
    $base=Join-Path $center 'CafeControlCenter.ps1'
    $baseLease=Hold-Exact $base 'CafeControlCenter.ps1' 128KB $legacy.companion
    $owned=& $install {param($r,$p) Open-CenterBindingSelection $r $p} $root $paths.Programs
    if((DigestHeld $owned.Held) -cne $new.companion -or $owned.Path -ine (Join-Path $center ('Slots\'+$new.companion+'\CafeControlCenter.ps1'))){return 'NativeOwner265DeferredNotActivated'}
    $linkDigest=DigestHeld $owned.LinkHeld
    foreach($x in @(@{id=$legacy;path=$base;bundle=$LegacyHome17ProofPath},@{id=$old;path=$owned.Path;bundle=$SelectedHome19ProofPath})){
        $verified=& $install {param($i,$p,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)} $x.id $x.path $x.bundle $verifier $trustedRoot $verifierPin $rootPin
        if((DigestBytes $verified) -cne $x.id.companion){throw 'Exact original-family proof rejected.'}
    }
    $verify=Test-CafeCenterIndependentReleaseProof -Version $new.version -MinimumVersion $old.version -ApprovedSourceSha $new.source -CompanionPath $owned.Path -ProofPath $Independent20ProofPath -VerifierPath $verifier -TrustedRootPath $trustedRoot -IndependentVerifierSha256 $verifierPin -IndependentRootSha256 $rootPin -ApprovedCompanionSha256 $new.companion -ApprovedProofSha256 $new.proof
    if($verify.Status -cne 'IndependentControlCenterVerifiedReviewOnly'){throw 'Exact independent proof rejected.'}
    $stage='ControllerProof'
    $entry=Join-Path $managed 'entry\CafeManagedUpdateHost.exe'
    $controllerLease=Hold-Exact $entry 'CafeManagedUpdateHost.exe' 8MB $ApprovedControllerSha256
    $policy=[pscustomobject]@{repository=$repo;workflow='.github/workflows/cafe-managed-github-release.yml';sourceRef=('refs/tags/cafe-github-home-v'+$controllerVersion);sourceSha=$controllerSource;signerSha=$controllerSource}
    $verifiedController=& $trustModule {param($v,$r,$e,$b,$p) Invoke-CafeAttestationVerifier $v (Get-CafeAttestationArguments $p $e $r $b) ([IO.Path]::GetDirectoryName($v))} $verifier $trustedRoot $entry $Home265ControllerProofPath $policy
    if($verifiedController -isnot [bool] -or -not $verifiedController){return 'NativeOwner265DeferredNotActivated'}
    $inventory=Get-LegacyInventory $controllerLease
    $runtimeDir=Join-Path $bundleRoot 'proof/HomeRuntime262'
    $runtimePins=[ordered]@{'cafe-home-runtime.manifest.json'='146a4d1bee2fb269b3a608541114cff5198dd8f64190ef11d9eaa70205fc30eb';'cafe-home-runtime.zip'='aae79a55544dbb4adc8f1516ab14ccefe71c412cbf5309c5b3c8f927b57e3bfa';'runtime-proof.jsonl'='13cd096de96412814676b80cb04e331bbda2df5a3c27c563098b648151301290'}
    $verifiedRuntime=Test-CafeGitHubRuntimeRelease -Family Home -Version $runtimeVersion -MinimumVersion '2026.12.26.1' -SourceSha $runtimeSource -ReleaseDirectory $runtimeDir -VerifierPath $verifier -TrustedRootPath $trustedRoot -IndependentVerifierSha256 $verifierPin -IndependentRootSha256 $rootPin
    if($verifiedRuntime.Status -cne 'VerifiedReviewOnly'){return 'NativeOwner265DeferredNotActivated'}
    $retained=Join-Path $root 'GitHubRuntimeIntake\Home\cafe-home-runtime-2026.12.26.2'
    foreach($leaf in $runtimePins.Keys){$null=Hold-Exact (Join-Path $retained $leaf) $leaf 2MB $runtimePins[$leaf]}
    $null=Hold-Exact (Join-Path $retained 'HomeRemote.ps1') 'HomeRemote.ps1' 2MB '030f257bbc4f9cd33520690912ac42bec27d6d2d58a9abfa0c75111848338744'
    $null=Hold-Exact (Join-Path $retained 'cafe.bat') 'cafe.bat' 2MB '034a595e00bcf2183d29a752581db7d988d42d3ea36ed4bf5917dcde68d6018b'
    $stage='BoundScope'
    $binding=Hold-Local (Join-Path $center 'home-control.v1') 8KB
    $pair=Hold-Local (Join-Path $root 'HomeRemote\Device.json') 64KB
    $settings=Hold-Local (Join-Path $root 'DeviceSettings.json') 1MB
    # Load only the verified selected companion's existing bound-trust
    # functions. No UI or local/remote action is invoked by dot-source.
    . ([scriptblock]::Create($utf.GetString($owned.Bytes))) -NoShow
    $bound=Get-CafeCenterBoundHomeTrust $root
    if(-not $bound -or $bound.Owner -cne $actor.User.Value -or $bound.Controller -cne $ApprovedControllerSha256 -or
       $bound.Pair -cne (DigestHeld $pair) -or (DigestHeld $bound.Held) -cne $ApprovedControllerSha256){return 'NativeOwner265DeferredNotActivated'}
        $capabilities=Read-ExactBoundCapabilities $binding (Get-CafeCenterBindingEntropy $root) $actor.User.Value $ApprovedControllerSha256 $bound.Pair
    if(@($bound.Capabilities).Count -ne ($capabilities -split ',').Count -or @($bound.Capabilities|Where-Object {$_ -cnotin ($capabilities -split ',')}).Count){return 'NativeOwner265DeferredNotActivated'}
    $capDigest=DigestBytes ($utf.GetBytes($capabilities))
    $bindingDigest=DigestHeld $binding
    $snapshot=Read-CommitSnapshot
    if(-not $snapshot){return 'NativeOwner265DeferredNotActivated'}
    if(-not(Test-NoIndependentState) -or -not(Test-CafeCenterHomeTransportMode $root) -or -not(Test-OwnerDesktop)){return 'NativeOwner265DeferredNotActivated'}
    $scopeBefore=[ordered]@{Owner=$actor.User.Value;Mode='Home';Controller=$ApprovedControllerSha256;Pair=$bound.Pair;Binding=$bindingDigest;Route=(DigestBytes ($utf.GetBytes($snapshot)));Shortcut=$linkDigest;Capabilities=$capabilities;Pending=$false}
    $started=[DateTime]::UtcNow.Ticks
    $receipt=Read-CafeCenterFixedHomeStatusProcess $bound.Held $ApprovedControllerSha256
    $observed=[DateTime]::UtcNow.Ticks
    if(-not $receipt){return 'NativeOwner265DeferredNotActivated'}
    # A read-only check may refuse if any accepted runtime operation races it.
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $managed 'github-home-handoff.lock')
    $handoff=[IO.FileStream]::new((Join-Path $managed 'github-home-handoff.lock'),'Open','Read','None')
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $managed 'activity.lock')
    $activity=[IO.FileStream]::new((Join-Path $managed 'activity.lock'),'Open','Read','None')
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $center 'install.lock')
    $centerLock=[IO.FileStream]::new((Join-Path $center 'install.lock'),'Open','Read','None')
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $managed 'desktop-session.lock')
    $desktopLock=[IO.FileStream]::new((Join-Path $managed 'desktop-session.lock'),'Open','Read','None')
    if(-not(Test-NoIndependentState) -or -not(Test-CafeCenterHomeTransportMode $root) -or -not(Test-OwnerDesktop)){return 'NativeOwner265DeferredNotActivated'}
    $again=Get-CafeCenterBoundHomeTrust $root
    try{
        if(-not $again -or $again.Owner -cne $bound.Owner -or $again.Pair -cne $bound.Pair -or $again.Controller -cne $bound.Controller){return 'NativeOwner265DeferredNotActivated'}
        $afterSnapshot=Read-CommitSnapshot
        if(-not $afterSnapshot -or $afterSnapshot -cne $snapshot -or (DigestHeld $binding) -cne $bindingDigest -or (DigestHeld $owned.LinkHeld) -cne $linkDigest -or (DigestHeld $owned.Held) -cne $new.companion){return 'NativeOwner265DeferredNotActivated'}
        $scopeAfter=[ordered]@{Owner=$again.Owner;Mode='Home';Controller=$again.Controller;Pair=$again.Pair;Binding=(DigestHeld $binding);Route=(DigestBytes ($utf.GetBytes($afterSnapshot)));Shortcut=(DigestHeld $owned.LinkHeld);Capabilities=(Read-ExactBoundCapabilities $binding (Get-CafeCenterBindingEntropy $root) $actor.User.Value $ApprovedControllerSha256 $again.Pair);Pending=$false}
        $result=& $observation {param($r,$s,$o,$a,$b) Get-CafeCenterOwner26_5NativeObservationReview $r $s $o $a $b} $receipt $started $observed $scopeBefore $scopeAfter
        if($result -cne 'ExactDistinctNativeReceiptAndScopeReviewOnly'){return 'NativeOwner265DeferredNotActivated'}
        return 'NativeOwner265EligibleNotActivated'
    }finally{if($again){$again.Held.Dispose()}}
}catch{return 'NativeOwner265RefusedNotActivated'}
finally{
    foreach($f in @($desktopLock,$centerLock,$activity,$handoff)){if($f){$f.Dispose()}}
    if($owned){$owned.LinkHeld.Dispose();$owned.Held.Dispose()}
    if($bound){$bound.Held.Dispose()}
    foreach($f in $leases){$f.Dispose()}
    if($actor){$actor.Dispose()}
}

}
try{$result=Invoke-Owner265Preflight;if($result -ceq 'NativeOwner265EligibleNotActivated'){'NativeOwner265EligibleNotActivated';exit 0};if($result -ceq 'NativeOwner265DeferredNotActivated'){'NativeOwner265DeferredNotActivated';exit 71};'NativeOwner265RefusedNotActivated';exit 72}catch{'NativeOwner265RefusedNotActivated';exit 72}
