#Requires -Version 5.1
# Owner-authenticated, attended Core-only repair. No arbitrary source, paths or pins.
[CmdletBinding()]
param([ValidateSet('2026.12.26.10')][string]$OriginalSetup='2026.12.26.10',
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
        '2026.12.26.10' {return @{Version=$Version;Source='d02cce218c6dd93d3a8d885b1a891c10ec77b261';Archive='2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05';Proof='0db1cdd7e39d2ef5596a62c1ee97320674792f70830010d0c70d3881f1a0250b'}}
        '2026.12.27.3' {return @{Version=$Version;Source='0b714a60df57955614bf17aba59e5b1bd0802832';Archive='2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154';Proof='e5782bf84918e3cfc5ced3fb5b9532af9bd008102a0c691dbc9043a4648403c4'}}
        default {throw 'This handoff supports only exact approved setup versions.'}
    }
}
function Get-RepairModulePins {
    @{
      'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'='0617f913130fde23b597da734aac4a38c4e99a275a77c10bc99dd8539bc74d94'
      'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='9739d755124ab6cf08e7a7b5b484ab51b1dd427ba7ec227c4a730306cc630eb4'
      'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'='7ea30fe3fe1e8a1d90e422858cb91f146fa79ce04318922910676e85f56f68d7'
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'='a3530225fa938b38f6183259e6855e983414f9327d23dbc993606d34d5a62563'
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1'='5af2d409dce2914ad5aa7cea2e30765647a33d41a5dad9fc84d125a58a31b61f'
      'launcher/managed/CafeManagedInstallerAttestation.psm1'='b23fc6b24f8ba09b7ea4bc27f3f09e281ffd4a4216803d3d54c7135df096417c'
      'home-remote/managed/CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
    }
}
# Exact CRLF bytes of the same seven independent reviewed operator source
# modules used by the successful Windows checkout/hosted acceptance. Never
# relax either hash or normalize an arbitrary/unapproved module at runtime.
function Get-RepairWindowsModulePins {
    @{
      'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'='a04d344dd420bd573c8112607af2b08606e8268e63e0e03ecc9148adf70a8236'
      'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='f9f54a3a81c63018de2dd831b2bd8eeb86a6050b6b0b6bc33704a7d1922ba857'
      'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'='cd3c1f68a54777aa5e577f651dd4f6a04ba333b6e91464682a63d3f1b7e4f9e1'
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'='3751bbb5bf5e8e9536db00f469a2545a58c8ef8e61bc1208be86d4d759a65bb3'
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1'='0b558d1efc9dd3d7d1db091a2c344e1e1c827bc4193e70495298c16377b79398'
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
# The build-only workflow embeds the fixed, separately attested native
# helper bytes in the CMD. No production CodeDom compilation or loose DLL import.
function Initialize-RepairNativeFence {
    if('CafeLauncher.CoreRepairNative.RepairPathFence' -as [type]){throw 'Unexpected pre-existing repair native helper.'}
    $expected='CAFE_REPAIR_NATIVE_SHA256'
    $encoded='CAFE_REPAIR_NATIVE_BASE64'
    if($expected -cnotmatch '\A[a-f0-9]{64}\z' -or $encoded.Length -gt 512KB){throw 'Unbuilt native repair helper.'}
    $bytes=[Convert]::FromBase64String($encoded)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        if($bytes.Length -lt 1024 -or $bytes.Length -gt 256KB -or [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant() -cne $expected){throw 'Exact embedded native repair helper digest differs.'}
    }finally{$sha.Dispose()}
    $assembly=[Reflection.Assembly]::Load($bytes)
    $type=$assembly.GetType('CafeLauncher.CoreRepairNative.RepairPathFence',$true,$false)
    if(-not $type.IsPublic -or -not $type.IsSealed -or ('CafeLauncher.CoreRepairNative.RepairPathFence' -as [type]) -ne $type){throw 'Exact native repair helper type unavailable.'}
}
function Show-RepairMessage([string]$Text){[void][Windows.Forms.MessageBox]::Show($Text,'Managed Cafe repair')}
function Write-RepairPhase([string]$Phase){Write-Host ('REPAIR_PHASE: '+$Phase)}
Add-Type -AssemblyName System.Windows.Forms
$who=[Security.Principal.WindowsIdentity]::GetCurrent()
$stage=$null;$module=$null
$files=[Collections.Generic.List[string]]::new()
$dirs=[Collections.Generic.List[string]]::new()
$leases=[Collections.Generic.List[IO.FileStream]]::new()
$fences=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
$records=[Collections.Generic.List[object]]::new()
function Get-RepairParentFence([string]$Path){
    $parent=[IO.Path]::GetDirectoryName($Path)
    if(-not $fences.ContainsKey($parent)){
        $fences.Add($parent,[CafeLauncher.CoreRepairNative.RepairPathFence]::Hold($parent))
    }
    $fence=$fences[$parent]
    if(-not $fence.Matches()){throw 'Exact native repair parent changed.'}
    return $fence
}
function Hold-RepairFile([string]$Path,[string]$Expected,[long]$Limit,[string]$CreatedIdentity){
    Assert-RepairPath $Path $false
    $parent=Get-RepairParentFence $Path
    $lease=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if(-not $parent.ExactFile($lease,$Path) -or ($CreatedIdentity -and $parent.FileIdentity($lease,$Path) -cne $CreatedIdentity) -or
           $lease.Length -lt 1 -or $lease.Length -gt $Limit -or (Get-FileHash -InputStream $lease).Hash.ToLowerInvariant() -cne $Expected){throw 'Approved file identity, hash or size does not match.'}
        $lease.Position=0
        $leases.Add($lease)
        $records.Add([pscustomobject]@{Path=$Path;Digest=$Expected;Limit=$Limit;Stream=$lease;Parent=$parent;Id=$parent.FileIdentity($lease,$Path)})
        $lease=$null
        return $Path
    }finally{if($lease){$lease.Dispose()}}
}
function New-RepairDirectory([string]$Path){
    $parent=Get-RepairParentFence $Path
    $created=$parent.CreateChild($Path,$aclBytes) # exact original FILE_CREATE handle
    try{
        Assert-RepairPath $Path $true
        if(-not $created.Matches()){throw 'Exact newly created native directory changed.'}
        $fences.Add($Path,$created);$created=$null
        $dirs.Add($Path)
    }finally{if($created){$created.Dispose()}}
}
function New-RepairStagingPath([string]$Relative){
    if($Relative -cnotmatch '\A(?:[a-zA-Z0-9._-]+/)*[a-zA-Z0-9._-]+\z' -or @($Relative.Split('/')|Where-Object {$_ -in @('.','..')}).Count){throw 'Invalid fixed staging relative path.'}
    $target=[IO.Path]::GetFullPath((Join-Path $stage $Relative))
    if(-not $target.StartsWith($stage+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Repair staging path escaped.'}
    $parent=[IO.Path]::GetDirectoryName($target)
    $pending=[Collections.Generic.List[string]]::new()
    for($d=$parent;-not $fences.ContainsKey($d);$d=[IO.Path]::GetDirectoryName($d)){
        if(-not $d -or -not $d.StartsWith($stage+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected unowned staging parent.'}
        $pending.Add($d)
    }
    for($i=$pending.Count-1;$i -ge 0;$i--){New-RepairDirectory $pending[$i]}
    if(-not $fences[$parent].Matches()){throw 'Staging parent changed.'}
    return $target
}
function Open-RepairNewWriter([string]$Target){
    $parent=Get-RepairParentFence $Target
    $writer=[IO.FileStream]::new($Target,'CreateNew','ReadWrite','Read')
    try{
        $id=$parent.FileIdentity($writer,$Target)
        $files.Add($Target)
        return [pscustomobject]@{Writer=$writer;Parent=$parent;Id=$id;Path=$Target}
    }catch{$writer.Dispose();throw}
}
function Finish-RepairNewWriter($New,[string]$Expected,[long]$Limit){
    $New.Writer.Flush($true)
    if($New.Parent.FileIdentity($New.Writer,$New.Path) -cne $New.Id){throw 'Exact new writer identity changed.'}
    # Retain a read bridge denying DELETE while transitioning from the
    # original read/write handle to an independent read-only/no-write lease.
    $bridge=[IO.FileStream]::new($New.Path,'Open','Read','ReadWrite')
    try{
        if($New.Parent.FileIdentity($bridge,$New.Path) -cne $New.Id){throw 'Exact bridge identity changed.'}
        $New.Writer.Dispose()
        return (Hold-RepairFile $New.Path $Expected $Limit $New.Id)
    }finally{$bridge.Dispose()}
}
function Copy-RepairBoundedBytes([IO.Stream]$InputStream,[IO.Stream]$OutputStream,[long]$Limit){
    if($Limit -lt 1 -or $Limit -gt 4MB){throw 'Unexpected repair download limit.'}
    $buffer=[byte[]]::new(8192);$written=[long]0
    while(($count=$InputStream.Read($buffer,0,$buffer.Length)) -gt 0){
        if($written+$count -gt $Limit){throw 'Approved download size limit exceeded.'}
        $OutputStream.Write($buffer,0,$count);$written+=$count
    }
    return $written
}
function Fetch-RepairFile([string]$Url,[string]$Relative,[string]$Expected,[long]$Limit){
    $target=New-RepairStagingPath $Relative
    $new=Open-RepairNewWriter $target
    $process=$null
    try{
        # Fixed HTTPS source/asset paths, no credentials, no curl config or
        # output pathname. Write stdout only to the already-held CreateNew file.
        if($Url -cnotmatch '\Ahttps://(?:raw\.githubusercontent\.com|github\.com)/fabjoncela/Cs-script/[a-zA-Z0-9._/-]+\z'){throw 'Unexpected fixed download URL.'}
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=Join-Path $env:WINDIR 'System32\curl.exe'
        $info.Arguments='--disable --fail --silent --show-error --location --max-redirs 3 --proto "=https" --proto-redir "=https" --connect-timeout 15 --max-time 180 --max-filesize '+$Limit+' --output - "'+$Url+'"'
        $info.UseShellExecute=$false;$info.RedirectStandardOutput=$true;$info.CreateNoWindow=$true
        $process=[Diagnostics.Process]::Start($info)
        if(-not $process){throw 'Exact download process unavailable.'}
        $written=Copy-RepairBoundedBytes $process.StandardOutput.BaseStream $new.Writer $Limit
        if(-not $process.WaitForExit(5000) -or $process.ExitCode -ne 0 -or $written -lt 1){throw 'Approved GitHub download failed.'}
        return (Finish-RepairNewWriter $new $Expected $Limit)
    }finally{
        if($process){try{if(-not $process.HasExited){$process.Kill();[void]$process.WaitForExit(5000)}}catch{};$process.Dispose()}
        $new.Writer.Dispose()
    }
}
function Assert-RepairClosure {
    if($files.Count -ne 18 -or $records.Count -ne 20){throw 'Unexpected exact repair closure size.'}
    foreach($fence in $fences.Values){if(-not $fence.Matches()){throw 'Exact native repair ancestry changed.'}}
    foreach($r in $records){
        if(-not $r.Parent.ExactFile($r.Stream,$r.Path) -or $r.Parent.FileIdentity($r.Stream,$r.Path) -cne $r.Id -or
           $r.Stream.Length -lt 1 -or $r.Stream.Length -gt $r.Limit){throw 'Exact held repair leaf changed.'}
        $r.Stream.Position=0
        if((Get-FileHash -InputStream $r.Stream).Hash.ToLowerInvariant() -cne $r.Digest){throw 'Exact held repair digest changed.'}
        $r.Stream.Position=0
    }
    foreach($dir in $dirs){
        $expected=@(@($dirs)+@($files)|Where-Object {[IO.Path]::GetDirectoryName($_) -ieq $dir}|Sort-Object)
        $actual=@(Get-ChildItem -LiteralPath $dir -Force|ForEach-Object {$_.FullName}|Sort-Object)
        if($expected.Count -ne $actual.Count -or ($expected.Count -gt 0 -and @(Compare-Object $expected $actual -CaseSensitive).Count)){throw 'Unexpected staging inventory.'}
    }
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
    $old=Get-RepairCoordinates $OriginalSetup;$new=Get-RepairCoordinates '2026.12.27.3'
    $operation=if($Restore){'Restore'}else{'Upgrade'}
    $question=if($Restore){'Restore the previous verified Cafe entry?'}else{'Upgrade the verified Cafe entry for safe last-working recovery?'}
    $choice=[Windows.Forms.MessageBox]::Show(($question+"`n`nOriginal setup: "+$old.Version+"`nRepair setup: "+$new.Version+"`nClose Cafe first. Your current runtime, shortcut, settings and credentials are kept."),'Managed Cafe repair',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($choice -ne [Windows.Forms.DialogResult]::Yes){Write-RepairPhase 'Declined';return}
    Write-RepairPhase 'ConsentAccepted'
    Initialize-RepairNativeFence
    # Keep independently pinned local verifier/root held. This does not trust their current bytes without checking.
    $ghPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
    $gh=Hold-RepairFile (Join-Path $managed 'github-core\trust\gh.exe') $ghPin 42445624
    $root=Hold-RepairFile (Join-Path $managed 'github-core\trust\trusted-root.jsonl') $rootPin 39441
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
    if((Get-AuthenticodeSignature -LiteralPath $gh).Status -ne 'Valid'){throw 'GitHub verifier Windows signature did not verify.'}
    Write-RepairPhase 'TrustVerified'
    $stage=[IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreRepair-'+[guid]::NewGuid().ToString('N'))))
    Assert-RepairPath ([IO.Path]::GetDirectoryName($stage)) $true
    if([IO.Directory]::Exists($stage)){throw 'Repair staging path already exists.'}
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true,$false)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($who.User,'FullControl','ContainerInherit, ObjectInherit','None','Allow'))
    $aclBytes=$acl.GetSecurityDescriptorBinaryForm();New-RepairDirectory $stage
    $raw='https://raw.githubusercontent.com/fabjoncela/Cs-script/66a2d5ee8e6fbfed61bae6178e26dae0fb999109'
    $pins=Get-RepairModulePins
    $windowsPins=Get-RepairWindowsModulePins
    foreach($name in $pins.Keys){
        $sourceFile=Fetch-RepairFile "$raw/$name" ('raw/'+$name) $pins[$name] 256KB
        $bytes=Convert-RepairPinnedWindowsModule ([IO.File]::ReadAllBytes($sourceFile)) $name
        $target=New-RepairStagingPath ('operator/'+$name)
        $newFile=Open-RepairNewWriter $target
        try{$newFile.Writer.Write($bytes,0,$bytes.Length);$null=Finish-RepairNewWriter $newFile $windowsPins[$name] 256KB}finally{$newFile.Writer.Dispose()}
    }
    # The exact reviewed Core verifier has one optional Home Starter leaf
    # probe. Deny late creation at that pathname with a held empty directory
    # (Test-Path -PathType Leaf stays false); no Home module is included.
    $optional=[IO.Path]::GetFullPath((Join-Path $stage 'operator/home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1'))
    New-RepairDirectory $optional
    Write-RepairPhase 'OperatorFilesVerified'
    $downloads='https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-core-setup-v'
    $oldArchive=Fetch-RepairFile ($downloads+$old.Version+'/cafe-core-setup.zip') 'old/cafe-core-setup.zip' $old.Archive 2MB
    $oldProof=Fetch-RepairFile ($downloads+$old.Version+'/core-setup-proof.jsonl') 'old/core-setup-proof.jsonl' $old.Proof 4MB
    $newArchive=Fetch-RepairFile ($downloads+$new.Version+'/cafe-core-setup.zip') 'new/cafe-core-setup.zip' $new.Archive 2MB
    $newProof=Fetch-RepairFile ($downloads+$new.Version+'/core-setup-proof.jsonl') 'new/core-setup-proof.jsonl' $new.Proof 4MB
    Write-RepairPhase 'SetupFilesVerified'
    $modulePath=Join-Path $stage 'operator/launcher/managed/CafeManagedCoreEntryMaintenance.psm1'
    Assert-RepairClosure
    $module=Import-Module -Name $modulePath -PassThru -ErrorAction Stop -DisableNameChecking
    if($module.Path -ine $modulePath.Replace('/','\')){throw 'Unexpected repair operator module path.'}
    Assert-RepairClosure
    Write-RepairPhase 'OperatorImported'
    $args=@{Operation=$operation;OldSetupArchivePath=$oldArchive;OldSetupProofPath=$oldProof;OldSetupVersion=$old.Version;OldSetupSourceSha=$old.Source;IndependentOldSetupSha256=$old.Archive;
        NewSetupArchivePath=$newArchive;NewSetupProofPath=$newProof;NewSetupVersion=$new.Version;NewSetupSourceSha=$new.Source;IndependentNewSetupSha256=$new.Archive;
        EnrollmentVersion=$old.Version;EnrollmentSourceSha=$old.Source;MinimumVersion='2026.12.19.14';VerifierPath=$gh;TrustedRootPath=$root;IndependentVerifierSha256=$ghPin;IndependentRootSha256=$rootPin;ExplicitConsent=$true;Confirm=$false}
    Assert-RepairClosure
    $result=& $module {param($approved) Invoke-CafeVerifiedCoreEntryMaintenance @approved} $args
    Assert-RepairClosure
    $knownResult=if($result -is [string] -and $result -cin @('CoreEntryUpgraded','PreviousEntryRestored','AlreadyCoreEntryUpgraded','AlreadyPreviousEntryRestored','ExistingEntryNotVerified','DeferredBusy','EntryMaintenanceNotVerified','RecoveryRequired','ActiveCoreNotVerified','SameEntry','NotAuthorized','NewEntryMaintenanceCapabilityMissing','SetupVersionNotNewer')){$result}else{'UnrecognizedResult'}
    Write-RepairPhase ('TransactionReturned '+$knownResult)
    switch -CaseSensitive ($result){
        'CoreEntryUpgraded' {Show-RepairMessage 'The verified Cafe entry is ready. Open your existing Cafe shortcut.'}
        'PreviousEntryRestored' {Show-RepairMessage 'The previous verified Cafe entry was restored. Open your existing Cafe shortcut.'}
        'AlreadyCoreEntryUpgraded' {Show-RepairMessage 'The verified Cafe entry is already current. Open your existing Cafe shortcut.'}
        'AlreadyPreviousEntryRestored' {Show-RepairMessage 'The previous verified Cafe entry is already restored.'}
        'ExistingEntryNotVerified' {Show-RepairMessage 'This PC does not match the selected original setup. No repair was applied. Ask the owner for the exact verified enrollment repair.'}
        'DeferredBusy' {Show-RepairMessage 'Cafe or CS2 is busy. Close them normally before trying repair again.'}
        default {Show-RepairMessage ('Cafe repair did not finish: '+$knownResult+'. Do not install a different copy. Use the approved recovery instructions.')}
    }
}catch{Write-RepairPhase 'Failed';Show-RepairMessage 'Cafe repair could not finish safely. Do not run another copy; use the approved recovery instructions.'}finally{
    if($module){Remove-Module $module -ErrorAction SilentlyContinue}
    foreach($lease in $leases){$lease.Dispose()}
    foreach($fence in $fences.Values){$fence.Dispose()}
    # Deliberately retain bounded public-only scratch; never delete by a
    # pathname after releasing native identity fences.
    $who.Dispose()
}
