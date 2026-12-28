using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text.RegularExpressions;

namespace CafeLauncher.ManagedHomeStarter {
    internal static class Program {
        private const string Prefix = "CafeManagedStarter.";
        private const string Entry = @"home-remote\managed\Invoke-CafeManagedStarterReceiver.ps1";

        [STAThread]
        private static int Main(string[] args) {
            if (args.Length != 1) return 64;
            if (args[0] == "--prepare-check") return ReadyProbe.Main(args);
            bool trial = args[0] == "--trial-check";
            if (args[0] != "--listen" && !trial) return 64;
            try {
                using (var id = WindowsIdentity.GetCurrent())
                using (var self = Process.GetCurrentProcess()) {
                    if (!Environment.UserInteractive || self.SessionId <= 0 || id.IsSystem || !id.IsAuthenticated || id.User == null ||
                        new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator)) return 65;
                    string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    Validate(local, true);
#if !CAFE_STARTER_FIXTURE
                    string expected = Path.Combine(local, @"CafeLauncher\Managed\HomeStarter\slots\" + StarterBundle.Version + @"\CafeHomeStartBroker.exe");
                    if (!String.Equals(self.MainModule.FileName, expected, StringComparison.OrdinalIgnoreCase)) return 65;
                    Validate(expected, false);
#endif
                    string nonce = null;
                    if (trial) {
                        if (!Console.IsInputRedirected || !Console.IsOutputRedirected) return 65;
                        using (var input = ReadyProbe.OpenAsciiProtocolInput())
                            nonce = ReadAsciiLine(input, 64);
                        if (nonce == null || !Regex.IsMatch(nonce, @"\A[a-f0-9]{64}\z")) return 65;
                    }
                    return Run(ReadResources(), local, id.User, self.Id, nonce);
                }
            } catch { return 66; }
        }

        private static void Validate(string path, bool directory) {
            if (String.IsNullOrEmpty(path) || !Regex.IsMatch(path, @"\A[A-Za-z]:\\[^:\r\n<>|*?""]+\z") ||
                !String.Equals(Path.GetFullPath(path), path, StringComparison.OrdinalIgnoreCase) ||
                new DriveInfo(Path.GetPathRoot(path)).DriveType != DriveType.Fixed)
                throw new IOException("Expected a fixed local Windows path.");
            for (string p = path; p != null; p = Path.GetDirectoryName(p)) {
                FileAttributes a = File.GetAttributes(p);
                if ((a & FileAttributes.ReparsePoint) != 0 || ((a & FileAttributes.Directory) != 0) != (directory || p != path))
                    throw new IOException("Unexpected file identity.");
            }
        }

        private static string Hash(byte[] content) {
            using (var sha = SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(content)).Replace("-", "").ToLowerInvariant();
        }

        private static byte[] Read(Stream stream, int size) {
            byte[] b = new byte[size];
            for (int i = 0; i < b.Length;) {
                int n = stream.Read(b, i, b.Length - i);
                if (n <= 0) throw new InvalidDataException();
                i += n;
            }
            if (stream.ReadByte() != -1) throw new InvalidDataException();
            return b;
        }

        private static Dictionary<string, byte[]> ReadResources() {
            Assembly asm = Assembly.GetExecutingAssembly();
            var files = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
            if (StarterBundle.Files.Length < 1 || StarterBundle.Files.Length > 28 ||
                asm.GetManifestResourceNames().Length != StarterBundle.Files.Length) throw new InvalidDataException();
            int total = 0;
            foreach (string[] item in StarterBundle.Files) {
                string name = item[0];
                if (!Regex.IsMatch(name, @"\A(?:home-remote\\(?:managed|start-broker-review)|launcher\\managed)\\(?:Cafe[A-Za-z0-9]+\.psm1|Invoke-CafeManagedStarterReceiver\.ps1)\z"))
                    throw new InvalidDataException();
                using (Stream r = asm.GetManifestResourceStream(Prefix + name.Replace('\\', '.'))) {
                    if (r == null || r.Length < 1 || r.Length > 2 * 1024 * 1024) throw new InvalidDataException();
                    total += (int)r.Length;
                    if (total > 6 * 1024 * 1024) throw new InvalidDataException();
                    byte[] bytes = Read(r, (int)r.Length);
                    if (!String.Equals(Hash(bytes), item[1], StringComparison.Ordinal)) throw new InvalidDataException();
                    files.Add(name, bytes);
                }
            }
            if (!files.ContainsKey(Entry)) throw new InvalidDataException();
            return files;
        }

        private static string ReadAsciiLine(TextReader reader, int limit) {
            var buffer = new System.Text.StringBuilder();
            for (int i = 0; i <= limit; i++) {
                int c = reader.Read();
                if (c == 10) return buffer.ToString().TrimEnd('\r');
                if (c < 0 || c > 127) return null;
                buffer.Append((char)c);
            }
            return null;
        }

        private static int Run(Dictionary<string, byte[]> files, string local, SecurityIdentifier owner, int pid, string nonce) {
            string stage = null, broker = null, managed = null;
            var held = new List<FileStream>();
            var written = new List<string>();
            try {
                string system = Environment.SystemDirectory;
                string exe = Path.Combine(system, @"WindowsPowerShell\v1.0\powershell.exe");
                Validate(exe, false);
                string next = Path.Combine(local, ".cafe-starter-" + Guid.NewGuid().ToString("N"));
                if (Directory.Exists(next) || File.Exists(next)) return 70;
                var perms = new DirectorySecurity();
                perms.SetAccessRuleProtection(true, false);
                perms.AddAccessRule(new FileSystemAccessRule(owner, FileSystemRights.FullControl,
                    InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
                Directory.CreateDirectory(next, perms);
                stage = next;
                Validate(stage, true);
                broker = Directory.CreateDirectory(Path.Combine(stage, @"home-remote\start-broker-review")).FullName;
                managed = Directory.CreateDirectory(Path.Combine(stage, @"home-remote\managed")).FullName;
                Directory.CreateDirectory(Path.Combine(stage, @"launcher\managed"));
                foreach (KeyValuePair<string, byte[]> item in files) {
                    string path = Path.Combine(stage, item.Key);
                    using (var w = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                        written.Add(path);
                        w.Write(item.Value, 0, item.Value.Length);
                    }
                    Validate(path, false);
                    var hold = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                    held.Add(hold);
                    if (!String.Equals(Hash(Read(hold, item.Value.Length)), Hash(item.Value), StringComparison.Ordinal))
                        return 66;
                }
                var start = new ProcessStartInfo(exe, "-NoLogo -NoProfile -NonInteractive -STA -File \"" + Path.Combine(stage, Entry) + "\"");
                start.UseShellExecute = false;
                start.CreateNoWindow = true;
                start.WorkingDirectory = broker;
                start.RedirectStandardOutput = nonce != null;
                StringDictionary environment = start.EnvironmentVariables;
                var remove = new List<string>();
                foreach (string key in environment.Keys) if (key.StartsWith("CAFE_", StringComparison.OrdinalIgnoreCase)) remove.Add(key);
                foreach (string key in remove) environment.Remove(key);
                environment["LOCALAPPDATA"] = local;
                environment["PATH"] = system + ";" + Path.GetDirectoryName(exe);
                environment["PSModulePath"] = Path.Combine(Path.GetDirectoryName(exe), "Modules");
                environment["CAFE_STARTER_PARENT"] = pid.ToString(System.Globalization.CultureInfo.InvariantCulture);
                environment["CAFE_STARTER_HOST_VERSION"] = StarterBundle.Version;
                if (nonce != null) environment["CAFE_STARTER_TRIAL_NONCE"] = nonce;

                using (Process child = Process.Start(start)) {
                    if (child == null) return 70;
                    if (nonce != null) {
                        var answer = System.Threading.Tasks.Task.Factory.StartNew(() => ReadAsciiLine(child.StandardOutput, 380));
                        if (!answer.Wait(45000) || !child.WaitForExit(1500)) {
                            try { if (!child.HasExited) child.Kill(); } catch {}
                            return 71;
                        }
                        if (child.ExitCode != 0 || answer.Result == null ||
                            !answer.Result.StartsWith("CafeHomeStarterTrialReady-v1|" + nonce + "|", StringComparison.Ordinal)) return 72;
                        Console.WriteLine(answer.Result);
                        Console.Out.Flush();
                        return 0;
                    }
                    child.WaitForExit();
                    return child.ExitCode;
                }
            } catch { return 70; }
            finally {
                foreach (FileStream h in held) h.Dispose();
                foreach (string path in written) { try { File.Delete(path); } catch {} }
                foreach (string path in new [] { broker, managed, Path.Combine(stage, @"launcher\managed"), Path.Combine(stage, "launcher"), Path.Combine(stage, "home-remote"), stage }) {
                    if (path == null) continue;
                    try { Directory.Delete(path, false); } catch {}
                }
            }
        }
    }
}
