#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$source=[IO.File]::ReadAllText((Join-Path $root 'cafe.bat'))
$marker=[regex]::Match($source,'(?ms)^# BEGIN CAFE PORTABLE MANAGED REDIRECT\r?\n(.*?)^# END CAFE PORTABLE MANAGED REDIRECT')
if(!$marker.Success){throw 'Missing exact portable redirect block.'}
. ([scriptblock]::Create($marker.Groups[1].Value))
if($source -notmatch '(?s)# END CAFE PORTABLE MANAGED REDIRECT\r?\nif\(Invoke-CafeInstalledRedirect\)\{return\}\r?\n\s*Add-Type -AssemblyName System.Windows.Forms'){
    throw 'Portable entry must dispatch before rendering or updater startup.'
}
# The real installer creates the same binding transactionally; the first-install fixture checks that path.
$base=Join-Path ([IO.Path]::GetTempPath()) ('CafePortableRedirectFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($base)
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
function Assert-Redirect($Actual,$Expected,[string]$Message){if($Actual -cne $Expected){throw $Message}}
function Assert-Refused([scriptblock]$Operation,[string]$Message){
    $failed=$false
    try{$route=& $Operation;if($route -and $route.PSObject.Properties['EntryLease']){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}}
    catch{$failed=$true}
    if(-not $failed){throw $Message}
}
function Dispose-Route($Route){if($Route){$Route.EntryLease.Dispose();$Route.ReceiptLease.Dispose()}}
function Write-HomeReceipt([string]$Root,[string]$Path,[string]$Sha,[string]$Owner,[bool]$Auto){
    $trust=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'GitHubTrust\Home'
    $doc=[ordered]@{schema=2;owner=$Owner;controller=$Sha;version='2026.12.24.4';legacy=('1'*64);
        minimumVersion='2026.12.19.14';source=('2'*40);verifierPath=(Join-Path $trust 'gh.exe');
        rootPath=(Join-Path $trust 'trusted-root.jsonl');verifier=('3'*64);root=('4'*64)}
    if($Auto){$doc.schema=3;$doc.autoUpdates=$true}
    Add-Type -AssemblyName System.Security
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $raw=$utf8.GetBytes((ConvertTo-Json -InputObject $doc -Compress))
    [IO.File]::WriteAllBytes($Path,[Security.Cryptography.ProtectedData]::Protect($raw,
        $utf8.GetBytes('CafeGithubHomeBoot-v1|'+$Root.ToUpperInvariant()),[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
try{
    $profile=Join-Path $base 'CafeLauncher'
    $managed=Join-Path $profile 'Managed'
    $entry=Join-Path $managed 'entry'
    $null=[IO.Directory]::CreateDirectory($entry)
    $coreEntry=Join-Path $entry 'cafe.bat'
    $coreState=Join-Path $managed 'github-core-state.v1'
    $coreReceipt=Join-Path $managed 'github-core-portable-redirect.v1'
    $homeReceipt=Join-Path $managed 'github-home-active.v1'
    $coreDone=Join-Path $entry 'core-ran.txt'
    [IO.File]::WriteAllText($coreEntry,"@echo off"+[Environment]::NewLine+"echo verified>%~dp0core-ran.txt"+[Environment]::NewLine,[Text.Encoding]::ASCII)
    Assert-Redirect (Get-CafeInstalledRedirect $managed $owner) $null 'An entry file alone must not authorize redirect.'
    $barrier=Join-Path $managed 'github-home-handoff.pending'
    [IO.File]::WriteAllText($barrier,'interrupted fixture')
    Assert-Refused {Get-CafeInstalledRedirect $managed $owner} 'A missing Home receipt during pending maintenance permitted portable fallback.'
    [IO.File]::Delete($barrier)
    [IO.File]::WriteAllText($coreState,'inert Core state; actual stable entry verifies it independently')
    Assert-Refused {Get-CafeInstalledRedirect $managed $owner} 'Core state without a redirect receipt must require official entry or approved repair.'
    $coreSha=(Get-FileHash -LiteralPath $coreEntry -Algorithm SHA256).Hash.ToLowerInvariant()
    # Simulate the independently verified setup's reconstructed inert plan,
    # including an exact module binding; no real installed Core state read.
    $setup=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreSetup.psm1') -PassThru -DisableNameChecking
    $moduleDir=Join-Path $managed 'github-core'
    $null=[IO.Directory]::CreateDirectory($moduleDir)
    $modulePath=Join-Path $moduleDir 'fixture.psm1'
    [IO.File]::WriteAllText($modulePath,'inert fixture module; never executed')
    $plan=@{Digest=$coreSha;Pins=@{'fixture.psm1'=(Get-FileHash -LiteralPath $modulePath).Hash.ToLowerInvariant()}}
    Assert-Refused {& $setup {param($r,$o,$p) Write-CafeVerifiedCoreRedirectReceipt $r $o $p {$false}} $managed $owner $plan} 'Repair proceeded without proven active runtime.'
    if([IO.File]::Exists($coreReceipt)){throw 'Refused repair left a receipt.'}
    $receipt=& $setup {param($r,$o,$p) Write-CafeVerifiedCoreRedirectReceipt $r $o $p {$true}} $managed $owner $plan
    Assert-Redirect $receipt 'CorePortableRedirectEnabled' 'Trusted Core repair did not commit.'
    $repeat=& $setup {param($r,$o,$p) Write-CafeVerifiedCoreRedirectReceipt $r $o $p {$true}} $managed $owner $plan
    Assert-Redirect $repeat 'CorePortableRedirectAlreadyEnabled' 'Repeated repair must preserve the receipt.'
    $desktop=Join-Path $base 'Desktop'
    $null=[IO.Directory]::CreateDirectory($desktop)
    $installer=Get-Item (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1')
    $installer=@{Path=$installer.FullName}
    $repairShortcut={param($m,$r,$d,$p,$s) Publish-CafeVerifiedCoreRepairShortcut $m $r $d $p $s}
    Assert-Refused {& $setup $repairShortcut $installer $managed $desktop $plan 'Unverified'} 'Shortcut repair accepted an unverified receipt.'
    $fixed=& $setup $repairShortcut $installer $managed $desktop $plan $repeat
    Assert-Redirect $fixed.Shortcut 'Created' 'Verified missing Desktop shortcut was not repaired.'
    $link=Join-Path $desktop 'Cafe.lnk'
    $fixed=& $setup $repairShortcut $installer $managed $desktop $plan $repeat
    Assert-Redirect $fixed.Shortcut 'AlreadyCurrent' 'Repeated shortcut repair was not idempotent.'
    [IO.File]::WriteAllText($link,'unrelated shortcut fixture')
    $fixed=& $setup $repairShortcut $installer $managed $desktop $plan $repeat
    Assert-Redirect $fixed.Shortcut 'ShortcutConflict' 'Existing unrelated shortcut was replaced.'
    Assert-Redirect ([IO.File]::ReadAllText($link)) 'unrelated shortcut fixture' 'Unrelated shortcut bytes changed.'
    [IO.File]::AppendAllText($modulePath,'changed')
    Assert-Refused {& $setup {param($r,$o,$p) Write-CafeVerifiedCoreRedirectReceipt $r $o $p {$true}} $managed $owner $plan} 'Changed module accepted during Core repair.'
    $barrier=Join-Path $managed 'github-core-entry-maintenance.v1'
    [IO.File]::WriteAllText($barrier,'interrupted Core fixture')
    Assert-Refused {Get-CafeInstalledRedirect $managed $owner} 'Core maintenance journal allowed portable dispatch.'
    [IO.File]::Delete($barrier)
    $failedEntry=Join-Path $entry 'failure.bat'
    [IO.File]::WriteAllText($failedEntry,"@echo off`r`nexit /b 31`r`n",[Text.Encoding]::ASCII)
    Assert-Refused {Start-CafeInstalledRedirectRoute @{Family='Core';Path=$failedEntry}} 'Core entry exit 31 was ignored.'
    $route=Get-CafeInstalledRedirect $managed $owner
    try{
        Assert-Redirect $route.Family 'Core' 'Incorrect Core family.'
        Assert-Redirect $route.Path $coreEntry 'Core entry route is not fixed.'
        Assert-Redirect $route.Arguments '' 'Core must not accept external arguments.'
        Assert-Refused {[IO.File]::WriteAllText($coreEntry,'unexpected')} 'Held Core entry could be overwritten.'
        Start-CafeInstalledRedirectRoute $route
        if(-not [IO.File]::Exists($coreDone)){throw 'Real Core BAT dispatch did not run the inert pinned fixture.'}
    }finally{Dispose-Route $route}
    $wrongOwner='S-1-5-21-1-2-3-1001'
    if($wrongOwner -eq $owner){$wrongOwner='S-1-5-21-1-2-3-1002'}
    Assert-Refused {Get-CafeInstalledRedirect $managed $wrongOwner} 'Another Windows owner accepted the Core receipt.'
    [IO.File]::WriteAllText($coreEntry,'tampered')
    Assert-Refused {Get-CafeInstalledRedirect $managed $owner} 'Changed Core entry accepted.'
    [IO.File]::Delete($coreReceipt)
    [IO.File]::Delete($coreState)
    $homeEntry=Join-Path $entry 'CafeManagedUpdateHost.exe'
    # An inert native test executable verifies the actual fixed --home-desktop
    # argument; no real controller, pairing, task or runtime is touched.
    $cs=@"
using System;
using System.IO;
public class Fixture {
    [STAThread] public static int Main(string[] args) {
        if (args.Length != 1 || args[0] != "--home-desktop") return 31;
        File.WriteAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"home-ran.txt"), "verified");
        return 0;
    }
}
"@
    Add-Type -TypeDefinition $cs -OutputAssembly $homeEntry -OutputType WindowsApplication -Language CSharp
    $homeSha=(Get-FileHash -LiteralPath $homeEntry -Algorithm SHA256).Hash.ToLowerInvariant()
    foreach($auto in @($false,$true)){
        Write-HomeReceipt $managed $homeReceipt $homeSha $owner $auto
        $route=Get-CafeInstalledRedirect $managed $owner
        try{
            Assert-Redirect $route.Family 'Home' 'Wrong Home family.'
            Assert-Redirect $route.Path $homeEntry 'Home entry route is not fixed.'
            Assert-Redirect $route.Arguments '--home-desktop' 'Wrong Home entry argument.'
            Start-CafeInstalledRedirectRoute $route
            if(-not [IO.File]::Exists((Join-Path $entry 'home-ran.txt'))){throw 'Home redirect failed to run the fixed argument fixture.'}
        }finally{Dispose-Route $route}
    }
    Assert-Refused {Get-CafeInstalledRedirect $managed $wrongOwner} 'Another Windows owner accepted the Home receipt.'
    [IO.File]::WriteAllText($coreState,'conflicting Core state')
    Assert-Refused {Get-CafeInstalledRedirect $managed $owner} 'Conflicting family was accepted.'
    [IO.File]::Delete($coreState)
    [IO.File]::WriteAllBytes($homeReceipt,[byte[]]@(1,2,3))
    Assert-Refused {Get-CafeInstalledRedirect $managed $owner} 'Corrupted Home receipt accepted.'
    [IO.File]::Delete($homeReceipt)
    Assert-Redirect (Get-CafeInstalledRedirect $managed $owner) $null 'No enrollment should keep portable fallback.'
    foreach($skip in @('CAFE_LAUNCHER_TEST_MODE','CAFE_MANAGED_LAUNCH','CAFE_SHARED_VERIFIED_PAYLOAD','CAFE_WEB_ACTION','CAFE_HOME_ACTION','CAFE_HOME_PLAY_V2_ACTION')){
        $previous=[Environment]::GetEnvironmentVariable($skip)
        try{[Environment]::SetEnvironmentVariable($skip,'1');Assert-Redirect (Invoke-CafeInstalledRedirect) $false 'Non-desktop entry attempted redirect.'}
        finally{[Environment]::SetEnvironmentVariable($skip,$previous)}
    }
    'PASS: actual inert Core BAT and Home EXE redirect, protected current-user fixed-entry binding, no first-enrollment authority, family separation, mutation refusal, and non-desktop exclusions.'
}finally{
    # Exact fixture folder; never touches an installed Cafe folder.
    $resolved=[IO.Path]::GetFullPath($base)
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if(-not $resolved.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or
       [IO.Path]::GetFileName($resolved) -notmatch '^CafePortableRedirectFixture-[a-f0-9]{32}$'){throw 'Fixture path changed.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}