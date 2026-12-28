#Requires -Version 5.1
# Source-only projection and bounded in-window diagnostic history. The caller
# must separately authenticate the exact host, held resources and local
# selection. This parser does not grant proof/operation authority. No log
# file, process, registry, network, settings or enrollment write is performed.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

$script:Success='DurableInstalledActiveSelectionProofOnlyV1'
$script:Labels=[ordered]@{
    NotChecked='Installed versions not checked'
    Checking='Checking installed version proof'
    Verified='Installed versions verified'
    Stale='Last verified (stale)'
    OwnerScope='Owner or eligible desktop scope unavailable'
    ActivityBusy='Existing local activity fence busy'
    SelectionUnavailable='Authenticated installed selection unavailable'
    ImmutableReleaseUnavailable='Selected immutable release unavailable'
    RetainedProofUnavailable='Selected retained runtime proof unavailable'
    ScopeChanged='Owner, route or held scope changed'
    SelectionChanged='Installed selection changed during observation'
    CaptureExpired='Installed proof observation expired'
    ProjectionUnavailable='Installed proof projection unavailable'
    StartUnavailable='Native proof could not be started'
    BundleChanged='Held status bundle changed'
    Timeout='Native proof capture timed out'
    OutputTooLong='Native proof output outside bounds'
    NativeError='Native proof reported an error'
    NativeNonzero='Native proof did not complete successfully'
    NativeOwnerAdmissionUnavailable='Native owner admission unavailable'
    NativeContainmentUnavailable='Native containment or capture unavailable'
    NativeBundleUnavailable='Native bundle or host unavailable'
    InvalidReceipt='Native receipt rejected'
    TransportUnavailable='Native proof transport unavailable'
}
$script:FreshTicks=[TimeSpan]::FromSeconds(15).Ticks
$script:HistoryLimit=12

function Test-CafeCenterDurableVersionReview([string]$Version){
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return $false}
    $date=[DateTime]::MinValue
    return [DateTime]::TryParseExact($Version.Substring(0,10),'yyyy.MM.dd',
        [Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)
}
function Test-CafeCenterDurableClockReview([long]$Ticks){
    return ($Ticks -gt 0 -and $Ticks -le [DateTime]::MaxValue.Ticks)
}
function New-CafeCenterDurableCaptureResultReview([string]$Outcome,$Receipt=$null){
    [pscustomobject]@{Outcome=$Outcome;Receipt=$Receipt}
}
function ConvertFrom-CafeCenterDurableStatusCaptureReview(
    [string]$Text,[bool]$ErrorPresent,[int]$ExitCode,[string]$ExpectedController,[long]$NowUtcTicks
){
    # The admitted Windows native host writes exactly one CRLF-terminated
    # canonical line. No stdout, stderr, paths, secrets, arbitrary failure
    # reason or numeric exit code can enter display or diagnostics.
    if($ErrorPresent){return (New-CafeCenterDurableCaptureResultReview 'NativeError')}
    if($Text.Length -gt 256){return (New-CafeCenterDurableCaptureResultReview 'OutputTooLong')}
    if(-not (Test-CafeCenterDurableClockReview $NowUtcTicks) -or -not (Test-CafeCenterDurableVersionReview $ExpectedController)){
        return (New-CafeCenterDurableCaptureResultReview 'ProjectionUnavailable')
    }
    if($ExitCode -eq 0){
        if($Text -cnotmatch '\A\{"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"(?<v>[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})","agent":"\k<v>","controller":"(?<c>[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})","nativeStatus":"Unknown","observedUtcTicks":(?<t>[1-9][0-9]{17})\}\r\n\z'){
            return (New-CafeCenterDurableCaptureResultReview 'InvalidReceipt')
        }
        $runtime=$Matches.v;$controller=$Matches.c;$ticks=0L
        if(-not [long]::TryParse($Matches.t,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$ticks) -or
           -not (Test-CafeCenterDurableClockReview $ticks) -or -not (Test-CafeCenterDurableVersionReview $runtime) -or
           -not (Test-CafeCenterDurableVersionReview $controller) -or $controller -cne $ExpectedController){
            return (New-CafeCenterDurableCaptureResultReview 'InvalidReceipt')
        }
        if($ticks -gt $NowUtcTicks -or $NowUtcTicks-$ticks -gt $script:FreshTicks){
            return (New-CafeCenterDurableCaptureResultReview 'CaptureExpired')
        }
        $receipt=[pscustomobject][ordered]@{Schema=1;Status=$script:Success;Runtime=$runtime;Agent=$runtime;
            Controller=$controller;NativeStatus='Unknown';ObservedUtcTicks=$ticks}
        return (New-CafeCenterDurableCaptureResultReview 'Verified' $receipt)
    }
    if($ExitCode -eq 71 -and $Text -cmatch '\A\{"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"(?<reason>OwnerScope|ActivityBusy|SelectionUnavailable|ImmutableReleaseUnavailable|RetainedProofUnavailable|ScopeChanged|SelectionChanged|CaptureExpired|ProjectionUnavailable)"\}\r\n\z'){
        # Only accepted on the fixed failure exit; a success-shaped nonzero,
        # a failure-shaped zero, unclassified raw text and extras all refuse.
        return (New-CafeCenterDurableCaptureResultReview $Matches.reason)
    }
    switch($ExitCode){
        69 {return (New-CafeCenterDurableCaptureResultReview 'NativeOwnerAdmissionUnavailable')}
        70 {return (New-CafeCenterDurableCaptureResultReview 'NativeContainmentUnavailable')}
        72 {return (New-CafeCenterDurableCaptureResultReview 'NativeBundleUnavailable')}
        default {return (New-CafeCenterDurableCaptureResultReview 'NativeNonzero')}
    }
}
function Test-CafeCenterDurableAcceptedShapeReview($Receipt,[string]$ExpectedController){
    # A state/UI integrity check only, NOT admission of caller-provided proof.
    try{
        if($Receipt -isnot [pscustomobject] -or ($Receipt.PSObject.Properties.Name -join ',') -cne
           'Schema,Status,Runtime,Agent,Controller,NativeStatus,ObservedUtcTicks'){return $false}
        return ($Receipt.Schema -is [int] -and $Receipt.Schema -eq 1 -and $Receipt.Status -is [string] -and
            $Receipt.Status -ceq $script:Success -and $Receipt.Runtime -is [string] -and
            $Receipt.Agent -is [string] -and $Receipt.Agent -ceq $Receipt.Runtime -and
            (Test-CafeCenterDurableVersionReview $Receipt.Runtime) -and
            $Receipt.Controller -is [string] -and $Receipt.Controller -ceq $ExpectedController -and
            (Test-CafeCenterDurableVersionReview $Receipt.Controller) -and
            $Receipt.NativeStatus -is [string] -and $Receipt.NativeStatus -ceq 'Unknown' -and
            $Receipt.ObservedUtcTicks -is [long] -and (Test-CafeCenterDurableClockReview $Receipt.ObservedUtcTicks))
    }catch{return $false}
}
function New-CafeCenterDurableStatusHistoryReview([string]$ExpectedController){
    if(-not (Test-CafeCenterDurableVersionReview $ExpectedController)){throw 'Independent controller version unavailable.'}
    # This state belongs only to one independently admitted holder window.
    # Do not serialize it, share it between sessions or import caller state.
    [pscustomobject]@{ExpectedController=$ExpectedController;LastAccepted=$null;Fresh=$false;
        Outcome='NotChecked';Events=[Collections.Generic.List[object]]::new()}
}
function Add-CafeCenterDurableDiagnosticRowReview($State,[string]$Outcome,[long]$NowUtcTicks,[int]$DurationMs){
    if($Outcome -cnotin @($script:Labels.Keys) -or -not (Test-CafeCenterDurableClockReview $NowUtcTicks)){
        throw 'Closed status diagnostic unavailable.'
    }
    $elapsed=if($DurationMs -ge 0 -and $DurationMs -le 120000){$DurationMs}else{-1}
    while($State.Events.Count -ge $script:HistoryLimit){$State.Events.RemoveAt(0)}
    # Only fixed outcome enum, UTC ticks and bounded elapsed milliseconds.
    $State.Events.Add([pscustomobject][ordered]@{UtcTicks=$NowUtcTicks;Outcome=$Outcome;DurationMs=[int]$elapsed})
}
function Add-CafeCenterDurableStatusEventReview($State,[string]$Outcome,[long]$NowUtcTicks,[int]$DurationMs=-1){
    # A transport/timeout/stale notification cannot promote any version. The
    # sole accepted proof path is Add-CafeCenterDurableStatusCaptureReview.
    if($Outcome -ceq 'Verified' -or $Outcome -cnotin @($script:Labels.Keys) -or
       -not (Test-CafeCenterDurableClockReview $NowUtcTicks)){throw 'Closed status event unavailable.'}
    $State.Outcome=$Outcome;$State.Fresh=$false
    Add-CafeCenterDurableDiagnosticRowReview $State $Outcome $NowUtcTicks $DurationMs
}
function Add-CafeCenterDurableStatusCaptureReview(
    $State,[string]$Text,[bool]$ErrorPresent,[int]$ExitCode,[long]$NowUtcTicks,[int]$DurationMs=-1
){
    if(-not (Test-CafeCenterDurableClockReview $NowUtcTicks)){throw 'Closed status event unavailable.'}
    $parsed=ConvertFrom-CafeCenterDurableStatusCaptureReview $Text $ErrorPresent $ExitCode $State.ExpectedController $NowUtcTicks
    $outcome=$parsed.Outcome
    if($outcome -ceq 'Verified'){
        if(-not (Test-CafeCenterDurableAcceptedShapeReview $parsed.Receipt $State.ExpectedController)){throw 'Closed status projection unavailable.'}
        # Accept only a strictly newer observation; duplicate or older
        # proof must not replace history after an already accepted one.
        if($State.LastAccepted -and
           (Test-CafeCenterDurableAcceptedShapeReview $State.LastAccepted $State.ExpectedController) -and
           $parsed.Receipt.ObservedUtcTicks -le $State.LastAccepted.ObservedUtcTicks){
            $outcome='CaptureExpired'
        }else{$State.LastAccepted=$parsed.Receipt}
    }
    $State.Fresh=($outcome -ceq 'Verified');$State.Outcome=$outcome
    Add-CafeCenterDurableDiagnosticRowReview $State $outcome $NowUtcTicks $DurationMs
    return $outcome
}
function Get-CafeCenterDurableStatusDisplayReview($State,[long]$NowUtcTicks){
    $display=[ordered]@{InstalledProofState='Unknown';InstalledCafe='Unknown';InstalledAgent='Unknown';InstalledController='Unknown';
        ObservedUtcTicks=0L;ObservedUtc='';NativeControllerStatus='Unknown';AgentHealth='Unknown';LiveLease='Unknown';
        Starter='Unknown';ControlsEnabled=$false;OperationAuthority='None';Admission='ReviewOnly';Diagnostic='Installed version proof unavailable'}
    if($State.Outcome -cin @($script:Labels.Keys)){$display.Diagnostic=$script:Labels[$State.Outcome]}
    if(-not (Test-CafeCenterDurableClockReview $NowUtcTicks) -or
       -not (Test-CafeCenterDurableAcceptedShapeReview $State.LastAccepted $State.ExpectedController)){return [pscustomobject]$display}
    $accepted=$State.LastAccepted
    $fresh=($State.Fresh -is [bool] -and $State.Fresh -and $accepted.ObservedUtcTicks -le $NowUtcTicks -and
        $NowUtcTicks-$accepted.ObservedUtcTicks -le $script:FreshTicks)
    $display.InstalledProofState=if($fresh){'VerifiedInstalledOnly'}else{'LastVerifiedStale'}
    $display.InstalledCafe=$accepted.Runtime;$display.InstalledAgent=$accepted.Agent;$display.InstalledController=$accepted.Controller
    $display.ObservedUtcTicks=$accepted.ObservedUtcTicks
    $display.ObservedUtc=[DateTime]::new($accepted.ObservedUtcTicks,[DateTimeKind]::Utc).ToString('o',[Globalization.CultureInfo]::InvariantCulture)
    if(-not $fresh -and $State.Outcome -ceq 'Verified'){$display.Diagnostic=$script:Labels['Stale']}
    return [pscustomobject]$display
}
function Get-CafeCenterDurableStatusDiagnosticLogReview($State){
    # Return a bounded readable, redacted list for a future holder diagnostic
    # surface. Unknown/corrupt entries are omitted, never echoed. No file.
    $lines=[Collections.Generic.List[string]]::new()
    if($State.Events.Count -gt $script:HistoryLimit){return @()}
    foreach($item in $State.Events){
        if($item -isnot [pscustomobject] -or ($item.PSObject.Properties.Name -join ',') -cne 'UtcTicks,Outcome,DurationMs' -or
           $item.UtcTicks -isnot [long] -or -not (Test-CafeCenterDurableClockReview $item.UtcTicks) -or
           $item.Outcome -isnot [string] -or $item.Outcome -cnotin @($script:Labels.Keys) -or
           $item.DurationMs -isnot [int] -or $item.DurationMs -lt -1 -or $item.DurationMs -gt 120000){continue}
        $time=[DateTime]::new($item.UtcTicks,[DateTimeKind]::Utc).ToString('o',[Globalization.CultureInfo]::InvariantCulture)
        $elapsed=if($item.DurationMs -ge 0){'; elapsed '+$item.DurationMs.ToString([Globalization.CultureInfo]::InvariantCulture)+' ms'}else{''}
        $lines.Add($time+' | '+$item.Outcome+' | '+$script:Labels[$item.Outcome]+$elapsed)
    }
    return $lines.ToArray()
}
Export-ModuleMember -Function ConvertFrom-CafeCenterDurableStatusCaptureReview,New-CafeCenterDurableStatusHistoryReview,
    Add-CafeCenterDurableStatusEventReview,Add-CafeCenterDurableStatusCaptureReview,Get-CafeCenterDurableStatusDisplayReview,
    Get-CafeCenterDurableStatusDiagnosticLogReview
