#Requires -Version 5.1
# Internal protected state primitives. Only invoke from an independently
# authenticated local controller adapter holding the existing Home handoff
# lock. This module itself is not a native invocation or proof authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security
# Windows fixed-file sharing witness only. No rename/delete/disposition,
# content write, arbitrary PID, or authority issuance. The metadata handle
# asks for zero data access; the DELETE probe only attempts to open access.
# The actual native owner route still must hold FileShare.None.
if(-not ('CafeLauncher.ControllerAutoReview.LockSharingWitness' -as [type])){
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace CafeLauncher.ControllerAutoReview {
    public static class LockSharingWitness {
        const uint SHARE_ALL = 7, OPEN_EXISTING = 3, OPEN_REPARSE_POINT = 0x00200000;
        const uint DELETE_ACCESS = 0x00010000, ATTR_DIRECTORY = 0x10, ATTR_REPARSE_POINT = 0x400;
        const int ERROR_SHARING_VIOLATION = 32, FILE_ID_INFO_CLASS = 18;
        [StructLayout(LayoutKind.Sequential)]
        struct FileInfo {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME CreationTime, LastAccessTime, LastWriteTime;
            public uint VolumeSerialNumber, FileSizeHigh, FileSizeLow, NumberOfLinks, FileIndexHigh, FileIndexLow;
        }
        // FILE_ID_INFO uses the full 128-bit identifier, not the potentially
        // insufficient legacy 64-bit file index on some Windows file systems.
        [StructLayout(LayoutKind.Sequential)]
        struct FileIdInfo {
            public ulong VolumeSerialNumber, FileIdPart0, FileIdPart1;
        }
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true, SetLastError=true)]
        static extern SafeFileHandle CreateFileW(string name, uint desiredAccess, uint shareMode, IntPtr security,
            uint creationDisposition, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetFileInformationByHandle(SafeFileHandle file, out FileInfo info);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetFileInformationByHandleEx(SafeFileHandle file, int infoClass, out FileIdInfo info, uint size);
        static bool ReadRegularId(SafeFileHandle file, out FileIdInfo id) {
            id = new FileIdInfo();
            FileInfo basic;
            return GetFileInformationByHandle(file,out basic) &&
                (basic.Attributes & (ATTR_DIRECTORY | ATTR_REPARSE_POINT)) == 0 &&
                GetFileInformationByHandleEx(file,FILE_ID_INFO_CLASS,out id,(uint)Marshal.SizeOf(typeof(FileIdInfo))) &&
                (id.FileIdPart0 != 0 || id.FileIdPart1 != 0);
        }
        public static bool MatchesPath(SafeFileHandle held, string path) {
            if (held == null || held.IsInvalid || held.IsClosed) return false;
            FileIdInfo expected, actual;
            if (!ReadRegularId(held,out expected)) return false;
            using (var query=CreateFileW(path,0,SHARE_ALL,IntPtr.Zero,OPEN_EXISTING,OPEN_REPARSE_POINT,IntPtr.Zero)) {
                if (query.IsInvalid || !ReadRegularId(query,out actual)) return false;
                return expected.VolumeSerialNumber == actual.VolumeSerialNumber &&
                    expected.FileIdPart0 == actual.FileIdPart0 && expected.FileIdPart1 == actual.FileIdPart1;
            }
        }
        public static bool DeleteSharingDenied(string path) {
            using (var probe=CreateFileW(path,DELETE_ACCESS,SHARE_ALL,IntPtr.Zero,OPEN_EXISTING,OPEN_REPARSE_POINT,IntPtr.Zero)) {
                // No FILE_FLAG_DELETE_ON_CLOSE; close without modifying the file.
                int error=Marshal.GetLastWin32Error();
                return probe.IsInvalid && error == ERROR_SHARING_VIOLATION;
            }
        }
    }
}
"@
}
function Assert-CafeControllerStateLock([string]$Root,[IO.FileStream]$Lock){
    & $script:Core {param($r) Assert-CafeManagedPath $r -Directory} $Root
    $path=Join-Path $Root 'github-home-handoff.lock'
    if(-not $Lock -or -not $Lock.CanRead -or -not $Lock.CanWrite -or
       $Lock.Name -ine $path){throw 'Controller state handoff not held.'}
    & $script:Core {param($p) Assert-CafeManagedPath $p} $path
    if(-not [CafeLauncher.ControllerAutoReview.LockSharingWitness]::MatchesPath($Lock.SafeFileHandle,$path)){throw 'Controller state lock file identity changed.'}
    # A writable stream with the right name is not proof of exclusivity.
    # Reject independent read, write OR delete access while the exact caller handle
    # is held. Open-existing probes never alter bytes; only sharing-violation
    # evidence counts (access denied, missing/moved path, other I/O fail shut).
    # The authenticated native caller still must acquire FileShare.None.
    foreach($access in @([IO.FileAccess]::Read,[IO.FileAccess]::Write)){
        $probe=$null
        try{
            $probe=[IO.FileStream]::new($path,[IO.FileMode]::Open,$access,[IO.FileShare]::ReadWrite)
            throw 'Controller state handoff is shared.'
        }catch [IO.IOException]{
            if(($_.Exception.HResult -band 65535) -ne 32){throw 'Controller state handoff exclusivity unverified.'}
        }finally{if($probe){$probe.Dispose()}}
    }
    if(-not [CafeLauncher.ControllerAutoReview.LockSharingWitness]::DeleteSharingDenied($path)){throw 'Controller state handoff delete sharing unverified.'}
    if(-not [CafeLauncher.ControllerAutoReview.LockSharingWitness]::MatchesPath($Lock.SafeFileHandle,$path)){throw 'Controller state lock identity changed during witness.'}
}
function Get-CafeControllerStatePath([string]$Root){Join-Path $Root 'github-home-controller-selection.v1'}
function Get-CafeControllerClaimPath([string]$Root){Join-Path $Root 'github-home-controller-claim.v1'}
function Get-CafeControllerIntentPath([string]$Root){Join-Path $Root 'github-home-controller-intent.v1'}
function Protect-CafeControllerAutoRecord([string]$Root,[string]$Kind,$Record){
    $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Record -Depth 5 -Compress))
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerAuto-'+$Kind+'-v1|'+$Root.ToUpperInvariant())
    ,([Security.Cryptography.ProtectedData]::Protect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Read-CafeControllerAutoRecord([string]$Root,[string]$Path,[string]$Kind){
    $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 16KB)} $Path
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerAuto-'+$Kind+'-v1|'+$Root.ToUpperInvariant())
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    ConvertFrom-Json -InputObject ($script:Utf8.GetString($clear))
}
function Publish-CafeControllerAutoRecord([string]$Root,[string]$Path,[string]$Kind,$Record,[switch]$Replace){
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Path
    $temp=Join-Path $Root ('.controller-auto-'+[guid]::NewGuid().ToString('N'))
    $owned=$false
    try{
        $bytes=[byte[]](Protect-CafeControllerAutoRecord $Root $Kind $Record)
        $stream=[IO.FileStream]::new($temp,'CreateNew','Write','None')
        $owned=$true
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        if($Replace){[IO.File]::Replace($temp,$Path,[NullString]::Value)}else{[IO.File]::Move($temp,$Path)}
        $owned=$false
    }finally{if($owned){[IO.File]::Delete($temp)}}
}
function Assert-CafeControllerAutoIdentity($Identity){
    foreach($f in @('Digest','Pair')){
        if($Identity.$f -isnot [string] -or $Identity.$f -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid controller digest.'}
    }
    if($Identity.Owner -isnot [string] -or $Identity.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Identity.SourceSha -isnot [string] -or $Identity.SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid controller owner or source.'}
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Identity.Version
}
function Read-CafeControllerAutoSelection([string]$Root,[IO.FileStream]$Lock){
    Assert-CafeControllerStateLock $Root $Lock
    $record=Read-CafeControllerAutoRecord $Root (Get-CafeControllerStatePath $Root) 'Selection'
    if($record.Schema -ne 1 -or @($record.PSObject.Properties).Count -ne 8){throw 'Unexpected controller selection schema.'}
    Assert-CafeControllerAutoIdentity $record
    $active=& $script:Core {param($v) Get-CafeManagedVersion $v} $record.Version
    $high=& $script:Core {param($v) Get-CafeManagedVersion $v} $record.High
    if($high -lt $active){throw 'Controller replay floor is invalid.'}
    if($record.Pending){
        if(@($record.Pending.PSObject.Properties).Count -ne 4 -or $record.Pending.Id -cnotmatch '\A[a-f0-9]{32}\z' -or
           $record.Pending.Digest -cnotmatch '\A[a-f0-9]{64}\z' -or $record.Pending.Digest -ceq $record.Digest -or
           $record.Pending.Source -cnotmatch '\A[a-f0-9]{40}\z' -or $record.Pending.Version -cne $record.High -or
           $high -le $active){throw 'Invalid pending controller identity.'}
    }
    return $record
}
function Initialize-CafeControllerAutoSelection([string]$Root,[IO.FileStream]$Lock,$BootRecord,[string]$Pair,
    [IO.FileStream]$HeldCurrentImage,$CurrentProof,[scriptblock]$Gate){
    Assert-CafeControllerStateLock $Root $Lock
    if($CurrentProof.Status -cne 'HomeControllerProofVerified' -or $CurrentProof.MaintenanceV2 -isnot [bool] -or -not $CurrentProof.MaintenanceV2 -or
       $HeldCurrentImage.Name -ine (Join-Path $Root 'entry\CafeManagedUpdateHost.exe') -or
       $HeldCurrentImage.Length -lt 64 -or $HeldCurrentImage.Length -gt 8MB){throw 'Exact current proof and held controller required.'}
    $HeldCurrentImage.Position=0
    $digest=& $script:Core {param($h) Get-CafeManagedSHA (Read-CafeManagedExactStream $h ([int]$h.Length))} $HeldCurrentImage
    if($digest -cne $BootRecord.controller -or $digest -cne $CurrentProof.ControllerSha256){throw 'Current controller proof does not match enrolled image.'}
    $record=[ordered]@{Schema=1;Owner=$BootRecord.owner;Pair=$Pair;Version=$CurrentProof.Version;SourceSha=$CurrentProof.SourceSha;
        Digest=$digest;High=$CurrentProof.Version;Pending=$null}
    Assert-CafeControllerAutoIdentity $record
    $ok=& $Gate
    if($ok -isnot [bool] -or -not $ok){throw 'Controller bootstrap native gate refused.'}
    # Never infer a new floor if any prior automatic evidence survives.
    # Explicit independently authenticated offline recovery is separate.
    foreach($path in @((Get-CafeControllerClaimPath $Root),(Get-CafeControllerIntentPath $Root))){
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        if([IO.File]::Exists($path)){throw 'Prior controller state needs recovery.'}
    }
    if(@([IO.Directory]::EnumerateFiles($Root,'github-home-controller-attempt-*.v1',[IO.SearchOption]::TopDirectoryOnly)).Count){
        throw 'Controller attempt history exists; selection recovery required.'
    }
    # Create only. A missing or broken record cannot reset an existing floor.
    Publish-CafeControllerAutoRecord $Root (Get-CafeControllerStatePath $Root) 'Selection' $record
    Read-CafeControllerAutoSelection $Root $Lock
}
function New-CafeControllerAutoIntent([string]$Root,[IO.FileStream]$Lock,$Plan){
    Assert-CafeControllerStateLock $Root $Lock
    $state=Read-CafeControllerAutoSelection $Root $Lock
    if($state.Pending -or $Plan.Status -cne 'LocalHandoffPlanOnly' -or $Plan.Owner -cne $state.Owner -or
       $Plan.Pair -cne $state.Pair -or $Plan.CurrentSha -cne $state.Digest -or $Plan.CurrentVersion -cne $state.Version -or
       $Plan.CurrentSource -cne $state.SourceSha -or $Plan.CurrentHigh -cne $state.High){throw 'Controller intent does not match protected selection.'}
    $claim=Get-CafeControllerClaimPath $Root
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $claim
    if([IO.File]::Exists($claim)){throw 'Prior controller claim needs recovery.'}
    Publish-CafeControllerAutoRecord $Root (Get-CafeControllerIntentPath $Root) 'Intent' $Plan
}
function Claim-CafeControllerAutoIntent([string]$Root,[IO.FileStream]$Lock,$Parked,[long]$NowTicks){
    Assert-CafeControllerStateLock $Root $Lock
    $path=Get-CafeControllerIntentPath $Root
    $saved=Read-CafeControllerAutoRecord $Root $path 'Intent'
    # Normalize only the DPAPI-protected record for the pure planner.
    $plan=@{};foreach($p in $saved.PSObject.Properties){$plan[$p.Name]=$p.Value}
    $module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoUpdatePlan.psm1') -PassThru -DisableNameChecking
    if(-not (& $module {param($a,$b,$n) Test-CafeHomeControllerAutoHandoffPlan $a $b $n} $plan $Parked $NowTicks)){throw 'Parked intent rejected.'}
    $state=Read-CafeControllerAutoSelection $Root $Lock
    if($state.Pending -or $state.Owner -cne $plan.Owner -or $state.Pair -cne $plan.Pair -or
       $state.Digest -cne $plan.CurrentSha -or $state.Version -cne $plan.CurrentVersion -or
       $state.SourceSha -cne $plan.CurrentSource -or $state.High -cne $plan.CurrentHigh){throw 'Protected controller selection changed.'}
    if($plan.CandidateSha -cnotmatch '\A[a-f0-9]{64}\z' -or $plan.CandidateSource -cnotmatch '\A[a-f0-9]{40}\z' -or
       $plan.CandidateSha -ceq $state.Digest -or [version]$plan.CandidateVersion -le [version]$state.High){throw 'Controller trial identity rejected.'}
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $plan.CandidateVersion
    $claimed=Get-CafeControllerClaimPath $Root
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $claimed
    # Atomic one-use claim. Crash before floor update is blocked by the
    # retained claimed marker; adapter must refuse unresolved attempts.
    [IO.File]::Move($path,$claimed)
    $state.High=$plan.CandidateVersion
    $state.Pending=[ordered]@{Id=$plan.Id;Version=$plan.CandidateVersion;Source=$plan.CandidateSource;Digest=$plan.CandidateSha}
    Publish-CafeControllerAutoRecord $Root (Get-CafeControllerStatePath $Root) 'Selection' $state -Replace
    $plan
}
function Complete-CafeControllerAutoSelection([string]$Root,[IO.FileStream]$Lock,[string]$Id,[string]$Result,
    [string]$AuthenticatedCurrentDigest,[scriptblock]$Gate){
    Assert-CafeControllerStateLock $Root $Lock
    $state=Read-CafeControllerAutoSelection $Root $Lock
    if(-not $state.Pending -or $state.Pending.Id -cne $Id){throw 'No matching pending controller trial.'}
    $ok=& $Gate
    if($ok -isnot [bool] -or -not $ok){return 'ControllerSelectionRecoveryRequired'}
    if($Result -ceq 'ControllerConfirmedHealthy' -and $AuthenticatedCurrentDigest -ceq $state.Pending.Digest){
        $state.Digest=$state.Pending.Digest;$state.SourceSha=$state.Pending.Source;$state.Version=$state.Pending.Version
    }elseif($Result -cin @('PreviousControllerRestoredHealthy','PreviousControllerUnchangedHealthy') -and $AuthenticatedCurrentDigest -ceq $state.Digest){
        # Deliberately preserve attempted high water after restoration.
    }else{return 'ControllerSelectionRecoveryRequired'}
    $claim=Get-CafeControllerClaimPath $Root
    $claimed=Read-CafeControllerAutoRecord $Root $claim 'Intent'
    if($claimed.Id -cne $Id){throw 'Claim identity changed.'}
    $archive=Join-Path $Root ('github-home-controller-attempt-'+$Id+'.v1')
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
    $state.Pending=$null
    Publish-CafeControllerAutoRecord $Root (Get-CafeControllerStatePath $Root) 'Selection' $state -Replace
    [IO.File]::Move($claim,$archive)
    return 'ControllerSelectionCommitted'
}
# Called only by the authenticated local runtime after its actual guarded
# maintenance-specific transition, not the ordinary Quit menu/event.
function Write-CafeControllerAutoExitAck([string]$Root,[IO.FileStream]$Lock,$Plan,$Original,$Worker,[string]$Reason,[bool]$Quiesced){
    Assert-CafeControllerStateLock $Root $Lock
    $saved=Read-CafeControllerAutoRecord $Root (Get-CafeControllerIntentPath $Root) 'Intent'
    if($saved.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $saved.Id -cne $Plan.Id -or $saved.Owner -cne $Plan.Owner -or $saved.Pair -cne $Plan.Pair -or
       $saved.CurrentSha -cne $Plan.CurrentSha -or $saved.CandidateSha -cne $Plan.CandidateSha){throw 'Maintenance intent changed.'}
    $witness=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/native/CafeHomeControllerMaintenanceWitness.psm1') -PassThru -DisableNameChecking
    $ack=& $witness {param($p,$o,$w,$r,$q) New-CafeControllerMaintenanceAck $p $o $w $r $q} $saved $Original $Worker $Reason $Quiesced
    if(-not $ack){return 'MaintenanceExitNotAcknowledged'}
    $path=Join-Path $Root ('github-home-controller-ack-'+$saved.Id+'.v1')
    Publish-CafeControllerAutoRecord $Root $path 'MaintenanceAck' $ack
    return 'MaintenanceExitAcknowledged'
}
function Claim-CafeControllerAutoIntentAfterExit([string]$Root,[IO.FileStream]$Lock,$Parked,$Original,$Worker,[long]$NowTicks){
    Assert-CafeControllerStateLock $Root $Lock
    $saved=Read-CafeControllerAutoRecord $Root (Get-CafeControllerIntentPath $Root) 'Intent'
    if($saved.Id -cnotmatch '\A[a-f0-9]{32}\z'){throw 'Unexpected maintenance intent identity.'}
    $path=Join-Path $Root ('github-home-controller-ack-'+$saved.Id+'.v1')
    $ack=Read-CafeControllerAutoRecord $Root $path 'MaintenanceAck'
    $witness=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/native/CafeHomeControllerMaintenanceWitness.psm1') -PassThru -DisableNameChecking
    $ok=& $witness {param($p,$a,$o,$w,$n) Test-CafeControllerMaintenanceAck $p $a $o $w $n} $saved $ack $Original $Worker $NowTicks
    if($ok -isnot [bool] -or -not $ok){throw 'Exact maintenance acknowledgment and original exits not verified.'}
    Claim-CafeControllerAutoIntent $Root $Lock $Parked $NowTicks
}
# Under the existing real rebind handoff lock, re-authenticate the single
# claim immediately before staging. No caller-provided Boolean may replace
# owner/pair, exact observed route, current installed selection or proof.
function Test-CafeControllerAutoClaimForStage([string]$Root,[IO.FileStream]$Lock,[string]$Id,
    [string]$Owner,[string]$Pair,[string]$PreviousSha,[string]$ObservedRoute,[string]$CandidateVersion,
    [string]$CandidateSource,[string]$CandidateSha){
    try{
        Assert-CafeControllerStateLock $Root $Lock
        if($Id -cnotmatch '\A[a-f0-9]{32}\z'){return $false}
        $claim=Read-CafeControllerAutoRecord $Root (Get-CafeControllerClaimPath $Root) 'Intent'
        $state=Read-CafeControllerAutoSelection $Root $Lock
        $ackPath=Join-Path $Root ('github-home-controller-ack-'+$Id+'.v1')
        $ack=Read-CafeControllerAutoRecord $Root $ackPath 'MaintenanceAck'
        $now=[DateTime]::UtcNow.Ticks
        if($claim.Schema -ne 1 -or $claim.Status -cne 'LocalHandoffPlanOnly' -or
           $claim.Id -cne $Id -or $claim.Owner -cne $Owner -or $claim.Pair -cne $Pair -or
           $claim.CurrentSha -cne $PreviousSha -or $claim.CandidateVersion -cne $CandidateVersion -or
           $claim.CandidateSource -cne $CandidateSource -or $claim.CandidateSha -cne $CandidateSha -or
           $claim.Issued -gt $now -or $claim.Issued -lt ($now-[TimeSpan]::FromMinutes(5).Ticks) -or
           $state.Owner -cne $Owner -or $state.Pair -cne $Pair -or $state.Digest -cne $PreviousSha -or
           $state.Version -cne $claim.CurrentVersion -or $state.SourceSha -cne $claim.CurrentSource -or
           $state.High -cne $CandidateVersion -or -not $state.Pending -or $state.Pending.Id -cne $Id -or
           $state.Pending.Source -cne $CandidateSource -or $state.Pending.Digest -cne $CandidateSha -or
           $ack.Schema -ne 1 -or $ack.Id -cne $Id -or $ack.Owner -cne $Owner -or $ack.Pair -cne $Pair -or
           $ack.Controller -cne $PreviousSha -or $ack.Candidate -cne $CandidateSha -or
           $ack.Reason -cne 'ControllerMaintenance' -or $ack.Accepted -lt $claim.Issued -or $ack.Accepted -gt $now){return $false}
        $routeDigest=& $script:Core {param($r) Get-CafeManagedSHA ([Text.Encoding]::UTF8.GetBytes($r))} $ObservedRoute
        $selectionPath=Join-Path $Root 'github-home-update-state.v1'
        $selectionDigest=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 64KB)} $selectionPath
        return ($routeDigest -ceq $claim.Route -and $selectionDigest -ceq $claim.Selection)
    }catch{return $false}
}
function Use-CafeControllerAutoClaimForStage([string]$Root,[IO.FileStream]$Lock,[string]$Id,
    [string]$Owner,[string]$Pair,[string]$PreviousSha,[string]$ObservedRoute,[string]$CandidateVersion,
    [string]$CandidateSource,[string]$CandidateSha){
    try{
        if(-not(Test-CafeControllerAutoClaimForStage $Root $Lock $Id $Owner $Pair $PreviousSha $ObservedRoute $CandidateVersion $CandidateSource $CandidateSha)){return $false}
        $path=Join-Path $Root ('github-home-controller-stage-used-'+$Id+'.v1')
        $record=[ordered]@{Schema=1;Id=$Id;Owner=$Owner;Pair=$Pair;Previous=$PreviousSha;Candidate=$CandidateSha;Started=[DateTime]::UtcNow.Ticks}
        # Claim already consumed; stage itself is also one-shot under the
        # actual rebind lock. An exception after this marker is recovery, not
        # another automatic stage of the same candidate.
        Publish-CafeControllerAutoRecord $Root $path 'StageUsed' $record
        return $true
    }catch{return $false}
}
# No public exported commands; native host integration is a distinct gate.
# Safe pre-stage deferral is separate from a failed staged trial. The
# installer must supply unchanged exact protected file observations and
# re-authenticated local route; a plain Quit can never create this receipt.
function New-CafeControllerAutoDeferredReceipt([string]$Root,[IO.FileStream]$Lock,[string]$Id,
    [string]$Owner,[string]$Pair,[string]$Previous,[string]$Route,[string]$Version,[string]$Source,[string]$Candidate,[scriptblock]$Unchanged){
    try{
        if(-not(Test-CafeControllerAutoClaimForStage $Root $Lock $Id $Owner $Pair $Previous $Route $Version $Source $Candidate)){return 'AutoDeferralNotVerified'}
        $ok=& $Unchanged
        if($ok -isnot [bool] -or -not $ok){return 'AutoDeferralNotVerified'}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-controller-helper-migration.v1')){
            $p=Join-Path $Root $leaf
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $p
            if([IO.File]::Exists($p)){return 'AutoDeferralNotVerified'}
        }
        $claim=Read-CafeControllerAutoRecord $Root (Get-CafeControllerClaimPath $Root) Intent
        $hashes=@{}
        foreach($leaf in @('entry\CafeManagedUpdateHost.exe','github-home-active.v1','github-home-signin-recovery.v1','github-home-update-state.v1')){
            $p=Join-Path $Root $leaf
            $hashes[$leaf]=& $script:Core {param($f) Get-CafeManagedSHA (Read-CafeManagedBytes $f 8MB)} $p
        }
        if($hashes['entry\CafeManagedUpdateHost.exe'] -cne $Previous -or $hashes['github-home-update-state.v1'] -cne $claim.Selection){return 'AutoDeferralNotVerified'}
        $record=[ordered]@{Schema=1;Id=$Id;Owner=$Owner;Pair=$Pair;Prior=$Previous;Candidate=$Candidate;Route=$claim.Route;
            Selection=$claim.Selection;Observed=[DateTime]::UtcNow.Ticks;Hashes=$hashes}
        $path=Join-Path $Root ('github-home-controller-deferred-'+$Id+'.v1')
        Publish-CafeControllerAutoRecord $Root $path Deferred $record
        return 'AutoDeferralRecorded'
    }catch{return 'AutoDeferralNotVerified'}
}
function Test-CafeControllerAutoDeferredReceipt([string]$Root,[IO.FileStream]$Lock,[string]$Owner,[string]$Pair,[string]$Previous,[string]$Route,[switch]$AllowCommittedRecovery){
    try{
        Assert-CafeControllerStateLock $Root $Lock
        $claim=Read-CafeControllerAutoRecord $Root (Get-CafeControllerClaimPath $Root) Intent
        $state=Read-CafeControllerAutoSelection $Root $Lock
        if($claim.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $claim.Owner -cne $Owner -or $claim.Pair -cne $Pair -or
           $claim.CurrentSha -cne $Previous -or $state.Owner -cne $Owner -or $state.Pair -cne $Pair -or
           $state.Digest -cne $Previous -or $state.Version -cne $claim.CurrentVersion -or $state.SourceSha -cne $claim.CurrentSource -or
           $state.High -cne $claim.CandidateVersion){return}
        if($state.Pending){if($state.Pending.Id -cne $claim.Id -or $state.Pending.Digest -cne $claim.CandidateSha -or $state.Pending.Version -cne $claim.CandidateVersion -or $state.Pending.Source -cne $claim.CandidateSource){return}}
        elseif(-not $AllowCommittedRecovery){return}
        if((& $script:Core {param($r) Get-CafeManagedSHA ([Text.Encoding]::UTF8.GetBytes($r))} $Route) -cne $claim.Route){return}
        $receipt=Read-CafeControllerAutoRecord $Root (Join-Path $Root ('github-home-controller-deferred-'+$claim.Id+'.v1')) Deferred
        if($receipt.Schema -ne 1 -or $receipt.Id -cne $claim.Id -or $receipt.Owner -cne $Owner -or $receipt.Pair -cne $Pair -or
           $receipt.Prior -cne $Previous -or $receipt.Candidate -cne $claim.CandidateSha -or $receipt.Route -cne $claim.Route -or
           $receipt.Selection -cne $claim.Selection -or $receipt.Observed -lt $claim.Issued -or
           $receipt.Observed -gt ($claim.Issued+[TimeSpan]::FromMinutes(5).Ticks)){return}
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-controller-helper-migration.v1')){
            $p=Join-Path $Root $leaf
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $p
            if([IO.File]::Exists($p)){return}
        }
        foreach($leaf in @('entry\CafeManagedUpdateHost.exe','github-home-active.v1','github-home-signin-recovery.v1','github-home-update-state.v1')){
            $p=Join-Path $Root $leaf
            $expected=$receipt.Hashes.PSObject.Properties[$leaf].Value
            if(($expected -cnotmatch '\A[a-f0-9]{64}\z') -or (& $script:Core {param($f) Get-CafeManagedSHA (Read-CafeManagedBytes $f 8MB)} $p) -cne $expected){return}
        }
        $ack=Read-CafeControllerAutoRecord $Root (Join-Path $Root ('github-home-controller-ack-'+$claim.Id+'.v1')) MaintenanceAck
        if($ack.Schema -ne 1 -or $ack.Id -cne $claim.Id -or $ack.Owner -cne $Owner -or $ack.Pair -cne $Pair -or
           $ack.Controller -cne $Previous -or $ack.Candidate -cne $claim.CandidateSha -or $ack.Reason -cne 'ControllerMaintenance' -or
           $ack.Accepted -lt $claim.Issued -or $ack.Accepted -gt $receipt.Observed){return}
        return @{Id=$claim.Id;Candidate=$claim.CandidateSha}
    }catch{return}
}
# This private finalizer is called ONLY by the verified old runtime's fresh
# health callback. Keep the attempted high-water even if no image changed.
function Complete-CafeControllerAutoDeferredHealth([string]$Root,[IO.FileStream]$Lock,[string]$Owner,[string]$Pair,[string]$Previous,[string]$Route,[string]$Id,[scriptblock]$HealthGate){
    try{
        $proof=Test-CafeControllerAutoDeferredReceipt $Root $Lock $Owner $Pair $Previous $Route -AllowCommittedRecovery
        if(-not $proof -or $proof.Id -cne $Id){return 'AutoDeferralHealthRecoveryRequired'}
        $ok=& $HealthGate
        if($ok -isnot [bool] -or -not $ok){return 'AutoDeferralHealthRecoveryRequired'}
        $state=Read-CafeControllerAutoSelection $Root $Lock
        $archive=Join-Path $Root ('github-home-controller-attempt-deferred-'+$Id+'.v1')
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
        if([IO.File]::Exists($archive)){return 'AutoDeferralHealthRecoveryRequired'}
        if($state.Pending){
            $state.Pending=$null
            Publish-CafeControllerAutoRecord $Root (Get-CafeControllerStatePath $Root) Selection $state -Replace
        }
        [IO.File]::Move((Get-CafeControllerClaimPath $Root),$archive)
        return 'AutoDeferralCommitted'
    }catch{return 'AutoDeferralHealthRecoveryRequired'}
}
Export-ModuleMember -Function @()
