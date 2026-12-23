#Requires -Version 5.1
# Run only from the independently authenticated installer checkout.
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][ValidateSet('Stage','Restore')][string]$Operation,
    [Parameter(Mandatory)][string]$PairedUserSid,
    [Parameter(Mandatory)][string]$BaselineVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$BaselineSource,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PreviousControllerSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
    [string]$ControllerPath,
    [string]$ControllerProofPath,
    [string]$Version,
    [string]$ApprovedSourceSha,
    [string]$IndependentVerifierSha256,
    [string]$IndependentRootSha256,
    [Parameter(Mandatory)][switch]$ExplicitConsent
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
if(-not $PSCmdlet.ShouldProcess('Paired Home controller',$Operation)){return 'NotAuthorized'}
$proof=$null
if($Operation -ceq 'Stage'){
    try{
        $core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
        $new=& $core {param($v) Get-CafeManagedVersion $v} $Version
        $old=& $core {param($v) Get-CafeManagedVersion $v} $BaselineVersion
        if($new -le $old){return 'ControllerVersionNotNewer'}
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeControllerInstall.psm1') -DisableNameChecking
        $verify=@{ControllerPath=$ControllerPath;ProofPath=$ControllerProofPath;Version=$Version;ApprovedSourceSha=$ApprovedSourceSha
            IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        $proof=Install-CafeGitHubHomeController @verify -VerifyOnly -ExplicitConsent -Confirm:$false
        if($proof -is [string] -or $proof.Status -cne 'HomeControllerProofVerified'){return 'ControllerNotVerified'}
    }catch{return 'ControllerNotVerified'}
}
Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking
$argsForRebind=@{Operation=$Operation;PairedUserSid=$PairedUserSid;BaselineVersion=$BaselineVersion;BaselineSource=$BaselineSource
    PreviousControllerSha256=$PreviousControllerSha256;ApprovedLegacyArgumentsSha256=$ApprovedLegacyArgumentsSha256}
if($proof){
    $argsForRebind.VerifiedController=@{Status=$proof.Status;ControllerSha256=$proof.ControllerSha256;ImageBytes=[byte[]]$proof.ImageBytes;MaintenanceV2=$proof.MaintenanceV2}
}
Invoke-CafePublishedHomeControllerRebind @argsForRebind -ExplicitConsent -Confirm:$false
