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
foreach($needle in @('Install-CafeVerifiedControlCenter','Switch-CafeVerifiedControlCenter','-Rollback','PreviousSelectionRejected','CloseMainWindow','CafeCCTest','home-control.v1')){
    if(-not $childSource.Contains($needle)){throw 'Expected actual hosted test contract missing.'}
}
# Match the exact supervisor generator and the child profile guard; reject overlong, foreign, and partial aliases.
$nameGenerator=[regex]::Match($source, "(?m)^[$]name='([A-Za-z]+)'[+]\[guid\]::NewGuid\(\).ToString\('N'\).Substring\(0,([0-9]+)\)")
if(-not $nameGenerator.Success){throw 'Disposable account generator is not closed.'}
$prefix=$nameGenerator.Groups[1].Value;$digits=[int]$nameGenerator.Groups[2].Value
if($prefix -cne 'CafeCCTest' -or $digits -ne 8 -or ($prefix.Length+$digits) -gt 20){throw 'Disposable account exceeds Windows limit or fixed scope.'}
$profileGuard=[regex]::Match($childSource,"(?m)[$]local -cmatch '([^']+)'")
if(-not $profileGuard.Success){throw 'Child profile guard missing.'}
$pattern=$profileGuard.Groups[1].Value
$valid='C:\Users\'+$prefix+('a'*$digits)+'\AppData\Local'
if($valid -cnotmatch $pattern){throw 'Child rejects maximum-length generated disposable identity.'}
foreach($wrong in @('User','CafeCenterTestaaaaaaaa','CafeCCTestaaaaaaa','CafeCCTestaaaaaaaaa','CafeCCTestzzzzzzzz')){
    if(('C:\Users\'+$wrong+'\AppData\Local') -cmatch $pattern){throw 'Child accepts wrong or partial disposable identity.'}
}
# Read installed cmdlet metadata without creating any account or task. Validate actual literals and maximum generated alias.
$description=[regex]::Match($source,"(?m)[$]child=New-LocalUser -Name [$]name -Password [$]secret -Description '([^']+)'")
if(-not $description.Success){throw 'Account parameters no longer use fixed bounded description.'}
$cmd=Get-Command New-LocalUser -ErrorAction Stop
foreach($entry in @(@('Name',($prefix+('f'*$digits)),20),@('Description',$description.Groups[1].Value,48))){
    $attr=@($cmd.Parameters[$entry[0]].Attributes|Where-Object {$_ -is [Management.Automation.ValidateLengthAttribute]})
    if($attr.Count -ne 1 -or $attr[0].MaxLength -ne $entry[2] -or $entry[1].Length -lt $attr[0].MinLength -or $entry[1].Length -gt $attr[0].MaxLength){throw 'Generated account parameter violates native Windows validation bounds.'}
}
foreach($text in @($source,$childSource)){if($text -match '(?m)\b(?:Register-ScheduledTask|New-ScheduledTask|Set-ScheduledTask)\b'){throw 'Standalone test must create no scheduled tasks.'}}
if($childSource -match 'Set-ScheduledTask|Register-ScheduledTask|Set-CafeVerifiedControlCenterHomeBinding|Device\.json|Start-CafeManagedHomeController'){throw 'Disposable companion test attempted Home enrollment or task mutation.'}
'PASS: native syntax and missing-host refusal, exact actual UI/rollback/foreign-link test contract; no local account or UI created.'