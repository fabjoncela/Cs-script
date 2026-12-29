# Validates the in-memory timing recorder without launching CafeLauncher or making network requests.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repoRoot=Split-Path -Parent $PSScriptRoot
$batPath=Join-Path $repoRoot 'cafe.bat'
$lines=[IO.File]::ReadAllLines($batPath)
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'CafeLauncher PowerShell marker was not found.'}
$source=[string]::Join([Environment]::NewLine,[string[]]$lines[($marker+1)..($lines.Length-1)])
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$parseErrors)
if(@($parseErrors).Count){throw ('CafeLauncher PowerShell parse failed: '+$parseErrors[0].Message)}
$stageMarkerAst=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Write-CafeStageMarker'},$true)
if(-not $stageMarkerAst){throw 'Diagnostic startup stage marker is missing.'}
. ([scriptblock]::Create($stageMarkerAst.Extent.Text))
$oldStageEnabled=$env:CAFE_STARTUP_STAGE_MARKERS
$oldStageLog=$env:CAFE_STARTUP_STAGE_LOG
$stageLog=Join-Path ([IO.Path]::GetTempPath()) ('CafeStartupStage-'+[guid]::NewGuid().ToString('N')+'.log')
$existingLog=Join-Path ([IO.Path]::GetTempPath()) ('CafeStartupStage-'+[guid]::NewGuid().ToString('N')+'.log')
$junctionPath=Join-Path ([IO.Path]::GetTempPath()) ('CafeStartupStage-'+[guid]::NewGuid().ToString('N')+'.log')
$junctionTarget=Join-Path $repoRoot ('CafeStageTarget-'+[guid]::NewGuid().ToString('N'))
$junctionCreated=$false;$targetCreated=$false
function Read-HeldCafeStageRows([string]$Path){
    $reader=[IO.StreamReader]::new([IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite))
    try{while(-not $reader.EndOfStream){$reader.ReadLine()}}finally{$reader.Dispose()}
}
try{
    $env:CAFE_STARTUP_STAGE_LOG=$stageLog
    $env:CAFE_STARTUP_STAGE_MARKERS='0'
    Write-CafeStageMarker 'PayloadEntry'
    if(Test-Path -LiteralPath $stageLog){throw 'Disabled startup marker wrote a file.'}
    $env:CAFE_STARTUP_STAGE_MARKERS='1'
    # Test both an existing direct leaf and a real TEMP junction before the
    # successful marker opens its held stream. No admin or symlink privilege.
    [IO.File]::WriteAllText($existingLog,'unchanged')
    $env:CAFE_STARTUP_STAGE_LOG=$existingLog
    Write-CafeStageMarker 'PayloadEntry'
    if([IO.File]::ReadAllText($existingLog) -cne 'unchanged'){throw 'Existing marker leaf was modified.'}
    $null=New-Item -ItemType Directory -Path $junctionTarget -ErrorAction Stop;$targetCreated=$true
    $null=New-Item -ItemType Junction -Path $junctionPath -Target $junctionTarget -ErrorAction Stop;$junctionCreated=$true
    if(([IO.File]::GetAttributes($junctionPath) -band [IO.FileAttributes]::ReparsePoint) -eq 0){throw 'Junction fixture is not a reparse point.'}
    $env:CAFE_STARTUP_STAGE_LOG=$junctionPath
    Write-CafeStageMarker 'PayloadEntry'
    if(@([IO.Directory]::GetFileSystemEntries($junctionTarget)).Count -ne 0){throw 'Direct junction leaf was modified.'}
    $leaf=[IO.Path]::GetFileName($stageLog)
    $env:CAFE_STARTUP_STAGE_LOG=Join-Path $junctionPath $leaf
    Write-CafeStageMarker 'PayloadEntry'
    if(Test-Path -LiteralPath (Join-Path $junctionTarget $leaf)){throw 'Nested junction marker escaped TEMP.'}
    $env:CAFE_STARTUP_STAGE_LOG=$stageLog
    Write-CafeStageMarker 'PayloadEntry'
    Write-CafeStageMarker 'PayloadEntry'
    Write-CafeStageMarker 'payloadentry'
    Write-CafeStageMarker 'UnreviewedStage'
    $rows=@(Read-HeldCafeStageRows $stageLog)
    if($rows.Count -ne 1 -or $rows[0] -notmatch '^PayloadEntry\|\d+\|\d+$'){
        throw 'Startup marker must write each canonical stage once and refuse other names.'
    }
    $switchedLog=Join-Path ([IO.Path]::GetTempPath()) ('CafeStartupStage-'+[guid]::NewGuid().ToString('N')+'.log')
    $env:CAFE_STARTUP_STAGE_LOG=$switchedLog
    Write-CafeStageMarker 'FormConstructed'
    if(Test-Path -LiteralPath $switchedLog){throw 'A held marker changed paths.'}
    $writeRejected=$false
    try{$competing=[IO.File]::Open($stageLog,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite);$competing.Dispose()}
    catch [IO.IOException]{$writeRejected=$true}
    if(-not $writeRejected){throw 'A competing writer opened the held marker.'}
    $env:CAFE_STARTUP_STAGE_LOG=Join-Path $repoRoot ('CafeStartupStage-'+[guid]::NewGuid().ToString('N')+'.log')
    # Use a stage that has not been marked; duplicate suppression must not
    # accidentally make the outside-TEMP negative test pass.
    Write-CafeStageMarker 'FormConstructed'
    if(Test-Path -LiteralPath $env:CAFE_STARTUP_STAGE_LOG){throw 'Startup marker wrote outside TEMP.'}
    $env:CAFE_STARTUP_STAGE_LOG=$stageLog
    foreach($stage in @('FormConstructed','FirstPaint','ProfileSettled','UpdateSettled')){
        Write-CafeStageMarker $stage
        Write-CafeStageMarker $stage
    }
    $rows=@(Read-HeldCafeStageRows $stageLog)
    $expectedStages=@('PayloadEntry','FormConstructed','FirstPaint','ProfileSettled','UpdateSettled')
    if($rows.Count -ne $expectedStages.Count){throw 'Startup markers did not emit exactly five canonical rows.'}
    for($index=0;$index -lt $expectedStages.Count;$index++){
        $parts=$rows[$index].Split('|')
        if($parts.Count -ne 3 -or $parts[0] -cne $expectedStages[$index] -or
           $parts[1] -notmatch '^\d+$' -or $parts[2] -cne ([string][Diagnostics.Stopwatch]::Frequency)){
            throw 'Startup marker row does not match the exact stage/clock contract.'
        }
    }
}finally{
    $env:CAFE_STARTUP_STAGE_MARKERS=$oldStageEnabled
    $env:CAFE_STARTUP_STAGE_LOG=$oldStageLog
    if(Get-Variable CafeStageStream -Scope Script -ErrorAction SilentlyContinue){$script:CafeStageStream.Dispose()}
    if(Test-Path -LiteralPath $stageLog){Remove-Item -LiteralPath $stageLog}
    if(Test-Path -LiteralPath $existingLog){Remove-Item -LiteralPath $existingLog}
    if($junctionCreated){[IO.Directory]::Delete($junctionPath)}
    if($targetCreated){[IO.Directory]::Delete($junctionTarget)}
}
$traceMatch=[regex]::Match($source,"(?s)Add-Type -Language CSharp -TypeDefinition @'\r?\n(.*?)\r?\n'@")
if(-not $traceMatch.Success){throw 'The in-memory timing recorder definition was not found.'}
Add-Type -TypeDefinition ($traceMatch.Groups[1].Value+@'
public static class CafeTimingMockRequests {
    public static long ParallelElapsedMilliseconds { get; private set; }
    public static void Run(int index) {
        long id = CafeTimingTrace.Start("HTTP", "Mock parallel " + index, "https://private-user:private-password@example.test/api/items/76543210/76561198000000000?access_token=private-secret", "Later");
        System.Threading.Thread.Sleep(120);
        CafeTimingTrace.Complete(id, "Success", 200);
    }
    public static void RunParallel() {
        var clock = System.Diagnostics.Stopwatch.StartNew();
        var first = System.Threading.Tasks.Task.Factory.StartNew(delegate { Run(1); });
        var second = System.Threading.Tasks.Task.Factory.StartNew(delegate { Run(2); });
        System.Threading.Tasks.Task.WaitAll(first, second);
        clock.Stop();
        ParallelElapsedMilliseconds = clock.ElapsedMilliseconds;
    }
}
'@) -Language CSharp
$timingFunctions=@('Start-CafeTimingOperation','Complete-CafeTimingOperation','Get-CafeTimingDelegates','New-CafeLauncherUpdateWorker','Invoke-CafeTimedRequest')
foreach($functionName in $timingFunctions){
    $functionAst=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName},$true)
    if(-not $functionAst){throw ('Timing helper function is missing: '+$functionName)}
    . ([scriptblock]::Create($functionAst.Extent.Text))
}
$sentryFactory=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'New-CafeSentryLogWorker'},$true)
if(-not $sentryFactory){throw 'Sentry timing worker factory is missing.'}
. ([scriptblock]::Create($sentryFactory.Extent.Text))
$script:SentryDsn='https://public-key@example.test/1'
$script:LogPath=Join-Path $env:TEMP 'CafeLauncher-timing-test.log'
$script:LauncherRunningRelease='test'
$sentryWorker=New-CafeSentryLogWorker
$sentryWorker.Dispose()

[CafeTimingTrace]::MarkDashboardReady()
$startupId=[CafeTimingTrace]::Start('Local','Mock startup inventory','', 'Startup')
Start-Sleep -Milliseconds 30
[CafeTimingTrace]::Complete($startupId,'Success',0)
$script:mockRequestCalls=0
$mockSuccess=Invoke-CafeTimedRequest -Name 'Mock wrapped success' -Uri 'https://example.test/api/wrapped?key=secret' -Group Later -Request {
    $script:mockRequestCalls++
    Start-Sleep -Milliseconds 30
    [pscustomobject]@{StatusCode=201}
}
if([int]$mockSuccess.StatusCode -ne 201){throw 'The timed request wrapper changed a successful response.'}
$wrapperFailure=$false
try{
    Invoke-CafeTimedRequest -Name 'Mock wrapped failure' -Uri 'https://example.test/api/error?key=secret' -Group Later -Request {
        $script:mockRequestCalls++
        Start-Sleep -Milliseconds 20
        throw 'Mocked request failure'
    }|Out-Null
}catch{$wrapperFailure=$true}
if(-not $wrapperFailure -or $script:mockRequestCalls -ne 2){throw 'The timed wrapper must call each request once and preserve request failures.'}
[CafeTimingMockRequests]::RunParallel()
if([CafeTimingMockRequests]::ParallelElapsedMilliseconds -gt 220){throw 'Mock HTTP spans were not exercised concurrently.'}
$failedId=[CafeTimingTrace]::Start('HTTP','Mock failed request','https://example.test/api/fail?code=private-secret','Later')
[CafeTimingTrace]::Complete($failedId,'Failed',503)
$footer=[pscustomobject]@{Text='Checking profile and updates...';IsDisposed=$false}
$script:ProfileRefreshStatus=@{FabMode='Backend'}
$complete=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Complete-CafeStartupPart'},$true)
if(-not $complete){throw 'Startup terminal UI helper missing'}
. ([scriptblock]::Create($complete.Extent.Text))
& {
    Complete-CafeStartupPart $false
    if([CafeTimingTrace]::StartupIsComplete -or $footer.Text -notmatch 'Checking'){throw 'Finishing update check alone falsely completed startup.'}
    Complete-CafeStartupPart $true
    $finished=[CafeTimingTrace]::StartupElapsedMs
    if($footer.Text -notmatch 'checks finished'){throw 'Terminal state did not replace loading indicator.'}
    Start-Sleep -Milliseconds 20
    Complete-CafeStartupPart $true
    if([CafeTimingTrace]::StartupElapsedMs -ne $finished){throw 'Repeated terminal notification changed startup timing.'}
}
$entries=@([CafeTimingTrace]::Snapshot())
if($entries.Count -ne 6){throw ('Expected six mocked timing entries; found '+$entries.Count)}
if(@($entries|Where-Object {$_.Group -eq 'Startup'}).Count -ne 1 -or
   @($entries|Where-Object {$_.Group -eq 'Later'}).Count -ne 5){
    throw 'Startup and later timing entries were not separated.'
}
if($entries[0].ElapsedMs -lt 20){throw 'Elapsed time was not recorded for the local startup stage.'}
foreach($entry in @($entries|Where-Object {$_.Name -like 'Mock parallel *'})){
    if(-not $entry.IsComplete -or $entry.HttpStatus -ne 200 -or $entry.ElapsedMs -lt 100){
        throw 'A delayed parallel HTTP operation did not retain its end-to-end elapsed time and status.'
    }
    if($entry.HostPath -ne 'example.test/api/items/[id]/[id]' -or $entry.HostPath -match 'private-secret|access_token|private-user|private-password|76543210|76561198000000000'){
        throw 'The timing trace retained a query string, URI credential, or full account identifier.'
    }
}
$failed=$entries|Where-Object {$_.Id -eq $failedId}
if($failed.Outcome -ne 'Failed' -or $failed.HttpStatus -ne 503 -or $failed.HostPath -ne 'example.test/api/fail'){
    throw 'Failed HTTP operation status or query sanitization was not recorded.'
}
$wrappedSuccess=$entries|Where-Object {$_.Name -eq 'Mock wrapped success'}
$wrappedFailure=$entries|Where-Object {$_.Name -eq 'Mock wrapped failure'}
if($wrappedSuccess.Outcome -ne 'Success' -or $wrappedSuccess.HttpStatus -ne 201 -or
   $wrappedFailure.Outcome -ne 'Failed' -or $wrappedFailure.HostPath -ne 'example.test/api/error'){
    throw 'The timed request wrapper did not capture outcomes/status or strip query data.'
}
if($null -eq [CafeTimingTrace]::DashboardReadyMs -or
   [CafeTimingTrace]::StartupElapsedMs -lt 120 -or
   -not [CafeTimingTrace]::StartupIsComplete){
    throw 'Dashboard readiness or total startup timing is missing.'
}
$uiFunction=[regex]::Match($source,'(?s)function Show-CafeStartupApiTimings \{(.*?)\n\}')
if(-not $uiFunction.Success -or $uiFunction.Groups[1].Value -match 'Invoke-WebRequest|Invoke-RestMethod|WebRequest\.Create'){
    throw 'Opening or refreshing the timing dialog must not make a network request.'
}
$deviceFactory=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'New-CafeGitHubDeviceFlowWorker'},$true)
$expander=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Expand-CafeFeatureSource'},$true)
if(-not $deviceFactory -or -not $expander){throw 'Device-flow packed source factory missing.'}
. ([scriptblock]::Create($expander.Extent.Text))
$devicePacked=[regex]::Matches($deviceFactory.Extent.Text,"Expand-CafeFeatureSource '([A-Za-z0-9+/=]+)'")
if($devicePacked.Count -ne 1){throw 'Device-flow packed literal count changed.'}
$deviceSource=Expand-CafeFeatureSource $devicePacked[0].Groups[1].Value
if($deviceSource -cne [IO.File]::ReadAllText((Join-Path $repoRoot 'shared-features/GitHubDeviceFlowWorker.cs'))){throw 'Device-flow embedded source mismatch.'}
if($source -notmatch 'New-Tile "Startup & API Timings" 19 \{ Show-CafeStartupApiTimings \}' -or
   $deviceSource -notmatch 'GitHub device sign-in request' -or
   $source -notmatch 'GitHub graphics history' -or
   $source -notmatch "Name 'PC diagnostics inventory' -Group Later" -or
   $source -notmatch "Name 'Automatic launcher update check dispatch' -Group Startup" -or
   $source -notmatch "Name 'Display and NVIDIA helper initialization' -Group Startup" -or
   $source -notmatch "Name 'Local profile settings load' -Group Startup" -or
   $source -notmatch "Name 'Dashboard construction' -Group Startup" -or
   $source -notmatch "Name 'Initial selected profile refresh' -Group Startup"){
    throw 'The timing button or required startup/API instrumentation is missing.'
}
$dashboardTimingNames=@(
    'Dashboard layout','Dashboard helper setup','Profile card creation',
    'LIVE LOGS controls','Dashboard finalization'
)
foreach($timingName in $dashboardTimingNames){
    if($source -notmatch [regex]::Escape("-Name '$timingName' -Group Startup")){
        throw ('Dashboard construction is missing a startup timing phase: '+$timingName)
    }
}
foreach($timingName in 'Dashboard action tiles','Tools & Apps tiles','Manual DPI controls'){
    if($source -notmatch [regex]::Escape("-Name '$timingName' -Group Later") -or
       $source -match [regex]::Escape("-Name '$timingName' -Group Startup")){
        throw ('Hidden Tools timing is not exclusively deferred: '+$timingName)
    }
}
if($source -notmatch "Name 'Retained log load' -Group Later" -or
   $source -notmatch '\$logToggle\.Add_Click\(\{(?s:.*?)Initialize-LiveLogHistory'){
    throw 'Retained log hydration must run only on demand after the dashboard starts.'
}
if($source -notmatch 'Profile commit ''\+\$profileName' -or
   $source -notmatch 'Profile content ''\+\$profileName' -or
   $source -notmatch "Refresh-ProfileFromBackend -ProfileName 'FabMode' -StartupSnapshot"){
    throw 'Initial profile refresh requests must be named and grouped as startup work.'
}
$updateWorkerMatch=[regex]::Match($source,"(?s)public sealed class CafeLauncherUpdateBackgroundWorker : BackgroundWorker \{(.*?)\n\}")
if(-not $updateWorkerMatch.Success -or
   $updateWorkerMatch.Groups[1].Value -notmatch 'timingStart\("HTTP", "GitHub Get".*"Startup"\)' -or
   $updateWorkerMatch.Groups[1].Value -notmatch 'request\.Timeout = 8000' -or
   $source -match '\$summary\s*=\s*Get-PCDiagnostics\s*\r?\n\s*foreach.*Automatic startup inventory'){
    throw 'Automatic update checks must use a bounded background HTTP worker, and startup must not run PC diagnostics.'
}
$callerThread=[Threading.Thread]::CurrentThread.ManagedThreadId
$updateWorker=New-CafeLauncherUpdateWorker -Uri 'http://127.0.0.1:1/update-check-test'
$updateWorker.RunWorkerAsync()
$workerDeadline=[DateTime]::UtcNow.AddSeconds(5)
while($updateWorker.IsBusy -and [DateTime]::UtcNow -lt $workerDeadline){Start-Sleep -Milliseconds 20}
if($updateWorker.IsBusy -or $updateWorker.WorkerThreadId -eq $callerThread -or -not $updateWorker.ErrorText){
    throw 'The automatic update HTTP request must finish asynchronously on a worker thread and report connection failures.'
}
$updateHttpEntry=@([CafeTimingTrace]::Snapshot()|Where-Object {$_.Name -eq 'GitHub Get' -and $_.Group -eq 'Startup' -and $_.IsComplete})
if(-not $updateHttpEntry.Count -or $updateHttpEntry[-1].Outcome -ne 'Failed'){
    throw 'The background update worker failure was not captured as a completed startup HTTP span.'
}
$updateWorker.Dispose()
for($index=0;$index -lt 510;$index++){
    $id=[CafeTimingTrace]::Start('Local','Bounded trace fixture','', 'Later')
    [CafeTimingTrace]::Complete($id,'Success',0)
}
if(@([CafeTimingTrace]::Snapshot()).Count -ne 500){throw 'Timing trace retention must stay bounded to the latest 500 operations.'}
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
# Real WinForms construction and offscreen paint, no visible desktop/window
# or production initialization. Cold form vs warm form is a fixture sample.
foreach($trial in 0..2){
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $fixture=New-Object Windows.Forms.Form
    $fixture.ClientSize=[Drawing.Size]::new(1080,825)
    $panel=New-Object Windows.Forms.TableLayoutPanel
    $panel.Dock='Fill'
    $label=New-Object Windows.Forms.Label
    $label.Text='Checking profile and updates...'
    $panel.Controls.Add($label)
    $fixture.Controls.Add($panel)
    $paint=@{Seen=$false}
    $fixture.Add_Paint({$paint.Seen=$true}.GetNewClosure())
    $null=$fixture.Handle
    $bitmap=[Drawing.Bitmap]::new(1080,825)
    try{
        $fixture.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,1080,825))
        if(-not $paint.Seen){throw 'Dock-filled native fixture never produced a Form paint.'}
        Write-Host ('Offscreen WinForms fixture '+$trial+' first paint '+$clock.ElapsedMilliseconds+'ms.')
    }finally{$bitmap.Dispose();$fixture.Dispose()}
}

# Load the exact on-demand Settings gate, with the real TabControl and
# an inert status function. No actual credential, runtime or Home proof reads.
$selection=$ast.Find({param($node) $node -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $node.Extent.Text -match '^\$tabs\.Add_Selecting\(' -and $node.Extent.Text -match 'Update-FaceitSettingsPanel'},$true)
if(-not $selection){throw 'Settings inspection must not run during dashboard construction.'}
$tabs=New-Object Windows.Forms.TabControl
$script:FaceitSettingsTab=New-Object Windows.Forms.TabPage
$dash=New-Object Windows.Forms.TabPage
$tabs.TabPages.Add($dash)
$tabs.TabPages.Add($script:FaceitSettingsTab)
$script:FixtureSettingsReads=0
function Write-Log {param($Message,$Level)}
$script:FixtureSettingsFail=$false
function Update-FaceitSettingsPanel {$script:FixtureSettingsReads++;if($script:FixtureSettingsFail){throw 'Inert proof failure'}}
try{
    . ([scriptblock]::Create($selection.Extent.Text))
    $null=$tabs.Handle
    if($script:FixtureSettingsReads -ne 0){throw 'Settings read ran before visiting Settings.'}
    $tabs.SelectedTab=$script:FaceitSettingsTab
    if($script:FixtureSettingsReads -ne 1){throw 'Settings was not checked on entry.'}
    $tabs.SelectedTab=$dash
    $tabs.SelectedTab=$script:FaceitSettingsTab
    if($script:FixtureSettingsReads -ne 2){throw 'Re-entered Settings used stale readiness.'}
    $tabs.SelectedTab=$dash
    $script:FixtureSettingsFail=$true
    $tabs.SelectedTab=$script:FaceitSettingsTab
    if($tabs.SelectedTab -ne $dash -or $script:FixtureSettingsReads -ne 3){throw 'Failed Settings check exposed unvalidated controls.'}
    $script:FixtureSettingsFail=$false
    $tabs.SelectedTab=$script:FaceitSettingsTab
    if($tabs.SelectedTab -ne $script:FaceitSettingsTab -or $script:FixtureSettingsReads -ne 4){throw 'Settings could not retry a failed check.'}
}finally{$tabs.Dispose()}
Write-Host 'PASS: native Settings status verification runs only on entry and refreshes on every revisit.'
Write-Host 'Startup/API timing trace tests passed (mocked delays, failure, parallel calls, grouping, privacy, and no extra UI requests).'
