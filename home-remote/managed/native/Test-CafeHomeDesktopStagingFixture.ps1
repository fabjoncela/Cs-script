#Requires -Version 5.1
param([Parameter(Mandatory)][string]$FixtureRoot,[Parameter(Mandatory)][string]$FixtureInventory,[string]$ExpectedSid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
try{if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or $id.IsSystem -or ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Ordinary standard-user fixture required.'};if($ExpectedSid -and $id.User.Value -cne $ExpectedSid){throw 'Disposable fixture identity differs.'};$owner=$id.User}finally{$id.Dispose();$self.Dispose()}
$expectedWorkers=@(1,2,4,8)
$inventory=Get-Content -LiteralPath $FixtureInventory -Raw|ConvertFrom-Json
if($inventory.Count -ne 4){throw 'Exactly four fixture proofs required.'}
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
if($ExpectedSid){
    if($ExpectedSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $local -cnotmatch '(?i)\\CafeHStage[a-f0-9]{8}\\AppData\\Local\z'){throw 'Wrong hosted standard-user fixture scope.'}
    $env:LOCALAPPDATA=$local;$env:USERPROFILE=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile);$env:APPDATA=[Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
    $tmp=Join-Path $local 'Temp';$null=[IO.Directory]::CreateDirectory($tmp);if(([IO.File]::GetAttributes($tmp)-band [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe fixture temp path.'};$env:TEMP=$tmp;$env:TMP=$tmp
}
$root=Join-Path $local ('CafeDesktopStagingInert-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$owned=[Collections.Generic.List[string]]::new();$heldExe=[Collections.Generic.List[IO.FileStream]]::new()
$oldGuard=$env:CAFE_FIXTURE_CALLER_GUARD;$oldTiming=$env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS
function Exact-InertLaunch([string]$Exe,[int]$ExpectedCode,[bool]$ExpectTime){
    $info=[Diagnostics.ProcessStartInfo]::new($Exe,'--home-desktop')
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($info)
    try{
        # Fixed inert host/child, bounded output and supervisor containment.
        $clock=[Diagnostics.Stopwatch]::StartNew();$out=[char[]]::new(96);$err=[char[]]::new(1)
        $o=$p.StandardOutput.ReadAsync($out,0,$out.Length);$e=$p.StandardError.ReadAsync($err,0,1)
        if(-not $p.WaitForExit(45000)){throw 'Inert native launch timed out.'}
        $left=45000-[int]$clock.ElapsedMilliseconds
        if($left -le 0 -or -not $o.Wait($left) -or -not $e.Wait([Math]::Max(1,45000-[int]$clock.ElapsedMilliseconds)) -or $p.ExitCode -ne $ExpectedCode -or $e.Result -ne 0){throw 'Inert native launch refused or output invalid.'}
        $text=[string]::new($out,0,$o.Result)
        $more=$p.StandardOutput.ReadAsync($out,0,1)
        if(-not $more.Wait(1000) -or $more.Result -ne 0){throw 'Inert native output exceeds bound.'}
        if($ExpectTime){if($text -cnotmatch '\ACAFE_FIXTURE_STAGE_MS=([0-9]{1,5})\r?\n\z'){throw 'Exact stage timing missing.'};return [int]$Matches[1]}
        if($text.Length -ne 0){throw 'Rejected bytes reached staging/child boundary.'}
    }finally{if(-not $p.HasExited){$p.Kill();$null=$p.WaitForExit(3000)};$p.Dispose()}
}
function New-StageDictionary([bool]$Bad){
    $dict=[Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::OrdinalIgnoreCase)
    $dict.Add('sentinel.psm1',[byte[]]@(10,20,30))
    $dict.Add('good.psm1',[byte[]]@(11,21,31))
    $dict.Add('fault.psm1',$(if($Bad){$null}else{[byte[]]@(12,22,32)}))
    return ,$dict
}
function Invoke-FailureChecks($Assembly,[int]$Workers){
    $flags=[Reflection.BindingFlags]'NonPublic,Static';$program=$Assembly.GetType('CafeLauncher.HomeController.Program',$true)
    $run=$program.GetMethod('RunVerified',$flags)
    $faultRoot=Join-Path $root ('fault-'+$Workers);$null=[IO.Directory]::CreateDirectory($faultRoot)
    $owned.Add($faultRoot)
    $code=$run.Invoke($null,([object[]]@((New-StageDictionary $true),[string]'HomeDesktop',[string]$faultRoot,[Security.Principal.SecurityIdentifier]$owner,[Diagnostics.Stopwatch]::StartNew(),[long]0,[long]0)))
    if($code -ne 70 -or @([IO.Directory]::EnumerateFileSystemEntries($faultRoot)).Count -ne 0){throw 'Actual native exception cleanup left scratch or admitted child.'}
    $stage=Join-Path $root ('collision-'+$Workers);$null=[IO.Directory]::CreateDirectory($stage);$owned.Add($stage)
    $sentinel=Join-Path $stage 'sentinel.psm1';[IO.File]::WriteAllText($sentinel,'foreign collision sentinel')
    $handles=[Collections.Generic.List[IO.FileStream]]::new();$paths=[Collections.Generic.List[string]]::new()
    try{
        # Call the exact parallel helper directly with a controlled collision.
        # It is stage-only and never starts a native child. Inspect ownership
        # handed to RunVerified's cleanup before removing our fixture leaves.
        $method=$program.GetMethod('StageDesktopResources',$flags);if(-not $method){throw 'Exact staging helper missing.'}
        $failed=$false
        try{$null=$method.Invoke($null,([object[]]@((New-StageDictionary $false),[string]$stage,$handles,$paths)))}catch{
            $errorObject=$_.Exception
            while($errorObject -and $errorObject -isnot [AggregateException]){$errorObject=$errorObject.InnerException}
            if($null -eq $errorObject){throw}
            $causes=@($errorObject.Flatten().InnerExceptions)
            if($causes.Count -ne 1 -or $causes[0] -isnot [IO.IOException] -or ($causes[0].HResult-band 0xffff) -cnotin @(80,183)){throw}
            $failed=$true
        }
        if(-not $failed -or $paths.Contains($sentinel) -or [IO.File]::ReadAllText($sentinel) -cne 'foreign collision sentinel'){throw 'Parallel collision overwrote or claimed foreign file.'}
        foreach($h in $handles){
            if(-not $paths.Contains($h.Name)){throw 'Held file ownership mismatch.'}
            $blocked=$false;$write=$null
            try{$write=[IO.FileStream]::new($h.Name,'Open','Write','Read')}catch [IO.IOException]{$blocked=(($_.Exception.HResult-band 0xffff) -eq 32)}finally{if($write){$write.Dispose()}}
            if(-not $blocked){throw 'Joined worker lost held read-only handle.'}
        }
        foreach($path in $paths){if([IO.Path]::GetDirectoryName($path) -ine $stage -or [IO.Path]::GetFileName($path) -cnotin @('good.psm1','fault.psm1')){throw 'Unexpected staging cleanup ownership.'}}
    }finally{
        foreach($h in $handles){$h.Dispose()}
        foreach($path in $paths){if([IO.Path]::GetDirectoryName($path) -ieq $stage -and [IO.Path]::GetFileName($path) -cin @('good.psm1','fault.psm1')){[IO.File]::Delete($path)}}
    }
    if(@([IO.Directory]::EnumerateFileSystemEntries($stage)).Count -ne 1 -or [IO.File]::ReadAllText($sentinel) -cne 'foreign collision sentinel'){throw 'Joined ownership cleanup removed collision or leaked file.'}
    [IO.File]::Delete($sentinel)
}
try{
    # Dedicated test-process job owns all inert descendants. No normal route
    # or arbitrary process can be terminated from this fixture.
    $jobPath=Join-Path $FixtureRoot 'w1\CafeManagedUpdateHost.Fixture.exe'
    $jobRow=@($inventory|Where-Object {$_.workers -eq 1});if($jobRow.Count -ne 1 -or (Get-FileHash -LiteralPath $jobPath).Hash.ToLowerInvariant() -cne $jobRow[0].sha256){throw 'Exact containment fixture changed.'}
    $jobAssembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($jobPath))
    $enter=$jobAssembly.GetType('CafeLauncher.HomeController.HomeStatusProcessTree',$true).GetMethod('TryEnter',[Reflection.BindingFlags]'NonPublic,Static')
    if(-not $enter.Invoke($null,@())){throw 'Inert supervisor process containment unavailable.'}
    $env:CAFE_FIXTURE_CALLER_GUARD='must-not-reach-inert-child';$env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS='forged-caller-timing'
    $work=@{}
    foreach($workers in $expectedWorkers){
        $row=@($inventory|Where-Object {$_.workers -eq $workers});if($row.Count -ne 1 -or $row[0].sha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid exact worker inventory.'}
        $exe=Join-Path $FixtureRoot ('w'+$workers+'\CafeManagedUpdateHost.Fixture.exe')
        for($path=$exe;$path;$path=[IO.Path]::GetDirectoryName($path)){if(([IO.File]::GetAttributes($path)-band [IO.FileAttributes]::ReparsePoint)){throw 'Fixture input redirected.'}}
        $held=[IO.FileStream]::new($exe,'Open','Read','Read');$heldExe.Add($held)
        if((Get-FileHash -InputStream $held).Hash.ToLowerInvariant() -cne $row[0].sha256){throw 'Exact worker fixture changed.'}
        $assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe));$names=@($assembly.GetManifestResourceNames())
        if($names.Count -ne 40 -or $names -ccontains 'CafeHomeController.Maintenance.v2' -or $names -cnotcontains 'CafeHomeController.Invoke-CafeManagedHomeController.ps1'){throw 'Not the exact 40-resource inert fixture.'}
        $flags=[Reflection.BindingFlags]'NonPublic,Static';$field=$assembly.GetType('CafeLauncher.HomeController.ControllerBundle',$true).GetField('DesktopStagingWorkers',$flags)
        if(-not $field -or $field.GetValue($null) -ne $workers){throw 'Worker count not compiled as declared.'}
        $entry=$assembly.GetManifestResourceStream('CafeHomeController.Invoke-CafeManagedHomeController.ps1')
        try{$mem=[IO.MemoryStream]::new();$entry.CopyTo($mem);$entryBytes=$mem.ToArray()}finally{$entry.Dispose();$mem.Dispose()}
        if(-not [Text.Encoding]::UTF8.GetString($entryBytes).Contains('CAFEFIXTURE_DESKTOP_STAGING_EXACT_BYTES')){throw 'Inert-only entry marker missing.'}
        $work[$workers]=@{exe=$exe;assembly=$assembly}
    }
    # First test each actual full-bundle fixture, and one rotated sample.
    foreach($workers in $expectedWorkers){$null=Exact-InertLaunch $work[$workers].exe 23 $true}
    foreach($workers in @(8,4,2,1)){
        $ms=Exact-InertLaunch $work[$workers].exe 23 $true
        Write-Output ('PASS: worker '+$workers+' exact 40 held resources, stage '+$ms+'ms.')
        $bytes=[IO.File]::ReadAllBytes($work[$workers].exe);$latin=[Text.Encoding]::GetEncoding(28591).GetString($bytes);$marker='CAFEFIXTURE_DESKTOP_STAGING_EXACT_BYTES'
        $i=$latin.IndexOf($marker,[StringComparison]::Ordinal)
        if($i -lt 0 -or $i -ne $latin.LastIndexOf($marker,[StringComparison]::Ordinal)){throw 'Unique inert tamper marker missing.'}
        $bytes[$i]=$bytes[$i]-bxor 1;$tampered=Join-Path $root ('tampered-'+$workers+'.exe');[IO.File]::WriteAllBytes($tampered,$bytes)
        try{Exact-InertLaunch $tampered 66 $false}finally{[IO.File]::Delete($tampered)}
        Invoke-FailureChecks $work[$workers].assembly $workers
        Write-Output ('PASS: worker '+$workers+' tamper no stage or child, collision ownership and exception cleanup.')
    }
    'PASS: exact 1 2 4 8 inert full bundle staging review only.'
}catch{
    $code=$_.Exception.GetType().Name;$line=[int]$_.InvocationInfo.ScriptLineNumber
    if($code -cmatch '\A[A-Za-z0-9]{1,64}\z' -and $line -gt 0){Write-Output ('FAIL: inert staging fixture '+$code+' line '+$line+'.')}
    exit 1
}finally{
    $env:CAFE_FIXTURE_CALLER_GUARD=$oldGuard;$env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS=$oldTiming
    foreach($h in $heldExe){$h.Dispose()}
    foreach($folder in $owned){if([IO.Directory]::Exists($folder)){
        # Only our explicitly created collision sentinel may be cleaned on a
        # failed assertion. Preserve unrelated or unexpected leaves as evidence.
        if([IO.Path]::GetFileName($folder) -cmatch '\Acollision-(1|2|4|8)\z'){
            $fixtureSentinel=Join-Path $folder 'sentinel.psm1'
            if([IO.File]::Exists($fixtureSentinel) -and [IO.File]::ReadAllText($fixtureSentinel) -ceq 'foreign collision sentinel'){[IO.File]::Delete($fixtureSentinel)}
        }
        if(@([IO.Directory]::EnumerateFileSystemEntries($folder)).Count -eq 0){[IO.Directory]::Delete($folder,$false)}
    }}
    if(@([IO.Directory]::EnumerateFileSystemEntries($root)).Count -eq 0){[IO.Directory]::Delete($root,$false)}
}