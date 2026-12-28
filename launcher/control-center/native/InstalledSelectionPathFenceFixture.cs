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
    }
}
