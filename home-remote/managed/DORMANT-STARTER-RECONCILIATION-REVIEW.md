# Dormant Starter reconciliation (disconnected review only)

This source checkpoint follows the exact Auto49 review candidate
`2e8f83a454ca40e7d518a249723cd3180157abbd`. It does not change the
historical Legacy42 closure, current installed controller, Starter state,
Home sign-in task, pairing, or public/private dashboard. The new module is
not imported by any production path, exports nothing, and explicitly refuses
any root except a fresh named disposable TEMP fixture. Its typed result is
observational only: `ReviewOnly=true`, `ReconciliationAuthorized=false`,
`ActivationAuthorized=false` always.

The positive fixture reuses the original private
`Open-CafeStarterRetainedDormantAtRoot` protected pending receipt and held
candidate verifier, and separately opens the exact old owner/controller-bound
`starter-accepted.v1` via `Open-CafePreviouslyAcceptedStarterInputs`. Native
Windows fixture evidence showed DPAPI Unprotect accepts trailing bytes outside
the protected payload. The disconnected review now also requires independently
retained producer-time SHA-256 pins of both sealed pending/accepted envelopes;
it compares their exact held streams before observation and again before success.
Missing, malformed, or mismatched pins return Unknown. Those pins are captured
at fixture preparation only, never inferred from files being classified. It
closes the root/slot inventory and rejects unfinished staging or unknown retirement history, checks held old controller and pairing, rejects
scoped-only partial state via the existing classifier, and requires two fresh,
same-authority observations of absent registration, receiver and optional
task under verified route/fences. The fixture injects observations and proof
authority (not real server or native observations), but exercises actual DPAPI
and held-file mechanisms with inert package contents. The old controller's
`Test-CafeControllerReplacementPreservesStarter` is unchanged and still
refuses the nonempty root even after a positive review.

- `DormantOnlyProven`: exact disposable dormant-only review evidence.
  It is **not** authorization to remove, archive, enroll, rebind or stage.
- `Partial`: scoped-without-active state or a known non-absent registration
  contradicts held dormant state; preserve and do not use ordinary retirement.
- `Unknown`: stale, missing, foreign, malformed, busy or changed evidence.
  Preserve all state; no fallback.

Run `Test-CafeDormantStarterReconciliationReview.ps1` in genuine standard-user
Windows PowerShell 5.1 with only a disposable TEMP fixture. It covers the
positive case, missing authorization/held proof, stale/wrong observations,
changed registration between reads, wrong owner/controller/pair, native
receiver/task/route/fence refusal, malformed fields, foreign inventory,
scoped-only state, missing or wrong envelope pins, pending/accepted/proof appended-byte and internal corruption refusal, repeated read,
unchanged file digests and unchanged replacement refusal.

A future independent verified native read-only adapter must obtain real
old-controller, existing pair/boot, exact independent immutable proof, native
receiver/task absence, exact activity/lease context and fresh authenticated
owner-only backend registration evidence (no side-effecting RPC). It must
also locate a genuine independently trusted preexisting outer-envelope digest
anchor for both retained sealed receipts. No such legacy anchor is established;
actual dormant reconciliation remains blocked without it. Never substitute a
new same-file digest or the synthetic fixture seams for that native authority. Only after a separate
explicit local owner approval may a reviewed dormant-only archive protocol
preserve the closed old evidence under its original identity; the current
active-enrollment retirement/history receipt cannot be repurposed. A scoped
partial or uncertain prior registration requires a separate durable
server-scope acknowledgment and exact protected partial archive protocol.
Do not delete, rename, manufacture an active receipt, enroll, or discard
state to make controller replacement pass. No archive path exists here.
