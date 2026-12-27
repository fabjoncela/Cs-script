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
            new [] {IndependentProof, "12402", FirstAdoptionPlan.NextProof},
            new [] {"proof/Home17/control-center-proof.jsonl", "11989", "f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa"},
            new [] {"proof/HomeController20/controller-proof.jsonl", "11805", FirstAdoptionPlan.ControllerProof}
        };

        internal static string[][] AllRows() {
            var fixedRows = new List<string[]>(ReviewResourceClosure.Rows);
            fixedRows.AddRange(Rows);
#if CAFE_NATIVE_OWNER_PREFLIGHT
            fixedRows.Add(NativeOwnerPreflight.AdapterRow);
#endif
            return fixedRows.ToArray();
        }

        internal static Dictionary<string, byte[]> Read(Assembly assembly) {
            return ReviewResourceClosure.ReadFixed(assembly, AllRows());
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
#if CAFE_DISPOSABLE_JOURNAL
                case "--fixture-journal-only":
                    try {
                        DisposableProofJournal.Run(FirstAdoptionProofResources.Read(Assembly.GetExecutingAssembly()));
                        Console.WriteLine("DisposableJournalCommitAndRecoveryVerifiedNotActivated");
                        return 0;
                    } catch { return 68; }
#endif
#if CAFE_NATIVE_OWNER_PREFLIGHT
                // This independently attestable build-only host has a fixed,
                // read-only operation. No consent or production write route.
                case "--verify-owner":
                    return NativeOwnerPreflight.Run(Assembly.GetExecutingAssembly());
#endif
                case "--review":
                    Console.WriteLine("OwnerReviewDeferredDisarmed");
                    return 67;
                default: return 64;
            }
        }
    }
}
