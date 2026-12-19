#Requires -Version 5.1
# The independently authenticated Home installer composes this route with SignIn.
# No shortcut, COM object or native file handle is opened on import.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru


function Get-CafeHomeDesktopProofPath($Policy) {
    return Join-Path $Policy.Root 'setup-desktop-link.bin'
}

function Get-CafeHomeDesktopProofEntropy($Policy) {
    return ,([Text.Encoding]::UTF8.GetBytes('CafeLauncher.Home.Desktop.Route.1|'+$Policy.Link+'|'+$Policy.Target+'|'+$Policy.ControllerSha256))
}

function Read-CafeHomeDesktopLinkProof($Policy) {
    $proof=Get-CafeHomeDesktopProofPath $Policy
    Assert-CafeHomeDesktopRoutePath $proof -MayBeMissing
    $handle=$null
    try{
        $handle=[IO.FileStream]::new($proof,'Open','Read','Read')
        if($handle.Length -lt 16 -or $handle.Length -gt 65536){throw 'Invalid Desktop shortcut proof.'}
        $reader=[IO.BinaryReader]::new($handle)
        try{$protected=$reader.ReadBytes([int]$handle.Length)}finally{$reader.Dispose()}
        Add-Type -AssemblyName System.Security
        $bytes=[Security.Cryptography.ProtectedData]::Unprotect($protected,
            (Get-CafeHomeDesktopProofEntropy $Policy),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        if($bytes.Length -lt 76 -or $bytes.Length -gt 32768){throw 'Invalid approved Desktop shortcut.'}
        return ,$bytes
    }catch [IO.FileNotFoundException]{return $null}
    finally{if($handle){$handle.Dispose()}}
}

function New-CafeHomeDesktopLinkProof($Policy) {
    $existing=Read-CafeHomeDesktopLinkProof $Policy
    if($null -ne $existing){return ,$existing}
    $root=$Policy.Root
    Assert-CafeHomeDesktopRoutePath $root -Directory
    $proof=Get-CafeHomeDesktopProofPath $Policy
    $token=[guid]::NewGuid().ToString('N')
    $desktop=[IO.Path]::GetDirectoryName($Policy.Link)
    Assert-CafeHomeDesktopRoutePath $desktop -Directory
    $stage=Join-Path $root ('.setup-desktop-'+$token+'.lnk')
    $proofStage=Join-Path $root ('.setup-desktop-'+$token+'.tmp')
    try{
        Initialize-CafeDesktopNativeApi
        [CafeLauncher.ManagedHome.DesktopLinkFile]::Save($stage,$Policy.Link,$Policy.Target)
        if(-not [CafeLauncher.ManagedHome.DesktopLinkFile]::Matches($stage,$Policy.Target)){
            throw 'Windows did not return the exact Home Desktop route.'
        }
        $snapshot=Read-CafeHomeDesktopShortcut $stage
        if(-not $snapshot){throw 'Could not read the generated Home Desktop route.'}
        $bytes=[Convert]::FromBase64String($snapshot)
        Add-Type -AssemblyName System.Security
        $protected=[Security.Cryptography.ProtectedData]::Protect($bytes,
            (Get-CafeHomeDesktopProofEntropy $Policy),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $file=[IO.FileStream]::new($proofStage,'CreateNew','Write','None')
        try{$file.Write($protected,0,$protected.Length);$file.Flush($true)}finally{$file.Dispose()}
        [IO.File]::Move($proofStage,$proof)
        return ,$bytes
    }finally{
        foreach($temp in @($stage,$proofStage)){try{[IO.File]::Delete($temp)}catch{}}
    }
}

function Assert-CafeHomeDesktopRoutePath([string]$Path,[switch]$Directory,[switch]$MayBeMissing) {
    & $script:Core {
        param($path,$directory,$mayBeMissing)
        Assert-CafeManagedPath (Get-CafeManagedLocalPath $path) -Directory:$directory -MayBeMissing:$mayBeMissing
    } $Path $Directory.IsPresent $MayBeMissing.IsPresent
}

function Read-CafeHomeDesktopShortcut([string]$Path) {
    Assert-CafeHomeDesktopRoutePath $Path -MayBeMissing
    $file=$null
    try{
        $file=[IO.FileStream]::new($Path,'Open','Read','Read')
        if($file.Length -lt 1 -or $file.Length -gt 65536){throw 'Existing Desktop shortcut needs review.'}
        $reader=[IO.BinaryReader]::new($file)
        try{$bytes=$reader.ReadBytes([int]$file.Length)}finally{$reader.Dispose()}
        return [Convert]::ToBase64String($bytes)
    }catch [IO.FileNotFoundException]{return $null}
    finally{if($file){$file.Dispose()}}
}

function Open-CafeVerifiedHomeDesktopController($Policy) {
    Assert-CafeHomeDesktopRoutePath $Policy.Target
    $file=[IO.FileStream]::new($Policy.Target,'Open','Read','Read')
    try{
        if($file.Length -lt 1 -or $file.Length -gt 32MB){throw 'Invalid installed Home controller.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $Policy.ControllerSha256){throw 'Home Desktop controller is not independently authenticated.'}
        $complete=$file;$file=$null
        return $complete
    }finally{if($file){$file.Dispose()}}
}

function Publish-CafeHomeDesktopShortcut([string]$Path,[byte[]]$Bytes) {
    $parent=[IO.Path]::GetDirectoryName($Path)
    Assert-CafeHomeDesktopRoutePath $parent -Directory
    $stage=Join-Path $parent ('.CafeShortcut-'+[guid]::NewGuid().ToString('N')+'.tmp')
    $created=$false
    try{
        $file=[IO.FileStream]::new($stage,'CreateNew','Write','None')
        $created=$true
        try{$file.Write($Bytes,0,$Bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
        # Same-directory move is create-only; a concurrent link is never replaced.
        [IO.File]::Move($stage,$Path)
        $created=$false
        return $true
    }finally{if($created){try{[IO.File]::Delete($stage)}catch{}}}
}

function Initialize-CafeDesktopNativeApi {
    if(-not ('CafeLauncher.ManagedHome.DesktopLinkFile' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace CafeLauncher.ManagedHome
{
    public static class DesktopLinkFile
    {
        [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IShellLinkW
        {
            void GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int max, IntPtr findData, uint flags);
            void GetIDList(out IntPtr list);
            void SetIDList(IntPtr list);
            void GetDescription([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder name, int max);
            void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string description);
            void GetWorkingDirectory([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int max);
            void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string path);
            void GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder arguments, int max);
            void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string arguments);
            void GetHotkey(out short key);
            void SetHotkey(short key);
            void GetShowCmd(out int command);
            void SetShowCmd(int command);
            void GetIconLocation([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int max, out int index);
            void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string path, int index);
            void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string path, uint reserved);
            void Resolve(IntPtr window, uint flags);
            void SetPath([MarshalAs(UnmanagedType.LPWStr)] string path);
        }
        private const string Arguments = "--home-desktop";
        private const string Description = "Cafe managed Home launcher";
        private static object NewShellLink()
        {
            return Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046")));
        }

        public static void Save(string path, string finalPath, string target)
        {
            object obj = NewShellLink();
            try
            {
                IShellLinkW link = (IShellLinkW)obj;
                link.SetPath(target);
                link.SetWorkingDirectory(Path.GetDirectoryName(target));
                link.SetArguments(Arguments);
                link.SetDescription(Description);
                link.SetShowCmd(1);
                link.SetRelativePath(finalPath, 0);
                ((IPersistFile)obj).Save(path, true);
            }
            finally { Marshal.ReleaseComObject(obj); }
        }

        public static bool Matches(string path, string target)
        {
            object obj = NewShellLink();
            try
            {
                ((IPersistFile)obj).Load(path, 0);
                IShellLinkW link = (IShellLinkW)obj;
                StringBuilder p = new StringBuilder(1024);
                StringBuilder a = new StringBuilder(1024);
                StringBuilder d = new StringBuilder(1024);
                StringBuilder w = new StringBuilder(1024);
                short key;
                int show;
                link.GetPath(p, p.Capacity, IntPtr.Zero, 4);
                link.GetArguments(a, a.Capacity);
                link.GetDescription(d, d.Capacity);
                link.GetWorkingDirectory(w, w.Capacity);
                link.GetHotkey(out key);
                link.GetShowCmd(out show);
                return key == 0 && show == 1 &&
                    String.Equals(p.ToString(), target, StringComparison.OrdinalIgnoreCase) &&
                    String.Equals(w.ToString(), Path.GetDirectoryName(target), StringComparison.OrdinalIgnoreCase) &&
                    a.ToString() == Arguments && d.ToString() == Description;
            }
            finally { Marshal.ReleaseComObject(obj); }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct FileInfoByHandle
        {
            public uint Attributes;
            public uint CreatedLow, CreatedHigh, AccessedLow, AccessedHigh, WrittenLow, WrittenHigh;
            public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFileW(string path, uint access, uint share,
            IntPtr security, uint disposition, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle file, out FileInfoByHandle info);
        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetFileInformationByHandle(SafeFileHandle file, int fileInfoClass,
            ref byte disposition, uint size);

        public static bool DeleteExact(string path, byte[] expected)
        {
            const uint GenericRead = 0x80000000;
            const uint Delete = 0x00010000;
            const uint ShareRead = 1, OpenExisting = 3, OpenReparsePoint = 0x00200000;
            using (SafeFileHandle handle = CreateFileW(path, GenericRead | Delete, ShareRead,
                IntPtr.Zero, OpenExisting, OpenReparsePoint, IntPtr.Zero))
            {
                FileInfoByHandle info;
                if (handle.IsInvalid || !GetFileInformationByHandle(handle, out info) ||
                    (info.Attributes & 0x410) != 0 || info.Links != 1 ||
                    info.SizeHigh != 0 || info.SizeLow != expected.Length)
                    return false;
                using (FileStream stream = new FileStream(handle, FileAccess.Read))
                {
                    for (int n = 0; n < expected.Length; n++)
                        if (stream.ReadByte() != expected[n]) return false;
                    if (stream.ReadByte() != -1) return false;
                    // Mark this exact guarded file for deletion, never delete by name.
                    byte disposition = 1;
                    return SetFileInformationByHandle(handle, 4, ref disposition, 1);
                }
            }
        }
    }
}
'@
    }
}

function Remove-CafeExactHomeDesktopShortcut([string]$Path,[byte[]]$Bytes) {
    Assert-CafeHomeDesktopRoutePath $Path
    Initialize-CafeDesktopNativeApi
    return [CafeLauncher.ManagedHome.DesktopLinkFile]::DeleteExact($Path,$Bytes)
}

function Invoke-CafeHomeDesktopShortcutOperation($Policy,[string]$Mode,$Expected,$Replacement) {
    if($Mode -ceq 'Read'){return Read-CafeHomeDesktopShortcut $Policy.Link}
    if($Mode -ceq 'Plan'){
        if($null -ne $Expected -or $null -ne (Read-CafeHomeDesktopShortcut $Policy.Link)){
            throw 'A Desktop shortcut named Cafe.lnk already exists; it was left unchanged.'
        }
        $controller=Open-CafeVerifiedHomeDesktopController $Policy
        try{return [Convert]::ToBase64String((New-CafeHomeDesktopLinkProof $Policy))}
        finally{$controller.Dispose()}
    }
    try{
        $bytes=Read-CafeHomeDesktopLinkProof $Policy
        if($null -eq $bytes){return $false}
        $snapshot=[Convert]::ToBase64String($bytes)
        if($null -eq $Expected -and $Replacement -ceq $snapshot){
            $controller=Open-CafeVerifiedHomeDesktopController $Policy
            try{return Publish-CafeHomeDesktopShortcut $Policy.Link $bytes}finally{$controller.Dispose()}
        }
        if($Expected -ceq $snapshot -and $null -eq $Replacement){
            # Recover even if the new controller has been lost. The exact
            # locally authenticated link bytes and held file handle authorize removal.
            return Remove-CafeExactHomeDesktopShortcut $Policy.Link $bytes
        }
        return $false
    }catch{return $false}
}

function Invoke-CafeCurrentUserHomeDesktopRoute($Policy,[string]$Mode,$Expected,$Replacement) {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){
        throw 'Test or unattended launch cannot access the real Home Desktop.'
    }
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $principal=[Security.Principal.WindowsPrincipal]::new($identity)
        if($self.SessionId -eq 0 -or $identity.IsSystem -or $identity.User.Value -cne $Policy.OwnerSid -or
           $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'The Home Desktop route requires the non-elevated paired Windows account.'
        }
    }finally{$self.Dispose();$identity.Dispose()}
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    if(-not $desktop -or (Join-Path $desktop 'Cafe.lnk') -ine $Policy.Link){throw 'Windows Desktop folder changed.'}
    return Invoke-CafeHomeDesktopShortcutOperation $Policy $Mode $Expected $Replacement
}

function New-CafeManagedHomeDesktopShortcutRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    if(-not $ExplicitConsent){throw 'Explicit Home migration consent is required.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    if(-not $local -or $local -ine $env:LOCALAPPDATA -or -not $desktop){throw 'Invalid local Windows profile.'}
    $root=Join-Path $local 'CafeLauncher\Managed'
    $policy=@{OwnerSid=$PairedUserSid;Link=(Join-Path $desktop 'Cafe.lnk');Root=$root
        Target=(Join-Path $root 'entry\CafeManagedUpdateHost.exe');ControllerSha256=$AuthenticatedControllerSha256}
    $invoke=$ExecutionContext.InvokeCommand.GetCommand('Invoke-CafeCurrentUserHomeDesktopRoute',[Management.Automation.CommandTypes]::Function)
    return @{
        ReadRoute={param($name) if($name -cne 'Desktop'){throw 'Not the Desktop route.'}; & $invoke $policy Read}.GetNewClosure()
        PlanRoute={param($name,$before) if($name -cne 'Desktop'){throw 'Not the Desktop route.'}; & $invoke $policy Plan $before}.GetNewClosure()
        CompareAndSetRoute={param($name,$expected,$replacement) if($name -cne 'Desktop'){return $false}; & $invoke $policy Change $expected $replacement}.GetNewClosure()
    }
}

Export-ModuleMember -Function New-CafeManagedHomeDesktopShortcutRoute
