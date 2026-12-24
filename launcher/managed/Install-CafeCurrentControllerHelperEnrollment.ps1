#Requires -Version 5.1
# Trusted local installer checkout only. Not a remotely selectable task.
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][string]$PairedUserSid,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerSha256,
    [Parameter(Mandatory)][string]$ControllerVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedControllerSource,
    [Parameter(Mandatory)][string]$IndependentProofDirectory,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ControllerProofSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$HelperSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$HelperProofSha256,
    [Parameter(Mandatory)][switch]$ExplicitConsent,[switch]$VerifyOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not $ExplicitConsent -or $WhatIfPreference -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
$provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHelperProvision.psm1') -PassThru -DisableNameChecking
# Review-only candidate is rejected before any local installed state lookup.
try{
    $core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
    $path=Join-Path ([IO.Path]::GetFullPath($IndependentProofDirectory)) 'CafeHomeControllerMaintenanceHelper.exe'
    $bytes=& $core {param($p) ,(Read-CafeManagedBytes $p 8MB)} $path
    if((& $core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $HelperSha256 -or
       -not (& $provision {param($b) Test-CafeControllerMaintenanceHelperActivationCapability $b} $bytes)){
        return 'HelperActivationCapabilityMissing'
    }
}catch{return 'HelperIndependentProofRejected'}
if(-not $PSCmdlet.ShouldProcess('Exact existing paired Home controller','Verify and provision its independently pinned native maintenance helper')){return 'NotAuthorized'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{
    if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $identity.User.Value -cne $PairedUserSid -or
       ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NotAuthorized'}
}finally{$identity.Dispose()}
$m=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
if(-not (Test-CafeLocalControllerMaintenanceConsent -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $IndependentControllerSha256)){return 'LocalMaintenanceConsentRequired'}
$boot=$null
try{
    if(Get-Process -Name CafeManagedUpdateHost,CafeHomeControllerMaintenanceHelper,cs2 -ErrorAction SilentlyContinue){return 'ControllerMaintenanceNotIdle'}
    $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $PairedUserSid -AuthenticatedControllerSha256 $IndependentControllerSha256 -InspectOnly
    if($boot -is [string]){return 'CommittedControllerNotVerified'}
    $pins=@{'controller-proof.jsonl'=$ControllerProofSha256;'CafeHomeControllerMaintenanceHelper.exe'=$HelperSha256;'controller-maintenance-helper-proof.jsonl'=$HelperProofSha256}
    $result=& $m {
        param($b,$owner,$v,$source,$directory,$pins,$verify,$helper)
        $root=[IO.Path]::GetDirectoryName($b.HandoffLock.Name)
        $ctx=@{Root=$root}
        if($b.Status -cne 'BootRuntimeVerifiedHeld' -or $b.ControllerReview -or $b.UpdateTrial -or
           (Get-CafeHomeStartupPreferenceFromBoot $b Read) -cne 'Enabled'){return 'NotAuthorized'}
        $pair=(Get-CafeGitHubHomeDesktopPair $ctx).PairTag
        $game=Get-Command Test-CafeManagedCS2Idle -CommandType Function
        $desktop=Get-Command Test-CafeGitHubHomeDesktopFree -CommandType Function
        $consent=Get-Command Test-CafeLocalControllerConsentReceipt -CommandType Function
        $startup=Get-Command Get-CafeHomeStartupPreferenceFromBoot -CommandType Function
        $pairCheck=Get-Command Get-CafeGitHubHomeDesktopPair -CommandType Function
        $starter=Get-Command Test-CafeControllerReplacementPreservesStarter -CommandType Function
        $center=Get-Command Test-CafeControllerAutoPreservesControlCenter -CommandType Function
        $gate={
            try{return ((& $b.StillOwnsRoute) -and (& $startup $b Read) -ceq 'Enabled' -and
                (& $pairCheck $ctx).PairTag -ceq $pair -and (& $consent $ctx $owner $pair) -and
                (& $game) -and (& $desktop $root) -and (& $starter $root $owner) -and (& $center $root))}
            catch{return $false}
        }.GetNewClosure()
        if(-not (& $gate)){return 'HelperBindingNotAuthorized'}
        return (& $helper {param($r,$l,$b,$p,$v,$s,$d,$pins,$g,$vo) Initialize-CafeCurrentControllerFromIndependentInventory $r $l $b $p $v $s $d $pins $g -VerifyOnly:$vo} $root $b.HandoffLock $b $pair $v $source $directory $pins $gate ([bool]$verify))
    } $boot $PairedUserSid $ControllerVersion $ApprovedControllerSource $IndependentProofDirectory $pins $VerifyOnly $provision
    return $result
}catch{return 'HelperBindingRecoveryRequired'}
finally{if($boot -and $boot -isnot [string]){$boot.Dispose()}}