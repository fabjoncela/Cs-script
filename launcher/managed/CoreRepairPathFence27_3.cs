// Adapted exact reviewed Center pathname fence; only create-new scratch children are added.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace CafeLauncher.CoreRepairNative {
    public sealed class RepairPathFence : IDisposable {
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
        [StructLayout(LayoutKind.Sequential)] struct UnicodeName {
            public ushort Length,MaximumLength;
            public IntPtr Buffer;
        }
        [StructLayout(LayoutKind.Sequential)] struct ObjectAttributes {
            public int Length;
            public IntPtr RootDirectory,ObjectName;
            public uint Attributes;
            public IntPtr SecurityDescriptor,SecurityQualityOfService;
        }
        [StructLayout(LayoutKind.Sequential)] struct IoStatus {public IntPtr Status,Information;}
        [DllImport("ntdll.dll")]
        static extern int NtCreateFile(out SafeFileHandle handle,uint access,ref ObjectAttributes attributes,out IoStatus status,IntPtr allocation,uint fileAttributes,uint share,uint disposition,uint options,IntPtr ea,uint eaLength);
        sealed class HeldDirectory {
            internal string Path,Id;
            internal SafeFileHandle Handle;
        }
        readonly List<HeldDirectory> directories = new List<HeldDirectory>();
        readonly string leaf;
        bool disposed;
        static void Require(bool value){if(!value)throw new IOException("Exact native repair import path unavailable.");}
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
            if(h==null||h.IsInvalid){if(h!=null)h.Dispose();throw new IOException("Exact native repair import lease unavailable.");}
            return h;
        }
        private RepairPathFence(string path){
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
        public static RepairPathFence Hold(string path){return new RepairPathFence(path);}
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
        // The FILE_CREATE result is the child's retained original identity.
        // Independently hold each already-held parent identity without ever
        // reopening the new child as its source of authority.
        private RepairPathFence(string path,RepairPathFence parent,SafeFileHandle created){
            leaf=Canonical(path);
            try{
                Require(parent.Matches());
                foreach(HeldDirectory row in parent.directories){
                    SafeFileHandle h=OpenRead(row.Path,true);
                    try{
                        Require(Identity(h,row.Path,true)==row.Id);
                        directories.Add(new HeldDirectory{Path=row.Path,Id=row.Id,Handle=h});
                    }catch{h.Dispose();throw;}
                }
                directories.Add(new HeldDirectory{Path=leaf,Id=Identity(created,leaf,true),Handle=created});
                Require(Matches());
            }catch{Dispose();throw;}
        }
        public RepairPathFence CreateChild(string path,byte[] securityDescriptor){
            Require(Matches()&&String.Equals(Path.GetDirectoryName(Canonical(path)),leaf,StringComparison.OrdinalIgnoreCase));
            Require(securityDescriptor!=null&&securityDescriptor.Length>0&&securityDescriptor.Length<=65536);
            string name=Path.GetFileName(path);
            Require(!String.IsNullOrEmpty(name)&&name.Length<=255&&name!="."&&name!=".."&&!name.EndsWith("."));
            foreach(char ch in name)Require((ch>='a'&&ch<='z')||(ch>='A'&&ch<='Z')||(ch>='0'&&ch<='9')||ch=='.'||ch=='_'||ch=='-');
            IntPtr buffer=IntPtr.Zero,namePointer=IntPtr.Zero;
            SafeFileHandle created=null;
            SafeFileHandle parent=directories[directories.Count-1].Handle;
            bool added=false;
            GCHandle pinned=GCHandle.Alloc(securityDescriptor,GCHandleType.Pinned);
            try{
                buffer=Marshal.StringToHGlobalUni(name);
                var unicode=new UnicodeName{Length=(ushort)(name.Length*2),MaximumLength=(ushort)((name.Length+1)*2),Buffer=buffer};
                namePointer=Marshal.AllocHGlobal(Marshal.SizeOf(typeof(UnicodeName)));
                Marshal.StructureToPtr(unicode,namePointer,false);
                parent.DangerousAddRef(ref added);
                var attrs=new ObjectAttributes{Length=Marshal.SizeOf(typeof(ObjectAttributes)),RootDirectory=parent.DangerousGetHandle(),ObjectName=namePointer,Attributes=0x40,SecurityDescriptor=pinned.AddrOfPinnedObject()};
                IoStatus status;
                // GENERIC_READ + SYNCHRONIZE + list/read attributes, share
                // READ only, FILE_CREATE, DIRECTORY + synchronous nonalert
                // + OPEN_REPARSE_POINT. FILE_CREATED=2 is mandatory.
                int code=NtCreateFile(out created,0x80100081u,ref attrs,out status,IntPtr.Zero,0x10u,1u,2u,0x00200021u,IntPtr.Zero,0u);
                Require(code==0&&status.Information.ToInt64()==2L);
                Require(Matches());
                var result=new RepairPathFence(path,this,created);
                created=null; // original handle belongs to the retained child fence
                return result;
            }finally{
                if(created!=null)created.Dispose();
                if(added)parent.DangerousRelease();
                if(namePointer!=IntPtr.Zero)Marshal.FreeHGlobal(namePointer);
                if(buffer!=IntPtr.Zero)Marshal.FreeHGlobal(buffer);
                pinned.Free();
            }
        }
        public string FileIdentity(FileStream file,string path){
            Require(!disposed&&file!=null&&file.CanRead&&Matches());
            Require(String.Equals(Path.GetDirectoryName(Canonical(path)),leaf,StringComparison.OrdinalIgnoreCase));
            Require(String.Equals(file.Name,path,StringComparison.OrdinalIgnoreCase));
            return Identity(file.SafeFileHandle,path,false);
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
}
