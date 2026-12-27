#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Version)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# This is only the explicit owner-selected, separately admitted paired mode.
# Existing Runtime and Setup routes and automatic routine publishing stay separate.
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main' -or
   $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or
   $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CAFE_CORE_PAIRED_PROMOTION_ENABLED -cne 'true' -or
   $env:REQUESTED_CORE_PACKAGE -cne 'Both' -or $env:ROUTINE_PILOT_RUN -or -not $env:GH_TOKEN){
    throw 'Explicit admitted owner-only Core pair promotion required.'
}
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
$approval=$env:APPROVED_CORE_PROMOTIONS
$publisher=Join-Path $PSScriptRoot 'Publish-CafeGitHubCoreRuntime.ps1'
$original=$env:APPROVED_CORE_PROMOTIONS
$originalLatest=$env:CAFE_CORE_PAIRED_LATEST
$env:CAFE_CORE_PAIRED_LATEST=$null
try{
    $publish={
        param($package,$verifyOnly,$frozen)
        $env:APPROVED_CORE_PROMOTIONS=$frozen
        & $publisher -Version $Version -Package $package -VerifyOnly:$verifyOnly
    }.GetNewClosure()
    Invoke-CafeCorePairedPromotion $Version $approval $publish
}finally{$env:APPROVED_CORE_PROMOTIONS=$original;$env:CAFE_CORE_PAIRED_LATEST=$originalLatest}
