using System;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

// Structural review only. No I/O, UI, DPAPI, marker, task, or approval writer.
// Inputs must eventually originate in an independently attested exact native
// producer holding the selected owner receipt, controller and companion proofs.
internal static class CafeControllerCompatibilityReview {
    internal sealed class Snapshot {
        internal string Owner, Pair, Previous, Binding, Route, Selection, Legacy,
            Capabilities, ControllerVersion, ControllerSource, Controller, ControllerProof,
            InventoryProfile, Inventory, CompanionFamily, CompanionVersion, CompanionSource,
            Companion, CompanionProof, OwnerEnrollmentReceipt, SelectionEnvelope,
            Producer, ProducerProof, Verifier, Root, StartupTask, Runtime, Agent;
    }
    internal const string Capabilities = "Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate";
    static bool Hex(string value, int length) {
        return value != null && Regex.IsMatch(value, "\\A[a-f0-9]{" + length + "}\\z", RegexOptions.CultureInvariant);
    }
    static bool Version(string value) {
        System.Version v;
        return value != null && Regex.IsMatch(value, @"\A20[0-9]{2}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z")
            && System.Version.TryParse(value, out v) && v.Minor >= 1 && v.Minor <= 12 && v.Build >= 1 && v.Build <= 31;
    }
    internal static string RouteDigest(string route) {
        if (String.IsNullOrEmpty(route) || route.Length > 131072) throw new ArgumentException("invalid route");
        using (var sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(new UTF8Encoding(false, true).GetBytes(route))).Replace("-", "").ToLowerInvariant();
    }
    static string[] Fields(Snapshot s) {
        return new [] { s.Owner, s.Pair, s.Previous, s.Binding, s.Route, s.Selection, s.Legacy,
            s.Capabilities, s.ControllerVersion, s.ControllerSource, s.Controller, s.ControllerProof,
            s.InventoryProfile, s.Inventory, s.CompanionFamily, s.CompanionVersion, s.CompanionSource,
            s.Companion, s.CompanionProof, s.OwnerEnrollmentReceipt, s.SelectionEnvelope,
            s.Producer, s.ProducerProof, s.Verifier, s.Root, s.StartupTask, s.Runtime, s.Agent };
    }
    static bool Valid(Snapshot s, string inventory) {
        if (s == null || !Hex(inventory, 64) || s.Owner == null ||
            !Regex.IsMatch(s.Owner, @"\AS-1-5-21-(?:[0-9]{1,10}-){3}[0-9]{1,10}\z") ||
            s.Capabilities != Capabilities || s.InventoryProfile != "Auto49" || s.Inventory != inventory ||
            s.CompanionFamily != "ControlCenter" || !Version(s.ControllerVersion) || !Version(s.CompanionVersion) ||
            !Hex(s.ControllerSource, 40) || !Hex(s.CompanionSource, 40) ||
            s.Controller == s.Previous || s.Selection != s.SelectionEnvelope) return false;
        foreach (string digest in new [] { s.Pair, s.Previous, s.Binding, s.Route, s.Selection, s.Legacy,
            s.Controller, s.ControllerProof, s.Companion, s.CompanionProof, s.OwnerEnrollmentReceipt,
            s.SelectionEnvelope, s.Producer, s.ProducerProof, s.Verifier, s.Root, s.StartupTask, s.Runtime, s.Agent })
            if (!Hex(digest, 64)) return false;
        return true;
    }
    // The held snapshot before display and reacquired snapshot after local
    // explicit approval must be byte-identical field-for-field. This result
    // says only that structural review could continue; it never says approved.
    internal static bool SameReviewContext(Snapshot before, Snapshot after, string pinnedInventory) {
        if (!Valid(before, pinnedInventory) || !Valid(after, pinnedInventory)) return false;
        string[] a = Fields(before), b = Fields(after);
        for (int i = 0; i < a.Length; ++i) if (!String.Equals(a[i], b[i], StringComparison.Ordinal)) return false;
        return true;
    }
}
