#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$process = [Diagnostics.Process]::GetCurrentProcess()
try {
    if (-not [Environment]::UserInteractive -or $process.SessionId -eq 0 -or $identity.IsSystem -or
        ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run the inert fixture in an ordinary, interactive non-elevated Windows session.'
    }
} finally { $identity.Dispose(); $process.Dispose() }
$root = Join-Path ([IO.Path]::GetTempPath()) ('CafeNativeControllerFixture-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($root)
$unsigned = Join-Path $root 'not-produced'
$fixture = Join-Path $root 'fixture'
$tampered = Join-Path $root 'CafeManagedUpdateHost.TamperedFixture.exe'
$builder = Join-Path $PSScriptRoot 'Build-CafeManagedUpdateHost.ps1'
$previousGuard = [Environment]::GetEnvironmentVariable('CAFE_FIXTURE_CALLER_GUARD', 'Process')
$previousTiming = [Environment]::GetEnvironmentVariable('CAFE_HOME_DESKTOP_NATIVE_TIMINGS', 'Process')
function Invoke-Fixture([string]$Exe, [string]$Arguments) {
    if ($Arguments) {
        $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -WindowStyle Hidden -Wait -PassThru
    } else {
        $p = Start-Process -FilePath $Exe -WindowStyle Hidden -Wait -PassThru
    }
    try { return $p.ExitCode }
    finally { $p.Dispose() }
}
try {
    # The partial implementation must not emit production artifacts.
    $failure = $null
    try { & $builder -OutputDirectory $unsigned } catch { $failure = $_.Exception.Message }
    if ($failure -notlike '*No production executable was built*' -or (Test-Path -LiteralPath $unsigned)) {
        throw 'An incomplete production controller did not fail closed.'
    }
    # Inject a transitive sibling import into a private copy of the inert
    # fixture. The actual builder must reject it before producing any EXE.
    $probeSource = Join-Path $root 'closure-probe'
    $probeFixture = Join-Path $probeSource 'fixture'
    $null = [IO.Directory]::CreateDirectory($probeFixture)
    $probeBuilder = Join-Path $probeSource 'Build-CafeManagedUpdateHost.ps1'
    $probeEntry = Join-Path $probeFixture 'Invoke-CafeManagedHomeController.ps1'
    $probeModule = Join-Path $probeFixture 'CafeHomeControllerFixture.psm1'
    $probeOutput = Join-Path $root 'must-not-build'
    try {
        [IO.File]::Copy($builder, $probeBuilder, $false)
        [IO.File]::Copy((Join-Path $PSScriptRoot 'fixture\Invoke-CafeManagedHomeController.ps1'), $probeEntry, $false)
        [IO.File]::WriteAllText($probeModule, 'Import-Module (Join-Path $PSScriptRoot ''CafeUnbundledFixture.psm1'')')
        $failure = $null
        try { & $probeBuilder -OutputDirectory $probeOutput -Fixture } catch { $failure = $_.Exception.Message }
        if ($failure -notlike '*Unbundled sibling module dependency in CafeHomeControllerFixture.psm1*' -or
            (Test-Path -LiteralPath $probeOutput)) {
            throw 'The builder accepted a missing transitive sibling import or emitted an output.'
        }
    } finally {
        [IO.File]::Delete($probeModule)
        [IO.File]::Delete($probeEntry)
        [IO.File]::Delete($probeBuilder)
        [IO.Directory]::Delete($probeFixture, $false)
        [IO.Directory]::Delete($probeSource, $false)
    }
    $build = & $builder -OutputDirectory $fixture -Fixture
    if ($build.Status -cne 'InertFixture' -or [IO.Path]::GetFileName($build.Executable) -cne 'CafeManagedUpdateHost.Fixture.exe') {
        throw 'Fixture was not labelled inert and distinct from production.'
    }
    $env:CAFE_FIXTURE_CALLER_GUARD = 'This caller variable must not reach the fixture entry.'
    $env:CAFE_HOME_DESKTOP_NATIVE_TIMINGS = 'caller-forged-telemetry'
    foreach ($case in @(
        @('--home-migrate',21), @('--home-sign-in',22), @('--home-desktop',23), @('--scheduled',24), @('--home-starter',25),
        @('',64), @('--startup',64), @('--HOME-MIGRATE',64), @('--home-desktop extra',64),
        @('--home-migrate --home-sign-in',64), @('--home-desktop C:\unexpected.ps1',64), @('--home-status extra',64)
    )) {
        $code = Invoke-Fixture $build.Executable $case[0]
        if ($code -ne $case[1]) { throw "Unexpected result for '$($case[0])': $code; expected $($case[1])." }
    }

    # Native status fixture is exact, captures only the closed receipt and
    # never launches a Home Agent or inspects an installed account.
    $start=[Diagnostics.ProcessStartInfo]::new($build.Executable,'--home-status')
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $statusProcess=[Diagnostics.Process]::Start($start)
    try{
        $stdout=$statusProcess.StandardOutput.ReadToEnd();$stderr=$statusProcess.StandardError.ReadToEnd()
        if(-not $statusProcess.WaitForExit(12000) -or $statusProcess.ExitCode -ne 0 -or $stderr -or
           $stdout.Trim() -cne '{"schema":1,"status":"HomeStatusUnavailable"}') {throw 'Native closed status transport failed.'}
    }finally{if(-not $statusProcess.HasExited){$statusProcess.Kill()};$statusProcess.Dispose()}
    $assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($build.Executable))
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
        if($reader.Invoke($null,@($stderrChild,[Diagnostics.Stopwatch]::StartNew())) -ne 75){throw 'Native status admitted child stderr.'}
    }finally{if(-not $stderrChild.HasExited){$stderrChild.Kill()};$stderrChild.Dispose()}
    Write-Output 'PASS: inert native status pipe, child stderr refusal and exact closed positive/negative receipt grammar.'
    & (Join-Path $PSScriptRoot 'Test-CafeHomeStatusJobProcessFixture.ps1') -FixtureExe $build.Executable
    # Mutate one inert resource byte without changing PE size or the recorded digest.
    $bytes = [IO.File]::ReadAllBytes($build.Executable)
    $contents = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
    $marker = 'CAFEFIXTURE_INERT_PAYLOAD_EXACT_BYTES'
    $index = $contents.IndexOf($marker, [StringComparison]::Ordinal)
    if ($index -lt 0 -or $index -ne $contents.LastIndexOf($marker,[StringComparison]::Ordinal)) {
        throw 'Could not identify exactly one inert dependency marker.'
    }
    $bytes[$index] = $bytes[$index] -bxor 1
    [IO.File]::WriteAllBytes($tampered, $bytes)
    if ((Invoke-Fixture $tampered '--home-desktop') -ne 66) { throw 'Damaged embedded dependency was not rejected.' }
    Write-Output 'PASS: fixed native Home operation dispatch, clean child environment, and embedded digest rejection.'
    # Load the actual candidate's proof modules from a flat, isolated
    # extraction, just as the Windows controller loads them. A successful
    # repository import would not catch an embedded-path packaging mistake.
    $candidateDir = Join-Path $root 'candidate'
    $flatDir = Join-Path $root 'embedded'
    $null = [IO.Directory]::CreateDirectory($flatDir)
    $extracted = [Collections.Generic.List[string]]::new()
    $proof = $null
    try {
        $candidate = & $builder -OutputDirectory $candidateDir -ReleaseCandidate
        if ($candidate.Status -cne 'UnsignedReleaseCandidate') { throw 'Unexpected candidate status.' }
        $assembly = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($candidate.Executable))
        $resourceNames = $assembly.GetManifestResourceNames()
        if($resourceNames.Count -ne 41){throw 'Status producer changed legacy-compatible native resource inventory.'}
        if(-not $assembly.GetType('CafeLauncher.HomeController.CafeHomeNativeEarlySplash',$false) -or
           -not $assembly.GetType('CafeManagedFcSplash',$false)){throw 'Compiled trusted native artwork missing.'}
        $hostSource=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeManagedUpdateHost.cs'))
        $startArt=$hostSource.IndexOf('CafeHomeNativeEarlySplash.Start()', [StringComparison]::Ordinal)
        $pathGate=$hostSource.IndexOf('ValidateExistingPath(powerShell, false);',[StringComparison]::Ordinal)
        $stageCreate=$hostSource.IndexOf('Directory.CreateDirectory(target, acl);',[StringComparison]::Ordinal)
        $childStart=$hostSource.IndexOf('using (Process child = Process.Start(start))',[StringComparison]::Ordinal)
        $childBind=$hostSource.IndexOf('CafeHomeNativeEarlySplash.BindChild(child)',[StringComparison]::Ordinal)
        $cancelArt=$hostSource.IndexOf('CafeHomeNativeEarlySplash.Cancel()',[StringComparison]::Ordinal)
        if($pathGate -lt 0 -or $startArt -le $pathGate -or $stageCreate -le $startArt -or $childStart -le $stageCreate -or
           $childBind -le $childStart -or $cancelArt -le $childBind -or
           [regex]::Matches($hostSource,'if \(operation == "HomeDesktop"\) \{ try \{ CafeHomeNativeEarlySplash\.(Start\(\)|BindChild\(child\)|Cancel\(\)); \} catch \{ \} \}').Count -ne 3){throw 'Native HomeDesktop artwork lifecycle not after native gate/before staging, exact child bind or cleanup.'}
        Write-Output 'PASS: candidate embeds same fixed native FC art with unchanged resource inventory; exact HomeDesktop-only pre-stage/child/cleanup source gates.'
        # Exercise the release candidate native startup gate directly.
        $read = $assembly.GetType('CafeLauncher.HomeController.Program', $true).GetMethod('ReadResources', [Reflection.BindingFlags]'NonPublic,Static')
        $admitted = $read.Invoke($null, $null)
        if ($admitted.Count -ne ($resourceNames.Length - 1) -or -not $admitted.ContainsKey('Invoke-CafeManagedHomeController.ps1')) {
            throw 'Release resource startup gate failed.'
        }
        foreach ($name in $resourceNames) {
            # v2 is the separately verified non-script maintenance marker.
            if($name -ceq 'CafeHomeController.Maintenance.v2'){continue}
            if ($name -cnotmatch '\ACafeHomeController\.(Cafe[A-Za-z0-9]+\.psm1|Invoke-CafeManagedHomeController\.ps1)\z') {
                throw 'Unexpected fixed native Home resource.'
            }
            $target = Join-Path $flatDir $Matches[1]
            $resource = $assembly.GetManifestResourceStream($name)
            try {
                $file = [IO.FileStream]::new($target,'CreateNew','Write','None')
                $null = $extracted.Add($target)
                try { $resource.CopyTo($file) } finally { $file.Dispose() }
            } finally { $resource.Dispose() }
        }
        $sourceCheck = Join-Path $PSScriptRoot '../../../tools/Test-CafePowerShellReservedWrites.ps1'
        & $sourceCheck -ExtractedScript $extracted.ToArray()
        $signIn = Join-Path $flatDir 'CafeManagedGitHubHomeSignIn.psm1'
        & (Join-Path $PSScriptRoot '../Test-CafeHomeRemoteUpdateDiscovery.ps1') -Source $signIn
        $proof = Import-Module $signIn -PassThru -Force -DisableNameChecking
        if ('Open-CafeCommittedGitHubHomeAtSignIn' -cnotin $proof.ExportedFunctions.Keys) {
            throw 'The native Home candidate is missing its committed release verifier.'
        }
        $statusFunctions=& $proof { @('Get-CafeHomeHeldComponentStatus','Get-CafeHomeControllerReadOnlyStatus','ConvertTo-CafeHomeControllerStatusReceipt')|ForEach-Object {[bool](Get-Command $_ -CommandType Function -ErrorAction SilentlyContinue)} }
        if(@($statusFunctions|Where-Object {-not $_}).Count -or $statusFunctions.Count -ne 3){throw 'Native controller omitted fixed status producer.'}
        $closed=& $proof {ConvertTo-CafeHomeControllerStatusReceipt (Get-CafeHomeControllerReadOnlyStatus 'S-1-5-18' ('a'*64) $null) ('a'*64)}
        if($closed -cne '{"schema":1,"status":"HomeStatusUnavailable"}'){throw 'Embedded status producer did not refuse unverified owner.'}
        $closedCallback=& $proof {
            # Actual captured closure assignment from the embedded function,
            # not a mock implementation. Rejected Boot prevents all file reads.
            $entry=(Get-Command Invoke-CafeGitHubHomeTrayFromVerifiedBoot -CommandType Function).ScriptBlock.Ast
            $bind=@($entry.FindAll({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [Management.Automation.Language.VariableExpressionAst] -and $n.Left.VariablePath.UserPath -ceq 'statusEntry'},$true))
            if($bind.Count -ne 1){throw 'Embedded status binding missing.'}
            $statusCommand=Get-Command Get-CafeHomeHeldComponentStatus -CommandType Function
            $Boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=@{Version='2026.12.24.99'};StillOwnsRoute={$false}}
            . ([scriptblock]::Create($bind[0].Extent.Text))
            $statusEntry
        }
        if($closedCallback -isnot [scriptblock] -or (& $closedCallback) -cne 'HomeStatusUnavailable'){throw 'Embedded captured callback did not preserve its fail-closed route.'}
        $invalid = & $proof { Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid 'S-1-5-18' -AuthenticatedControllerSha256 ('a'*64) }
        if ($invalid -cne 'NotAuthorized') { throw 'The embedded verifier did not reject the wrong Windows owner.' }
        Write-Output 'PASS: embedded GitHub Home verifier loads its complete dependency stack and rejects a different owner.'
    } finally {
        if ($proof) { Remove-Module $proof -ErrorAction SilentlyContinue }
        foreach ($file in $extracted) { [IO.File]::Delete($file) }
        [IO.Directory]::Delete($flatDir,$false)
        if ([IO.Directory]::Exists($candidateDir)) {
            [IO.File]::Delete((Join-Path $candidateDir 'CafeManagedUpdateHost.exe'))
            [IO.Directory]::Delete($candidateDir,$false)
        }
    }
} finally {
    [Environment]::SetEnvironmentVariable('CAFE_FIXTURE_CALLER_GUARD', $previousGuard, 'Process')
    [Environment]::SetEnvironmentVariable('CAFE_HOME_DESKTOP_NATIVE_TIMINGS', $previousTiming, 'Process')
    [IO.File]::Delete($tampered)
    if ([IO.Directory]::Exists($fixture)) {
        [IO.File]::Delete((Join-Path $fixture 'CafeManagedUpdateHost.Fixture.exe'))
        [IO.Directory]::Delete($fixture, $false)
    }
    [IO.Directory]::Delete($root, $false)
}
