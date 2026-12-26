# Strict shared profile draft reference (review only)

This dependent test-only prototype follows the shared schema-v1 fixture
catalogue. It is an **inert Python reference**, not a shipped shared library,
browser editor, Windows adapter, API, or authorization route. It calls only
the exact reviewed backend pure validation functions supplied by the test.

The reference takes one existing canonical profile/graphics/CFG snapshot
and positive safely representable revision (1 through 2^53-1 in this prototype; broader backend SQLite revisions are not rounded), plus a closed request containing contract version,
profile ID, exact base revision, three base hashes and a typed patch. The
hashes match the backend canonical JSON/CFG digest convention, but are only
an equality witness; the module cannot authenticate a snapshot or person.
No source of truth is assumed from caller-provided data. A future real
adapter must independently obtain an authoritative fresh snapshot and verify
the separately authorized editor identity before any actual write.

Only a matching canonical base is staged. Missing metadata, stale revision
or hash, wrong profile identity, malformed transport and duplicate JSON
fields, invalid typed/ranged values, exponent overflow, malformed Unicode, oversized integer or deeply nested JSON and unknown patch keys refuse.
Normalization uses existing canonical backend semantics, preserving
historical or opaque fields unless the specific supported field is edited.
Legacy Windows import behavior is **unchanged**; a local/historical invalid
base is not silently normalized into an authorized save. A draft is a deep
copy, and neither success nor refusal changes snapshot/request objects.

The narrow initial patch contains:

- Typed profile settings (numbers/booleans) from schema v1. Profile identity,
  CFG filename/URL, website URL and voice/bind changes are deliberately
  excluded pending separate reviewed typed contracts and scope.
- Graphics refresh/scaling and typed settings from the exact catalogue.
  Resolution edits must contain width and height together. The existing
  strict canonical normalization enforces Exact refresh and allowed enums.
- An optional validated decimal sensitivity string. Only the value token in
  the one existing sensitivity line changes; indentation, comments, CRLF
  and all other opaque existing CFG text remain exact. An arbitrary raw CFG
  replacement, command string, token, execute/apply or custom script is
  never accepted.

The result is marked `reviewOnly: true`, `DraftStaged`, with source base
revision and changed/not-changed. It is not accepted by any existing API or
action runner. It never reads from a live service, writes files, saves profile
data, calls a real local control or changes game settings. Discarding this
result is sufficient to abandon the draft.

Run the review fixtures:

```powershell
python tools/test_strict_shared_draft_review.py --backend-checkout C:\path\to\cafelauncher-backend
```

The exact 43 existing canonical backend golden cases and 54 typed-draft
scenarios pass locally. Tests use all six default profiles, preserve Hue=-1
unless explicitly changed, verify strict numeric/boolean/enum and profile
identity failures, stale revision/hash, malformed/duplicate/non-finite JSON,
unknown/raw CFG refusal, exact changed/unchanged sensitivity and opaque CRLF
preservation, and immutable request/snapshot. The existing targeted review
workflow runs both baseline and new draft tests; no new production workflow,
token, permission or package is added.

Next: build Windows and browser pure adapters against these same typed
fixtures and rejection classes, not new guessed semantics. The browser
editor begins read/draft-only; before accepting real saves, separately
specify the user-scoped editor permission and current primary-backend
revision transaction. Public action sessions are not editor authority;
no private sync token should be exposed. Bind/website and other features
need separate explicit scope and typed contracts. Existing public verified
CFG reads and revision-pinned runner snapshots remain intact. Full three-
surface strict parity is **not** established by this reference.
