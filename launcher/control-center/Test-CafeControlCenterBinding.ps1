#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenter.ps1') -NoShow
function Check($ok,$msg){if(-not $ok){throw $msg}}
$tmp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeCenterBindingFixture-'+[Guid]::NewGuid().ToString('N')
$root=Join-Path $tmp $name
$center=Join-Path $root 'ControlCenter'
$null=[IO.Directory]::CreateDirectory($center)
$held=$null
try{
    $utf=[Text.UTF8Encoding]::new($false)
    $src=Join-Path $root 'Fixture.cs'
    $mod=Join-Path $root 'CafeManagedGitHubHomeSignIn.psm1'
    $dep=Join-Path $root 'CafeFixture.psm1'
    $exe=Join-Path $root ('CafeControlCenterBindingFixture-'+[Guid]::NewGuid().ToString('N')+'.exe')
    [IO.File]::WriteAllText($src,'public class Fixture { public static void Main(){ throw new System.Exception("Never execute image"); } }',$utf)
    $fixture=@"
function Open-CafeCommittedGitHubHomeAtSignIn {
    param(`$PairedUserSid,`$AuthenticatedControllerSha256,[switch]`$InspectOnly)
    if(-not `$InspectOnly){throw 'Wrong operation'}
    `$b=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';ControllerReview=`$false;StillOwnsRoute={`$true};Slot=[pscustomobject]@{AgentPath='C:\Fixture\HomeRemote.ps1'}}
    `$b|Add-Member ScriptMethod Dispose {}
    return `$b
}
function Request-CafeCommittedGitHubHomeLocalStart {
    [CmdletBinding(SupportsShouldProcess)]param(`$PairedUserSid,`$AuthenticatedControllerSha256,[switch]`$ExplicitConsent)
    if(-not `$ExplicitConsent){throw 'No consent'}
    return 'ManagedStartRequested'
}
function Read-CafeVerifiedGitHubHomeTray {
    param(`$Slot,`$Directory)
    return [pscustomobject]@{SupportsLocalPause=`$true}
}
function Request-CafeCommittedGitHubHomeLocalControl {
    [CmdletBinding(SupportsShouldProcess)]param(`$PairedUserSid,`$AuthenticatedControllerSha256,[switch]`$ExplicitConsent,[ValidateSet('Pause','Resume','CheckUpdate')]`$Action)
    if(-not `$ExplicitConsent){throw 'No consent'}
    if(`$Action -ceq 'Pause'){return 'AgentPausedConfirmed'}
    if(`$Action -ceq 'Resume'){return 'AgentResumedConfirmed'}
    if(`$Action -ceq 'CheckUpdate'){return 'ManualUpdateRequested'}
    throw 'Unexpected local action'
}
function Request-CafeCommittedGitHubHomeLocalQuit {
    [CmdletBinding(SupportsShouldProcess)]param(`$PairedUserSid,`$AuthenticatedControllerSha256,[switch]`$ExplicitConsent)
    if(-not `$ExplicitConsent){throw 'No consent'}
    return 'AgentQuitConfirmed'
}
function Set-CafeCommittedGitHubHomeStartupPreference {
    [CmdletBinding(SupportsShouldProcess)]param(`$Mode,`$PairedUserSid,`$AuthenticatedControllerSha256,[switch]`$ExplicitConsent)
    if(-not `$ExplicitConsent){throw 'No consent'}
    if(`$Mode -ceq 'Enable'){return 'Enabled'}
    if(`$Mode -ceq 'Disable'){return 'Disabled'}
    throw 'Unexpected startup operation.'
}
function Set-CafeLocalControllerMaintenanceConsent {
    param(`$Mode,`$PairedUserSid,`$AuthenticatedControllerSha256)
    if(`$Mode -ceq 'Enable'){return 'Enabled'}
    if(`$Mode -ceq 'Disable'){return 'Disabled'}
    throw 'Unexpected maintenance permission.'
}
function Invoke-CafeCommittedGitHubHomeDesktop {
    param(`$PairedUserSid,`$AuthenticatedControllerSha256)
    if([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA'){throw 'Not STA'}
    return 'Closed'
}
Export-ModuleMember -Function *
"@
    [IO.File]::WriteAllText($mod,$fixture,$utf)
    [IO.File]::WriteAllText($dep,'# inert fixture',$utf)
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $null=& $csc /nologo /target:exe ("/out:"+$exe) ("/resource:"+$mod+",CafeHomeController.CafeManagedGitHubHomeSignIn.psm1") ("/resource:"+$dep+",CafeHomeController.CafeFixture.psm1") $src
    Check ($LASTEXITCODE -eq 0 -and [IO.File]::Exists($exe)) 'Fixture build failed.'
    $held=[IO.FileStream]::new($exe,'Open','Read','Read')
    $digest=Get-CafeCenterExactDigest $held 8MB
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{$owner=$identity.User.Value}finally{$identity.Dispose()}
    $trust=@{Held=$held;Controller=$digest;Owner=$owner}
    Check ((Invoke-CafeCenterControllerModules $trust $root Inspect) -ceq 'CommittedHomeVerified') 'Verified reflection-only fixture did not inspect.'
    $r=Invoke-CafeCenterControllerModules $trust $root Start;Check ($r -ceq 'BindingRequired') ('Missing binding result: '+$r)
    [IO.File]::WriteAllText((Join-Path $center 'home-control.v1'),'opaque fixture marker',$utf)
    Check ((Invoke-CafeCenterControllerModules $trust $root Start) -ceq 'ManagedStartRequested') 'Fixed Start fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root Open) -ceq 'Closed') 'Fixed STA Open fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root Quit) -ceq 'AgentQuitConfirmed') 'Fixed Quit fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root MaintenanceEnable) -ceq 'Enabled') 'Fixed maintenance Enable fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root MaintenanceDisable) -ceq 'Disabled') 'Fixed maintenance Disable fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root Pause) -ceq 'AgentPausedConfirmed') 'Fixed Pause fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root Resume) -ceq 'AgentResumedConfirmed') 'Fixed Resume fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root StartupEnable) -ceq 'HomeStartupEnabled') 'Fixed startup Enable fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root StartupDisable) -ceq 'HomeStartupDisabled') 'Fixed startup Disable fixture failed.'
    Check ((Invoke-CafeCenterControllerModules $trust $root CheckUpdate) -ceq 'ManualUpdateRequested') 'Fixed update discovery fixture failed.'
    $trust.Controller='0'*64
    Check ((Invoke-CafeCenterControllerModules $trust $root Start) -ceq 'ControllerNotVerified') 'Modified digest accepted.'
    Check (@([IO.Directory]::GetDirectories($center)).Count -eq 0) 'Private resource staging remained after operation.'
    [IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"InternetCafe"}',$utf)
    Check ((Get-CafeCenterStandaloneActions $root).Count -eq 0) 'Regular mode enabled Home controls.'
    # DPAPI receipt is current-user + exact installed image + current pair.
    $principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    if([Environment]::UserInteractive -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0 -and -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        $remote=Join-Path $root 'HomeRemote';$entry=Join-Path $root 'Managed\entry'
        $null=[IO.Directory]::CreateDirectory($remote);$null=[IO.Directory]::CreateDirectory($entry)
        $installed=Join-Path $entry 'CafeManagedUpdateHost.exe'
        [IO.File]::Copy($exe,$installed)
        [IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"HomePC"}',$utf)
        $pairFile=Join-Path $remote 'Device.json'
        [IO.File]::WriteAllText($pairFile,'opaque fixture pairing',$utf)
        $pair=Get-CafeCenterPairTag $root
        $r=[ordered]@{schema=1;owner=$owner;scope='verified-local-home-controls';controller=$digest;pair=$pair}
        Add-Type -AssemblyName System.Security
        $sealed=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $r -Compress)),(Get-CafeCenterBindingEntropy $root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes((Join-Path $center 'home-control.v1'),$sealed)
        $bound=Get-CafeCenterBoundHomeTrust $root
        Check ($bound -and $bound.Controller -ceq $digest) 'Expected current-user binding rejected.'
        Check ('Quit' -cnotin $bound.Capabilities) 'Old binding silently enabled new controls.'
        $bound.Held.Dispose()
        $r.schema=2;$r.capabilities='Open,Start,Quit,MaintenanceEnable,MaintenanceDisable'
        $sealed=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $r -Compress)),(Get-CafeCenterBindingEntropy $root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes((Join-Path $center 'home-control.v1'),$sealed)
        $bound=Get-CafeCenterBoundHomeTrust $root
        Check ($bound -and 'Quit' -cin $bound.Capabilities -and 'MaintenanceDisable' -cin $bound.Capabilities -and 'Pause' -cnotin $bound.Capabilities) 'Schema-2 control binding drift.'
        $bound.Held.Dispose()
        $r.schema=3;$r.capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable'
        $sealed=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $r -Compress)),(Get-CafeCenterBindingEntropy $root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes((Join-Path $center 'home-control.v1'),$sealed)
        $bound=Get-CafeCenterBoundHomeTrust $root
        Check ($bound -and 'Pause' -cin $bound.Capabilities -and 'Resume' -cin $bound.Capabilities -and 'StartupDisable' -cnotin $bound.Capabilities) 'Schema-3 control binding drift.'
        $bound.Held.Dispose()
        $r.schema=4;$r.capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable'
        $sealed=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $r -Compress)),(Get-CafeCenterBindingEntropy $root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes((Join-Path $center 'home-control.v1'),$sealed)
        $bound=Get-CafeCenterBoundHomeTrust $root
        Check ($bound -and 'StartupEnable' -cin $bound.Capabilities -and 'StartupDisable' -cin $bound.Capabilities -and 'CheckUpdate' -cnotin $bound.Capabilities) 'Schema-4 startup control binding drift.'
        $bound.Held.Dispose()
        $r.schema=5;$r.capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
        $sealed=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $r -Compress)),(Get-CafeCenterBindingEntropy $root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes((Join-Path $center 'home-control.v1'),$sealed)
        $bound=Get-CafeCenterBoundHomeTrust $root
        Check ($bound -and 'CheckUpdate' -cin $bound.Capabilities) 'Schema-5 update discovery control not available.'
        $bound.Held.Dispose()
        [IO.File]::AppendAllText($pairFile,'changed')
        Check (-not (Get-CafeCenterBoundHomeTrust $root)) 'Changed pair remained authorized.'
        [IO.File]::WriteAllText($pairFile,'opaque fixture pairing',$utf)
        [IO.File]::AppendAllText($installed,'changed')
        Check (-not (Get-CafeCenterBoundHomeTrust $root)) 'Controller replacement remained authorized.'

        [IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"InternetCafe"}',$utf)
        $managed=Join-Path $root 'Managed'
        $coreEntry=Join-Path $entry 'cafe.bat'
        [IO.File]::WriteAllText($coreEntry,'@echo fixture-only',$utf)
        [IO.File]::WriteAllText((Join-Path $managed 'github-core-state.v1'),'opaque protected fixture',$utf)
        $file=[IO.FileStream]::new($coreEntry,'Open','Read','Read')
        try{$coreHash=Get-CafeCenterExactDigest $file 16KB}finally{$file.Dispose()}
        $coreRecord=[ordered]@{schema=1;owner=$owner;family='Core';entrySha256=$coreHash}
        $coreSealed=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $coreRecord -Compress)),$utf.GetBytes('CafeGitHubCorePortableRedirect-v1|'+$managed.ToUpperInvariant()),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        [IO.File]::WriteAllBytes((Join-Path $managed 'github-core-portable-redirect.v1'),$coreSealed)
        $route=Get-CafeCenterCoreEntryTrust $root
        Check ($route -and $route.Path -ceq $coreEntry) 'Approved exact regular entry required.'
        $route.EntryLease.Dispose();$route.ReceiptLease.Dispose()
        $actions=Get-CafeCenterStandaloneActions $root
        Check ($actions.Count -eq 2 -and $actions.ContainsKey('CoreOpen') -and $actions.ContainsKey('RepairCoreShortcut')) 'Regular mode exposed wrong controls.'
        $shortcutDesktop=Join-Path $root 'FixtureDesktop'
        $null=[IO.Directory]::CreateDirectory($shortcutDesktop)
        Check ((Invoke-CafeCenterCoreShortcutRepairAt $root $shortcutDesktop) -ceq 'CoreRepairNotVerified') 'Core repair ignored leftover Home pairing.'
        [IO.File]::Delete($pairFile)
        # The fixed native Core shortcut publisher is exercised on disposable
        # paths, never on the current user's actual Desktop.
        $pending=Join-Path $managed 'github-core-entry-maintenance.v1'
        [IO.File]::WriteAllText($pending,'pending fixture',$utf)
        Check ((Invoke-CafeCenterCoreShortcutRepairAt $root $shortcutDesktop) -ceq 'RecoveryRequired') 'Pending maintenance was not fenced.'
        [IO.File]::Delete($pending)
        $busy=[IO.FileStream]::new((Join-Path $managed 'github-core-desktop.lock'),'OpenOrCreate','ReadWrite','None')
        try{Check ((Invoke-CafeCenterCoreShortcutRepairAt $root $shortcutDesktop) -ceq 'DeferredBusy') 'Busy Core desktop was not fenced.'}
        finally{$busy.Dispose()}
        $link=Join-Path $shortcutDesktop 'Cafe.lnk'
        [IO.File]::WriteAllText($link,'foreign shortcut',$utf)
        Check ((Invoke-CafeCenterCoreShortcutRepairAt $root $shortcutDesktop) -ceq 'CoreShortcutConflict') 'Foreign link was not preserved.'
        Check ([IO.File]::ReadAllText($link) -ceq 'foreign shortcut') 'Foreign link was modified.'
        [IO.File]::Delete($link)
        Check ((Invoke-CafeCenterCoreShortcutRepairAt $root $shortcutDesktop) -ceq 'CoreShortcutCreated') 'Missing owned shortcut was not created.'
        $linkHash=(Get-FileHash -LiteralPath $link).Hash
        Check ((Invoke-CafeCenterCoreShortcutRepairAt $root $shortcutDesktop) -ceq 'CoreShortcutAlreadyCurrent') 'Exact repaired shortcut was not recognized.'
        Check ((Get-FileHash -LiteralPath $link).Hash -ceq $linkHash) 'Idempotent repair changed verified shortcut.'
        Check ([IO.File]::ReadAllText($coreEntry) -ceq '@echo fixture-only') 'Repair mutated the entry.'
        [IO.File]::WriteAllText((Join-Path $managed 'github-home-active.v1'),'conflict',$utf)
        Check (-not(Get-CafeCenterCoreEntryTrust $root)) 'Conflicting Home route accepted.'
        [IO.File]::Delete((Join-Path $managed 'github-home-active.v1'))
        [IO.File]::AppendAllText($coreEntry,'changed')
        Check (-not(Get-CafeCenterCoreEntryTrust $root)) 'Tampered stable entry accepted.'
    }
    'PASS: private resource extraction, exact bound digest, fixed Start/Open adapter, STA, regular isolation, stage cleanup; no real task or process started.'
}finally{
    if($held){$held.Dispose()}
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($item -and $item.Name -ceq $name -and $item.Parent.FullName.TrimEnd('\') -ieq $tmp -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $item.FullName -Recurse -Force}
}
