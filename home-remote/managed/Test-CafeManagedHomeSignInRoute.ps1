#Requires -Version 5.1
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInRoute.psm1') -DisableNameChecking -PassThru
& $m {
    $script:observer=[pscustomobject]@{Status='SignedBeforeObserved';SignIn='Before';Desktop='Before'}
    $script:calls=0; $script:drift=$false
    function script:Get-CafeManagedHomeNativeRouteEvidence {return $script:observer}
    function script:Start-CafeManagedHomeAgentAtSignIn {
        param($OwnerSid,$IndependentPublisherPin,$InteractiveIdleCheck)
        $script:calls++
        if($script:drift){$script:observer.Status='RouteConflict'}
        if(& $InteractiveIdleCheck 'fixture'){return 'FixtureLaunch'}
        return 'FixtureDeferred'
    }
    $p=@{
        OwnerSid='S-1-5-21-101-102-103-1001';IndependentPublisherPin=('a'*64)
        AuthenticatedControllerSha256=('b'*64);ApprovedLegacyArgumentsSha256=('c'*64)
        ExpectedVersion='2026.12.19.16';ApprovedIntent=[byte[]]@(1)
        ApprovalSignature=[byte[]]::new(384);InteractiveIdleCheck={$true}
    }
    if((Invoke-CafeManagedHomeSignInRoute @p) -cne 'RouteNeedsReview'){throw 'Accepted the legacy sign-in route'}
    $script:observer.Status='SignedAfterObserved';$script:observer.SignIn='Unchanged';$script:observer.Desktop='After'
    if((Invoke-CafeManagedHomeSignInRoute @p) -cne 'RouteNeedsReview'){throw 'Accepted an unchanged or absent sign-in route'}
    if($script:calls){throw 'Blocked route requested launch'}
    $script:observer.SignIn='After'
    if((Invoke-CafeManagedHomeSignInRoute @p) -cne 'FixtureLaunch'){throw 'Approved route did not reach the lifecycle'}
    $p.InteractiveIdleCheck={'true'}
    if((Invoke-CafeManagedHomeSignInRoute @p) -cne 'FixtureDeferred'){throw 'Ambiguous idle evidence was accepted'}
    $p.InteractiveIdleCheck={$true};$script:drift=$true
    if((Invoke-CafeManagedHomeSignInRoute @p) -cne 'FixtureDeferred'){throw 'Late route drift was accepted'}
    'PASS: exact replaced sign-in route required, missing/stale routes and ambiguous idle deferred; nothing installed.'
}
