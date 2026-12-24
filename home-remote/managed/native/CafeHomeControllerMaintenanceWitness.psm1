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
Export-ModuleMember -Function @()
