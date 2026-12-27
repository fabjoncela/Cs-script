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
    internal static class Installed271ProcessTree {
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
    internal static class NativeInstalled271Capture {
        internal static readonly string[][] Rows = {
            new [] {"launcher/control-center/native/NativeInstalled271Adapter.ps1", "22225", "3f2e89e287f7f843563b5130c70dd474b4fcee784fb84d41c46eeeb6cde3c394"},
            new [] {"launcher/control-center/CafeControlCenterInstall.psm1", "31497", "4c0f74be6d71e2bc1e9cad4eeca56479b28237dc708cdfa712a53f8cbb894be9"},
            new [] {"launcher/control-center/CafeControlCenterIndependentProof.psm1", "11023", "9ddea40ced3b4cc4eda9ee0ffdc84504ffe17f10c9208a246c721ea3ca796386"},
            new [] {"launcher/control-center/CafeCenterInstalled271ReceiptReview.psm1", "4934", "8706db4045ce56e72741144ad872318fd0456bc444bfe8817657ccb662fb9ec3"},
            new [] {"launcher/control-center/CafeControlCenterHomeStatusConsumerReview.ps1", "3504", "ffd7d6b0f01bfb3cddcb581bd92f5bd574660f546010b9fb3b8d89f0e197b619"},
            new [] {"launcher/control-center/CafeControlCenterHomeStatusTransportReview.ps1", "8431", "2d32973629e1124b04cedd0204f4364b1961f3dc668c2860212b64e816b47bbf"},
            new [] {"launcher/managed/CafeManagedInstallerAttestation.psm1", "10120", "1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178"},
            new [] {"launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1", "56577", "3751bbb5bf5e8e9536db00f469a2545a58c8ef8e61bc1208be86d4d759a65bb3"},
            new [] {"launcher/managed/CafeManagedGitHubReleaseLocator.psm1", "7310", "0b558d1efc9dd3d7d1db091a2c344e1e1c827bc4193e70495298c16377b79398"},
            new [] {"home-remote/managed/CafeManagedCore.psm1", "25939", "a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e"},
            new [] {"home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1", "17614", "440a310fb842ad7593b490d4aa0c62223a4b58353a312436fee1e719c057ff60"},
            new [] {"proof/Home17/control-center-proof.jsonl", "11989", "f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa"},
            new [] {"proof/Home19/control-center-proof.jsonl", "11828", "0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db"},
            new [] {"proof/Independent20/control-center-proof.jsonl", "12402", "de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d"},
            new [] {"proof/HomeController266/controller-proof.jsonl", "11683", "2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1"},
            new [] {"proof/HomeRuntime271/cafe-home-runtime.manifest.json", "382", "be4501b8788d0549b378e1ff278910228a39a461b037928c6b7743c13cdfe530"},
            new [] {"proof/HomeRuntime271/cafe-home-runtime.zip", "310916", "459ac1dc953704ec48164ef0016f37a68f35a18e24e4438265d744fe79b1b3b2"},
            new [] {"proof/HomeRuntime271/runtime-proof.jsonl", "12070", "d17884e66acf05207263533dd8326c5bc1d301088ceadbc2c0b365de6503e1eb"},
            new [] {"launcher/control-center/native/installed-proof-271.review.json", "1370", "5bd0accad076812b25c427077c408cf6549e46f7ba18deb4515e384489045dfc"},
        };
        private static string AdapterPath = "launcher/control-center/native/NativeInstalled271Adapter.ps1";
        [STAThread]
        private static int Main(string[] args) {
            if (args.Length != 1) return 64;
            if (args[0] == "--verify-fixed-bundle") {
                try { VerifyFixedClosure(Assembly.GetExecutingAssembly()); Console.WriteLine("InstalledProofBundleVerifiedReviewOnly"); return 0; } catch { return 66; }
            }
            if (args[0] != "--verify-installed") return 64;
            return Run(Assembly.GetExecutingAssembly());
        }


        // The exact manifest is itself in the embedded resource closure.
        // The manifest's source-closure digest covers all other materialized
        // paths/lengths/hashes (native compiled source is attested separately).
        internal static void VerifyFixedClosure(Assembly assembly) {
            var resources=ReviewResourceClosure.ReadFixed(assembly,Rows);
            const string manifestPath="launcher/control-center/native/installed-proof-271.review.json";
            var lines=new System.Collections.Generic.List<string>();
            foreach(string[] row in Rows) if(row[0]!=manifestPath) lines.Add(String.Join("|",row));
            lines.Sort(StringComparer.Ordinal);
            byte[] bytes=System.Text.Encoding.ASCII.GetBytes(String.Join("\n",lines)+"\n");
            string digest;
            using(var sha=System.Security.Cryptography.SHA256.Create()) digest=BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();
            string manifest=new System.Text.UTF8Encoding(false,true).GetString(resources[manifestPath]);
            if(digest!="4ae8366568b7047c0317dc6342f05f5c136861a85776071b292a1f51e980c03a" || !manifest.EndsWith("\"hostClosureSha256\":\""+digest+"\"}",StringComparison.Ordinal))
                throw new InvalidDataException("Installed proof closure mismatch.");
        }

        // The same closed installed-only output, not a readiness or lease token.
        internal static bool IsFreshInstalledReceipt(string response) {
            if(response==null || response.Length>256) return false;
            var m=System.Text.RegularExpressions.Regex.Match(response, @"\A\{""schema"":1,""status"":""InstalledProofOnlyV1"",""runtime"":""2026\.12\.27\.1"",""agent"":""2026\.12\.27\.1"",""controller"":""2026\.12\.26\.6"",""observedUtcTicks"":([1-9][0-9]{17})\}\r\n\z");
            long observed;
            if(!m.Success || !Int64.TryParse(m.Groups[1].Value,System.Globalization.NumberStyles.None,System.Globalization.CultureInfo.InvariantCulture,out observed)) return false;
            long now=DateTime.UtcNow.Ticks;
            return observed<=now && now-observed<=TimeSpan.FromSeconds(15).Ticks;
        }
        internal static bool IsClosedUnavailableReceipt(string response) {
            return response!=null && response.Length<=256 && System.Text.RegularExpressions.Regex.IsMatch(response,
                @"\A\{""schema"":1,""status"":""InstalledProofUnavailable"",""reason"":""(?:OwnerDesktop|Mode|IndependentState|CompanionProofs|ControllerProof|RuntimeProof|RetainedProof|BoundScope|CommitSnapshot|StatusTransport|ScopeFence|ScopeRecheck|Projection)""\}\r\n\z");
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
                        Console.WriteLine("{\"schema\":1,\"status\":\"InstalledProofUnavailable\"}");
                        return 69;
                    }
                }
                if (!Installed271ProcessTree.TryEnter()) return 70;
                using (var held=new HeldReviewResources(assembly,Rows)) {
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
                    using (var child=Process.Start(info)) {
                        char[] errorBuffer=new char[1], buffer=new char[257];
                        var err=child.StandardError.ReadAsync(errorBuffer,0,1);
                        int count=0;
                        while (count<buffer.Length) {
                            int left=120000-(int)clock.ElapsedMilliseconds;
                            if(left<=0) return 70;
                            var read=child.StandardOutput.ReadAsync(buffer,count,buffer.Length-count);
                            if(!read.Wait(left)) return 70;
                            if(read.Result==0) break;
                            count+=read.Result;
                        }
                        int remaining=120000-(int)clock.ElapsedMilliseconds;
                        if(count>256 || remaining<=0 || !child.WaitForExit(remaining)) return 70;
                        remaining=120000-(int)clock.ElapsedMilliseconds;
                        if(remaining<=0 || !err.Wait(remaining) || err.Result!=0) return 70;
                        string response=new string(buffer,0,count);
                        if(child.ExitCode==0 && IsFreshInstalledReceipt(response)) {Console.WriteLine(response.Substring(0,response.Length-2)); return 0;}
                        if(child.ExitCode==71 && IsClosedUnavailableReceipt(response)) {Console.WriteLine(response.Substring(0,response.Length-2)); return 71;}
                        Console.WriteLine("{\"schema\":1,\"status\":\"InstalledProofUnavailable\"}"); return 71;
                    }
                }
            } catch { Console.WriteLine("{\"schema\":1,\"status\":\"InstalledProofUnavailable\"}"); return 72; }
        }
    }
}
