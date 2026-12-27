# Routine Both Core coordination — disarmed source review

The merged release-intent prepare/stage helper makes a future exact reviewed
Core plan part of the intended source PR; the existing router already builds
and pilots that plan automatically. This separate review describes how to
eliminate the *second* manual dispatch without weakening the one genuine
protected reviewer for publishing Runtime and Setup.

## Existing routes stay distinct

The explicit manual Both mode remains owner-only, with a SHA-pinned real
protected approval row. The existing routine sequential Runtime/Setup mode
is unchanged. Proposed RoutineBoth is separately default-off. No current
switch, environment, active plan or workflow is edited by this review.
Future coordination must refuse conflicting enabled sequential and RoutineBoth
policies rather than choose one or silently fall back.

## Proposed admission

- The exact owner-reviewed same-repository source PR must have changed the
  Core plan alongside its intended code via the existing reviewed helper.
  GitHub must report the PR merged by the actual owner, exact main merge
  commit and the two reviewed parents. Re-read the current first-parent
  plan/source/base, exact version, latest complete immutable prior pair,
  target tag, successful source build (including exact named proof steps),
  and retained unique artifacts. No use of the old ready pointer, first
  matching draft, unrelated source, or historical stale plan.
- The distinct RoutineBoth plan must never bypass the actual disposable
  Setup, previous-to-candidate Update and induced failed-start Rollback.
  Require one unique first-attempt bot-dispatched real pilot, main workflow
  identity and all five successful real jobs, one exact closed receipt
  archive ID/size/digest from that attempt. Refuse all target releases,
  partial or unidentifiable drafts (including an untagged slug), duplicate
  prior promotions, stale/invalid/changed evidence, and failed attempts.
- The existing Read-CorePairedApproval pure freeze function validates the
  exact complete receipt row and canonical pair SHA. The new disarmed
  prototype checks actual bounded supplied archive bytes against metadata and
  exact candidate outer archive coordinates; it does not download bytes,
  verify all candidate inner signatures, dispatch, or authorize publication.
  Independently verified native archive/manifest/runtime/setup proofs remain
  required before publication.
- Future router: only when owner-authorized routine build+RoutineBoth
  switches are both on, legacy auto promotion off, and the above exact
  source+pilot evidence qualifies, admit one bot RoutineBoth workflow
  dispatch with exact pilot run ID/source/version/receipt identity. Keep
  normal manual Both admission, workflow inputs, owner actor, and protected
  manual approval row unchanged. No second dispatch or automatic recovery.
- Future separated read-only admission job verifies exact receipt and freezes
  pair SHA *before* the existing genuine protected cafe-core-production
  reviewer; show exact candidate/pilot/source/pair digest to that reviewer.
  After approval, re-read current main/plan/owner PR, prior/target, exact
  pilot/receipt and compare the entire frozen snapshot (including pair SHA).
  Only its own exact in-progress first attempt may be excluded from the
  prior-promotion refusal. If main moved, approval or evidence expired,
  duplicate/retry/partial state exists, stop. Do not treat a CI result,
  policy text, or synthetic snapshot as actual authority.
- Inside the same protected job verify dedicated fresh repository
  immutability with the existing read-only scoped credential, then reuse
  the actual independently verified paired preflight Runtime + Setup,
  exact ID-bound upload and Runtime-before-Setup immutable finalization.
  Reuse current one-reviewer pair concurrency, Latest, locked-release and
  native digest gates. Preserve old manual Both owner-only checks rather
  than widening them for a bot. A separate fixed authenticated RoutineBoth
  caller and shared internal sequence require independent native and hosted
  review. No auto cleanup or second publish after an uncertain result.

The disarmed module has no network/write adapter, CLI, workflow dispatch,
GITHUB_OUTPUT, release or production mode. Its read-only API is supplied by
offline fixtures. Outputs explicitly disclaim dispatch/publication authority.
The existing active router/promoter/current flags remain unchanged. The
actual current incomplete 27.1 draft is not eligible evidence and is never
deleted, adopted, skipped or repaired by this review. Do not retrofit
already-built 27.3 to an old active plan. Use future exact approved version
and latest complete compatible prior only.

Offline fixture:

    python -B -m unittest discover -s tools -p test_cafe_core_routine_both_review.py -v

Before a follow-up production integration: independent review of actual
owner merge provenance, immutable prior/receipt and native paired common
sequence; exact read-only router/admission/protected workflow source tests;
real disposable hosted qualification with no production release authority.
Actual owner approval of scope and separately enabled policy still required.
