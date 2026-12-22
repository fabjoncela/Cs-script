#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru -Force
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('cafe-exit-witness-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
$childPath=Join-Path $scratch 'child.ps1'
$release=Join-Path $scratch 'release'
$child=$null
$witness=$null
try{
    $childSource=@'
param([string]$Release)
$timer=[Diagnostics.Stopwatch]::StartNew()
while(-not [IO.File]::Exists($Release) -and $timer.ElapsedMilliseconds -lt 15000){
    Start-Sleep -Milliseconds 40
}
if(-not [IO.File]::Exists($Release)){exit 9}
exit 0
'@
    [IO.File]::WriteAllText($childPath,$childSource)
    $exe=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::System)) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -File "'+$childPath+'" -Release "'+$release+'"'
    $child=Start-Process -FilePath $exe -ArgumentList $arg -WindowStyle Hidden -PassThru
    $tracked=@{ProcessId=$child.Id;ProcessStartedUtcTicks=$child.StartTime.ToUniversalTime().Ticks;SessionId=$child.SessionId}
    $wrong=$tracked.Clone()
    $wrong.ProcessStartedUtcTicks--
    if(& $module {param($t) Open-CafeWindowsAgentExitWitness $t} $wrong){throw 'Accepted a mismatched start time.'}
    if($child.HasExited){throw 'Disposable child exited before checks.'}
    $wrong=$tracked.Clone()
    $wrong.SessionId++
    if(& $module {param($t) Open-CafeWindowsAgentExitWitness $t} $wrong){throw 'Accepted a mismatched session.'}
    $witness=& $module {param($t) Open-CafeWindowsAgentExitWitness $t} $tracked
    if(-not $witness -or $witness.Process.WaitForExit(50)){throw 'Exact live child or bounded wait did not verify.'}
    [IO.File]::WriteAllText($release,'release')
    if(-not $witness.Process.WaitForExit(5000) -or $witness.Process.ExitCode -ne 0){throw 'Exact graceful exit did not verify.'}
    if(& $module {param($t) Open-CafeWindowsAgentExitWitness $t} $tracked){throw 'An exited PID cannot create a new witness.'}
    Write-Host 'Native Windows exit witness checks passed.'
}finally{
    if($witness){$witness.Process.Dispose()}
    if($child){
        if(-not $child.HasExited){
            [IO.File]::WriteAllText($release,'release')
            $null=$child.WaitForExit(16000)
        }
        $child.Dispose()
    }
    [IO.File]::Delete($release)
    [IO.File]::Delete($childPath)
    [IO.Directory]::Delete($scratch)
}
