#if CAFE_DISPOSABLE_JOURNAL
using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Principal;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Text;

namespace CafeLauncher.CenterNative {
    // Real Windows file/DPAPI crash-recovery fixture, compiled ONLY for
    // the disposable test executable. No production selection or marker
    // leaf, account pairing, installed path, or actual consent.
    internal sealed class DisposableProofJournal : IDisposable {
        readonly string root, prior, independent, receipt, journal;
        readonly string owner;
        readonly byte[] priorBytes, independentBytes, receiptBytes, journalBytes, entropy;
        readonly string receiptHash, journalHash;
        readonly bool reopenedOnly;
        bool recoveryCompleted;
        readonly List<string> directories = new List<string>();

        static string Digest(byte[] bytes) {
            using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
        }

        static void Require(bool ok, string description) {
            if (!ok) throw new InvalidDataException(description);
        }

        static DirectorySecurity PrivateDirectory(SecurityIdentifier user) {
            var acl = new DirectorySecurity();
            acl.SetAccessRuleProtection(true, false);
            acl.AddAccessRule(new FileSystemAccessRule(user, FileSystemRights.FullControl,
                InheritanceFlags.ObjectInherit | InheritanceFlags.ContainerInherit,
                PropagationFlags.None, AccessControlType.Allow));
            return acl;
        }

        static void CheckPath(string path, bool directory) {
            if (!Path.IsPathRooted(path) || Path.GetFullPath(path) != path ||
                new DriveInfo(Path.GetPathRoot(path)).DriveType != DriveType.Fixed) throw new InvalidDataException("Fixture path refused.");
            for (string item = path; item != null; item = Path.GetDirectoryName(item)) {
                var attr = File.GetAttributes(item);
                if ((attr & FileAttributes.ReparsePoint) != 0 ||
                    ((attr & FileAttributes.Directory) != 0) != (directory || item != path))
                    throw new InvalidDataException("Fixture redirected path.");
            }
        }

        string Snapshot(string path) {
            CheckPath(Path.GetDirectoryName(path), true);
            try { CheckPath(path, false); }
            catch (FileNotFoundException) { return null; }
            using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read)) {
                if (f.Length < 1 || f.Length > 4 * 1024 * 1024) throw new InvalidDataException("Fixture leaf length refused.");
                using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(f)).Replace("-", "").ToLowerInvariant();
            }
        }

        static byte[] Seal(string clear, byte[] entropy) {
            byte[] bytes = Encoding.UTF8.GetBytes(clear);
            try { return ProtectedData.Protect(bytes, entropy, DataProtectionScope.CurrentUser); }
            finally { Array.Clear(bytes, 0, bytes.Length); }
        }

        static bool CheckSeal(byte[] sealedBytes, byte[] entropy, string expected) {
            byte[] clear = ProtectedData.Unprotect(sealedBytes, entropy, DataProtectionScope.CurrentUser);
            try { return Encoding.UTF8.GetString(clear) == expected; }
            finally { Array.Clear(clear, 0, clear.Length); }
        }

        // Persist the exact already-sealed selection inside the authenticated
        // journal. DPAPI ciphertext is randomized; recovery must never
        // regenerate it or depend on the pre-crash process's memory.
        string JournalPrefix { get { return "DisposableFixtureOnly|JournalV2|" + owner + "|" + root.ToUpperInvariant() + "|" + FirstAdoptionPlan.PriorProof + "|" + FirstAdoptionPlan.NextProof + "|"; } }
        string JournalText { get { return JournalPrefix + Convert.ToBase64String(receiptBytes); } }
        string ReceiptText { get { return "DisposableFixtureOnly|Selection|" + owner + "|" + root.ToUpperInvariant() + "|" + FirstAdoptionPlan.PriorProof + "|" + FirstAdoptionPlan.NextProof; } }

        DisposableProofJournal(Dictionary<string, byte[]> evidence, string reopenRoot = null) {
            reopenedOnly = reopenRoot != null;
            priorBytes = evidence[FirstAdoptionProofResources.HomeProof];
            independentBytes = evidence[FirstAdoptionProofResources.IndependentProof];
            Require(Digest(priorBytes) == FirstAdoptionPlan.PriorProof && Digest(independentBytes) == FirstAdoptionPlan.NextProof, "Fixture proof identity.");
            using (var actor = WindowsIdentity.GetCurrent()) {
                Require(actor.IsAuthenticated && actor.User != null && !actor.IsSystem, "Fixture owner.");
                owner = actor.User.Value;
                string parent = Path.GetFullPath(Path.GetTempPath()).TrimEnd(Path.DirectorySeparatorChar);
                CheckPath(parent, true);
                root = reopenRoot ?? Path.Combine(parent, "CafeCenterDisposableProofJournal-" + Guid.NewGuid().ToString("N"));
                string leaf = Path.GetFileName(root);
                Guid fixtureId;
                const string prefix = "CafeCenterDisposableProofJournal-";
                Require(Path.GetDirectoryName(root) == parent &&
                    leaf.StartsWith(prefix, StringComparison.Ordinal) &&
                    Guid.TryParseExact(leaf.Substring(prefix.Length), "N", out fixtureId),
                    "Unexpected fixture recovery root.");
                if (reopenRoot == null) Require(!Directory.Exists(root) && !File.Exists(root), "Fixture collision.");
                foreach (string path in new [] {root, Path.Combine(root, "Slots"),
                    Path.Combine(root, "Slots", FirstAdoptionPlan.Companion),
                    Path.Combine(root, "Slots", FirstAdoptionPlan.Companion, "HomeBaseline"),
                    Path.Combine(root, "Slots", FirstAdoptionPlan.Companion, "HomeBaseline", FirstAdoptionPlan.PriorVersion)}) {
                    if (reopenRoot == null) Directory.CreateDirectory(path, PrivateDirectory(actor.User));
                    directories.Add(path);
                    CheckPath(path, true);
                }
            }
            prior = Path.Combine(root, FirstAdoptionPlan.PriorProofRelativePath);
            independent = Path.Combine(root, FirstAdoptionPlan.IndependentProofRelativePath);
            // Different names and entropy from any installed authority!
            receipt = Path.Combine(root, "fixture-selection.sealed");
            journal = Path.Combine(root, "fixture-journal.pending");
            entropy = Encoding.UTF8.GetBytes("DisposableCafeCenterProofJournal-v1|" + root.ToUpperInvariant() + "|" + owner);
            if (reopenRoot == null) {
                receiptBytes = Seal(ReceiptText, entropy);
                receiptHash = Digest(receiptBytes);
                journalBytes = Seal(JournalText, entropy);
                journalHash = Digest(journalBytes);
            } else {
                // Recover exclusively from the persisted protected journal,
                // never a digest/receipt supplied by the original process.
                journalBytes = ReadBounded(journal, 8192);
                journalHash = Digest(journalBytes);
                byte[] clear = ProtectedData.Unprotect(journalBytes, entropy, DataProtectionScope.CurrentUser);
                try {
                    string text = new UTF8Encoding(false,true).GetString(clear);
                    Require(text.StartsWith(JournalPrefix,StringComparison.Ordinal), "Recovered journal scope mismatch.");
                    string encoded = text.Substring(JournalPrefix.Length);
                    receiptBytes = Convert.FromBase64String(encoded);
                    Require(receiptBytes.Length >= 1 && receiptBytes.Length <= 4096 &&
                        Convert.ToBase64String(receiptBytes) == encoded &&
                        CheckSeal(receiptBytes, entropy, ReceiptText), "Recovered selection identity rejected.");
                    receiptHash = Digest(receiptBytes);
                } finally { Array.Clear(clear,0,clear.Length); }
                Require(JournalVerified(), "Recovered exact journal rejected.");
            }
        }

        void WriteNew(string path, byte[] bytes) {
            CheckPath(Path.GetDirectoryName(path), true);
            using (var f = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                f.Write(bytes, 0, bytes.Length);
                f.Flush(true);
            }
            Require(Snapshot(path) == Digest(bytes), "Fixture committed bytes changed.");
        }

        static byte[] ReadBounded(string path, int max) {
            CheckPath(path, false);
            using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read)) {
                if (f.Length < 1 || f.Length > max) throw new InvalidDataException("Fixture protected leaf length refused.");
                var bytes = new byte[(int)f.Length];
                int offset = 0;
                while (offset < bytes.Length) {
                    int count = f.Read(bytes,offset,bytes.Length-offset);
                    if (count == 0) throw new InvalidDataException("Fixture protected leaf truncated.");
                    offset += count;
                }
                return bytes;
            }
        }

        byte[] ReadExactReceipt(string path, string digest, int length) {
            CheckPath(path, false);
            using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read)) {
                if (length < 1 || length > 8192 || f.Length != length) throw new InvalidDataException("Fixture receipt length refused.");
                var bytes = new byte[length];
                int offset = 0;
                while (offset < length) {
                    int count = f.Read(bytes, offset, length - offset);
                    if (count == 0) throw new InvalidDataException("Fixture receipt truncated.");
                    offset += count;
                }
                if (Digest(bytes) != digest) throw new InvalidDataException("Fixture receipt digest changed.");
                return bytes;
            }
        }
        bool JournalVerified() {
            return Snapshot(journal) == journalHash && CheckSeal(ReadExactReceipt(journal,journalHash,journalBytes.Length), entropy, JournalText);
        }

        bool ReceiptVerified() {
            return Snapshot(receipt) == receiptHash && CheckSeal(ReadExactReceipt(receipt,receiptHash,receiptBytes.Length), entropy, ReceiptText);
        }

        bool RemoveExact(string path, string hash) {
            if (Snapshot(path) == null) return true;
            if (Snapshot(path) != hash) return false;
            File.Delete(path);
            return Snapshot(path) == null;
        }

        FirstAdoptionAction Observe(bool freshFixtureConsent) {
            bool hasJournal = Snapshot(journal) != null;
            bool validJournal = hasJournal && JournalVerified();
            string priorHash = Snapshot(prior), nextHash = Snapshot(independent), selectedHash = Snapshot(receipt);
            bool owned = validJournal &&
                (priorHash == null || priorHash == FirstAdoptionPlan.PriorProof) &&
                (nextHash == null || nextHash == FirstAdoptionPlan.NextProof) &&
                (selectedHash == null || ReceiptVerified());
            return FirstAdoptionJournalPlan.Next(hasJournal, validJournal, priorHash, nextHash, selectedHash, receiptHash,
                freshFixtureConsent, true, owned);
        }

        FirstAdoptionAction Step() {
            var action = Observe(true);
            switch(action) {
                case FirstAdoptionAction.CreateJournal: WriteNew(journal, journalBytes); break;
                case FirstAdoptionAction.CreatePriorAnchor: WriteNew(prior, priorBytes); break;
                case FirstAdoptionAction.CreateIndependentProof: WriteNew(independent, independentBytes); break;
                case FirstAdoptionAction.CreateProtectedSelection: WriteNew(receipt, receiptBytes); break;
                case FirstAdoptionAction.VerifyAndClearJournal:
                    Require(ReceiptVerified() && JournalVerified() &&
                        Snapshot(prior) == FirstAdoptionPlan.PriorProof && Snapshot(independent) == FirstAdoptionPlan.NextProof &&
                        RemoveExact(journal, journalHash), "Fixture completion verification.");
                    break;
            }
            return action;
        }

        bool Recover() {
            // No replay of old fixture consent. Refuse foreign/unknown
            // state before removing any exact owned staged bytes.
            if (Observe(false) != FirstAdoptionAction.RecoverExactOwnedJournal || !JournalVerified()) return false;
            if (Snapshot(receipt) != null && !ReceiptVerified()) return false;
            recoveryCompleted = RemoveExact(receipt, receiptHash) &&
                RemoveExact(independent, FirstAdoptionPlan.NextProof) &&
                RemoveExact(prior, FirstAdoptionPlan.PriorProof) &&
                RemoveExact(journal, journalHash);
            return recoveryCompleted;
        }

        public void Dispose() {
            // A read/recovery instance cannot erase evidence merely because
            // verification or recovery refused. Only completed recovery may
            // remove its now-empty exact fixture directories.
            if (reopenedOnly && !recoveryCompleted) return;
            // Disposable-only exact fixture cleanup. Never recursive or
            // remove a foreign file. Committed fixture has no real effect.
            foreach (var row in new [] {
                new [] {receipt,receiptHash}, new [] {independent,FirstAdoptionPlan.NextProof},
                new [] {prior,FirstAdoptionPlan.PriorProof}, new [] {journal,journalHash}}) {
                try { RemoveExact(row[0],row[1]); } catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
            for (int i=directories.Count-1;i>=0;i--) {
                try { CheckPath(directories[i], true); Directory.Delete(directories[i], false); }
                catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
        }

        internal static void Run(Dictionary<string, byte[]> exactEvidence) {
            FirstAdoptionAction[] steps = { FirstAdoptionAction.CreateJournal, FirstAdoptionAction.CreatePriorAnchor,
                FirstAdoptionAction.CreateIndependentProof, FirstAdoptionAction.CreateProtectedSelection, FirstAdoptionAction.VerifyAndClearJournal };
            // Each simulated interruption restores the exact original absent
            // fixture state, with no owner/production receipt and no replay.
            for(int cut=1;cut<steps.Length;cut++) {
                using (var fixture = new DisposableProofJournal(exactEvidence)) {
                    for (int i=0;i<cut;i++) Require(fixture.Step() == steps[i], "Fixture step rejected.");
                    Require(fixture.Observe(false) == FirstAdoptionAction.RecoverExactOwnedJournal, "Stale consent replay.");
                    // New instance has no original in-memory sealed selection
                    // or journal values; it reconstructs exact ownership
                    // only from the same-user authenticated bytes on disk.
                    using (var reopened = new DisposableProofJournal(exactEvidence,fixture.root)) {
                        Require(reopened.Observe(false) == FirstAdoptionAction.RecoverExactOwnedJournal, "Reopened fixture authority mismatch.");
                        Require(reopened.Recover(), "Reopened fixture rollback failed.");
                        Require(reopened.Snapshot(reopened.journal)==null && reopened.Snapshot(reopened.receipt)==null,
                            "Reopened fixture rollback leftovers.");
                    }
                    // Disposer of reopened fixture may remove empty own
                    // dirs; no path/content is recreated from stale consent.
                    Require(!Directory.Exists(fixture.root) || (fixture.Snapshot(fixture.journal)==null && fixture.Snapshot(fixture.prior)==null &&
                        fixture.Snapshot(fixture.independent)==null && fixture.Snapshot(fixture.receipt)==null), "Fixture rollback leftovers.");
                }
            }
            using (var fixture = new DisposableProofJournal(exactEvidence)) {
                Require(fixture.Step() == steps[0], "Fixture tamper stage.");
                byte[] tampered = (byte[])fixture.journalBytes.Clone();
                tampered[tampered.Length-1] ^= 1;
                Require(fixture.RemoveExact(fixture.journal,fixture.journalHash), "Fixture tamper setup.");
                fixture.WriteNew(fixture.journal,tampered);
                bool rejected = false;
                try { using (var reopened = new DisposableProofJournal(exactEvidence,fixture.root)) {} }
                catch (CryptographicException) { rejected = true; }
                catch (InvalidDataException) { rejected = true; }
                Require(rejected && fixture.Snapshot(fixture.journal)==Digest(tampered), "Tampered journal accepted or rewritten.");
                Require(fixture.RemoveExact(fixture.journal,Digest(tampered)), "Explicit fixture sentinel cleanup.");
            }
            using (var fixture = new DisposableProofJournal(exactEvidence)) {
                foreach (var step in steps) Require(fixture.Step() == step, "Fixture complete progression.");
                Require(fixture.Observe(false) == FirstAdoptionAction.AlreadyCurrent && fixture.ReceiptVerified(), "Fixture idempotent selection.");
            }
            using (var fixture = new DisposableProofJournal(exactEvidence)) {
                Require(fixture.Step() == steps[0] && fixture.Step() == steps[1], "Fixture conflict stage.");
                // Original Home proof occupying independent leaf: preserve,
                // don't replace it with independent proof or remove it.
                fixture.WriteNew(fixture.independent, fixture.priorBytes);
                Require(fixture.Step() == FirstAdoptionAction.Refuse, "Fixture foreign proof candidate accepted.");
                using (var reopened = new DisposableProofJournal(exactEvidence,fixture.root)) {
                    Require(!reopened.Recover(), "Reopened foreign conflict accepted.");
                }
                Require(fixture.Snapshot(fixture.independent)==FirstAdoptionPlan.PriorProof &&
                    fixture.Snapshot(fixture.prior)==FirstAdoptionPlan.PriorProof &&
                    fixture.Snapshot(fixture.journal)==fixture.journalHash,
                    "Refused reopened recovery modified evidence.");
                // Explicit test-owned sentinel cleanup, not recovery behavior.
                Require(fixture.RemoveExact(fixture.independent,FirstAdoptionPlan.PriorProof), "Fixture sentinel cleanup.");
                Require(fixture.Recover(), "Fixture exact recovery after test foreign sentinel removal.");
            }
        }
    }
}
#endif
