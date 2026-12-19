#Requires -Version 5.1
# Entry point for the same authenticated per-user fleet controller as setup.
# No task installation, signing-key provisioning, elevation, or Home migration.
[CmdletBinding()]
param(
    [switch]$DeploymentApproved,
    [Parameter(Mandatory)][ValidatePattern('\AS-1-\d+(?:-\d+){1,15}\z')][string]$ExpectedUserSid,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$StableResolverPin
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Complete-FleetRefresh([string]$Status,[int]$Code){
    [pscustomobject]@{Status=$Status;ExitCode=$Code} | ConvertTo-Json -Compress
    exit $Code
}
if(-not $DeploymentApproved){Complete-FleetRefresh 'ApprovalRequired' 2}
if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){
    Complete-FleetRefresh 'WrongUserContext' 2
}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$process=[Diagnostics.Process]::GetCurrentProcess()
try{
    $principal=[Security.Principal.WindowsPrincipal]::new($identity)
    if($identity.IsSystem -or $identity.User.Value -cne $ExpectedUserSid -or $process.SessionId -eq 0 -or
       $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        Complete-FleetRefresh 'WrongUserContext' 2
    }
}finally{$identity.Dispose();$process.Dispose()}
try{
    # These bits are delivered by the trusted controller from the reviewed
    # deployment bundle, not selected by a runtime release or user input.
    $worker=Join-Path $PSScriptRoot 'CafeManagedCoreUpdate.psm1'
    $mod=Import-Module $worker -DisableNameChecking -ErrorAction Stop -PassThru
    $result=& $mod {
        param($pin,$resolver)
        Invoke-CafeManagedCoreOnlyUpdate -IndependentPublisherPin $pin -StableResolverPin $resolver
    } $IndependentPublisherPin $StableResolverPin
    $status=[string]$result.Status
    if($status -cnotmatch '\A[A-Za-z][A-Za-z0-9]{0,48}\z'){Complete-FleetRefresh 'InvalidUpdateResult' 1}
    if($status -cin @('Updated','AlreadyCurrent','NoEligibleRelease')){Complete-FleetRefresh $status 0}
    if($status -cin @('Busy','DeferredBusy','ReleaseFeedUnavailable','ReleaseDownloadUnavailable')){Complete-FleetRefresh $status 3}
    Complete-FleetRefresh $status 1
}catch{Complete-FleetRefresh 'UpdateFailed' 1}
