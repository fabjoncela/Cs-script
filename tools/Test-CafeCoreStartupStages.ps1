#Requires -Version 5.1
# Native 5.1 diagnostic prefix only. No installer, launcher, profile, proof or live task runs.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$source=[IO.File]::ReadAllText((Join-Path $root 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1')) -replace '\r\n',"`n"
# Windows PowerShell 5.1 supports no Unicode escapes; use literal anchor.
$marker='    $runner=@'+[char]39+"`n"
$at=$source.IndexOf($marker,[StringComparison]::Ordinal)
if($at -lt 0){throw 'Missing exact verified runner diagnostic prefix'}
$begin=$at+$marker.Length;$end=$source.IndexOf("`n"+'$lease=$null'+"`n",$begin,[StringComparison]::Ordinal)
if($end -lt $begin){throw 'Missing exact diagnostic boundary'}
$prefix=[scriptblock]::Create($source.Substring($begin,$end-$begin))
$old=$env:CAFE_CORE_STARTUP_PROBE_V1
try{
    $env:CAFE_CORE_STARTUP_PROBE_V1='bogus path and secret'
    . $prefix
    if($env:CAFE_CORE_STARTUP_PROBE_V1 -or (Get-CafeCoreStartupTimingSummary 'private secret') -notmatch 'proof=-1.*source=Unknown$'){throw 'Invalid diagnostic seed/source accepted'}
    $now=[Diagnostics.Stopwatch]::GetTimestamp();$hz=[Diagnostics.Stopwatch]::Frequency
    $env:CAFE_CORE_STARTUP_PROBE_V1=(@(($now-6*$hz),($now-5*$hz),($now-4*$hz),($now-3*$hz),($now-2*$hz),($now-$hz)) -join ',')
    . $prefix
    if((Get-CafeCoreStartupTimingSummary 'Backend') -notmatch '^CafeStartupStagesV1 entryBeforeProof=1000 proof=1000 proofToPreflight=1000 preflight=1000 spawnPrep=1000 hostBoot=[0-9]+.*source=Backend$'){throw 'Exact parent stage seed was not recovered'}
    foreach($phase in 'ReverifyStart','ReverifyEnd','PayloadInvoke','PayloadEntry','Shown','Paint','ProfileSettled','ChecksSettled'){Mark-CafeCoreStartupTiming $phase}
    $first=$script:CafeCoreStageTicks.Shown;Mark-CafeCoreStartupTiming 'Shown';Mark-CafeCoreStartupTiming 'arbitrary path'
    if($script:CafeCoreStageTicks.Shown -ne $first -or $script:CafeCoreStageTicks.ContainsKey('arbitrary path') -or $script:CafeCoreStageTicks.Count -ne 15){throw 'Repeated or unknown timing stage modified bounded trace'}
    $label=[pscustomobject]@{IsDisposed=$false;AccessibleDescription='';Text='unchanged'}
    Set-CafeCoreStartupTimingAccessible $label 'GitHubMirror'
    if($label.Text -cne 'unchanged' -or $label.AccessibleDescription -notmatch '^CafeStartupStagesV1 .*source=GitHubMirror$' -or $label.AccessibleDescription.Length -gt 400){throw 'Bounded diagnostic accessibility output failed'}
    $script:CafeCoreStageTicks.HostEntry=$now+1000*$hz
    if((Get-CafeCoreStartupTimingSummary 'LocalFallback') -notmatch 'hostBoot=-1.*source=LocalFallback$'){throw 'Unbounded duration falsely reported'}
    Add-Type -AssemblyName System.Windows.Forms,Accessibility
    $native=[Windows.Forms.Label]::new()
    try{$native.Text='CAFE';Set-CafeCoreStartupTimingAccessible $native 'Backend';if($native.AccessibilityObject.Description -cne $native.AccessibleDescription -or $native.Text -cne 'CAFE' -or $native.AccessibleDescription -notmatch '^CafeStartupStagesV1 .*source=Backend$'){throw 'Native hidden label diagnostic accessibility mismatch'}}finally{$native.Dispose()}
    Mark-CafeCoreStartupTiming 'StartupCompileStart'
    if((Get-CafeCoreStartupTimingSummary 'Backend') -cnotmatch '^CafeStartupStagesV2 .*startupCompile=-1 dashboardLayout=-1 source=Backend$'){throw 'Partial V2 stage was not Unknown'}
    $script:CafeCoreStageTicks.StartupCompileEnd=$script:CafeCoreStageTicks.StartupCompileStart+2*$hz
    Mark-CafeCoreStartupTiming 'DashboardLayoutStart'
    $script:CafeCoreStageTicks.DashboardLayoutEnd=$script:CafeCoreStageTicks.DashboardLayoutStart+$hz
    $v2=Get-CafeCoreStartupTimingSummary 'Backend'
    if($v2 -cnotmatch '^CafeStartupStagesV2 .*startupCompile=2000 dashboardLayout=1000 source=Backend$' -or $v2.Length -gt 450){throw 'Exact V2 bounded compile/layout evidence missing'}
    'PASS: exact numeric-only diagnostic seed, single stage marks, bounded durations, redacted source and no UI text or runtime state mutation.'
}finally{[Environment]::SetEnvironmentVariable('CAFE_CORE_STARTUP_PROBE_V1',$old,'Process')}

# Measure the exact always-on helper in an isolated, previously empty native
# Windows PowerShell process. No launcher UI, data, action, network or cache.
$fixture=@'
param([string]$Raw)
$ErrorActionPreference='Stop'
if('CafeTimingTrace' -as [type]){throw 'Cold compile fixture was already loaded'}
$raw=[IO.File]::ReadAllText($Raw)
$anchor='# POWERSHELL_GUI'+[char]13+[char]10
$at=$raw.IndexOf($anchor,[StringComparison]::Ordinal)
if($at -lt 0){throw 'Missing launcher payload'}
$tok=$null;$err=$null
$a=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($at+$anchor.Length),[ref]$tok,[ref]$err)
if($err.Count){throw 'Invalid launcher payload'}
$block=@($a.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.PipelineAst] -and
    $_.Extent.Text.StartsWith('Add-Type -Language CSharp -TypeDefinition',[StringComparison]::Ordinal) -and
    $_.Extent.Text.Contains('public static class CafeTimingTrace {')})
if($block.Count -ne 1){throw 'Missing exact always-on startup helper'}
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$timer=[Diagnostics.Stopwatch]::StartNew()
. ([scriptblock]::Create($block[0].Extent.Text))
$timer.Stop()
$names=@('CafeTimingTrace','CafeLauncherUpdateBackgroundWorker','CafeLiveLogHistoryBackgroundWorker','CafeTimingEntry')
if(@($names|Where-Object {-not ($_ -as [type])}).Count){throw 'Exact helper type inventory failed'}
$id=[CafeTimingTrace]::Start('Local','Cold fixture','')
[CafeTimingTrace]::Complete($id,'Success',0)
if(@([CafeTimingTrace]::Snapshot()).Count -ne 1 -or [CafeTimingTrace]::Snapshot()[0].Outcome -cne 'Success'){throw 'Exact helper functional cold fixture failed'}
Write-Output ('PASS: cold exact always-on helper native compile '+$timer.ElapsedMilliseconds+' ms')
'@
$folder=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreStartupCompileFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
$file=Join-Path $folder 'helper-test.ps1'
try{
    [IO.File]::WriteAllText($file,$fixture,[Text.UTF8Encoding]::new($false))
    $nativeExe=Join-Path $PSHOME 'powershell.exe'
    if(-not [IO.File]::Exists($nativeExe)){throw 'Cold fixture requires Windows PowerShell 5.1'}
    $sample=@(& $nativeExe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File $file -Raw (Join-Path $root 'cafe.bat'))
    if($LASTEXITCODE -or @($sample|Where-Object {$_ -cmatch '^PASS: cold exact always-on helper native compile [0-9]{1,6} ms$'}).Count -ne 1){throw 'Exact cold native compile fixture failed'}
    $sample
}finally{if([IO.File]::Exists($file)){[IO.File]::Delete($file)};[IO.Directory]::Delete($folder)}
