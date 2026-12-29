#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue'
# Durable installed-only fixed resource adapter; never launch this loose script.
if($args.Count){exit 64}
$bundleRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$centerSource=Join-Path $bundleRoot 'launcher/control-center'
$install=Import-Module (Join-Path $centerSource 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$proof=Import-Module (Join-Path $centerSource 'CafeControlCenterIndependentProof.psm1') -PassThru -DisableNameChecking
$runtimeVerifier=Import-Module (Join-Path $bundleRoot 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$selectionReader=Import-Module (Join-Path $centerSource 'CafeCenterIndependentActiveSelectionReview.psm1') -PassThru -DisableNameChecking
$durable=Import-Module (Join-Path $centerSource 'CafeCenterDurableInstalledStatusReview.psm1') -PassThru -DisableNameChecking
$diagnostics=Import-Module (Join-Path $centerSource 'CafeCenterDurableStatusDiagnosticsReview.psm1') -PassThru -DisableNameChecking
$locator=Import-Module (Join-Path $bundleRoot 'launcher/managed/CafeManagedGitHubReleaseLocator.psm1') -PassThru -DisableNameChecking
. (Join-Path $centerSource 'CafeControlCenterHomeStatusConsumerReview.ps1')
. (Join-Path $centerSource 'CafeControlCenterHomeStatusTransportReview.ps1')
$Home266ControllerProofPath=Join-Path $bundleRoot 'proof/HomeController266/controller-proof.jsonl'
$LegacyHome17ProofPath=Join-Path $bundleRoot 'proof/Home17/control-center-proof.jsonl'
$SelectedHome19ProofPath=Join-Path $bundleRoot 'proof/Home19/control-center-proof.jsonl'
$SelectedStatusOnlyProofPath=Join-Path $bundleRoot 'proof/SelectedStatusOnly/control-center-proof.jsonl'
$ApprovedControllerSha256='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
$ApprovedControllerProofSha256='2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1'
# Pure bounded mode gate, independently tested without any owner files.
function Test-DurableInstalledModeText([string]$Text){
    try {
        if($Text.Length -lt 2 -or $Text.Length -gt 1MB -or -not $Text.TrimStart().StartsWith('{',[StringComparison]::Ordinal)){return $false}
        $count=0
        foreach($key in [regex]::Matches($Text,'"(?:[^"\\]|\\.)*"\s*:')){
            $name=($key.Value -replace '\s*:$','').Trim('"')
            # Refuse escaped property keys rather than guess whether they
            # alias an existing Environment key in the JSON parser.
            if($name.IndexOf([char]92) -ge 0){return $false}
            if([string]::Equals($name,'Environment',[StringComparison]::OrdinalIgnoreCase)){
                if(-not [string]::Equals($name,'Environment',[StringComparison]::Ordinal)){return $false}
                $count++
            }
        }
        if($count -ne 1){return $false}
        $mode=ConvertFrom-Json -InputObject $Text -ErrorAction Stop
        return ($mode -isnot [array] -and $mode.Environment -is [string] -and [string]::Equals($mode.Environment,'HomePC',[StringComparison]::Ordinal))
    }catch{return $false}
}
function Invoke-DurableInstalledCapture {
$trustModule=& $install {$script:Trust}
$utf=[Text.UTF8Encoding]::new($false,$true)
$repo='fabjoncela/Cs-script'
$legacy=[ordered]@{family='Home';version='2026.12.24.17';source='e1b31205b7c4f3648d8d0b21d524a42f2368a692';companion='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103';proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa'}
$old=[ordered]@{family='Home';version='2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'}
$new=[ordered]@{family='Home';version='2026.12.28.3';source='70cb16f564936c81d009321f788422ed452706c2';companion='2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20';proof='11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024'}
$controllerVersion='2026.12.26.6';$controllerSource='555e0cb0227683f16892f19279eb5c94f964e2f0'
$verifierPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$legacyInventoryPin='782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25'
$paths=& $install {Assert-CenterCurrentUser}
$root=$paths.Root;$center=Join-Path $root 'ControlCenter';$managed=Join-Path $root 'Managed'
$stage='OwnerDesktop';$leases=[Collections.Generic.List[IO.FileStream]]::new();$owned=$null;$bound=$null;$activity=$null;$centerLock=$null;$actor=$null;$scopeFences=@{};$scopeFiles=@()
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
    try{if(-not [string]::Equals($utf.GetString($clear),(ConvertTo-Json $expected -Compress),[StringComparison]::Ordinal)){throw 'Exact existing schema5 scope rejected.'}}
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
    if(-not(Test-OwnerDesktop)){return 'OwnerDesktop'}
    # Check mode from a held bounded DeviceSettings file before reading any
    # Home state or invoking a canonical function not yet dot-sourced.
    $stage='Mode';$settings=Hold-Local (Join-Path $root 'DeviceSettings.json') 1MB
    $settings.Position=0;$modeBytes=[byte[]]::new([int]$settings.Length)
    for($n=0;$n -lt $modeBytes.Length;$n+=$got){$got=$settings.Read($modeBytes,$n,$modeBytes.Length-$n);if($got -lt 1){throw 'Truncated mode file.'}}
    $settings.Position=0;$modeRaw=$utf.GetString($modeBytes)
    if(-not(Test-DurableInstalledModeText $modeRaw)){return 'Mode'}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    # Existing production selection or review recovery must be handled by
    # its trusted host, not recreated by this initial review.
    $stage='IndependentState';if(-not(Test-NoIndependentState)){return 'IndependentState'}
    $stage='CompanionProofs'
    $verifier=Join-Path $root 'GitHubTrust\Home\gh.exe';$trustedRoot=Join-Path $root 'GitHubTrust\Home\trusted-root.jsonl'
    $verifierLease=Hold-Exact $verifier 'gh.exe' 128MB $verifierPin;$rootLease=Hold-Exact $trustedRoot 'trusted-root.jsonl' 2MB $rootPin
    $sig=Get-AuthenticodeSignature -LiteralPath $verifier
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature required.'}
    $null=Hold-Exact $LegacyHome17ProofPath 'control-center-proof.jsonl' 4MB $legacy.proof
    $null=Hold-Exact $SelectedHome19ProofPath 'control-center-proof.jsonl' 4MB $old.proof
    $null=Hold-Exact $SelectedStatusOnlyProofPath 'control-center-proof.jsonl' 4MB $new.proof
    $null=Hold-Exact $Home266ControllerProofPath 'controller-proof.jsonl' 4MB $ApprovedControllerProofSha256
    $base=Join-Path $center 'CafeControlCenter.ps1'
    $baseLease=Hold-Exact $base 'CafeControlCenter.ps1' 128KB $legacy.companion
    $owned=& $install {
        param($r,$p,$expected)
        # Separate read-only selected slot lookup. Canonical installer pin
        # and its normal binding path are never altered or temporarily set.
        $directory=Join-Path $r 'ControlCenter'
        Assert-CenterInstallPath $r $true
        Assert-CenterInstallPath $p $true
        Assert-CenterInstallPath $directory $true
        $slot=Get-CenterVersionTarget $directory $expected
        Assert-CenterInstallPath $slot $false
        $link=Join-Path $p 'Cafe Control Center.lnk'
        Assert-CenterInstallPath $link $false
        $file=$null;$linkFile=$null;$shell=$null;$keep=$false
        try{
            $file=[IO.FileStream]::new($slot,'Open','Read','Read')
            $bytes=Read-CenterInstallHeld $file
            if((Get-CenterInstallDigest $bytes) -cne $expected){throw 'Selected status-only companion digest mismatch.'}
            $linkFile=[IO.FileStream]::new($link,'Open','Read','Read')
            $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
            $shell=New-Object -ComObject WScript.Shell
            if(-not (Test-CenterShortcut $shell $link $powershell (New-CenterShortcutArguments $slot $expected) $directory)){throw 'Selected status-only shortcut mismatch.'}
            $keep=$true
            return @{Path=$slot;Bytes=$bytes;Held=$file;LinkHeld=$linkFile}
        }finally{
            if(-not $keep){foreach($h in @($file,$linkFile)){if($h){$h.Dispose()}}}
            if($shell -and [Runtime.InteropServices.Marshal]::IsComObject($shell)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
        }
    } $root $paths.Programs $new.companion
    if((DigestHeld $owned.Held) -cne $new.companion -or $owned.Path -ine (Join-Path $center ('Slots\'+$new.companion+'\CafeControlCenter.ps1'))){return 'CompanionProofs'}
    $linkDigest=DigestHeld $owned.LinkHeld
    $previous=Join-Path $center ('Slots\'+$old.companion+'\CafeControlCenter.ps1')
    $previousLease=Hold-Exact $previous 'CafeControlCenter.ps1' 128KB $old.companion
    foreach($x in @(@{id=$legacy;path=$base;bundle=$LegacyHome17ProofPath},@{id=$old;path=$previous;bundle=$SelectedHome19ProofPath})){
        $verified=& $install {param($i,$p,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)} $x.id $x.path $x.bundle $verifier $trustedRoot $verifierPin $rootPin
        if((DigestBytes $verified) -cne $x.id.companion){throw 'Exact original-family proof rejected.'}
    }
    $verified=& $install {param($i,$p,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)} $new $owned.Path $SelectedStatusOnlyProofPath $verifier $trustedRoot $verifierPin $rootPin
    if((DigestBytes $verified) -cne $new.companion){throw 'Exact selected status-only companion proof rejected.'}
    $stage='ControllerProof'
    $entry=Join-Path $managed 'entry\CafeManagedUpdateHost.exe'
    $controllerLease=Hold-Exact $entry 'CafeManagedUpdateHost.exe' 8MB $ApprovedControllerSha256
    $policy=[pscustomobject]@{repository=$repo;workflow='.github/workflows/cafe-managed-github-release.yml';sourceRef=('refs/tags/cafe-github-home-v'+$controllerVersion);sourceSha=$controllerSource;signerSha=$controllerSource}
    $verifiedController=& $trustModule {param($v,$r,$e,$b,$p) Invoke-CafeAttestationVerifier $v (Get-CafeAttestationArguments $p $e $r $b) ([IO.Path]::GetDirectoryName($v))} $verifier $trustedRoot $entry $Home266ControllerProofPath $policy
    if($verifiedController -isnot [bool] -or -not $verifiedController){return 'ControllerProof'}
    $fenceType=& $selectionReader {Get-HeldSelectionFenceType}
    $selectionResources=& $selectionReader {param($f,$hash,$inv,$d,$t) Open-ExactControllerSelectionResources $f $hash $inv 41 $d $t} $controllerLease $ApprovedControllerSha256 $legacyInventoryPin $bundleRoot $fenceType
    try{
    $stage='BoundScope'
    $binding=Hold-Local (Join-Path $center 'home-control.v1') 8KB
    $pair=Hold-Local (Join-Path $root 'HomeRemote\Device.json') 64KB
    # Load only the verified selected companion's existing bound-trust
    # functions. No UI or local/remote action is invoked by dot-source.
    . ([scriptblock]::Create($utf.GetString($owned.Bytes))) -NoShow
    $bound=Get-CafeCenterBoundHomeTrust $root
    if(-not $bound -or $bound.Owner -cne $actor.User.Value -or $bound.Controller -cne $ApprovedControllerSha256 -or
       $bound.Pair -cne (DigestHeld $pair) -or (DigestHeld $bound.Held) -cne $ApprovedControllerSha256){return $stage}
        $capabilities=Read-ExactBoundCapabilities $binding (Get-CafeCenterBindingEntropy $root) $actor.User.Value $ApprovedControllerSha256 $bound.Pair
    $allowed=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($name in ($capabilities -split ',')){[void]$allowed.Add($name)}
    foreach($name in @($bound.Capabilities)){
        if($name -isnot [string] -or -not $allowed.Remove($name)){return $stage}
    }
    if($allowed.Count){return $stage}
    $capDigest=DigestBytes ($utf.GetBytes($capabilities))
    $bindingDigest=DigestHeld $binding
    # Authenticate the actual current owner-scope paths, not only bytes from
    # held files. Hold each canonical ancestry before the first snapshot and
    # rejoin every original leaf at both selection captures, independently of
    # the separately fenced public runtime retained slot.
    $scopeFiles=@($settings,$verifierLease,$rootLease,$baseLease,$previousLease,$owned.Held,$owned.LinkHeld,$controllerLease,$binding,$pair,$bound.Held)
    $stage='CommitSnapshot';$snapshot=Read-CommitSnapshot
    if(-not $snapshot){return $stage}
    if(-not(Test-NoIndependentState) -or -not(Test-CafeCenterHomeTransportMode $root) -or -not(Test-OwnerDesktop)){return $stage}
    $scopeBefore=[ordered]@{Owner=$actor.User.Value;Mode='Home';Controller=$ApprovedControllerSha256;Pair=$bound.Pair;Binding=$bindingDigest;Route=(DigestBytes ($utf.GetBytes($snapshot)));Shortcut=$linkDigest;Capabilities=$capabilities;Pending=$false}
    # All caller authority is fixed, established above under actual held files.
    # The durable module owns bounded ordinary activity fences, the selected
    # runtime's public proof and the final Center lock. No status process.
    $eligible={
        try{return ((Test-NoIndependentState) -and (Test-CafeCenterHomeTransportMode $root) -and (Test-OwnerDesktop))}
        catch{return $false}
    }
    $scopeReader={
        $again=$null;$scopeFences=@{}
        try{
            foreach($scopeFile in $scopeFiles){
                if($scopeFile -isnot [IO.FileStream] -or $scopeFile.CanWrite -or -not $scopeFile.CanRead){return $null}
                $parent=[IO.Path]::GetDirectoryName($scopeFile.Name)
                if(-not $scopeFences.ContainsKey($parent)){$scopeFences[$parent]=$fenceType::Hold($parent)}
                if(-not $scopeFences[$parent].ExactFile($scopeFile,$scopeFile.Name)){return $null}
            }
            function Test-DurableScopePathIdentity {
                try{
                    foreach($fence in $scopeFences.Values){if(-not $fence.Matches()){return $false}}
                    foreach($scopeFile in $scopeFiles){if(-not $scopeFences[[IO.Path]::GetDirectoryName($scopeFile.Name)].ExactFile($scopeFile,$scopeFile.Name)){return $false}}
                    return $true
                }catch{return $false}
            }
            if(-not (& $eligible) -or -not (Test-DurableScopePathIdentity)){return $null}
            $again=Get-CafeCenterBoundHomeTrust $root
            if(-not $again -or $again.Owner -cne $bound.Owner -or $again.Pair -cne $bound.Pair -or $again.Controller -cne $bound.Controller){return $null}
            $afterSnapshot=Read-CommitSnapshot
            if(-not $afterSnapshot -or $afterSnapshot -cne $snapshot -or (DigestHeld $binding) -cne $bindingDigest -or (DigestHeld $owned.LinkHeld) -cne $linkDigest -or (DigestHeld $owned.Held) -cne $new.companion){return $null}
            if((DigestHeld $settings) -cne (DigestBytes ($utf.GetBytes($modeRaw))) -or (DigestHeld $pair) -cne $bound.Pair -or (DigestHeld $controllerLease) -cne $ApprovedControllerSha256 -or (DigestHeld $again.Held) -cne $ApprovedControllerSha256){return $null}
            $scopeAfter=[ordered]@{Owner=$again.Owner;Mode='Home';Controller=$again.Controller;Pair=$again.Pair;Binding=(DigestHeld $binding);Route=(DigestBytes ($utf.GetBytes($afterSnapshot)));Shortcut=(DigestHeld $owned.LinkHeld);Capabilities=(Read-ExactBoundCapabilities $binding (Get-CafeCenterBindingEntropy $root) $actor.User.Value $ApprovedControllerSha256 $again.Pair);Pending=$false}
            if((ConvertTo-Json $scopeAfter -Compress) -cne (ConvertTo-Json $scopeBefore -Compress) -or -not (Test-DurableScopePathIdentity) -or -not $scopeFences[[IO.Path]::GetDirectoryName($again.Held.Name)].ExactFile($again.Held,$again.Held.Name)){return $null}
            return DigestBytes ($utf.GetBytes((ConvertTo-Json $scopeAfter -Compress)))
        }catch{return $null}
        finally{if($again){$again.Held.Dispose()};foreach($fence in $scopeFences.Values){$fence.Dispose()}}
    }
    $stage='ProjectionUnavailable'
    return & $durable {param($r,$v,$l,$f,$o,$c,$p,$cv,$g,$s) Invoke-CafeCenterDurableInstalledStatusReview $r $v $l $f $o $c $p $cv $g $s} $selectionResources $runtimeVerifier $locator $fenceType $actor.User.Value $ApprovedControllerSha256 $bound.Pair $controllerVersion $eligible $scopeReader
    }finally{if($selectionResources){$selectionResources.Dispose()}}
}catch{return $stage}
finally{
    foreach($f in @($centerLock,$activity)){if($f){$f.Dispose()}}
    if($owned){$owned.LinkHeld.Dispose();$owned.Held.Dispose()}
    if($bound){$bound.Held.Dispose()}
    foreach($f in $leases){$f.Dispose()}
    if($actor){$actor.Dispose()}
}

}
try{
    $result=Invoke-DurableInstalledCapture
    if($result -is [string] -and $result.StartsWith('{',[StringComparison]::Ordinal)){
        $parsed=ConvertFrom-CafeCenterDurableStatusCaptureReview -Text ($result+"`r`n") -ErrorPresent $false -ExitCode 0 -ExpectedController '2026.12.26.6' -NowUtcTicks ([DateTime]::UtcNow.Ticks)
        if($parsed.Outcome -ceq 'Verified') {[Console]::WriteLine($result);exit 0}
    }
    if($result -is [string] -and $result -cin @('OwnerScope','ActivityBusy','SelectionUnavailable','ImmutableReleaseUnavailable','RetainedProofUnavailable','ScopeChanged','SelectionChanged','CaptureExpired','ProjectionUnavailable')){
        [Console]::WriteLine(('{"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"'+$result+'"}'));exit 71
    }
}catch{}
[Console]::WriteLine('{"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"OwnerScope"}');exit 71
