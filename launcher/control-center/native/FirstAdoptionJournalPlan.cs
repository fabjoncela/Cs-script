namespace CafeLauncher.CenterNative {
    // Pure create-only action planner for a future trusted host. Inputs are
    // observed held file digests and an already validated protected journal.
    // A caller cannot turn a plan into proof/consent or get a receipt here.
    internal enum FirstAdoptionAction {
        Refuse, CreateJournal, CreatePriorAnchor, CreateIndependentProof,
        CreateProtectedSelection, VerifyAndClearJournal, AlreadyCurrent, RecoverExactOwnedJournal
    }

    internal static class FirstAdoptionJournalPlan {
        internal const string JournalLeaf = "independent-enrollment.pending.v1";
        // "present" must be determined from actual no-reparse read handles.
        // A protected journal is validated by the host, not this pure helper.
        // Foreign occupancy, including an original Home proof at the
        // independent destination, never enters the create-only path.
        internal static FirstAdoptionAction Next(bool journalPresent, bool journalVerified,
            string priorAnchor, string independentProof, string selectedRecord,
            string expectedSelection, bool firstConsentFresh, bool currentAuthorityStable,
            bool journalOwnsAllObservedWrites) {
            if (!currentAuthorityStable || !FirstAdoptionPlan.IsDigest(expectedSelection)) return FirstAdoptionAction.Refuse;
            if (priorAnchor != null && priorAnchor != FirstAdoptionPlan.PriorProof) return FirstAdoptionAction.Refuse;
            if (independentProof != null && independentProof != FirstAdoptionPlan.NextProof) return FirstAdoptionAction.Refuse;
            if (selectedRecord != null && selectedRecord != expectedSelection) return FirstAdoptionAction.Refuse;
            if (selectedRecord != null && (priorAnchor == null || independentProof == null)) return FirstAdoptionAction.Refuse;
            if (independentProof != null && priorAnchor == null) return FirstAdoptionAction.Refuse;
            if (journalPresent && (!journalVerified || !journalOwnsAllObservedWrites)) return FirstAdoptionAction.Refuse;

            if (!journalPresent) {
                if (selectedRecord != null) return FirstAdoptionAction.AlreadyCurrent;
                // Do not infer ownership of abandoned partial writes or
                // reuse a previous affirmative owner review as first consent.
                if (priorAnchor != null || independentProof != null || !firstConsentFresh) return FirstAdoptionAction.Refuse;
                return FirstAdoptionAction.CreateJournal;
            }

            // Interrupted commit may always be inspected and recovered if
            // exact ownership of every existing byte has been independently
            // established. No new work resumes from an old consent.
            if (!firstConsentFresh) return FirstAdoptionAction.RecoverExactOwnedJournal;
            if (priorAnchor == null) return FirstAdoptionAction.CreatePriorAnchor;
            if (independentProof == null) return FirstAdoptionAction.CreateIndependentProof;
            if (selectedRecord == null) return FirstAdoptionAction.CreateProtectedSelection;
            return FirstAdoptionAction.VerifyAndClearJournal;
        }
    }
}
