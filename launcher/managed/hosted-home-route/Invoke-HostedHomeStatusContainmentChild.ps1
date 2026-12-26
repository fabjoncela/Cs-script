#Requires -Version 5.1
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$FixtureSha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.User.Value -cne $ExpectedSid -or $self.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
            ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not disposable standard owner.'}
    }finally{$self.Dispose();$id.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){
        if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
    }
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if($local -cnotmatch '(?i)\\CafeHStatus[a-f0-9]{8}\\AppData\\Local\z' -or $PSScriptRoot -cnotmatch '(?i)\\CafeHomeHostedStatus-[a-f0-9]{32}\z' -or
        [IO.Path]::GetDirectoryName($PSScriptRoot) -ine [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)){throw 'Wrong disposable scope.'}
    # Clean standard-user temp path; no inherited supervisor profile or live files.
    $tmp=Join-Path $local 'Temp'
    $null=[IO.Directory]::CreateDirectory($tmp)
    if(([IO.File]::GetAttributes($tmp)-band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Unexpected redirected temp.'}
    $env:TEMP=$tmp;$env:TMP=$tmp;$env:LOCALAPPDATA=$local
    $env:USERPROFILE=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $env:APPDATA=[Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
    $native=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0'
    $env:PSModulePath=(Join-Path $native 'Modules')+';'+(Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')
    $fixture=Join-Path $PSScriptRoot 'source\home-remote\managed\native\Test-CafeManagedUpdateHostStatusFixture.ps1'
    $exe=Join-Path $PSScriptRoot 'inert\CafeManagedUpdateHost.Fixture.exe'
    $writable=$false;$writeProbe=$null
    try{$writeProbe=[IO.FileStream]::new($exe,'Open','Write','ReadWrite');$writable=$true}catch [UnauthorizedAccessException]{}finally{if($writeProbe){$writeProbe.Dispose()}}
    if($writable){throw 'Disposable user could write sealed inert fixture.'}
    $rows=@(& $fixture -FixtureExe $exe -FixtureSha256 $FixtureSha256)
    $expected=@(
        'PASS: inert native status pipe, child stderr refusal and exact closed positive/negative receipt grammar.',
        'PASS: inert native process tree exits on normal completion and exact wrapper termination; child and grandchild both confirmed gone.'
    )
    foreach($line in $expected){if($line -cnotin $rows){throw 'Native containment fixture receipt missing.'}}
    Write-Output 'PASS: native status fixture and descendant containment completed in disposable standard user.'
}catch{
    $type=$_.Exception.GetType().Name
    # Enumerated, non-secret reason labels only. No arbitrary exception text.
    $message=$_.Exception.Message
    if($message -cmatch '\ANativeStatusFailure (0|65|66|70|75|Timeout|Other) (Closed|Empty|Oversize|Other) (Empty|JobAdmission|ReadDeadline(?:NoBytes|SomeBytes)(?:Exited|Running)|ReadDeadline|ChildExit|ExitDeadline|ChildStderrOrDeadline|ReceiptInvalid|CaptureException|StageException|Oversize|Other) (Restricted|AllSigned|RemoteSigned|Unrestricted|Bypass|Undefined|Default|Other)\z'){
        Write-Output ('FAIL: '+$message+'.')
        # The first real fixture already failed. Measure a separate inert
        # shell startup without changing execution policy or retrying the
        # failed status request. A diagnostic cannot turn failure into PASS.
        try{
            $candidate=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'),'-NoLogo -NoProfile -NonInteractive -STA -Command "[Console]::WriteLine(''InertShellReady'')"')
            $candidate.UseShellExecute=$false;$candidate.CreateNoWindow=$true;$candidate.RedirectStandardOutput=$true;$candidate.RedirectStandardError=$true
            $clock=[Diagnostics.Stopwatch]::StartNew();$shell=[Diagnostics.Process]::Start($candidate)
            try{
                $out=[char[]]::new(32);$err=[char[]]::new(1)
                $o=$shell.StandardOutput.ReadAsync($out,0,$out.Length);$e=$shell.StandardError.ReadAsync($err,0,1)
                $left=30000-[int]$clock.ElapsedMilliseconds
                $good=$left -gt 0 -and $shell.WaitForExit($left) -and $shell.ExitCode -eq 0
                $left=30000-[int]$clock.ElapsedMilliseconds
                if($good -and $left -gt 0 -and $o.Wait($left)){
                    $left=30000-[int]$clock.ElapsedMilliseconds;$good=$left -gt 0 -and $e.Wait($left) -and $e.Result -eq 0 -and ([string]::new($out,0,$o.Result)).TrimEnd("`r","`n") -ceq 'InertShellReady'
                }else{$good=$false}
                $label=if($good){'Ready'}else{'Unavailable'}
                Write-Output ('FAIL: inert shell diagnostic '+$label+' '+[Math]::Min(31000,[int]$clock.ElapsedMilliseconds)+'ms.')
            }finally{if(-not $shell.HasExited){$shell.Kill();$null=$shell.WaitForExit(1000)};$shell.Dispose()}
        }catch{Write-Output 'FAIL: inert shell diagnostic unavailable.'}
        # Reconstruct the exact inert embedded script (not an installed
        # script) and hold it as the native wrapper does. No job assignment
        # or status admission in this separate post-failure diagnostic.
        $diagnosticDir=$null;$held=$null;$probe=$null
        try{
            $assembly=[Reflection.Assembly]::ReflectionOnlyLoad([IO.File]::ReadAllBytes($exe))
            $res=$assembly.GetManifestResourceStream('CafeHomeController.Invoke-CafeManagedHomeController.ps1')
            if(-not $res -or $res.Length -lt 1 -or $res.Length -gt 65536){throw 'Missing inert diagnostic resource.'}
            try{$mem=[IO.MemoryStream]::new();$res.CopyTo($mem);$bytes=$mem.ToArray()}finally{$res.Dispose();if($mem){$mem.Dispose()}}
            $diagnosticDir=Join-Path $local ('.cafe-inert-status-diagnostic-'+[guid]::NewGuid().ToString('N'))
            $null=[IO.Directory]::CreateDirectory($diagnosticDir)
            $file=Join-Path $diagnosticDir 'Invoke-CafeManagedHomeController.ps1'
            $write=[IO.FileStream]::new($file,'CreateNew','Write','None')
            try{$write.Write($bytes,0,$bytes.Length);$write.Flush($true)}finally{$write.Dispose()}
            $held=[IO.FileStream]::new($file,'Open','Read','Read')
            $info=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'),('-NoLogo -NoProfile -NonInteractive -STA -File "'+$file+'" -Operation HomeStatus'))
            $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true;$info.WorkingDirectory=$diagnosticDir
            $info.EnvironmentVariables['LOCALAPPDATA']=$local
            $info.EnvironmentVariables['PSModulePath']=Join-Path $native 'Modules'
            $info.EnvironmentVariables['PATH']=[Environment]::SystemDirectory+';'+$native
            $clock=[Diagnostics.Stopwatch]::StartNew();$probe=[Diagnostics.Process]::Start($info)
            $buf=[char[]]::new(128);$ebuf=[char[]]::new(1)
            $read=$probe.StandardOutput.ReadAsync($buf,0,$buf.Length);$errorRead=$probe.StandardError.ReadAsync($ebuf,0,1)
            $left=15000-[int]$clock.ElapsedMilliseconds;$ok=$left -gt 0 -and $probe.WaitForExit($left) -and $probe.ExitCode -eq 0
            $left=15000-[int]$clock.ElapsedMilliseconds
            if($ok -and $left -gt 0 -and $read.Wait($left)){
                $left=15000-[int]$clock.ElapsedMilliseconds
                $ok=$left -gt 0 -and $errorRead.Wait($left) -and $errorRead.Result -eq 0 -and ([string]::new($buf,0,$read.Result)).TrimEnd("`r","`n") -ceq '{"schema":1,"status":"HomeStatusUnavailable"}'
            }else{$ok=$false}
            $label=if($ok){'Ready'}else{'Unavailable'}
            Write-Output ('FAIL: inert held file diagnostic '+$label+' '+[Math]::Min(16000,[int]$clock.ElapsedMilliseconds)+'ms.')
        }catch{Write-Output 'FAIL: inert held file diagnostic unavailable.'}
        finally{
            if($probe){if(-not $probe.HasExited){$probe.Kill();$null=$probe.WaitForExit(1000)};$probe.Dispose()}
            if($held){$held.Dispose()}
            if($diagnosticDir){
                $f=Join-Path $diagnosticDir 'Invoke-CafeManagedHomeController.ps1'
                if([IO.File]::Exists($f)){[IO.File]::Delete($f)}
                if([IO.Directory]::Exists($diagnosticDir)){[IO.Directory]::Delete($diagnosticDir,$false)}
            }
        }
        try{
            $nested=Join-Path $PSScriptRoot 'source\home-remote\managed\native\Test-CafeHomeStatusJobProcessFixture.ps1'
            $nestedRows=@(& $nested -FixtureExe $exe -NestedOnly)
            if($nestedRows -cnotcontains 'PASS: inert nested native process tree exits on normal completion and exact wrapper termination.'){throw 'Nested diagnostic receipt missing.'}
            Write-Output 'FAIL: inert nested job diagnostic passed.'
        }catch{Write-Output 'FAIL: inert nested job diagnostic unavailable.'}
        try{
            $heldRows=@(& $nested -FixtureExe $exe -HeldStatusOnly)
            if($heldRows -cnotcontains 'PASS: exact held owner-only inert status job diagnostic.'){throw 'Held job diagnostic receipt missing.'}
            Write-Output 'FAIL: inert held owner-only job diagnostic passed.'
        }catch{Write-Output 'FAIL: inert held owner-only job diagnostic unavailable.'}
        # One alternate inert-only input-handle experiment. The native
        # production code never recognizes this compiled-out fixture switch.
        # Regardless of outcome the original cold status remains failed.
        $env:CAFE_FIXTURE_CLOSE_STATUS_STDIN='1'
        try{
            $alternate=@(& $fixture -FixtureExe $exe -FixtureSha256 $FixtureSha256)
            if($alternate -cnotcontains 'PASS: inert native status pipe, child stderr refusal and exact closed positive/negative receipt grammar.'){throw 'Closed input diagnostic missing.'}
            Write-Output 'FAIL: inert closed input diagnostic passed.'
        }catch{Write-Output 'FAIL: inert closed input diagnostic unavailable.'}
        finally{Remove-Item Env:CAFE_FIXTURE_CLOSE_STATUS_STDIN -ErrorAction SilentlyContinue}

    }
    $reason=switch -Exact ($_.Exception.Message){
        'Native Home controller compilation failed.' {'CompilerFailed'}
        'The fixed x64 Windows .NET Framework compiler is unavailable.' {'CompilerUnavailable'}
        'The fixed inert Home controller fixture entry is missing.' {'FixtureEntryMissing'}
        'Controller source bundle exceeds the fixed input limits.' {'BundleBounds'}
        'Use a new output directory with an existing parent.' {'OutputScope'}
        'Native containment fixture receipt missing.' {'ReceiptMissing'}
        'Native closed status transport failed.' {'ClosedStatusTransport'}
        default {'Other'}
    }
    Write-Output ('FAIL: native fixture reason '+$reason+'.')
    $line=[int]$_.InvocationInfo.ScriptLineNumber
    if($type -cmatch '\A[A-Za-z0-9]{1,80}\z' -and $line -gt 0){Write-Output ('FAIL: native fixture '+$type+' line '+$line+'.')}
    else{Write-Output 'FAIL: disposable status fixture did not complete.'}
    exit 1
}
