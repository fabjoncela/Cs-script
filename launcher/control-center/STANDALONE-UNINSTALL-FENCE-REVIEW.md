# Standalone uninstall mutation fence qualification (disarmed)

The prototype standalone Control Center uninstall review does not install or remove
anything in production. Its original file checks close the companion/helper
before removal and its final registry deletion uses a leaf name after a
separate ownership check. A cooperating install.lock alone does not prevent
an unexpected concurrent same-user registry writer. Do not activate it.

This separate native fixture qualifies three necessary primitive boundaries
on ephemeral Windows, not an admitted production helper:

1. Native registry transaction: open exact owned leaf with DELETE/query/set/
   enumerate rights in a bounded Kernel Transaction Manager transaction;
   verify complete closed values/types/no subkeys, set the *same opaque receipt*
   inside transaction to establish write intent, verify again, call NtDeleteKey
   on the exact held transacted key object (never parent-name deletion), and
   commit once. Verify peer visibility before commit, rollback, commit, and
   actual competing nontransacted value/name-replacement/subkey cases. The
   fixture retains exact Win32/NT/commit results, intermediate deletion/creation
   and bounded elapsed time. A private fixture-only split injects writes and
   name replacement after the final exact compare, and writes after native
   staging but before commit, without a second compare to conceal a broken
   native fence. It verifies actual terminal registry state even when
   both actors refuse, and treats unknown competing external result, partial replacement or
   inconclusive deadline as failure rather than success. Native stage/commit
   codes are reported; a dual refusal with an exactly preserved original
   state establishes only terminal safety, not operational progress or
   support for a positive removal. An unclassified internal refusal remains
   an operational blocker even if the exact poststate is preserved. If
   the platform does not provide the required semantics, block the production
   route: no name-based, recursive or nontransactional delete fallback.
   Microsoft documents that a regular registry key cannot be locked during a
   write, that transacted key operations participate in KTM, and that the native
   delete consumes the exact handle. The fixture tests the combination rather
   than assuming it.
   [Transacted registry open](https://learn.microsoft.com/windows/win32/api/winreg/nf-winreg-regopenkeytransactedw);
   [registry writes and deletion](https://learn.microsoft.com/windows/win32/sysinfo/writing-and-deleting-registry-data);
   [native exact handle deletion](https://learn.microsoft.com/windows-hardware/drivers/ddi/wdm/nf-wdm-zwdeletekey).
2. Native file proof fence: open with FILE_FLAG_OPEN_REPARSE_POINT, verify no
   reparse/alternate path/hard-linked proof and exact final native pathname,
   hold read-only companion/helper streams with no write/delete sharing
   throughout the transaction. Hold original directory handles without
   DELETE sharing; assert file/directory replacement attempts are blocked.
   A future helper must extend that held non-deletable native directory chain
   throughout fixed canonical user Programs and Center roots, including the
   verified shortcut and journal parents. Use exact independent attestation,
   not the fixture's inert digest; keep all base, slot and rollback bytes.
3. Append-only protected journal: do not rewrite a mutable phase file by
   name after releasing its check handle. Use fixed phase filenames create-only,
   durable Flush(true), CurrentUser DPAPI with entropy bound to exact owner,
   canonical roots and held native directory identities, registration ID and
   previous sealed-record digest in exact closed canonical record. Refuse
   collision, missing/out-of-order/changed or torn phase, even if DPAPI
   decrypts an appended sealed envelope. The fixture requires an independently
   retained exact sealed-byte digest in addition to parsed clear identity.
   The future complete
   journal must retain all phase read handles and independently verified
   companion/helper/shortcut identity through the mutation, use exactly one
   durable Removing before any shortcut or registry deletion, and verify
   post-state before append Removed. CurrentUser DPAPI is not a security
   boundary against a malicious program already operating as the same user;
   genuine separately admitted helper/selection provenance remains necessary.
   No new phase may be manufactured to repair an ambiguous old journal.

The fixture runs no helper or app, uses a random unique TEMP/HKCU review
root only and never touches the actual Installed Apps namespace, shortcuts,
pairing, task or managed files. It tests the native primitive boundaries,
not a production registry/shortcut/journal atomic transaction. A native
platform failure or inconclusive competing mutation is a blocker, not an
excuse to substitute a weaker deletion path.

Still required before production: all native tests; independent source,
proof/launch and fixed helper admission; complete create-only registration
and append-only removal journal integration with exact selected companion
and independently verified native helper; real Windows ACL/reparse/ancestor
race, interrupted registry/filesystem update and rollback fixtures; verify
single-user idle scope + no selection changes; separate owner authorization
to register and separately approve actual standalone shortcut removal. Do not
stop or uninstall any shared component. No production entry or authority is
provided by this source checkpoint.
