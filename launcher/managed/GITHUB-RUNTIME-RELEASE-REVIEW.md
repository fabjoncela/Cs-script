# GitHub-verified Managed Cafe and Home runtime review

This is an incremental implementation, not a migration installer or release.
The existing ProDesk-key updater has not been changed and must not be instructed
to accept these inputs. The 2026.12.22.1 unsigned candidate is not assumed live.

## Implemented trust boundary

* `Release-Package.ps1 -PrepareAttestation` requires no RSA key and produces
  the existing closed manifest and ZIP inventory. It is deliberately incompatible
  with old RSA staging until attestation-aware staging is implemented.
* Core tag: `cafe-github-core-vYYYY.MM.DD.N`; Home tag:
  `cafe-github-home-vYYYY.MM.DD.N`. The core archive contains only cafe.bat;
  Home also contains the exact matching HomeRemote.ps1. The tag version, BAT
  version, manifest and Home Agent hash pin must agree.
* The review workflow builds from a fixed tag on main, runs disposable fixtures,
  and attests both exact files. It checks the positive proof and rejects a
  different workflow, different source ref and altered ZIP using GitHub CLI.
  No release-write permission is present. A distinct, same-repository review-branch
  workflow `cafe-managed-github-proof-review.yml` tests real cryptographic
  provenance for both runtime families before merging. Its PR identity cannot
  satisfy the production release policy; no release or installer is published.
* A native PowerShell verification entry takes a separately authenticated
  source commit and previously enrolled SHA-256 pins for GitHub CLI and Sigstore
  trust roots. It verifies the CLI's Authenticode status and both artifact
  attestations with exact repository, workflow, tag, source and signer SHA,
  GitHub OIDC issuer, SLSA predicate and hosted-runner requirement. It keeps file
  handles open with no write/delete sharing and reuses the strict managed archive
  parser on those bytes. The manifest schema decoder mirrors the legacy parser
  without changing the pinned legacy core module or its RSA signature gate.
  It checks the high-water version before any proof work.
  The public verifier returns a review receipt only. Its private reader now returns precisely the held validated bytes and proof for the future staging path, without writing or activating a candidate. Never treat the public receipt as permission to
  launch a file from a later path. A hash without proof is never enough.

Save-CafeGitHubRuntimeReviewStage copies only the attested manifest, archive
and proof into a new inert review directory and reverifies the copy before
publication into that directory. It does not extract executable entries,
write an activation pointer, or modify the installed Cafe folder. Reading
the staged package later must reverify it under independently enrolled trust.

The disposable Windows slot path now prepares the exact launcher (and, for
Home only, its matching agent) directly from the proof-verified ZIP bytes.
It keeps the proof and package alongside the files, reads all of them back
before publishing the slot, and rejects unexpected files or changed launcher
bytes on a subsequent verification. These commands are restricted to a named
scratch directory outside the installed Cafe store. A slot receipt is not
permission to launch it, and no pointer, startup task, or running agent changes.

The disposable selection test also opens a separate per-family transaction
journal. A pending upgrade leaves the confirmed slot available, rejects
overlapping attempts, and preserves its version floor after rollback. The
Windows fixture used three on-disk Home versions and verified that a damaged
candidate could not be confirmed. The existing supervisor now checks a real
disposable Windows process ID and start time against simulated poll replies,
rejecting stale or mismatched evidence before selecting the new version.
No paired Home Agent or scheduled task is started by this fixture.

Published candidate discovery now resolves an exact immutable GitHub release
by family/version, rejects unexpected assets, then resolves its exact commit
from the protected release tag. The composed verifier checks the same held
artifact bytes against both GitHub provenance and the immutable asset digests.
Metadata alone is not execution approval. No GitHub runtime release or
production first-switch installer is published by these commands.

The first production intake phase can now stage a published release under the
current Windows profile in a separate family-specific GitHub intake store.
It validates the publication before creating the folder, materializes only
the verified payload, and checks the copied proofs and launcher again before
the atomic move. It never overwrites an existing version and cannot change the
live pointer, startup route, shortcut, pairing, or currently running agent.
The production first-switch controller must still connect this stage to
activation and rollback after a fresh check-in.

A Home sign-in route adapter now keeps the exact pre-switch action in a
current-user protected recovery record before changing it. It reuses the
existing action-only scheduler adapter, requires the independently verified
controller and a fresh candidate check-in, and compares the current task
before restoring it. Missing health restores only the original known task;
an unrelated task edit is left alone. The production installer must still
supply the authenticated controller, paired lifecycle and fresh health gates.

The installer-side connection now reopens the retained GitHub proof under the
enrolled source and verifier policy, holds the exact agent and launcher bytes,
and checks the new process's version, digest, start time and fresh paired
check-in before passing control to the protected Windows startup switch.
Runtime verification and health failures are not approval to switch. This
connection does not start a second worker or install the controller. The
authenticated production controller still has to supply verifier enrollment
and the live handoff and recovery from the currently running paired worker.


The Home publication job is separate and off by default. A maintainer must
configure required review on the cafe-home-production GitHub environment,
restrict the protected Home release tags, and attest the exact pilot source
using the CAFE_HOME_PAIRED_PILOT_SHA variable there. The environment also
requires CAFE_IMMUTABILITY_READ_TOKEN with repository Administration read only.
Do not set the pilot SHA until the exact source passed the paired launch and
rollback. The publishing job can only upload the fixed manifest, ZIP and
proof, verifies provenance and draft digests, and never sets Home as Latest.
The portable installer and Web Runner do not use this publisher.


## Internet Cafe Core update intake (review only)

Hosted `.15` setup and `.14` → `.15` transition evidence are both locked, but
they do not attest today's ordinary BAT from GitHub `main`. The old setup
uses the signed `.14` Core runtime and is not a bridge to a newer GitHub
runtime. Do not put the old installer pins on a newer BAT or rewrite old BATs
to force the `.15` offer. An unprepared Windows account without an independently
authenticated setup must remain portable.

The new `Save-CafeGitHubCoreUpdateCandidate` intake accepts the independently enrolled
GitHub CLI and trust-root pins and the existing Core version high-water mark
from its future trusted caller. It selects only an immutable `cafe-github-core`
release above the floor. It retrieves the fixed manifest, archive and build
proof, verifies their exact published digests and GitHub proof, materializes
only the Core BAT, and returns held verified files to the caller. It does not
persist enrollment, make a setup offer, launch a payload, replace the selected
version, publish a release, install a Home Agent, or schedule background work.
No existing launcher calls it. A missing or rejected offer cannot affect the
last confirmed launcher. Home update discovery and Web Runner are unchanged.

Run `Test-CafeManagedGitHubReleaseLocator.ps1` and
`Test-CafeManagedGitHubRuntimeAttestation.ps1` on Windows PowerShell 5.1.
`-RuntimeIntakeOnly` skips the unrelated inert worker timing exercise, not
the Core or Home transport and staging fixtures. These fixtures do not
establish release provenance or validate an actual installed upgrade.

### Local Core first setup and foreground updates (review only)

A reviewed, independently delivered operator checkout can now install using
Install-CafeGitHubCoreFirst from CafeManagedGitHubCoreFirstInstall.psm1. Use
non-elevated Windows PowerShell 5.1 on a regular Cafe account. Its inputs
include the exact approved runtime version and source commit, manifest/ZIP/
proof directory, and the separately approved Windows-signed GitHub CLI and
Sigstore root paths and digests. Inspect confirmation before choosing Yes.
It will not run from a bare downloaded BAT or accept the runtime bundle's
policy as enrollment. A source revision copied from the candidate itself
is not independent authorization. There is no Core release to point it at
yet, and this review is not an unattended migration.

The installer holds and parses the verified launch payload first, then
atomically exposes the per-account Managed folder. Cafe.lnk targets the fixed
Managed entry; it does not overwrite unrelated shortcuts or redirect older
portable BATs. The route verifies its installer-selected module closure
against embedded hashes and reopens the retained Core proof before launching.
It avoids Home mode/pairing and does not use an agent, background task or
Web Runner. The verified core startup check is foreground only. On a real
offer the user chooses Yes (or No to keep opening the existing copy).
The Windows-user-protected state retains the last confirmed version and
high-water floor. It promotes the new version only if its UI run returns
normally; an interrupted or failed trial retains the verified prior copy and
will not retry the same version at next launch. It does not roll back user
actions performed inside Cafe. Missing or damaged trust fails closed.

Test-CafeManagedGitHubCoreFirstInstall.ps1 exercises the real scratch
Desktop link and DPAPI journal under Windows PowerShell, with simulated
candidate launches, transport failures and update consent. It is not a
first install on a production account or a live two-release proof.

Next: deliver an independently authenticated Core setup package to standard
cafe PCs, add the separately protected Core publisher, and exercise exact
immutable first setup, offline launch and a second verified update in a
disposable standard-user Windows profile before an enrolled portable
transition can offer managed setup. Do not turn on an unsigned legacy
migration or downgrade a newer BAT to the historic .15 target.

## Core standalone release path (review only)

Core and Home publishing are separate. Dispatch on the exact
cafe-github-core-vVERSION tag from reviewed main. The candidate job builds
the Core runtime and the separate cafe-core-setup.zip from the same revision.
Each has its own GitHub build proof; setup/proof files are deliberately not
placed among the immutable runtime release assets. The Core runtime remains
exactly the manifest, cafe-core-runtime.zip and runtime-proof.jsonl; it is
never GitHub Latest. The build does not alter the portable BAT, Home startup,
Home runtime discovery or the public Web Runner. If the exact reviewed Core
release tag is newer than the portable BAT marker, attestation preparation
rewrites only the bundled BAT's version marker; the separate setup records
the same exact tag version and source commit. Equal versions use ordinary
packaging; overrides at or below the source version are rejected.

An independently authenticated bootstrap uses
CafeManagedGitHubCoreSetup.psm1 and its reviewed dependencies. Select the
approved candidate source commit, exact release version, and independently
pinned Windows-signed GitHub CLI and Sigstore root. Invoke
Invoke-CafeTrustedCoreSetupUpdate in verify-only mode first. The setup
archive cannot choose its own verifier, approver or channels. A valid proof
on the Core setup ZIP is not consent and does not attest a loose runtime.
The prospective setup handoff prompts **Update Cafe and set up the official
copy and Desktop shortcut** only when the trusted caller deliberately sets
Install. Runtime verification is separate; absence of approval, proof,
normal standard-user session, or an eligible Internet Cafe account leaves
the existing portable BAT usable. This command is not wired into
mutable-main legacy BAT updates. Older installations need a trusted
bootstrap delivered independently first; a legacy Yes is not enrollment.

Before production publication, a separately approved standard-user Windows
pilot can use Install and ApprovedUnpublishedPilot with the exact tagged
candidate setup and runtime/proofs; never use PR attestations. This explicit
pilot exception checks the independent source SHA and production proof,
does not search for draft releases and does not change discovery for future
updates. Test opening the new Cafe shortcut, a blocked Home/paired account,
and offline proof before approving the Core source. Protect the Core
release tags and configure required owner review on the separate
cafe-core-production environment. Only for the proved exact pilot commit,
set CAFE_CORE_STANDARD_USER_PILOT_SHA and the narrowly scoped
CAFE_IMMUTABILITY_READ_TOKEN secret there. Set publish_core deliberately
for the verified tag. Core never changes Home approvals or a Web Runner
release. Prove a subsequent immutable Core update and rollback on a
standard-user test account before offering setup broadly.

The candidate ZIP and workflow are build/review paths, not authorization
to modify GitHub settings, publish, switch a PC or run an old updater.
No ProDesk key/passphrase or purchased Windows certificate is needed.
Windows policies still apply; a GitHub attestation is not Authenticode.

## Remaining integration gates (do not publish before completion)

1. The integration branch joins the recovered Managed Home installer at 78f1bbb (with fixture repair c2106d6) and the GitHub runtime verifier. The recovered clean-install phases still use the legacy detached-signature store.
   The existing draft PR #198 (head 83829df49904312dea71ccfba4b73779d60df425)
   contains related independently signed preflight, route recovery and owner
   exclusion work, not the missing installer commit or GitHub trust enrollment.
   Implement separate native core and explicitly opt-in Home first-switch
   installers, preserving the prior launcher, pairing and existing sign-in task
   until health-confirmed replacement. Core must create no Home task.
2. Independently enroll trusted verifier, root and release policy; ensure
   private installation directories cannot be substituted by download paths.
   Design trusted root rotation, verifier updates and revocation. Authenticode
   warnings for Cafe binaries must not be suppressed; GitHub provenance is not
   Windows code signing.
3. Adapt the existing atomic managed store and bootstrap to consume the held
   proof-verified bytes directly, persist proofs and revalidate on launch.
   Keep RSA and GitHub trust modes separate; no automatic fallback to the old
   key, no accepting a downloaded key and no downgrade after rollback.
4. Use existing foreground consent for core updates and idle/agent health
   handshake for Home, with a retained confirmed previous release and a new
   version high-water mark. Exercise actual first install and two real versions
   on disposable Windows, including interruption and rollback.
5. Add an explicitly approved production publishing job and protected tags and
   environment. Check repository immutability before publishing a draft (the
   immutable-releases read endpoint requires repository administration read
   permission). Download/verify all exact assets before publishing; never
   replace an existing tag/release, never set Latest, and confirm immutable
   status after publication. Do not alter Web Runner or its release workflow.
6. Ask owner before touching paired PC. Confirm fresh check-in of the expected
   version and preserve pairing, shortcuts and normal startup; demonstrate
   rollback before broad rollout.

No ProDesk signing script or purchased certificate is involved in candidate
runtime proof generation. No credentials, trusted-root or verifier pins are
provided by the untrusted candidate. Candidate directories are not enrollment
inputs and are not to be installed.

### Windows startup preview

The fixed Windows sign-in route can now invoke the verified tray directly while retaining the open release files. It checks the committed boot receipt and exact task first. The preview supports the in-process Steam, NVIDIA Control Panel and CS2/PC session controls opted in by the paired owner. NVIDIA uses the fixed desktop install or exact Store app ID, rechecks the unlocked desktop and CS2 before launch, and does not apply graphics settings. It holds the Home activity lease through the result and never falls back to any BAT. Session controls still require backend negotiation and the existing local safety checks. Launcher-backed actions remain unavailable. Existing Home installations are not automatically switched. Do not publish this preview as a production update or approve it as a paired production pilot. A compatible verified launcher action path, a working first-switch install, and update/rollback still need to be proved.

First-switch preflight now checks the exact persistent tray entry, holds the verified runtime, and plans the action-only Windows startup change against the independently approved controller before asking the old agent to stop. This preflight does not run the installer or enable migration.

The Home-only candidate workflow also builds and attests the native Windows controller separately on the exact Home tag. The local installer accepts only that proof, uses the independently enrolled verifier, and stages the controller without replacing an existing build or changing the startup task. The review archive is not an installation input. This does not publish the controller or activate Home updates.

### Paired pilot must not depend on publication

The tagged candidate job currently requires reviewed main, and installed update intake requires an immutable published release. Neither is a valid input to a pre-merge paired pilot. The separate PR proof workflow retains verified setup/runtime bytes, their proofs and exact source identities as review evidence only. Do not use that review archive to install or substitute its proof for production trust.

A paired pilot needs its own explicitly authorized first-switch input before publication. It must keep downloads and proof scoped to that one pilot, retain the existing agent and exact Windows startup for rollback, and test actual fresh check-in, required controls, update and rollback. A successful PR check or a one-shot probe does not establish those conditions. Do not release on the strength of the evidence archive. Production publication must verify the exact pilot-approved artifacts and use the existing release trust policy.

For the simplest first switch, the owner quits the existing tray locally instead of setup stopping it. The installer checks that the old worker is gone, holds the new worker during an authenticated maintenance check-in, then changes only the existing sign-in action. It can restore and restart the exact old route on failure. The Windows test uses a real child process and a simulated task. The local switch is not exposed as a production installer, and a maintenance check-in does not prove the normal tray or updater works after sign-in.

The explicit first-install command can stage the runtime and native controller directly from tagged CI output before publishing, under the same production-workflow proof and independently approved source, without accepting PR proofs. Its default does not switch the task. The local switch is separate and requires the paired Windows user to quit the old tray. The existing tagged candidate workflow still requires reviewed main before those artifacts can be generated. A code-only merge before the paired pilot, if chosen, does not publish any release or enable updates.
