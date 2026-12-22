#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -Force -DisableNameChecking
$folder=Join-Path ([IO.Path]::GetTempPath()) ('CafeProbeLease-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
$file=Join-Path $folder 'HomeRemote.ps1'
$fixture=@"
param(`$Mode,`$PackageHash,`$ManagedVersion,`$GitHubProbeNonce,[switch]`$GitHubProbeHold)
`$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    `$reply=[ordered]@{nonce=`$GitHubProbeNonce;BuildVersion=`$ManagedVersion;AgentSha256=`$PackageHash;ProcessId=`$PID;
        ProcessStartedUtcTicks=`$self.StartTime.ToUniversalTime().Ticks;
        LastSuccessfulPollUtcTicks=[DateTime]::UtcNow.Ticks;Connected=`$true}|ConvertTo-Json -Compress
    if(`$GitHubProbeHold){
        [Console]::Out.WriteLine(`$reply);[Console]::Out.Flush();[void][Console]::In.Read()
    }else{`$reply}
}finally{`$self.Dispose()}
"@
try{
    [IO.File]::WriteAllText($file,$fixture,[Text.UTF8Encoding]::new($false))
    & $m {
        param($agent)
        $script:FixtureProbeAgent=$agent
        $script:FixtureDisposed=@{Value=0}
        function script:Test-CafeHomeHandoffOwner {return $true}
        function script:Test-CafeManagedCS2Idle {return $true}
        function script:Open-CafePublishedGitHubRuntimeSlot {
            $result=[pscustomobject]@{Status='RetainedProofVerifiedHeld';AgentPath=$script:FixtureProbeAgent;Version='2026.12.22.2';
                SourceSha=('1'*40);Disposal=$script:FixtureDisposed}
            $result|Add-Member -MemberType ScriptMethod -Name Dispose -Value {$this.Disposal.Value++}
            return $result
        }
        $test=@{Id=0;Calls=0;Expected=$true}
        $whileLive={
            param($held,$receipt)
            $p=[Diagnostics.Process]::GetProcessById([int]$receipt.ProcessId)
            try{
                if($p.HasExited -or $p.StartTime.ToUniversalTime().Ticks -ne $receipt.ProcessStartedUtcTicks -or
                   $held.Disposal.Value -ne ($test.Calls)){throw 'Controller callback lost the candidate before check-in.'}
                $test.Id=$p.Id;$test.Calls++
                return $test.Expected
            }finally{$p.Dispose()}
        }.GetNewClosure()
        $args=@{HomeTrust=@{};PairedUserSid='S-1-5-21-1-2-3-1001';ConfirmExclusiveHandoff={$true};
            ExplicitConsent=$true;Confirm=$false;WhileCheckedIn=$whileLive}
        $receipt=Invoke-CafeVerifiedHomeCheckInProbe @args
        if($receipt -is [string] -or $receipt.Status -cne 'PairedCheckInProbePassed' -or $test.Calls -ne 1 -or
            $script:FixtureDisposed.Value -ne 1 -or (Get-Process -Id $test.Id -ErrorAction SilentlyContinue)){
            throw "Expected verified live check-in and clean exit on pipe close. Result: $receipt"
        }
        $test.Expected=$false
        if((Invoke-CafeVerifiedHomeCheckInProbe @args) -cne 'ProbeRejected' -or $test.Calls -ne 2 -or
           $script:FixtureDisposed.Value -ne 2 -or (Get-Process -Id $test.Id -ErrorAction SilentlyContinue)){
            throw 'Rejected callback did not safely close the candidate.'
        }
    } $file
    'PASS: Windows child held the verified check-in open, then exited cleanly on controller close; no live pairing or network used.'
}finally{
    [IO.File]::Delete($file)
    [IO.Directory]::Delete($folder,$false)
}

