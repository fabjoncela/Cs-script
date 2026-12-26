#Requires -Version 5.1
# Private first-adoption producer SOURCE ONLY. No invocation or export in this
# module, no installed entry, no automatic-update activation. The future
# independently attested fixed writer must hold this exact complete source
# closure and invoke the private operation with the independently approved pin.
# Keep the earlier exact read-only owner preflight source unchanged.
function Invoke-CafeCenterIndependentOwnerAdoptionStage {
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$LegacyHome17ProofPath,
    [Parameter(Mandatory)][string]$SelectedHome19ProofPath,
    [Parameter(Mandatory)][string]$Independent20ProofPath,
    [Parameter(Mandatory)][string]$Home20ControllerProofPath,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedControllerSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedControllerProofSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedRuntimeAgentSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedRuntimeLauncherSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedProducerSourceSha256
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Actual same-byte adoption staging, not activation. Never invoke this
# loose module on an installed account; only a future independently
# authenticated fixed producer may do so. A read-only preflight receipt or
# hash alone is never consent. No updater-host installation occurs here.
if((Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $ApprovedProducerSourceSha256){throw 'Exact reviewed local consent script required.'}
# This specific first owner review is pinned to the separately verified .20
# Home build. Future versions require their own reviewed exact inputs.
if($ApprovedControllerSha256 -cne '22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb' -or
   $ApprovedControllerProofSha256 -cne 'ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc' -or
   $ApprovedRuntimeAgentSha256 -cne '0b29c300fcb7b0da41c27694c6a1e20f9ba98de26401a2cff22d040898fd7acf' -or
   $ApprovedRuntimeLauncherSha256 -cne '4dc1f9fdcd441fec67ab34a82ed2642954d73d3144f738605773bc93f7b6f466'){throw 'Exact reviewed Home .20 controller/runtime inputs required.'}
# Pin and hold the exact local review source closure before any module executes.
$sourceLeases=[Collections.Generic.List[IO.FileStream]]::new()
function Open-ExactReviewSource([string]$Path,[string]$Pin){
    if([IO.Path]::GetFullPath($Path) -ine $Path -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne 'Fixed'){throw 'Unsafe review source path.'}
    for($item=$Path;$item;$item=[IO.Path]::GetDirectoryName($item)){
        $attrs=[IO.File]::GetAttributes($item)
        if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or [bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($item -ine $Path)){throw 'Unsafe review source ancestry.'}
    }
    $f=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($f.Length -lt 1 -or $f.Length -gt 2MB){throw 'Review source length rejected.'}
        $h=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($h.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
        if($actual -cne $Pin){throw 'Exact reviewed source changed.'}
        $f.Position=0
        return $f
    }catch{$f.Dispose();throw}
}
try{
    $sourceLeases.Add((Open-ExactReviewSource $PSCommandPath $ApprovedProducerSourceSha256))
    $sourcePins=[ordered]@{
        'CafeControlCenterInstall.psm1'='4c0f74be6d71e2bc1e9cad4eeca56479b28237dc708cdfa712a53f8cbb894be9'
        'CafeControlCenterIndependentProof.psm1'='9ddea40ced3b4cc4eda9ee0ffdc84504ffe17f10c9208a246c721ea3ca796386'
        '..\managed\CafeManagedInstallerAttestation.psm1'='1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178'
        '..\..\home-remote\managed\CafeManagedCore.psm1'='a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e'
    }
    foreach($row in $sourcePins.GetEnumerator()){
        $sourceLeases.Add((Open-ExactReviewSource ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot $row.Key))) $row.Value))
    }

$install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$proof=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterIndependentProof.psm1') -PassThru -DisableNameChecking
$trustModule=& $install {$script:Trust}
$utf=[Text.UTF8Encoding]::new($false,$true)
$repo='fabjoncela/Cs-script'
$legacy=[ordered]@{family='Home';version='2026.12.24.17';source='e1b31205b7c4f3648d8d0b21d524a42f2368a692';companion='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103';proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa'}
$old=[ordered]@{family='Home';version='2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'}
$new=[ordered]@{family='ControlCenter';version='2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';companion=$old.companion;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'}
$controllerVersion='2026.12.24.20';$controllerSource='d908da6dbeb9c962c2d1527775086029d020bd01'
# Historical .20 producer pins. Runtime version is independently specified;
# the controller-source proof must not supply the selected runtime version.
$runtimeVersion='2026.12.24.20'
$verifierPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$legacyInventoryPin='782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25'
$paths=& $install {Assert-CenterCurrentUser}
$root=$paths.Root;$center=Join-Path $root 'ControlCenter';$managed=Join-Path $root 'Managed'
$stage='InitialOwner';$leases=[Collections.Generic.List[IO.FileStream]]::new();$owned=$null;$bound=$null;$handoff=$null;$activity=$null;$centerLock=$null;$desktopLock=$null;$actor=$null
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
function Read-ExactHomeStatus([string]$Controller){
    # Fixed read-only command on the independently held exact native image.
    # It returns closed status, not a remote command or arbitrary script.
    $info=[Diagnostics.ProcessStartInfo]::new($Controller,'--home-status')
    $info.WorkingDirectory=[IO.Path]::GetDirectoryName($Controller);$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($info)
    try{
        $out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
        if(-not $p.WaitForExit(30000) -or $p.ExitCode -ne 0 -or -not $out.Wait(5000) -or -not $err.Wait(5000) -or $err.Result.Length -or $out.Result.Length -gt 2048){return}
        $status=ConvertFrom-Json $out.Result -ErrorAction Stop
        if(@($status.PSObject.Properties.Name).Count -ne 6 -or $status.schema -ne 1 -or $status.status -cne 'HomeRuntimeVerified' -or
           $status.version -cne $runtimeVersion -or $status.controllerDigest -cne $ApprovedControllerSha256 -or
           $status.agentDigest -cne $ApprovedRuntimeAgentSha256 -or $status.launcherDigest -cne $ApprovedRuntimeLauncherSha256){return}
        return $status
    }finally{$p.Dispose()}
}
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

function Test-ProducerParked {
    if(Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue){return $false}
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{if(-not(Test-CafeCenterProducerDesktop $self.SessionId)){return $false}}finally{$self.Dispose()}
    $statusPath=Join-Path $root 'HomeRemote\AgentStatus.json'
    & $install {param($p) Assert-CenterInstallPath $p $false -AllowMissing} $statusPath
    if(& $install {param($p) Test-CenterInstallExists $p} $statusPath){return $false}
    # A missing tray/status alone could be a crash. Require the genuine
    # recent normal exit diagnostic from the exact local controller route.
    try{
        $maintenanceLog=Join-Path $managed 'controller-maintenance.log'
        & $install {param($p) Assert-CenterInstallPath $p $false} $maintenanceLog
        $closed=@(Get-Content -LiteralPath $maintenanceLog -Tail 20)|Where-Object {$_ -cmatch '^\S+ HomeSignIn ControllerResult VerifiedTrayClosed$'}|Select-Object -Last 1
        if(-not $closed){return $false}
        $exit=[DateTimeOffset]::ParseExact(($closed.Split(' ')[0]),'o',[Globalization.CultureInfo]::InvariantCulture)
        $age=[DateTimeOffset]::UtcNow-$exit
        if($age.TotalSeconds -lt 0 -or $age.TotalMinutes -gt 15){return $false}
    }catch{return $false}
    $service=$null;$folder=$null;$task=$null
    try{
        $service=New-Object -ComObject Schedule.Service;$service.Connect();$folder=$service.GetFolder('\');$task=$folder.GetTask('CafeLauncherHomeRemote')
        return ([int]$task.State -eq 3 -and $task.Enabled)
    }catch{return $false}
    finally{foreach($o in @($task,$folder,$service)){if($o -and [Runtime.InteropServices.Marshal]::IsComObject($o)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($o)}}}
}
function Read-HeldExactBytes([IO.FileStream]$Held,[int]$Maximum,[string]$Expected){
    Check-Hash $Held $Expected
    if($Held.Length -lt 1 -or $Held.Length -gt $Maximum){throw 'Held evidence length rejected.'}
    $Held.Position=0
    try{
        $bytes=[byte[]]::new([int]$Held.Length)
        for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$Held.Read($bytes,$i,$bytes.Length-$i);if($n -le 0){throw 'Held evidence truncated.'}}
        if($Held.ReadByte() -ne -1 -or (DigestBytes $bytes) -cne $Expected){throw 'Held evidence changed.'}
        return ,$bytes
    }finally{$Held.Position=0}
}
function Assert-CreateOnly([string]$Path,[bool]$Directory=$false){
    & $install {param($p,$d) Assert-CenterInstallPath $p $d -AllowMissing} $Path $Directory
    if(& $install {param($p) Test-CenterInstallExists $p} $Path){throw 'Foreign or interrupted adoption target.'}
}
function Write-CreateOnly([string]$Path,[byte[]]$Bytes){
    Assert-CreateOnly $Path
    $created=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    try{$created.Write($Bytes,0,$Bytes.Length);$created.Flush($true)}finally{$created.Dispose()}
    $held=Hold-Local $Path ([Math]::Max($Bytes.Length,1))
    if($held.Length -ne $Bytes.Length -or (DigestHeld $held) -cne (DigestBytes $Bytes)){throw 'Actual staged bytes changed.'}
    return $held
}
function Protect-ExactJson($Value,[byte[]]$Entropy){
    Add-Type -AssemblyName System.Security
    $clear=$utf.GetBytes((ConvertTo-Json $Value -Compress -Depth 10))
    try{return ,[Security.Cryptography.ProtectedData]::Protect($clear,$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    finally{[Array]::Clear($clear,0,$clear.Length)}
}
function Assert-ProtectedRecord([IO.FileStream]$Held,[byte[]]$Bytes,[byte[]]$Entropy,$Expected){
    $stored=Read-HeldExactBytes $Held 128KB (DigestBytes $Bytes)
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($stored,$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{if($utf.GetString($clear) -cne (ConvertTo-Json $Expected -Compress -Depth 10)){throw 'Actual protected record failed exact verification.'}}
    finally{[Array]::Clear($clear,0,$clear.Length)}
}

try{
    if(-not(Test-ProducerParked)){return 'DeferredBusy'}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    # Existing production selection or review recovery must be handled by
    # its trusted host, not recreated by this initial review.
    foreach($leaf in @('independent-selection.v1','independent-enrollment.v1','independent-launch.pending','independent-enrollment.pending.v1')){
        $p=Join-Path $center $leaf
        & $install {param($x) Assert-CenterInstallPath $x $false -AllowMissing} $p
        if(& $install {param($x) Test-CenterInstallExists $x} $p){return 'ExistingIndependentStateNeedsReview'}
    }
    $stage='CompanionProofs'
    $verifier=Join-Path $root 'GitHubTrust\Home\gh.exe';$trustedRoot=Join-Path $root 'GitHubTrust\Home\trusted-root.jsonl'
    $null=Hold-Exact $verifier 'gh.exe' 128MB $verifierPin;$null=Hold-Exact $trustedRoot 'trusted-root.jsonl' 2MB $rootPin
    $sig=Get-AuthenticodeSignature -LiteralPath $verifier
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature required.'}
    $null=Hold-Exact $LegacyHome17ProofPath 'control-center-proof.jsonl' 4MB $legacy.proof
    $priorProofLease=Hold-Exact $SelectedHome19ProofPath 'control-center-proof.jsonl' 4MB $old.proof
    $nextProofLease=Hold-Exact $Independent20ProofPath 'control-center-proof.jsonl' 4MB $new.proof
    $null=Hold-Exact $Home20ControllerProofPath 'controller-proof.jsonl' 4MB $ApprovedControllerProofSha256
    $base=Join-Path $center 'CafeControlCenter.ps1'
    $baseLease=Hold-Exact $base 'CafeControlCenter.ps1' 128KB $legacy.companion
    $owned=& $install {param($r,$p) Open-CenterBindingSelection $r $p} $root $paths.Programs
    if((DigestHeld $owned.Held) -cne $new.companion -or $owned.Path -ine (Join-Path $center ('Slots\'+$new.companion+'\CafeControlCenter.ps1'))){return 'SelectedCompanionChanged'}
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
    $verifiedController=& $trustModule {param($v,$r,$e,$b,$p) Invoke-CafeAttestationVerifier $v (Get-CafeAttestationArguments $p $e $r $b) ([IO.Path]::GetDirectoryName($v))} $verifier $trustedRoot $entry $Home20ControllerProofPath $policy
    if($verifiedController -isnot [bool] -or -not $verifiedController){return 'ControllerNotVerified'}
    $inventory=Get-LegacyInventory $controllerLease
    $stage='BoundScope'
    $binding=Hold-Local (Join-Path $center 'home-control.v1') 8KB
    $pair=Hold-Local (Join-Path $root 'HomeRemote\Device.json') 64KB
    $settings=Hold-Local (Join-Path $root 'DeviceSettings.json') 1MB
    # Load only the verified selected companion's existing bound-trust
    # functions. No UI or local/remote action is invoked by dot-source.
    . ([scriptblock]::Create($utf.GetString($owned.Bytes))) -NoShow
    $bound=Get-CafeCenterBoundHomeTrust $root
    if(-not $bound -or $bound.Owner -cne $actor.User.Value -or $bound.Controller -cne $ApprovedControllerSha256 -or
       $bound.Pair -cne (DigestHeld $pair) -or (DigestHeld $bound.Held) -cne $ApprovedControllerSha256){return 'HomeBindingNotVerified'}
        $capabilities=Read-ExactBoundCapabilities $binding (Get-CafeCenterBindingEntropy $root) $actor.User.Value $ApprovedControllerSha256 $bound.Pair
    if(@($bound.Capabilities).Count -ne ($capabilities -split ',').Count -or @($bound.Capabilities|Where-Object {$_ -cnotin ($capabilities -split ',')}).Count){return 'HomeBindingNotVerified'}
    $capDigest=DigestBytes ($utf.GetBytes($capabilities))
    $bindingDigest=DigestHeld $binding
    $snapshot=Read-CommitSnapshot
    if(-not $snapshot){return 'HomeRecoveryOrRouteChanged'}
    $stage='ExactRuntimeStatus'
    $status=Read-ExactHomeStatus $entry
    if(-not $status){return 'ExactHome20StatusNotVerified'}
    $stage='LocalOwnerAdoptionConsent'
    $slotRoot=[IO.Path]::GetDirectoryName($owned.Path)
    $anchorParent=Join-Path $slotRoot 'HomeBaseline'
    $anchorDir=Join-Path $anchorParent $old.version
    $anchorPath=Join-Path $anchorDir 'control-center-proof.jsonl'
    $independentPath=Join-Path $slotRoot 'control-center-proof.jsonl'
    $journalPath=Join-Path $center 'independent-enrollment.pending.v1'
    $selectionPath=Join-Path $center 'independent-selection.v1'
    foreach($p in @($anchorPath,$independentPath,$journalPath,$selectionPath)){Assert-CreateOnly $p}
    foreach($p in @($anchorParent,$anchorDir)){Assert-CreateOnly $p $true}
    if(-not(Test-ProducerParked)){return 'DeferredBusy'}
    Add-Type -AssemblyName System.Windows.Forms
    $answer=[Windows.Forms.MessageBox]::Show('Prepare the independently verified Control Center selection and rollback records for your existing paired Home account? The selected script, Home pairing, permissions, startup and controller remain unchanged. This stages a pending recovery record only. Automatic updates remain disabled until the separately verified finalizer and release are ready. Choosing No makes no changes.','Cafe Control Center owner adoption',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($answer -isnot [Windows.Forms.DialogResult] -or $answer -ne [Windows.Forms.DialogResult]::Yes){return 'NotAuthorized'}
    $consentClock=[Diagnostics.Stopwatch]::StartNew()
    $consentUtc=[DateTime]::UtcNow.Ticks
    # Repeat exact runtime proof before taking locks; no long proof or user
    # prompt while holding the action fence. Recheck all state under locks.
    $fresh=Read-ExactHomeStatus $entry
    if(-not $fresh -or (ConvertTo-Json $fresh -Compress) -cne (ConvertTo-Json $status -Compress)){return 'HomeStateChanged'}
    $stage='LockedRecheck'
    $handoff=& $install {param($r) Open-CafeCenterBindingCommitHandoff $r} $root
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $managed 'activity.lock')
    $activity=[IO.FileStream]::new((Join-Path $managed 'activity.lock'),'Open','ReadWrite','None')
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $center 'install.lock')
    $centerLock=[IO.FileStream]::new((Join-Path $center 'install.lock'),'Open','ReadWrite','None')
    # Exact parked Home state and native unlocked single desktop rechecked
    # after the prompt. Hold existing desktop-session gate, never create it.
    & $install {param($p) Assert-CenterInstallPath $p $false} (Join-Path $managed 'desktop-session.lock')
    $desktopLock=[IO.FileStream]::new((Join-Path $managed 'desktop-session.lock'),'Open','ReadWrite','None')
    if(-not(Test-ProducerParked) -or $consentClock.Elapsed.TotalSeconds -gt 30){return 'DeferredBusy'}
    if((Read-CommitSnapshot) -cne $snapshot -or (Get-CafeCenterPairTag $root) -cne $bound.Pair -or (DigestHeld $binding) -cne $bindingDigest -or
       (DigestHeld $owned.LinkHeld) -cne $linkDigest -or (DigestHeld $owned.Held) -cne $new.companion -or (DigestHeld $controllerLease) -cne $ApprovedControllerSha256){return 'HomeStateChanged'}
    $selection=[ordered]@{schema=1;scope='CafeControlCenterIndependentSelection';owner=$actor.User.Value;mode='Home';verifier=$verifierPin;root=$rootPin;active=$new;previous=$old;previousShortcut=$linkDigest;high=$new.version;binding=$bindingDigest;shortcut=$linkDigest;pending=$null}
    $stage='ExactJournalStage'
    # The protected journal contains the exact already-sealed randomized
    # DPAPI selection, rather than an unreconstructable digest alone. The
    # record is created first and retained even after all writes, until a
    # separate independently verified finalizer validates actual recovery.
    $selectionEntropy=$utf.GetBytes('CafeControlCenterIndependentSelection-v1|'+$center.ToUpperInvariant()+'|'+$actor.User.Value)
    $journalEntropy=$utf.GetBytes('CafeControlCenterIndependentEnrollmentPending-v1|'+$center.ToUpperInvariant()+'|'+$actor.User.Value)
    $selectionBytes=Protect-ExactJson $selection $selectionEntropy
    $priorBytes=Read-HeldExactBytes $priorProofLease 4MB $old.proof
    $independentBytes=Read-HeldExactBytes $nextProofLease 4MB $new.proof
    $journal=[ordered]@{schema=1;scope='CafeControlCenterIndependentEnrollmentPending';owner=$actor.User.Value;mode='Home'
        transaction=[guid]::NewGuid().ToString('N');consent='ExplicitLocalSameByteStagingOnly';consentUtcTicks=[long]$consentUtc
        producerSource=$ApprovedProducerSourceSha256;binding=$bindingDigest;pair=$bound.Pair;controller=$ApprovedControllerSha256;capabilityDigest=$capDigest
        routeSnapshotSha256=(DigestBytes ($utf.GetBytes($snapshot)));shortcut=$linkDigest;companion=$new.companion
        priorProof=$old.proof;independentProof=$new.proof;selectionSha256=(DigestBytes $selectionBytes);sealedSelection=[Convert]::ToBase64String($selectionBytes)}
    $journalBytes=Protect-ExactJson $journal $journalEntropy
    if($selectionBytes.Length -gt 64KB -or $journalBytes.Length -gt 128KB){throw 'Protected adoption size rejected.'}
    foreach($p in @($anchorPath,$independentPath,$journalPath,$selectionPath)){Assert-CreateOnly $p}
    foreach($p in @($anchorParent,$anchorDir)){Assert-CreateOnly $p $true}
    if(-not(Test-ProducerParked) -or $consentClock.Elapsed.TotalSeconds -gt 30 -or (Read-CommitSnapshot) -cne $snapshot){return 'HomeStateChanged'}
    # Any failure after the initial durable journal leaves the marker and
    # exact owned evidence for separately reviewed recovery. No stale Yes
    # replay, overwrite or cleanup of uncertain paths.
    $journalHeld=Write-CreateOnly $journalPath $journalBytes
    Assert-ProtectedRecord $journalHeld $journalBytes $journalEntropy $journal
    $stage='PriorProofAnchor'
    foreach($p in @($anchorParent,$anchorDir)){
        Assert-CreateOnly $p $true
        $null=[IO.Directory]::CreateDirectory($p)
        & $install {param($x) Assert-CenterInstallPath $x $true} $p
    }
    $priorHeld=Write-CreateOnly $anchorPath $priorBytes
    $stage='IndependentProof'
    $independentHeld=Write-CreateOnly $independentPath $independentBytes
    $stage='ProtectedSelection'
    if(-not(Test-ProducerParked) -or (Read-CommitSnapshot) -cne $snapshot -or $consentClock.Elapsed.TotalSeconds -gt 30){throw 'Adoption interrupted; pending recovery retained.'}
    $selectedHeld=Write-CreateOnly $selectionPath $selectionBytes
    Assert-ProtectedRecord $selectedHeld $selectionBytes $selectionEntropy $selection
    Check-Hash $priorHeld $old.proof;Check-Hash $independentHeld $new.proof
    Assert-ProtectedRecord $journalHeld $journalBytes $journalEntropy $journal
    if((Read-CommitSnapshot) -cne $snapshot){throw 'Authority changed; pending recovery retained.'}
    # No journal deletion/finalization, no independently active selection or
    # enrollment permission, no update discovery, no publisher. Keep the
    # pending marker until a separate attested exact finalizer/recovery exists.
    return [pscustomobject]@{Status='OwnerSelectionStagedPendingIndependentFinalization';IndependentVersion=$new.version;ProductionActivation=$false}

}catch{return [pscustomobject]@{Status='OwnerAdoptionStagingDeferredOrRecoveryRequired';Stage=$stage;ProductionActivation=$false}}
finally{
    foreach($f in @($desktopLock,$centerLock,$activity,$handoff)){if($f){$f.Dispose()}}
    if($owned){$owned.LinkHeld.Dispose();$owned.Held.Dispose()}
    if($bound){$bound.Held.Dispose()}
    foreach($f in $leases){$f.Dispose()}
    if($actor){$actor.Dispose()}
}
}finally{foreach($f in $sourceLeases){$f.Dispose()}}

}
# No public producer function or invocation. Future fixed attested host only.
Export-ModuleMember -Function @()
