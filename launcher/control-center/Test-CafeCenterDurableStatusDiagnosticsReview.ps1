#Requires -Version 5.1
# Pure native PowerShell fixture. No file/registry writes except test source,
# no process, sockets, owner scope, installed paths or authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeCenterDurableStatusDiagnosticsReview.psm1') -Force -PassThru
function Check([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
$now=[DateTime]::new(2026,12,29,1,30,0,[DateTimeKind]::Utc).Ticks
$controller='2026.12.26.6'
$old='2026.12.28.4';$new='2026.12.28.5'
# Construct exact Windows transport line without relying on host culture.
function NativeLine([string]$Body){$Body+[char]13+[char]10}
function Good([string]$Version,[long]$Ticks,[string]$Controller=$controller){
 NativeLine ('{"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"'+$Version+'","agent":"'+$Version+'","controller":"'+$Controller+'","nativeStatus":"Unknown","observedUtcTicks":'+$Ticks.ToString([Globalization.CultureInfo]::InvariantCulture)+'}')
}
function Fail([string]$Reason){NativeLine ('{"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"'+$Reason+'"}')}
function Capture([string]$Text,[int]$Exit=0,[bool]$Errors=$false,[string]$Pin=$controller,[long]$Clock=$now){
 ConvertFrom-CafeCenterDurableStatusCaptureReview $Text $Errors $Exit $Pin $Clock
}
function Check-Refused([string]$Text,[string]$Reason,[int]$Exit=0,[bool]$Errors=$false,[string]$Pin=$controller,[long]$Clock=$now){
 $r=Capture $Text $Exit $Errors $Pin $Clock
 Check ($r.Outcome -ceq $Reason -and $null -eq $r.Receipt) 'Unexpected diagnostic acceptance/outcome.'
}
try{
    $first=Good $old $now
    $r=Capture $first
    Check ($r.Outcome -ceq 'Verified' -and $r.Receipt.Runtime -ceq $old -and $r.Receipt.Agent -ceq $old -and
           $r.Receipt.Controller -ceq $controller -and $r.Receipt.NativeStatus -ceq 'Unknown' -and
           $r.Receipt.ObservedUtcTicks -is [long] -and $r.Receipt.ObservedUtcTicks -eq $now) 'Exact dynamic receipt did not parse.'
    $r=Capture (Good '2027.01.02.1' $now)
    Check ($r.Outcome -ceq 'Verified' -and $r.Receipt.Runtime -ceq '2027.01.02.1') 'Dynamic next calendar year refused.'

    foreach($reason in @('OwnerScope','ActivityBusy','SelectionUnavailable','ImmutableReleaseUnavailable',
        'RetainedProofUnavailable','ScopeChanged','SelectionChanged','CaptureExpired','ProjectionUnavailable')){
        Check-Refused (Fail $reason) $reason 71
        Check-Refused (Fail $reason) 'InvalidReceipt' 0
    }
    Check-Refused (Good $new $now) 'NativeNonzero' 71
    Check-Refused (Fail 'ownerScope') 'NativeNonzero' 71
    Check-Refused (Fail 'private-credential') 'NativeNonzero' 71
    Check-Refused 'PRIVATE-RAW-PATH-SECRET-ORIGIN' 'NativeNonzero' 71
    Check-Refused (Fail 'OwnerScope') 'NativeOwnerAdmissionUnavailable' 69
    Check-Refused 'arbitrary' 'NativeContainmentUnavailable' 70
    Check-Refused 'arbitrary' 'NativeBundleUnavailable' 72
    Check-Refused 'arbitrary' 'NativeNonzero' 999
    Check-Refused $first 'NativeError' 0 $true
    Check-Refused ('x'*257) 'OutputTooLong'
    Check-Refused ($first.TrimEnd([char]13,[char]10)) 'InvalidReceipt'
    Check-Refused ($first.Replace(([string][char]13+[char]10),[string][char]10)) 'InvalidReceipt'
    Check-Refused (' '+$first) 'InvalidReceipt'
    Check-Refused ($first+[char]13) 'InvalidReceipt'
    Check-Refused ($first.Replace('"runtime":','"runtime":"private-path","runtime":')) 'InvalidReceipt'
    Check-Refused ($first.Replace('"nativeStatus":"Unknown"','"nativeStatus":"HomeRuntimeVerified"')) 'InvalidReceipt'
    Check-Refused ($first.Replace('"agent":"'+$old+'"','"agent":"'+$new+'"')) 'InvalidReceipt'
    Check-Refused ($first.Replace('"schema":1','"schema":"1"')) 'InvalidReceipt'
    Check-Refused (Good '2026.02.30.1' $now) 'InvalidReceipt'
    Check-Refused (Good '2026.12.28.0' $now) 'InvalidReceipt'
    Check-Refused (Good $old $now '2026.12.28.6') 'InvalidReceipt'
    Check-Refused $first 'ProjectionUnavailable' 0 $false '2026.13.26.6'
    Check-Refused $first 'ProjectionUnavailable' 0 $false $controller 0L
    Check-Refused (Good $new ($now+1L)) 'CaptureExpired'
    Check-Refused (Good $new ($now-[TimeSpan]::FromSeconds(15).Ticks-1L)) 'CaptureExpired'
    $r=Capture (Good $new ($now-[TimeSpan]::FromSeconds(15).Ticks))
    Check ($r.Outcome -ceq 'Verified') 'Exact 15-second boundary refused.'
    Check-Refused ((Fail 'ActivityBusy').Replace('"reason":','"reason":"SECRET","reason":')) 'NativeNonzero' 71

    $state=New-CafeCenterDurableStatusHistoryReview $controller
    $d=Get-CafeCenterDurableStatusDisplayReview $state $now
    Check ($d.InstalledProofState -ceq 'Unknown' -and $d.InstalledCafe -ceq 'Unknown' -and $d.InstalledAgent -ceq 'Unknown' -and
           $d.InstalledController -ceq 'Unknown' -and -not $d.ControlsEnabled -and $d.OperationAuthority -ceq 'None') 'Unobserved display overclaimed.'
    Add-CafeCenterDurableStatusEventReview $state 'Checking' $now
    $result=Add-CafeCenterDurableStatusCaptureReview $state $first $false 0 $now 355
    Check ($result -ceq 'Verified') 'Initial capture refused.'
    $d=Get-CafeCenterDurableStatusDisplayReview $state $now
    Check ($d.InstalledProofState -ceq 'VerifiedInstalledOnly' -and $d.InstalledCafe -ceq $old -and $d.InstalledAgent -ceq $old -and
           $d.InstalledController -ceq $controller -and $d.NativeControllerStatus -ceq 'Unknown' -and $d.AgentHealth -ceq 'Unknown' -and
           $d.LiveLease -ceq 'Unknown' -and $d.Starter -ceq 'Unknown' -and -not $d.ControlsEnabled -and $d.OperationAuthority -ceq 'None') 'Installed proof conveyed live/operation authority.'
    $start=$now+[TimeSpan]::FromSeconds(2).Ticks
    $result=Add-CafeCenterDurableStatusCaptureReview $state (Fail 'ActivityBusy') $false 71 $start 2500
    $d=Get-CafeCenterDurableStatusDisplayReview $state $start
    Check ($result -ceq 'ActivityBusy' -and $d.InstalledProofState -ceq 'LastVerifiedStale' -and $d.InstalledCafe -ceq $old -and
           $d.ObservedUtcTicks -eq $now -and $d.Diagnostic -ceq 'Existing local activity fence busy') 'Failure overwrote last accepted typed receipt.'
    $result=Add-CafeCenterDurableStatusCaptureReview $state $first $false 0 $start
    Check ($result -ceq 'CaptureExpired') 'Replay of a previously accepted timestamp promoted stale history.'
    $next=$start+1L
    $result=Add-CafeCenterDurableStatusCaptureReview $state (Good $new $next) $false 0 $next 200
    $d=Get-CafeCenterDurableStatusDisplayReview $state $next
    Check ($result -ceq 'Verified' -and $d.InstalledCafe -ceq $new -and $d.InstalledAgent -ceq $new -and
           $d.ObservedUtcTicks -eq $next) 'Later selected version did not replace accepted history.'
    $d=Get-CafeCenterDurableStatusDisplayReview $state ($next+[TimeSpan]::FromSeconds(15).Ticks)
    Check ($d.InstalledProofState -ceq 'VerifiedInstalledOnly') 'Exact display freshness boundary differs.'
    $d=Get-CafeCenterDurableStatusDisplayReview $state ($next+[TimeSpan]::FromSeconds(15).Ticks+1L)
    Check ($d.InstalledProofState -ceq 'LastVerifiedStale' -and $d.InstalledCafe -ceq $new -and $d.Diagnostic -ceq 'Last verified (stale)') 'Elapsed proof rendered current.'
    $d=Get-CafeCenterDurableStatusDisplayReview $state ($next-1L)
    Check ($d.InstalledProofState -ceq 'LastVerifiedStale' -and $d.InstalledCafe -ceq $new) 'Clock regression rendered current.'
    $result=Add-CafeCenterDurableStatusCaptureReview $state (Good $old ($next-1L)) $false 0 $next
    Check ($result -ceq 'CaptureExpired' -and $state.LastAccepted.Runtime -ceq $new) 'Older delayed proof replaced newer history.'
    $result=Add-CafeCenterDurableStatusCaptureReview $state 'SECRET-PRIVATE-RAW-PATH-DIGEST' $false 71 $next
    Check ($result -ceq 'NativeNonzero' -and $state.LastAccepted.Runtime -ceq $new) 'Unclassified native text replaced accepted history.'
    $logs=@(Get-CafeCenterDurableStatusDiagnosticLogReview $state)
    Check (($logs -join '|') -notmatch 'SECRET|PRIVATE|DIGEST|RAW-PATH' -and ($logs -join '|') -match 'ActivityBusy.*2500 ms') 'Diagnostic raw text leaked or useful timing missing.'
    $expectRefusal=$false
    try{Add-CafeCenterDurableStatusEventReview $state 'Verified' $next}catch{$expectRefusal=$true}
    Check $expectRefusal 'Transport event promoted proof.'
    $expectRefusal=$false
    try{Add-CafeCenterDurableStatusEventReview $state 'SECRET-Unclassified' $next}catch{$expectRefusal=$_.Exception.Message -ceq 'Closed status event unavailable.'}
    Check $expectRefusal 'Unknown event reached diagnostics.'
    for($i=0;$i -lt 20;$i++){Add-CafeCenterDurableStatusEventReview $state 'Timeout' ($next+$i) 999999}
    $logs=@(Get-CafeCenterDurableStatusDiagnosticLogReview $state)
    Check ($logs.Count -eq 12 -and ($logs -join '|') -notmatch '999999|SECRET|ActivityBusy') 'Diagnostic history exceeded limit or raw timing bounds.'
    $state.Events[0].Outcome='RAW-PRIVATE-STATUS'
    $logs=@(Get-CafeCenterDurableStatusDiagnosticLogReview $state)
    Check ($logs.Count -eq 11 -and ($logs -join '|') -notmatch 'RAW-PRIVATE') 'Invalid in-memory diagnostic entry escaped.'
    $d=Get-CafeCenterDurableStatusDisplayReview $state $next
    Check ($d.InstalledProofState -ceq 'LastVerifiedStale' -and $d.InstalledCafe -ceq $new -and
           $d.Starter -ceq 'Unknown' -and -not $d.ControlsEnabled) 'Diagnostic events altered exact installed history or authority.'
    'PASS: dynamic durable receipt grammar, closed diagnostics, stale history, bounded redacted log, no live or operation authority.'
}finally{Remove-Module $module -ErrorAction SilentlyContinue}
