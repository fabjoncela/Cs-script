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
    'PASS: exact numeric-only diagnostic seed, single stage marks, bounded durations, redacted source and no UI text or runtime state mutation.'
}finally{[Environment]::SetEnvironmentVariable('CAFE_CORE_STARTUP_PROBE_V1',$old,'Process')}
