#Requires -Version 5.1
# Read-only review UI for an independently authenticated Home enrollment build.
# Run from independently reviewed source. Never from a downloaded setup ZIP.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ArchivePath,
    [Parameter(Mandatory)][string]$ProofPath,
    [Parameter(Mandatory)][Collections.IDictionary]$ApprovedPlan,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedWorkflowSha,
    [Parameter(Mandatory)][string]$VerifierPath,
    [Parameter(Mandatory)][string]$TrustedRootPath,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedArchiveSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedProofSha256,
    [switch]$ShowWindow
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$inputs=@{}
foreach($name in @('ArchivePath','ProofPath','ApprovedPlan','ApprovedWorkflowSha','VerifierPath','TrustedRootPath',
    'IndependentVerifierSha256','IndependentRootSha256','ApprovedArchiveSha256','ApprovedProofSha256')){
    $inputs[$name]=$PSBoundParameters[$name]
}
$verified=$false
try{
    Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeFirstEnrollmentBuild.psm1') -DisableNameChecking
    $result=Test-CafeHomeFirstEnrollmentBuildProof @inputs
    $verified=$result.Status -ceq 'HomeFirstEnrollmentBuildVerifiedNotAuthorized' -and
        $result.ActivationAuthorized -is [bool] -and -not $result.ActivationAuthorized
}catch{
    # Never expose local paths or verifier exceptions to the Windows user.
    $verified=$false
}
if($verified){
    $status='BuildProofVerifiedNotInstallable'
    $message='The Home setup build proof was verified. This is a review copy, not an authorized installer. Nothing was installed or changed. Keep using your existing Cafe; wait for the official Home setup from the project owner.'
}else{
    $status='HomeSetupVerificationFailed'
    $message='Could not verify the approved Home setup build. Nothing was installed or changed. Do not run files from the download. Ask the project owner for a new independently verified Home setup.'
}
if($ShowWindow){
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){throw 'Interactive review window is unavailable.'}
    Add-Type -AssemblyName System.Windows.Forms
    $icon=if($verified){[Windows.Forms.MessageBoxIcon]::Information}else{[Windows.Forms.MessageBoxIcon]::Warning}
    [void][Windows.Forms.MessageBox]::Show($message,'Cafe Home setup verification',[Windows.Forms.MessageBoxButtons]::OK,$icon)
}
[pscustomobject]@{Status=$status;ProofVerified=$verified;ActivationAuthorized=$false;Message=$message}
