// Shared native primitives for independently attested standalone-removal
// helper source and disposable qualification. No entry point or user path.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

namespace CafeLauncher.CenterStandalone {
    internal sealed class ExactRegistryLeafTransaction : IDisposable {
        internal const string Leaf="CafeLauncherControlCenter";
        internal const string Receipt="CafeStandaloneReceipt";
        static readonly string[] Names={"DisplayName","DisplayVersion","Publisher","InstallLocation","UninstallString","NoModify","NoRepair",Receipt};
        const int Access=0x10000|0x0001|0x0002|0x0008|0x0100;
        [DllImport("KtmW32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern SafeFileHandle CreateTransaction(IntPtr a,IntPtr u,uint o,uint l,uint f,uint t,string d);
        [DllImport("KtmW32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool CommitTransaction(SafeFileHandle tx);
        [DllImport("KtmW32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool RollbackTransaction(SafeFileHandle tx);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegOpenKeyTransacted(SafeRegistryHandle parent,string name,uint options,int access,out SafeRegistryHandle result,SafeFileHandle tx,IntPtr extended);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegCreateKeyTransacted(SafeRegistryHandle parent,string name,int reserved,string cls,int options,int access,IntPtr security,out SafeRegistryHandle result,out int disposition,SafeFileHandle tx,IntPtr extended);
        [DllImport("ntdll.dll")] static extern int NtDeleteKey(SafeRegistryHandle key);
        SafeFileHandle transaction;
        RegistryKey key;
        readonly Dictionary<string,object> expected;
        readonly bool creating;
        bool ready,staged,committed,populateAttempted,fenceAttempted,stageAttempted,commitAttempted;
        private ExactRegistryLeafTransaction(RegistryKey parent,Dictionary<string,object> values,bool create){
            if(parent==null||!ValidValues(values))throw new InvalidDataException("Closed registration expected.");
            expected=new Dictionary<string,object>(values,StringComparer.Ordinal);
            creating=create;
            transaction=CreateTransaction(IntPtr.Zero,IntPtr.Zero,0,0,0,3000,"Cafe standalone exact registry review");
            if(transaction==null||transaction.IsInvalid)throw new InvalidOperationException("Registry transaction unavailable.");
            SafeRegistryHandle held;int code,disposition=0;
            if(create)code=RegCreateKeyTransacted(parent.Handle,Leaf,0,null,0,Access,IntPtr.Zero,out held,out disposition,transaction,IntPtr.Zero);
            else code=RegOpenKeyTransacted(parent.Handle,Leaf,0,Access,out held,transaction,IntPtr.Zero);
            if(code!=0||held==null||held.IsInvalid||(create&&disposition!=1)){
                if(held!=null)held.Dispose();
                RollbackTransaction(transaction);transaction.Dispose();transaction=null;
                throw new InvalidOperationException(create?"Registry leaf not freshly created.":"Exact registry leaf unavailable.");
            }
            key=RegistryKey.FromHandle(held,RegistryView.Registry64);
        }
        static bool ValidValues(Dictionary<string,object> values){
            if(values==null||values.Count!=Names.Length)return false;
            foreach(string name in Names){
                object v;if(!values.TryGetValue(name,out v))return false;
                if(name=="NoModify"||name=="NoRepair"){if(!(v is int)||(int)v!=1)return false;}
                else if(!(v is string)||String.IsNullOrEmpty((string)v)||((string)v).Length>32768)return false;
            }
            return (string)values["DisplayName"]=="Cafe Control Center"&&(string)values["Publisher"]=="CafeLauncher"&&
                System.Text.RegularExpressions.Regex.IsMatch((string)values["DisplayVersion"],@"\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z")&&
                System.Text.RegularExpressions.Regex.IsMatch((string)values[Receipt],@"\A[a-f0-9]{32}:[a-f0-9]{64}\z");
        }
        internal static ExactRegistryLeafTransaction CreateOnly(RegistryKey ownedParent,Dictionary<string,object> exactValues){
            return new ExactRegistryLeafTransaction(ownedParent,exactValues,true);
        }
        internal static ExactRegistryLeafTransaction OpenOwned(RegistryKey ownedParent,Dictionary<string,object> exactValues){
            return new ExactRegistryLeafTransaction(ownedParent,exactValues,false);
        }
        internal static bool Exact(RegistryKey candidate,Dictionary<string,object> values){
            try{
                if(candidate==null||!ValidValues(values)||candidate.SubKeyCount!=0||candidate.ValueCount!=values.Count)return false;
                var names=new HashSet<string>(candidate.GetValueNames(),StringComparer.Ordinal);
                foreach(var row in values){
                    if(!names.Remove(row.Key)||candidate.GetValueKind(row.Key)!=(row.Value is int?RegistryValueKind.DWord:RegistryValueKind.String)||
                        !Object.Equals(candidate.GetValue(row.Key,null,RegistryValueOptions.DoNotExpandEnvironmentNames),row.Value))return false;
                }
                return names.Count==0;
            }catch{return false;}
        }
        internal bool PopulateNew(){
            if(!creating||ready||staged||committed||populateAttempted)return false;
            populateAttempted=true;
            try{
                if(key.SubKeyCount!=0||key.ValueCount!=0)return false;
                foreach(var row in expected)key.SetValue(row.Key,row.Value,row.Value is int?RegistryValueKind.DWord:RegistryValueKind.String);
                ready=Exact(key,expected);return ready;
            }catch{return false;}
        }
        internal bool FenceOwned(){
            if(creating||ready||staged||committed||fenceAttempted)return false;
            fenceAttempted=true;
            if(!Exact(key,expected))return false;
            try{key.SetValue(Receipt,expected[Receipt],RegistryValueKind.String);ready=Exact(key,expected);return ready;}catch{return false;}
        }
        internal bool StageHeldDelete(){
            if(creating||!ready||staged||committed||stageAttempted)return false;
            stageAttempted=true;
            if(!Exact(key,expected))return false;
            // Exact same transacted key; no path/name delete fallback.
            try{staged=NtDeleteKey(key.Handle)==0;return staged;}catch{return false;}
        }
        internal bool CommitOnce(){
            if(committed||!ready||commitAttempted)return false;
            commitAttempted=true;
            if(creating?!Exact(key,expected):!staged)return false;
            if(key!=null){key.Dispose();key=null;}
            committed=CommitTransaction(transaction);return committed;
        }
        public void Dispose(){
            if(key!=null){key.Dispose();key=null;}
            if(transaction!=null){if(!committed)RollbackTransaction(transaction);transaction.Dispose();transaction=null;}
        }
    }

    internal sealed class ExactFileLease : IDisposable {
        [StructLayout(LayoutKind.Sequential)]
        struct Info {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation,Access,Write;
            public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
        }
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint size,uint flags);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool SetFileInformationByHandle(SafeFileHandle file,int informationClass,ref byte value,uint size);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool SetFileInformationByHandle(SafeFileHandle file,int informationClass,IntPtr value,uint size);
        SafeFileHandle handle;
        FileStream stream;
        readonly bool deleteAccess;
        bool markAttempted;
        internal string Identity {get;private set;}
        internal string Digest {get;private set;}
        internal static string Sha(byte[] data){using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(data)).Replace("-","").ToLowerInvariant();}
        static string Verify(SafeFileHandle h,string path,bool directory){
            Info info;
            if(h==null||h.IsInvalid||!GetFileInformationByHandle(h,out info)||(info.Attributes&0x400)!=0||
                ((info.Attributes&0x10)!=0)!=directory||(!directory&&info.Links!=1))throw new InvalidDataException("Wrong held object identity.");
            var finalPath=new StringBuilder(32768);
            uint count=GetFinalPathNameByHandle(h,finalPath,(uint)finalPath.Capacity,0);
            if(count==0||count>=finalPath.Capacity||!String.Equals(finalPath.ToString(),@"\\?\"+path,StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("Wrong held native pathname.");
            return info.Volume.ToString("x8")+":"+info.IndexHigh.ToString("x8")+info.IndexLow.ToString("x8");
        }
        private ExactFileLease(string path,bool directory,bool canDelete,string expectedId,string expectedSha,int max){
            if(Path.GetFullPath(path)!=path||new DriveInfo(Path.GetPathRoot(path)).DriveType!=DriveType.Fixed)throw new InvalidDataException("Unsafe fixed path.");
            deleteAccess=canDelete;
            handle=CreateFile(path,directory?0x80u:(canDelete?0x80010000u:0x80000000u),directory?3u:1u,IntPtr.Zero,3,directory?0x02200000u:0x00200000u,IntPtr.Zero);
            try{
                Identity=Verify(handle,path,directory);
                if(expectedId!=null&&Identity!=expectedId)throw new InvalidDataException("Native file identity changed.");
                if(!directory){
                    stream=new FileStream(handle,FileAccess.Read);
                    if(stream.Length<1||stream.Length>max)throw new InvalidDataException("Held file length differs.");
                    byte[] b=new byte[(int)stream.Length];int done=0;
                    while(done<b.Length){int n=stream.Read(b,done,b.Length-done);if(n<1)throw new EndOfStreamException();done+=n;}
                    Digest=Sha(b);
                    if(stream.ReadByte()!=-1||Digest!=expectedSha)throw new InvalidDataException("Held file digest changed.");
                    stream.Position=0;
                }
            }catch{Dispose();throw;}
        }
        internal static ExactFileLease Directory(string fixedPath){return new ExactFileLease(fixedPath,true,false,null,null,0);}
        internal static ExactFileLease ReadProof(string fixedPath,string sha,int max){
            if(!System.Text.RegularExpressions.Regex.IsMatch(sha??"",@"\A[a-f0-9]{64}\z")||max<1||max>16*1024*1024)throw new InvalidDataException("Exact proof pin required.");
            return new ExactFileLease(fixedPath,false,false,null,sha,max);
        }
        // Exact original ID + digest must come from durable owner binding;
        // no delete-by-name or guess from a same-byte replacement.
        internal static ExactFileLease DeleteOriginalLink(string fixedPath,string nativeId,string sha){
            if(!System.Text.RegularExpressions.Regex.IsMatch(nativeId??"",@"\A[a-f0-9]{8}:[a-f0-9]{16}\z")||!System.Text.RegularExpressions.Regex.IsMatch(sha??"",@"\A[a-f0-9]{64}\z"))throw new InvalidDataException("Exact original link pin required.");
            return new ExactFileLease(fixedPath,false,true,nativeId,sha,65536);
        }
        // Same-directory, no-replace publication using the held original
        // object, never a second path-based rename. Ancestors are held by
        // the caller. A crossed identity or digest cannot reach this call.
        internal bool RenameHeldLink(string from,string to){
            if(!deleteAccess||handle==null||handle.IsInvalid||markAttempted||
                Path.GetFullPath(from)!=from||Path.GetFullPath(to)!=to||
                !String.Equals(Path.GetDirectoryName(from),Path.GetDirectoryName(to),StringComparison.OrdinalIgnoreCase)||
                !String.Equals(Path.GetExtension(from),".lnk",StringComparison.OrdinalIgnoreCase)||
                !String.Equals(Path.GetExtension(to),".lnk",StringComparison.OrdinalIgnoreCase)||
                Verify(handle,from,false)!=Identity)return false;
            markAttempted=true;
            byte[] name=Encoding.Unicode.GetBytes(to);
            int rootOffset=IntPtr.Size==8?8:4;
            int lengthOffset=rootOffset+IntPtr.Size;
            int nameOffset=lengthOffset+4;
            IntPtr buffer=Marshal.AllocHGlobal(nameOffset+name.Length+2);
            try{
                for(int n=0;n<nameOffset;n++)Marshal.WriteByte(buffer,n,0);
                Marshal.WriteInt32(buffer,lengthOffset,name.Length);
                Marshal.Copy(name,0,IntPtr.Add(buffer,nameOffset),name.Length);
                // FILE_RENAME_INFO, ReplaceIfExists=false, RootDirectory=NULL.
                Marshal.WriteInt16(buffer,nameOffset+name.Length,0);
                if(!SetFileInformationByHandle(handle,3,buffer,(uint)(nameOffset+name.Length+2)))throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                return true;
            }finally{Marshal.FreeHGlobal(buffer);}
        }
        internal bool MarkHeldDelete(){
            if(!deleteAccess||handle==null||handle.IsInvalid||markAttempted)return false;
            markAttempted=true;
            byte disposition=1;
            return SetFileInformationByHandle(handle,4,ref disposition,1);
        }
        public void Dispose(){if(stream!=null){stream.Dispose();stream=null;}if(handle!=null){handle.Dispose();handle=null;}}
    }

    internal static class SealedPhaseReview {
        // The expected outer digest must be independently retained by a
        // separately admitted owner binding. CurrentUser DPAPI alone is not it.
        internal static string AppendNew(string fixedPath,byte[] clear,byte[] entropy){
            if(clear==null||clear.Length<1||clear.Length>65536||entropy==null||entropy.Length<1)throw new InvalidDataException("Invalid canonical phase.");
            byte[] sealedBytes=ProtectedData.Protect(clear,entropy,DataProtectionScope.CurrentUser);
            using(var stream=new FileStream(fixedPath,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                stream.Write(sealedBytes,0,sealedBytes.Length);stream.Flush(true);
            }
            return ExactFileLease.Sha(sealedBytes);
        }
        internal static bool IsExact(byte[] heldSealedBytes,string independentOuterSha,byte[] expectedClear,byte[] entropy){
            try{
                if(heldSealedBytes==null||heldSealedBytes.Length<1||heldSealedBytes.Length>131072||
                    ExactFileLease.Sha(heldSealedBytes)!=independentOuterSha)return false;
                byte[] clear=ProtectedData.Unprotect(heldSealedBytes,entropy,DataProtectionScope.CurrentUser);
                return ExactFileLease.Sha(clear)==ExactFileLease.Sha(expectedClear);
            }catch{return false;}
        }
    }
}
