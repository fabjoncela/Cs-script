using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Runtime.InteropServices;

namespace CafeLauncher.CenterNative {
    // Same fixed process-tree containment as the existing native owner observer.
    // Disconnected build-only source; there is no Stage or activation command.
    internal static class StarterPreservationProcessTree {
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
    internal static class NativeStarterPreservationObserver {
        internal static readonly string[][] Rows = {
            new [] {"home-remote/managed/native/NativeStarterPreservationAdapter.ps1", "13953", "d5d0e0bd3515992ec1b210d9e84dbc0be6e8cfec5b0c4f3a485163bfb27a1609"},
            new [] {"home-remote/managed/CafeStarterPreservationPreflightReview.psm1", "22752", "efbf340e97b474a61a636fe8d4cc0b839fdef3319bd63ceae6935b973f00a300"},
            new [] {"home-remote/managed/CafeManagedGitHubHomeSignIn.psm1", "296986", "de010005b5b675c6d97c5e592db27080f4e1a31203464c1591ae116efd107022"},
            new [] {"home-remote/managed/CafeManagedCore.psm1", "25939", "a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e"},
            new [] {"home-remote/managed/CafeManagedBootstrapProvision.psm1", "27209", "c4822639eafbafa448d10aa0e630203a829ace5eae8df78fa023339c1413c349"},
            new [] {"home-remote/managed/CafeManagedGitHubStarterFirstEnrollment.psm1", "25883", "6210a6158ba9ce2dc2eec6a120dc7a9bbb1cc7f43fe7ec7985efa44d607c6acc"},
            new [] {"home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1", "17614", "440a310fb842ad7593b490d4aa0c62223a4b58353a312436fee1e719c057ff60"},
            new [] {"home-remote/managed/CafeManagedHomeSignInTaskRoute.psm1", "55810", "1fc1d980e28605852a2ed49fa72784b4940ef4492648b7b0d4f026c0eed15b1e"},
            new [] {"home-remote/managed/CafeManagedSupervisor.psm1", "21644", "305276a70ef0d9085c0e2e66e692b788637c20c9f13ff589cead5ab39e23f867"},
            new [] {"home-remote/managed/CafeManagedWindowsLifecycle.psm1", "56666", "16f935e8ff617db1fb828e0118078c1ecc2e6a14c3a5d1b839ce3264ecdec1e4"},
            new [] {"home-remote/managed/CafeManagedGitHubHomeUpdateState.psm1", "9158", "f2248ca7b7a8335dac73dffaf043dab67d4b6b4c0a97b4d36b44c08c458d99f8"},
            new [] {"home-remote/managed/CafeManagedHomeSessionObservation.psm1", "3710", "779f1bc8115e51aa719c82c1701aaea6ba62192914b53d44e4c16858b698b3a7"},
            new [] {"home-remote/managed/CafeManagedGitHub.psm1", "9688", "d6bd209efe553078991bad0c2cd0658accaf4e882c08323eec8e7c9c88501ad0"},
            new [] {"home-remote/managed/CafeManagedMigration.psm1", "20220", "82a1311fcabc44eec1e16b80ac8eb8453cc9285be678dcb800c9294914e2fbf1"},
            new [] {"home-remote/start-broker-review/CafeHomeStartBrokerEnrollment.psm1", "12601", "82da627b612213835b13c765a9c96dcba14aecbf3d5cb1f249765a5566dca392"},
            new [] {"launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1", "56577", "3751bbb5bf5e8e9536db00f469a2545a58c8ef8e61bc1208be86d4d759a65bb3"},
            new [] {"launcher/managed/CafeManagedInstallerAttestation.psm1", "10120", "1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178"},
            new [] {"launcher/managed/CafeManagedGitHubReleaseLocator.psm1", "7310", "0b558d1efc9dd3d7d1db091a2c344e1e1c827bc4193e70495298c16377b79398"},
            new [] {"launcher/control-center/CafeControlCenterHomeStatusConsumerReview.ps1", "3504", "ffd7d6b0f01bfb3cddcb581bd92f5bd574660f546010b9fb3b8d89f0e197b619"},
            new [] {"launcher/control-center/CafeControlCenterHomeStatusTransportReview.ps1", "8431", "2d32973629e1124b04cedd0204f4364b1961f3dc668c2860212b64e816b47bbf"},
            new [] {"proof/HomeController266/controller-proof.jsonl", "11683", "2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1"},
        };
        private const string AdapterPath = "home-remote/managed/native/NativeStarterPreservationAdapter.ps1";
        [STAThread]
        private static int Main(string[] args) {
            if (args.Length != 1) return 64;
            if (args[0] == "--verify-fixed-bundle") {
                try { ReviewResourceClosure.ReadFixed(Assembly.GetExecutingAssembly(),Rows); Console.WriteLine("StarterPreservationBundleVerifiedNoAuthority"); return 0; } catch { return 66; }
            }
            if (args[0] != "--verify-starter-preservation") return 64;
            return Run(Assembly.GetExecutingAssembly());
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

        // Exact bounded protocol. Unrecognized output is never echoed.
        private static bool IsDeferredObservation(int exitCode, string response) {
            if (exitCode != 71 || response == null) return false;
            const string prefix = "StarterPreservationDeferredNoAuthority:";
            const string suffix = "\r\n";
            if (!response.StartsWith(prefix,StringComparison.Ordinal) ||
                !response.EndsWith(suffix,StringComparison.Ordinal)) return false;
            string stage = response.Substring(prefix.Length,response.Length-prefix.Length-suffix.Length);
            switch(stage) {
                case "OldStatus":
                case "HeldBoot":
                case "ConsentDeclined":
                case "ConsentMalformed":
                case "LocalNativeBootUnavailableNoAuthority":
                case "LocalNativeOwnerUnavailableNoAuthority":
                case "LocalNativeBootChangedNoAuthority":
                case "LocalNativeFenceUnavailableNoAuthority":
                case "LocalNativeControllerChangedNoAuthority":
                case "LocalNativeQuiescenceUnavailableNoAuthority":
                case "LocalNativeEvidenceUnavailableNoAuthority":
                case "LocalNoAuthority":
                case "LocalInventoryRefused":
                case "LocalPublicEvidenceRefused":
                case "LocalProtectedEvidenceRefused":
                case "LocalEvidenceChanged":
                case "LocalEvidenceUnavailable":
                case "LocalBackendObservationUnavailableNoAuthority":
                case "FinalNativeBootUnavailableNoAuthority":
                case "FinalNativeOwnerUnavailableNoAuthority":
                case "FinalNativeBootChangedNoAuthority":
                case "FinalNativeFenceUnavailableNoAuthority":
                case "FinalNativeControllerChangedNoAuthority":
                case "FinalNativeQuiescenceUnavailableNoAuthority":
                case "FinalNativeEvidenceUnavailableNoAuthority":
                case "FinalNoAuthority":
                case "FinalInventoryRefused":
                case "FinalPublicEvidenceRefused":
                case "FinalProtectedEvidenceRefused":
                case "FinalEvidenceChanged":
                case "FinalEvidenceUnavailable":
                case "FinalBackendObservationUnavailableNoAuthority":
                case "LocalUnknown":
                case "FinalUnknown":
                case "OldStatusHomeStatusUnavailable":
                case "OldStatusHomeRecoveryRequired":
                case "OldStatusHomeRouteChanged":
                case "OldStatusHomeStateChanged":
                case "OldStatusVersionMismatch":
                case "HeldBootNotAuthorized":
                case "HeldBootRecoveryRequired":
                case "HeldBootNoGitHubEnrollment":
                case "HeldBootStartupRouteChanged":
                case "HeldBootRuntimeNotVerified":
                case "LocalNativeQuiescenceSeedRejected":
                case "LocalNativeQuiescenceAgentGateUnavailable":
                case "LocalNativeQuiescenceRecoveryMarkerGateRefused":
                case "LocalNativeQuiescenceBrokerGateRefused":
                case "LocalNativeQuiescenceTaskPresent":
                case "LocalNativeQuiescenceTaskUnknown":
                case "LocalNativeQuiescenceMigrationGateRefused":
                case "FinalNativeQuiescenceSeedRejected":
                case "FinalNativeQuiescenceAgentGateUnavailable":
                case "FinalNativeQuiescenceRecoveryMarkerGateRefused":
                case "FinalNativeQuiescenceBrokerGateRefused":
                case "FinalNativeQuiescenceTaskPresent":
                case "FinalNativeQuiescenceTaskUnknown":
                case "FinalNativeQuiescenceMigrationGateRefused":
                    return true;
                default: return false;
            }
        }

        internal static int Run(Assembly assembly) {
            try {
                // Check fixed proof and source closure before asking anything
                // about the actual Windows owner or installed state.
                ReviewResourceClosure.ReadFixed(assembly,Rows);
                using (var owner=WindowsIdentity.GetCurrent()) {
                    var principal=new WindowsPrincipal(owner);
                    if (!Environment.UserInteractive || Environment.GetEnvironmentVariable("CAFE_LAUNCHER_TEST_MODE")=="1" ||
                        !owner.IsAuthenticated || owner.User==null || owner.IsSystem ||
                        principal.IsInRole(WindowsBuiltInRole.Administrator) || Process.GetCurrentProcess().SessionId==0) {
                        Console.WriteLine("StarterPreservationWrongSession");
                        return 69;
                    }
                }
                if (!StarterPreservationProcessTree.TryEnter()) return 70;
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
                        char[] errorBuffer=new char[1], buffer=new char[129];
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
                        if(count>128 || remaining<=0 || !child.WaitForExit(remaining)) return 70;
                        remaining=120000-(int)clock.ElapsedMilliseconds;
                        if(remaining<=0 || !err.Wait(remaining) || err.Result!=0) return 70;
                        string response=new string(buffer,0,count);
                        if(child.ExitCode==0 && response=="StarterPreservationPreflightOnly\r\n") {Console.WriteLine("StarterPreservationPreflightOnly"); return 0;}
                        if(IsDeferredObservation(child.ExitCode,response)) {Console.Write(response); return 71;}
                        Console.WriteLine("StarterPreservationRefusedNoAuthority"); return 72;
                    }
                }
            } catch { Console.WriteLine("StarterPreservationRefusedNoAuthority"); return 72; }
        }
    }
}
