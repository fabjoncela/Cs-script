# Verified stable Core entry maintenance (source review)

Ordinary Core runtime updates do not update the independently installed stable
entry and its five pinned closure modules. This operation is an explicit
current-user, non-elevated, trusted operator maintenance transaction for that
separate entry, not an update to the active Core runtime. It is needed before
existing accounts can use a newly attested entry capability.

Use Invoke-CafeVerifiedCoreEntryMaintenance only from an independently trusted
operator source checkout. Supply both independently approved setup archive
versions, source commits, exact archive SHA-256 values, matching setup proof
bundles, pinned existing GitHub CLI/trust-root inputs, and the original Core
enrollment runtime version/source/floor. A newer setup artifact can be distinct
from the baseline runtime; both deterministic reconstructed entries retain the
same original enrollment and trust pins. Exact setup proof and original
installed current-user redirect receipt are mandatory. Older RSA/portable or
Home routes, absent redirect receipt, current/closure drift or a candidate
without the CAFE_CORE_ENTRY_MAINTENANCE_V1 barrier are not eligible. Never
derive trusted identity from the current loose installed entry.

The maintenance operator reconstructs each fixed entry plan from independently
verified archive bytes in a unique owner-only staging area and isolated
runspace, holding and re-hashing every staged leaf. It verifies the protected
current selection and exact retained active runtime proof, then holds the
existing desktop, live-window and activity locks. It writes a DPAPI owner/Core/
state-bound recovery journal before native replacement. Only six exact stable
entry/closure files and the exact protected redirect receipt are compare-and-
swapped, old/new digests independently known; unknown mixed bytes are refused
before mutation. Runtime selection/high-water/previous, artifacts, trust and
existing shortcut (stable unchanged target), device settings and credentials
stay unchanged. Both directions retain the same enrollment. A failed
structural health check restores previous exact files and original receipt,
or leaves the durable journal if restoration cannot be proven; an explicit
Restore with the same independently approved old/new setup proofs can recover
an interrupted journal. No task or service registration is touched.

The new stable entry checks the maintenance journal under the desktop lock
before launch or discovery, so a crash after replacing the entry but before
completing its receipt cannot enter the new route. The exact old entry did not
know the marker, but its independently pinned closure rejects mixed files;
a crash before any change leaves the old coherent route intact. No generic
fallback is introduced. The verified runtime selection is not rewritten
while recovering; if it has independently changed, the journal remains for
further approved recovery rather than overwriting current state.

This is a structural route and retained runtime proof health gate. It does
not claim a real Cafe window has been observed on the paired or fleet PCs.
The eventual release requires an independently attested actual new setup
archive and a disposable standard-user first-install?stable-entry-upgrade?
real verified launch test. The existing setup/portable and GitHub proof
fixtures retain their scopes; the new local fixture reconstructs actual
deterministic old/new stable entry plans with separately staged source bytes,
native file/DPAPI replacement, rollback, interrupted exact recovery, wrong
owner receipt, live-window lock, unknown content and unchanged selection,
and the real desktop function's durable pending marker refusal before any
discovery/game/launch. No live installation or publication is performed.

Retirement-aware entry upgrade may later reuse this exact maintenance route,
but must add its separate parent-level retirement gate and independently
reviewed retirement capability before an uninstall action is advertised.

An exact repeated Upgrade is idempotent. Explicit Restore after a completed
upgrade can also select the independently approved prior stable entry when the
current installed closure and protected redirect receipt exactly match the new
approved plan. The current retained runtime is independently verified again
and its current selection bytes (including a later approved runtime update)
are preserved; the old semantic owner/digest receipt is freshly protected.
This is distinct from automatic failed-health rollback, which restores the
original receipt bytes from the recovery journal. Unknown/mixed bytes without
an authenticated in-progress journal remain refused.
## Disposable exact hosted acceptance: 24.5 -> 24.6 stable entry

The new workflow .github/workflows/cafe-core-entry-maintenance-acceptance.yml
is dispatch-only on reviewed main of fabjoncela/Cs-script, with repository
contents/actions read permissions only. It cannot produce an attestation,
publish a release, approve a routine pilot, or install on a connected PC.
Do not dispatch until the #13-16 combined code and entry-maintenance journal
barrier are reviewed/merged, an independently approved Core .24.6 tag exists
on that source, and its normal managed-release build-only job produces the
setup candidate. Core .24.6 runtime must remain unpublished for this check.

Exact dispatch inputs:
- old_source: commit resolving immutable Core runtime tag
  cafe-github-core-v2026.12.24.5 (and the old setup proof source)
- new_source: reviewed commit resolving cafe-github-core-v2026.12.24.6
- new_build_run: exact successful managed GitHub release review workflow
  dispatch for that tag, not a PR or other family
- new_setup_artifact_id: exact cafe-github-core-setup-not-activated artifact
  ID from that successful run
- new_setup_artifact_sha256: independently approved artifact digest without
  sha256 prefix
- new_setup_sha256: independently approved SHA-256 of exact
  cafe-core-setup.zip inside that artifact (proof bundle is covered by the
  artifact digest and verified independently by the standard user)

First step resolves both tags against reviewed main, checks run workflow,
source/tag, success, artifact ID/digest/expiry and confirms .24.6 is not
already published. Windows step rechecks exact artifact metadata after pinned
ID download, independently checks .24.5 setup/runtime asset inventories,
immutable release flags, public asset size/digests, verifies new setup ZIP
digest, then reuses the existing signed gh/root bootstrap and disposable
standard-user supervisor. Source checkout .24.5 constructs the exact prior
Core entry; current reviewed source supplies the separate trusted maintenance
operator. No new runtime is enrolled merely by using the higher setup.

The child first installs genuine published .24.5 and observes its actual Cafe
Desktop shortcut opening the real verified .24.5 window. It then executes the
exact stable entry upgrade using both genuine setup proofs and the original
enrollment, confirms changed stable entry hash but unchanged protected runtime
state and shortcut, observes the real window via that same shortcut, explicitly
restores prior entry, and observes the real window once more. No Home payload
or Home task is allowed. The exact success observation is:

PASS: exact attended Core stable entry upgrade and restore opened the existing verified runtime through its real shortcut.

A failure, ambiguous window or unexpected source/receipt/shortcut/state is
not releasable evidence. Do not set any production release or rollout variable
from this workflow result. The routine Core pilot remains independent; a new
runtime publication must follow its existing protected approval. This fixture
has not been dispatched by the source-review worktree.
