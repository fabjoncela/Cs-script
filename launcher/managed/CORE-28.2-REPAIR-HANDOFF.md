# Fixed Core 26.10 to 28.2 repair-companion review (source/build only)

The regular Core 28.2 Runtime and Setup are already immutable public
releases, IDs 501035153 and 501035896, exact source
`b32b7c1bc2d9e2c480c648de003afd355829b31d`. Ordinary runtime updates do not
replace the stable entry. Original enrollment must be exactly 26.10
(source `d02cce218c6dd93d3a8d885b1a891c10ec77b261`), not merely an installed
runtime version. The existing minimum floor 2026.12.19.14 is unchanged.

The 27.3 companion is held: actual disposable smoke 52335311806 passed
setup proof, original shortcut/window and default-No, then returned
`RecoveryRequired` after Yes. Its exact cause remains unknown. Do not
rerun those bytes or attempt Restore automatically. The old direct
operator acceptance is not evidence for the failed companion.

This separate fixed builder composes the exact pinned historical wrapper
without modifying it. The only substitutions are the current approved setup
identity and proof/archive digests, exact diagnostic operator at
`e6d62ad8c52c0a065755520744959e3b3ace82ee` with independent raw/CRLF module
pins, and an in-memory closed diagnostic. It reuses the same native path
fence, exact argument and trust pins, one default-No local consent, bounded
HTTPS downloads, read-held closure and no-writable-redirection rules. No
arbitrary command, original enrollment, setup source, or diagnostic path is
accepted. The current setup stable-entry closure is byte-identical to the
27.3 setup closure; this retarget and diagnostic do not assert the old
failure is fixed.

Only `RecoveryRequired` can emit a second `REPAIR_PHASE` diagnostic after
its unchanged terminal result. The diagnostic contains only fixed stage,
category, recovery-stage/category, journal presence and exact closure
Old/New/Mixed/Unknown; absent or malformed diagnostic becomes
`RecoveryDiagnosticUnavailable`. It never emits raw errors, local paths,
owner identifiers, hashes, receipts or state. Even Old/New observations do
not authorize recovery or prove readiness.

The separate source-only PR fixture composes and parses exact bytes,
checks immutable identities and the seven operator module pins, compares
unchanged native guard functions to the historical reviewed template,
refuses malformed diagnostic values and builds deterministic disposable
CMD bytes without invoking them. `cafe-core-repair-282-handoff-review.yml`
can subsequently attest only two fixed build artifacts (Upgrade and Restore)
after an owner-only first-attempt exact reviewed-main dispatch and fresh
immutable release metadata checks. Each artifact has the fixed CMD, shared
native helper and proof; the workflow cannot publish or install. The
historical .27.3 builder/source remains unchanged.

Before any use, independently verify actual exact retained build provenance,
closed artifacts, native DLL and CMD subject proofs, then separately run a
new genuine disposable attended 26.10-to-28.2 test with exact state/receipt
and shortcut evidence. Stop if the operator refuses or result is uncertain;
never infer success from build or source fixtures. Protected distribution
and attended owner approval are still separate; do not touch Home, Web Runner,
portable fallback, or an unrelated original Core enrollment.
