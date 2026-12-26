#Requires -Version 5.1
param([Parameter(Mandatory)][string]$FixtureExe,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$FixtureSha256)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
# Inert test-only status/descendant fixture; not a runtime proof.
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or $id.IsSystem -or
       ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not ordinary interactive fixture owner.'}
}finally{$id.Dispose();$self.Dispose()}
if([IO.Path]::GetFileName($FixtureExe) -cne 'CafeManagedUpdateHost.Fixture.exe' -or [IO.Path]::GetFullPath($FixtureExe) -ine $FixtureExe){throw 'Wrong inert fixture path.'}
for($p=$FixtureExe;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if(([IO.File]::GetAttributes($p)-band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Redirected inert fixture.'}
}
$held=[IO.FileStream]::new($FixtureExe,'Open','Read','Read')
try{
    if($held.Length -lt 1 -or $held.Length -gt 2MB -or (Get-FileHash -InputStream $held).Hash.ToLowerInvariant() -cne $FixtureSha256){throw 'Wrong inert fixture digest.'}
    $bytes=[IO.File]::ReadAllBytes($FixtureExe)
    $assembly=[Reflection.Assembly]::Load($bytes)
    $names=@($assembly.GetManifestResourceNames())
    if($names.Count -ne 2 -or $names -cnotcontains 'CafeHomeController.Invoke-CafeManagedHomeController.ps1' -or
       $names -cnotcontains 'CafeHomeController.CafeHomeControllerFixture.psm1' -or
       -not [Text.Encoding]::GetEncoding(28591).GetString($bytes).Contains('CAFEFIXTURE_INERT_PAYLOAD_EXACT_BYTES')){throw 'Not the exact inert fixture resource shape.'}
    # Native status fixture is exact, captures only the closed receipt and
    # never launches a Home Agent or inspects an installed account.
    $start=[Diagnostics.ProcessStartInfo]::new($FixtureExe,'--home-status')
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $statusProcess=[Diagnostics.Process]::Start($start)
    try{
        # Drain bounded buffers concurrently. Never print raw output or exception text.
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $outBuffer=[char[]]::new(514);$errBuffer=[char[]]::new(129)
        $outRead=$statusProcess.StandardOutput.ReadAsync($outBuffer,0,$outBuffer.Length)
        $errRead=$statusProcess.StandardError.ReadAsync($errBuffer,0,$errBuffer.Length)
        $outCount=0;$errCount=0;$timedOut=$false
        while($true){
            if($clock.ElapsedMilliseconds -ge 12000){$timedOut=$true;break}
            $outDone=$null -eq $outRead;$errDone=$null -eq $errRead
            if($outDone -and $errDone){break}
            if(-not $outDone -and $outRead.Wait(20)){
                if($outRead.Result -eq 0){$outRead=$null}
                else{$outCount+=$outRead.Result;if($outCount -ge $outBuffer.Length){break};$outRead=$statusProcess.StandardOutput.ReadAsync($outBuffer,$outCount,$outBuffer.Length-$outCount)}
            }
            if(-not $errDone -and $errRead.Wait(20)){
                if($errRead.Result -eq 0){$errRead=$null}
                else{$errCount+=$errRead.Result;if($errCount -ge $errBuffer.Length){break};$errRead=$statusProcess.StandardError.ReadAsync($errBuffer,$errCount,$errBuffer.Length-$errCount)}
            }
        }
        $left=12000-[int]$clock.ElapsedMilliseconds
        $exited=$left -gt 0 -and $statusProcess.WaitForExit($left)
        $stdout=[string]::new($outBuffer,0,$outCount);$stderr=[string]::new($errBuffer,0,$errCount)
        $receipt='{"schema":1,"status":"HomeStatusUnavailable"}'
        $closed=($stdout -ceq ($receipt+"`r`n") -or $stdout -ceq ($receipt+"`n"))
        if($timedOut -or -not $exited -or $statusProcess.ExitCode -ne 0 -or $errCount -ne 0 -or -not $closed -or $null -ne $outRead -or $null -ne $errRead){
            $exitClass=if(-not $exited){'Timeout'}elseif($statusProcess.ExitCode -cin @(0,65,66,70,75)){[string]$statusProcess.ExitCode}else{'Other'}
            $outClass=if($closed){'Closed'}elseif($outCount -eq 0){'Empty'}elseif($outCount -ge $outBuffer.Length){'Oversize'}else{'Other'}
            $errClass=if($errCount -eq 0){'Empty'}elseif($stderr.TrimEnd("`r","`n") -cmatch '\ACAFE_FIXTURE_STATUS_(ReadDeadline) (NoBytes|SomeBytes) (Exited|Running)(?:\r?\nCAFE_FIXTURE_STATUS_Marker(Absent|Entered|Written))?\z'){$Matches[1]+$Matches[2]+$Matches[3]+$(if($Matches.ContainsKey(4)){$Matches[4]}else{''})}elseif($stderr.TrimEnd("`r","`n") -cmatch '\ACAFE_FIXTURE_STATUS_(JobAdmission|ReadDeadline|ChildExit|ExitDeadline|ChildStderrOrDeadline|ReceiptInvalid|CaptureException|StageException)(?:\r?\nCAFE_FIXTURE_STATUS_Marker(Absent|Entered|Written))?\z'){$Matches[1]+$(if($Matches.ContainsKey(2)){$Matches[2]}else{''})}elseif($errCount -ge $errBuffer.Length){'Oversize'}else{'Other'}
            $policy=[string](Get-ExecutionPolicy)
            if($policy -cnotin @('Restricted','AllSigned','RemoteSigned','Unrestricted','Bypass','Undefined','Default')){$policy='Other'}
            throw ('NativeStatusFailure '+$exitClass+' '+$outClass+' '+$errClass+' '+$policy)
        }
    }finally{if(-not $statusProcess.HasExited){$statusProcess.Kill();$null=$statusProcess.WaitForExit(1000)};$statusProcess.Dispose()}
    $assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($FixtureExe))
    $valid=$assembly.GetType('CafeLauncher.HomeController.Program',$true).GetMethod('IsStatusReceipt',[Reflection.BindingFlags]'NonPublic,Static')
    $positive='{"schema":1,"status":"HomeRuntimeVerified","version":"2026.12.24.19","agentDigest":"'+('a'*64)+'","launcherDigest":"'+('b'*64)+'","controllerDigest":"'+('c'*64)+'"}'
    if(-not $valid.Invoke($null,@($positive))){throw 'Native status grammar rejected an exact positive fixture.'}
    foreach($bad in @($positive.Replace('2026.12.24.19','unknown'),$positive.Replace('"version"','"owner"'),($positive+' extra'),('{"schema":1,"status":"HomeStatusUnavailable","path":"private"}'),('x'*513))){
        if($valid.Invoke($null,@($bad))){throw 'Native status grammar admitted a private or malformed value.'}
    }
    # Exact receipt on stdout plus any child stderr must be refused, rather
    # than allowing valid-looking status to conceal a failed verification.
    $reader=$assembly.GetType('CafeLauncher.HomeController.Program',$true).GetMethod('ReadStatusChild',[Reflection.BindingFlags]'NonPublic,Static')
    $scriptText="[Console]::Out.WriteLine('"+$positive+"');[Console]::Error.Write('inert diagnostic')"
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($scriptText))
    $stderrStart=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'),('-NoProfile -NonInteractive -EncodedCommand '+$encoded))
    $stderrStart.UseShellExecute=$false;$stderrStart.CreateNoWindow=$true;$stderrStart.RedirectStandardOutput=$true;$stderrStart.RedirectStandardError=$true
    $stderrChild=[Diagnostics.Process]::Start($stderrStart)
    try{
        $previousError=[Console]::Error;$testError=[IO.StringWriter]::new()
        try{[Console]::SetError($testError);if($reader.Invoke($null,@($stderrChild,[Diagnostics.Stopwatch]::StartNew())) -ne 75){throw 'Native status admitted child stderr.'}}finally{[Console]::SetError($previousError);$testError.Dispose()}
    }finally{if(-not $stderrChild.HasExited){$stderrChild.Kill()};$stderrChild.Dispose()}
    Write-Output 'PASS: inert native status pipe, child stderr refusal and exact closed positive/negative receipt grammar.'
    & (Join-Path $PSScriptRoot 'Test-CafeHomeStatusJobProcessFixture.ps1') -FixtureExe $FixtureExe
    & (Join-Path $PSScriptRoot 'Test-CafeHomeStatusJobProcessFixture.ps1') -FixtureExe $FixtureExe -NestedOnly
}finally{$held.Dispose()}
