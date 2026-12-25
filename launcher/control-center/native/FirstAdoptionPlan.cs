using System;
using System.IO;
using System.Text.RegularExpressions;

namespace CafeLauncher.CenterNative {
    // Fixed candidate-specific first-adoption plan. This class has no entry
    // point, no DPAPI/write/activation operation, no caller trust policy, and
    // no authority to decide whether evidence was actually verified.
    internal static class FirstAdoptionPlan {
        internal const string Companion = "362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be";
        internal const string Legacy = "c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103";
        internal const string PriorVersion = "2026.12.24.19";
        internal const string NextVersion = "2026.12.24.20";
        internal const string PriorSource = "a3323f66df81db23c45a3857ba7a2725e009bb72";
        internal const string NextSource = "0795b7cd9282787942d2544cf980adb0000d6f00";
        internal const string PriorProof = "0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db";
        internal const string NextProof = "de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d";
        internal const string Controller = "22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb";
        internal const string ControllerProof = "ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc";
        internal const string Agent = "0b29c300fcb7b0da41c27694c6a1e20f9ba98de26401a2cff22d040898fd7acf";
        internal const string Launcher = "4dc1f9fdcd441fec67ab34a82ed2642954d73d3144f738605773bc93f7b6f466";
        internal const string Capabilities = "Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate";
        internal const string PriorFamily = "Home";
        internal const string NextFamily = "ControlCenter";

        internal static bool ExactDigests(string previousFamily, string previousVersion, string previousSource, string previousProof,
            string candidateFamily, string candidateVersion, string candidateSource, string candidateProof,
            string previousCompanion, string candidateCompanion, string legacy, string previousShortcut, string candidateShortcut,
            string controller, string controllerProof, string agent, string launcher, string capabilities) {
            return previousFamily == PriorFamily && previousVersion == PriorVersion && previousSource == PriorSource && previousProof == PriorProof &&
                   candidateFamily == NextFamily && candidateVersion == NextVersion && candidateSource == NextSource && candidateProof == NextProof &&
                   previousCompanion == Companion && candidateCompanion == Companion && legacy == Legacy &&
                   IsDigest(previousShortcut) && previousShortcut == candidateShortcut &&
                   controller == Controller && controllerProof == ControllerProof && agent == Agent && launcher == Launcher && capabilities == Capabilities;
        }

        internal static bool StableOwner(string owner, string currentOwner, string pair, string currentPair,
            string binding, string currentBinding, string route, string currentRoute, string shortcut, string currentShortcut,
            string scopeOwner, string scopeMode) {
            // Structural comparison, not authority. Actual native owner/session,
            // held proofs and DPAPI binding must be verified by the trusted host.
            return owner != null && Regex.IsMatch(owner, @"\AS-1-5-21-[0-9]+-[0-9]+-[0-9]+-[0-9]+\z") &&
                   owner == currentOwner && owner == scopeOwner && scopeMode == "Home" &&
                   IsDigest(pair) && pair == currentPair && IsDigest(binding) && binding == currentBinding &&
                   IsDigest(route) && route == currentRoute && IsDigest(shortcut) && shortcut == currentShortcut;
        }

        internal static bool IsDigest(string digest) {
            return digest != null && Regex.IsMatch(digest, @"\A[a-f0-9]{64}\z");
        }

        internal static string PriorProofRelativePath {
            get { return Path.Combine(@"Slots", Companion, @"HomeBaseline", PriorVersion, "control-center-proof.jsonl"); }
        }

        internal static string IndependentProofRelativePath {
            get { return Path.Combine(@"Slots", Companion, "control-center-proof.jsonl"); }
        }
    }
}
