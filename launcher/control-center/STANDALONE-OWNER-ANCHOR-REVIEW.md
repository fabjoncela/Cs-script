# Retained standalone owner anchor: disarmed native review

The standalone removal helper and same-core disposable transaction are review
only. A real Installed Apps entry still requires an independently attested
helper, exact current companion/selection proof, explicit actual owner consent,
complete canonical personal root/shortcut identity, and separately admitted
production transaction. This fixture does not provide those.

The missing persistent genesis/phase pin can be modeled without changing
the Home pair, existing Center binding or scheduled task. Use a separately
owned retained per-user Center registration anchor, distinct from the
Installed Apps uninstall leaf; this is a small non-application ownership
record, not a second Installed Apps entry. The eventual fixed production path
requires separate review. The current native fixture uses only a unique
random branch under HKCU Software and unique TEMP root, inert link/text and
synthetic fixture authority.

One TxR creates the retained owner anchor and exact uninstall leaf strictly
create-only. The retained anchor records schema/scope, owner SID, native root
identity, registration nonce, exact helper/companion identities and exact
genesis sealed SHA; the uninstall leaf points to that same registration and
genesis digest. Both become visible only on commit. A foreign first or second
key, or interrupted two-key create, leaves no partial new registration.
No foreign key is adopted or overwritten.

Append-only phase subkeys (Registered, Removing, Removed) contain exact closed
registration/phase/prior/sealed SHA. The corresponding DPAPI sealed phase
record is created first, durably, and its exact outer byte digest is externally
pinned by the separately owned registry phase subkey. The previous exact
root and complete phase chain are revalidated under the transaction, holding
all exact sealed phase files, before create-only phase anchor commit. A
record without an anchor, an anchor without its record, phase gap/foreign
subkey, wrong owner/root/registration, mismatched outer hash or truncated/
appended DPAPI record is Unknown, not authority. The successful previous
phase is not reconstructed from stale or self-reported data.

Durable Removing phase/anchor precedes any deletion. Open and fence the
exact retained anchor and complete Removing phase chain and exact uninstall
leaf in one bounded TxR. Hold all sealed phase files, then stage the exact
owned uninstall leaf's held NtDeleteKey, delete only the exact owned inert
link by its held native ID/digest, and commit once. The owner anchor is never
deleted. If both owned objects are absent and the exact Removing chain
remains, a separate absence-only review can append Removed after native
no-follow probes. Only exact FILE_NOT_FOUND from the held canonical parent
scope is absence; path-not-found, access denied, sharing and unknown results
are Unknown. Recheck both native and transacted registry/actual link presence
before sealed append, under held chain, before phase commit and after commit.
If either object or authority is uncertain, no committed new state or deletion
is claimed. A reappearance before commit refuses the new phase and preserves
foreign objects; later reappearance invalidates terminal status. The proof is
point-in-time only: no cross-resource atomic absence guarantee exists, and
Removed is never a continuing delete or automatic recovery authority.
Registry and filesystem remain separate resources: an actual same-account
external anchor mutation after link deletion can roll back the registry
commit and leave a partial state. That remains Unknown/RecoveryRequired,
without retry, link resurrection, foreign modification or false completion.

The native fixture requires actual two-key rollback/commit, foreign first/
second-key collision refusal, unanchored crash refusal with link/key unchanged,
outer-pin appended-byte denial, native inaccessible sharing and error code
Unknown classification, retained anchor after exact owned removal,
absence-only resume before Removed, actual competing link/registry reappearance
between absence checks and post-commit reappearance negative, and actual competing native anchor
mutation after link deletion with registry rollback/foreign value preservation.
All use disposable HKCU/TEMP; no real helper, current installed shortcut,
Installed Apps namespace, Home components or production credentials.

The fixture's owner/root/registration and original genesis pin remain test
identities, not genuine production authorization. A future installer-owned
persistent binding must independently admit the two-key/phase protocol and
actual helper/companion proofs; CurrentUser DPAPI and same-user writable HKCU
do not prevent deliberate same-account forgery. Production must hold complete
canonical directory and proof handles, validate real COM shortcut metadata
and exact original file ID, protect the existing install.lock, use fresh
idle/session gates, and prove shared base/slot/rollback/pair/task unchanged.
Do not activate real registration or removal until qualified and separately
owner approved.


## Shared native core extraction

The exact native TxR/presence primitives are now a shared disarmed build-source
component, not a separate speculative test implementation. The same owner-anchor
fixture compiles it and the native helper build manifest binds its exact source.
The retained anchor/phase keys have no delete path: only the exact held
uninstall leaf can be staged, with the same held anchor and Removing phase,
and only once. The core refuses mixed parent handles, partial/unpopulated/mixed
create commits, duplicate phase creation and failed staged-delete commit. It
does not resolve a real HKCU owner root or create an actual admission. The
permanently disarmed native helper still refuses before owner/registry.

Genuine production owner registration binding is still the gating dependency:
an independently attested installer/selected companion and helper artifact,
actual canonical personal root and COM shortcut proof, and explicit owner
consent must create the exact durable retained registration/phase authority.
Neither the shared native mechanics nor fixture-supplied identities can
construct that binding. Do not expose production registration/removal until
that separate authority is independently qualified.
