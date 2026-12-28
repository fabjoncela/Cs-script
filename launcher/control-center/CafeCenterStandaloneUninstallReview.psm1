#Requires -Version 5.1
# Disarmed native TEMP/HKCU review only. No installed-app registration or live
# shortcut removal. Production needs an independently attested removal helper.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-UninstallReviewContext([string]$Root){
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if([IO.Path]::GetFullPath($Root) -cne $Root -or [IO.Path]::GetDirectoryName($Root) -ine $temp -or
       [IO.Path]::GetFileName($Root) -cnotmatch '\ACafeCenterUninstallReview-([a-f0-9]{32})\z'){throw 'Use an isolated uninstall review root.'}
    $name=[IO.Path]::GetFileName($Root)
    $profile=Join-Path $Root 'profile';$programs=Join-Path $Root 'Programs';$center=Join-Path $profile 'ControlCenter'
    foreach($p in @($Root,$profile,$programs,$center)){& $script:Install {param($x) Assert-CenterInstallPath $x $true} $p}
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{$owner=$id.User.Value}finally{$id.Dispose()}
    if($owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){throw 'Expected a disposable personal user.'}
    return @{Root=$Root;Profile=$profile;Programs=$programs;Center=$center;Owner=$owner
        Link=(Join-Path $programs 'Cafe Control Center.lnk');Helper=(Join-Path $center 'StandaloneUninstallReview.ps1')
        Journal=(Join-Path $center 'standalone-uninstall-review.v1');Gate=(Join-Path $center 'install.lock')
        RegistryParent=('Software\'+$name);RegistryLeaf='CafeLauncherControlCenter'
        Entropy=$script:Utf8.GetBytes('CafeCenterStandaloneUninstallReview-v1|'+$Root.ToUpperInvariant()+'|'+$owner)}
}
function Get-UninstallReviewHash([byte[]]$Bytes){& $script:Install {param($b) Get-CenterInstallDigest $b} $Bytes}
function Read-UninstallReviewBytes([IO.FileStream]$File,[int]$Max){
    if($File.Length -lt 1 -or $File.Length -gt $Max){throw 'Invalid review file length.'}
    $b=[byte[]]::new([int]$File.Length)
    for($i=0;$i -lt $b.Length;$i+=$n){$n=$File.Read($b,$i,$b.Length-$i);if($n -lt 1){throw 'Truncated review file.'}}
    if($File.ReadByte() -ne -1){throw 'Changed review file.'}
    return ,$b
}
function Get-UninstallReviewFileHash([string]$Path,[int]$Max){
    & $script:Install {param($x) Assert-CenterInstallPath $x $false} $Path
    $file=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{return Get-UninstallReviewHash (Read-UninstallReviewBytes $file $Max)}finally{$file.Dispose()}
}
function Test-UninstallReviewPending($C){
    # Unknown independent authorities are deliberately not interpreted here.
    # Even a valid committed independent selection requires its own adapter.
    foreach($leaf in @('independent-selection.v1','independent-enrollment.v1','independent-launch.pending','independent-enrollment.pending.v1')){
        if(& $script:Install {param($x) Test-CenterInstallExists $x} (Join-Path $C.Center $leaf)){return $true}
    }
    if(& $script:Install {param($x) Test-CenterInstallExists $x} (Join-Path $C.Root 'selection-review.v1')){return $true}
    foreach($f in [IO.Directory]::EnumerateFileSystemEntries($C.Programs,'.CafeCenter-*.lnk')){return $true}
    return $false
}
function Read-UninstallReviewJournal($C){
    $exists=& $script:Install {param($x) Test-CenterInstallExists $x} $C.Journal
    if(-not $exists){return}
    & $script:Install {param($x) Assert-CenterInstallPath $x $false} $C.Journal
    $f=[IO.FileStream]::new($C.Journal,'Open','Read','Read')
    try{$sealed=Read-UninstallReviewBytes $f 256KB}finally{$f.Dispose()}
    Add-Type -AssemblyName System.Security
    $raw=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$C.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $r=ConvertFrom-Json -InputObject ($script:Utf8.GetString($raw))
    $names=@('schema','scope','owner','version','companion','helper','shortcut','linkBytes','registration','phase')
    $actual=@($r.PSObject.Properties.Name)
    if($actual.Count -ne $names.Count -or @($actual|Where-Object{$_ -cnotin $names}).Count -or
       $r.schema -isnot [int] -or $r.schema -ne 1 -or $r.scope -cne 'StandaloneUninstallReview' -or $r.owner -cne $C.Owner -or
       $r.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $r.companion -cnotmatch '\A[a-f0-9]{64}\z' -or $r.helper -cnotmatch '\A[a-f0-9]{64}\z' -or
       $r.shortcut -cnotmatch '\A[a-f0-9]{64}\z' -or $r.registration -cnotmatch '\A[a-f0-9]{32}\z' -or $r.phase -cnotin @('Registering','Registered','Removing','Removed')){throw 'Invalid uninstall review receipt.'}
    $link=[Convert]::FromBase64String($r.linkBytes)
    if($link.Length -lt 1 -or $link.Length -gt 64KB -or (Get-UninstallReviewHash $link) -cne $r.shortcut){throw 'Invalid retained link receipt.'}
    return $r
}
function Write-UninstallReviewJournal($C,$Record){
    Add-Type -AssemblyName System.Security
    $raw=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Record -Depth 4 -Compress))
    $sealed=[Security.Cryptography.ProtectedData]::Protect($raw,$C.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $scratch=Join-Path $C.Center ('.uninstall-review-'+[guid]::NewGuid().ToString('N')+'.tmp')
    try{
        $f=[IO.FileStream]::new($scratch,'CreateNew','Write','None')
        try{$f.Write($sealed,0,$sealed.Length);$f.Flush($true)}finally{$f.Dispose()}
        & $script:Install {param($x) Assert-CenterInstallPath $x $false -AllowMissing} $C.Journal
        if([IO.File]::Exists($C.Journal)){[IO.File]::Replace($scratch,$C.Journal,[NullString]::Value)}else{[IO.File]::Move($scratch,$C.Journal)}
    }finally{if([IO.File]::Exists($scratch)){[IO.File]::Delete($scratch)}}
}
function Get-UninstallReviewValues($C,$R){
    # Future per-user Installed Apps view uses these closed values. Fixture
    # key is intentionally under Software\CafeCenterUninstallReview-<guid>.
    $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $args=& $script:Install {param($p,$h) New-CenterShortcutArguments $p $h} $C.Helper $R.helper
    return [ordered]@{DisplayName='Cafe Control Center';DisplayVersion=[string]$R.version;Publisher='CafeLauncher'
        InstallLocation=$C.Center;UninstallString=('"'+$powershell+'" '+$args);NoModify=[int]1;NoRepair=[int]1;CafeStandaloneReceipt=[string]$R.registration}
}
function Get-UninstallReviewRegistryState($Parent,$C,$R){
    if(-not $Parent){return 'Absent'}
    $key=$Parent.OpenSubKey($C.RegistryLeaf,$false)
    if(-not $key){return 'Absent'}
    try{
        $expected=Get-UninstallReviewValues $C $R
        $names=@($key.GetValueNames())
        if($key.SubKeyCount -ne 0 -or $names.Count -ne $expected.Count -or @($names|Where-Object{$_ -cnotin $expected.Keys}).Count){return 'Foreign'}
        foreach($n in $expected.Keys){
            $kind=if($expected[$n] -is [int]){[Microsoft.Win32.RegistryValueKind]::DWord}else{[Microsoft.Win32.RegistryValueKind]::String}
            if($key.GetValueKind($n) -ne $kind -or $key.GetValue($n,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) -cne $expected[$n]){return 'Foreign'}
        }
        return 'Exact'
    }finally{$key.Dispose()}
}
function Open-UninstallReviewSelection($C,[string]$Digest){
    # Reuse the existing fixed native selection/shortcut verifier. Override
    # the compile-time digest only inside the isolated fixture module scope.
    return & $script:Install {
        param($r,$p,$pin)
        $prior=$script:ExpectedCompanion
        try{$script:ExpectedCompanion=$pin;return Open-CenterBindingSelection $r $p}
        finally{$script:ExpectedCompanion=$prior}
    } $C.Profile $C.Programs $Digest
}
function Test-UninstallReviewCompanion($C,$R){
    try{
        $slot=& $script:Install {param($d,$h) Get-CenterVersionTarget $d $h} $C.Center $R.companion
        & $script:Install {param($x) Assert-CenterInstallPath $x $false -AllowMissing} $slot
        $p=if(& $script:Install {param($x) Test-CenterInstallExists $x} $slot){$slot}else{Join-Path $C.Center 'CafeControlCenter.ps1'}
        return ((Get-UninstallReviewFileHash $p 128KB) -ceq $R.companion -and (Get-UninstallReviewFileHash $C.Helper 128KB) -ceq $R.helper)
    }catch{return $false}
}
function Initialize-UninstallReviewNative{
    if('CafeLauncher.CenterUninstallReview.Native' -as [type]){return}
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
using Microsoft.Win32;
namespace CafeLauncher.CenterUninstallReview {
 public static class Native {
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  private static extern SafeFileHandle CreateFile(string name,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)]
  private static extern bool SetFileInformationByHandle(SafeFileHandle file, int informationClass, ref byte value, uint size);
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode)]
  private static extern int RegCreateKeyEx(SafeRegistryHandle key,string name,int reserved,string cls,int options,int access,IntPtr security,out SafeRegistryHandle result,out int disposition);
  public static RegistryKey CreateNewRegistryLeaf(RegistryKey parent,string name) {
   SafeRegistryHandle result;
   int disposition;
   int code=RegCreateKeyEx(parent.Handle,name,0,null,0,0x2011F,IntPtr.Zero,out result,out disposition);
   if(code!=0 || result==null || result.IsInvalid) {
    if(result!=null) result.Dispose();
    return null;
   }
   if(disposition!=1) { result.Dispose(); return null; }
   return RegistryKey.FromHandle(result,RegistryView.Registry64);
  }
  public static SafeFileHandle OpenDeleteRead(string path) {
   return CreateFile(path,0x80010000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero);
  }
  public static bool MarkDelete(SafeFileHandle file) {
   byte disposition=1;
   return SetFileInformationByHandle(file,4,ref disposition,1);
  }
 }
}
'@
}
function Remove-UninstallReviewExactLink($C,$R){
    # DELETE access is acquired on the exact file handle, and deletion uses
    # that handle, not a later pathname lookup. Preserve all slot/base bytes.
    & $script:Install {param($x) Assert-CenterInstallPath $x $false} $C.Link
    Initialize-UninstallReviewNative
    $handle=[CafeLauncher.CenterUninstallReview.Native]::OpenDeleteRead($C.Link)
    if($handle.IsInvalid){$handle.Dispose();return $false}
    try{
        $file=[IO.FileStream]::new($handle,[IO.FileAccess]::Read)
        try{
            if((Get-UninstallReviewHash (Read-UninstallReviewBytes $file 64KB)) -cne $R.shortcut){return $false}
            & $script:Install {param($x) Assert-CenterInstallPath $x $false} $C.Link
            return [CafeLauncher.CenterUninstallReview.Native]::MarkDelete($handle)
        }finally{$file.Dispose()}
    }finally{$handle.Dispose()}
}
function Invoke-UninstallReview([string]$Root,[ValidateSet('Register','Remove')][string]$Action,
    [string]$Version='', [string]$Digest='', [string]$HelperDigest=''){
    $c=Get-UninstallReviewContext $Root
    $gate=$null;$registry=$null;$parent=$null;$selection=$null
    try{
        & $script:Install {param($x) Assert-CenterInstallPath $x $false} $c.Gate
        try{$gate=[IO.FileStream]::new($c.Gate,'Open','ReadWrite','None')}catch [IO.IOException]{return 'DeferredBusy'}
        if(Test-UninstallReviewPending $c){return 'RecoveryRequired'}
        $r=Read-UninstallReviewJournal $c
        $registry=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser,[Microsoft.Win32.RegistryView]::Registry64)
        $parent=$registry.OpenSubKey($c.RegistryParent,$true)
        if($Action -ceq 'Register'){
            if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $Digest -cnotmatch '\A[a-f0-9]{64}\z' -or $HelperDigest -cnotmatch '\A[a-f0-9]{64}\z'){return 'ProofRequired'}
            if($r -and ($r.phase -cnotin @('Registering','Registered') -or $r.version -cne $Version -or $r.companion -cne $Digest -or $r.helper -cne $HelperDigest)){return 'RecoveryRequired'}
            if((Get-UninstallReviewFileHash $c.Helper 128KB) -cne $HelperDigest){return 'ProofRequired'}
            $selection=Open-UninstallReviewSelection $c $Digest
            $linkBytes=Read-UninstallReviewBytes $selection.LinkHeld 64KB
            $linkHash=Get-UninstallReviewHash $linkBytes
            if(-not $r){
                $r=[pscustomobject][ordered]@{schema=1;scope='StandaloneUninstallReview';owner=$c.Owner;version=$Version;companion=$Digest;helper=$HelperDigest;shortcut=$linkHash;linkBytes=[Convert]::ToBase64String($linkBytes);registration=[guid]::NewGuid().ToString('N');phase='Registering'}
                # A pre-existing key, even apparently correct, is not owned.
                if((Get-UninstallReviewRegistryState $parent $c $r) -cne 'Absent'){return 'RegistryConflict'}
                Write-UninstallReviewJournal $c $r
            }elseif($r.shortcut -cne $linkHash){return 'RecoveryRequired'}
            $state=Get-UninstallReviewRegistryState $parent $c $r
            if($state -ceq 'Foreign'){return 'RegistryConflict'}
            if($state -ceq 'Absent'){
                if($r.phase -cne 'Registering'){return 'RecoveryRequired'}
                if(-not $parent){$parent=$registry.CreateSubKey($c.RegistryParent)}
                Initialize-UninstallReviewNative
                $key=[CafeLauncher.CenterUninstallReview.Native]::CreateNewRegistryLeaf($parent,$c.RegistryLeaf)
                if(-not $key){return 'RegistryConflict'}
                try{
                    $values=Get-UninstallReviewValues $c $r
                    foreach($n in $values.Keys){
                        $kind=if($values[$n] -is [int]){[Microsoft.Win32.RegistryValueKind]::DWord}else{[Microsoft.Win32.RegistryValueKind]::String}
                        $key.SetValue($n,$values[$n],$kind)
                    }
                    $key.Flush()
                }finally{$key.Dispose()}
            }
            if((Get-UninstallReviewRegistryState $parent $c $r) -cne 'Exact'){return 'RecoveryRequired'}
            if($r.phase -ceq 'Registered'){return 'AlreadyRegistered'}
            $r.phase='Registered';Write-UninstallReviewJournal $c $r
            return 'RegisteredReview'
        }
        if(-not $r -or $r.phase -ceq 'Registering'){return 'RecoveryRequired'}
        if(-not(Test-UninstallReviewCompanion $c $r)){return 'ProofRequired'}
        $state=Get-UninstallReviewRegistryState $parent $c $r
        if($state -ceq 'Foreign'){return 'RegistryConflict'}
        $linkExists=& $script:Install {param($x) Test-CenterInstallExists $x} $c.Link
        if($linkExists -and (Get-UninstallReviewFileHash $c.Link 64KB) -cne $r.shortcut){return 'ShortcutConflict'}
        if($r.phase -ceq 'Removed'){if($state -ceq 'Absent' -and -not $linkExists){return 'AlreadyRemoved'};return 'RecoveryRequired'}
        if($r.phase -ceq 'Registered'){
            if($state -cne 'Exact' -or -not $linkExists){return 'RecoveryRequired'}
            $r.phase='Removing';Write-UninstallReviewJournal $c $r
        }
        if($linkExists){
            if($state -cne 'Exact' -or -not (Remove-UninstallReviewExactLink $c $r)){return 'RecoveryRequired'}
        }
        if(& $script:Install {param($x) Test-CenterInstallExists $x} $c.Link){return 'RecoveryRequired'}
        $state=Get-UninstallReviewRegistryState $parent $c $r
        if($state -ceq 'Foreign'){return 'RegistryConflict'}
        if($state -ceq 'Exact'){$parent.DeleteSubKey($c.RegistryLeaf,$false);$parent.Flush()}
        if((Get-UninstallReviewRegistryState $parent $c $r) -cne 'Absent'){return 'RecoveryRequired'}
        $r.phase='Removed';Write-UninstallReviewJournal $c $r
        return 'RemovedReview'
    }catch{return 'RecoveryRequired'}
    finally{
        if($selection){$selection.Held.Dispose();$selection.LinkHeld.Dispose()}
        if($parent){$parent.Dispose()};if($registry){$registry.Dispose()};if($gate){$gate.Dispose()}
    }
}
Export-ModuleMember -Function @()
