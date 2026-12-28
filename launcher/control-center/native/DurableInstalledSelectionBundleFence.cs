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

}
