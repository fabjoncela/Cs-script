# Review-only fixed Home status transport, called by an independently admitted
# companion host. Do not dot-source this loose file into installed Center.
# The caller must independently authenticate the exact controller capability
# pin from reviewed immutable proof before passing it; this file is not a grant.
function ConvertFrom-CafeCenterHomeTransportOutput([string]$Output,[bool]$ErrorPresent,[int]$ExitCode,[string]$ExpectedController){
    if($ErrorPresent -or $ExitCode -ne 0 -or $Output.Length -gt 514){return}
    # The native producer adds exactly one line break. Reject extra lines,
    # whitespace, output prefixes/suffixes and malformed/private properties.
    if($Output.EndsWith("`r`n",[StringComparison]::Ordinal)){$closed=$Output.Substring(0,$Output.Length-2)}
    elseif($Output.EndsWith("`n",[StringComparison]::Ordinal)){$closed=$Output.Substring(0,$Output.Length-1)}
    else{return}
    if(-not (ConvertFrom-CafeCenterHomeStatusReceipt $closed $ExpectedController)){return}
    return $closed
}

function Read-CafeCenterFixedHomeStatusProcess([IO.FileStream]$HeldController,[string]$ExpectedController){
    # Exact fixed local path and proof-held file only. No caller-selectable
    # command, arguments, working directory, script, shell, or trust policy.
    $expected=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe'
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not $HeldController -or -not $HeldController.CanRead -or $HeldController.CanWrite -or $HeldController.Name -ine $expected -or
       $ExpectedController -cnotmatch '\A[a-f0-9]{64}\z' -or (Get-CafeCenterExactDigest $HeldController 8MB) -cne $ExpectedController){return}
    $process=$null;$clock=[Diagnostics.Stopwatch]::StartNew()
    try{
        $info=[Diagnostics.ProcessStartInfo]::new($expected,'--home-status')
        $info.WorkingDirectory=[IO.Path]::GetDirectoryName($expected);$info.UseShellExecute=$false;$info.CreateNoWindow=$true
        $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
        $info.StandardOutputEncoding=[Text.UTF8Encoding]::new($false,$true)
        $info.StandardErrorEncoding=[Text.UTF8Encoding]::new($false,$true)
        $process=[Diagnostics.Process]::Start($info)
        if(-not $process){return}
        # Only bounded character buffers. No ReadToEnd or raw stderr capture.
        # Producer's own child timeout is 10s; caller allows 13s end-to-end.
        $stderrBuffer=[char[]]::new(1)
        $errorRead=$process.StandardError.ReadAsync($stderrBuffer,0,1)
        $buffer=[char[]]::new(515);$count=0
        while($count -lt $buffer.Length){
            $left=13000-[int]$clock.ElapsedMilliseconds
            if($left -le 0){return}
            $read=$process.StandardOutput.ReadAsync($buffer,$count,$buffer.Length-$count)
            if(-not $read.Wait($left)){return}
            if($read.Result -eq 0){break}
            $count+=$read.Result
        }
        if($count -gt 514){return}
        $left=13000-[int]$clock.ElapsedMilliseconds
        if($left -le 0 -or -not $process.WaitForExit($left)){return}
        $left=13000-[int]$clock.ElapsedMilliseconds
        if($left -le 0 -or -not $errorRead.Wait($left)){return}
        if((Get-CafeCenterExactDigest $HeldController 8MB) -cne $ExpectedController){return}
        return ConvertFrom-CafeCenterHomeTransportOutput ([string]::new($buffer,0,$count)) ($errorRead.Result -ne 0) $process.ExitCode $ExpectedController
    }catch{return}
    finally{
        # Only this exact newly-started read-only status helper, never a
        # process name or unverified existing Controller/Agent. Its own
        # native producer bounds and cleans up its child separately.
        if($process){try{if(-not $process.HasExited){$process.Kill();$null=$process.WaitForExit(1000)}}catch{}finally{$process.Dispose()}}
    }
}

function Test-CafeCenterHomeTransportMode([string]$Root){
    $managed=Join-Path $Root 'Managed'
    if(-not (Test-CafeCenterFile (Join-Path $managed 'github-home-active.v1'))){return $false}
    foreach($leaf in @('github-core-state.v1','github-home-handoff.pending','github-home-controller-rebind.v2',
        'desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
        if(Test-CafeCenterLocalPathPresent (Join-Path $managed $leaf)){return $false}
    }
    return $true
}
function Get-CafeCenterHeldHomeStatusReview(
    [string]$Root,[string]$AdmittedControllerDigest,[string]$AdmittedControllerVersion
){
    $unavailable=Get-CafeCenterHomeStatusReviewProjection '' '' 0 ([DateTime]::UtcNow.Ticks)
    $bound=$null;$again=$null;$pair=$null
    try{
        $fixedRoot=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
        if($Root -ine $fixedRoot -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
           $AdmittedControllerDigest -cnotmatch '\A[a-f0-9]{64}\z' -or
           $AdmittedControllerVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return $unavailable}
        if(-not (Test-CafeCenterHomeTransportMode $Root)){return $unavailable}
        # Existing same-owner DPAPI local binding, exact pair and held image.
        # Independently admitted digest must additionally match local binding.
        $bound=Get-CafeCenterBoundHomeTrust $Root
        if(-not $bound -or $bound.Controller -cne $AdmittedControllerDigest){return $unavailable}
        $p=Join-Path $Root 'HomeRemote\Device.json'
        if(-not (Test-CafeCenterFile $p)){return $unavailable}
        $pair=[IO.FileStream]::new($p,'Open','Read','Read')
        if((Get-CafeCenterExactDigest $pair 64KB) -cne $bound.Pair){return $unavailable}
        $receipt=Read-CafeCenterFixedHomeStatusProcess $bound.Held $AdmittedControllerDigest
        if(-not $receipt){return $unavailable}
        $received=[DateTime]::UtcNow.Ticks
        # Recheck the same pair/owner/controller and mode after capture.
        $again=Get-CafeCenterBoundHomeTrust $Root
        if(-not $again -or $again.Owner -cne $bound.Owner -or $again.Pair -cne $bound.Pair -or
           $again.Controller -cne $bound.Controller -or -not (Test-CafeCenterHomeTransportMode $Root)){return $unavailable}
        $now=[DateTime]::UtcNow.Ticks
        $local=Read-CafeCenterJson (Join-Path $Root 'HomeRemote\AgentStatus.json') 4096
        $updated=Get-CafeCenterField $local 'updated';$build=Get-CafeCenterField $local 'packageBuild'
        $matched=($updated -is [long] -and $updated -gt 0 -and $updated -le $now -and
            $now-$updated -le [TimeSpan]::FromSeconds(10).Ticks -and (Get-CafeCenterField $local 'version') -eq 1 -and (Test-CafeCenterLiveAgent $local))
        $poll=Get-CafeCenterField $local 'lastPoll'
        $checkin=($matched -and $poll -is [long] -and $poll -gt 0 -and $poll -le $now -and
            $now-$poll -le [TimeSpan]::FromSeconds(12).Ticks -and (Get-CafeCenterField $local 'connection') -ceq 'online')
        return Get-CafeCenterHomeStatusReviewProjection $receipt $AdmittedControllerDigest $received $now $AdmittedControllerVersion $AdmittedControllerDigest $build $matched $checkin
    }catch{return $unavailable}
    finally{if($again){$again.Held.Dispose()};if($bound){$bound.Held.Dispose()};if($pair){$pair.Dispose()}}
}
