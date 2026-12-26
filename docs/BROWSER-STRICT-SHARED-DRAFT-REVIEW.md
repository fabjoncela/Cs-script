# Browser strict shared draft prototype (source review only)

This dependent DOM-free ES module is not integrated into the public web app,
private dashboard, Windows runtime, Web Runner or any Save route. It has no
fetch, network/storage access, UI action, credentials, token or permission.
It consumes raw JSON strings and the exact reviewed schema catalogue in an
inert test; a future production adapter must independently establish fresh
authoritative bundle evidence, editor identity/scope and atomic revision
admission. SHA equality is a consistency witness, never authorization.

The closed draft request follows the reviewed Python contract: positive safe
integer revision (at most 2^53-1), exact existing profile ID, three SHA-256
canonical base hashes, typed numeric/boolean and graphics patch, sensitivity
string only. Raw transport rejects duplicate fields (including decoded keys),
overflow integers, nonfinite values, excessive depth and size, invalid
Unicode, and distinguishes a float lexeme from an integer before validation.
Object keys are isolated from the prototype. The base must already be
canonical; website URL, voice bind and CFG mapping are opaque, not editable.
Resolution width/height edits are paired. Only the existing sensitivity
value token changes, preserving CRLF, indentation, comments and other commands.
The result is an inert reviewOnly DraftStaged preview, never a write or apply.

The shared vector generator runs the exact pinned backend/reference fixture
suite, records raw JSON transport and reference expected outcomes, then adds
accepted canonical golden values as exact no-op bases. The Node-only driver
compares exact results, typed refusal reasons, revision and hash identity,
and exercises duplicate/prototype/trailing-newline checks. The shared vectors also cover Python Unicode case-insensitive sensitivity spellings (long-s and dotted/dotless I), Python LF-only replacement boundaries, and exact backend URL quote-safe ASCII alphabets; browser normalization cannot silently admit those noncanonical bases. Ordinal identity and field-name vectors also reject embedded NUL and soft hyphen rather than treating them as equivalent. All 90 shared
typed/transport/canonical-base cases pass locally. This is bounded test parity,
not a full backend reimplementation: browser URL interpretation may reject
exotic legacy Python-canonical URLs rather than silently remap them; future
authorized Save must revalidate with the authoritative backend. Legacy local
imports and existing action runner behavior are unchanged.

Tests:

    python -B tools/shared_draft_vectors.py --backend-checkout <backend> | node tools/test_browser_strict_shared_draft_review.mjs

The existing shared schema source-review workflow runs this driver. No
production route, authentication, token, editing UI, or deployment is added.
