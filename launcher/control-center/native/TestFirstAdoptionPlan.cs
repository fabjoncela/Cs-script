using System;

namespace CafeLauncher.CenterNative {
    internal static class TestFirstAdoptionPlan {
        static void Need(bool actual, bool expected, string label) {
            if (actual != expected) throw new Exception(label);
        }

        static int Main() {
            string a = new string('a', 64);
            string b = new string('b', 64);
            string owner = "S-1-5-21-1-2-3-1001";
            string differentOwner = "S-1-5-21-1-2-3-1002";
            // Test only the nonauthorizing native planning gate. No DPAPI,
            // receipt, local account, filesystem mutation or activation.
            Func<string,string,string,string,string,string,bool> coordinates = (family, oldProof, newProof, shortcut, newShortcut, caps) =>
                FirstAdoptionPlan.ExactDigests("Home", FirstAdoptionPlan.PriorVersion, FirstAdoptionPlan.PriorSource, oldProof,
                 family, FirstAdoptionPlan.NextVersion, FirstAdoptionPlan.NextSource, newProof,
                 FirstAdoptionPlan.Companion, FirstAdoptionPlan.Companion, FirstAdoptionPlan.Legacy,
                 shortcut, newShortcut, FirstAdoptionPlan.Controller, FirstAdoptionPlan.ControllerProof,
                 FirstAdoptionPlan.Agent, FirstAdoptionPlan.Launcher, caps);
            Need(coordinates("ControlCenter", FirstAdoptionPlan.PriorProof, FirstAdoptionPlan.NextProof, a, a, FirstAdoptionPlan.Capabilities), true, "exact");
            Need(coordinates("Home", FirstAdoptionPlan.PriorProof, FirstAdoptionPlan.NextProof, a, a, FirstAdoptionPlan.Capabilities), false, "family");
            Need(coordinates("ControlCenter", FirstAdoptionPlan.NextProof, FirstAdoptionPlan.NextProof, a, a, FirstAdoptionPlan.Capabilities), false, "proof family alias");
            Need(coordinates("ControlCenter", FirstAdoptionPlan.PriorProof, FirstAdoptionPlan.NextProof, a, b, FirstAdoptionPlan.Capabilities), false, "shortcut changed");
            Need(coordinates("ControlCenter", FirstAdoptionPlan.PriorProof, FirstAdoptionPlan.NextProof, a, a, FirstAdoptionPlan.Capabilities + ",Unpair"), false, "scope widened");
            Need(FirstAdoptionPlan.StableOwner(owner, owner, a, a, a, a, a, a, a, a, owner, "Home"), true, "stable plan");
            Need(FirstAdoptionPlan.StableOwner(owner, differentOwner, a, a, a, a, a, a, a, a, owner, "Home"), false, "owner changed");
            Need(FirstAdoptionPlan.StableOwner(owner, owner, a, b, a, a, a, a, a, a, owner, "Home"), false, "pair changed");
            Need(FirstAdoptionPlan.StableOwner(owner, owner, a, a, a, b, a, a, a, a, owner, "Home"), false, "binding changed");
            Need(FirstAdoptionPlan.StableOwner(owner, owner, a, a, a, a, a, b, a, a, owner, "Home"), false, "route changed");
            Need(FirstAdoptionPlan.StableOwner(owner, owner, a, a, a, a, a, a, a, b, owner, "Home"), false, "shortcut changed");
            Need(FirstAdoptionPlan.StableOwner(owner, owner, a, a, a, a, a, a, a, a, owner, "Core"), false, "mode");
            Need(FirstAdoptionPlan.PriorProofRelativePath == @"Slots\" + FirstAdoptionPlan.Companion + @"\HomeBaseline\2026.12.24.19\control-center-proof.jsonl", true, "previous anchor");
            Need(FirstAdoptionPlan.IndependentProofRelativePath != FirstAdoptionPlan.PriorProofRelativePath, true, "distinct proof files");
            var gate = typeof(FirstAdoptionPlan).GetMethod("ExactDigests", System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.NonPublic);
            object[] exact = {"Home", FirstAdoptionPlan.PriorVersion, FirstAdoptionPlan.PriorSource, FirstAdoptionPlan.PriorProof,
                "ControlCenter", FirstAdoptionPlan.NextVersion, FirstAdoptionPlan.NextSource, FirstAdoptionPlan.NextProof,
                FirstAdoptionPlan.Companion, FirstAdoptionPlan.Companion, FirstAdoptionPlan.Legacy, a, a,
                FirstAdoptionPlan.Controller, FirstAdoptionPlan.ControllerProof, FirstAdoptionPlan.Agent, FirstAdoptionPlan.Launcher,
                FirstAdoptionPlan.Capabilities};
            Need((bool)gate.Invoke(null, exact), true, "exact complete coordinate list");
            for (int i = 0; i < exact.Length; i++) {
                object[] mutated = (object[])exact.Clone();
                mutated[i] = ((string)mutated[i]) + "x";
                Need((bool)gate.Invoke(null, mutated), false, "mutated coordinate " + i);
            }
            Console.WriteLine("PASS: closed exact same-byte native plan and owner scope comparisons. No receipt, authority or activation.");
            return 0;
        }
    }
}
