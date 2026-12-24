#Requires -Version 5.1
# Exact local maintenance-exit witness. Private dormant primitives, not a
# command surface and not permission to launch, stop, or replace a process.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function New-CafeControllerExitWitness([Diagnostics.Process]$Process,[string]$ExpectedFile,[string]$ExpectedHash){
    if(-not $Process -or $Process.HasExited -or $Process.Path -ine $ExpectedFile -or
       $ExpectedHash -cnotmatch '\A[a-f0-9]{64}\z' -or $Process.SessionId -lt 1){throw 'Original process identity not verified.'}
    # Keep an actual process object/handle, never poll ID alone after exit.
    $null=$Process.Handle
    if((Get-FileHash -LiteralPath $ExpectedFile -Algorithm SHA256).Hash.ToLowerInvariant() -cne $ExpectedHash){throw 'Original controller bytes changed.'}
    [pscustomobject]@{Id=$Process.Id;Started=$Process.StartTime.ToUniversalTime().Ticks;Session=$Process.SessionId;Hash=$ExpectedHash;Process=$Process}
}
function New-CafeControllerMaintenanceAck($Plan,$Original,$Worker,[string]$Reason,[bool]$Quiesced){
    # Only a verified runtime callback after it acquired the activity
    # fence, rechecked idle and entered its single Quitting transition may
    # issue this acknowledgment. Manual Quit/Off is never this reason.
    if($Reason -cne 'ControllerMaintenance' -or -not $Quiesced -or
       $Plan.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $Plan.CurrentSha -cne $Original.Hash -or
       $Plan.SessionId -ne $Original.Session -or $Worker.Session -ne $Original.Session -or
       $Original.Id -le 0 -or $Worker.Id -le 0 -or $Worker.Id -eq $Original.Id -or
       $Original.Started -le 0 -or $Worker.Started -lt $Original.Started){return}
    [ordered]@{Schema=1;Id=$Plan.Id;Owner=$Plan.Owner;Pair=$Plan.Pair;Controller=$Plan.CurrentSha;
        Candidate=$Plan.CandidateSha;Session=$Original.Session;OriginalId=$Original.Id;OriginalStarted=$Original.Started;
        WorkerId=$Worker.Id;WorkerStarted=$Worker.Started;Reason='ControllerMaintenance';Accepted=[DateTime]::UtcNow.Ticks}
}
function Test-CafeControllerMaintenanceAck($Plan,$Ack,$Original,$Worker,[long]$NowTicks){
    try{
        if(-not $Ack -or $Ack.Schema -ne 1 -or $Ack.Reason -cne 'ControllerMaintenance' -or
           $Ack.Id -cne $Plan.Id -or $Ack.Owner -cne $Plan.Owner -or $Ack.Pair -cne $Plan.Pair -or
           $Ack.Controller -cne $Plan.CurrentSha -or $Ack.Candidate -cne $Plan.CandidateSha -or
           $Ack.Session -ne $Plan.SessionId -or $Ack.OriginalId -ne $Original.Id -or
           $Ack.OriginalStarted -ne $Original.Started -or $Ack.WorkerId -ne $Worker.Id -or
           $Ack.WorkerStarted -ne $Worker.Started -or $Ack.Accepted -lt $Plan.Issued -or
           $Ack.Accepted -gt $NowTicks -or $NowTicks -gt ($Plan.Issued+[TimeSpan]::FromMinutes(5).Ticks)){return $false}
        # The original and worker handles must belong to the exact original
        # witness. No guessed process name, PID reuse or forced termination.
        return ($Original.Process.Id -eq $Original.Id -and $Worker.Process.Id -eq $Worker.Id -and
                $Original.Process.HasExited -and $Worker.Process.HasExited)
    }catch{return $false}
}
# True Windows parent/child witness, independently reconstructed by helper
# while both original processes are still alive. No process start/stop here.
function Open-CafeControllerMaintenanceProcessPair([string]$Root,[string]$Owner,[int]$Session,
    [int]$ControllerId,[long]$ControllerStarted,[int]$WorkerId,[long]$WorkerStarted,[string]$ControllerSha){
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Session -le 0 -or
       $ControllerId -le 0 -or $WorkerId -le 0 -or $ControllerId -eq $WorkerId -or
       $ControllerStarted -le 0 -or $WorkerStarted -lt $ControllerStarted -or $ControllerSha -cnotmatch '\A[a-f0-9]{64}\z'){return}
    $controller=$null;$worker=$null;$lease=$null;$keep=$false
    try{
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $identity.User.Value -cne $Owner){return}}finally{$identity.Dispose()}
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{if($self.SessionId -ne $Session){return}}finally{$self.Dispose()}
        $entry=Join-Path $Root 'entry\CafeManagedUpdateHost.exe'
        $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        foreach($path in @($entry,$powershell)){
            if($path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or [IO.Path]::GetFullPath($path) -ine $path){return}
            for($piece=$path;$piece;$piece=[IO.Path]::GetDirectoryName($piece)){
                $attributes=[IO.File]::GetAttributes($piece)
                if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
                   [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($piece -ine $path)){return}
            }
        }
        # Open exact processes and force acquisition of genuine OS handles
        # before checking the WMI parent/owner observations.
        $controller=[Diagnostics.Process]::GetProcessById($ControllerId)
        $worker=[Diagnostics.Process]::GetProcessById($WorkerId)
        $null=$controller.Handle;$null=$worker.Handle
        if($controller.HasExited -or $worker.HasExited -or $controller.Path -ine $entry -or $worker.Path -ine $powershell -or
           $controller.SessionId -ne $Session -or $worker.SessionId -ne $Session -or
           $controller.StartTime.ToUniversalTime().Ticks -ne $ControllerStarted -or
           $worker.StartTime.ToUniversalTime().Ticks -ne $WorkerStarted){return}
        $parent=Get-CimInstance Win32_Process -Filter ('ProcessId='+$ControllerId) -ErrorAction Stop
        $child=Get-CimInstance Win32_Process -Filter ('ProcessId='+$WorkerId) -ErrorAction Stop
        if(-not $parent -or -not $child -or [int]$child.ParentProcessId -ne $ControllerId -or
           (Invoke-CimMethod -InputObject $parent -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $Owner -or
           (Invoke-CimMethod -InputObject $child -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $Owner){return}
        $lease=[IO.FileStream]::new($entry,'Open','Read','Read')
        if($lease.Length -lt 64 -or $lease.Length -gt 8MB){return}
        $hash=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($hash.ComputeHash($lease)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
        if($actual -cne $ControllerSha -or $controller.HasExited -or $worker.HasExited){return}
        $lease.Position=0
        $result=[pscustomobject]@{
            Owner=$Owner;Session=$Session;Entry=$entry;ControllerImage=$lease;
            Original=@{Id=$ControllerId;Started=$ControllerStarted;Session=$Session;Hash=$ControllerSha;Process=$controller};
            Worker=@{Id=$WorkerId;Started=$WorkerStarted;Session=$Session;Process=$worker}}
        $result|Add-Member ScriptMethod Dispose {try{$this.ControllerImage.Dispose()}finally{try{$this.Original.Process.Dispose()}finally{$this.Worker.Process.Dispose()}}}
        $keep=$true
        return $result
    }catch{return}
    finally{if(-not $keep){if($lease){$lease.Dispose()};if($controller){$controller.Dispose()};if($worker){$worker.Dispose()}}}
}
Export-ModuleMember -Function @()
