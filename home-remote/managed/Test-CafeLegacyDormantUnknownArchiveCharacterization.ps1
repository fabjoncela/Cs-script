#Requires -Version 5.1
# Inert Windows filesystem characterization only. No input coordinates,
# user files, actual Starter, registry, tasks, process control or authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($args.Count){throw 'No caller input accepted.'}
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class CafeUnknownArchiveCharacterization {
    private const uint DirectoryAttribute=0x10, ReparseAttribute=0x400;
    private const uint ReadAttributes=0x80, DeleteAccess=0x10000;
    private const uint ShareRead=1, ShareWrite=2, ShareDelete=4;
    private const uint OpenExisting=3, BackupSemantics=0x02000000, OpenReparsePoint=0x00200000;
    private static readonly string[] Leaves={"pending.fixture", "slots\\sample\\manifest.fixture", "slots\\sample\\package.fixture", "slots\\sample\\proof.fixture", "slots\\sample\\broker.fixture", "slots\\sample\\accepted.fixture"};

    [StructLayout(LayoutKind.Sequential)]
    private struct FileInfoNative {
        internal uint Attributes;
        internal System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
        internal uint Volume, SizeHigh, SizeLow, LinkCount, IndexHigh, IndexLow;
    }
    // FileRenameInfo, not FileRenameInfoEx: zero ReplaceIfExists, NULL root,
    // full fixed destination, counted UTF-16 bytes. Layout derives from CLR ABI.
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    private struct RenameHead { internal uint ReplaceIfExists; internal IntPtr Root; internal uint Length; internal char First; }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
    [DllImport("kernel32.dll",SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetFileInformationByHandle(SafeFileHandle file,out FileInfoNative info);
    [DllImport("kernel32.dll",SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetFileInformationByHandle(SafeFileHandle file,int kind,IntPtr info,uint size);

    private static FileInfoNative Observe(SafeFileHandle file,bool directory) {
        FileInfoNative info;
        if(file==null || file.IsInvalid || !GetFileInformationByHandle(file,out info) ||
           (info.Attributes & ReparseAttribute)!=0 || ((info.Attributes & DirectoryAttribute)!=0)!=directory ||
           (!directory && info.LinkCount!=1)) throw new IOException("Fixture identity refused.");
        return info;
    }
    private static bool Same(FileInfoNative a,FileInfoNative b) {
        return a.Volume==b.Volume && a.IndexHigh==b.IndexHigh && a.IndexLow==b.IndexLow;
    }
    private static void SafeDirectory(string path) {
        if(Path.GetFullPath(path)!=path || new DriveInfo(Path.GetPathRoot(path)).DriveType!=DriveType.Fixed)
            throw new IOException("Unsafe fixture path.");
        for(string p=path;p!=null;p=Path.GetDirectoryName(p)) {
            var a=File.GetAttributes(p);
            if((a & FileAttributes.ReparsePoint)!=0 || (a & FileAttributes.Directory)==0)throw new IOException("Unsafe fixture directory.");
        }
    }
    private static SafeFileHandle HoldDirectory(string path,bool rename) {
        SafeDirectory(path);
        var h=CreateFile(path,ReadAttributes|(rename?DeleteAccess:0),ShareRead|ShareWrite|ShareDelete,IntPtr.Zero,OpenExisting,BackupSemantics|OpenReparsePoint,IntPtr.Zero);
        try{Observe(h,true);return h;}catch{h.Dispose();throw;}
    }
    private static int RenameNoReplace(SafeFileHandle held,string destination) {
        byte[] name=new UnicodeEncoding(false,false,true).GetBytes(destination);
        int tail=(int)Marshal.OffsetOf(typeof(RenameHead),"First");
        int capacity=checked(Marshal.SizeOf(typeof(RenameHead))+name.Length+2);
        IntPtr buffer=Marshal.AllocHGlobal(capacity);
        try {
            Marshal.Copy(new byte[capacity],0,buffer,capacity);
            Marshal.WriteInt32(buffer,(int)Marshal.OffsetOf(typeof(RenameHead),"Length"),name.Length);
            Marshal.Copy(name,0,IntPtr.Add(buffer,tail),name.Length);
            if(SetFileInformationByHandle(held,3,buffer,(uint)capacity))return 0;
            return Marshal.GetLastWin32Error();
        } finally {Marshal.FreeHGlobal(buffer);}
    }
    private static byte[] Data(int i){return new UTF8Encoding(false,true).GetBytes("inert unknown evidence fixture "+i);}
    private static string Hash(byte[] b) {using(var sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(b)).Replace("-","");}
    private static string HeldHash(FileStream stream) {
        if(stream.Length<1 || stream.Length>4096)throw new IOException("Fixture length refused.");
        stream.Position=0;var b=new byte[(int)stream.Length];int pos=0;
        while(pos<b.Length){int n=stream.Read(b,pos,b.Length-pos);if(n<=0)throw new IOException("Fixture read failed.");pos+=n;}
        if(stream.ReadByte()!=-1)throw new IOException("Fixture bytes changed.");return Hash(b);
    }
    private static void CheckTree(string location,SafeFileHandle directory,FileInfoNative directoryId,List<FileStream> held,List<FileInfoNative> identities) {
        using(var opened=HoldDirectory(location,false))if(!Same(Observe(directory,true),directoryId) || !Same(Observe(opened,true),directoryId))throw new IOException("Fixture directory identity changed.");
        if(Directory.GetFileSystemEntries(location).Length!=2 || Directory.GetFileSystemEntries(Path.Combine(location,"slots")).Length!=1 || Directory.GetFileSystemEntries(Path.Combine(location,"slots","sample")).Length!=5)throw new IOException("Fixture inventory changed.");
        for(int i=0;i<Leaves.Length;i++){
            string path=Path.Combine(location,Leaves[i]);SafeDirectory(Path.GetDirectoryName(path));
            if(!Same(Observe(held[i].SafeFileHandle,false),identities[i]) || HeldHash(held[i])!=Hash(Data(i)))throw new IOException("Held fixture identity or bytes changed.");
            using(var other=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read|FileShare.Delete)){
                if(!Same(Observe(other.SafeFileHandle,false),identities[i]) || HeldHash(other)!=Hash(Data(i)))throw new IOException("Fixture pathname is not the held object.");
            }
        }
    }
    private static void Missing(string path){if(File.Exists(path)||Directory.Exists(path))throw new IOException("Fixture path was not vacant.");}
    private static string Category(int error){switch(error){case 5:return "AccessDenied";case 32:return "SharingViolation";case 50:return "NotSupported";case 87:return "InvalidParameter";case 145:return "DirectoryNotEmpty";case 183:return "AlreadyExists";default:return "OtherWindowsFailure";}}
    public static string Run(){
        string temp=Path.GetFullPath(Path.GetTempPath()).TrimEnd(Path.DirectorySeparatorChar);SafeDirectory(temp);
        string root=Path.Combine(temp,"CafeUnknownArchiveFixture-"+Guid.NewGuid().ToString("N"));Missing(root);
        string source=Path.Combine(root,"unknown.fixture"), archiveParent=Path.Combine(root,"archive.fixture"), archive=Path.Combine(archiveParent,"transaction.fixture");
        var held=new List<FileStream>();var identities=new List<FileInfoNative>();bool cleanup=false;SafeFileHandle directory=null;
        try{
            Directory.CreateDirectory(Path.Combine(source,"slots","sample"));Directory.CreateDirectory(archiveParent);
            for(int i=0;i<Leaves.Length;i++){
                string p=Path.Combine(source,Leaves[i]);File.WriteAllBytes(p,Data(i));
                var stream=new FileStream(p,FileMode.Open,FileAccess.Read,FileShare.Read|FileShare.Delete);held.Add(stream);identities.Add(Observe(stream.SafeFileHandle,false));
            }
            directory=HoldDirectory(source,true);var id=Observe(directory,true);
            using(var destParent=HoldDirectory(archiveParent,false))if(Observe(destParent,true).Volume!=id.Volume)throw new IOException("Fixture crossed a volume.");
            CheckTree(source,directory,id,held,identities);Missing(archive);
            // A deliberately inert existing target: Windows must not replace it.
            Directory.CreateDirectory(archive);
            using(var foreign=HoldDirectory(archive,false)){
                var foreignId=Observe(foreign,true);int collision=RenameNoReplace(directory,archive);
                if(collision==0)throw new IOException("Native fixture unexpectedly replaced a destination.");
                using(var verify=HoldDirectory(archive,false))if(!Same(Observe(verify,true),foreignId))throw new IOException("Collision target changed.");
            }
            Directory.Delete(archive,false); // only this newly created empty synthetic collision directory
            CheckTree(source,directory,id,held,identities);Missing(archive);
            // Consent and remote/native absence remain SYNTHETIC fixture assumptions;
            // they grant no authority on any real legacy data. Classifier remains Unknown.
            int outcome=RenameNoReplace(directory,archive);
            if(outcome!=0){
                CheckTree(source,directory,id,held,identities);Missing(archive);cleanup=true;
                return "NativeHeldDirectoryRenameUnavailableReviewOnly|"+Category(outcome)+"|Unknown|NoAuthority";
            }
            Missing(source);CheckTree(archive,directory,id,held,identities);
            // Exact inverse no-replace move with ALL original leaf handles retained.
            int restore=RenameNoReplace(directory,source);
            if(restore!=0){CheckTree(archive,directory,id,held,identities);Missing(source);throw new IOException("Native inverse held rename unavailable; inert archive preserved.");}
            Missing(archive);CheckTree(source,directory,id,held,identities);cleanup=true;
            return "NativeHeldDirectoryRenameAndInverseReviewOnly|Unknown|NoAuthority";
        }finally{
            foreach(var stream in held)stream.Dispose();if(directory!=null)directory.Dispose();
            // Cleanup only exact synthetic bytes after known original location.
            // Leave any uncertainty untouched. No recursive deletion.
            if(cleanup){
                for(int i=0;i<Leaves.Length;i++){
                    string p=Path.Combine(source,Leaves[i]);SafeDirectory(Path.GetDirectoryName(p));
                    using(var stream=new FileStream(p,FileMode.Open,FileAccess.Read,FileShare.Read)){
                        if(HeldHash(stream)!=Hash(Data(i)) || !Same(Observe(stream.SafeFileHandle,false),identities[i]))throw new IOException("Fixture cleanup refused.");
                    }
                    File.Delete(p);
                }
                Directory.Delete(Path.Combine(source,"slots","sample"),false);Directory.Delete(Path.Combine(source,"slots"),false);
                Directory.Delete(source,false);Directory.Delete(archiveParent,false);Directory.Delete(root,false);
            }
        }
    }
}
'@ -ErrorAction Stop
$result=[CafeUnknownArchiveCharacterization]::Run()
if($result -cnotmatch '\A(?:NativeHeldDirectoryRenameUnavailableReviewOnly\|(?:AccessDenied|SharingViolation|NotSupported|InvalidParameter|DirectoryNotEmpty|AlreadyExists|OtherWindowsFailure)\|Unknown\|NoAuthority|NativeHeldDirectoryRenameAndInverseReviewOnly\|Unknown\|NoAuthority)\z'){throw 'Unexpected inert characterization result.'}
$result
