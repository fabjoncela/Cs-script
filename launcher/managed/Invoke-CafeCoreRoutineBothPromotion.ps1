#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# A distinct bot-only caller of the exact common paired sequence. The
# manual Both wrapper and its owner-only protected approval remain unchanged.
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main' -or
   $env:GITHUB_ACTOR -cne 'github-actions[bot]' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'github-actions[bot]' -or
   $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CAFE_ROUTINE_RELEASES_ENABLED -cne 'true' -or
   $env:CAFE_CORE_ROUTINE_BOTH_ENABLED -cne 'true' -or $env:CAFE_CORE_PAIRED_PROMOTION_ENABLED -cne 'true' -or
   $env:CAFE_CORE_ROUTINE_PROMOTION_ENABLED -cnotin @($null,'','false') -or
   $env:REQUESTED_CORE_PACKAGE -cne 'RoutineBoth' -or $Version -cne $env:REQUESTED_CORE_VERSION -or $env:ROUTINE_PILOT_RUN -cnotmatch '\A[1-9][0-9]{0,18}\z' -or
   $env:ROUTINE_SNAPSHOT_SHA256 -cnotmatch '\A[a-f0-9]{64}\z' -or
   $env:ROUTINE_ADMITTED_SNAPSHOT_SHA256 -cne $env:ROUTINE_SNAPSHOT_SHA256 -or
   $env:REQUESTED_PAIR_SHA256 -cnotmatch '\A[a-f0-9]{64}\z' -or -not $env:APPROVED_CORE_PROMOTIONS -or -not $env:GH_TOKEN){
    throw 'Distinct admitted routine Core pair promotion required.'
}
$approval=$env:APPROVED_CORE_PROMOTIONS
$hash=[Security.Cryptography.SHA256]::Create()
try{
    $actual=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($approval))).Replace('-','').ToLowerInvariant()
}finally{$hash.Dispose()}
if($actual -cne $env:REQUESTED_PAIR_SHA256){throw 'Protected routine Core row differs from the pinned receipt.'}
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
$publisher=Join-Path $PSScriptRoot 'Publish-CafeGitHubCoreRuntime.ps1'
$originalLatest=$env:CAFE_CORE_PAIRED_LATEST
$env:CAFE_CORE_PAIRED_LATEST=$null
try{
    $publish={
        param($package,$verifyOnly,$frozen)
        $env:APPROVED_CORE_PROMOTIONS=$frozen
        & $publisher -Version $Version -Package $package -VerifyOnly:$verifyOnly
    }.GetNewClosure()
    Invoke-CafeCorePairedPromotion $Version $approval $publish
}finally{$env:APPROVED_CORE_PROMOTIONS=$approval;$env:CAFE_CORE_PAIRED_LATEST=$originalLatest}
