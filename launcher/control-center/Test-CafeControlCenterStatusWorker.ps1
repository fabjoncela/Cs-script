#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenterStatusProvider.ps1')
. (Join-Path $PSScriptRoot 'CafeControlCenterCoreProofStatus.ps1')
. (Join-Path $PSScriptRoot 'CafeControlCenterStatusWorker.ps1')
# Isolated fixture only: fixed named function bodies are copied into real worker.
function Test-CafeCenterFile {return $false}
function Read-CafeCenterJson {return @{Environment='InternetCafe'}}
function Get-CafeCenterField($Row,$Name){return $Row[$Name]}
function Test-CafeCenterLiveAgent {throw 'not called'}
function Get-CafeCenterExactDigest {throw 'not called'}
function Get-CafeCenterPairTag {throw 'not called'}
function Get-CafeCenterBindingEntropy {throw 'not called'}
function Get-CafeCenterBoundHomeTrust {throw 'not called'}
function Test-CafeCenterLocalPathPresent {return $false}
function Get-CafeCenterCoreEntryTrust {throw 'not called'}
function Get-CafeCenterVerifiedCoreRuntimeStatus {throw 'not called'}
$job=Start-CafeCenterStatusJob 'C:\fixture\CafeLauncher'
if(-not $job){throw 'Background worker failed to start.'}
$deadline=[Diagnostics.Stopwatch]::StartNew();do{$r=Read-CafeCenterStatusJob $job;Start-Sleep -Milliseconds 30}while($r.Status -ceq 'Checking' -and $deadline.ElapsedMilliseconds -lt 5000)
if($r.Status -cne 'Checked' -or $r.Rows.Count -ne 1 -or $r.Rows[0].ReasonCode -cne 'CoreUnavailable' -or -not $job.Finished){throw 'Background result unavailable.'}
# Slow mock only. Cancel must never synchronously wait or emit stale rows.
function Get-CafeCenterVerifiedStatus {param($Root,$Now) Start-Sleep -Seconds 10;throw 'late result'}
$job=Start-CafeCenterStatusJob 'C:\fixture\CafeLauncher'
if(-not $job){throw 'Cancel fixture failed to start.'}
$watch=[Diagnostics.Stopwatch]::StartNew();$r=Read-CafeCenterStatusJob $job -Cancel
if($watch.ElapsedMilliseconds -gt 1000 -or $r.Rows.Count -or $r.Status -notin @('Stopping','Unavailable')){throw 'Cancellation blocked or returned data.'}
$limit=[Diagnostics.Stopwatch]::StartNew();while(-not $job.Finished -and $limit.ElapsedMilliseconds -lt 5000){Start-Sleep -Milliseconds 30;$r=Read-CafeCenterStatusJob $job}
if(-not $job.Finished -or $r.Rows.Count){throw 'Cancellation not drained.'}
'PASS: real isolated runspace fixed status worker and bounded asynchronous cancel/drain; no live status or process action.'
