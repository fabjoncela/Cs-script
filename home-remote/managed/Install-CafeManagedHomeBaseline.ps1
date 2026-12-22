#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][string]$PackageDirectory,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ControllerVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$RuntimeVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerManifestSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRuntimeManifestSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentBootstrapManifestSha256,
    [switch]$Stage,[switch]$FirstLaunch,[switch]$Enroll
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

# Only run this entry and its sibling modules from the independently
# authenticated installer checkout. The package is data; never load a
# script, policy, or file location from it.
Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeInstallPreflight.psm1') -DisableNameChecking
$package=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PackageDirectory)
$package=[IO.Path]::GetFullPath($package)
$parameters=@{
    ControllerDirectory=(Join-Path $package 'controller')
    RuntimeDirectory=(Join-Path $package 'runtime')
    BootstrapDirectory=(Join-Path $package 'bootstrap')
    IndependentlyVerifiedPublicXml=(Join-Path $package 'controller\home-setup-publisher.xml')
    ControllerVersion=$ControllerVersion
    RuntimeVersion=$RuntimeVersion
    IndependentControllerManifestSha256=$IndependentControllerManifestSha256
    IndependentRuntimeManifestSha256=$IndependentRuntimeManifestSha256
    IndependentBootstrapManifestSha256=$IndependentBootstrapManifestSha256
}
$phases=@(@($Stage,$FirstLaunch,$Enroll) | Where-Object {$_.IsPresent})
if($phases.Count -gt 1){throw 'Stage, first launch, and enrollment are separate steps.'}
if($Enroll){
    if(-not $PSCmdlet.ShouldProcess('the current Windows user','Verify and offer to enroll Home Agent automatic updates')){return}
    # Both the native consent prompt and fresh local/paired evidence are
    # required inside the protected transaction, even with -Confirm:$false.
    $verified=Test-CafeManagedHomeInstallInputs @parameters
    if($verified.Status -cne 'ArtifactsVerifiedNotInstalled'){return 'EnrollmentBlocked'}
    $pins=@{
        ControllerVersion=$ControllerVersion;RuntimeVersion=$RuntimeVersion
        IndependentControllerManifestSha256=$IndependentControllerManifestSha256
        IndependentRuntimeManifestSha256=$IndependentRuntimeManifestSha256
        IndependentBootstrapManifestSha256=$IndependentBootstrapManifestSha256
    }
    $module=Get-Module -Name CafeManagedHomeInstallPreflight -ErrorAction Stop
    if(@($module).Count -ne 1){return 'EnrollmentBlocked'}
    return (& $module {param($plan) Invoke-CafeCleanEnrollmentForCurrentUser $plan} $pins)
}
if($FirstLaunch){
    if(-not $PSCmdlet.ShouldProcess('the current Windows user','Start a single verified Home Agent in maintenance only')){return}
    return (Start-CafeManagedHomeBaseline -IndependentInputs $parameters -ExplicitLocalConsent -Confirm:$false)
}
if(-not $Stage){return (Test-CafeManagedHomeInstallInputs @parameters)}
if(-not $PSCmdlet.ShouldProcess('the current Windows user','Stage verified Cafe Home files without activating the agent')){return}
return (Initialize-CafeManagedHomeBaseline @parameters -ExplicitLocalConsent -Confirm:$false)
