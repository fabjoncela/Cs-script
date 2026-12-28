// Disposable Windows sharing test for the installed-selection import fence.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using CafeLauncher.CenterNative;

internal static class InstalledSelectionPathFenceFixture {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern IntPtr CreateFile(string path, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    [return:MarshalAs(UnmanagedType.Bool)] static extern bool DeleteFile(string path);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    [return:MarshalAs(UnmanagedType.Bool)] static extern bool MoveFileEx(string source, string target, uint flags);
    [DllImport("kernel32.dll", SetLastError=true)]
    [return:MarshalAs(UnmanagedType.Bool)] static extern bool CloseHandle(IntPtr handle);

    static void Need(bool ok, string message) { if (!ok) throw new InvalidOperationException(message); }
    static void SharingViolation(bool succeeded, string operation) {
        int error=Marshal.GetLastWin32Error();
        Need(!succeeded && error==32, operation+" did not fail with sharing violation ("+error+").");
    }
    static void ExpectBundleRefusal(Func<InstalledSelectionBundleFence> open, string scenario) {
        bool refused=false;
        try { using(var held=open()) { } } catch(IOException) { refused=true; }
        Need(refused, scenario+" unexpectedly accepted.");
    }
    static void CheckBundleCounts(string root) {
        string dir=Path.Combine(root,"bundle");
        Need(!Directory.Exists(dir),"Bundle fixture root must be new.");
        Directory.CreateDirectory(dir);
        var rows21=new string[21][];
        for(int i=0;i<21;i++) {
            string name="row-"+i.ToString("D2")+".bin";
            byte[] data=System.Text.Encoding.ASCII.GetBytes("disposable fence row "+i.ToString("D2"));
            File.WriteAllBytes(Path.Combine(dir,name),data);
            using(var sha=System.Security.Cryptography.SHA256.Create()) {
                rows21[i]=new[]{name,data.Length.ToString(),BitConverter.ToString(sha.ComputeHash(data)).Replace("-","").ToLowerInvariant()};
            }
        }
        var rows20=new string[20][];
        Array.Copy(rows21,rows20,20);
        using(var held=InstalledSelectionBundleFence.Hold(dir,rows20)) Need(held.Matches(),"Historical 20-row bundle must remain valid.");
        using(var held=InstalledSelectionBundleFence.HoldStatusOnly(dir,rows21)) {
            Need(held.Matches(),"Exact selected status-only 21-row bundle must hold.");
            string last=Path.Combine(dir,rows21[20][0]);
            SharingViolation(DeleteFile(last),"Competing 21st-row deletion");
            Need(held.Matches(),"Status-only bundle changed after refused deletion.");
        }
        ExpectBundleRefusal(()=>InstalledSelectionBundleFence.Hold(dir,rows21),"Historical 21-row capability");
        ExpectBundleRefusal(()=>InstalledSelectionBundleFence.HoldStatusOnly(dir,rows20),"Status-only 20-row capability");
        var duplicate=(string[][])rows21.Clone();duplicate[20]=rows21[0];
        ExpectBundleRefusal(()=>InstalledSelectionBundleFence.HoldStatusOnly(dir,duplicate),"Duplicate 21st row");
        var wrong=(string[][])rows21.Clone();wrong[20]=(string[])rows21[20].Clone();wrong[20][2]=new string('0',64);
        ExpectBundleRefusal(()=>InstalledSelectionBundleFence.HoldStatusOnly(dir,wrong),"Tampered 21st digest");
        File.Delete(Path.Combine(dir,rows21[20][0]));
        ExpectBundleRefusal(()=>InstalledSelectionBundleFence.HoldStatusOnly(dir,rows21),"Missing 21st row");
        Console.WriteLine("PASS: exact 20-row historical and 21-row status-only capability fences; crossed counts, duplicate, tampered, absent rows refused.");
    }
    static void Main(string[] args) {
        Need(args.Length==1 && Path.IsPathRooted(args[0]), "Disposable root argument required.");
        string root=Path.GetFullPath(args[0]);
        Need(root==args[0] && Directory.Exists(root), "Existing canonical disposable root required.");
        string temp=Path.GetFullPath(Path.GetTempPath()).TrimEnd(Path.DirectorySeparatorChar);
        Need(String.Equals(Path.GetDirectoryName(root),temp,StringComparison.OrdinalIgnoreCase) &&
            Regex.IsMatch(Path.GetFileName(root),@"\ACafeInstalledSelectionFenceFixture-[a-f0-9]{32}\z") &&
            (File.GetAttributes(root)&FileAttributes.ReparsePoint)==0,
            "Exact non-reparse disposable temp root required.");
        string ancestor=Path.Combine(root,"ancestor");
        string moved=Path.Combine(root,"ancestor-moved");
        Need(!Directory.Exists(ancestor) && !Directory.Exists(moved), "Disposable fixture root must be empty.");
        string leaf=Path.Combine(ancestor,"leaf");
        Directory.CreateDirectory(leaf);
        string file=Path.Combine(leaf,"module.psm1");
        File.WriteAllText(file,"disposable fixture");
        using(var fence=InstalledSelectionPathFence.Hold(leaf)) {
            using(var held=new FileStream(file,FileMode.Open,FileAccess.Read,FileShare.Read)) {
                Need(fence.Matches() && fence.ExactFile(held,file), "Initial held selection did not match.");
                IntPtr writer=CreateFile(file,0x40000000u,7u,IntPtr.Zero,3u,0u,IntPtr.Zero);
                bool opened=writer!=new IntPtr(-1);
                if(opened) CloseHandle(writer);
                SharingViolation(opened,"Competing file writer");
                SharingViolation(DeleteFile(file),"Competing file delete");
                Need(fence.Matches() && fence.ExactFile(held,file), "Held selection changed after refused file operations.");
            }
            // The file handle is closed here: only the pathname fence can
            // prevent the ancestor directory rename.
            SharingViolation(MoveFileEx(ancestor,moved,0),"Competing ancestor rename");
            Need(fence.Matches(), "Held pathname changed after refused ancestor rename.");
        }
        Directory.Move(ancestor,moved);
        Need(File.Exists(Path.Combine(moved,"leaf","module.psm1")), "Rename did not succeed after release.");
        Console.WriteLine("PASS: held native selection refuses competing write, delete, and ancestor rename; rename succeeds after release.");
        CheckBundleCounts(root);
    }
}
