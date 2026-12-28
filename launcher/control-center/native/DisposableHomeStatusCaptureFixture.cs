// Synthetic native read-only producer for the disposable transport test.
// Not a real controller, attestation, enrollment, or owner admission.
using System;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading;

internal static class DisposableHomeStatusCaptureFixture
{
    private static int Main(string[] args)
    {
        if (args.Length != 1 || !String.Equals(args[0], "--home-status", StringComparison.Ordinal))
            return 64;
        string image;
        using (var held = File.Open(Assembly.GetExecutingAssembly().Location, FileMode.Open, FileAccess.Read, FileShare.Read))
        using (var sha = SHA256.Create())
            image = BitConverter.ToString(sha.ComputeHash(held)).Replace("-", "").ToLowerInvariant();
        // The self-hash is deliberately fixture data, never independent
        // proof. The PS fixture separately holds and hashes this binary.
#if WRONG_SUBJECT
        image = new string('d', 64);
#endif
        string receipt = "{\"schema\":1,\"status\":\"HomeRuntimeVerified\",\"version\":\"2026.12.25.10\",\"agentDigest\":\"" +
            new string('a', 64) + "\",\"launcherDigest\":\"" + new string('b', 64) + "\",\"controllerDigest\":\"" + image + "\"}";
#if OVERSIZED
        Console.WriteLine(new string('x', 515));
        return 0;
#else
#if SLOW
        // No spawned children and a fixed finite lifetime. The caller must
        // reject after its own unmodified 13-second deadline, not kill us.
        Thread.Sleep(14000);
#elif EXTRA
        Console.WriteLine("synthetic extra line");
#elif STDERR
        Console.Error.Write("x");
#elif RECOVERY
        receipt = "{\"schema\":1,\"status\":\"HomeRecoveryRequired\"}";
#endif
        try
        {
#if NO_NEWLINE
            Console.Write(receipt);
#else
            Console.WriteLine(receipt);
#endif
        }
        catch (IOException) { return 67; } // Caller may close bounded pipe.
#if NONZERO
        return 75;
#else
        return 0;
#endif
#endif
    }
}
