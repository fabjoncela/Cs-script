using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text.RegularExpressions;
#if CAFE_DESKTOP_STAGING_FIXTURE || CAFE_DESKTOP_STAGING_REVIEW
using System.Threading.Tasks;
#endif

namespace CafeLauncher.HomeController {
    // Dedicated read-only host lifetime. Assign this exact current wrapper
    // to an unnamed non-inheritable job *before* any child is started. All
    // subsequent children/grandchildren inherit the job at creation, so no
    // race to attach a running process and no arbitrary process ID exists.
    internal static class HomeStatusProcessTree {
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
    internal static class Program {
        private const string ResourcePrefix = "CafeHomeController.";
        internal const string ScriptName = "Invoke-CafeManagedHomeController.ps1";

        [STAThread]
        private static int Main(string[] args) {
            if (args.Length != 1) return 64;
            string operation;
            switch (args[0]) {
                case "--home-migrate": operation = "HomeMigrate"; break;
                case "--home-sign-in": operation = "HomeSignIn"; break;
                case "--home-starter": operation = "HomeStarter"; break;
                case "--home-desktop": operation = "HomeDesktop"; break;
                case "--home-status": operation = "HomeStatus"; break;
                case "--scheduled": operation = "Scheduled"; break; // CafeManagedTaskPlan contract.
                default: return 64;
            }

            Stopwatch bootClock = Stopwatch.StartNew();
            WindowsIdentity identity;
            string local;
            try {
                identity = WindowsIdentity.GetCurrent();
                using (var self = Process.GetCurrentProcess()) {
                    if (!Environment.UserInteractive || self.SessionId == 0 ||
                        !identity.IsAuthenticated || identity.IsSystem || identity.User == null ||
                        new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator)) {
                        identity.Dispose();
                        return 65;
                    }
                }
                local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                ValidateExistingPath(local, true);
#if !CAFE_FIXTURE
                string expected = Path.Combine(local, @"CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe");
                using (var self = Process.GetCurrentProcess()) {
                    if (!String.Equals(self.MainModule.FileName, expected, StringComparison.OrdinalIgnoreCase)) {
                        identity.Dispose();
                        return 65;
                    }
                    ValidateExistingPath(expected, false);
                }
#endif
            } catch { return 65; }

            using (identity) {
                // Only this dedicated read-only wrapper enters an unnamed
                // job before any child can exist. Other routes are unchanged.
                if (operation == "HomeStatus" && !HomeStatusProcessTree.TryEnter()) return 75;
                long preflightMs = bootClock.ElapsedMilliseconds;
                Dictionary<string, byte[]> files;
                try { files = ReadResources(); }
                catch { return 66; }
                long resourcesMs = bootClock.ElapsedMilliseconds - preflightMs;
                return RunVerified(files, operation, local, identity.User, bootClock, preflightMs, resourcesMs);
            }
        }

        // Closed ASCII snapshot only. Do not forward child stderr, arbitrary
        // JSON properties, errors, paths, identity, or any private arguments.
        private static bool IsStatusReceipt(string value) {
            return value != null && value.Length <= 512 &&
                (Regex.IsMatch(value, @"\A\{""schema"":1,""status"":""(?:HomeStatusUnavailable|HomeRecoveryRequired|HomeRouteChanged|HomeStateChanged)""\}\z") ||
                 Regex.IsMatch(value, @"\A\{""schema"":1,""status"":""HomeRuntimeVerified"",""version"":""[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}"",""agentDigest"":""[a-f0-9]{64}"",""launcherDigest"":""[a-f0-9]{64}"",""controllerDigest"":""[a-f0-9]{64}""\}\z"));
        }

        private const int StatusDeadlineMs = 11000;
        private static int ReadStatusChild(Process child, Stopwatch clock) {
            var output = new System.Text.StringBuilder(513);
            char[] buffer = new char[513];
            try {
                // Bounded stderr read; any byte rejects the receipt, never forward it.
                char[] errorBuffer = new char[1];
                var errorRead = child.StandardError.ReadAsync(errorBuffer, 0, 1);
                while (output.Length <= 512) {
                    int remaining = 513 - output.Length;
                    var read = child.StandardOutput.ReadAsync(buffer, 0, remaining);
                    int delay = StatusDeadlineMs - (int)clock.ElapsedMilliseconds;
                    if (delay <= 0 || !read.Wait(delay)) return 75;
                    int count = read.Result;
                    if (count == 0) break;
                    output.Append(buffer, 0, count);
                }
                int left = StatusDeadlineMs - (int)clock.ElapsedMilliseconds;
                if (left <= 0 || !child.WaitForExit(left) || child.ExitCode != 0) return 75;
                left = StatusDeadlineMs - (int)clock.ElapsedMilliseconds;
                if (left <= 0 || !errorRead.Wait(left) || errorRead.Result != 0) return 75;
                string receipt = output.ToString();
                if (receipt.EndsWith("\r\n", StringComparison.Ordinal)) receipt = receipt.Substring(0, receipt.Length - 2);
                else if (receipt.EndsWith("\n", StringComparison.Ordinal)) receipt = receipt.Substring(0, receipt.Length - 1);
                if (!IsStatusReceipt(receipt)) return 75;
                // This path is useful only to a capturing local caller. No
                // on-disk result or dashboard command is created.
                Console.Out.WriteLine(receipt);
                return 0;
            } catch { return 75; }
            finally {
                // A timed-out read-only child is this exact newly spawned
                // process, never the independently running Home Agent.
                try { if (!child.HasExited) { child.Kill(); child.WaitForExit(1000); } } catch { }
            }
        }

        private static void ValidateExistingPath(string path, bool isDirectory) {
            if (String.IsNullOrEmpty(path) || !Regex.IsMatch(path, @"\A[A-Za-z]:\\[^:\r\n<>|*?""]+\z") ||
                !String.Equals(Path.GetFullPath(path), path, StringComparison.OrdinalIgnoreCase) ||
                new DriveInfo(Path.GetPathRoot(path)).DriveType != DriveType.Fixed)
                throw new IOException("Expected a fixed local Windows path.");
            for (string current = path; current != null; current = Path.GetDirectoryName(current)) {
                FileAttributes a = File.GetAttributes(current);
                if ((a & FileAttributes.ReparsePoint) != 0 ||
                    ((a & FileAttributes.Directory) != 0) != (isDirectory || current != path))
                    throw new IOException("Redirected or unexpected filesystem object.");
            }
        }

        private static byte[] ReadLimited(Stream stream, int length) {
            byte[] bytes = new byte[length];
            for (int offset = 0; offset < bytes.Length;) {
                int n = stream.Read(bytes, offset, bytes.Length - offset);
                if (n == 0) throw new InvalidDataException("Resource truncated.");
                offset += n;
            }
            if (stream.ReadByte() != -1) throw new InvalidDataException("Resource length changed.");
            return bytes;
        }

        private static string Digest(byte[] bytes) {
            using (var sha = SHA256.Create()) {
                return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
            }
        }

        private static Dictionary<string, byte[]> ReadResources() {
            Assembly assembly = Assembly.GetExecutingAssembly();
            string[][] specs = ControllerBundle.Files;
            int expectedResourceCount = specs.Length;
#if CAFE_MAINTENANCE_V2
            // Admit exactly the release-only marker and its fixed bytes.
            expectedResourceCount++;
            byte[] capability = System.Text.Encoding.UTF8.GetBytes("CafeHomeControllerMaintenanceV2");
            using (Stream marker = assembly.GetManifestResourceStream("CafeHomeController.Maintenance.v2")) {
                if (marker == null || marker.Length != capability.Length ||
                    !String.Equals(Digest(ReadLimited(marker, capability.Length)), Digest(capability),
                                   StringComparison.Ordinal))
                    throw new InvalidDataException("Unexpected maintenance resource.");
            }
#endif
            if (specs.Length < 2 || specs.Length > 40 || assembly.GetManifestResourceNames().Length != expectedResourceCount)
                throw new InvalidDataException("Unexpected resource set.");
            var files = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
            int total = 0;
            foreach (string[] spec in specs) {
                string name = spec[0];
                if (!String.Equals(name, ScriptName, StringComparison.Ordinal) &&
                    !Regex.IsMatch(name, @"\ACafe[A-Za-z0-9]+\.psm1\z"))
                    throw new InvalidDataException("Unexpected resource name.");
                using (Stream resource = assembly.GetManifestResourceStream(ResourcePrefix + name)) {
                    if (resource == null || resource.Length < 1 || resource.Length > 2 * 1024 * 1024)
                        throw new InvalidDataException("Resource size rejected.");
                    total += (int)resource.Length;
                    if (total > 8 * 1024 * 1024) throw new InvalidDataException("Bundle is too large.");
                    byte[] bytes = ReadLimited(resource, (int)resource.Length);
                    if (!String.Equals(Digest(bytes), spec[1], StringComparison.Ordinal))
                        throw new InvalidDataException("Resource fingerprint mismatch.");
                    files.Add(name, bytes);
                }
            }
            if (!files.ContainsKey(ScriptName)) throw new InvalidDataException("Controller entry missing.");
            return files;
        }

#if CAFE_DESKTOP_STAGING_FIXTURE || CAFE_DESKTOP_STAGING_REVIEW
        // Each worker owns one index. Parallel.For joins all started workers
        // before cleanup or child creation, even when validation fails.
        private static bool StageDesktopResources(Dictionary<string, byte[]> files, string stage,
                                                  List<FileStream> handles, List<string> ownedFiles) {
            var resources = new List<KeyValuePair<string, byte[]>>(files);
            var stagedHandles = new FileStream[resources.Count];
            var stagedPaths = new string[resources.Count];
            try {
                var result = Parallel.For(0, resources.Count,
                    new ParallelOptions { MaxDegreeOfParallelism = ControllerBundle.DesktopStagingWorkers },
                    (i, state) => {
                        var resource = resources[i];
                        string path = Path.Combine(stage, resource.Key);
                        using (var writer = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                            stagedPaths[i] = path;
                            writer.Write(resource.Value, 0, resource.Value.Length);
                        }
                        ValidateExistingPath(path, false);
                        var pinned = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                        stagedHandles[i] = pinned;
                        if (!String.Equals(Digest(ReadLimited(pinned, resource.Value.Length)), Digest(resource.Value),
                                           StringComparison.Ordinal))
                            state.Stop();
                    });
                return result.IsCompleted;
            } finally {
                foreach (var handle in stagedHandles) if (handle != null) handles.Add(handle);
                foreach (var path in stagedPaths) if (path != null) ownedFiles.Add(path);
            }
        }
#endif

        private static int RunVerified(Dictionary<string, byte[]> files, string operation, string local,
                                       SecurityIdentifier owner, Stopwatch bootClock, long preflightMs, long resourcesMs) {
            var handles = new List<FileStream>();
            var ownedFiles = new List<string>();
            string stage = null;
            try {
                string system = Environment.SystemDirectory;
                string powerShell = Path.Combine(system, @"WindowsPowerShell\v1.0\powershell.exe");
                ValidateExistingPath(powerShell, false);

                string target = Path.Combine(local, ".cafe-home-controller-" + Guid.NewGuid().ToString("N"));
                if (Directory.Exists(target) || File.Exists(target)) return 70;
                var acl = new DirectorySecurity();
                acl.SetAccessRuleProtection(true, false);
                acl.AddAccessRule(new FileSystemAccessRule(owner, FileSystemRights.FullControl,
                    InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit,
                    PropagationFlags.None, AccessControlType.Allow));
                Directory.CreateDirectory(target, acl);
                stage = target;
                ValidateExistingPath(stage, true);

#if CAFE_DESKTOP_STAGING_FIXTURE || CAFE_DESKTOP_STAGING_REVIEW
                if (operation == "HomeDesktop" && ControllerBundle.DesktopStagingWorkers > 1) {
                    if (!StageDesktopResources(files, stage, handles, ownedFiles)) return 66;
                } else
#endif
                foreach (KeyValuePair<string, byte[]> pair in files) {
                    string file = Path.Combine(stage, pair.Key);
                    using (var writer = new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                        ownedFiles.Add(file);
                        writer.Write(pair.Value, 0, pair.Value.Length);
                    }
                    ValidateExistingPath(file, false);
                    // Keep read-only handles open until the child exits. They deny
                    // writes, renames and replacement of the exact verified files.
                    var pinned = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read);
                    handles.Add(pinned);
                    if (!String.Equals(Digest(ReadLimited(pinned, pair.Value.Length)), Digest(pair.Value),
                                       StringComparison.Ordinal))
                        return 66;
                }

                // Fixed system executable, fixed operation and internally generated
                // path only. Do not override the current user's execution policy.
                var start = new ProcessStartInfo(powerShell,
                    "-NoLogo -NoProfile -NonInteractive -STA -File \"" + Path.Combine(stage, ScriptName) +
                    "\" -Operation " + operation);
                start.UseShellExecute = false;
                start.CreateNoWindow = true;
                if (operation == "HomeStatus") { start.RedirectStandardOutput = true; start.RedirectStandardError = true; }
                start.WorkingDirectory = stage;
                StringDictionary environment = start.EnvironmentVariables;
                var remove = new List<string>();
                foreach (string key in environment.Keys)
                    if (key.StartsWith("CAFE_", StringComparison.OrdinalIgnoreCase)) remove.Add(key);
                foreach (string key in remove) environment.Remove(key);
                environment["LOCALAPPDATA"] = local;
                environment["PSModulePath"] = Path.Combine(Path.GetDirectoryName(powerShell), "Modules");
                environment["PATH"] = system + ";" + Path.GetDirectoryName(powerShell);
                if (operation == "HomeDesktop") {
                    // Telemetry only. Caller-supplied CAFE_* values were removed.
                    // No trust, identity, file path or operation data is passed.
                    long stageMs = bootClock.ElapsedMilliseconds - preflightMs - resourcesMs;
#if CAFE_DESKTOP_STAGING_FIXTURE
                    Console.WriteLine("CAFE_FIXTURE_STAGE_MS=" + stageMs.ToString(System.Globalization.CultureInfo.InvariantCulture));
#endif
                    environment["CAFE_HOME_DESKTOP_NATIVE_TIMINGS"] =
                        Math.Min(60000L, preflightMs).ToString(System.Globalization.CultureInfo.InvariantCulture) + "," +
                        Math.Min(60000L, resourcesMs).ToString(System.Globalization.CultureInfo.InvariantCulture) + "," +
                        Math.Min(60000L, stageMs).ToString(System.Globalization.CultureInfo.InvariantCulture);
                }
                // The HomeStatus budget includes materialization/preflight;
                // do not launch a child after the read-only deadline.
                if (operation == "HomeStatus" && bootClock.ElapsedMilliseconds >= StatusDeadlineMs) return 75;
                using (Process child = Process.Start(start)) {
                    if (child == null) return 70;
                    if (operation == "HomeStatus") return ReadStatusChild(child, bootClock);
                    child.WaitForExit();
                    return child.ExitCode;
                }
            } catch { return 70; }
            finally {
                foreach (FileStream handle in handles) handle.Dispose();
                foreach (string file in ownedFiles) {
                    try { File.Delete(file); }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
                if (stage != null) {
                    try { Directory.Delete(stage, false); }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
            }
        }
    }
}
