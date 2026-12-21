#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][string]$PackageDirectory,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ControllerVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$RuntimeVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerManifestSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRuntimeManifestSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentBootstrapManifestSha256,
    [switch]$Stage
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
if(-not $Stage){return (Test-CafeManagedHomeInstallInputs @parameters)}
if(-not $PSCmdlet.ShouldProcess('the current Windows user','Stage verified Cafe Home files without activating the agent')){return}
return (Initialize-CafeManagedHomeBaseline @parameters -ExplicitLocalConsent -Confirm:$false)
