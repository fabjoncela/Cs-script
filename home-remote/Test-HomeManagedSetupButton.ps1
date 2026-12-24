#Requires -Version 5.1
$ErrorActionPreference='Stop'
$src=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($src,[ref]$tokens,[ref]$errors)
if($errors){throw 'HomeRemote.ps1 does not parse.'}
foreach($fn in @('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Test-HomeGitHubAgentDispatch',
    'Get-HomeManagedSettingsState','Set-HomeManagedSettingsStatus','Open-HomeManagedSetupInput','Read-HomeManagedSetupInput','Get-HomeManagedSetupDigest','Get-HomeManagedSetupApproval',
    'Test-HomeManagedDispatch','Test-HomeRemoteLauncherName','Test-HomeRemoteLauncherPath','Get-HomeRemoteConfiguredLauncher','Get-HomeTraySettingsLauncher','Get-HomeReadinessLauncherState')){
    $node=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
    if(-not $node){throw ('Missing setup test boundary: '+$fn)}
    . ([scriptblock]::Create($node.Extent.Text))
}
$settings=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'},$true)
$tray=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeAgentTray'},$true)
if(-not $settings.Extent.Text.Contains('Start-HomeManagedSetupFromSettings $LauncherPath $Managed') -or
   -not $settings.Extent.Text.Contains('Set-HomeManagedSettingsStatus $switchManaged $managedStatus (Get-HomeManagedSettingsState $managedSettingsRoot $Managed)') -or
   -not $tray.Extent.Text.Contains('$launcher=Get-HomeTraySettingsLauncher $Managed') -or
   -not $tray.Extent.Text.Contains('Show-HomeRemoteSettings $launcher -Managed $Managed')){throw 'The local Settings action is not wired.'}
$launcher=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeManagedSetupFromSettings'},$true)
if(-not $launcher.Extent.Text.Contains('[Diagnostics.ProcessStartInfo]::new($exe,''--home-migrate'')') -or
   -not $launcher.Extent.Text.Contains('InstallerNotAvailable')){throw 'Installer does not use the fixed local migration route.'}
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeSetupApproval-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($tmp)
$utf=[Text.UTF8Encoding]::new($false)
$key=Join-Path $tmp 'home-setup-publisher.xml'
$meta=Join-Path $tmp 'home-setup-controller.json'
$sig=Join-Path $tmp 'home-setup-controller.sig'
$fake=Join-Path $tmp 'CafeManagedUpdateHost.exe'
$agentPath=Join-Path $tmp 'HomeRemote.ps1'
$cafePath=Join-Path $tmp 'cafe.bat'
$portablePath=Join-Path $tmp 'portable.bat'
$header=@('@echo off','# POWERSHELL_GUI','# CAFE_HOME_REMOTE_V1','# CAFE_HOME_REMOTE_DO_ALL_V1','# CAFE_RELEASE=2026.12.23.2') -join [Environment]::NewLine
$handoffPath=Join-Path $tmp 'github-home-handoff.lock'
$recordPath=Join-Path $tmp 'github-home-active.v1'
$settingsPath=Join-Path $tmp 'settings.json'
$configPath=Join-Path $tmp 'device.json'
$revokePending=Join-Path $tmp 'revocation-pending'
function Test-HomeMode {$true}
function Assert-SettingsState($Managed,[string]$Expected,[bool]$Enabled,[string]$Text) {
    $state=Get-HomeManagedSettingsState $tmp $Managed
    if($state -cne $Expected){throw "Expected $Expected, got $state."}
    $button=[pscustomobject]@{Enabled=$null;Text=''}
    $label=[pscustomobject]@{Text=''}
    Set-HomeManagedSettingsStatus $button $label $state
    if($button.Enabled -ne $Enabled -or $button.Text -cne $Text -or -not $label.Text){
        throw "Wrong Settings controls for $state."
    }
}
$rsa=[Security.Cryptography.RSACng]::new(3072)
function Save-FixturePolicy([string]$Scope) {
    $record=@{schema=1;scope=$Scope;version='2026.12.19.13';sha256=(Get-FileHash -LiteralPath $fake).Hash.ToLowerInvariant();bytes=(Get-Item -LiteralPath $fake).Length}
    $bytes=$utf.GetBytes(($record|ConvertTo-Json -Compress))
    [IO.File]::WriteAllBytes($meta,$bytes)
    [IO.File]::WriteAllBytes($sig,$rsa.SignData($bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
}
function Assert-Approval([bool]$Allowed,[string]$Pin) {
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $match=$null
        try{$match=Get-HomeManagedSetupApproval $tmp $Pin $handles}catch{}
        if([bool]($match -ceq $fake) -ne $Allowed){throw 'Home setup approval did not match the expected decision.'}
        if($Allowed -and $handles.Count -ne 4){throw 'A verified file was not held through launch authorization.'}
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}
try{
    Assert-SettingsState $null 'LegacySetup' $true 'Switch to managed Cafe'
    # Record presence alone cannot produce the verified label or authorize migration.
    [IO.File]::WriteAllText($recordPath,'untrusted placeholder',$utf)
    Assert-SettingsState $null 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
    # A verified desktop invokes Configure in a child scope, without the tray's
    # Managed argument. A live controller-provided gate is sufficient here.
    & {
        function Test-CafeGitHubHomeSettingsLaunch {return $true}
        Assert-SettingsState $null 'GitHubManagedActive' $false 'Already on Managed Cafe'
        function Test-CafeGitHubHomeSettingsLaunch {return $false}
        Assert-SettingsState $null 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
        function Test-CafeGitHubHomeSettingsLaunch {return 'true'}
        Assert-SettingsState $null 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
        function Test-CafeGitHubHomeSettingsLaunch {throw 'fixture unavailable'}
        Assert-SettingsState $null 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
    }
    [IO.File]::Delete($recordPath)
    [IO.File]::WriteAllText($agentPath,'disposable agent fixture',$utf)
    [IO.File]::WriteAllText($cafePath,$header,$utf)
    [IO.File]::WriteAllText($settingsPath,'{}',$utf)
    [IO.File]::WriteAllText($configPath,'{}',$utf)
    $handoff=[IO.FileStream]::new($handoffPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $agent=[IO.FileStream]::new($agentPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $cafe=[IO.FileStream]::new($cafePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Home';Version='2026.12.23.2'
            AgentPath=$agentPath;LauncherPath=$cafePath;LauncherSha256=(Get-HomeManagedFileDigest $cafePath);Handles=@($agent,$cafe)}
        $managed=@{GitHubStartupOnly=$true;GitHubBoot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=$slot;HandoffLock=$handoff}
            Root=$tmp;ProcessId=$PID;Version=$slot.Version;Agent=$agentPath;Digest=(Get-HomeManagedFileDigest $agentPath)
            Launcher=$cafePath;LauncherSha256=$slot.LauncherSha256}
        Assert-SettingsState $managed 'GitHubManagedActive' $false 'Already on Managed Cafe'
        # Reproduce the real stale paired portable BAT after managed migration.
        [IO.File]::WriteAllText($configPath,(@{launcher=$portablePath}|ConvertTo-Json -Compress),$utf)
        $original=[IO.File]::ReadAllText($configPath)
        if(Get-HomeTraySettingsLauncher $null){throw 'Missing portable BAT should still refuse legacy tray Settings.'}
        if((Get-HomeTraySettingsLauncher $managed) -cne $cafePath){throw 'Managed tray Settings failed to select its exact held launcher.'}
        if((Get-HomeReadinessLauncherState $portablePath $cafePath $managed) -cne 'Ready'){throw 'Managed readiness did not use its held launcher.'}
        if((Get-HomeReadinessLauncherState $portablePath $portablePath $managed) -cne 'ManagedUnverified'){throw 'Managed readiness accepted stale caller path.'}
        if([IO.File]::ReadAllText($configPath) -cne $original){throw 'Settings path resolution rewrote pairing.'}
        [IO.File]::WriteAllText($portablePath,$header,$utf)
        if((Get-HomeTraySettingsLauncher $null) -cne $portablePath){throw 'Existing portable tray Settings no longer works.'}
        if((Get-HomeTraySettingsLauncher $managed) -cne $cafePath){throw 'Managed tray Settings took valid portable path.'}
        $managed.Digest='0'*64
        if(Get-HomeTraySettingsLauncher $managed){throw 'Unverified managed slot fell back to portable path.'}
        if((Get-HomeReadinessLauncherState $portablePath $cafePath $managed) -cne 'ManagedUnverified'){throw 'Invalid managed readiness fell back to portable path.'}
        Assert-SettingsState $managed 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
        $managed.Digest=Get-HomeManagedFileDigest $agentPath
        [IO.File]::WriteAllText($revokePending,'revoked',$utf)
        Assert-SettingsState $managed 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
        [IO.File]::Delete($revokePending)
        $cafe.Dispose()
        Assert-SettingsState $managed 'GitHubManagedNeedsReview' $false 'Check Managed Cafe status'
        if(Get-HomeTraySettingsLauncher $managed){throw 'Released managed slot fell back to portable path.'}
    }finally{$agent.Dispose();$cafe.Dispose();$handoff.Dispose()}
    Assert-SettingsState $null 'LegacySetup' $true 'Switch to managed Cafe'
    [IO.File]::WriteAllText($key,$rsa.ToXmlString($false),$utf)
    [IO.File]::WriteAllBytes($fake,[byte[]](1,2,3,4))
    $pin=(Get-FileHash -LiteralPath $key).Hash.ToLowerInvariant()
    Save-FixturePolicy 'CafeHomeMigrationController'
    Assert-Approval $true $pin
    Assert-Approval $false ('0'*64)
    [IO.File]::WriteAllBytes($fake,[byte[]](1,2,3,5))
    Assert-Approval $false $pin
    Save-FixturePolicy 'InternetCafeSetup'
    Assert-Approval $false $pin
    Save-FixturePolicy 'CafeHomeMigrationController'
    [IO.File]::Delete($sig)
    Assert-Approval $false $pin
    'PASS: verified held launcher selection despite stale paired BAT, no fallback or pairing rewrite, Home tray and record-only Settings states, unchanged legacy setup, and exact installer approval.'
}finally{
    $rsa.Dispose()
    foreach($f in @($key,$meta,$sig,$fake,$agentPath,$cafePath,$portablePath,$handoffPath,$recordPath,$settingsPath,$configPath,$revokePending)){[IO.File]::Delete($f)}
    [IO.Directory]::Delete($tmp,$false)
}