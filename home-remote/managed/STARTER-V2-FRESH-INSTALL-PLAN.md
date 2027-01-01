# Starter V2 fresh-install architecture (superseded design)

**Superseded by owner direction.** Do not implement, install or publish this design. Use the existing normal Home Agent startup preference instead; there is no new Starter app. This historical local review remains unmerged.

**Original scope:** a future genuinely fresh, independently verified unpaired Windows installation or disposable Windows test account, with no prior Cafe/Starter/Controller enrollment, protected state, tasks, historical or retirement evidence. This is not a replacement or migration plan for an existing machine. Unknown, partial, dormant, retired or conflicting prior state is ineligible; do not delete, rename, quarantine, ignore or adopt it to claim freshness. The [existing stable-identity transition plan](STARTER-CONTROLLER-STABLE-IDENTITY-PLAN.md) and its current guard remain separate and unchanged. No executable, installer, authority, production pairing, signing key or deployment is introduced here.

## Component ownership

Reuse the [component compatibility plan](../../launcher/managed/COMPONENT-COMPATIBILITY-PLAN.md) and its distinction between verified bytes, local installation identity and operational authority.

| Component | Future responsibility |
| --- | --- |
| Starter V2 | Minimal native, independently versioned sign-in entry. Request only the supported normal Home Agent boot through the existing verified Controller contract. No arbitrary command, game operation, remote authorization, profile editing, secret storage, update selector or second service. An explicitly disabled startup remains disabled. |
| Controller | Own the verified native launch/supervisor boundary, owner/session and existing pairing admission, process/activity leases, exact held runtime and health. It independently accepts or refuses each fixed request. |
| Home Agent / Cafe runtime | Continue existing Home runtime closed pair and health/rollback contract. Agent owns current check-in and scoped actions; Cafe owns profile/graphics and UI. Neither creates startup authority by observing a version. |
| Shared update coordinator | One user-facing update/status experience reuses existing component release and verified maintenance paths. Discovery and readiness may be common, but each independently versioned family retains its own package proof, admission, installer ownership, rollback and privilege boundary. Starter does not update itself or replace the Controller. |
| Control Center | Show installed versions, readiness, missing prerequisites and bounded per-component results using verified evidence. Existing controls are exposed only if independently admitted; no additional holder or new generic dispatch authority. |

For a genuinely fresh first installation, the future native setup must prove
the account and installation are actually eligible, obtain explicit local
owner consent and independently verify the exact approved artifacts before
creating any component route or record. Pairing is a separate native owner
lifecycle; there is no remote control authority until that existing lifecycle
is admitted. The first-install design must not assume an installation
identity grants pairing authority. Do not claim success from a staged
artifact, task presence or process launch alone.

## Independent release and compatibility

- Give each independently supported component its own immutable version,
  source identity, closed package inventory, digest and approved publisher
  proof. A shared interface does not make independently released executable
  bytes interchangeable. Retain the approved original bytes and proofs.
  Reuse the existing reviewed signed/attested release path when its exact
  family covers the artifact; a future independently reviewed Starter V2
  candidate needs a defined publisher and qualification workflow. Do not
  create new keys, share credentials or weaken proof as a design shortcut.
- Use the closed descriptor and deterministic protocol/state/capability
  negotiation already specified in the
  [stable identity target contract](STARTER-CONTROLLER-STABLE-IDENTITY-PLAN.md#target-contract).
  For new components, independently qualified supported ranges and required
  capabilities must intersect with both the current verified counterpart and
  eligible retained rollback counterpart. Unknown schema, required capability,
  unqualified descriptor, absent proof or incompatibility refuses selection;
  supported capabilities never grant operations. The initial contract needs
  real independently reviewed candidates and exact cross-version test
  evidence, not an assumed compatibility declaration based on filenames.
- A compatible Controller or Starter update should not require rebuilding or
  reinstalling the other. Keep exact verified old/new proofs and owner/
  installation identity; the stable identity must not be a bearer credential.
  A separately reviewed authenticated current epoch is required wherever
  the existing contract needs replay-resistant continuity. Do not use a
  fresh-install route to infer or repair existing history. If no compatible
  retained rollback path is qualified, keep the current component unchanged.

## Install, update, rollback, uninstall and repair boundaries

The future native, independently verified setup owns only its exact component
files, registration and narrowly scoped configuration. Do not invent install
paths or privilege changes before reviewing the actual Windows ownership
contract. Separate application/release slots and updater journals from
pairing credentials and profile/settings data. Native install, repair,
startup preference, remote pairing and uninstall are distinct intents.

An independent update follows the existing bounded, idle-safe transaction
pattern: verify candidate and retained compatible predecessor before staging;
stage separately; validate ownership, exact selected receipt and eligible
health observation; commit only after confirmed readback; preserve predecessor
and pairing/profile state. A failed or interrupted trial retains its previous
verified selection and describes the actual observed result. A lost response
is not authorization to retry. If durable evidence or rollback eligibility
is uncertain, refuse and require reviewed recovery, not forced removal.
Do not launch CS2 or interrupt an active game or pending job to install or
test a component.

A separately approved native uninstall must remove only that exact owned
component's registered entry/artifacts after ownership, idle state and
dependency checks. A separately approved repair must verify its exact
existing scope and original approved artifact before doing any work. Neither
is a migration or a way to obtain a blank starting point. A foreign/unknown
entry or dependent state blocks both. No pairing/profile/config deletion,
legacy retirement, broad cleanup, trust re-enrollment or fallback to another
unverified binary is included.

Use the existing bounded redacted diagnostics style: component, stage,
known result/reason, admitted release identity (not private installation
identifiers), actual observation versus requested action, and rollback
outcome. Distinguish unavailable/unknown, staged, verified, committed and
rolled back. No secrets, raw pairing/profile contents, private paths, raw
command arguments or unbounded logs. Failure/refusal should identify a
specific legitimate next review prerequisite without automatically retrying.

## Acceptance checkpoints (not yet implemented)

1. Review and agree the fresh-install eligibility and native component
   ownership, proof/admission model and closed protocol descriptor first.
   Draft pure validation separately; no new live backend endpoint or
   authentication changes are authorized by this plan.
2. In genuine disposable fresh standard-user Windows accounts, verify
   absence of existing Cafe enrollment and test the future admitted
   first-install/uninstall/repair scope. Negative fixtures include any prior
   or unknown state, conflicting task or ownership, path/reparse mismatch,
   noneligible account and absent proof. None allows adoption or clearing.
3. Exercise exact independently verified Starter and Controller candidates
   across supported and deliberately incompatible protocol/state ranges;
   retain and verify eligible old/new rollback paths. Include denied
   capabilities, stale or invalid state, interrupted transaction,
   ambiguous acknowledgement, disabled startup and active-job refusal.
   Demonstrate one component changed while the other's exact bytes,
   approved route and separate pairing/profile artifacts stayed unchanged.
4. Require genuine fresh-account sign-in observation and independently
   verified actual Agent readiness (not just a process), legitimate rollback
   and removal scope before separate protected publication review. Actual
   owner installation, pairing and operation approvals remain additional
   gates. No tests, build, installer, publication or live acceptance have
   been performed by this documentation change.
