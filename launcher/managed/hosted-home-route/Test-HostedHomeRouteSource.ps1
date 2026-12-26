#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$super=Join-Path $PSScriptRoot 'Test-HostedHomeRoute.ps1';$child=Join-Path $PSScriptRoot 'Invoke-HostedHomeRouteChild.ps1'
foreach($p in @($super,$child)){$errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$null,[ref]$errors);if($errors.Count){throw 'Native route fixture syntax failed.'}}
$saved=$env:CAFE_HOSTED_TEST_INSTALL_APPROVED
try{$env:CAFE_HOSTED_TEST_INSTALL_APPROVED='false';$denied=$false;try{& $super}catch{$denied=$_.Exception.Message -match 'restricted to an explicitly dispatched disposable GitHub-hosted Windows job'}
if(-not $denied){throw 'Unapproved host did not fail before account/task creation.'}}finally{$env:CAFE_HOSTED_TEST_INSTALL_APPROVED=$saved}
$source=[IO.File]::ReadAllText($super);$text=[IO.File]::ReadAllText($child)
$name=[regex]::Match($source,"(?m)^[$]name='([A-Za-z]+)'[+]\[guid\]::NewGuid\(\).ToString\('N'\).Substring\(0,([0-9]+)\)")
$descr=[regex]::Match($source,"(?m)[$]child=New-LocalUser -Name [$]name -Password [$]secret -Description '([^']+)'")
if(-not $name.Success -or -not $descr.Success){throw 'Fixed account generator missing.'}
$prefix=$name.Groups[1].Value;$digits=[int]$name.Groups[2].Value;$cmd=Get-Command New-LocalUser
if($prefix -cne 'CafeHRoute' -or $digits -ne 8){throw 'Wrong test account scope.'}
foreach($entry in @(@('Name',($prefix+('f'*$digits)),20),@('Description',$descr.Groups[1].Value,48))){
    $a=@($cmd.Parameters[$entry[0]].Attributes|Where-Object {$_ -is [Management.Automation.ValidateLengthAttribute]})
    if($a.Count -ne 1 -or $a[0].MaxLength -ne $entry[2] -or $entry[1].Length -lt $a[0].MinLength -or $entry[1].Length -gt $a[0].MaxLength){throw 'Native account parameter invalid.'}
}
foreach($needle in @('RegisterTaskDefinition(''CafeLauncherHomeRemote'',$definition,2,','Principal.LogonType=3','Principal.RunLevel=0','Triggers.Create(9)','Read-CafeRouteSnapshot','GetSecurityDescriptor(7)','$task.Run($null)','witness.txt','CafeHRoute','DeleteTask(''CafeLauncherHomeRemote'',0)')){
    if(-not $text.Contains($needle)){throw 'Expected exact disposable route contract missing.'}
}
# PowerShell's automatic $args cannot be used as a scriptblock formal
# parameter: it is rebound to unbound arguments rather than the expected digest.
if($text -match '(?i)\$args\b'){throw 'Automatic variable would lose the native legacy route argument.'}
if(-not $text.Contains('param($task,$sid,$ps,$legacyArguments,$local)') -or -not $text.Contains('NativeActionDigest')){throw 'Explicit legacy argument or bounded native refusal diagnostics missing.'}
if($text -match 'Device\.json|HomeRemote\.ps1|Invoke-RestMethod|Start-CafeManagedHomeController|Set-CafeVerifiedControlCenterHomeBinding'){throw 'Route prequalification must not create genuine pairing/runtime or call backend.'}
'PASS: native syntax, account metadata, fixed disposable route contract, missing host guard. No local user/task created.'


$statusSuper=Join-Path $PSScriptRoot 'Test-HostedHomeStatusContainment.ps1'
$statusChild=Join-Path $PSScriptRoot 'Invoke-HostedHomeStatusContainmentChild.ps1'
foreach($p in @($statusSuper,$statusChild)){$errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$null,[ref]$errors);if($errors.Count){throw 'Containment fixture syntax failed.'}}
$savedStatus=$env:CAFE_HOSTED_STATUS_FIXTURE
try{
    $env:CAFE_HOSTED_STATUS_FIXTURE='not-approved'
    $denied=$false
    try{& $statusSuper}catch{$denied=$_.Exception.Message -ceq 'Expected explicitly scoped hosted containment fixture.'}
    if(-not $denied){throw 'Unapproved containment fixture did not stop before account creation.'}
}finally{$env:CAFE_HOSTED_STATUS_FIXTURE=$savedStatus}
$s=[IO.File]::ReadAllText($statusSuper);$c=[IO.File]::ReadAllText($statusChild)
foreach($needle in @('DISPOSABLE-CONTAINMENT-ONLY','git -C $repo ls-files','git -C $repo rev-parse HEAD','Get-ScheduledTask','CafeHStatus','ReadAndExecute','LoadUserProfile=$true','Remove-LocalUser -SID $user.SID')){
    if(-not $s.Contains($needle)){throw 'Closed hosted containment supervisor contract missing.'}
}
foreach($needle in @('Not disposable standard owner.','Wrong disposable scope.','CAFE_.*','Test-CafeManagedUpdateHost.ps1','native process tree exits on normal completion','native status pipe, child stderr refusal','embedded GitHub Home verifier loads')){
    if(-not $c.Contains($needle)){throw 'Closed hosted containment child contract missing.'}
}
if($s -match 'RegisterTaskDefinition|Start-ScheduledTask|Invoke-RestMethod|Start-CafeManagedHomeController' -or $c -match 'RegisterTaskDefinition|Start-ScheduledTask|Invoke-RestMethod|Set-CafeVerifiedControlCenterHomeBinding|Device\.json'){
    throw 'Inert containment fixture must not install a real Home route or call backend.'
}
$expectedName='CafeHStatus'+('f'*8)
$description='Disposable hosted Cafe status containment test'
foreach($v in @(@('Name',$expectedName),@('Description',$description))){
    $a=@((Get-Command New-LocalUser).Parameters[$v[0]].Attributes|Where-Object {$_ -is [Management.Automation.ValidateLengthAttribute]})
    if($a.Count -ne 1 -or $v[1].Length -lt $a[0].MinLength -or $v[1].Length -gt $a[0].MaxLength){throw 'Hosted containment account parameter invalid.'}
}
if('C:\Users\CafeHStatus1234abcd\AppData\Local' -cnotmatch '(?i)\\CafeHStatus[a-f0-9]{8}\\AppData\\Local\z'){throw 'Disposable child path pattern mismatch.'}
'PASS: closed hosted inert containment source and denied non-hosted entry. No local user, task, native fixture launch or Home proof.'
