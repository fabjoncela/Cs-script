# Fixed-function background status worker compiled into the trusted companion.
# Rendering code receives plain bounded rows only, never credentials or handles.
function Start-CafeCenterStatusJob([string]$Root,[long]$Now=[DateTime]::UtcNow.Ticks,[switch]$IncludeRetainedProof){
    $runspace=$null;$powershell=$null
    try{
        $functions=@('Test-CafeCenterFile','Read-CafeCenterJson','Get-CafeCenterField','Test-CafeCenterLiveAgent','Get-CafeCenterExactDigest','Get-CafeCenterPairTag','Get-CafeCenterBindingEntropy','Get-CafeCenterBoundHomeTrust','Test-CafeCenterLocalPathPresent','Get-CafeCenterCoreEntryTrust','New-CafeCenterStatusRow','Get-CafeCenterStatusAgent','Get-CafeCenterVerifiedStatus','Read-CafeCenterCoreEntryPlan','Get-CafeCenterStateFileDigest','Get-CafeCenterVerifiedCoreRuntimeStatus')
        $state=[Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        foreach($name in $functions){
            $fn=Get-Command $name -CommandType Function -ErrorAction Stop
            $state.Commands.Add([Management.Automation.Runspaces.SessionStateFunctionEntry]::new($name,$fn.Definition))
        }
        $runspace=[RunspaceFactory]::CreateRunspace($state)
        $runspace.Open()
        $powershell=[PowerShell]::Create();$powershell.Runspace=$runspace
        $null=$powershell.AddScript({
            param($root,$time,$deep)
            $ErrorActionPreference='Stop';Set-StrictMode -Version Latest
            $rows=@(Get-CafeCenterVerifiedStatus -Root $root -Now $time)
            # Deep retained proof is attempted only for a verified Core entry.
            # Home standalone/controller proof adapter remains independently reviewed.
            if($deep -and $rows.Count -eq 1 -and $rows[0].ReasonCode -ceq 'CoreEntryVerified'){
                $proof=Get-CafeCenterVerifiedCoreRuntimeStatus $root
                if($proof -isnot [string] -and $proof.Status -ceq 'CoreRuntimeVerified' -and $proof.Version -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){
                    $rows[0].Version=$proof.Version;$rows[0].VersionState='VerifiedRuntime';$rows[0].ReasonCode='CoreRuntimeVerified';$rows[0].Health='Active retained runtime proof verified';$rows[0].CheckedUtc=[DateTime]::UtcNow.ToString('o')
                }elseif($proof -is [string] -and $proof -cin @('CoreStateChanged','CoreRecoveryRequired','CoreClosureUnverified')){
                    $rows[0].Health='Managed state changed or needs review';$rows[0].ReasonCode=$proof
                }
            }
            $rows
        }.ToString()).AddArgument($Root).AddArgument($Now).AddArgument([bool]$IncludeRetainedProof)
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $invocation=$powershell.BeginInvoke()
        return @{Power=$powershell;Runspace=$runspace;Invocation=$invocation;Watch=$watch;Stopping=$null;Finished=$false}
    }catch{if($powershell){$powershell.Dispose()};if($runspace){$runspace.Dispose()};return}
}
function Read-CafeCenterStatusJob($Job,[switch]$Cancel){
    # Poll from WinForms timer. No blocking EndInvoke or Dispose before the
    # worker completes. Deadline affects the shown result, not a claim that the
    # native verifier has already exited. Caller must not launch a second job
    # until completion/cancellation cleanup is observed.
    if(-not $Job -or $Job.Finished){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
    if($Job.Stopping){
        if(-not $Job.Stopping.IsCompleted -or -not $Job.Invocation.IsCompleted){return [pscustomobject]@{Status='Stopping';Rows=@()}}
        try{$Job.Power.EndStop($Job.Stopping)}catch{}
        try{$null=$Job.Power.EndInvoke($Job.Invocation)}catch{}
        $Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true
        return [pscustomobject]@{Status='Unavailable';Rows=@()}
    }
    if($Cancel -or $Job.Watch.ElapsedMilliseconds -gt 15000){
        if(-not $Job.Invocation.IsCompleted){
            try{$Job.Stopping=$Job.Power.BeginStop($null,$null)}catch{}
            return [pscustomobject]@{Status='Stopping';Rows=@()}
        }
        try{$null=$Job.Power.EndInvoke($Job.Invocation)}catch{}
        $Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true
        return [pscustomobject]@{Status='Unavailable';Rows=@()}
    }
    if(-not $Job.Invocation.IsCompleted){return [pscustomobject]@{Status='Checking';Rows=@()}}
    try{
        $rows=@($Job.Power.EndInvoke($Job.Invocation))
        if($Job.Power.HadErrors -or $rows.Count -notin @(1,4)){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
        return [pscustomobject]@{Status='Checked';Rows=$rows}
    }catch{return [pscustomobject]@{Status='Unavailable';Rows=@()}}
    finally{$Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true}
}
