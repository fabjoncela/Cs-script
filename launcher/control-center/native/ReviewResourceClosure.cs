using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;

namespace CafeLauncher.CenterNative {
    // Candidate-specific, fixed reviewed resource closure. Build-only test
    // uses real source bytes. No resource is executed and no script path is
    // selected by a caller. The installed native executable still requires
    // independent proof verification by a preexisting trusted entry.
    internal static class ReviewResourceClosure {
        internal static readonly string[][] Rows = {
            new [] {"launcher/control-center/Invoke-CafeCenterIndependentOwnerEnrollmentReview.ps1", "21667", "b87801157aef48ef9b4a2f3f05c52528357586ca89180286a10f117315d64307"},
            new [] {"launcher/control-center/CafeControlCenterInstall.psm1", "31497", "4c0f74be6d71e2bc1e9cad4eeca56479b28237dc708cdfa712a53f8cbb894be9"},
            new [] {"launcher/control-center/CafeControlCenterIndependentProof.psm1", "11023", "9ddea40ced3b4cc4eda9ee0ffdc84504ffe17f10c9208a246c721ea3ca796386"},
            new [] {"launcher/managed/CafeManagedInstallerAttestation.psm1", "10120", "1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178"},
            new [] {"home-remote/managed/CafeManagedCore.psm1", "25939", "a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e"}
        };

        internal static string ResourceName(string path) {
            return "CafeCenterOwnerReview." + path.Replace('/', '.');
        }

        internal static Dictionary<string, byte[]> Read(Assembly assembly) {
            return ReadFixed(assembly, Rows);
        }
        internal static Dictionary<string, byte[]> ReadFixed(Assembly assembly, string[][] fixedRows) {
            // Check exact names and exact count, no extra resource executable.
            var names = new HashSet<string>(assembly.GetManifestResourceNames(), StringComparer.Ordinal);
            if (names.Count != fixedRows.Length || assembly.GetManifestResourceNames().Length != fixedRows.Length) throw new InvalidDataException("Resource inventory mismatch.");
            var result = new Dictionary<string, byte[]>(StringComparer.Ordinal);
            foreach (string[] row in fixedRows) {
                string name = ResourceName(row[0]);
                if (!names.Remove(name)) throw new InvalidDataException("Expected resource missing.");
                int length = Int32.Parse(row[1], System.Globalization.CultureInfo.InvariantCulture);
                if (length < 1 || length > 2 * 1024 * 1024) throw new InvalidDataException("Resource length rejected.");
                var info = assembly.GetManifestResourceInfo(name);
                if (info == null || (info.ResourceLocation & ResourceLocation.Embedded) == 0 || (info.ResourceLocation & ResourceLocation.ContainedInManifestFile) == 0)
                    throw new InvalidDataException("Expected embedded resource.");
                using (Stream input = assembly.GetManifestResourceStream(name)) {
                    if (input == null || input.Length != length) throw new InvalidDataException("Resource size mismatch.");
                    byte[] bytes = new byte[length];
                    int offset = 0;
                    while (offset < length) {
                        int count = input.Read(bytes, offset, length - offset);
                        if (count == 0) throw new InvalidDataException("Truncated resource.");
                        offset += count;
                    }
                    if (input.ReadByte() != -1 || !ExactBytes(bytes, length, row[2])) throw new InvalidDataException("Resource bytes mismatch.");
                    result.Add(row[0], bytes);
                }
            }
            if (names.Count != 0) throw new InvalidDataException("Unexpected resource.");
            return result;
        }

        internal static bool ExactBytes(byte[] bytes, int length, string digest) {
            if (bytes == null || bytes.Length != length || !FirstAdoptionPlan.IsDigest(digest)) return false;
            using (var sha = SHA256.Create()) {
                return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant() == digest;
            }
        }
    }
}
