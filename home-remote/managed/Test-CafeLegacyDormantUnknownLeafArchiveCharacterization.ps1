#Requires -Version 5.1
# Inert Windows multi-leaf filesystem characterization only. No input coordinates,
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

public static class CafeUnknownLeafArchiveCharacterization {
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
    // FileRenameInfo, not FileRenameInfoEx: zero ReplaceIfExists, exact held
    // destination parent RootDirectory, one fixed leaf, counted UTF-16 bytes.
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
    private static int RenameNoReplace(SafeFileHandle held,Dictionary<string,SafeFileHandle> ancestors,Dictionary<string,FileInfoNative> expected,string destination) {
        string parent=Path.GetDirectoryName(destination),leaf=Path.GetFileName(destination);
        if(!ancestors.ContainsKey(parent)||!expected.ContainsKey(parent)||Array.IndexOf(Array.ConvertAll(Leaves,x=>Path.GetFileName(x)),leaf)<0||Path.Combine(parent,leaf)!=destination)
            throw new IOException("Fixture rename destination is not an exact held parent and fixed relative leaf.");
        var target=ancestors[parent];
        if(!Same(Observe(target,true),expected[parent]))throw new IOException("Fixture held destination identity changed.");
        byte[] name=new UnicodeEncoding(false,false,true).GetBytes(leaf);
        int tail=(int)Marshal.OffsetOf(typeof(RenameHead),"First");
        int capacity=checked(Marshal.SizeOf(typeof(RenameHead))+name.Length+2);
        IntPtr buffer=Marshal.AllocHGlobal(capacity);bool retained=false;
        try {
            target.DangerousAddRef(ref retained);
            Marshal.Copy(new byte[capacity],0,buffer,capacity);
            Marshal.WriteIntPtr(buffer,(int)Marshal.OffsetOf(typeof(RenameHead),"Root"),target.DangerousGetHandle());
            Marshal.WriteInt32(buffer,(int)Marshal.OffsetOf(typeof(RenameHead),"Length"),name.Length);
            Marshal.Copy(name,0,IntPtr.Add(buffer,tail),name.Length);
            if(SetFileInformationByHandle(held,3,buffer,(uint)capacity))return 0;
            return Marshal.GetLastWin32Error();
        } finally {if(retained)target.DangerousRelease();Marshal.FreeHGlobal(buffer);}
    }
    private static byte[] Data(int i){return new UTF8Encoding(false,true).GetBytes("inert unknown evidence fixture "+i);}
    private static string Hash(byte[] b) {using(var sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(b)).Replace("-","");}
    private static string HeldHash(FileStream stream) {
        if(stream.Length<1 || stream.Length>4096)throw new IOException("Fixture length refused.");
        stream.Position=0;var b=new byte[(int)stream.Length];int pos=0;
        while(pos<b.Length){int n=stream.Read(b,pos,b.Length-pos);if(n<=0)throw new IOException("Fixture read failed.");pos+=n;}
        if(stream.ReadByte()!=-1)throw new IOException("Fixture bytes changed.");return Hash(b);
    }

    private static FileStream HoldLeaf(string path) {
        SafeDirectory(Path.GetDirectoryName(path));
        var h=CreateFile(path,0x80000000|DeleteAccess,ShareRead|ShareDelete,IntPtr.Zero,OpenExisting,OpenReparsePoint,IntPtr.Zero);
        try{Observe(h,false);return new FileStream(h,FileAccess.Read);}
        catch{h.Dispose();throw;}
    }
    private static string Identity(FileInfoNative id){return id.Volume.ToString("X8")+":"+id.IndexHigh.ToString("X8")+":"+id.IndexLow.ToString("X8");}
    private static void Missing(string path){if(File.Exists(path)||Directory.Exists(path))throw new IOException("Fixture path was not vacant.");}
    private static string Category(int error){switch(error){case 5:return "AccessDenied";case 32:return "SharingViolation";case 50:return "NotSupported";case 87:return "InvalidParameter";case 145:return "DirectoryNotEmpty";case 183:return "AlreadyExists";default:return "OtherWindowsFailure";}}
    private static void Check(string source,string archive,SafeFileHandle sourceDir,SafeFileHandle archiveDir,FileInfoNative sourceId,FileInfoNative archiveId,List<FileStream> held,List<FileInfoNative> ids,bool[] moved){
        using(var a=HoldDirectory(source,false))using(var b=HoldDirectory(archive,false)){
            if(!Same(Observe(a,true),sourceId)||!Same(Observe(b,true),archiveId)||!Same(Observe(sourceDir,true),sourceId)||!Same(Observe(archiveDir,true),archiveId))throw new IOException("Fixture directory identity changed.");
        }
        int sa=0,sb=0,aa=0,ab=0;
        for(int i=0;i<Leaves.Length;i++){
            string from=Path.Combine(source,Leaves[i]),to=Path.Combine(archive,Leaves[i]);
            SafeDirectory(Path.GetDirectoryName(from));SafeDirectory(Path.GetDirectoryName(to));
            string present=moved[i]?to:from, absent=moved[i]?from:to;Missing(absent);
            if(i==0){if(moved[i])aa++;else sa++;}else{if(moved[i])ab++;else sb++;}
            if(!Same(Observe(held[i].SafeFileHandle,false),ids[i])||HeldHash(held[i])!=Hash(Data(i)))throw new IOException("Held fixture identity or bytes changed.");
            using(var other=new FileStream(present,FileMode.Open,FileAccess.Read,FileShare.Read|FileShare.Delete)){
                if(!Same(Observe(other.SafeFileHandle,false),ids[i])||HeldHash(other)!=Hash(Data(i)))throw new IOException("Fixture pathname is not held object.");
            }
        }
        if(Directory.GetFileSystemEntries(source).Length!=1+sa||Directory.GetFileSystemEntries(archive).Length!=1+aa||
           Directory.GetFileSystemEntries(Path.Combine(source,"slots")).Length!=1||Directory.GetFileSystemEntries(Path.Combine(archive,"slots")).Length!=1||
           Directory.GetFileSystemEntries(Path.Combine(source,"slots","sample")).Length!=sb||Directory.GetFileSystemEntries(Path.Combine(archive,"slots","sample")).Length!=ab)
            throw new IOException("Fixture inventory changed.");
    }
    // Hold every synthetic directory from root down; no DELETE or write sharing.
    // This does not protect ancestors above the fresh TEMP root or prove ACL/reparse authority.
    private static SafeFileHandle HoldAncestor(string path){
        SafeDirectory(path);
        var h=CreateFile(path,0x80000000|ReadAttributes,ShareRead,IntPtr.Zero,OpenExisting,BackupSemantics|OpenReparsePoint,IntPtr.Zero);
        try{Observe(h,true);return h;}catch{h.Dispose();throw;}
    }
    private static void CheckAncestors(Dictionary<string,SafeFileHandle> ancestors,Dictionary<string,FileInfoNative> expected){
        foreach(var row in ancestors){
            using(var check=HoldDirectory(row.Key,false))if(!Same(Observe(row.Value,true),expected[row.Key])||!Same(Observe(check,true),expected[row.Key]))throw new IOException("Held ancestor identity changed.");
        }
    }
    private static void VerifyAncestorShareRefusals(Dictionary<string,SafeFileHandle> ancestors,Dictionary<string,FileInfoNative> expected){
        foreach(var row in ancestors){
            foreach(uint access in new uint[]{DeleteAccess,0x40000000}){
                int error;
                using(var competing=CreateFile(row.Key,access,ShareRead|ShareWrite|ShareDelete,IntPtr.Zero,OpenExisting,BackupSemantics|OpenReparsePoint,IntPtr.Zero)){
                    if(!competing.IsInvalid)throw new IOException("Competing synthetic ancestor DELETE or write access admitted.");
                    error=Marshal.GetLastWin32Error();
                }
                if(error!=5 && error!=32)throw new IOException("Unexpected synthetic ancestor sharing refusal.");
            }
        }
        CheckAncestors(ancestors,expected);
    }
    private static void WriteRecord(string journal,Dictionary<string,byte[]> records,string name,string content){
        SafeDirectory(journal);if(records.ContainsKey(name))throw new IOException("Duplicate fixture journal record.");
        byte[] expected=new UTF8Encoding(false,true).GetBytes(content);
        using(var f=new FileStream(Path.Combine(journal,name),FileMode.CreateNew,FileAccess.Write,FileShare.Read,4096,FileOptions.WriteThrough)){f.Write(expected,0,expected.Length);f.Flush(true);}
        records.Add(name,expected);CheckJournal(journal,records);
    }
    private static void CheckJournal(string journal,Dictionary<string,byte[]> records){
        SafeDirectory(journal);if(Directory.GetFileSystemEntries(journal).Length!=records.Count)throw new IOException("Unexpected fixture journal inventory.");
        foreach(var row in records)using(var stream=new FileStream(Path.Combine(journal,row.Key),FileMode.Open,FileAccess.Read,FileShare.Read)){
            Observe(stream.SafeFileHandle,false);if(HeldHash(stream)!=Hash(row.Value))throw new IOException("Fixture journal drift.");
        }
    }
    public static string Run(){
        string temp=Path.GetFullPath(Path.GetTempPath()).TrimEnd(Path.DirectorySeparatorChar);SafeDirectory(temp);
        string root=Path.Combine(temp,"CafeUnknownLeafArchiveFixture-"+Guid.NewGuid().ToString("N"));Missing(root);
        string source=Path.Combine(root,"source.fixture"),archive=Path.Combine(root,"archive.fixture"),journal=Path.Combine(root,"journal.fixture");
        var held=new List<FileStream>();var ids=new List<FileInfoNative>();var moved=new bool[Leaves.Length];var records=new Dictionary<string,byte[]>();
        bool cleanup=false;SafeFileHandle sd=null,ad=null;
        var ancestors=new Dictionary<string,SafeFileHandle>();var ancestorIds=new Dictionary<string,FileInfoNative>();
        try{
            Directory.CreateDirectory(Path.Combine(source,"slots","sample"));Directory.CreateDirectory(Path.Combine(archive,"slots","sample"));Directory.CreateDirectory(journal);
            sd=HoldDirectory(source,false);ad=HoldDirectory(archive,false);var si=Observe(sd,true);var ai=Observe(ad,true);
            if(si.Volume!=ai.Volume)throw new IOException("Fixture crossed a volume.");
            foreach(string d in new string[]{root,source,Path.Combine(source,"slots"),Path.Combine(source,"slots","sample"),archive,Path.Combine(archive,"slots"),Path.Combine(archive,"slots","sample"),journal}){
                var h=HoldAncestor(d);ancestors.Add(d,h);var id=Observe(h,true);ancestorIds.Add(d,id);
                if(id.Volume!=si.Volume)throw new IOException("Fixture ancestor crossed a volume.");
            }
            VerifyAncestorShareRefusals(ancestors,ancestorIds);
            var plan=new StringBuilder("Inert fixture only|Unknown|NoAuthority\n");
            for(int i=0;i<Leaves.Length;i++){
                string f=Path.Combine(source,Leaves[i]);File.WriteAllBytes(f,Data(i));var h=HoldLeaf(f);held.Add(h);var id=Observe(h.SafeFileHandle,false);ids.Add(id);
                if(id.Volume!=si.Volume)throw new IOException("Fixture leaf crossed a volume.");
                plan.Append(i).Append("|").Append(Leaves[i]).Append("|").Append(Identity(id)).Append("|").Append(Hash(Data(i))).Append("\n");
            }
            CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);WriteRecord(journal,records,"plan.fixture",plan.ToString());
            // Target collision must preserve both existing unrelated inert bytes and exact held source bytes.
            string collision=Path.Combine(archive,Leaves[0]);byte[] foreignBytes=Data(99);File.WriteAllBytes(collision,foreignBytes);
            using(var f=new FileStream(collision,FileMode.Open,FileAccess.Read,FileShare.Read|FileShare.Delete)){
                var foreignId=Observe(f.SafeFileHandle,false);if(RenameNoReplace(held[0].SafeFileHandle,ancestors,ancestorIds,collision)==0)throw new IOException("Fixture replaced collision.");
                using(var verify=new FileStream(collision,FileMode.Open,FileAccess.Read,FileShare.Read|FileShare.Delete))if(!Same(Observe(verify.SafeFileHandle,false),foreignId)||HeldHash(verify)!=Hash(foreignBytes))throw new IOException("Collision changed.");
            }
            File.Delete(collision); // exact synthetic collision only, never source/archive evidence
            CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);
            // Same process simulated interruption after first three leaves, followed by exact held inverse.
            // Second pass covers full six; not process-crash recovery or authorization.
            for(int pass=0;pass<2;pass++){
                int target=pass==0?3:Leaves.Length;
                for(int i=0;i<target;i++){
                    CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);CheckJournal(journal,records);
                    WriteRecord(journal,records,"move-intent-"+pass+"-"+i+".fixture",Identity(ids[i]));
                    int error=RenameNoReplace(held[i].SafeFileHandle,ancestors,ancestorIds,Path.Combine(archive,Leaves[i]));
                    if(error!=0){
                        CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);
                        // Inverse only known successful moves, keep every original handle.
                        for(int j=i-1;j>=0;j--){
                            WriteRecord(journal,records,"failure-inverse-intent-"+pass+"-"+j+".fixture",Identity(ids[j]));
                            if(RenameNoReplace(held[j].SafeFileHandle,ancestors,ancestorIds,Path.Combine(source,Leaves[j]))!=0)throw new IOException("Fixture inverse refused; preserve inert partial archive.");
                            moved[j]=false;CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);
                            WriteRecord(journal,records,"failure-inverse-"+pass+"-"+j+".fixture",Identity(ids[j]));
                        }
                        cleanup=true;return "NativeHandleRelativeLeafRenameUnavailableReviewOnly|"+Category(error)+"|Unknown|NoAuthority";
                    }
                    moved[i]=true;CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);
                    WriteRecord(journal,records,"move-"+pass+"-"+i+".fixture",Identity(ids[i]));
                }
                WriteRecord(journal,records,"checkpoint-"+pass+".fixture",pass==0?"SimulatedPartialInterruption":"AllSixMoved");
                for(int i=target-1;i>=0;i--){
                    CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);CheckJournal(journal,records);
                    WriteRecord(journal,records,"inverse-intent-"+pass+"-"+i+".fixture",Identity(ids[i]));
                    if(RenameNoReplace(held[i].SafeFileHandle,ancestors,ancestorIds,Path.Combine(source,Leaves[i]))!=0)throw new IOException("Fixture inverse refused; preserve inert partial archive.");
                    moved[i]=false;CheckAncestors(ancestors,ancestorIds);Check(source,archive,sd,ad,si,ai,held,ids,moved);
                    WriteRecord(journal,records,"inverse-"+pass+"-"+i+".fixture",Identity(ids[i]));
                }
            }
            CheckJournal(journal,records);cleanup=true;return "NativeHandleRelativeLeafPartialAndFullInverseReviewOnly|Unknown|NoAuthority";
        }finally{
            foreach(var stream in held)stream.Dispose();foreach(var h in ancestors.Values)h.Dispose();if(sd!=null)sd.Dispose();if(ad!=null)ad.Dispose();
            if(cleanup){
                for(int i=0;i<Leaves.Length;i++){
                    string f=Path.Combine(source,Leaves[i]);SafeDirectory(Path.GetDirectoryName(f));
                    using(var h=new FileStream(f,FileMode.Open,FileAccess.Read,FileShare.Read))if(!Same(Observe(h.SafeFileHandle,false),ids[i])||HeldHash(h)!=Hash(Data(i)))throw new IOException("Fixture cleanup refused.");
                    File.Delete(f);
                }
                CheckJournal(journal,records);foreach(var row in records)File.Delete(Path.Combine(journal,row.Key));
                foreach(var dir in new string[]{source,archive}){Directory.Delete(Path.Combine(dir,"slots","sample"),false);Directory.Delete(Path.Combine(dir,"slots"),false);Directory.Delete(dir,false);}
                Directory.Delete(journal,false);Directory.Delete(root,false);
            }
        }
    }
}
'@ -ErrorAction Stop
$result=[CafeUnknownLeafArchiveCharacterization]::Run()
if($result -cnotmatch '\A(?:NativeHandleRelativeLeafRenameUnavailableReviewOnly\|(?:AccessDenied|SharingViolation|NotSupported|InvalidParameter|DirectoryNotEmpty|AlreadyExists|OtherWindowsFailure)\|Unknown\|NoAuthority|NativeHandleRelativeLeafPartialAndFullInverseReviewOnly\|Unknown\|NoAuthority)\z'){throw 'Unexpected inert characterization result.'}
$result
