#Requires -Version 5.1
# Review-only native observation. Not imported by the runtime, controller,
# installer, or task. This module conveys no execution or recovery authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-CafeParentReviewPath([string]$Path) {
    try {
        if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or [IO.Path]::GetFullPath($Path) -ine $Path){return $false}
        for($piece=$Path;$piece;$piece=[IO.Path]::GetDirectoryName($piece)){
            $a=[IO.File]::GetAttributes($piece)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($a -band [IO.FileAttributes]::Directory) -ne ($piece -ine $Path)){return $false}
        }
        return $true
    }catch{return $false}
}
function Open-CafeHomeNativeParentLifetimeReview([string]$Root,[string]$ApprovedControllerSha256,[int]$WorkerId) {
    # Root/hash must originate from an authenticated boot receipt AND an
    # independently retained exact boot image/route binding in any eventual
    # adapter. A current-path digest alone does not prove the mapped image
    # bytes of a running process; this observer is never boot authority.
    # WorkerId is $PID in production, parameterized here
    # only so a disposable native fixture can inspect an inert child.
    if($ApprovedControllerSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $WorkerId -le 0){return}
    $self=$null;$identity=$null;$worker=$null;$parent=$null;$lease=$null;$keep=$false
    try {
        $self=[Diagnostics.Process]::GetCurrentProcess()
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $self.SessionId -le 0){return}
        $owner=$identity.User.Value
        if($owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){return}
        $entry=Join-Path $Root 'entry\CafeManagedUpdateHost.exe'
        $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        if(-not (Test-CafeParentReviewPath $entry) -or -not (Test-CafeParentReviewPath $powershell)){return}
        # Retain real kernel handles, not just numeric PIDs. Process.Handle
        # forces opening the exact object before matching CIM observation.
        $worker=[Diagnostics.Process]::GetProcessById($WorkerId);$null=$worker.Handle
        if($worker.HasExited -or $worker.Path -ine $powershell -or $worker.SessionId -ne $self.SessionId){return}
        $workerStart=$worker.StartTime.ToUniversalTime().Ticks
        $workerRow=Get-CimInstance Win32_Process -Filter ('ProcessId='+$WorkerId) -ErrorAction Stop
        if(-not $workerRow -or [int]$workerRow.ProcessId -ne $WorkerId -or
           (Invoke-CimMethod -InputObject $workerRow -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $owner){return}
        $parentId=[int]$workerRow.ParentProcessId
        if($parentId -le 0 -or $parentId -eq $WorkerId){return}
        $parent=[Diagnostics.Process]::GetProcessById($parentId);$null=$parent.Handle
        if($parent.HasExited -or $parent.Path -ine $entry -or $parent.SessionId -ne $self.SessionId){return}
        $parentStart=$parent.StartTime.ToUniversalTime().Ticks
        # A reused parent PID can never become the original parent of an
        # already existing child, even if it launches the same signed image.
        if($parentStart -ge $workerStart){return}
        $parentRow=Get-CimInstance Win32_Process -Filter ('ProcessId='+$parentId) -ErrorAction Stop
        if(-not $parentRow -or [int]$parentRow.ProcessId -ne $parentId -or
           (Invoke-CimMethod -InputObject $parentRow -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $owner){return}
        $lease=[IO.FileStream]::new($entry,'Open','Read','Read')
        if($lease.Length -lt 64 -or $lease.Length -gt 32MB){return}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($lease)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($actual -cne $ApprovedControllerSha256 -or $parent.HasExited -or $worker.HasExited -or
           $parent.StartTime.ToUniversalTime().Ticks -ne $parentStart -or $worker.StartTime.ToUniversalTime().Ticks -ne $workerStart){return}
        # The parent/worker objects and image lease remain held; no per-tick
        # WMI or hashing, no re-opening by PID if this witness expires.
        $lease.Position=0
        $w=[pscustomobject]@{State='VerifiedAlive';Parent=$parent;Worker=$worker;Image=$lease;
            ParentId=$parentId;WorkerId=$WorkerId;ParentStarted=$parentStart;WorkerStarted=$workerStart}
        $w|Add-Member -MemberType ScriptMethod -Name Dispose -Value {
            try{$this.Image.Dispose()}finally{try{$this.Parent.Dispose()}finally{$this.Worker.Dispose()}}
        }
        $keep=$true
        return $w
    }catch{return}
    finally{
        if($identity){$identity.Dispose()};if($self){$self.Dispose()}
        if(-not $keep){if($lease){$lease.Dispose()};if($worker){$worker.Dispose()};if($parent){$parent.Dispose()}}
    }
}
function Get-CafeHomeNativeParentLifetimeReview($Witness) {
    if(-not $Witness){return 'Unknown'}
    # Loss is terminal for this boot. Never recover authority by observing
    # a different process or by looking up a reused numeric PID.
    if($Witness.State -cin @('ParentExited','Unknown')){return $Witness.State}
    try{
        if($Witness.State -cne 'VerifiedAlive' -or $Witness.Parent.Id -ne $Witness.ParentId -or
           $Witness.Worker.Id -ne $Witness.WorkerId -or $Witness.Worker.HasExited){
            $Witness.State='Unknown'
        }elseif($Witness.Parent.HasExited){$Witness.State='ParentExited'}
    }catch{$Witness.State='Unknown'}
    return $Witness.State
}
function Get-CafeHomeNativeParentFenceReview(
    [ValidateSet('VerifiedAlive','ParentExited','Unknown')][string]$Parent,
    [bool]$ExistingReady,[bool]$InFlight,[bool]$ClaimInDoubt,[bool]$ReceiptPending) {
    # A pure review decision; the actual worker must apply it atomically
    # under its existing state/activity fence before and after each poll.
    $alive=$Parent -ceq 'VerifiedAlive'
    $occupied=$InFlight -or $ClaimInDoubt -or $ReceiptPending
    $admit=$alive -and $ExistingReady -and -not $occupied
    [pscustomobject]@{
        Parent=$Parent;AdvertiseReady=$admit;
        AdmitNewWork=$admit;PreserveExistingWork=$occupied;
        RequestGracefulOrdinaryExit=($Parent -ceq 'ParentExited' -and -not $InFlight -and -not $ClaimInDoubt -and -not $ReceiptPending)
    }
}
Export-ModuleMember -Function @()
