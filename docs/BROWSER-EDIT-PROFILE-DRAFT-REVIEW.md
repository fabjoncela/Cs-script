# Edit Profile browser draft lifecycle (source review only)

This is an inert next-stage form/selection adapter on top of the merged [strict browser draft prototype](BROWSER-STRICT-SHARED-DRAFT-REVIEW.md). It is not part of the public web app, private Home Remote, a Windows release or any profile Save API. It has no DOM, storage, network, token, user identity, credential, Save, Apply, command or operational permission. The checked-in catalogue is the prior reviewed schema fixture, not an authorization record.

## Review contract

- An exact profile selection starts a correlated load with a local, opaque object ticket. The caller must supply the exact raw canonical snapshot `{revision,profile,graphics,cfg}`; the existing strict parser, no-op draft validation and canonical hashes validate the bundle shape and profile identity. The code owns a copy of the reviewed catalogue. Locally computed hashes establish consistency only, not a fresh authoritative server response or a user's right to save. A new selection/reload/close invalidates prior asynchronous results. No old base is silently reused or merged across profiles/revisions. Within one editor instance, a lower revision or conflicting hashes at the same already-observed revision are refused even after reload/close; this memory-only observation is not durable authoritative freshness evidence.
- Form values are a closed JSON array of at most 64 `{section,field,value}` rows, bounded to 64 KiB. Numeric HTML text is accepted only as the exact safe-integer decimal spelling (no whitespace, exponent, decimal, overflow, leading zero, plus sign or negative zero). Boolean input must be an actual boolean, not string coercion. Refresh policy uses the exact allowed spelling. Duplicate, unsupported and prototype-like fields refuse. The existing shared strict draft adapter validates the actual ranges/enums, paired game width/height, sensitivity and complete canonical result; it remains the only validation implementation. No whole CFG, voice binding, identity/CFG mapping, arbitrary URL or other protected change is allowed. Desktop refresh policy is unchanged.
- Preview is in-memory, immutable and review-only. It exposes editable profile/graphics primitive fields, selected profile, base revision, changed flag and an explicitly staged sensitivity value only. It never exposes raw CFG, opaque/credential-like fields, original request/hashes or full staged bundle. No raw CFG parser is duplicated; reading/displaying the current sensitivity remains a separate future safe projection of the canonical strict reader. A failed edit discards the previous preview; a newer stage supersedes any older asynchronous stage. `DraftStaged` is not Saved or Applied.
- A future real web editor needs separate browser route/rendering and independently authenticated, short-lived per-profile edit grants, no shared sync bearer in the browser. Require fresh exact server bundle, identity/scope, anti-CSRF, atomic expected revision and server-side revalidation of the exact typed patch, bounded idempotent result, opaque CFG preservation and mirror transaction. On stale revision, show conflict and load fresh data explicitly; never auto-reapply or silently overwrite. Public action session/CSRF and a locally staged draft confer no Save permission. Windows Apply remains an independent verified action with existing Steam/account/path/readiness checks. No Home Agent/Controller/Starter/Runner update route change.

## Fixtures and implementation order

1. Keep this adapter source-only and independently review its narrow field projection and asynchronous lifecycle.
2. Add a real read-only editor shell separately, with explicit Loading/Ready/Refused/Closed, cancellation, dirty preview, stale base and accessible/mobile controls. Obtain fresh authoritative bundle proof and authorized profile scope independently; do not ship actual Save yet.
3. Separately review server edit authorization, expected-revision transaction and exact typed patch with safe receipt, audit and opaque-field preservation. Never turn this prototype into a generic whole-bundle submit route.
4. Integrate explicit Save only after that independent server authority and actual disposable cross-mode acceptance; keep CS2 graphics/history and local Apply as separate gated steps.

Test using the pinned backend/reference generator:

```
python -B tools/shared_draft_vectors.py --backend-checkout <backend> | node tools/test_browser_edit_profile_draft_review.mjs
```

Local review compares 30 exact reference-accepted typed form/previews with current base and staged results, checks 25 refusal cases and real asynchronous digest interleaving across reload/close/profile mismatch/new stage, immutable projection and no opaque request/CFG field. These tests are added alongside the existing 90 strict browser transport/draft vectors, not a substitute for them. No live editor, Save authority, profile mutation or hardware action is claimed.
