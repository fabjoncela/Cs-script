// REVIEW ONLY: no file I/O, process launch, trust admission or runtime selection.
// Inputs are already held bytes and typed metadata from the existing closed
// manifest/ZIP verifier. Never call this in place of that verifier.
using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace Cafe.Managed.Review
{
    public static class PairNativeReview
    {
        private static readonly UTF8Encoding StrictUtf8 = new UTF8Encoding(false, true);
        private static readonly Regex Release = new Regex(@"(?m)^# CAFE_RELEASE=([0-9.]+)\r$");
        private static readonly Regex AgentPin = new Regex(@"(?m)^function Get-CafeHomeRemotePackageHash \{\r\n    return '([a-f0-9]{64})'\r\n\}\r$");

        private static string Sha(byte[] bytes)
        {
            using (SHA256 hash = SHA256.Create())
                return BitConverter.ToString(hash.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
        }

        private static void VerifyBytes(byte[] bytes, int declaredLength, string declaredSha, int maximum)
        {
            if (bytes == null || declaredLength < 1 || declaredLength > maximum || bytes.Length != declaredLength ||
                !String.Equals(Sha(bytes), declaredSha, StringComparison.Ordinal))
                throw new InvalidDataException("Managed pair hash mismatch.");
        }

        private static void VerifyCrlf(string launcher)
        {
            // Exact previous regex (?<!\r)\n|\r(?!\n), without a regex scan.
            for (int i = 0; i < launcher.Length; i++)
            {
                char c = launcher[i];
                if ((c == '\n' && (i == 0 || launcher[i - 1] != '\r')) ||
                    (c == '\r' && (i + 1 == launcher.Length || launcher[i + 1] != '\n')))
                    throw new InvalidDataException("Launcher must use Windows CRLF.");
            }
        }

        private static List<string> ReadHeader(string launcher)
        {
            // The previous PowerShell split allocated every line, although
            // only the first 32 were read. Preserve empty/trailing lines and
            // exact ordinal spelling, without materializing later lines.
            var header = new List<string>(32);
            int offset = 0;
            while (header.Count < 32)
            {
                int end = launcher.IndexOf("\r\n", offset, StringComparison.Ordinal);
                if (end < 0) { header.Add(launcher.Substring(offset)); break; }
                header.Add(launcher.Substring(offset, end - offset));
                offset = end + 2;
            }
            return header;
        }

        public static void ValidateCore(string version, byte[] launcherBytes, int launcherLength, string launcherSha)
        {
            Validate(version, true, launcherBytes, launcherLength, launcherSha, null, 0, null);
        }

        public static void Validate(string version, bool coreOnly,
            byte[] launcherBytes, int launcherLength, string launcherSha,
            byte[] agentBytes, int agentLength, string agentSha)
        {
            VerifyBytes(launcherBytes, launcherLength, launcherSha, 4 * 1024 * 1024);
            if (!coreOnly) VerifyBytes(agentBytes, agentLength, agentSha, 2 * 1024 * 1024);
            else if (agentBytes != null || agentLength != 0 || agentSha != null)
                throw new InvalidDataException("Managed pair hash mismatch.");

            string launcher = StrictUtf8.GetString(launcherBytes);
            VerifyCrlf(launcher);
            List<string> header = ReadHeader(launcher);
            if (header.Count == 0 || !String.Equals(header[0], "@echo off", StringComparison.Ordinal) ||
                !header.Contains("# POWERSHELL_GUI") || !header.Contains("# CAFE_HOME_REMOTE_V1"))
                throw new InvalidDataException("Unexpected managed launcher header.");
            MatchCollection release = Release.Matches(launcher);
            // Same complete-payload matches as legacy; no early success after
            // a good header can conceal a duplicate release marker later.
            MatchCollection pin = AgentPin.Matches(launcher);
            if (release.Count != 1 || !header.Contains("# CAFE_RELEASE=" + version) ||
                !String.Equals(release[0].Groups[1].Value, version, StringComparison.Ordinal))
                throw new InvalidDataException("Managed launcher version does not match.");
            if (coreOnly)
            {
                if (!header.Contains("# CAFE_SHARED_MANAGED_V1"))
                    throw new InvalidDataException("Core launcher lacks the managed entry.");
            }
            else if (pin.Count != 1 || !String.Equals(pin[0].Groups[1].Value, agentSha, StringComparison.Ordinal))
                throw new InvalidDataException("Managed launcher agent pin does not match.");
        }
    }
}
