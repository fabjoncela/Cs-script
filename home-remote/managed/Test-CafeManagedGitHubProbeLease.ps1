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
        [Console]::Out.WriteLine(`$reply);[Console]::Out.Flush();for(`$i=0;`$i -lt 256;`$i++){if([Console]::In.Read() -eq -1){break}}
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
            param($held,$receipt,$child)
            $p=[Diagnostics.Process]::GetProcessById([int]$receipt.ProcessId)
            try{
                if($p.HasExited -or $p.StartTime.ToUniversalTime().Ticks -ne $receipt.ProcessStartedUtcTicks -or
                   $held.Disposal.Value -ne ($test.Calls)){throw 'Controller callback lost the candidate before check-in.'}
                $child.StandardInput.Write([char]0xFEFF)
                $child.StandardInput.Flush()
                Start-Sleep -Milliseconds 75
                if($child.HasExited){throw 'A pipe preamble must not release the candidate.'}
                $test.Id=$p.Id;$test.Calls++
                return $test.Expected
            }finally{$p.Dispose()}
        }.GetNewClosure()
        $args=@{HomeTrust=@{};PairedUserSid='S-1-5-21-1-2-3-1001';ConfirmExclusiveHandoff={$true};
            ExplicitConsent=$true;Confirm=$false;WhileCheckedIn=$whileLive}
        $receipt=Invoke-CafeVerifiedHomeCheckInProbe @args -Verbose
        if($receipt -is [string] -or $receipt.Status -cne 'PairedCheckInProbePassed' -or $test.Calls -ne 1 -or
            $script:FixtureDisposed.Value -ne 1 -or (Get-Process -Id $test.Id -ErrorAction SilentlyContinue)){
            throw "Expected verified live check-in and clean exit on pipe close. Result: $receipt"
        }
        $test.Expected=$false
        if((Invoke-CafeVerifiedHomeCheckInProbe @args) -cne 'ProbeRejected' -or $test.Calls -ne 2 -or
           $script:FixtureDisposed.Value -ne 2 -or (Get-Process -Id $test.Id -ErrorAction SilentlyContinue)){
            throw 'Rejected callback did not safely close the candidate.'
        }
        $root=[IO.Path]::GetDirectoryName($agent)
        $script:FixtureSwitch=@{Root=$root;RouteCalls=0;ReceiptWrites=0;Reject=$false;OldRestarts=0;Child=0}
        function script:Get-CafeHomeSignInJournalContext {
            return @{Root=$script:FixtureSwitch.Root;File=(Join-Path $script:FixtureSwitch.Root 'fixture-journal')}
        }
        function script:Test-CafeGitHubHomeInstallerPreflight {return 'PreflightVerified'}
        function script:Connect-CafePublishedHomeSignIn {
            param($IsIdleAndOwnsRoutes,$ReadPairedHealth,$CandidateProcessId,$CandidateStartUtcTicks)
            $pulse=& $ReadPairedHealth $null
            if(-not $pulse -or $pulse.ProcessId -ne $CandidateProcessId -or
                $pulse.ProcessStartedUtcTicks -ne $CandidateStartUtcTicks){throw 'No fresh candidate at startup switch.'}
            $script:FixtureSwitch.RouteCalls++
            $script:FixtureSwitch.Child=$CandidateProcessId
            if($script:FixtureSwitch.Reject){return 'RouteNeedsRecovery'}
            return 'ManagedRouteVerified'
        }
        function script:Invoke-CafeGitHubHomeSignInRoute {return 'LegacyRouteVerified'}
        function script:Write-CafeGitHubHomeBootReceipt {
            if(Get-Process -Id $script:FixtureSwitch.Child -ErrorAction SilentlyContinue){throw 'Probe retained the lease after connection test.'}
            $script:FixtureSwitch.ReceiptWrites++
        }
        $changes=$script:FixtureSwitch
        $local=@{IsIdleAndOwnsRoutes={$true};CaptureLegacy={@{Found=$true}};ParkLegacy={$true}
            RestoreLegacy={if(Get-Process -Id $changes.Child -ErrorAction SilentlyContinue){return $false}; $changes.OldRestarts++; return $true}.GetNewClosure()}
        $policy=@{PairedUserSid='S-1-5-21-1-2-3-1001';Version='2026.12.22.2';MinimumVersion='2026.12.22.1';
            ApprovedSourceSha=('1'*40);VerifierPath='unused';TrustedRootPath='unused';IndependentVerifierSha256=('2'*64);
            IndependentRootSha256=('3'*64);ApprovedLegacyArgumentsSha256=('4'*64);AuthenticatedControllerSha256=('5'*64)}
        $result=Invoke-CafePublishedHomeFirstSwitch -Policy $policy -Local $local -UseHeldCheckIn -ExplicitConsent -Confirm:$false
        if($result -cne 'ManagedRouteVerified' -or $changes.RouteCalls -ne 1 -or $changes.ReceiptWrites -ne 1){
            throw "Held check-in was not connected to the startup switch: $result"
        }
        $changes.Reject=$true
        $result=Invoke-CafePublishedHomeFirstSwitch -Policy $policy -Local $local -UseHeldCheckIn -ExplicitConsent -Confirm:$false
        if($result -cne 'LegacyRestored' -or $changes.RouteCalls -ne 2 -or $changes.ReceiptWrites -ne 1 -or $changes.OldRestarts -ne 1){
            throw "Rejected held check-in did not roll back safely: $result"
        }
    } $file
    'PASS: Windows child held the verified check-in open, then exited cleanly on controller close; no live pairing or network used.'
}finally{
    [IO.File]::Delete($file)
    foreach($name in @('github-home-handoff.lock','github-home-handoff.pending','activity.lock','fixture-journal')){
        [IO.File]::Delete((Join-Path $folder $name))
    }
    [IO.Directory]::Delete($folder,$false)
}

