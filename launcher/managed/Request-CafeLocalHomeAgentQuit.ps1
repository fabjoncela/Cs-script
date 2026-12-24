#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedControllerSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{12}\z')][string]$ExpectedAgentBuild
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedHomeSignInTaskRoute.psm1') -PassThru -DisableNameChecking
return (& $module {param($c,$b) Request-CafeExactLocalHomeAgentQuit -ExpectedControllerSha256 $c -ExpectedAgentBuild $b} $ExpectedControllerSha256 $ExpectedAgentBuild)
