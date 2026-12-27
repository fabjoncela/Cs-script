# Shared schema v1 review catalogue and behavioral fixtures (review only)

This is task #27's first bounded source/test step, not shared runtime code. It
does not change CafeLauncher, Web Runner, backend, browser, update routes,
permissions, profile synchronization, or installed components. Component
decoupling remains a separate Codex assignment.

## Exact baseline and use

`tools/fixtures/shared-schema-v1.json` freezes one language-neutral catalogue
of the **existing** six profile IDs, CFG mapping, profile fields/defaults,
numeric and boolean rules, graphics ranges/enums and required settings,
and existing viewer metadata. The source is backend
[5141f649bdf00789d9bf5d8ea76e31d2e6d6fd96](https://github.com/fabjoncela/cafelauncher-backend/commit/5141f649bdf00789d9bf5d8ea76e31d2e6d6fd96),
exact `validation.py` SHA-256
`c89bb1ee7e1c09be268f800a6d0e6c8795c95a08c30d4aa1fff3b0b4a4c04c3c`.
This is review fixture data, not a new source of operational authority.
No runtime dynamically fetches or consumes it.

The fixture runner compares that catalogue to the exact original Git blob
(no working-tree source variant), then executes its pure validators. It
also extracts only three existing pure functions from the actual launcher
AST on Windows PowerShell 5.1; no startup or local user settings are read.
The 43 expected canonical backend cases and 29 actual Windows legacy
observations cover all six default profiles, missing width/height defaults,
scaling fallback, exact refresh, legacy enums, type/range/required/unknown
field failure, CFG sensitivity, unchanged opaque CFG lines and NUL handling.
The comparison is structural and type-exact; Boolean/integer or integer/float
equality in Python cannot mask a mismatch.

Run locally on ordinary Windows with an existing backend Git checkout:

```powershell
python tools/test_shared_schema_v1_review.py --backend-checkout C:\path\to\cafelauncher-backend
```

The targeted read-only CI workflow fetches that exact backend source,
retains no checkout credential, and runs the same fixture. It is triggered
only by this review's test files or manual dispatch, not every launcher edit.
It never uses real profile tokens, contacts profile endpoints, starts games,
writes or uploads profile/CFG files, or installs anything.

## Discrepancy ledger: do not silently make legacy import strict

The existing Python canonical save validators and Windows legacy read/import
normalization are **different boundaries**. The following are deliberately
recorded as observed divergence rather than masked as parity or fixed by
weakening backend validation:

| Case | Strict backend canonical | Actual legacy Windows observation |
| --- | --- | --- |
| graphics-string | Reject string numeral | Accept/coerce integral string |
| graphics-unknown | Reject unknown Settings field | Ignore unsupported field |
| graphics-wrong-schema | Reject schema other than 1 | Canonicalizes result to 1 |
| graphics-missing-schema | Reject missing schema | Canonicalizes result to 1 |
| graphics-unknown-top | Reject unknown top-level field | Ignores unsupported field |
| graphics-bad-display-policy | Reject unsupported policy | Canonicalizes to ApplyPreset |
| cfg-nul | Reject NUL in whole CFG | Pure Windows sensitivity parser still reads valid sensitivity; this is not full-file validation or permission to install |

Existing Windows profile import is not a strict pure save validator, so
the 14 profile cases currently have canonical backend expectations only.
The Windows CFG observer returns a normalized sensitivity string, not full
text. A separate explicit expected observation is supplied for those cases.
There is no browser draft validator yet. A passed fixture therefore means
the recorded backend and legacy observations match, **not** that the three
surfaces already have identical strict behaviors.

## Next steps, in order

1. Review this catalogue and discrepancy ledger. Retain explicit distinction
   between tolerant historical imports and canonical strict draft/save input.
   Do not modify legacy parsing merely to make tests green.
2. Build pure typed strict-save adapters for Windows and browser, with the
   existing backend validator as canonical semantics. Generate/check public
   field and enum metadata from the reviewed shared contract rather than
   separately guessing options. Test identical normalized values and stable
   typed rejection classes (not localized error text). Extend cases for
   typed CFG patch, preserving untouched lines, crosshair/import and history
   draft operations, stale revision, conflict and discard.
3. Only after source-only parity, use the contract for read/draft-only
   browser editing. Current public profile/graphics/CFG reads and
   revision-pinned verified runner snapshots remain unchanged. Arbitrary
   raw CFG browser writes and command payloads remain forbidden.
4. Actual save stays separate: require independent narrow editor
   authentication, current verified primary-backend revision and existing
   atomic write validation, explicit confirmation/conflict handling, and
   no new authority from public action sessions or the Web Runner.
   Existing private sync/publish token is not a browser credential.
5. Exercise actual disposable browser and Windows acceptance before any
   approved publication. Never change Home Agent, controller, Starter,
   pairing, update proof or launch permission based on these fixtures.
