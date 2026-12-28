#Requires -Version 5.1
# REVIEW MODEL ONLY. No transport, process launch, task, file, or state writes.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-CafeBrokerFields($Object,[string[]]$Names){
    if($Object -isnot [pscustomobject] -or @($Object.PSObject.Properties.Name).Count -ne $Names.Count){return $false}
    foreach($n in $Names){if($n -cnotin $Object.PSObject.Properties.Name){return $false}}
    return $true
}
function Test-CafeBrokerAge($Value,[long]$Max){
    return ($Value -is [int] -or $Value -is [long]) -and $Value -ge 0 -and $Value -le $Max
}
function Test-CafeBrokerId($Value){
    return ($Value -is [string] -and $Value -cmatch '\A[A-Za-z0-9_-]{43}\z')
}
function Get-CafeBrokerDecision($Context){
    $fields=@('validHomePairing','enabledLocally','brokerFreshAgeMs','brokerProtocol','agent','brokerCanStart','eligibleWindowsSession')
    if(-not (Test-CafeBrokerFields $Context $fields)){return 'Unverified'}
    foreach($field in @('validHomePairing','enabledLocally','brokerCanStart','eligibleWindowsSession')){
        if($Context.$field -isnot [bool]){return 'Unverified'}
    }
    if(-not $Context.validHomePairing -or -not $Context.enabledLocally){return 'DisabledLocally'}
    if(-not (Test-CafeBrokerAge $Context.brokerFreshAgeMs 15000) -or $Context.brokerProtocol -isnot [int] -or
       $Context.brokerProtocol -ne 1){return 'NoStartBroker'}
    if($Context.agent -isnot [string]){return 'Unverified'}
    switch -CaseSensitive ($Context.agent){
        'Ready' {return 'AlreadyReady'}
        'Starting' {return 'Starting'}
        'Working' {return 'Working'}
        'Paused' {return 'PausedLocally'}
        'StoppedVerified' {
            if(-not $Context.eligibleWindowsSession){return 'SignInOrUnlockLocally'}
            if(-not $Context.brokerCanStart){return 'StartNotAvailable'}
            return 'CanRequestStart'
        }
        default {return 'AgentStateUnknown'}
    }
}

function Test-CafeBrokerPreviewOffer {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Offer,[Parameter(Mandatory)][pscustomobject]$Observation)

    # Verified transport and local proof are supplied as facts by the test.
    # An HTTP response or snapshot must never self-assert these fields.
    $fields=@('separateStartCredentialVerified','starterCredentialMatchesCurrentPairing','localHomeAllowed',
        'eligibleWindowsSession','workerState','noCS2OrJob','exactSignedLocalStart','requestAlreadyRecorded','responseAgeMs')
    if(-not (Test-CafeBrokerFields $Observation $fields)){return 'Rejected'}
    foreach($field in @('separateStartCredentialVerified','starterCredentialMatchesCurrentPairing','localHomeAllowed',
        'eligibleWindowsSession','noCS2OrJob','exactSignedLocalStart','requestAlreadyRecorded')){
        if($Observation.$field -isnot [bool]){return 'Rejected'}
    }
    if(-not $Observation.separateStartCredentialVerified -or -not $Observation.starterCredentialMatchesCurrentPairing -or
       -not $Observation.localHomeAllowed){return 'RevokedOrDisabled'}
    if(-not (Test-CafeBrokerFields $Offer @('start')) -or -not (Test-CafeBrokerAge $Observation.responseAgeMs 5000)){
        return 'Rejected'
    }
    if($null -eq $Offer.start){return 'NoRequest'}
    if(-not (Test-CafeBrokerId $Offer.start)){return 'Rejected'}
    if($Observation.requestAlreadyRecorded){return 'DuplicateDoNotLaunch'}
    if(-not $Observation.eligibleWindowsSession){return 'SignInOrUnlockLocally'}
    if($Observation.workerState -isnot [string] -or $Observation.workerState -cne 'StoppedVerified'){
        return 'WorkerNotCertainlyStopped'
    }
    if(-not $Observation.noCS2OrJob){return 'DeferredBusy'}
    if(-not $Observation.exactSignedLocalStart){return 'StartTrustUnavailable'}
    # A later trusted runtime must atomically record/consume the same request,
    # revalidate local state under the guard, then start only its fixed entry.
    # No OS-side action exists in this model, including on this result.
    return 'EligibleForAtomicRecord'
}

function Get-CafeBrokerPreviewResult {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$State)
    if(-not (Test-CafeBrokerFields $State @('requestStillFresh','leaseConsumed','osLaunchConfirmed','boundAgentReady'))){
        return 'Unverified'
    }
    foreach($field in $State.PSObject.Properties){
        if($field.Value -isnot [bool]){return 'Unverified'}
    }
    if($State.boundAgentReady -and (-not $State.osLaunchConfirmed -or -not $State.leaseConsumed)){return 'Unverified'}
    if($State.osLaunchConfirmed -and -not $State.leaseConsumed){return 'Unverified'}
    if($State.boundAgentReady){return 'AgentReady'}
    if(-not $State.requestStillFresh){
        if($State.leaseConsumed){return 'OutcomeUnknownDoNotReplay'}
        return 'RequestExpired'
    }
    if($State.osLaunchConfirmed){return 'StartingWaitForAgent'}
    if($State.leaseConsumed){return 'AcceptedNotYetVerified'}
    return 'RequestPending'
}

Export-ModuleMember -Function Get-CafeBrokerDecision,Test-CafeBrokerPreviewOffer,Get-CafeBrokerPreviewResult
