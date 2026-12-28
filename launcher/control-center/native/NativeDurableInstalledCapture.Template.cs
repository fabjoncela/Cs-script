using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Runtime.InteropServices;

namespace CafeLauncher.CenterNative {
    // Only the independently verified build-only host may be launched by a
    // future trusted installer. The resource closure cannot attest itself.
    // This fixed installed-only operation runs the exact reviewed capture source; it
    // never requests consent or writes a production selection/receipt.
    internal static class DurableInstalledProcessTree {
        private const uint KillOnClose = 0x00002000;
        private const int ExtendedLimitInformation = 9;
        // Deliberately retained as a raw handle for process lifetime. Closing
        // a kill-on-close job from within its own member could terminate
        // the wrapper before it reports its exit. OS closes it on exit.
        private static IntPtr lifetimeJob;

        [StructLayout(LayoutKind.Sequential)]
        private struct BasicLimits {
            internal long PerProcessUserTimeLimit, PerJobUserTimeLimit;
            internal uint LimitFlags;
            internal UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
            internal uint ActiveProcessLimit;
            internal UIntPtr Affinity;
            internal uint PriorityClass, SchedulingClass;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct IoCounters {
            internal ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
            internal ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct ExtendedLimits {
            internal BasicLimits BasicLimitInformation;
            internal IoCounters IoInfo;
            internal UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
        }

        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetInformationJobObject(IntPtr job, int informationClass, ref ExtendedLimits info, uint length);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")]
        private static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CloseHandle(IntPtr handle);

        internal static bool TryEnter() {
            if (lifetimeJob != IntPtr.Zero) return false;
            IntPtr job = IntPtr.Zero;
            try {
                job = CreateJobObject(IntPtr.Zero, null); // default non-inheritable handle
                if (job == IntPtr.Zero) return false;
                ExtendedLimits limits = new ExtendedLimits();
                // No BREAKAWAY_OK or SILENT_BREAKAWAY_OK.
                limits.BasicLimitInformation.LimitFlags = KillOnClose;
                if (!SetInformationJobObject(job, ExtendedLimitInformation, ref limits, (uint)Marshal.SizeOf(typeof(ExtendedLimits))) ||
                    !AssignProcessToJobObject(job, GetCurrentProcess())) return false;
                lifetimeJob = job;
                job = IntPtr.Zero;
                return true;
            } catch { return false; }
            finally { if (job != IntPtr.Zero) CloseHandle(job); }
        }
    }
    internal static class NativeDurableInstalledCapture {
        internal static readonly string[][] Rows = {
            /*DURABLE_EXACT_ROWS*/
        };
        private static string AdapterPath = "launcher/control-center/native/NativeDurableInstalledAdapter.ps1";
        [STAThread]
        private static int Main(string[] args) {
            if (args.Length != 1) return 64;
            if (args[0] == "--verify-fixed-bundle") {
                try { VerifyFixedClosure(Assembly.GetExecutingAssembly()); Console.WriteLine("DurableInstalledProofBundleVerifiedReviewOnly"); return 0; } catch { return 66; }
            }
            if (args[0] != "--verify-durable-installed-selection") return 64;
            return Run(Assembly.GetExecutingAssembly());
        }


        // The exact manifest is itself in the embedded resource closure.
        // The manifest's source-closure digest covers all other materialized
        // paths/lengths/hashes (native compiled source is attested separately).
        internal static void VerifyFixedClosure(Assembly assembly) {
            var resources=ReviewResourceClosure.ReadFixed(assembly,Rows);
            const string manifestPath="launcher/control-center/native/durable-installed.review.json";
            var lines=new System.Collections.Generic.List<string>();
            foreach(string[] row in Rows) if(row[0]!=manifestPath) lines.Add(String.Join("|",row));
            lines.Sort(StringComparer.Ordinal);
            byte[] bytes=System.Text.Encoding.ASCII.GetBytes(String.Join("\n",lines)+"\n");
            string digest;
            using(var sha=System.Security.Cryptography.SHA256.Create()) digest=BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();
            string manifest=new System.Text.UTF8Encoding(false,true).GetString(resources[manifestPath]);
            if(digest!="DURABLE_EXACT_CLOSURE" || !manifest.EndsWith("\"hostClosureSha256\":\""+digest+"\"}",StringComparison.Ordinal))
                throw new InvalidDataException("Installed proof closure mismatch.");
        }

        // The same closed installed-only output, not a readiness or lease token.
        internal static bool IsFreshInstalledReceipt(string response) {
            if(response==null || response.Length>256) return false;
            var m=System.Text.RegularExpressions.Regex.Match(response, @"\A\{""schema"":1,""status"":""DurableInstalledActiveSelectionProofOnlyV1"",""runtime"":""([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})"",""agent"":""\1"",""controller"":""2026\.12\.26\.6"",""nativeStatus"":""Unknown"",""observedUtcTicks"":([1-9][0-9]{17})\}\r\n\z");
            DateTime versionDate;
            long observed;
            if(!m.Success || !DateTime.TryParseExact(m.Groups[1].Value.Substring(0,10),"yyyy.MM.dd",System.Globalization.CultureInfo.InvariantCulture,System.Globalization.DateTimeStyles.None,out versionDate) || !Int64.TryParse(m.Groups[2].Value,System.Globalization.NumberStyles.None,System.Globalization.CultureInfo.InvariantCulture,out observed)) return false;
            long now=DateTime.UtcNow.Ticks;
            return observed<=now && now-observed<=TimeSpan.FromSeconds(15).Ticks;
        }
        internal static bool IsClosedUnavailableReceipt(string response) {
            return response!=null && response.Length<=256 && System.Text.RegularExpressions.Regex.IsMatch(response,
                @"\A\{""schema"":1,""status"":""DurableInstalledStatusUnavailable"",""reason"":""(?:OwnerScope|ActivityBusy|SelectionUnavailable|ImmutableReleaseUnavailable|RetainedProofUnavailable|ScopeChanged|SelectionChanged|CaptureExpired|ProjectionUnavailable)""\}\r\n\z");
        }
        private static string Quote(string value) {
            if (String.IsNullOrEmpty(value) || value.IndexOf('"') >= 0 || value.IndexOf('\r') >= 0 || value.IndexOf('\n') >= 0)
                throw new InvalidDataException("Unsafe fixed argument.");
            return "\"" + value + "\"";
        }

        private static string FixedPath(string root, string relative) {
            string path = Path.GetFullPath(Path.Combine(root,relative.Replace('/',Path.DirectorySeparatorChar)));
            if (!path.StartsWith(root + Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Resource path escaped.");
            return path;
        }

        private static void RequireSafeExecutable(string path) {
            if (Path.GetFullPath(path) != path || new DriveInfo(Path.GetPathRoot(path)).DriveType != DriveType.Fixed)
                throw new InvalidDataException("Unsafe fixed interpreter.");
            for (string current=path; current!=null; current=Path.GetDirectoryName(current)) {
                var attrs=File.GetAttributes(current);
                if ((attrs & FileAttributes.ReparsePoint)!=0 ||
                    ((attrs & FileAttributes.Directory)!=0)!=(current!=path))
                    throw new InvalidDataException("Redirected interpreter.");
            }
        }

        internal static int Run(Assembly assembly) {
            try {
                // Check fixed proof and source closure before asking anything
                // about the actual Windows owner or installed state.
                VerifyFixedClosure(assembly);
                using (var owner=WindowsIdentity.GetCurrent()) {
                    var principal=new WindowsPrincipal(owner);
                    if (!Environment.UserInteractive || Environment.GetEnvironmentVariable("CAFE_LAUNCHER_TEST_MODE")=="1" ||
                        !owner.IsAuthenticated || owner.User==null || owner.IsSystem ||
                        principal.IsInRole(WindowsBuiltInRole.Administrator) || Process.GetCurrentProcess().SessionId==0) {
                        Console.WriteLine("{\"schema\":1,\"status\":\"DurableInstalledStatusUnavailable\",\"reason\":\"OwnerScope\"}");
                        return 69;
                    }
                }
                if (!DurableInstalledProcessTree.TryEnter()) return 70;
                using (var selectedImage=new FileStream(assembly.Location,FileMode.Open,FileAccess.Read,FileShare.Read))
                using (var held=new HeldReviewResources(assembly,Rows))
                using (var bundleFence=DurableInstalledSelectionBundleFence.Hold(held.Root,Rows)) {
                    RequireSafeExecutable(assembly.Location);
                    if(selectedImage.Length<1 || selectedImage.Length>4*1024*1024) return 72;
                    string selectedSha;
                    using (var sha=System.Security.Cryptography.SHA256.Create()) selectedSha=BitConverter.ToString(sha.ComputeHash(selectedImage)).Replace("-","").ToLowerInvariant();
                    selectedImage.Position=0;
                    string root=held.Root;
                    string system=Environment.SystemDirectory;
                    string powershell=Path.Combine(system,"WindowsPowerShell","v1.0","powershell.exe");
                    RequireSafeExecutable(powershell);
                    string script=FixedPath(root,AdapterPath);
                    string args="-NoProfile -NonInteractive -STA -File "+Quote(script);
                    var info=new ProcessStartInfo(powershell,args) {
                        WorkingDirectory=root,UseShellExecute=false,CreateNoWindow=true,
                        RedirectStandardOutput=true,RedirectStandardError=true
                    };
                    // Derive bounded Windows paths rather than preserve
                    // arbitrary inherited module, token, loader or test env.
                    string windows=Path.GetDirectoryName(system);
                    string programFiles=Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
                    var env=info.EnvironmentVariables;
                    env.Clear();
                    env["CAFE_CENTER_SELECTION_NATIVE_PATH"]=assembly.Location;
                    env["CAFE_CENTER_SELECTION_NATIVE_SHA256"]=selectedSha;
                    env["SystemRoot"]=windows;
                    env["WINDIR"]=windows;
                    env["SystemDrive"]=Path.GetPathRoot(windows).TrimEnd(Path.DirectorySeparatorChar);
                    env["ProgramFiles"]=programFiles;
                    env["ProgramData"]=Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
                    env["USERPROFILE"]=Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
                    env["LOCALAPPDATA"]=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    env["APPDATA"]=Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                    env["TEMP"]=root;
                    env["TMP"]=root;
                    env["PATH"]=system+";"+windows+";"+Path.GetDirectoryName(powershell);
                    env["PSModulePath"]=Path.Combine(system,"WindowsPowerShell","v1.0","Modules")+";"+
                        Path.Combine(programFiles,"WindowsPowerShell","Modules");
                    info.StandardOutputEncoding = new System.Text.UTF8Encoding(false,true);
                    info.StandardErrorEncoding = new System.Text.UTF8Encoding(false,true);
                    Stopwatch clock=Stopwatch.StartNew();
                    if(!bundleFence.Matches()) return 72;
                    using (var child=Process.Start(info)) {
                        char[] errorBuffer=new char[1], buffer=new char[257];
                        var err=child.StandardError.ReadAsync(errorBuffer,0,1);
                        int count=0;
                        while (count<buffer.Length) {
                            int left=65000-(int)clock.ElapsedMilliseconds;
                            if(left<=0) return 70;
                            var read=child.StandardOutput.ReadAsync(buffer,count,buffer.Length-count);
                            if(!read.Wait(left)) return 70;
                            if(read.Result==0) break;
                            count+=read.Result;
                        }
                        int remaining=65000-(int)clock.ElapsedMilliseconds;
                        if(count>256 || remaining<=0 || !child.WaitForExit(remaining)) return 70;
                        remaining=65000-(int)clock.ElapsedMilliseconds;
                        if(remaining<=0 || !err.Wait(remaining) || err.Result!=0) return 70;
                        if(!bundleFence.Matches()) return 72;
                        string response=new string(buffer,0,count);
                        if(child.ExitCode==0 && IsFreshInstalledReceipt(response)) {Console.WriteLine(response.Substring(0,response.Length-2)); return 0;}
                        if(child.ExitCode==71 && IsClosedUnavailableReceipt(response)) {Console.WriteLine(response.Substring(0,response.Length-2)); return 71;}
                        Console.WriteLine("{\"schema\":1,\"status\":\"DurableInstalledStatusUnavailable\",\"reason\":\"OwnerScope\"}"); return 71;
                    }
                }
            } catch { Console.WriteLine("{\"schema\":1,\"status\":\"DurableInstalledStatusUnavailable\",\"reason\":\"OwnerScope\"}"); return 72; }
        }
    }
}
