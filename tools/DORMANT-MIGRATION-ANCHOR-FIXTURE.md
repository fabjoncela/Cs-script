# Synthetic dormant admission anchor boundary

This is disarmed test code, not an admission mechanism or migration route. It
stacks directly on the merged protected-journal and six-item planning fixture;
it does not depend on the pending atomic write/recovery or controller selection
work. No production source imports it.

The fixture models the independently held anchor ciphertext digest as a
separate synthetic caller witness. The protected anchor binds the exact
synthetic identity (root, owner, pair, route, old/new controller, transaction),
marker ciphertext digest, journal ciphertext digest and phase/sequence in a
separate CurrentUser DPAPI entropy domain. Only exact canonical Prepared/1 or
Committed/2 and Restored/2 text is accepted. Missing or mismatched envelope or
expected anchor hash is refused; a terminal anchor is evidence only and cannot
issue another terminal transition. A terminal candidate requires exact
observations of all six new or all six old bytes, not mixed/unknown state.

The native disposable test creates an exclusive synthetic scratch directory,
persists the prepared anchor before the journal/marker, uses file creation and
flush/readback, and exercises a terminal anchor replacement. Each interruption
between the anchor and journal/marker leaves admission refused until the exact
whole set is observed. Replacing a terminal anchor before the independent
witness records its new digest is also refused. A stale Prepared anchor cannot
be replayed after the independently held digest records the terminal state.
The test exercises wrong binding, swapped DPAPI roles, malformed protected
canonical text, tamper, cross-journal identity, missing/foreign observations,
all six mixed/unknown byte positions, terminal replay, and both terminal phases.
Scratch cleanup is restricted to exact newly created known file bytes; no
recursive cleanup or real Cafe paths are used.

**Unproven production boundary:** this fixture has no independently admitted
native producer, durable external trusted holder, protected owner consent,
actual pair/controller/receipt or six-target write/recovery authority. The
caller witness is held in test-process memory, not a claim of persistent
anti-rollback authority. If the true external anchor and all receipts are
rolled back together, CurrentUser DPAPI alone does not prevent replay. A crash
between anchor publication and independent durable witness publication requires
a separately reviewed recovery protocol; the fixture intentionally refuses and
does not guess which bytes are authoritative. No automatic enrollment, native
start, registration, update, marker deletion or current PC state change is
implemented. The production #425 nonempty Starter fence remains mandatory.

Native Windows PowerShell 5.1:

    powershell.exe -NoProfile -NonInteractive -File tools/Test-CafeDormantMigrationAnchorFixture.ps1
