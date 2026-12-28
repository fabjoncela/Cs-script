#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerContract.psm1') -DisableNameChecking
function Eq($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
$cap=[pscustomobject]@{validHomePairing=$true;enabledLocally=$true;brokerFreshAgeMs=10;brokerProtocol=1
    agent='StoppedVerified';brokerCanStart=$true;eligibleWindowsSession=$true}
Eq (Get-CafeBrokerDecision $cap) 'CanRequestStart' 'fresh verified capability'
$cap.brokerFreshAgeMs=50000
Eq (Get-CafeBrokerDecision $cap) 'NoStartBroker' 'stale capability, not replaced by PC reachability'
$cap.brokerFreshAgeMs=20
$cap.agent='Unknown'
Eq (Get-CafeBrokerDecision $cap) 'AgentStateUnknown' 'stale agent status is not proven stop'
$cap.agent='Paused'
Eq (Get-CafeBrokerDecision $cap) 'PausedLocally' 'pause is not remotely overridden'
$cap.agent='StoppedVerified';$cap.eligibleWindowsSession=$false
Eq (Get-CafeBrokerDecision $cap) 'SignInOrUnlockLocally' 'no desktop login bypass'
$cap.enabledLocally='true'
Eq (Get-CafeBrokerDecision $cap) 'Unverified' 'nonbool opt-in'
$cap.enabledLocally=$false
Eq (Get-CafeBrokerDecision $cap) 'DisabledLocally' 'local stop always wins'

$offer=[pscustomobject]@{start=('a'*43)}
$probe=[pscustomobject]@{separateStartCredentialVerified=$true;starterCredentialMatchesCurrentPairing=$true
    localHomeAllowed=$true;eligibleWindowsSession=$true;workerState='StoppedVerified';noCS2OrJob=$true
    exactSignedLocalStart=$true;requestAlreadyRecorded=$false;responseAgeMs=100}
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'EligibleForAtomicRecord' 'otherwise eligible, nothing actually launched'
$offer|Add-Member NoteProperty command 'invalid'
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'Rejected' 'arbitrary command rejected'
$offer.PSObject.Properties.Remove('command')
$probe.separateStartCredentialVerified=$false
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'RevokedOrDisabled' 'ordinary session token cannot assert broker identity'
$probe.separateStartCredentialVerified=$true
$probe.localHomeAllowed=$false
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'RevokedOrDisabled' 'local stop wins after request'
$probe.localHomeAllowed=$true
$probe.starterCredentialMatchesCurrentPairing=$false
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'RevokedOrDisabled' 'old pairing scope cannot be carried over'
$probe.starterCredentialMatchesCurrentPairing=$true
$offer.start=$null
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'NoRequest' 'empty poll is normal'
$offer.start='a'*42
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'Rejected' 'opaque ID must be exact length'
$offer.start='a'*43
$probe.responseAgeMs=5001
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'Rejected' 'old monotonic poll observation'
$probe.responseAgeMs=1
$probe.requestAlreadyRecorded=$true
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'DuplicateDoNotLaunch' 'no replay after consumption'
$probe.requestAlreadyRecorded=$false
$probe.noCS2OrJob=$false
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'DeferredBusy' 'CS2/job guard'
$probe.noCS2OrJob=$true
$probe.exactSignedLocalStart=$false
Eq (Test-CafeBrokerPreviewOffer $offer $probe) 'StartTrustUnavailable' 'no fallback to stale or arbitrary executable'

$result=[pscustomobject]@{requestStillFresh=$true;leaseConsumed=$false;osLaunchConfirmed=$false;boundAgentReady=$false}
Eq (Get-CafeBrokerPreviewResult $result) 'RequestPending' 'pending is not success'
$result.leaseConsumed=$true
Eq (Get-CafeBrokerPreviewResult $result) 'AcceptedNotYetVerified' 'receipt not success'
$result.requestStillFresh=$false
Eq (Get-CafeBrokerPreviewResult $result) 'OutcomeUnknownDoNotReplay' 'lost ack does not replay'
$result.requestStillFresh=$true;$result.osLaunchConfirmed=$true
Eq (Get-CafeBrokerPreviewResult $result) 'StartingWaitForAgent' 'process is not readiness'
$result.boundAgentReady=$true
Eq (Get-CafeBrokerPreviewResult $result) 'AgentReady' 'matching agent readiness'
$result.leaseConsumed=$false
Eq (Get-CafeBrokerPreviewResult $result) 'Unverified' 'unsolicited readiness is not proof'
Write-Host 'Home start broker contract fixture passed. No commands, services, network, tasks or launches.'
