#Requires -Version 5.1
# Review-only closed inventory contract; no production callers.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# BEGIN SHARED CONTROLLER INVENTORY CONTRACT
# A fresh process is required for a different independently held controller.
$script:CafeCenterReviewedReflection=@{}
function Get-CafeCenterReviewedControllerResources {
    param([ValidateSet('Legacy41','Auto49')][string]$Contract)
    $leafNames=@(
        'CafeHomeStartBrokerEnrollment.psm1','CafeHomeStarterNative.psm1',
        'CafeManagedBootstrapProvision.psm1','CafeManagedCore.psm1','CafeManagedDesktop.psm1','CafeManagedGitHub.psm1',
        'CafeManagedGitHubHomeSignIn.psm1','CafeManagedGitHubHomeUpdateState.psm1','CafeManagedGitHubReleaseLocator.psm1',
        'CafeManagedGitHubRuntimeAttestation.psm1','CafeManagedGitHubStarterActivation.psm1',
        'CafeManagedGitHubStarterControllerTrial.psm1','CafeManagedGitHubStarterFirstEnrollment.psm1',
        'CafeManagedGitHubStarterHeartbeat.psm1','CafeManagedGitHubStarterLegacyFence.psm1',
        'CafeManagedGitHubStarterNativeProbe.psm1','CafeManagedGitHubStarterQuitLifecycle.psm1',
        'CafeManagedGitHubStarterReviewState.psm1','CafeManagedGitHubStarterServeEnrollment.psm1',
        'CafeManagedGitHubStarterSignInTask.psm1','CafeManagedHomeCleanEnrollment.psm1',
        'CafeManagedHomeDesktopShortcutRoute.psm1','CafeManagedHomeDesktopTransition.psm1',
        'CafeManagedHomeInstallPreflight.psm1','CafeManagedHomeNativeRouteEvidence.psm1',
        'CafeManagedHomeOwnerExclusion.psm1','CafeManagedHomeRouteFinalization.psm1',
        'CafeManagedHomeScheduledRoute.psm1','CafeManagedHomeSessionObservation.psm1',
        'CafeManagedHomeSetupTransaction.psm1','CafeManagedHomeSignInRoute.psm1',
        'CafeManagedHomeSignInTaskRoute.psm1','CafeManagedInstallerAttestation.psm1',
        'CafeManagedMigration.psm1','CafeManagedSetup.psm1','CafeManagedSupervisor.psm1',
        'CafeManagedTaskApply.psm1','CafeManagedTaskPlan.psm1','CafeManagedWindowsLifecycle.psm1',
        'Invoke-CafeManagedHomeController.ps1','Maintenance.v2'
    )
    if($Contract -ceq 'Auto49'){$leafNames+=@(
        'CafeHomeControllerMaintenanceNativeAdapter.psm1','CafeHomeControllerMaintenanceWitness.psm1',
        'CafeManagedHomeControllerAutoConfirmation.psm1','CafeManagedHomeControllerAutoState.psm1',
        'CafeManagedHomeControllerAutoUpdatePlan.psm1','CafeManagedHomeControllerCenterRebind.psm1',
        'CafeManagedHomeControllerHeldReview.psm1','CafeManagedHomeControllerHelperProvision.psm1'
    )}
    foreach($leaf in $leafNames){'CafeHomeController.'+$leaf}
}
function Test-CafeCenterReviewedControllerInventory {
    param([ValidateSet('Legacy41','Auto49')][string]$Contract,[string[]]$Names)
    $expected=@(Get-CafeCenterReviewedControllerResources $Contract)
    if($Names.Count -ne $expected.Count){return $false}
    foreach($name in $Names){if($name -cnotin $expected){return $false}}
    foreach($name in $expected){if(@($Names|Where-Object{$_ -ceq $name}).Count -ne 1){return $false}}
    return $true
}
function Test-CafeCenterReviewedControllerResourceContract {
    param([IO.FileStream]$Held,$IndependentlyApprovedContract,$VerifiedIdentity,[ref]$Assembly)
    try{
        # The caller must supply two independently authenticated records,
        # not let the candidate or its declared version choose the profile.
        # This review routine cannot establish their provenance or authorize
        # a controller. Do not connect before exact proof and release policy.
        $a=$IndependentlyApprovedContract;$v=$VerifiedIdentity
        if($a.Contract -cnotin @('Legacy41','Auto49') -or $a.ControllerVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
           $a.ControllerSource -cnotmatch '\A[a-f0-9]{40}\z' -or $a.ControllerDigest -cnotmatch '\A[a-f0-9]{64}\z' -or
           $a.CompanionDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $a.ControllerVersion -cne $v.ControllerVersion -or
           $a.ControllerSource -cne $v.ControllerSource -or $a.ControllerDigest -cne $v.ControllerDigest -or $a.CompanionDigest -cne $v.CompanionDigest){return $false}
        if(-not $Held.CanRead -or $Held.CanWrite -or $Held.Length -lt 1 -or $Held.Length -gt 8MB){return $false}
        $Held.Position=0;$image=[byte[]]::new([int]$Held.Length)
        for($offset=0;$offset -lt $image.Length;$offset+=$n){$n=$Held.Read($image,$offset,$image.Length-$offset);if($n -lt 1){return $false}}
        $Held.Position=0
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($image)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($digest -cne $a.ControllerDigest){return $false}
        if(-not $script:CafeCenterReviewedReflection.ContainsKey($digest)){
            if($script:CafeCenterReviewedReflection.Count){return $false}
            $script:CafeCenterReviewedReflection[$digest]=[Reflection.Assembly]::ReflectionOnlyLoad($image)
        }
        $asm=$script:CafeCenterReviewedReflection[$digest]
        $names=@($asm.GetManifestResourceNames())
        if(-not(Test-CafeCenterReviewedControllerInventory $a.Contract $names)){return $false}
        $total=0L
        foreach($name in $names){
            $stream=$asm.GetManifestResourceStream($name)
            if(-not $stream){return $false}
            try{
                if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return $false}
                $total+=$stream.Length;if($total -gt 8MB){return $false}
                if($name -ceq 'CafeHomeController.Maintenance.v2'){
                    $marker=[Text.Encoding]::UTF8.GetBytes('CafeHomeControllerMaintenanceV2')
                    if($stream.Length -ne $marker.Length){return $false}
                    $actual=[byte[]]::new($marker.Length)
                    for($i=0;$i -lt $actual.Length;$i+=$n){$n=$stream.Read($actual,$i,$actual.Length-$i);if($n -lt 1){return $false}}
                    if([Convert]::ToBase64String($actual) -cne [Convert]::ToBase64String($marker)){return $false}
                }
            }finally{$stream.Dispose()}
        }
        if($Assembly){$Assembly.Value=$asm}
        return $true
    }catch{return $false}
}
function Get-CafeCenterReviewedInventoryDigest([ValidateSet('Legacy41','Auto49')][string]$Contract){
    [string[]]$names=@(Get-CafeCenterReviewedControllerResources $Contract)
    [Array]::Sort($names,[StringComparer]::Ordinal)
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes(($names -join [string][char]10)+[char]10)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
# END SHARED CONTROLLER INVENTORY CONTRACT
Export-ModuleMember -Function Get-CafeCenterReviewedControllerResources,Test-CafeCenterReviewedControllerInventory,Test-CafeCenterReviewedControllerResourceContract,Get-CafeCenterReviewedInventoryDigest
