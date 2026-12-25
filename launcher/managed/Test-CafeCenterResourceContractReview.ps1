#Requires -Version 5.1
param([Parameter(Mandatory)][string]$ImagePath,[Parameter(Mandatory)][ValidateSet('Legacy41','Auto49')][string]$Contract,
    [Parameter(Mandatory)][string]$ExpectedSha256,[Parameter(Mandatory)][string]$ExpectedSource,[Parameter(Mandatory)][string]$Version)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeCenterResourceContractReview.psm1') -DisableNameChecking
$names=@(Get-CafeCenterReviewedControllerResources $Contract)
if($names.Count -ne $(if($Contract -ceq 'Legacy41'){41}else{49})){throw 'Wrong reviewed inventory size.'}
if(-not(Test-CafeCenterReviewedControllerInventory $Contract $names)){throw 'Exact inventory failed.'}
$x=@($names);$x[0]='CafeHomeController.CafeUnknownModule.psm1'
if(Test-CafeCenterReviewedControllerInventory $Contract $x){throw 'Unknown allowed-shaped resource accepted.'}
$x=@($names);$x[0]=$x[1]
if(Test-CafeCenterReviewedControllerInventory $Contract $x){throw 'Duplicate/missing resource accepted.'}
if(Test-CafeCenterReviewedControllerInventory $Contract ($names+@('CafeHomeController.CafeUnknownModule.psm1'))){throw 'Excess resource accepted.'}
$x=@($names);$x[0]=$x[0].ToLowerInvariant()
if(Test-CafeCenterReviewedControllerInventory $Contract $x){throw 'Wrong case accepted.'}
$x=@($names);$x[0]='CafeHomeController.Invoke-CafeHomeControllerMaintenanceHelper.ps1'
if(Test-CafeCenterReviewedControllerInventory $Contract $x){throw 'Helper entry accepted as controller.'}
# Synthetic companion/identity records exercise only the pure comparison.
# Given SHA is supplied by independent fixture orchestrator; no live proof.
$approved=@{Contract=$Contract;ControllerVersion=$Version;ControllerSource=$ExpectedSource;ControllerDigest=$ExpectedSha256;CompanionDigest='c'*64}
$identity=$approved.Clone()
$held=[IO.FileStream]::new($ImagePath,'Open','Read','Read')
try{
    if(-not(Test-CafeCenterReviewedControllerResourceContract $held $approved $identity)){throw 'Exact held review image resource contract rejected.'}
    $identity.ControllerSource='f'*40
    if(Test-CafeCenterReviewedControllerResourceContract $held $approved $identity){throw 'Changed verified source accepted.'}
    $identity=$approved.Clone();$identity.CompanionDigest='d'*64
    if(Test-CafeCenterReviewedControllerResourceContract $held $approved $identity){throw 'Changed companion accepted.'}
    # Reflection-only assembly identity is cached by .NET; pure cross-profile
    # rejection checked here without a second ReflectionOnlyLoad.
    $other=if($Contract -ceq 'Legacy41'){'Auto49'}else{'Legacy41'}
    if(Test-CafeCenterReviewedControllerInventory $other $names){throw 'Wrong inventory contract accepted.'}
}finally{$held.Dispose()}
Write-Host "PASS ${Contract}: held image and closed inventory review only; no execution, provenance or activation."
