# Legacy dormant Starter: preservation-only recovery design

**Disarmed source design. No native executable, enrollment, authority, move,
cleanup, or production consumer is implemented.** The result of the current
strict dormant classifier remains `Unknown` without its independent historical
outer-envelope pins. A preservation transaction is not a dormant ownership
classification or a substitute for those pins.

## Why the legacy evidence cannot be promoted

Retained Controller 2026.12.26.6 source `555e0cb0227683f16892f19279eb5c94f964e2f0`:

- `CafeManagedGitHubStarterFirstEnrollment.psm1` blob
  `146c6d2165ce90ea37e7fd2d5adc7822d01cfed1`,
  `Publish-CafeStarterDormantSeedAtRoot`: constructs a CurrentUser-DPAPI
  pending envelope; checks the staged file against the temporary `$sealed`
  bytes, moves the closed staging directory, returns Status/Version/SourceSha.
  No prior outer-envelope fingerprint survives in the receipt or result.
- `CafeManagedGitHubRuntimeAttestation.psm1` blob
  `7192865fb772a5f4e68581cea9cb4ba88696080f`,
  `Write-CafeStarterAcceptedCoordinates`: seals owner, controller, version,
  source and manifest/package/proof digests. It does not retain the outer
  accepted-envelope digest or cross-bind the pending envelope.
- The closed committed `github-home-active.v1` schema 2/3 binds owner,
  Controller digest, runtime baseline, legacy route, source/floor and trusted
  verifier/root; it does not bind either Starter envelope or a first-boot
  acceptance nonce. `--home-status` is exact installed selection evidence,
  not independent proof of a live controller/worker or a vacant Starter.
- `CafeManagedGitHubStarterReviewState.psm1` blob
  `6a45c641dca31ad9540e730f77ad53df26a42e4f` has a distinct active-enrollment
  retirement archive which hashes files only after authenticated enrollment,
  StarterOff, remote acknowledgment and exact owned cleanup. Its scope must
  not be reused for this unknown legacy evidence.

Native fixture evidence in the disconnected #495 review showed Windows DPAPI
can accept appended bytes beyond the protected payload. Current-file digests,
re-encryption, success of Unprotect, timestamps, old asset hashes, a synthetic
fixture pin or current controller status cannot create a genuine earlier pin.
Only an independently trusted preexisting backup/record bound to these exact
same envelopes could do so. No such anchor was established by the bounded
cloud source/checkpoint review; the actual PC was not accessed. If one exists,
verify its original provenance and use the existing strict classification instead.

## Alternative future owner choice: preserve unknown legacy evidence

If independent prior pins genuinely cannot be located, leave classification
`Unknown`. A distinct explicit owner decision could authorize **preservation of
unclassified evidence** to an isolated archive, not a claim that the old tree
is a verified owned DormantOnly seed. The future native helper must be
independently attested under a closed capability and separate owner approval;
no review artifact, loose script, caller-supplied observation map, or existing
ordinary Home controls grant that capability. Do not activate this design until
its independently reviewed native implementation and disposable tests pass.

Before even presenting a confirmation, require all of the following:

1. Independently verify exact original pinned Controller .26.6 image and
   immutable proof, genuine existing local committed boot/retained runtime,
   task XML and SDDL, owner SID, exact pair digest, single unlocked current
   interactive session, actual controller and worker process identities and
   lifetime/creation times. Use existing authenticated boot/route comparisons;
   no new positive authority from `--home-status` or a path hash alone. No
   task/startup/permissions changes; no legacy or arbitrary command fallback.
2. Under existing Home handoff/activity and applicable Starter fences, prove
   CS2 idle, no active/pending/uncertain job, no recovery, Off, unpair,
   Controller or Starter transition. The exact current `Managed\HomeStarter`
   directory must have only the expected dormant layout: pending envelope,
   one version slot, exact manifest/ZIP/proof/broker/accepted envelope. Reject
   unknown leaves, reparse points, multiple links, foreign owner/ACL, active
   enrollment/scoped credential, heartbeat, request ledgers, receiver or
   optional Starter task. Independently verify original immutable artifact
   proofs and old DPAPI payload scopes under held read-only evidence. This
   validates context, **not** historical outer-envelope integrity.
3. Independently obtain the existing private owner-only backend registration
   classification `Absent`, never `Unknown`, `Legacy` or `Managed`. Verify
   the same exact current pair/owner authority and topology; read-only, no
   register/retire/revoke/cleanup call. Reobserve native absence, fences,
   exact held inventory and the same registration after consent, fresh and
   within the bounded lease. No public Web Runner or separate Home mode path.
4. Capture exact directory/file identity, byte length and SHA-256 of all five
   slot leaves and the pending envelope while held. These are *preservation*
   coordinates solely for byte-for-byte archive verification, never historical
   pins and never a `DormantOnlyProven` result. Do not read/log raw pairing or
   credential material. Return no secrets or arbitrary paths.
5. Show a distinct consent: “Legacy Starter cannot be independently classified.
   Preserve the exact old files without deleting or enabling Starter, so a
   separately approved fresh setup may be reviewed later?” Default No. Consent
   binds the exact frozen owner/pair/route/controller/inventory, destination
   identity and native one-use transaction ID; changed state or interrupted
   unconfirmed boundary stops rather than replaying prior consent.

## Future transaction and rollback requirements

- Use a new protected, create-only preservation journal scope/version with the
  frozen exact identities, separate from active enrollment/retirement and the
  #495 classifier. Status always states unknown legacy evidence; authority is
  only the eventual explicit owner-approved preservation capability. Persist a
  durable `Prepared` journal before mutation. No new archive if any related
  journal or destination is present. Preserve exact preexisting data.
- Fixed same-volume, canonical sibling namespace
  `Managed\StarterLegacyQuarantine\<transaction-guid>` is disjoint from
  `HomeStarter`, active slots and prior retired history, and cannot be consumed
  by any Starter launch/enrollment or updater. The native writer must prove
  exclusive owner/ACL, no reparse/foreign links, exact directory and leaf
  identities, absence of destination, and no overlapping job/receiver/task.
  Use a reviewed same-volume atomic directory rename with held-identity
  proof and no replacement; do not drop ordinary FileShare.Read handles and
  assume later path lookup is the same object. Separate native tests must prove
  path-swap/noncooperating writer refusal and correct sharing semantics.
- `Prepared -> PreservedUnknown -> ReEnrollmentReviewed` are separate phases.
  After rename, reauthenticate both sides and exact bytes, prove canonical
  HomeStarter absent, then durably commit `PreservedUnknown`. Any uncertain
  rename or mismatched path/digest leaves recovery marker and both sides
  intact; no generic cleanup, deletion, retry, or automatic restore. No byte
  rewrite, fabricated outer pin, retirement receipt, credential migration or
  reuse of old dormant seed. Archive remains intact.
- Existing Controller replacement protection remains unchanged. A future
  narrowly reviewed upgrade admission must independently recognize the exact
  committed preservation journal and untouched archive, not merely an absent
  active path; no generic bypass. Only a separately approved exact verified
  Controller candidate/actual boot health and independent fresh Starter
  enrollment can proceed. Normal Cafe, Home Agent, pairing/task/permissions,
  ordinary remote controls and Web Runner remain unchanged. New Starter
  enrollment needs a new genuine approved proof/registration; any future
  producer-time seal-anchor must bind both exact envelope byte identities at
  creation, without retroactively authenticating an old unknown tree.
- Restore only a distinct fresh explicit owner-approved transaction before
  any new enrollment/receiver/task/registration/Controller route changes:
  current original Controller, exact owner/pair/route, original frozen archive
  identity and bytes, vacant canonical HomeStarter, two fresh backend Absent
  observations, same held idle fences, no competing recovery. Atomic exact
  inverse rename with new journal/readback. Once new setup or route has
  occurred, retain the archive and stop for separate recovery review; never
  automatically overwrite or re-enroll the old data. Preserve `Unknown` on
  restoration as well.

## Required disposable native acceptance before implementation admission

- Independent old-controller live-native authority vs wrong/reused PID,
  stale owner/pair/task route, stale/future/mismatched registration observation,
  CS2/locked desktop, receiver/optional task/scoped credential, unknown leaf,
  missing or uncertain fence; every refusal preserves all files and services.
- Genuine independently attested helper and exact native handle identity;
  owner prompt default refusal, stale/changed consent, duplicate transaction,
  held source/destination conflict, path swap, reparse/hardlink or foreign ACL.
- Same-volume exact directory rename under real Windows sharing and identity
  semantics; fault/interruption at every journal/rename/readback boundary,
  verified byte closure and absent old path. Foreign/damaged archive or an
  unknown result never repaired automatically. Confirm no deletion, active
  Starter setup or backend registration mutation in preservation itself.
- Explicit inverse restore only with identical context and vacant root; refuse
  after new registration/enrollment/controller/route, preserve archive.
- Prove no current production import, publish/dispatch, authority flags,
  automatic activation or actual PC mutation from any review fixture. A
  successful fixture is not proof of actual legacy ownership, admission, or
  production readiness.

**Current outcome:** `Unknown`; no trusted historical pin established, no
independent preservation helper/owner consent/native acceptance. Do not use
this design to move the actual dormant folder or run Auto49 maintenance now.

### Native held-directory rename characterization

`Test-CafeLegacyDormantUnknownArchiveCharacterization.ps1` is a disconnected
Windows PS5.1 fixture with no inputs. It creates only six inert leaves beneath
a fresh GUID TEMP directory, retains all exact read handles and a native
DELETE/read-attributes directory handle, and uses the fixed no-replace
`FileRenameInfo` operation. It checks source/destination volume and real
handle identities, rejects replacement of an existing synthetic destination,
and tests exact unchanged identities and bytes after any successful rename
and its inverse while the original leaf handles remain open. It never touches
legacy or installed data. Cleanup is limited to its exact known inert bytes.

Windows documents that renaming a directory can fail when a child file has
an open handle. `NativeHeldDirectoryRenameUnavailableReviewOnly|<category>|Unknown|NoAuthority`
is therefore a legitimate **blocked** characterization, not operational
success; the fixture rechecks the untouched source and absent destination.
It must not be altered to release leaf proof handles and attempt a weaker
rename. If the inverse is unavailable or outcome uncertain, it preserves
its inert archive. A genuine success only proves the tested filesystem's
mechanics; independent native authority, owner consent, durable journal,
namespace/ACL and hostile race qualification are still unavailable.

If held-directory rename is not supported, a possible later alternative is
an independently reviewed **multi-leaf native rename transaction**: hold each
original regular leaf with read+DELETE access and exact identity; use a fixed
no-replace `FileRenameInfo` for that one held leaf, never copy or delete data.
Before the first move, a genuine independently approved old-controller
quiescence and protected journal must prevent every consumer from reading the
partially moved root. Each exact phase records source/target identities and
requires fresh owner-approved recovery after interruption; inverse rollback
moves only exact already-preserved leaves back to vacant original coordinates.
Handle and prove empty directories separately without deleting unknown data.
The old Controller does not know this new marker: do not implement or run this
alternative against it until an independent native coordinator can genuinely
park/exclude all old consumers and qualify the complete recoverable protocol.


### Native held individual-leaf characterization

The isolated held-directory native run 52143870332 returned
`NativeHeldDirectoryRenameUnavailableReviewOnly|AccessDenied|Unknown|NoAuthority`.
This is not a recovery route. A second independent fixture
`Test-CafeLegacyDormantUnknownLeafArchiveCharacterization.ps1` holds six
synthetic leaves with generic read+DELETE access and no write sharing, and
checks exact handle volume, file identity, link count and SHA-256 before and
after exact no-replace individual native renames. It uses create-only flushed
intent/outcome records and checks the entire synthetic source, archive and
journal inventory. It deliberately simulates interruption following three
moves and performs the exact inverse in reverse order, then tests all six
moves and inverse, retaining all original leaf handles throughout. This is
not an actual crash/restart or durable recovery demonstration. A refused
rename is characterized only after unchanged proof and inverse of known
completed moves; an uncertain state is retained without generic cleanup.
No evidence move is a copy or deletion. Cleanup only removes the exact
fresh synthetic fixture files on an established original state.

An actual successful leaf rename would prove mechanics only: the real
partially moved legacy root must remain unreadable to all old consumers by
an independently established genuine native old-controller quiescence fence
and fresh explicit owner consent. A protected durable journal and reboot/
process-crash recovery, exact directory/ACL/namespace ownership and absence
on both real private owner observations remain prerequisites. No live
consumer, production adapter or new authority is supplied.


### Held synthetic ancestor qualification

The isolated native leaf run 52144494554 passed the original held-leaf
partial/full inverse characterization, but that version shared DELETE on
synthetic ancestor directories. The successor keeps each fresh synthetic
directory from its root down through both leaf hierarchies and the journal
open with no DELETE or write sharing, checks native identities on every move,
and attempts competing native DELETE and write opens without mutating any
directory. Any admitted competing open or identity drift is a test failure.
If stricter sharing prevents the native leaf rename, the fixture must
report the actual bounded refusal and never relax ancestor or leaf proof to
obtain a successful rename.

This tests the fixed fixture's directory sharing, not production ACLs,
privileged callers, ancestors above the fresh TEMP root, or true process/
reboot interruption. No real legacy quiescence, owner consent, or authority.


### Handle-relative native characterization

The stricter synthetic ancestor run 52146591980 proved competing native
opens refused but the existing absolute-target individual leaf operation
returned `NativeProtectedAncestorLeafRenameUnavailableReviewOnly|SharingViolation|Unknown|NoAuthority`.
No relaxation of read/write/delete sharing is permissible.

The documented Win32 `FILE_RENAME_INFO` form permits a relative file name
and a target directory handle in `RootDirectory`:
https://learn.microsoft.com/en-us/windows/win32/api/winbase/ns-winbase-file_rename_info
The corresponding native documentation describes target-open access:
https://learn.microsoft.com/en-us/windows-hardware/drivers/ddi/content/ntifs/ns-ntifs-_file_rename_information
The final disconnected variant uses only the same already-held exact
source file and target parent handle, a single fixed synthetic relative
leaf basename, no replacement, and the same deny-write/delete ancestor
handles and competing-opener checks. There is no absolute-path rename
fallback, access/share change, or second form of native rename in this
variant. The fixture continues to verify exact source/destination identities,
bytes and journal inventory and exact inverse. A native refusal is a
mechanical blocker, not permission to use a weaker API. Even a successful
result remains Unknown/NoAuthority and does not prove coordinator crash
recovery, outside-root ancestors, production isolation or owner consent.
