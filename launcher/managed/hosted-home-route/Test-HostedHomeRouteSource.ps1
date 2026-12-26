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
foreach($needle in @('Not disposable standard owner.','Wrong disposable scope.','CAFE_.*','Test-CafeManagedUpdateHostStatusFixture.ps1','native process tree exits on normal completion','native status pipe, child stderr refusal','FixtureSha256')){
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

# Exercise the exact supervisor helper without launching or creating accounts.
$ast=[Management.Automation.Language.Parser]::ParseFile($statusSuper,[ref]$null,[ref]$null)
foreach($fn in @('Test-HostedStatusSourcePath','Set-HostedStatusChildEnvironment')){
    $def=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true))
    if($def.Count -ne 1){throw 'Missing exact fixture helper.'}
    . ([scriptblock]::Create($def[0].Extent.Text))
}
if(-not (Test-HostedStatusSourcePath 'home-remote/managed/native/CafeManagedUpdateHost.manifest') -or
   (Test-HostedStatusSourcePath 'home-remote/managed/native/Other.manifest') -or
   (Test-HostedStatusSourcePath 'home-remote/managed/../outside.ps1') -or
   -not (Test-HostedStatusSourcePath 'home-remote/managed/native/Test-CafeManagedUpdateHost.ps1')){
    throw 'Unexpected sealed source closure.'
}
$info=[Diagnostics.ProcessStartInfo]::new()
foreach($key in @('UNEXPECTED_FIXTURE_SECRET','GITHUB_TOKEN','USERPROFILE','TEMP','PSModulePath','CAFE_FIXTURE_TEST','PATH')){
    $info.EnvironmentVariables[$key]='supervisor-only-sentinel'
}
Set-HostedStatusChildEnvironment $info
foreach($key in @('UNEXPECTED_FIXTURE_SECRET','GITHUB_TOKEN','USERPROFILE','TEMP','PSModulePath','CAFE_FIXTURE_TEST')){
    if($info.EnvironmentVariables.ContainsKey($key)){throw 'Supervisor environment leaked.'}
}
if($info.EnvironmentVariables['PATH'] -cne ([Environment]::SystemDirectory+';'+[IO.Path]::GetDirectoryName([Environment]::SystemDirectory)) -or
   $info.EnvironmentVariables.Keys.Count -gt 14){throw 'Not a closed OS-only launch environment.'}
if($s.IndexOf('Set-HostedStatusChildEnvironment $info') -lt 0 -or $s.IndexOf('Set-HostedStatusChildEnvironment $info') -gt $s.IndexOf('[Diagnostics.Process]::Start($info)')){
    throw 'Child environment not sanitized before process creation.'
}
'PASS: exact native manifest and closed OS-only child launch environment; no process started.'

# The hosted supervisor compiles the inert fixture only, never executes it.
# Both original local native fixture and hosted standard-user path share
# the exact extracted positive/negative status and descendant assertions.
$nativeDir=Join-Path $PSScriptRoot '..\..\..\home-remote\managed\native'
$split=Join-Path $nativeDir 'Test-CafeManagedUpdateHostStatusFixture.ps1'
$base=Join-Path $nativeDir 'Test-CafeManagedUpdateHost.ps1'
foreach($f in @($split,$base)){$e=$null;$null=[Management.Automation.Language.Parser]::ParseFile($f,[ref]$null,[ref]$e);if($e.Count){throw 'Native status fixture syntax failed.'}}
$splitText=[IO.File]::ReadAllText($split);$baseText=[IO.File]::ReadAllText($base)
if(-not $baseText.Contains("'Test-CafeManagedUpdateHostStatusFixture.ps1') -FixtureExe") -or
   -not $splitText.Contains('Test-CafeHomeStatusJobProcessFixture.ps1') -or
   -not $splitText.Contains('Get-FileHash -InputStream $held') -or
   -not $splitText.Contains('Not the exact inert fixture resource shape.') -or
   -not $s.Contains("-OutputDirectory "+'$bin'+" -Fixture") -or
   $s.Contains('-ReleaseCandidate') -or $c.Contains('Build-CafeManagedUpdateHost.ps1')){
    throw 'Hosted inert prebuilt fixture contract differs.'
}
'PASS: exact inert build-only supervisor; shared held native status and descendant fixture invoked only as standard user.'

# The real fixed read-only launch closes its own input pipe, not its caller's.
# The cold fixture must run once, without the diagnostic-only alternate switch.
$native=[IO.File]::ReadAllText((Join-Path $nativeDir 'CafeManagedUpdateHost.cs'))
if($native -notmatch 'if \(operation == "HomeStatus"\) \{[^}]*start\.RedirectStandardInput = true;[^}]*start\.RedirectStandardOutput = true;[^}]*start\.RedirectStandardError = true;[^}]*\}' -or
   $native -notmatch 'child\.StandardInput\.Close\(\);[\s\S]*?#else\s*return ReadStatusChild\(child, bootClock\);\s*#endif' -or
   $native -notmatch 'StatusDeadlineMs = 11000;' -or
   ([regex]::Matches($native,'RedirectStandardInput = true;')).Count -ne 1 -or
   $native.Contains('CAFE_FIXTURE_CLOSE_STATUS_STDIN') -or $c.Contains('CAFE_FIXTURE_CLOSE_STATUS_STDIN') -or
   ([regex]::Matches($c,'& \$fixture -FixtureExe')).Count -ne 2 -or -not $c.Contains('cold invocation failed.') -or
   -not $splitText.Contains('-NestedOnly')){throw 'Closed input or original cold status contract differs.'}
'PASS: fixed HomeStatus input EOF, unchanged native deadline and single cold status test with nested descendants.'
$readyScript=Join-Path $PSScriptRoot 'Invoke-HostedHomeStatusProfileReady.ps1'
$parseErrors=$null;$null=[Management.Automation.Language.Parser]::ParseFile($readyScript,[ref]$null,[ref]$parseErrors)
if($parseErrors.Count){throw 'Diagnostic profile readiness syntax differed.'}
$r=[IO.File]::ReadAllText($readyScript)
$workflow=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\..\..\.github\workflows\cafe-home-native-route-prequal.yml'))
foreach($needle in @('CurrentUser.OpenSubKey','Registry]::Users.OpenSubKey','NTUSER.DAT','DisposableProfileReady','DisposableProfileDone','Console]::In.ReadLine')){if(-not $r.Contains($needle)){throw 'Profile diagnostic closed readiness missing.'}}
foreach($needle in @('DISTINCT-ACCOUNT-COMPARISON-ONLY','Get-CimInstance -ClassName Win32_UserProfile','profileInfo.LoadUserProfile=$true','DiagnosticAccountWitness.Value=$sid')){if(-not $s.Contains($needle)){throw 'Profile diagnostic supervisor guard missing.'}}
foreach($needle in @('ColdPassed=','InitializedProfilePassed=','Original cold first invocation failed; no acceptance','-InitializedProfileDiagnostic','Distinct disposable Windows accounts not verified')){if(-not $workflow.Contains($needle)){throw 'Distinct account comparison workflow guard missing.'}}
if($r -match 'Start-Process|Process\]::Start|Invoke-RestMethod|Device\.json|Register-ScheduledTask|Start-ScheduledTask|CafeManagedUpdateHost\.exe'){throw 'Profile readiness diagnostic must not launch native status or access Home.'}
'PASS: closed secondary logon readiness diagnostic, independent loaded-profile witness and distinct account comparison retains original cold failure.'