
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking

function Read-CafeStarterProbeLine([IO.Stream]$Stream,[int]$Limit,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutMs=5000){
    $buffer=[byte[]]::new(1)
    $result=[Text.StringBuilder]::new()
    for($i=0;$i -le $Limit;$i++){
        $remaining=[Math]::Max(1,$TimeoutMs-[int]$Clock.ElapsedMilliseconds)
        $task=$Stream.ReadAsync($buffer,0,1)
        if(-not $task.Wait($remaining) -or $task.Result -ne 1 -or $buffer[0] -gt 127){return}
        if($buffer[0] -eq 10){return $result.ToString().TrimEnd([char]13)}
        [void]$result.Append([char]$buffer[0])
    }
}

function Invoke-CafeStarterNativeProbeAtHeldFile([IO.FileStream]$Held,[string]$Version,[string]$Digest,[switch]$Fixture,[hashtable]$FixtureTrace){
    # Private fixture seam: no command line, process selector or arbitrary
    # arguments can be supplied by a remote request.
    $child=$null
    if(-not $Fixture){$FixtureTrace=$null}
    try{
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
        if(-not $Held -or -not $Held.CanRead -or $Held.CanWrite -or $Held.Length -lt 128 -or $Held.Length -gt 12MB -or
           $Digest -cnotmatch '\A[a-f0-9]{64}\z'){return 'NotVerified'}
        $path=$Held.Name
        $expected=if($Fixture){'CafeHomeStartBroker.ReadinessFixture.exe'}else{'CafeHomeStartBroker.exe'}
        if([IO.Path]::GetFileName($path) -cne $expected){return 'NotVerified'}
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        $Held.Position=0
        try{$found=& $script:Core {param($f) Get-CafeManagedSHA (Read-CafeManagedExactStream $f ([int]$f.Length))} $Held}
        finally{$Held.Position=0}
        if($found -cne $Digest){return 'NotVerified'}
        $bytes=[byte[]]::new(32)
        $rng=[Security.Cryptography.RandomNumberGenerator]::Create()
        try{$rng.GetBytes($bytes)}finally{$rng.Dispose()}
        $nonce=[BitConverter]::ToString($bytes).Replace('-','').ToLowerInvariant()
        $start=[Diagnostics.ProcessStartInfo]::new($path,'--prepare-check')
        $start.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
        $start.UseShellExecute=$false
        $start.CreateNoWindow=$true
        $start.RedirectStandardInput=$true
        $start.RedirectStandardOutput=$true
        $start.RedirectStandardError=$true
        $start.EnvironmentVariables.Clear()
        $windows=[IO.Path]::GetDirectoryName([Environment]::SystemDirectory)
        $start.EnvironmentVariables['SystemRoot']=$windows
        $start.EnvironmentVariables['WINDIR']=$windows
        $start.EnvironmentVariables['LOCALAPPDATA']=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $before=[DateTime]::UtcNow
        $clock=[Diagnostics.Stopwatch]::StartNew()
        if($FixtureTrace){$FixtureTrace.Phase='ProcessStart'}
        $child=[Diagnostics.Process]::Start($start)
        if(-not $child){return 'ProbeFailed'}
        if($FixtureTrace){$FixtureTrace.Phase='SendNonce'}
        $wire=[Text.Encoding]::ASCII.GetBytes(('CafeHomeStarterPrepare-v1:'+$nonce+[char]10))
        $child.StandardInput.BaseStream.Write($wire,0,$wire.Length)
        $child.StandardInput.BaseStream.Flush()
        if($FixtureTrace){$FixtureTrace.Phase='ReadProof'}
        $line=Read-CafeStarterProbeLine $child.StandardOutput.BaseStream 200 $clock
        $pidText=$child.Id.ToString([Globalization.CultureInfo]::InvariantCulture)
        $expectedLine=@('CafeHomeStarterProbe-v1',$nonce,$Version,$pidText,$Digest) -join '|'
        if($line -cne $expectedLine){return 'ProbeFailed'}
        if($FixtureTrace){$FixtureTrace.Phase='HeldChildIdentity'}
        if($child.HasExited -or $child.MainModule.FileName -ine $path -or
           $child.StartTime.ToUniversalTime() -lt $before.AddSeconds(-1)){return 'ProbeFailed'}
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{if($child.SessionId -ne $self.SessionId){return 'ProbeFailed'}}finally{$self.Dispose()}
        if($FixtureTrace){$FixtureTrace.Phase='AcknowledgeIdentity'}
        $ok=[Text.Encoding]::ASCII.GetBytes(('OK'+[char]10))
        $child.StandardInput.BaseStream.Write($ok,0,$ok.Length)
        $child.StandardInput.BaseStream.Flush()
        if(-not $child.WaitForExit(3000) -or $child.ExitCode -ne 0){return 'ProbeFailed'}
        return 'NativeProbeVerifiedNotActivated'
    }catch{if($FixtureTrace){$FixtureTrace.ErrorType=$_.Exception.GetType().Name};return 'ProbeFailed'}
    finally{
        if($child){
            try{$child.StandardInput.Close()}catch{}
            try{if(-not $child.WaitForExit(750)){$child.Kill();$null=$child.WaitForExit(2000)}}catch{}
            if($FixtureTrace){try{if($child.HasExited){$FixtureTrace.ExitCode=$child.ExitCode}}catch{}}
            $child.Dispose()
        }
    }
}

function Invoke-CafeHeldStarterReadinessProbe($Seed,[scriptblock]$StillOwnsDormantRoute) {
    if(-not $Seed -or $Seed.Status -cne 'DormantSeedProofVerifiedHeld' -or $Seed.Family -cne 'Starter' -or
       -not (& $StillOwnsDormantRoute) -or $Seed.Exe -isnot [IO.FileStream]){return 'NotVerified'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $expected=Join-Path $local ('CafeLauncher\Managed\HomeStarter\slots\'+$Seed.Version+'\CafeHomeStartBroker.exe')
    if($Seed.Exe.Name -ine $expected -or @($Seed.Handles|Where-Object {$_ -eq $Seed.Exe}).Count -ne 1){return 'NotVerified'}
    $result=Invoke-CafeStarterNativeProbeAtHeldFile $Seed.Exe $Seed.Version $Seed.ExeSha
    if(-not (& $StillOwnsDormantRoute)){return 'NotVerified'}
    return $result
}

function Invoke-CafeHeldStarterNativeTrial($Seed,[string]$Nonce,[scriptblock]$StillOwnsDormantRoute,[string]$ExpectedPairTag,[hashtable]$Tracking){
    $child=$null
    if($Tracking){$Tracking.SpawnInitiated=$false;$Tracking.Terminated=$false}
    try{
        if(-not $Seed -or $Seed.Status -cnotin @('DormantSeedProofVerifiedHeld','RetainedStarterProofVerifiedHeld') -or $Seed.Family -cne 'Starter' -or
           $Nonce -cnotmatch '\A[a-f0-9]{64}\z' -or -not (& $StillOwnsDormantRoute) -or
           $Seed.Exe -isnot [IO.FileStream] -or -not $Seed.Exe.CanRead -or $Seed.Exe.CanWrite){return}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $path=Join-Path $local ('CafeLauncher\Managed\HomeStarter\slots\'+$Seed.Version+'\CafeHomeStartBroker.exe')
        if($Seed.Exe.Name -ine $path -or -not [CafeBootstrapIdentity]::SingleRegular($Seed.Exe.SafeFileHandle)){return}
        $start=[Diagnostics.ProcessStartInfo]::new($path,'--trial-check')
        $start.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
        $start.UseShellExecute=$false
        $start.CreateNoWindow=$true
        $start.RedirectStandardInput=$true
        $start.RedirectStandardOutput=$true
        $start.EnvironmentVariables.Clear()
        $windows=[IO.Path]::GetDirectoryName([Environment]::SystemDirectory)
        foreach($entry in @('SystemRoot','WINDIR')){$start.EnvironmentVariables[$entry]=$windows}
        $start.EnvironmentVariables['LOCALAPPDATA']=$local
        $start.EnvironmentVariables['TEMP']=[IO.Path]::GetTempPath()
        $start.EnvironmentVariables['TMP']=$start.EnvironmentVariables['TEMP']
        if($Tracking){$Tracking.SpawnInitiated=$true}
        $child=[Diagnostics.Process]::Start($start)
        if(-not $child){return}
        $process=[Diagnostics.Process]::GetCurrentProcess()
        try{if($child.SessionId -ne $process.SessionId -or $child.MainModule.FileName -ine $path){return}}
        finally{$process.Dispose()}
        $wire=[Text.Encoding]::ASCII.GetBytes(($Nonce+[char]10))
        $child.StandardInput.BaseStream.Write($wire,0,$wire.Length)
        $child.StandardInput.BaseStream.Flush()
        $child.StandardInput.Close()
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $line=Read-CafeStarterProbeLine $child.StandardOutput.BaseStream 340 $clock -TimeoutMs 50000
        $pidText=$child.Id.ToString([Globalization.CultureInfo]::InvariantCulture)
        $paired=if($Seed.Status -ceq 'DormantSeedProofVerifiedHeld'){$Seed.Receipt.pairTag}else{$ExpectedPairTag}
        if($paired -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $expected=@('CafeHomeStarterTrialReady-v1',$Nonce,$Seed.Version,$pidText,$Seed.ExeSha,$Seed.SourceSha,$paired) -join '|'
        if($line -cne $expected -or -not $child.WaitForExit(1500) -or $child.ExitCode -ne 0 -or -not (& $StillOwnsDormantRoute)){return}
        return @{Status='ObservedExactStarterReceiverReady';Nonce=$Nonce;Version=$Seed.Version;SourceSha=$Seed.SourceSha;
            ExeSha=$Seed.ExeSha;PairTag=$paired;ReadyWithoutStart=$true}
    }catch{return}
    finally{
        if($child){
            $forcedCleanup=$false
            try{$forcedCleanup=-not $child.HasExited}catch{$forcedCleanup=$true}
            try{if(-not $child.HasExited){$child.Kill();$null=$child.WaitForExit(2000)}}catch{}
            if($Tracking -and -not $forcedCleanup){try{$Tracking.Terminated=$child.HasExited}catch{}}
            $child.Dispose()
        }
    }
}

Export-ModuleMember -Function @()
