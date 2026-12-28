#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -PassThru
$tag='Local\CafeGateFixture-'+[guid]::NewGuid().ToString('N')
$ready=[Threading.ManualResetEventSlim]::new($false)
$release=[Threading.ManualResetEventSlim]::new($false)
$worker=[PowerShell]::Create()
$pending=$null
try{
    if(-not (& $mod {param($n) Test-CafeInitialAgentGateAvailable $n ''} $tag)){throw 'Absent temporary gate should be available.'}
    $collision=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset,$tag)
    try{
        if(& $mod {param($n) Test-CafeInitialAgentGateAvailable $n ''} $tag){throw 'A different named object must be rejected.'}
    }finally{$collision.Dispose()}
    $null=$worker.AddScript({
        param($name,$signal,$stop)
        $m=[Threading.Mutex]::new($false,$name)
        try{
            if(-not $m.WaitOne(0)){throw 'Fixture could not hold its mutex.'}
            try{$signal.Set();if(-not $stop.Wait(5000)){throw 'Fixture release timed out.'}}
            finally{$m.ReleaseMutex()}
        }finally{$m.Dispose()}
    }).AddArgument($tag).AddArgument($ready).AddArgument($release)
    $pending=$worker.BeginInvoke()
    if(-not $ready.Wait(3000)){throw 'Fixture worker not ready.'}
    if(& $mod {param($n) Test-CafeInitialAgentGateAvailable $n ''} $tag){throw 'A separate live worker must block launch.'}
    $release.Set()
    $null=$worker.EndInvoke($pending)
    $pending=$null
    if($worker.HadErrors){throw 'Fixture worker failed.'}
    if(-not (& $mod {param($n) Test-CafeInitialAgentGateAvailable $n ''} $tag)){throw 'Released temporary gate should be available.'}
    'PASS: exact native gate available, wrong object type rejected, held by another worker rejected, release succeeds.'
}finally{
    $release.Set()
    if($pending){try{$null=$worker.EndInvoke($pending)}catch{}}
    $worker.Dispose();$ready.Dispose();$release.Dispose()
}
