// Native read-only module-import pathname fence. No mutation or control API.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace CafeLauncher.CenterNative {
    public sealed class InstalledSelectionPathFence : IDisposable {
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
        sealed class HeldDirectory {
            internal string Path,Id;
            internal SafeFileHandle Handle;
        }
        readonly List<HeldDirectory> directories = new List<HeldDirectory>();
        readonly string leaf;
        bool disposed;
        static void Require(bool value){if(!value)throw new IOException("Exact native selection import path unavailable.");}
        static string Canonical(string path){
            Require(!String.IsNullOrEmpty(path)&&Path.GetFullPath(path)==path&&
                new DriveInfo(Path.GetPathRoot(path)).DriveType==DriveType.Fixed);
            return path;
        }
        static string Identity(SafeFileHandle h,string path,bool directory){
            Info info = new Info();
            Require(h!=null&&!h.IsInvalid&&!h.IsClosed&&GetFileInformationByHandle(h,out info));
            Require((info.Attributes&0x400)==0&&((info.Attributes&0x10)!=0)==directory&&(directory||info.Links==1));
            var finalPath=new StringBuilder(32768);
            uint count=GetFinalPathNameByHandle(h,finalPath,(uint)finalPath.Capacity,0);
            Require(count>0&&count<finalPath.Capacity&&String.Equals(finalPath.ToString(),@"\\?\"+path,StringComparison.OrdinalIgnoreCase));
            return info.Volume.ToString("x8")+":"+info.IndexHigh.ToString("x8")+info.IndexLow.ToString("x8");
        }
        static SafeFileHandle OpenRead(string path,bool directory){
            // GENERIC_READ participates in actual share accounting. No
            // FILE_SHARE_WRITE or DELETE. OPEN_REPARSE_POINT on every open.
            var h=CreateFile(path,0x80000000u,1u,IntPtr.Zero,3,directory?0x02200000u:0x00200000u,IntPtr.Zero);
            if(h==null||h.IsInvalid){if(h!=null)h.Dispose();throw new IOException("Exact native selection import lease unavailable.");}
            return h;
        }
        private InstalledSelectionPathFence(string path){
            leaf=Canonical(path);
            try{
                var pending=new Stack<string>();
                for(string p=leaf;p!=null;p=Path.GetDirectoryName(p))pending.Push(Canonical(p));
                while(pending.Count>0){
                    string p=pending.Pop(); SafeFileHandle h=OpenRead(p,true);
                    try{directories.Add(new HeldDirectory{Path=p,Id=Identity(h,p,true),Handle=h});}
                    catch{h.Dispose();throw;}
                }
                Require(Matches());
            }catch{Dispose();throw;}
        }
        public static InstalledSelectionPathFence Hold(string path){return new InstalledSelectionPathFence(path);}
        public bool Matches(){
            if(disposed||directories.Count==0)return false;
            try{
                foreach(HeldDirectory row in directories){
                    Require(Identity(row.Handle,row.Path,true)==row.Id);
                    using(var fresh=OpenRead(row.Path,true))Require(Identity(fresh,row.Path,true)==row.Id);
                }
                return true;
            }catch{return false;}
        }
        public bool ExactFile(FileStream file,string path){
            if(disposed||file==null||!file.CanRead||file.CanWrite)return false;
            try{
                Require(String.Equals(Path.GetDirectoryName(Canonical(path)),leaf,StringComparison.OrdinalIgnoreCase));
                Require(String.Equals(file.Name,path,StringComparison.OrdinalIgnoreCase));
                string id=Identity(file.SafeFileHandle,path,false);
                using(var current=OpenRead(path,false))Require(Identity(current,path,false)==id);
                return true;
            }catch{return false;}
        }
        public void Dispose(){
            if(disposed)return;disposed=true;
            for(int i=directories.Count-1;i>=0;i--)directories[i].Handle.Dispose();
            directories.Clear();
        }
    }
    // Holds the existing native scratch materialization before launching the
    // child adapter, including its own transitive source/proof directories.
    // The old native route is unchanged; only the new active proof uses this.
    internal sealed class InstalledSelectionBundleFence : IDisposable {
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
        private InstalledSelectionBundleFence(string root,string[][] rows,int exactCapabilityCount){
            expectedCount=exactCapabilityCount;
            try{
                Require((expectedCount==20||expectedCount==21)&&rows!=null&&rows.Length==expectedCount&&Path.GetFullPath(root)==root);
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
        internal static InstalledSelectionBundleFence Hold(string root,string[][] rows){return new InstalledSelectionBundleFence(root,rows,20);}
        internal static InstalledSelectionBundleFence HoldStatusOnly(string root,string[][] rows){return new InstalledSelectionBundleFence(root,rows,21);}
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

}
