#Requires -Version 5.1
# Owner-authenticated, attended Core-only repair. No arbitrary source, paths or pins.
[CmdletBinding()]
param([ValidateSet('2026.12.24.5','2026.12.24.6')][string]$OriginalSetup='2026.12.24.6',
    [switch]$Restore)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Assert-RepairPath([string]$Path,[bool]$Directory) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){throw 'Cafe repair requires a fixed local path.'}
    for($part=$Path;$part;$part=[IO.Path]::GetDirectoryName($part)){
        $a=[IO.File]::GetAttributes($part)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $part -ine $Path)){throw 'Cafe repair path is redirected or has unexpected kind.'}
    }
}
function Get-RepairCoordinates([string]$Version){
    switch -CaseSensitive ($Version){
        '2026.12.24.5' {return @{Version=$Version;Source='9d8281df616ec13e469eecd5aeff0606e859205e';Archive='c62942f72796bf61772361a12cfe04af5c747ba86e37613c171e001de6db4baf';Proof='8b2183d37c940cdbbd2d4916e3a3ae31e255036cc22b2cdf73d92c6d95cc72c1'}}
        '2026.12.24.6' {return @{Version=$Version;Source='d0f715540e22993ba20dcfc0cc760745d97ca7f1';Archive='ccfe4d73a7d5e330e7646c714d919c6bbdec6a26a2db1cc26567bbeccc63f09b';Proof='56b9736e52432c8cc2c4659a10af8564659df532477243e5c3a6c665a18f19c8'}}
        '2026.12.24.8' {return @{Version=$Version;Source='8a22583c9fc90ba2295300de1d1a23c18636175c';Archive='597aa77adedefe4ac89ad878e3327f2828808536009e65819a8421b3ba29c0b8';Proof='311fca6334c9806561c9a4f6ad26f11c02bea1cc60bcce47b8063e7c755654f6'}}
        default {throw 'This handoff supports only exact approved setup versions.'}
    }
}
function Get-RepairModulePins {
    @{
      'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'='0fde2cdf27f8e3c9f0d09547430afcfa1f76eb6d183f082c978c8b9dd8979753'
      'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='9739d755124ab6cf08e7a7b5b484ab51b1dd427ba7ec227c4a730306cc630eb4'
      'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'='3800711a69bf858bc5ecd6edb62d78b9d70968c51d3832a7f0712330e96f727c'
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'='4484d5528a77ae456b81cc9e069362d264f5c62eda45049973460c7dd01273c5'
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1'='427f3cd871eeb7e44657664b03d06460ea967c33c961031d97472a0392d897c0'
      'launcher/managed/CafeManagedInstallerAttestation.psm1'='b23fc6b24f8ba09b7ea4bc27f3f09e281ffd4a4216803d3d54c7135df096417c'
      'home-remote/managed/CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
    }
}
# Exact CRLF bytes of the same seven independently reviewed .24.8 source
# modules used by the successful Windows checkout/hosted acceptance. Never
# relax either hash or normalize an arbitrary/unapproved module at runtime.
function Get-RepairWindowsModulePins {
    @{
      'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'='ae290c7381a112556f9fe758992e318520e2f00ded8526d27068a6bd19c32165'
      'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='f9f54a3a81c63018de2dd831b2bd8eeb86a6050b6b0b6bc33704a7d1922ba857'
      'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'='a2b34ccf6fbb6a59e086cce7a0ae2642ae7b61e6caea1743613b648475ee2a5e'
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'='c31600c034c82cd485ea7c78ab8954f56e81e512b7ff3f6cb80249166d55fa5a'
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1'='faf66a237bbb85d2de5bc30ebc029f1158a400a68f7b95f004e5e0a565a400c4'
      'launcher/managed/CafeManagedInstallerAttestation.psm1'='1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178'
      'home-remote/managed/CafeManagedCore.psm1'='a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e'
    }
}
function Convert-RepairPinnedWindowsModule([byte[]]$Raw,[string]$Name){
    $rawPins=Get-RepairModulePins;$windowsPins=Get-RepairWindowsModulePins
    if(-not $rawPins.ContainsKey($Name) -or -not $windowsPins.ContainsKey($Name) -or $Name -cnotin $rawPins.Keys -or $Raw.Length -lt 1 -or $Raw.Length -gt 256KB){throw 'Unknown approved module.'}
    $hash=[Security.Cryptography.SHA256]::Create()
    try{
        if([BitConverter]::ToString($hash.ComputeHash($Raw)).Replace('-','').ToLowerInvariant() -cne $rawPins[$Name]){throw 'Exact approved raw module hash differs.'}
        $utf=[Text.UTF8Encoding]::new($false,$true);$text=$utf.GetString($Raw)
        if($text.Contains("`r")){throw 'Expected exact raw LF source.'}
        $windows=$utf.GetBytes($text.Replace("`n","`r`n"))
        if([BitConverter]::ToString($hash.ComputeHash($windows)).Replace('-','').ToLowerInvariant() -cne $windowsPins[$Name]){throw 'Exact approved Windows module hash differs.'}
        return ,$windows
    }finally{$hash.Dispose()}
}
function Show-RepairMessage([string]$Text){[void][Windows.Forms.MessageBox]::Show($Text,'Managed Cafe repair')}
function Write-RepairPhase([string]$Phase){Write-Host ('REPAIR_PHASE: '+$Phase)}
Add-Type -AssemblyName System.Windows.Forms
$who=[Security.Principal.WindowsIdentity]::GetCurrent()
$stage=$null;$module=$null
$files=[Collections.Generic.List[string]]::new();$dirs=[Collections.Generic.List[string]]::new();$leases=[Collections.Generic.List[IO.FileStream]]::new()
function Hold-RepairFile([string]$Path,[string]$Expected,[long]$Limit){
    Assert-RepairPath $Path $false
    $lease=[IO.FileStream]::new($Path,'Open','Read','Read');$leases.Add($lease)
    if($lease.Length -lt 1 -or $lease.Length -gt $Limit -or (Get-FileHash -InputStream $lease).Hash.ToLowerInvariant() -cne $Expected){throw 'Approved file hash or size does not match.'}
    $lease.Position=0
    $Path
}
function New-RepairStagingPath([string]$Relative){
    $target=Join-Path $stage $Relative;$parent=[IO.Path]::GetDirectoryName($target)
    $pending=[Collections.Generic.List[string]]::new()
    for($d=$parent;-not [IO.Directory]::Exists($d);$d=[IO.Path]::GetDirectoryName($d)){$pending.Add($d)}
    for($i=$pending.Count-1;$i -ge 0;$i--){$null=[IO.Directory]::CreateDirectory($pending[$i]);$dirs.Add($pending[$i])}
    Assert-RepairPath $parent $true
    if([IO.File]::Exists($target)){throw 'Repair staging path already exists.'}
    $files.Add($target)
    return $target
}
function Fetch-RepairFile([string]$Url,[string]$Relative,[string]$Expected,[long]$Limit){
    $target=New-RepairStagingPath $Relative
    & (Join-Path $env:WINDIR 'System32\curl.exe') --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $Limit --output $target $Url
    if($LASTEXITCODE){throw 'Approved GitHub file download failed.'}
    Hold-RepairFile $target $Expected $Limit
}
try{
    $local=[Environment]::GetFolderPath('LocalApplicationData')
    if(-not [Environment]::UserInteractive -or -not $who.IsAuthenticated -or $who.IsSystem -or -not $who.User -or
       ([Security.Principal.WindowsPrincipal]::new($who)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
       -not $local -or $local -ine $env:LOCALAPPDATA -or $env:CAFE_LAUNCHER_TEST_MODE -or $env:CAFE_MANAGED_LAUNCH -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -or $env:CAFE_WEB_ACTION -or $env:CAFE_HOME_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION){throw 'Open this approved repair directly in a normal local Cafe Windows account.'}
    $managed=Join-Path $local 'CafeLauncher\Managed';Assert-RepairPath $managed $true
    if([IO.File]::Exists((Join-Path $managed 'github-home-active.v1')) -or
       [IO.Directory]::Exists((Join-Path $local 'CafeLauncher\HomeRemote')) -or
       -not [IO.File]::Exists((Join-Path $managed 'github-core-state.v1'))){throw 'Only an existing regular Managed Cafe enrollment is supported.'}
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Close CS2 before repairing Managed Cafe.'}
    $old=Get-RepairCoordinates $OriginalSetup;$new=Get-RepairCoordinates '2026.12.24.8'
    $operation=if($Restore){'Restore'}else{'Upgrade'}
    $question=if($Restore){'Restore the previous verified Cafe entry?'}else{'Repair the verified Cafe entry to enable background updates?'}
    $choice=[Windows.Forms.MessageBox]::Show(($question+"`n`nOriginal setup: "+$old.Version+"`nRepair setup: "+$new.Version+"`nClose Cafe first. Your current runtime, shortcut, settings and credentials are kept."),'Managed Cafe repair',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($choice -ne [Windows.Forms.DialogResult]::Yes){Write-RepairPhase 'Declined';return}
    Write-RepairPhase 'ConsentAccepted'
    # Keep independently pinned local verifier/root held. This does not trust their current bytes without checking.
    $ghPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
    $gh=Hold-RepairFile (Join-Path $managed 'github-core\trust\gh.exe') $ghPin 42445624
    $root=Hold-RepairFile (Join-Path $managed 'github-core\trust\trusted-root.jsonl') $rootPin 39441
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
    if((Get-AuthenticodeSignature -LiteralPath $gh).Status -ne 'Valid'){throw 'GitHub verifier Windows signature did not verify.'}
    Write-RepairPhase 'TrustVerified'
    $stage=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreRepair-'+[guid]::NewGuid().ToString('N'))
    Assert-RepairPath ([IO.Path]::GetDirectoryName($stage)) $true
    if([IO.Directory]::Exists($stage)){throw 'Repair staging path already exists.'}
    $null=[IO.Directory]::CreateDirectory($stage);$dirs.Add($stage);Assert-RepairPath $stage $true
    $raw='https://raw.githubusercontent.com/fabjoncela/Cs-script/'+$new.Source
    $pins=Get-RepairModulePins
    $windowsPins=Get-RepairWindowsModulePins
    foreach($name in $pins.Keys){
        $sourceFile=Fetch-RepairFile "$raw/$name" ('raw/'+$name) $pins[$name] 256KB
        $bytes=Convert-RepairPinnedWindowsModule ([IO.File]::ReadAllBytes($sourceFile)) $name
        $target=New-RepairStagingPath ('operator/'+$name)
        $writer=[IO.FileStream]::new($target,'CreateNew','Write','None')
        try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        $null=Hold-RepairFile $target $windowsPins[$name] 256KB
    }
    Write-RepairPhase 'OperatorFilesVerified'
    $downloads='https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-core-setup-v'
    $oldArchive=Fetch-RepairFile ($downloads+$old.Version+'/cafe-core-setup.zip') 'old/cafe-core-setup.zip' $old.Archive 2MB
    $oldProof=Fetch-RepairFile ($downloads+$old.Version+'/core-setup-proof.jsonl') 'old/core-setup-proof.jsonl' $old.Proof 4MB
    $newArchive=Fetch-RepairFile ($downloads+$new.Version+'/cafe-core-setup.zip') 'new/cafe-core-setup.zip' $new.Archive 2MB
    $newProof=Fetch-RepairFile ($downloads+$new.Version+'/core-setup-proof.jsonl') 'new/core-setup-proof.jsonl' $new.Proof 4MB
    Write-RepairPhase 'SetupFilesVerified'
    $modulePath=Join-Path $stage 'operator/launcher/managed/CafeManagedCoreEntryMaintenance.psm1'
    $module=Import-Module -Name $modulePath -PassThru -ErrorAction Stop -DisableNameChecking
    if($module.Path -ine $modulePath.Replace('/','\')){throw 'Unexpected repair operator module path.'}
    Write-RepairPhase 'OperatorImported'
    $args=@{Operation=$operation;OldSetupArchivePath=$oldArchive;OldSetupProofPath=$oldProof;OldSetupVersion=$old.Version;OldSetupSourceSha=$old.Source;IndependentOldSetupSha256=$old.Archive;
        NewSetupArchivePath=$newArchive;NewSetupProofPath=$newProof;NewSetupVersion=$new.Version;NewSetupSourceSha=$new.Source;IndependentNewSetupSha256=$new.Archive;
        EnrollmentVersion=$old.Version;EnrollmentSourceSha=$old.Source;MinimumVersion='2026.12.19.14';VerifierPath=$gh;TrustedRootPath=$root;IndependentVerifierSha256=$ghPin;IndependentRootSha256=$rootPin;ExplicitConsent=$true;Confirm=$false}
    $result=& $module {param($approved) Invoke-CafeVerifiedCoreEntryMaintenance @approved} $args
    $knownResult=if($result -is [string] -and $result -cin @('CoreEntryUpgraded','PreviousEntryRestored','AlreadyCoreEntryUpgraded','AlreadyPreviousEntryRestored','ExistingEntryNotVerified','DeferredBusy','EntryMaintenanceNotVerified','RecoveryRequired','ActiveCoreNotVerified','SameEntry','NotAuthorized','NewEntryMaintenanceCapabilityMissing','SetupVersionNotNewer')){$result}else{'UnrecognizedResult'}
    Write-RepairPhase ('TransactionReturned '+$knownResult)
    switch -CaseSensitive ($result){
        'CoreEntryUpgraded' {Show-RepairMessage 'The verified Cafe entry is ready. Open your existing Cafe shortcut.'}
        'PreviousEntryRestored' {Show-RepairMessage 'The previous verified Cafe entry was restored. Open your existing Cafe shortcut.'}
        'AlreadyCoreEntryUpgraded' {Show-RepairMessage 'The verified Cafe entry is already current. Open your existing Cafe shortcut.'}
        'AlreadyPreviousEntryRestored' {Show-RepairMessage 'The previous verified Cafe entry is already restored.'}
        'ExistingEntryNotVerified' {Show-RepairMessage 'This PC does not match the selected original setup. No repair was applied. Ask the owner for the exact verified enrollment repair.'}
        'DeferredBusy' {Show-RepairMessage 'Cafe or CS2 is busy. Close them normally before trying repair again.'}
        default {Show-RepairMessage ('Cafe repair did not finish: '+$result+'. Do not install a different copy. Use the approved recovery instructions.')}
    }
}catch{Write-RepairPhase 'Failed';Show-RepairMessage ('Cafe repair could not finish: '+$_.Exception.Message)}finally{
    if($module){Remove-Module $module -ErrorAction SilentlyContinue}
    foreach($lease in $leases){$lease.Dispose()}
    foreach($file in $files){try{Assert-RepairPath $file $false;[IO.File]::Delete($file)}catch{}}
    for($i=$dirs.Count-1;$i -ge 0;$i--){try{Assert-RepairPath $dirs[$i] $true;[IO.Directory]::Delete($dirs[$i],$false)}catch{}}
    $who.Dispose()
}
