# Durable installed-version-only Control Center status (review plan)

## Why change the architecture

The admitted .28.3 status-only companion, retained .19 rollback, and both
separate holder shortcuts remain unchanged. The actual last-verified holder
opened but produced no accepted receipt. Its native reason was discarded;
normal activity-lock contention is a confirmed risk, not the established
cause of that capture. Corrected .28.2-only host build 52384872748 is
independently verified and retained, not installed. It must not be repinned
into another holder simply because a new Home version is coming.

An immutable native **read-only status verifier**, separately independently
attested and admitted once, should report the current authenticated Home
selection rather than embed every Home runtime digest/version in its own
release. It must never install/update Home or grant controls. This is a
distinct policy/receipt capability; the old exact .28.2 policy and outputs
must remain immutable and must not gain additional meaning.

## Reuse exact existing seams

1. **Selection, not latest:** reuse `Open-ExactControllerSelectionResources`
   and `Read-CafeCenterIndependentActiveSelection` in
   `CafeCenterIndependentActiveSelectionReview.psm1`. The latter currently
   compares caller-pinned version/source and emits a sentinel. Review a new
   private read-only projection of its internally authenticated
   `Read-CafeGitHubHomeBootReceipt`, sign-in journal, pairing and canonical
   `Read-CafeGitHubHomeDesktopSelection` (embedded in the exact verified
   controller). Return only a closed current candidate (Active version,
   source and internal snapshot identity), not boot/journal/pair secrets.
   Preserve exact controller bytes/resource inventory, owner, managed task
   route, no pending/update recovery, version floor, and two identical reads.
2. **Independent immutable proof:** release the short initial activity lease
   before network verification. Use `Resolve-CafeImmutableGitHubRuntime
   -Family Home` for the *selected* version, not
   `Find-CafeGitHubHomeUpdate`. Require published, immutable exact Home tag,
   exact source from the selected authenticated local state, three closed
   uploaded asset records. The existing locator uses a strictly lower
   version floor; document the actual installed-enrollment floor semantics
   rather than lowering the updater's high-water mark.
3. **Retained inputs, no download/install:** reuse
   `Open-CafePublishedGitHubRuntimeSlot` and
   `Open-CafeGitHubRuntimeInputs` with retained proof handles in
   `CafeManagedGitHubRuntimeAttestation.psm1`. Exact verified GH CLI/root,
   workflow/tag/source/issuer, held manifest+ZIP+proof, closed two-file
   Home archive, held materialized BAT/Agent and canonical no-reparse slot
   must all match. Compare all three immutable public asset lengths/digests
   to the same held proof inputs (the public locator alone is not proof).
   Derive BAT/Agent digests only from those independently verified bytes.
   No candidate staging, download or updater invocation.
4. **Final correlation:** native Controller status transport if required
   remains outside the final activity lease (it takes its own existing
   fence). Reacquire the bounded sharing-only activity lease, then existing
   Center install fence. Recheck the original typed selection/snapshot,
   owner, pairing, task, controller, mode, desktop, retained proof/paths and
   current selection twice, while holding all exact leases. Any changed
   source/version/selection, pending update, missing proof, ambiguous
   controller status, unverified or unpublished runtime, or stale capture
   fails closed. A negative controller observation remains Unknown; an
   inconsistent positive native response refuses, as in the current
   `Get-IndependentInstalledSelectionReceipt`.
5. **New closed receipt:** one distinct versioned schema for verified
   installed Cafe/Agent/runtime and fixed verified controller, bounded exact
   version grammar, observation timestamp and closed diagnostic failure
   categories. The attested host and holder must verify the new schema;
   untrusted stdout/stderr is never rendered. Only the exact previously
   accepted result may appear as **Last verified (stale)** in-window.
   Starter, live health, running/startup and controls stay Unknown/disabled.
   No persistent authority, repeated native observation or automatic retry.

Do not change the older exact generator plans, canonical .28.3 shortcut,
prior .19, or existing holders. Ordinary Home updater currently has no
admitted holder-replacement capability. A separate genuine owner-approved
one-time migration to the new read-only host/holder would be required;
subsequent Home runtime updates would use existing proof infrastructure
without re-installing Center. Controller or policy changes require their
own review; do not infer new controller compatibility.

## Qualification and next gate

This is larger than a holder pin change: the reader currently returns only
a sentinel, the source and digest policy is fixed in the native host, the
native/holder receipt grammar and entry/admission are also version-pinned.
Do not build a partial dynamic verifier or weaken those gates to finish a
quick release.

Implement one coherent isolated review-only capability before new artifact
builds. Test actual existing controller module selection and held runtime
proof seams in disposable fixtures, both historic and new independent
immutable runtime proofs, exact before/after snapshot and update race,
wrong family/source/tag/asset, rollback/pending, tamper/reparse, absent
retained proof, no network, sharing timeout, stale receipt and closed
diagnostic rendering. Verify historical retained immutable host artifacts
and both exact existing holder outputs remain unchanged; preserve the
corrected fixed .28.2 generator as a distinct capability. Verify no writes, updater launch, pairing
mutation, controls, install or shortcut changes. Then separate hosted
source CI, independently attested native and holder artifacts, one real
eligible paired-PC read-only acceptance and genuine owner migration.

Home .28.4 candidate run 52382000820 is independently verified build-only;
actual immutable publication and installed selection must be checked
before any new .28.4 host build or paired acceptance. Never use missing
public release/asset IDs or build-only candidate bytes as a deployable
immutable plan. No actual build, update, install or observation in this note.


## December 29 vertical slice (source review)

The canonical Center's combined Home worker deliberately returns no admitted
host, so its Verify Home versions resets versions to Unknown. It is not a
cache defect. A genuine independently authenticated admission remains required.
The prior fixed host/holder inputs, outputs, and selected shortcuts are intact.

`CafeCenterDurableInstalledStatusReview.psm1` is a new private,
non-exported source capability. It uses exact held controller module closure
and the canonical boot/journal/pair/desktop selection reader, independently
deriving only the current version/source, existing enrollment floor and an
internal snapshot digest across two identical reads. It does not use Latest
or lower the update floor. The short activity lease is released before
network and proof verification. The exact public tag and all three uploaded
immutable Home asset records must match the locally authenticated selection;
a separate public row read confirms Home prerelease scope. The actual retained
runtime verifier opens the five exact proof/materialized input handles. The
canonical native ancestry/path fence and exact held bytes correlate each public
manifest/ZIP/proof hash and both validated payloads. No runtime downloaded or
staged by the actual observer. The scope and selection must match again under
the existing bounded activity and Center install fences. No lock creation.
The new closed version-only receipt has a 30s capture bound and explicitly
Unknown native status; no controller status process invocation or live health
inference is needed for this installed-only lane. Future fixed native host
must supply independently admitted controller identity/version, hold its
exact bundle/import closure, and supply its own fixed genuine owner/mode/
desktop/scope guard and snapshot of binding/route/companion/held identities.
Those are not a UI parameter or proof that a loose source module may run.

Actual Windows PowerShell 5.1 source/lock fixtures passed. Separate explicit
disposable genuine-proof runs for immutable Home 28.4 and 28.5 passed actual
public tag/asset metadata, pinned independently signed verifier and root, both
real GitHub subject proofs, closed two-file archive, held exact five-file
identity/digests, write-sharing refusal, altered public proof digest and
selection-snapshot refusal. The fixture's materialized test payloads are
temporary; the snapshot and controller version in its receipt are inert
fixture data, not installed owner authority. No actual paired scope reader was
invoked. Historical host artifacts and fixed generator bytes unchanged.

The next step is a separately reviewed, independently attested fixed native
host carrying this private module and the admitted controller proof; it must
wire the exact current authenticated scope, produce only this new closed
receipt, and use the separate durable diagnostics/presentation contract.
Native host build, genuine paired observation, reviewed canonical UI admission/
rollback remain outstanding. Do not claim the source module or fixture fixed
the installed Center. No user pairing, Controller/Starter, live status,
existing holder, or operational authority was changed.

### Distinct hosted producer and exact next gate

The new `native/NativeDurableInstalledAdapter.ps1` preserves the already
reviewed original `.17` / prior `.19` / selected `.28.3` companion lineage,
ordinary paired mode, bound owner, capabilities, exact pairing/route/binding,
Controller 26.6, independent trust and neutral desktop/no-CS2 fences. Its
new caller passes fixed private eligibility/snapshot callbacks to the durable
proof module. No `--home-status` execution occurs. The separate native
`NativeDurableInstalledCapture.Template.cs` and 19-row native bundle fence
produce a bounded single durable receipt; the host requires a safe actual
non-elevated owner desktop, fixed 65s child deadline/kill-on-close job, closed
stdout, empty stderr, exact held native/source paths. The old generated host
and old receipt remain byte-identical. The new `durable_installed_plan.py`
generates the exact manifest and source closure without any runtime version,
asset or build-plan pin. The currently selected immutable actual runtime is
independently verified at capture, including subsequent Home versions; changing
the actual Controller or canonical companion remains a separate review gate.

`Test-DurableInstalledNativeSourceReview.ps1 -HistoricalVerifiedHost <exact
retained run 52384872748 host>` passed on WinPS5.1 with its exact public proof
resources, independently regenerated closure, native compiler and actual
compiled parser. Valid `.28.4`, `.28.5`, and a different Gregorian semantic
version are accepted as structural fixture receipts; mismatched agent or
Controller, impossible date, stale tick, positive live-status claim and raw
failure text refuse. The native `--verify-fixed-bundle` succeeded on all 19
exact rows; the deliberately unembedded compile refused with 66. No actual
owner capture, local authority, or installation was performed. Separate
[closed diagnostics](DURABLE-STATUS-DIAGNOSTICS-REVIEW.md) keep only accepted
typed installed versions in memory while live health/lease/controls stay
Unknown/disabled and failures show bounded redacted reasons.

The new `.github/workflows/cafe-control-center-durable-status-build.yml` is
build-only and read-only on PRs; exact owner/main/first-attempt dispatch with
`approved_source_sha` and `confirmation=BUILD-DURABLE-INSTALLED-STATUS-NO-INSTALL`
is syntactically gated. It reuses exact historical build metadata/archive
acquisition and independently pinned trust, then verifies actual historic
companion and Controller subjects and closed source resources before compiling.
It attests the exact native host plus manifest and verifies both subjects,
then retains the three-file artifact. No publish/write/release/install action
exists. No production dispatch has been made by this review.

After code review/merge and genuine hosted build success, an independent
reviewer must verify exact run/source/artifact metadata, closed archive
inventory, proof/manifest/host byte and attestation identity against the
pinned authentic verifier and root. Bind the separately reviewed durable
status holder to those exact host/manifest/proof bytes and verify its distinct
attestation. Only then may an attended authorized owner capture be attempted
through the existing reviewed native scope; one successful genuine receipt
must match the current installed state and show all operational authority
None. Select a separately verified holder only after this acceptance, retain
and test the old canonical shortcut and holder rollback, and verify that the
canonical Center route (not just a separate test shortcut) presents the
correct version rows. A local receipt, local compile, source fixture or
self-authored manifest is NOT a trusted admission. Until that point, actual
canonical Center semantic installed versions remain unavailable; no false
live health is substituted.

The durable producer further correlates held owner mode/binding/pair, Controller,
prior and current companion, canonical shortcut and pinned trust leaves to their
native pathname/ancestry identities during each short activity snapshot. State
boot/journal/update/pair files are held, native-fenced and hashed into the internal
snapshot; no raw identity is displayed. A distinct native existing-lock handle
fence accepts the read-write activity or read-only install lease without a second
leaf open, requires the canonical single-link identity and compares the activity
file's volume/index across release and reacquisition. Parent fences for the
ordinary activity/owner snapshot are released before network proof, so the
observer does not retain the activity fence while waiting for public metadata.
Actual native fixtures passed write-sharing denial, wrong-file and hardlink
refusal, read-only install lease, and replacement activity identity refusal.
