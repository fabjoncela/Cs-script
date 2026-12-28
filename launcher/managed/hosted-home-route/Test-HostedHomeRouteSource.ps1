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
