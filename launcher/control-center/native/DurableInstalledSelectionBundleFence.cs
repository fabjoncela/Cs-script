// Native read-only module-import pathname fence. No mutation or control API.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace CafeLauncher.CenterNative {
    internal sealed class DurableInstalledSelectionBundleFence : IDisposable {
        sealed class HeldResource {
            internal string Path,Digest;
            internal long Length;
            internal FileStream Stream;
            internal InstalledSelectionPathFence Parent;
        }
        readonly Dictionary<string,InstalledSelectionPathFence> parents=new Dictionary<string,InstalledSelectionPathFence>(StringComparer.OrdinalIgnoreCase);
        readonly List<HeldResource> files=new List<HeldResource>();
        static void Require(bool ok){if(!ok)throw new IOException("Exact native selection bundle path unavailable.");}
        static string Hash(FileStream stream){
            stream.Position=0;
            try{using(var sha=System.Security.Cryptography.SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","").ToLowerInvariant();}
            finally{stream.Position=0;}
        }
        readonly int expectedCount;
        private DurableInstalledSelectionBundleFence(string root,string[][] rows,int exactCapabilityCount){
            expectedCount=exactCapabilityCount;
            try{
                Require(expectedCount==19&&rows!=null&&rows.Length==expectedCount&&Path.GetFullPath(root)==root);
                var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach(string[] row in rows){
                    Require(row!=null&&row.Length==3);
                    string path=Path.GetFullPath(Path.Combine(root,row[0].Replace('/',Path.DirectorySeparatorChar)));
                    Require(path.StartsWith(root+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)&&seen.Add(path));
                    string parent=Path.GetDirectoryName(path);
                    InstalledSelectionPathFence fence;
                    if(!parents.TryGetValue(parent,out fence)){
                        fence=InstalledSelectionPathFence.Hold(parent);parents.Add(parent,fence);
                    }
                    long length;
                    Require(Int64.TryParse(row[1],out length)&&length>0&&length<=8*1024*1024);
                    var file=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read);
                    try{
                        Require(fence.ExactFile(file,path)&&file.Length==length&&Hash(file)==row[2]);
                        files.Add(new HeldResource{Path=path,Length=length,Digest=row[2],Stream=file,Parent=fence});
                    }catch{file.Dispose();throw;}
                }
                Require(Matches());
            }catch{Dispose();throw;}
        }
        // Separate compile-time capability entrances. Historical active proof
        // remains exactly 20 resources; selected status-only proof is exactly 21.
        internal static DurableInstalledSelectionBundleFence Hold(string root,string[][] rows){return new DurableInstalledSelectionBundleFence(root,rows,19);}
        internal bool Matches(){
            try{
                foreach(var parent in parents.Values)Require(parent.Matches());
                foreach(var file in files)Require(file.Parent.ExactFile(file.Stream,file.Path)&&file.Stream.Length==file.Length&&Hash(file.Stream)==file.Digest);
                return files.Count==expectedCount;
            }catch{return false;}
        }
        public void Dispose(){
            foreach(var file in files)file.Stream.Dispose();files.Clear();
            foreach(var parent in parents.Values)parent.Dispose();parents.Clear();
        }
    }

    // Distinct read-only identity check for already exclusively held locks.
    // A second leaf open would defeat FileShare.None. The held parent fence
    // and native handle's canonical path/attributes prove the existing leaf,
    // and the exclusive original handle prevents replacement until release.
    public sealed class DurableInstalledExclusiveLockIdentity : IDisposable {
        [StructLayout(LayoutKind.Sequential)]
        struct Info {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation,Access,Write;
            public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
        }
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint size,uint flags);
        readonly InstalledSelectionPathFence parent;
        readonly string path;
        string firstIdentity;
        private DurableInstalledExclusiveLockIdentity(string expected) {
            if(String.IsNullOrEmpty(expected) || Path.GetFullPath(expected)!=expected) throw new IOException("Exact existing lock path unavailable.");
            path=expected;
            parent=InstalledSelectionPathFence.Hold(Path.GetDirectoryName(expected));
        }
        public static DurableInstalledExclusiveLockIdentity Hold(string expected) { return new DurableInstalledExclusiveLockIdentity(expected); }
        public bool Matches(FileStream file) {
            try {
                if(parent==null || !parent.Matches() || file==null || !file.CanRead || !String.Equals(file.Name,path,StringComparison.OrdinalIgnoreCase) || Path.GetFullPath(path)!=path) return false;
                Info info;
                if(!GetFileInformationByHandle(file.SafeFileHandle,out info) || (info.Attributes&0x410)!=0 || info.Links!=1) return false;
                var finalPath=new StringBuilder(32768);
                uint count=GetFinalPathNameByHandle(file.SafeFileHandle,finalPath,(uint)finalPath.Capacity,0);
                if(count==0 || count>=finalPath.Capacity || !String.Equals(finalPath.ToString(),@"\\?\"+path,StringComparison.OrdinalIgnoreCase) || !parent.Matches()) return false;
                string identity=info.Volume.ToString("x8")+":"+info.IndexHigh.ToString("x8")+info.IndexLow.ToString("x8");
                if(firstIdentity==null) firstIdentity=identity;
                return firstIdentity==identity;
            } catch { return false; }
        }
        public bool SameIdentity(DurableInstalledExclusiveLockIdentity other) { return other!=null && firstIdentity!=null && firstIdentity==other.firstIdentity && path==other.path; }
        public void Dispose() { parent.Dispose(); }
    }
}
