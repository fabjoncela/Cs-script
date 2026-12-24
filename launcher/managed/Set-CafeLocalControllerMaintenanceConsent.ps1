#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Enable','Disable','Status')][string]$Mode,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedControllerSha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking -Force
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if($Mode -ceq 'Status'){
    if(Test-CafeLocalControllerMaintenanceConsent -PairedUserSid $sid -AuthenticatedControllerSha256 $ExpectedControllerSha256){return 'Enabled'}
    return 'NotEnabled'
}
Set-CafeLocalControllerMaintenanceConsent -Mode $Mode -PairedUserSid $sid -AuthenticatedControllerSha256 $ExpectedControllerSha256
