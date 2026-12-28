#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeNativeRouteEvidence.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -ErrorAction Stop

function Test-CafeManagedHomeSignInRouteProof($Evidence) {
    # An unchanged sign-in route can mean it was absent or deliberately
    # disabled. Only the exact replacement route can enter managed startup.
    return [bool]($Evidence -and $Evidence.Status -ceq 'SignedAfterObserved' -and
        $Evidence.SignIn -ceq 'After' -and $Evidence.Desktop -cin @('After','Unchanged'))
}

function Invoke-CafeManagedHomeSignInRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ExpectedVersion,
        [Parameter(Mandatory)][ValidateCount(1,710000)][byte[]]$ApprovedIntent,
        [Parameter(Mandatory)][ValidateCount(384,512)][byte[]]$ApprovalSignature,
        [Parameter(Mandatory)][scriptblock]$InteractiveIdleCheck
    )
    # The installing controller must first establish durable approved
    # authority. Route observation is not itself approval or permission.
    try{
        $argsRoute=@{
            OwnerSid=$OwnerSid;AuthenticatedControllerSha256=$AuthenticatedControllerSha256
            ApprovedLegacyArgumentsSha256=$ApprovedLegacyArgumentsSha256;ExpectedVersion=$ExpectedVersion
            ApprovedIntent=$ApprovedIntent.Clone();ApprovalSignature=$ApprovalSignature.Clone()
            ExplicitLocalConsent=$true
        }
        $observe=Get-Command Get-CafeManagedHomeNativeRouteEvidence -CommandType Function -ErrorAction Stop
        $accept=Get-Command Test-CafeManagedHomeSignInRouteProof -CommandType Function -ErrorAction Stop
        if(-not (& $accept (& $observe @argsRoute))){return 'RouteNeedsReview'}
        $idle={
            param($store)
            if(-not (& $accept (& $observe @argsRoute))){return $false}
            $result=& $InteractiveIdleCheck $store
            return ($result -is [bool] -and $result)
        }.GetNewClosure()
        # The lifecycle independently verifies signed managed ownership,
        # the current Windows logon and the once-per-logon start receipt.
        return (Start-CafeManagedHomeAgentAtSignIn -OwnerSid $OwnerSid -IndependentPublisherPin $IndependentPublisherPin -InteractiveIdleCheck $idle)
    }catch{return 'RouteNeedsReview'}
}

Export-ModuleMember -Function Invoke-CafeManagedHomeSignInRoute
