
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterNativeProbe.psm1') -PassThru -DisableNameChecking -Force
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterReadinessProbe-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $parent $name
$held=$null
try{
    $version='2026.12.24.1'
    $built=& (Join-Path $PSScriptRoot 'starter-probe/Build-CafeHomeStarterReadinessProbe.ps1') -OutputDirectory $fixture -Version $version -Fixture
    if($built.Status -cne 'NativeProbeOnlyNotAReceiver'){throw 'Probe build claimed receiver authority.'}
    $digest=(Get-FileHash -LiteralPath $built.Executable -Algorithm SHA256).Hash.ToLowerInvariant()
    $held=[IO.FileStream]::new($built.Executable,'Open','Read','Read')
    $trace=@{Phase='Preflight';ExitCode=$null;ErrorType=''}
    $ready=& $module {param($x,$v,$h,$t) Invoke-CafeStarterNativeProbeAtHeldFile $x $v $h -Fixture -FixtureTrace $t} $held $version $digest $trace
    if($ready -cne 'NativeProbeVerifiedNotActivated'){
        throw "Actual Windows probe rejected the fixture: $ready (phase=$($trace.Phase), exit=$($trace.ExitCode), error=$($trace.ErrorType))."
    }
    # Reproduce the hosted PowerShell console's UTF-8 stdin preamble.
    $originalEncoding=[Console]::InputEncoding
    try{
        [Console]::InputEncoding=[Text.Encoding]::UTF8
        if([Console]::InputEncoding.GetPreamble().Length -ne 3){throw 'UTF-8 preamble fixture was not configured.'}
        $wireTrace=@{Phase='Preflight';ExitCode=$null;ErrorType=''}
        $utf8=& $module {param($x,$v,$h,$t) Invoke-CafeStarterNativeProbeAtHeldFile $x $v $h -Fixture -FixtureTrace $t} $held $version $digest $wireTrace
        if($utf8 -cne 'NativeProbeVerifiedNotActivated'){
            throw "Hosted-style UTF-8 wire failed: $utf8 (phase=$($wireTrace.Phase), exit=$($wireTrace.ExitCode), error=$($wireTrace.ErrorType))."
        }
    }finally{[Console]::InputEncoding=$originalEncoding}
    $wrong=& $module {param($x,$v) Invoke-CafeStarterNativeProbeAtHeldFile $x $v ('0'*64) -Fixture} $held $version
    if($wrong -cne 'NotVerified'){throw 'Wrong binary digest started a probe.'}
    $wrong=& $module {param($x,$h) Invoke-CafeStarterNativeProbeAtHeldFile $x '2026.12.24.2' $h -Fixture} $held $digest
    if($wrong -cne 'ProbeFailed'){throw 'The wrong compiled version was accepted.'}
    $wrong=& $module {param($x,$v,$h) Invoke-CafeStarterNativeProbeAtHeldFile $x $v $h} $held $version $digest
    if($wrong -cne 'NotVerified'){throw 'A native fixture was accepted as a retained production executable.'}
    'PASS: actual x64 hidden child with exact held image, version, PID, session and fresh nonce. Wrong digest/version/fixture path refused. No listener, enrollment, scheduled task or paired setup.'
}finally{
    if($held){$held.Dispose()}
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -ceq $name -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        foreach($file in @('CafeHomeStartBroker.ReadinessFixture.exe','ProbeVersion.cs')){
            [IO.File]::Delete((Join-Path $item.FullName $file))
        }
        [IO.Directory]::Delete($item.FullName,$false)
    }
}
