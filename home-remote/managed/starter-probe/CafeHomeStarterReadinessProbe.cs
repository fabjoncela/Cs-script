
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text.RegularExpressions;

namespace CafeLauncher.ManagedHomeStarter {
    // This executable is intentionally only the preflight target. The
    // receiver's live run route must never be inferred from this handshake.
    internal static class ReadyProbe {
        [STAThread]
        internal static int Main(string[] args) {
            if (args.Length != 1 || !String.Equals(args[0], "--prepare-check", StringComparison.Ordinal)) return 64;
            if (String.Equals(Environment.GetEnvironmentVariable("CAFE_LAUNCHER_TEST_MODE"), "1", StringComparison.Ordinal)) return 65;
            try {
                using (var self = Process.GetCurrentProcess())
                using (var user = WindowsIdentity.GetCurrent())
                using (var input = OpenAsciiProtocolInput()) {
                    string path = self.MainModule.FileName;
#if CAFE_MANAGED_STARTER_PROBE_FIXTURE
                    if (!String.Equals(Path.GetFileName(path), "CafeHomeStartBroker.ReadinessFixture.exe", StringComparison.Ordinal)) return 65;
#else
                    if (!Environment.UserInteractive || self.SessionId <= 0 || user.User == null || user.IsSystem || !user.IsAuthenticated ||
                        new WindowsPrincipal(user).IsInRole(WindowsBuiltInRole.Administrator)) return 65;
                    string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    string expected = Path.Combine(local, @"CafeLauncher\Managed\HomeStarter\slots\" + ProbeVersion.Version + @"\CafeHomeStartBroker.exe");
                    if (!String.Equals(path, expected, StringComparison.OrdinalIgnoreCase)) return 65;
#endif
                    if (!Console.IsInputRedirected || !Console.IsOutputRedirected) return 65;
                    for (string item = path; !String.IsNullOrEmpty(item); item = Path.GetDirectoryName(item)) {
                        if ((File.GetAttributes(item) & FileAttributes.ReparsePoint) != 0) return 65;
                    }
                    string request = ReadBoundedLine(input, 160);
                    if (request == null || !Regex.IsMatch(request, @"\ACafeHomeStarterPrepare-v1:[a-f0-9]{64}\z")) return 66;
                    string nonce = request.Substring("CafeHomeStarterPrepare-v1:".Length);
                    string digest;
                    using (var handle = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
                    using (var sha = SHA256.Create()) {
                        if (handle.Length < 128 || handle.Length > 12 * 1024 * 1024) return 66;
                        digest = BitConverter.ToString(sha.ComputeHash(handle)).Replace("-", "").ToLowerInvariant();
                    }
                    Console.OutputEncoding = new System.Text.UTF8Encoding(false, true);
                    Console.WriteLine("CafeHomeStarterProbe-v1|" + nonce + "|" + ProbeVersion.Version + "|" +
                        self.Id.ToString(CultureInfo.InvariantCulture) + "|" + digest);
                    Console.Out.Flush();
                    // Stay alive until the verified parent has compared the
                    // process identity. EOF is an abort, not activation.
                    return String.Equals(ReadBoundedLine(input, 4), "OK", StringComparison.Ordinal) ? 0 : 67;
                }
            } catch { return 68; }
        }

        // .NET Framework can emit a UTF-8 preamble when Process.Start
        // builds the redirected stdin StreamWriter. Consume only that known
        // preamble, never infer an arbitrary encoding or loosen ASCII grammar.
        internal static TextReader OpenAsciiProtocolInput() {
            return new StreamReader(Console.OpenStandardInput(), new System.Text.UTF8Encoding(true, true), false, 128, true);
        }

        private static string ReadBoundedLine(TextReader reader, int limit) {
            var line = new System.Text.StringBuilder();
            for (int i = 0; i <= limit; i++) {
                int c = reader.Read();
                if (c == '\n') return line.ToString().TrimEnd('\r');
                if (c < 0 || c > 127) return null;
                line.Append((char)c);
            }
            return null;
        }
    }
}
