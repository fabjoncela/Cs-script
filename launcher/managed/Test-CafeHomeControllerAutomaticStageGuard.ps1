#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# All calls fail before any task/proof/paired installation access.
$script=Join-Path $PSScriptRoot 'Install-CafeGitHubHomeControllerUpgrade.ps1'
$common=@{PairedUserSid='S-1-5-21-1-2-3-1001';BaselineVersion='2026.12.23.1';BaselineSource=('a'*40);
    PreviousControllerSha256=('b'*64);ApprovedLegacyArgumentsSha256=('c'*64);AutomaticMaintenanceClaimId=('d'*32);ExplicitConsent=$true;Confirm=$false}
foreach($op in @('Stage','Restore')){
    if((& $script @common -Operation $op -UseLocalMaintenanceConsent) -cne 'NotAuthorized'){throw 'Automatic claim could invoke standalone Stage/Restore.'}
}
if((& $script @common -Operation StageAndCheck) -cne 'NotAuthorized'){throw 'Automatic claim could bypass standing consent.'}
'PASS: exact combined automatic maintenance adapter refuses independent Stage/Restore and absent local consent before installed-state access.'
