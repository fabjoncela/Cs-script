using System;
using System.Collections.Generic;
using System.Reflection;

namespace CafeLauncher.CenterNative {
    // Exact first candidate proof closure. Build-only fixture accepts only
    // independently verified artifacts supplied by its fixed builder. No
    // installed PC, trust choice, role, arbitrary path, or script parameter.
    internal static class FirstAdoptionProofResources {
        internal const string SelectedCompanion = "proof/Companion/CafeControlCenter.ps1";
        internal const string HomeProof = "proof/Home19/control-center-proof.jsonl";
        internal const string IndependentProof = "proof/Independent20/control-center-proof.jsonl";
        internal static readonly string[][] Rows = {
            new [] {SelectedCompanion, "89357", FirstAdoptionPlan.Companion},
            new [] {HomeProof, "11828", FirstAdoptionPlan.PriorProof},
            new [] {IndependentProof, "12402", FirstAdoptionPlan.NextProof}
        };

        internal static Dictionary<string, byte[]> Read(Assembly assembly) {
            var fixedRows = new List<string[]>(ReviewResourceClosure.Rows);
            fixedRows.AddRange(Rows);
            return ReviewResourceClosure.ReadFixed(assembly, fixedRows.ToArray());
        }
    }

    // There is intentionally no production operation or receipt writer.
    // Once independent executable proof and genuine owner preconditions are
    // reviewed, a separate fixed private operation can be admitted; the
    // disarmed build cannot be turned on by environment or CLI arguments.
    internal static class FixedOwnerReviewHost {
        [STAThread]
        static int Main(string[] arguments) {
            if (arguments.Length != 1) return 64;
            switch (arguments[0]) {
                case "--verify-fixed-bundle":
                    try {
                        FirstAdoptionProofResources.Read(Assembly.GetExecutingAssembly());
                        Console.WriteLine("FixedOwnerReviewBundleVerifiedNotActivated");
                        return 0;
                    } catch { return 66; }
                case "--review":
                    Console.WriteLine("OwnerReviewDeferredDisarmed");
                    return 67;
                default: return 64;
            }
        }
    }
}
