#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeMaintenanceNativeFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$fixture=$null;$candidate=$null;$tampered=Join-Path $root 'helper-tampered.exe'
$guard=[Environment]::GetEnvironmentVariable('CAFE_FIXTURE_CALLER_GUARD','Process')
function Invoke-InertHelper([string]$Path,[string]$Arguments){
    $psi=[Diagnostics.ProcessStartInfo]::new($Path,$Arguments)
    $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $proc=[Diagnostics.Process]::Start($psi)
    try{if(-not $proc.WaitForExit(15000)){throw 'Inert helper did not exit; no force stop.'};return $proc.ExitCode}finally{$proc.Dispose()}
}
try{
    $builder=Join-Path $PSScriptRoot 'Build-CafeHomeControllerMaintenanceHelper.ps1'
    $fixture=& $builder -OutputDirectory (Join-Path $root 'fixture') -Fixture
    $candidate=& $builder -OutputDirectory (Join-Path $root 'candidate') -ReviewCandidate
    if($fixture.Status -cne 'InertHelperFixture' -or $candidate.Status -cne 'HelperReviewCandidateNotActivated' -or $fixture.Sha256 -ceq $candidate.Sha256){
        throw 'Fixture and review candidate are not separate binaries.'
    }
    $env:CAFE_FIXTURE_CALLER_GUARD='must not enter child fixture'
    foreach($case in @(@('--controller-maintenance',26),@('--home-sign-in',64),@('--controller-maintenance extra',64),@('',64))){
        if((Invoke-InertHelper $fixture.Executable $case[0]) -ne $case[1]){throw ('Incorrect fixed operation result: '+$case[0])}
    }
    # Verify the actual helper candidate's closed embedded installer bytes
    # without running the helper or allowing arbitrary local script paths.
    $assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($candidate.Executable))
    $read=$assembly.GetType('CafeLauncher.HomeController.Program',$true).GetMethod('ReadResources',[Reflection.BindingFlags]'NonPublic,Static')
    $admitted=$read.Invoke($null,$null)
    if($admitted.Count -ne $assembly.GetManifestResourceNames().Length -or
       -not $admitted.ContainsKey('Install-CafeGitHubHomeControllerUpgrade.ps1') -or
       -not $admitted.ContainsKey('CafeHomeControllerMaintenanceNativeAdapter.psm1') -or
       -not $admitted.ContainsKey('CafeHomeControllerMaintenanceTransaction.psm1')){
        throw 'Exact embedded StageAndCheck closure missing.'
    }
    $flat=Join-Path $root 'verified-flat-review'
    $null=[IO.Directory]::CreateDirectory($flat)
    $extracted=[Collections.Generic.List[string]]::new()
    try{
        foreach($name in $admitted.Keys){
            $path=Join-Path $flat $name
            [IO.File]::WriteAllBytes($path,$admitted[$name]);$extracted.Add($path)
        }
        $module=Import-Module (Join-Path $flat 'CafeHomeControllerMaintenanceNativeAdapter.psm1') -Force -PassThru
        $result=& $module {Invoke-CafeEmbeddedControllerMaintenanceStageAndCheck '' $null @{} @{} @{Status='ControllerMaintenanceInputsVerifiedHeldNotActivated'} @{}}
        if($result -cne 'AutomaticMaintenanceNotAuthorized'){throw 'Review-only native adapter invoked an installed operation.'}
        $path=Join-Path $flat 'Install-CafeGitHubHomeControllerUpgrade.ps1'
        $result=& $path -Operation StageAndCheck -PairedUserSid 'S-1-5-21-1-2-3-1001' -BaselineVersion '2026.12.23.1' -BaselineSource ('a'*40) -PreviousControllerSha256 ('b'*64) -ApprovedLegacyArgumentsSha256 ('c'*64) -AutomaticMaintenanceClaimId ('d'*32) -ExplicitConsent -Confirm:$false
        if($result -cne 'NotAuthorized'){throw 'Embedded exact installer allowed automatic operation without consent.'}
    }finally{foreach($f in $extracted){[IO.File]::Delete($f)};[IO.Directory]::Delete($flat,$false)}
    # Candidate cannot run outside its fixed managed location. Do not put it
    # into that location; no installed root or task is touched.
    if((Invoke-InertHelper $candidate.Executable '--controller-maintenance') -ne 65){throw 'Review candidate accepted a noncanonical location.'}
    $data=[IO.File]::ReadAllBytes($fixture.Executable)
    $str=[Text.Encoding]::GetEncoding(28591).GetString($data)
    $marker='CAFE_HELPER_INERT_FIXTURE_EXACT_BYTES'
    $offset=$str.IndexOf($marker,[StringComparison]::Ordinal)
    if($offset -lt 0 -or $offset -ne $str.LastIndexOf($marker,[StringComparison]::Ordinal)){throw 'Fixture marker not unique.'}
    $data[$offset]=$data[$offset] -bxor 1;[IO.File]::WriteAllBytes($tampered,$data)
    if((Invoke-InertHelper $tampered '--controller-maintenance') -ne 66){throw 'Damaged helper resource admitted.'}
    # Exact Windows process handles, not PID reuse or process-name guessing.
    # Two independent inert children intentionally exit on their own.
    # This is not a real scheduler parent/child relationship or real agent.
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeHomeControllerMaintenanceWitness.psm1') -Force -PassThru
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $hash=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant()
    $pair=[Collections.Generic.List[Diagnostics.Process]]::new()
    try{
        for($i=0;$i -lt 2;$i++){
            $psi=[Diagnostics.ProcessStartInfo]::new($exe,'-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 4"')
            $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
            $pair.Add([Diagnostics.Process]::Start($psi))
        }
        & $mod {
            param($p,$exe,$hash)
            $original=New-CafeControllerExitWitness $p[0] $exe $hash
            $worker=New-CafeControllerExitWitness $p[1] $exe $hash
            $plan=@{Id=('1'*32);Owner='fixture';Pair=('2'*64);CurrentSha=$hash;CandidateSha=('3'*64);SessionId=$original.Session;Issued=[DateTime]::UtcNow.Ticks}
            $ack=New-CafeControllerMaintenanceAck $plan $original $worker 'ControllerMaintenance' $true
            if(-not $ack){throw 'Inert explicit maintenance transition was not admitted.'}
            if(Test-CafeControllerMaintenanceAck $plan $ack $original $worker ([DateTime]::UtcNow.Ticks)){throw 'Live originals accepted as exited.'}
            if(-not $original.Process.WaitForExit(10000) -or -not $worker.Process.WaitForExit(10000)){throw 'Inert exit not observed.'}
            if(-not(Test-CafeControllerMaintenanceAck $plan $ack $original $worker ([DateTime]::UtcNow.Ticks))){throw 'Exact inert exits were not recognized.'}
            if(New-CafeControllerMaintenanceAck $plan $original $worker 'NormalQuit' $true){throw 'Manual quit acknowledged.'}
            if(New-CafeControllerMaintenanceAck $plan $original $worker 'Off' $true){throw 'Off acknowledged.'}
            $ack.WorkerStarted++
            if(Test-CafeControllerMaintenanceAck $plan $ack $original $worker ([DateTime]::UtcNow.Ticks)){throw 'Changed start time acknowledged.'}
        } $pair $exe $hash
    }finally{foreach($process in $pair){$null=$process.WaitForExit(10000);$process.Dispose()}}
    'PASS: independently built native helper fixed operation, clean environment, canonical path and resource tamper refusal, actual exact inert process handles exit; rejects ordinary Quit/Off. No live task.'
}finally{
    [Environment]::SetEnvironmentVariable('CAFE_FIXTURE_CALLER_GUARD',$guard,'Process')
    foreach($result in @($fixture,$candidate)){if($result){[IO.File]::Delete($result.Executable);[IO.Directory]::Delete([IO.Path]::GetDirectoryName($result.Executable),$false)}}
    [IO.File]::Delete($tampered)
    [IO.Directory]::Delete($root,$false)
}
