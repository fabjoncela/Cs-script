#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$super=Join-Path $PSScriptRoot 'Test-HostedCenterSwitch.ps1'
$child=Join-Path $PSScriptRoot 'Invoke-HostedCenterSwitchChild.ps1'
foreach($p in @($super,$child)){
    $errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Hosted switch fixture syntax error.'}
}
$source=[IO.File]::ReadAllText($super)
if($source -notmatch 'github-hosted' -or $source -notmatch 'workflow_dispatch' -or $source -notmatch 'refs/heads/main' -or $source -notmatch 'CAFE_HOSTED_TEST_INSTALL_APPROVED'){throw 'Hosted guard missing.'}
# Deliberate missing host flag: must fail before filesystem/profile/account work.
$saved=$env:CAFE_HOSTED_TEST_INSTALL_APPROVED
try{
    $env:CAFE_HOSTED_TEST_INSTALL_APPROVED='false';$refused=$false
    try{& $super -OldSource 'invalid' -NewSource 'invalid' -OldAssets 'invalid' -NewAssets 'invalid'}
    catch{$refused=$_.Exception.Message -match 'restricted to an explicitly dispatched disposable GitHub-hosted Windows job'}
    if(-not $refused){throw 'Unapproved host did not fail closed.'}
}finally{$env:CAFE_HOSTED_TEST_INSTALL_APPROVED=$saved}
$childSource=[IO.File]::ReadAllText($child)
foreach($needle in @('Install-CafeVerifiedControlCenter','Switch-CafeVerifiedControlCenter','-Rollback','PreviousSelectionRejected','CloseMainWindow','CafeCenterTest','home-control.v1')){
    if(-not $childSource.Contains($needle)){throw 'Expected actual hosted test contract missing.'}
}
if($childSource -match 'Set-ScheduledTask|Register-ScheduledTask|Set-CafeVerifiedControlCenterHomeBinding|Device\.json|Start-CafeManagedHomeController'){throw 'Disposable companion test attempted Home enrollment or task mutation.'}
'PASS: native syntax and missing-host refusal, exact actual UI/rollback/foreign-link test contract; no local account or UI created.'