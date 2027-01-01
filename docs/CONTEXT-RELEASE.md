# CafeLauncher context: Release and historical rollout evidence

Back to [maintainer context](../context.md). These implementation notes were moved without dropping historical information. Verify current checkout, origin/main, and live evidence before treating a historical checkpoint as current. Code paths and test commands are relative to the repository root unless specified.

## GitHub-attested managed runtime and Home pilot

- The verified Windows startup controller preserved pairing and the previous verified fallback during the initial `.1` cutover. [PR #204](https://github.com/fabjoncela/Cs-script/pull/204) merged the GitHub Home update and rollback path to main (`3e07d02`). After the verified controller upgrade, starting the agent automatically downloaded the [immutable Home `2026.12.23.2` release](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.23.2). One agent checked in ready with its existing pairing. The Home release did not become GitHub Latest or alter the separate Web Runner.
- Auto-update requires one-time local opt-in. It checks at startup and every four hours during an idle signed-in session, staging only newer immutable GitHub Home releases. Downloads run outside the tray and remote-job loop. The idle tray yields to its controller, never to a dashboard command. Games, a locked desktop, foreground Cafe, remote jobs and Pause defer the switch. Normal tray Quit never reopens it. The .2 to .4 switch during an uninterrupted session was observed and verified on the paired PC.
- The **Update Managed Cafe** Settings action (source implementation; requires a release containing the corresponding verified runtime and controller/entry) reuses the existing official updater. In Managed Home, accepting the local prompt signals only the already-running same-user Home controller to check early, then voluntarily closes Cafe. The controller's fixed session-local owner-only event is bound to the current pairing, controller, runtime version and source; no command, path, version or release is accepted from the UI. Normal idle/CS2/job/Pause/desktop gates, immutable proof, authenticated trial/check-in/rollback, and the separate scheduled Starter cadence remain unchanged. If the controller is older/off or not enrolled for auto-update, the button cannot queue a request. In Core, accepting asks the verified parent to run its existing foreground update/consent/reopen cycle again after the child closes; no Home component is installed. Older Core parent entries still check immediately when the user closes and reopens the official shortcut. The legacy portable update and Web Runner routes are unchanged. The controller log records fixed manual discovery start/outcome codes; a queued request is not evidence that a release installed.
- A candidate cannot dispatch work until its fresh paired check-in confirms the protected selection. A failed trial preserves the last verified runtime and is not automatically retried; restart after interruption reads the same protected state. Rollback passed Windows fixtures but has **not** been exercised on the paired PC. Do not publish a bad release to test it.

The dedicated `.github/workflows/cafe-managed-github-release.yml` prepares exact core-only or Home runtime archives without an owner signing key, under separate `cafe-github-core-v...` and `cafe-github-home-v...` tags. It attests both the manifest and ZIP with GitHub-hosted build provenance and exercises genuine verification before retaining review artifacts. `launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1` requires independently pinned Windows GitHub CLI and trust root, fixed repository/workflow/issuer, exact tag and source commit, hosted runner, closed family inventory, matching version and a strictly newer high-water version. It does not expose an executable path or authorize any live activation. Existing RSA verification and Web Runner behavior are unchanged.

Build-only review runs do not publish or activate a package. Production Home publication is separately protected and publishes checked immutable assets without making them Latest. Do not use a review archive, old unsigned candidate or throwaway key to replace an installed publisher, task or pairing. See `launcher/managed/GITHUB-RUNTIME-RELEASE-REVIEW.md` for intake and provenance.

### Managed Home Starter auto-update (review only)

The controller can reuse Home's immutable GitHub discovery, proof verifier, and protected rollback transitions for an independently enrolled optional Starter. The review separates Starter assets, protected owner/current-pair receipt and slots from Home Agent and Core. It never installs or restores a missing component, enables an Off Starter, repins a legacy approval, or touches live settings. The current legacy pilot uses a pinned legacy agent and is not a valid upgrade seed. The private first-seed operation now stages only a dormant Starter after independent GitHub proof and new Windows-local opt-in, with the current pairing and Home controller retained. It refuses existing legacy/Off and unpair in progress. Retained-proofs and the built native nonce/PID/image probe are tested; they never activate a dormant seed. The reused Starter polling protocol has a fixed, consume-once adapter for the exact managed Windows sign-in task. The real tray handler and private loop now have tested protected Quit/arm and one-attempt transitions; no menu is exposed without the verified receiver route. The exact native receiver, registered controller entry, scoped non-dispatch trial, heartbeat-gated tray, immutable release publisher, and guarded startup-update/rollback paths build in review. Verified Windows Settings first-use setup and the paired, exact private Serve challenge are wired in local review. Accepted slot hashes are checked offline on retained startup and rollback. Legacy removal remains explicitly separate, and an actual paired trial still needs verified immutable release inputs and the reviewed backend route. See [the Starter update review](../home-remote/managed/GITHUB-HOME-STARTER-UPDATE-REVIEW.md).

The [exact Starter promotion review](../launcher/managed/STARTER-EXACT-PROMOTION.md) separates protected paired-baseline and higher disposable-candidate approvals, retains exact attested build-only artifacts, and never copies the release-policy credential from its original read-only environment. It is not a live enrollment or update.

### Home Agent Starter: private pilot removal

- The private dashboard and the signed Windows Starter were verified together on the paired PC. After **Pause → Quit and allow remote start**, one dashboard request started one signed agent and the dashboard recorded a fresh ready check-in. This is a same-login pilot; stock Cafe does not install it and the normal Windows sign-in task was not changed.

- **Legacy review source, not released:** the independently authenticated private pilot Settings host offers **Remove Home Starter** beside the phone Start Agent switch. The legacy Cafe settings shortcut passed 16 disposable Windows tests in local review `bcf0469`; the existing approval does not match the current Managed Home pairing. The separate Home .4 local retirement path is described above. It can act only with independently authenticated legacy ownership and verified current Managed Home context, never by accepting a mismatched approval as new remote consent. No live removal was performed.
- Removal requires the unchanged signed owner/agent/pair policy, explicit local Yes (default No), and the existing Off transaction before any deletion. Under the existing Settings, loop, and lifecycle fences, only the exact Starter EXE, protected consent/scoped credential/lifecycle records, pinned AgentLifecycle modules, and recognized consumed-request receipts are removed. The durable StarterOff marker, empty fence files, Settings verification closure, signed proof, provision receipt, directories, and unknown files remain as inert retry evidence. A busy or changed file is left for explicit retry; nothing kills the regular agent, clears pairing, or edits a task. Dashboard revocation remains best-effort and visibly unconfirmed if not acknowledged. No Starter startup entry exists in this pilot. Run the disposable removal fixture and verify ordinary Cafe and agent startup before rollout; no installed PC may be changed without owner approval.

### Normal Home Agent update and Windows sign-in

The Home PC add-on installer stages each launcher-pinned script at a fixed, digest-named file under the existing per-user HomeRemote folder. It does not overwrite the old flat file or an older pinned candidate when downloading. Until activation, the previous task can still boot its original verified package. On the PC, let remote work finish, Quit the old agent in the tray, then select **Start agent** in the updated Cafe dialog. A live agent or running CS2 defers changing the startup task. A recognized same-user task switches only its verified action, retaining its sign-in trigger. Pairing itself does not opt in to Windows sign-in startup; **Start agent** registers the task if none exists. The new action can fall back to the previous task's package if the new file is invalid or startup throws; a synchronous Start failure restores the prior task. A clean Quit or a healthy but disconnected tray does not trigger fallback. This does not prove dashboard connectivity. Neither path resets pairing or permissions. This is the normal Home-only add-on path, not enablement of the signed managed updater. Run **Test-HomeAgentUpdateHandoff.ps1** for mock coverage and verify sign-out/sign-in on a disposable Windows account before rollout.

Home Remote Settings opened from the verified Managed Home tray shows **Already on Managed Cafe** only while the controller’s verified runtime handles and Home pairing gates still pass. A separate launcher window can see a setup record but cannot verify it; it directs the user to tray Settings without trying the old signed migration installer. The settings status itself never switches an installation.

### Agent build shown in Home Remote Settings

The authenticated poll can report the first 12 lowercase hex characters of the running verified add-on's SHA-256 as X-Cafe-Agent-Build. The optional X-Cafe-Agent-Release is only sent when a locally paired or managed launcher had exactly one release marker and one add-on pin matching the running agent at startup; managed candidates must also match their signed launcher digest. The agent caches those two public identifiers for its process lifetime. This does not identify a PC or user. Legacy and v2 polls use the same body and cadence as before, and no action, result, enrollment, or revocation request carries these fields.

### Managed Cafe: regular enrollment pilot and separate Home rollout

**Rollout status** — [PR #179](https://github.com/fabjoncela/Cs-script/pull/179) shipped the .15 portable target for approved Internet Cafe enrollment. The [Home updater foundation](https://github.com/fabjoncela/Cs-script/pull/108) and transaction helpers are source components. Home Mode still needs a trusted controller, matching publisher-signed Home runtime and bootstrap, and a paired Windows pilot before activation.

#### Windows publishing preference: no purchased public certificate

The Cafe owner does not plan to buy a public Windows code-signing certificate. For any task that appears to require a Windows Authenticode signature, first identify what actually needs it: Windows policy, software distribution, or a check Cafe owns. Find and test a no-purchase alternative for the specific task before recommending a certificate. Prefer independently pinned GitHub build attestations for Cafe-managed installer verification when they fit, or use a trusted distribution channel or an independently authenticated per-user setup. GitHub proof does not turn a file into a Windows-signed executable or override Windows policy. If a signature remains unavoidable, explain which requirement makes it unavoidable and leave the affected path disabled rather than weakening verification. No central PC management system is currently available for this cafe fleet. Confirm the alternative really supports the intended Windows versions, BAT/PowerShell behavior, and install mode. Do not assume those alternatives are already enabled.

The preference is not approval to skip signatures, install a self-signed trust root on cafe PCs, trust a hash shipped with the same mutable update, or use an unsigned BAT to authorize new persistent setup. Ordinary portable launches and existing Home pairing remain usable when managed enrollment is unavailable.

#### One-time managed setup through the normal update

The goal is no manual shortcut creation per PC. A supported older BAT still uses its normal update prompt and restarts into the bridge build. The current legacy updater verifies bytes against the GitHub Contents API and checks syntax; this is not an independent publisher signature. A successful BAT update must never by itself enroll the managed publisher, approve a new signing key, or execute an installer whose only trust proof came from that same update.

- **Release prerequisite:** Deliver a separately authenticated installer verified by the approved GitHub build-proof route or the independent Authenticode route, plus the pinned Cafe runtime public key. Keep signing outside the ordinary BAT update and off client PCs. A pre-approved fleet can have the installer trust provisioned centrally; on an unprepared PC without a trusted publisher route, keep the legacy BAT usable and offer a verified install instead of silently trusting a key from the download.
- **Bridge:** On the first ordinary launch after accepting an eligible update, attempt the trusted installer once for the signed candidate. Do nothing in test mode, on an incompatible/untrusted client, when already healthy, or when activation must wait for idle. Do not search Downloads, add an Internet Cafe scheduled task, or rewrite older copies. An older BAT can join only if its updater can reach the supported bridge version.
- **Prepare and commit:** Verify the distribution and stage its files separately under the existing per-user Managed root. Test the confirmed launcher entry before redirecting compatible BATs. Create the current user's **Cafe** Desktop shortcut to the stable verified entry, preserving unknown or user-modified links. Existing pairing and Home Agent actions remain unchanged without separate Home migration consent; a core-only installation never stages an agent. On failure before commit, leave the legacy BAT and prior shortcut usable and present the next step.
- **Second update is a rollout gate:** When running a managed launch, the existing BAT disables its legacy updater. Test a second signed core-only update at launch, offline startup, interrupted install, bad signature, already-installed users, a shortcut name already taken, and rollback before enabling automatic migration. Run the disposable Windows profile pilot before an idle paired Home pilot. No automatic setup, production publisher pin, or installer is enabled by this plan.

**Regular Cafe live GitHub setup/update and historical pilot evidence:**

- **Native core-only installer ([PR #133](https://github.com/fabjoncela/Cs-script/pull/133)):** `New-CafeManagedInstaller.ps1` builds an asInvoker `CafeManagedSetup.exe` from approved signed runtime and resolver inputs. `CafeManagedFirstInstall.psm1` stages and verifies a fresh per-user core store before publishing it. The Desktop helper keeps unrelated shortcuts intact. It does not migrate a paired Home PC or provision a Home Agent.
- **Update handoff ([PR #134](https://github.com/fabjoncela/Cs-script/pull/134)):** A provisioned transition could show **Update Cafe and set up the official copy and Desktop shortcut**. The bridge records explicit consent only after the verified BAT replacement. On restart it consumes the receipt once and checks the exact installer before launch. The GitHub route verifies the expected repository, workflow, tag and commits with an independently pinned Windows-signed GitHub CLI and local proof. This is an alternative to the older installer Authenticode route, not a way around Windows policy. Missing or failed verification leaves Cafe portable. See [UPDATE-BRIDGE.md](../launcher/managed/UPDATE-BRIDGE.md).
- **Release state:** The [2026.12.19.10 managed setup pilot](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-managed-setup-v2026.12.19.10) is a public, immutable, non-Latest prerelease. The exact EXE and GitHub build proof were independently verified; all eight release assets were checked after publication. It is not a rollout and is not offered by Cafe Update. Web Runner Latest and its silent update path are unchanged.
- **Opt-in pilot entry point:** The [operator runbook](../launcher/managed/PUBLISHED-SETUP-PILOT.md) describes verifying the fixed .10 release or explicitly installing it on an unpaired, non-elevated Internet Cafe Windows account. It does not turn the ordinary updater on or change Home pairing.
- **.15 managed Cafe enrollment pilot:** The [immutable .15 installer](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-managed-setup-v2026.12.19.15) reuses the signed .14 Internet Cafe runtime. The [exact hosted public-download test](https://github.com/fabjoncela/Cs-script/actions/runs/50527606812/job/155906649165) verified real anonymous setup asset fetch, one-shot consent, the Desktop shortcut, and no Home task. The later [full Windows run](https://github.com/fabjoncela/Cs-script/actions/runs/50530894046/job/155916928643) fetched the published seed, checked its independent SHA-256, launched it in a fresh non-admin profile and exercised live GitHub Update → Yes, backup, CMD restart, one setup start and the managed shortcut. [Drive confirmed matching text](https://github.com/fabjoncela/Cs-script/actions/runs/50530455833/job/155916750660) for main SHA-256 `9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5`. Ordinary PCs check on launch. Web Runner Latest was `cafelauncher-web-runner-v0.7.15`. The [independent portable proof release](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-portable-transition-v2026.12.19.14-to-v2026.12.19.15) supplies the approved .14 enrollment seed and its exact .15 target. Main .15 is the target for the verified seed only; older pin-free clients stay portable and cannot silently enroll. Do not treat the target itself as verified seed delivery. None of this changes Home pairing, Home startup, Web Runner Latest, or the immutable .14 runtime.

The exact historical .15 transition is not an offer on current main. The regular Cafe GitHub route now has public immutable [2026.12.22.4 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.4), [2026.12.22.4 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.4), [2026.12.22.5 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.5) and [2026.12.22.5 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.5). The [staged Windows pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51298841335) proved clean setup of both releases, foreground Update → Yes, and a failed .22.5 startup reopening .22.4 without retry. The [public Windows smoke](https://github.com/fabjoncela/Cs-script/actions/runs/51301569857) verified anonymous public discovery, clean .22.5 setup through the real Desktop shortcut, and a real public .22.4 → .22.5 download, approval and launch with the prior slot retained. The [protected promotion receipt](../launcher/managed/CORE-STANDARD-USER-PILOT.md) holds the exact published runtime/setup asset digests and source. Web Runner Latest stays v0.7.15; the rollout does not install or change Home Mode.

- **Public update recheck:** The [fresh Windows acceptance rerun](https://github.com/fabjoncela/Cs-script/actions/runs/50530894046/job/155950739328) independently passed live public `.14` seed → `.15` update, one installer launch, signed `.14` managed runtime, working `Cafe.lnk`, and no Home task. GitHub `main`, the locked transition target, and the anonymous Drive BAT matched byte-for-byte. This older rerun did not enroll arbitrary pin-free copies or certify the newer GitHub Core route.
- **Current regular Cafe use:** Follow the independently authenticated [first enrollment guide](../launcher/managed/CORE-FIRST-ENROLLMENT.md) once per Windows account. It verifies the outer bootstrap, approved trust roots, setup and runtime before the local consent prompt. Subsequent launches through the Desktop shortcut can offer a new verified Core update with Update → Yes; no Home Agent, pairing, scheduled task or background polling is added. No physical Cafe fleet migration or gaming PC change is claimed.
- **Later pilot updates:** The [operator update](../launcher/managed/OPERATOR-UPDATE.md) checks first without network access, then applies a newer signed Internet Cafe runtime only after explicit approval. It retains the existing shortcut and previous signed version, rejects Home Mode, and does not add polling or a task.
- **Internet Cafe trust gate:** A legacy portable Update → Yes authorizes only a BAT replacement; it cannot activate Managed Cafe. The explicit trusted GitHub first-use route is live, but legacy copies need an independently authenticated one-time handoff to use it. Do not add an update that grants itself setup authority, bypasses Windows policy, or relies on filenames, mutable metadata or a trust root supplied by the candidate.
- **Legacy Switch to managed Cafe button:** this Settings control only opens an exact Home migration controller verified under the legacy publisher pin. It does not download or start an unsigned installer. The active GitHub Home controller is a different route and need not be switched again (see the published Home fixes above).
- **Home setup transaction:** The [local transaction](../home-remote/managed/HOME-SETUP-TRANSACTION.md) checks independently signed Home release, bootstrap and route intent. It plans the owned routes under the activity lock and only permits Desktop creation and then sign-in action replacement after release confirmation and commit. Missing commit evidence, ambiguous ownership, sign-in authority or changed routes block the writes. Interrupted finalization rechecks exact before/after snapshots. [Native task recognition](https://github.com/fabjoncela/Cs-script/pull/178) binds omitted XML RunLevel to live COM least privilege.
- **Paired Home Mode activation gate:** use the separate Home migration, never the core-only installer. The GitHub Home first switch preserved the established pairing and now has a verified startup auto-update on the pilot. In-session idle updating has been verified; the runtime trial fallback still needs a paired test. Do not weaken the requirement to defer while CS2 or remote work is active.

- Windows release tooling can prepare exact unsigned runtime and bootstrap manifests for a separate encrypted signer. Only manifests and detached signatures cross the machine boundary. Existing signature checks reject unsigned or modified outputs; this preparation does not enroll or activate a managed release.

#### Updated portable BAT as a managed redirect (verified enrolled Core path)

Published portable BAT source must remain at most 1,000,000 bytes while legacy Update checks enforce that ceiling. The syntax test now refuses larger BATs; long non-executable explanatory comments were retained in [portable BAT implementation notes](../launcher/managed/PORTABLE-BAT-NOTES.md), with exact non-comment PowerShell token sequence preserved. Managed runtime archives have their separate proof/size limits.

A compatible BAT update retains the normal atomic portable replacement/backup and still has no enrollment authority. When its next desktop launch sees the current Windows account's authenticated Home boot binding or the Core stable-entry binding installed by verified setup, it checks the exact fixed managed entry path and SHA-256, keeps the entry and receipt held, then starts the existing Home --home-desktop controller or Core entry BAT. The existing route verifies the runtime and remains responsible for pairing, mode, CS2/idle/desktop gating and managed updates. It does not use an arbitrary shortcut, scan/download other BATs, launch Web Runner, change pairing or provision trust. Managed, Web Runner, Home-action and test payloads skip this desktop redirect to avoid recursion. A missing binding leaves ordinary portable operation unchanged; a present but altered binding fails closed.

New trusted Core first-enrollment setup commits github-core-portable-redirect.v1 atomically with the stable entry; an older already-enrolled GitHub Core account can be repaired once using a separately authenticated newer setup wrapper with -RepairPortableRedirect, supplying its exact independently approved **original** setup archive/proof/version/source and verifier/root pins. Repair locks the existing desktop route, validates the active held Core slot and compares all installed entry modules and the generated entry to the reconstructed original plan; it creates only the protected redirect binding, never changes the stable entry, runtime, shortcut, task or profile. Older pin-free BATs without Managed Cafe cannot silently install Managed Cafe just by approving the legacy Update Yes dialog. The enrolled Core redirect passed the disposable Windows pilot and the portable BAT shipped; do not infer a paired Managed Home redirect test or let missing bindings authorize enrollment.

#### Intended behavior after enrollment

- In both modes there is one official copy **per Windows account**, in the fixed `%LOCALAPPDATA%\CafeLauncher\Managed` root. A supported BAT can act as a redirect only after a separately verified installation and protected entry binding; it does not bootstrap trust on first launch. A supported BAT opened from Windows Search, Desktop, Downloads, or a different folder routes to the same verified core, regardless of names such as `cafe (4).bat`. Do not scan Downloads, trust filenames or timestamps, or remove duplicates.
- The official **Cafe** Start menu and Desktop shortcuts and the Home Agent's **Open Cafe** action target the same fixed verified entry point. Use a guarded internal entry to avoid launching the launcher again. Older BATs already downloaded cannot gain the redirect retroactively; leave them alone. Keep `cafe-test.bat` separately named and unable to change the production pointer, install a production package, or take over the agent.
- **Internet Cafe Mode:** Verify and install only the core launcher. No Home Agent, pairing data, Home add-on download, scheduled task, background update check, or additional polling. Keep the normal launch-time update experience, but update the official copy instead of the clicked download. Shared Windows accounts share a copy; distinct Windows accounts do not. On reset-protected PCs, staff should test persistence or provision the signed core in the maintenance image; do not silently bypass reset policies.
- **Home Mode:** Only enable Home components on explicit opt-in. After one-time **Switch to managed launcher** migration, the official launcher and Home Agent activate as a verified matched version. Preserve pairing, consent and user data outside the versioned package. Leave the existing routes in place on failed migration.

#### Trust, updates and repair

- Bootstrap from an independently trusted installer or authenticated launcher with a fixed trust root. Do not bootstrap trust from an unsigned BAT, the same mutable download, a key bundled with an unverified manifest, a raw script on main, or inputs from the dashboard. Verify publisher signature, package hashes, fixed dependencies and version/channel compatibility before launch. For a core-only install, do not fetch the Home runtime or run Home tooling.
- GitHub Releases are the signed source of truth; the backend handles dashboards and remote jobs, not executable selection. Stage downloads separately and switch the active version atomically only after verification. In Home Mode, check on agent startup and every few hours, not on every dashboard poll, then defer activation while CS2 or a remote job is running and prevent new work during the switch. No per-update prompt after Home setup. Verify the restarted agent reconnects with the expected version and preserve the previous verified package for rollback. If offline or a package is rejected, keep the last verified version. If none is usable, offer **Repair Cafe** without falling back to arbitrary BATs.
- Verify the public Web Runner download before and after the first separately authorized Home release. The managed release must be immutable, signature/hash verified, and **not Latest**. Confirm the repository's immutable-release setting will not break Web Runner publication before changing it. Auto-updater enablement, release publishing and migration are distinct from committing review code.

#### Separate portable .15 review from the signed .14 runtime

The review-only transition generator has a dedicated .15 setup/portable path which reuses the exact independently approved, signed .14 Internet Cafe runtime and shared-entry generation. It requires separate approval of the .15 portable template and installer provenance, verifies the compiled installer embeds those exact .14 assets without running it, and records both versions separately in its review catalog. The existing same-version generator and catalog stay unchanged. This code does not publish, activate or install anything.

#### Future plan: hands-off managed release publishing

**Paired rollback proof (review only).** The Windows update-state fixture now exercises the real tray's fresh,
not-ready maintenance-poll gate with a simulated dashboard and rejects the exact trial confirmation there. The
controller restores the previously selected runtime; the candidate cannot dispatch and remains recorded as
attempted. This is not a test on the paired PC. Never manufacture a failed public release or stop a working
agent to simulate a failure.

Updating an already-updating controller is a separate maintenance prerequisite. Its protected selection is
bound to the controller digest, and the original installer accepts only schema-2 enrollment. The private
read-only rebind planner preserves the selected version, source and high-water mark, rejects pending or
damaged state, and returns protected bytes for the next controller plus the exact prior digest. Disposable
Windows tests stage and restore all four exact files, reject drift, and preserve the original recovery journal
separately. Schema-3 operator maintenance requires a capable executable with independently verified GitHub
build proof, the existing controller and exact startup route, and an idle single-session handoff. The new
controller starts the same selected runtime and requires its fresh paired, not-ready maintenance poll before
any jobs. Only its exact version/source/nonce/process may finalize, when pairing and the four files still match.
Success archives the v2 recovery bytes without overwriting older records and normal updates resume. If health
is not confirmed, the installer can explicitly Restore the exact four prior files after the new controller exits.
This controller maintenance flow and its refusal cases are tested in fixtures, not deployed or run on a paired PC. Do not reset pairing or downgrade the high-water mark.

The local Request-CafeLocalHomeRollbackTrial operator entry requires the paired Windows owner, explicit
local default-No approval, an idle single desktop with the agent quit, a verified controller startup route and
the exact next immutable Home candidate. A protected 30-minute receipt binds the controller, pairing, current
selection and candidate version/source. A fresh, not-ready candidate poll can consume it once before dispatch,
then normal rollback keeps the prior runtime while recording the tested candidate as attempted on this PC.
Expired, wrong-pair and wrong-candidate receipts cannot refuse health. There is no dashboard control or release
flag and no other PC is affected. Use an independently verified, trial-capable controller and a newer genuine
candidate, then start the normal Home Agent locally while idle. Confirm the consumed receipt and protected
selection plus a fresh check-in from the prior version; no live paired proof has been run.

**Historical plan and remaining work.** GitHub-attested Home publication and startup auto-update reached the paired pilot. The independently verified regular Cafe setup/update route passed staged and public Windows tests and is live for explicit first enrollment. An old BAT alone cannot opt its Windows account into the managed route. The prior `.15` pilot is unchanged.

1. **Build and publish:** Use a dedicated, protected GitHub-hosted release workflow with pinned actions. Trigger only on an actual reviewed version bump; bind the release to the exact tested commit and new version tag. Produce separate Internet Cafe core and Home Agent packages. Run Windows checks before [attesting the exact release bytes](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations). Use the minimum workflow permissions. Stage assets and their proofs in a draft, verify the inventory, and publish only if every check passes. Fail closed on version reuse, conflicting drafts, or partially uploaded assets. Explicitly publish the managed tags **not Latest** and verify the Web Runner's Latest release and download still match.
2. **Verify the update itself:** Extend the managed runtime updater, not just the first installer, to verify the exact downloaded archive and manifest against the [GitHub build proof](https://docs.github.com/en/actions/concepts/security/artifact-attestations). Keep verifier and trust-root approval independent of the candidate. Bind proof to the approved repository, workflow identity, GitHub-hosted execution, source/tag/commit, expected distribution, and version; reject preview proofs, mismatched bytes, unexpected files, and downgrades. A mutable release listing or download URL is not authority. Test the [offline verification](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/verify-attestations-offline) path; keep the last verified local version working if GitHub or proof retrieval is unavailable.
3. **Transition without weakening trust:** Use an independently authenticated, tested transition release to enroll the GitHub proof route. Keep the existing ProDesk signing key encrypted and the current signature checks in service until the new verifier is deployed and rollback is proven. Do not put the private key or its passphrase into Actions, the dashboard, or an unattended server job. Workflow identity or trust-root changes require separate review; a candidate cannot approve its own trust policy.
4. **Roll out separately:** Keep Internet Cafe updates launch-time only with no background agent. Home Agent updates remain opt-in and use the existing idle, CS2, one-job, health-check, and rollback guards; never re-pair to update. Test the first consent/update and a second automatic update on a clean Internet Cafe Windows account, then on a separately approved paired Home PC. Exercise tampering, network loss, interruption, failed restart, and rollback before enabling routine auto-publish.

#### Tray status and Check Readiness

- Show the actual running agent and launcher versions, last successful dashboard check-in, and **Ready**, **Paused**, **Dashboard unreachable**, or **CS2 open: launches blocked**. Where verifiable, show job stage and elapsed time and an update waiting for idle. Keep **Pause**, **Quit** and **Unpair** distinct; show the version still in use after a failed update.
- Add a local, on-demand **Check Readiness** action with the selected profile and first actionable blocker. Keep connectivity separate from Do All readiness. Check permitted actions, Steam installed/closed/active session, CS2, and FACEIT/Anti-Cheat only when passive evidence is available. If Steam is closed, report sign-in **unverified**, not signed out; it may auto-open during Do All if allowed. Missing passive FACEIT evidence means **Not verified**. Do not start apps, install or generate a helper, sign in, launch CS2, change settings, report account data, or depend on the public Web Runner. The real action must still recheck all gates.

#### Build and rollout checklist

1. Verify the currently published Do All path on the existing paired PC in a separately approved live test. Record the launcher release and actual running agent build, and leave the pairing and local permissions unchanged.
2. Test the shared launcher with renamed and duplicate BATs, Windows Search/shortcuts, separate Windows accounts, the test launcher, offline boot, tampered or interrupted downloads, missing managed copy and rollback. Check that the only permitted target is the verified copy under the fixed per-user directory.
3. Test a one-PC Home migration with verified signed artifacts and the existing pairing, launcher/update rollback, stale version, CS2 running and a job in progress. Confirm Desktop and Home Remote Open Cafe resolve to the same managed version. Verify the public Web Runner Latest download is unaffected.
4. Test a clean Internet Cafe account and a reboot of a reset-protected test PC. Verify zero Home downloads, installs, startup tasks or background polling and confirm the existing launch-time update experience. Ship the shared default only after both modes pass. Tray and readiness fixtures can be built independently of live rollout.

The first-install candidate adapter binds fresh Home Agent check-in to the exact signed process while dispatch stays disabled. Its rollback requests a stop of that exact process only. It does not change a launcher shortcut, Windows sign-in task or pairing.

The [Home Desktop transition selector](https://github.com/fabjoncela/Cs-script/pull/137) passed Windows checks for the earlier publisher-signed route. That review used harmless children to verify exact legacy fallback and fail-closed behavior on damaged migration state; it did not install its own task or shortcut. The later GitHub Home pilot is described separately above.

**Historical signed-route evidence, separate from the GitHub Home pilot:** the [Home rollback transaction](https://github.com/fabjoncela/Cs-script/pull/149) and [Windows transaction tests](https://github.com/fabjoncela/Cs-script/actions/runs/50530789547) covered signed migration, rollback, worker conflicts and interrupted writes. The [native recovery run](https://github.com/fabjoncela/Cs-script/actions/runs/50531104574) used an inert owner task and real Desktop link, with simulated pairing and worker checks. The [Start Home Agent listener](https://github.com/fabjoncela/Cs-script/pull/181) and [private dashboard control](https://github.com/fabjoncela/cafelauncher-backend/pull/34) require a separately verified Starter opt-in. These are not evidence of live rollback or general enrollment.

### Managed Home review: recovery and single-worker prerequisites

The review binds the exact signed route intent in the atomic Home migration record. Recovery rejects a publisher-only record or a different signed intent before reading or changing routes. The separate committed-intent witness and fresh worker/sign-in evidence remain required.

New Home Agents use an owner-only Windows global mutex in addition to the existing per-session mutex. Every enrolled and rollback agent must participate in the same lock; an older agent or the independently signed Starter pilot cannot be assumed to honor it. A disposable Windows process test proves contention and release, not a real second signed-in desktop. Before release, test the same-owner login boundary with the authenticated controller and verified compatible fallback; never claim exclusivity from an old build or from an idle dashboard alone.

**Managed agent wiring (review only):** the signed candidate can report version-, digest-, PID-, session- and nonce-bound local health while unavailable for jobs. Managed dispatch requires the migration marker, confirmed exact signed pair, verified local bootstrap copies, and the shared exclusive activity lock from readiness polling through result delivery. The paired BAT path and permissions stay unchanged; managed Play/FACEIT uses the separately verified managed BAT. The legacy updater is suppressed only when launched through the managed desktop route. Managed **Open Cafe** is advertised only with its separately pinned Desktop bridge and local permission. The bounded acknowledgment confirms the verified launch request, not window readiness; no acknowledgment never replays the job. A claimed launch without proven exit keeps a durable guard so the updater defers instead of replacing a possibly active Cafe session. This does not install a task, publish a release, or migrate this PC.

The review-only existing sign-in task adapter snapshots the exact owned task XML and its owner, group and DACL, verifies the known legacy action and controller pins, and applies or rolls back only the existing action. It neither creates a task nor changes sign-in consent. Windows PowerShell fixtures cover drift, ownership, idle state, and rollback without accessing a real task. The separate native Home Desktop adapter creates only an absent current-user `Cafe.lnk`, checks the fixed authenticated controller, and removes only the exact link proven by the route journal and local protected record during rollback. Both routes still need the trusted installed Home controller, installer composition and a disposable-account pilot.

**Before enabling the pilot:** test an update with CS2 running and a job in progress; bad signatures, interrupted downloads, offline GitHub, failed restarts, and recovery; moving a portable BAT and starting a test build; and migration with an already paired PC. Verify the shortcut and phone button open the same production copy and that no rollback resets consent or pairing.

### Home Agent managed self-update

See [GitHub-attested managed runtime and Home pilot](#github-attested-managed-runtime-and-home-pilot) for installed pilot behavior and evidence limits. The older publisher-signed staging and lifecycle fixtures remain separate; they do not enable GitHub-managed updates or change an installed task or pairing.

Normal portable Cafe, Internet Cafe mode and the private dashboard do not enroll a Windows account or choose runtime files. A verified local controller with explicit consent owns Managed Home startup, idle staging, activation and rollback.

### December 24 verified Core 24.2 and portable rollout

Portable 2026.12.24.2 is on main and published to Drive; the raw BAT is 996,537 bytes, below the legacy 1 MB GitHub metadata ceiling. For an already-enrolled Windows account with a verified protected route, the compatible BAT opens the official managed copy. A generic old BAT update cannot authorize first enrollment. New Core first setup creates the protected route; earlier .22.4/.22.5 Core setup can use the independently verified original setup repair in the current [guide](../launcher/managed/CORE-FIRST-ENROLLMENT.md). No Home Agent, task or pairing is installed by regular Core.

The exact Core .24.2 artifacts, built from 4a1bd5d290b027e107a1f94c715a93c908ee933c in [build-only run 51628872406](https://github.com/fabjoncela/Cs-script/actions/runs/51628872406), passed [the disposable standard-user pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51629416719): actual first setup/desktop window, .22.5 to .24.2 update, an induced startup failure restoring .22.5, and direct updated BAT redirect opening the verified managed Cafe window. The regular Core runtime is separate from Home Agent and public Web Runner. The [portable startup optimization](https://github.com/fabjoncela/Cs-script/pull/239) keeps the mandatory proof gates before startup; initial profile reads are background-only, and deferred data cannot overwrite newer requests or local edits. The [parallel Core validation](https://github.com/fabjoncela/Cs-script/actions/runs/51628402064) completed all original checks in 107 seconds on main. The [README component versions](../README.md#latest-component-versions) are maintained from exact GitHub release/build metadata and do not report a PC's installed state.

### Opt-in routine GitHub release routing (review implementation)

The independent [routine release plan](../launcher/managed/ROUTINE-GITHUB-RELEASES.md) binds a reviewed managed-family version bump to its exact first-parent main source and dispatches the existing tagged build-only workflow automatically when the owner enables the default-off policy. For routine Core, one-time protected owner policy permits an actual hosted standard-user Setup/Update/Rollback pilot to generate the identical exact receipt from all three successful jobs, then the publisher revalidates its source, attempt, artifact and digest. Home/Starter retain real paired pilot evidence and the exact tested-pilot routing pointer and existing protected receipt; no untested artifact, failed run, conflicting tag, partial draft or mutable release is automatically promoted. Core Runtime then Setup, Home and optional Starter use their current independent protected publishers. Controller requests remain build-only; Control Center is reserved pending its own reviewed production route. No Web Runner, Drive, Home pairing, live Windows or signing-policy changes. Local fixture coverage does not mean routine publication is enabled.

**Optional Core pair publication (review/default off):** the exact owner-only `Both` route uses one existing protected Core reviewer and performs a fresh independent repository lock read afterward. It freezes the whole approved Runtime/Setup pair, verifies both before writes, keeps the ten-minute check and immutable Runtime-before-Setup, and refuses changed/occupied destinations. Existing single-package and routine paths stay available. Admission still requires the separate least-privilege read-only Core credential, successful protected canary, and explicit policy; no credential, setting or release is changed by this source review. See the [release guide](../launcher/managed/ROUTINE-GITHUB-RELEASES.md#optional-one-reviewer-core-pair-promotion-default-off).

**TODO: synchronize the Core installer pilot plan automatically.** A verified Core 2026.12.26.5 build was refused by the routine pilot because the reviewed version plan still named 2026.12.24.8. Keep the exact-plan refusal intact; automate generation and review of coherent version, source, build/run, tag and prior immutable Runtime/Setup evidence instead. The [pilot-plan design](../launcher/managed/ROUTINE-GITHUB-RELEASES.md#todo-automatic-core-installer-pilot-plan-synchronization) must still run genuine standard-user Setup, Update and Rollback before the protected final reviewer. The immediate manual candidate pilot is separate; this is a queued automation design, not an enabled release path.

Routine release progression uses an explicit main-only continuation from successful token-originated build/pilot and automatic Core Runtime publication workflows, with only actions:write in the continuation job. It waits for the exact current-plan run to reach terminal success before the same protected router may advance. A ten-minute scheduled fallback handles suppressed workflow_run events or failed dispatch; no promotion switch, approval or release is enabled by this change.

Routine router and read-only Core plan admission inventory workflow dispatches by exact version tag, not only the expected commit, so a former source at a moved tag remains a conflict. A missing tag with any prior tagged run is refused before creation; no automatic rebuild or replacement follows ambiguous history. Incomplete, changed or duplicate paginated workflow-run inventories also refuse review.

Ordinary future hosted Core Rollback derives its receipt mode from the exact independently attested prior Setup member, not a version threshold or a child-selected label. The standard-user trial holds and checks that installed member hash, requires the actual dispatched-failure retention and distinct verified prior invocation for the dispatch-aware mode, and rejects conflicting or duplicate observations. Historical manual routes stay separate; the next intentional real hosted pilot must pass before promotion.

### Regular managed Core background update check (review)

Core startup opens the held, independently verified retained current runtime before optional GitHub discovery. A separate bounded runspace reuses the existing Core candidate intake and proof verification without writing the active route. The parent freshly reopens the exact candidate and holds its proof/payload while sending a single fixed offer to the current verified child over an inherited read-only anonymous pipe. Only after full proof does the in-window header show the exact verified available version; it does not steal focus or display unverified availability. Clicking requires existing explicit default-No consent and closes the current window before candidate selection. The parent binds consent to exact version, source and launcher SHA-256, rechecks proof/idle/high-water, and uses existing launch confirmation and rollback. If the candidate changes, the game starts, the check is canceled, or discovery fails, the working runtime remains unchanged. Manual Update Managed Cafe still uses its existing explicit recheck; portable startup already checks after first window and Home Agent and Web Runner are unchanged. Older installed Core entry controllers continue their existing foreground behavior until independently updated through the trusted setup route. Native held-child/pipe/banner/runspace fixtures are disposable; no live install or rollout is claimed.

### December 24: verified local Control Center acceptance (.17 paired pilot)

On the paired gaming PC, the exact Home `.17` build-only companion from [run 51657264287](https://github.com/fabjoncela/Cs-script/actions/runs/51657264287), source `e1b31205b7c4f3648d8d0b21d524a42f2368a692`, passed independent GitHub proof. The first install created only the verified companion and its Start-menu shortcut; after separate local owner approval the exact current controller and same pair were bound with schema 5. The actual Start-menu window opened. A fresh read-only acceptance check verified the installed companion/shortcut, all ten named bound actions, unchanged pair-file and normal sign-in task identity, and the restarted `.17` Agent online and ready (build `1f3f136b6a6b`). The existing task remains enabled and running. The companion was installed from approved build-only proof; no separate public companion release or broad rollout is implied. The existing legacy Starter is not proof of managed Starter activation, and the new controls were not all executed against the live PC. See [maintenance and follow-up](CAFE-MAINTENANCE.md#future-cafe-control-center).

The separate [status-only Home-family Center candidate](../launcher/control-center/STATUS-ONLY-CANDIDATE.md) is a build-only source increment; it composes the reviewed UI into an exact distinct subject with no operational callbacks, leaves Home version status Unknown before independent admission, and preserves the canonical .19. The official Home-family workflow has a default-off isolated candidate job with no publication/continuation. Native host/policy, independent genuine proof and separately authorized attended Switch/rollback remain required; no live status or installation claim.

The next exact [status-only selected companion host plan](../launcher/control-center/native/INSTALLED-PROOF-BUILD-PLAN.md#distinct-status-only-selected-companion-host-source-only) extends only the owner-gated build-only proof route: it binds the reviewed new subject to its future real isolated hosted artifact, exact immutable Home runtime and retained Controller, and requires its exact selected shortcut plus separate old .19 rollback proof. The distinct generated command is read-only; no actual artifact or admission policy exists from this source work, and installed/UI authority remains unchanged.

Before any admission, audit of the genuinely verified build-only status-only host run 52345571953 found a 20/21-resource native pathname fence mismatch (fixed-bundle proof had not exercised that fence). The old artifact is not eligible for UI/live acceptance. A separate fixed 21-row capability preserves the older 20-row entry and passes disposable actual Windows count and tamper/refusal tests. A fresh exact corrected host build and attestation remain mandatory; no owner operation occurred.

The corrected verified status-only Center host run 52347880785 passed actual independent proof and reflection-only 21-row corrected-call inspection, not a live trial. The separate [status-only holder review](../launcher/control-center/STATUS-ONLY-HOLDER.md) pins and verifies the real external companion/host/manifest/plan proofs, displays only independently observed installed versions and Unknown live health on a bounded read-only native check. Actual disposable genuine-proof form and tamper refusal passed, no owner native check. Holder own attestation and separately attended admission/shortcut must preserve the canonical selected shortcut and .19 rollback; no installed change.

The separately attested read-only holder run 52353135669 is genuine; [attended separate holder admission/rollback review](../launcher/control-center/STATUS-ONLY-ADMISSION.md) verifies five exact subjects, stages only the new holder digest slot and distinct verified shortcut under existing local idle/scope fences, and removes only that original link by native identity on attended rollback. Actual disposable real-artifact/COM stage and rollback passed; canonical .19 Switch/rollback and actual paired status observation remain separately authorized, not performed. The first visible attended shell safely deferred before consent at the unavailable controller SHA command; a second diagnostic also deferred, no live changes. A process-only fixed-system WinPS 5.1 module bootstrap is reviewed separately to restore genuine standard SHA/Authenticode/JSON command resolution; no machine-wide module-path change or weakened verification. The real owner bootstrapped preflight and separate holder staging passed with exact .19/paired scope unchanged; canonical Switch deferred before native consent on existing activity-lock sharing. Dedicated exact-pair Switch review takes native consent before a bounded 2.5s sharing-only activity acquisition, then fresh eligibility, desktop and existing canonical install gate; no forced Agent exit, operation replay or new authority. The corrected actual attended Switch then selected exact .28.3, retained old .19 and original staged holder, and the protected pair/runtime/task snapshot remained unchanged. The genuine holder was observed in the stale state, then unavailable; no current fresh native receipt was retained. Separate last-verified UX candidate preserves only the last exact accepted timestamp/versions in-window with explicit stale history and closed failure categories, while live health/Starter/controls stay Unknown/disabled. Existing holder admission and immutable digest stay unchanged; new candidate needs independent attestation and owner admission. Last-verified build run 52371901993 now produced actual independently verified new holder/proof; separate source-only admission preserves the current .28.3 canonical and prior holder, creates only a new digest slot, proof and Last verified status shortcut, and can remove only that original new link. Actual disposable two-holder proof/COM/rollback passed; no new installed change. Subsequently the exact new Last verified status shortcut was genuinely staged on the paired owner PC with native identity and closed slots verified; the prior holder, canonical selection, .19 rollback and protected pair/runtime/task snapshot stayed unchanged. The first actual new holder screenshot showed the native proof did not complete successfully, all versions Unknown and no accepted timestamp. No further native observation was launched. The previous holder discarded the native host's already-closed rejection category, so the exact cause of this failed capture is not established. The status-only successor generator now reviews a bounded sharing-violation-only existing activity-lock acquisition (2.5 s / 125 ms), because normal Agent polling can contend with that final fence; prior exact proof, final installed scope and desktop checks remain unchanged. Disposable real lock release, timeout and unsafe/missing-lock refusal are separate fixture evidence. An opt-in source-only holder diagnostic variant preserves the exact prior generator subjects and renders only the native host's closed gate category or fixed exit class, never raw output. It is not admitted and its proof pins still target the existing reviewed host; a corrected new host and independently verified holder/admission would need separate review. No replacement, re-run or operational authority was performed.

### December 24 current verified / review-only checkpoint

- **Regular Internet Cafe Core:** immutable public [Runtime 2026.12.24.8](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.24.8) and [Setup 2026.12.24.8](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.24.8) are published, with verified hosted normal first setup and genuine stable-entry maintenance/update/rollback evidence. The exact corrected public .8 entry passed hosted run 51668862911 for original .6 enrollment, background No/Yes and rollback. Later [PR302](https://github.com/fabjoncela/Cs-script/pull/302) is source-only for separate regular Core .5/.6 repair/restore companion; see [repair handoff](../launcher/managed/CORE-24.8-REPAIR-HANDOFF.md). All four fixed repair/restore companion build proofs were independently verified. The genuine wrapper smoke source merged PR305 (30608192); hosted smoke run 51672230676 is pending at this checkpoint. Owner-reviewed distribution/selection is still separate; public .8 assets unchanged. Original enrollment, not current runtime version, determines eligible repair. No Home components in regular Core.
- **Managed Home:** published immutable [Home runtime .18](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.24.18) is the paired-PC selected running Agent observed matching retained .18 payload and fresh Ready/Online status. Its working .17 native controller is separately versioned. [Home .19 candidate](https://github.com/fabjoncela/Cs-script/actions/runs/51666517423) remains a build-only preview; no public .19 or .20 Home runtime release at this checkpoint. New .20 manual controller/runtime compatibility is held pending exact companion slot binding source review and independent prequalification; do not confuse scope with #9 auto-controller updates or publish/activate based on a build-only proof.
- **Independent Control Center preview:** canonical .19 companion passed actual hosted standalone [Switch/rollback 51670780800](https://github.com/fabjoncela/Cs-script/actions/runs/51670780800) and [Core status 51670142072](https://github.com/fabjoncela/Cs-script/actions/runs/51670142072). Hosted standalone Switch does not create a paired owner/controller binding. The owner separately approved and completed local .19 standalone Switch at 22:39 local: the exact new Start-menu digest slot selected; old canonical .17, all five .18 runtime files, pairing, exact route/task XML, existing native controller and protected binding stayed unchanged; no pending recovery. Actual new UI painting was not observed. Tray/Settings still use older existing integration, and same-scope binding to the selected .19 slot remains deferred until reviewed compatible controller binding + .20 integration. Preserve exact previously proven .17 slot and task/Agent. Do not infer active Home/Starter from companion GUI status or registration. Trusted Home/Starter status producer, automatic companion refresh and #9 automatic controller selection are separate future reviewed work, not active. Controller replacement is manually reviewed with saved maintenance consent, exact pending recovery, and fresh check-in; confirmed postcommit downgrade is not the pending rollback path.
- **Starter/first Home enrollment:** historical Starter retirement safeguards and owner-bound Desktop-to-tray handoff are merged source-only ([PR288](https://github.com/fabjoncela/Cs-script/pull/288)); bounded first-use diagnostic source merged [PR299](https://github.com/fabjoncela/Cs-script/pull/299). Current .18 Settings pilot preparation reported generic failure before coordinates input, no Starter enabled and no root cause verified; do not retry or bypass exact Boot authority. Future production Enable should discover only the independently verified immutable Starter release and use the existing owner/pair + one local consent, no paste-a-key, second pairing or ProDesk passphrase; advanced build-only pilot coordinates remain distinct. This is not live and does not enable phone Start Agent. PR297's typed optional first-switch consent fix and PR300's closed [Home first-enrollment build-only archive](../launcher/managed/HOME-FIRST-ENROLLMENT-BUILD.md) are source-only review; no activation authorization, public Home setup or install by those merges. Exact independent proof and genuine disposable standard-user paired setup/rollback still required.
- **Startup performance:** [Managed Home .18 read-only checkpoint](../launcher/managed/HOME-18-STARTUP-CHECKPOINT.md) records current fresh Agent, previous native dispatch stage values and an optional first-paint/profile-freshness measurement plan. There is no measured actual .18 UI first-paint or wall-clock startup yet. Keep proof/security before dispatch, pending edits safe and future pure-read worker optimization separate from release/maintenance changes.

All component families remain distinct. Public Web Runner is not changed by these source/test activities. Preserve ASCII Cafe spelling.

### December 25 current verified status

This historical snapshot superseded the December 24 checkpoint at the time; see the [December 26 current checkpoint](VERIFIED-RELEASE-STATUS-2026-12-26.md) for later actual releases and paired acceptance. Distribution versions are independent; the [generated component table](../README.md#latest-component-versions) still describes release/build evidence, not installations.

- **Regular Internet Cafe Core:** public immutable runtime and setup 2026.12.24.8 remain the latest verified releases at this checkpoint; .24.2 is historical. A clean standard-user setup, existing enrollment update and rollback were tested on hosted Windows. More recent Core repair and Activity acceptance used the actual disposable standard-user callback, with no Home state or controls created ([acceptance details](../launcher/control-center/ACTIVITY-REVIEW.md#genuine-hosted-core-acceptance-2026-12-25)). No fleet migration is claimed.
- **Managed Home:** the public immutable [runtime .24.18](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.24.18) is retained and was observed running with a fresh Ready/Online paired check-in. The independently verified [controller .24.20](https://github.com/fabjoncela/Cs-script/actions/runs/51674327369) was locally installed on one paired pilot after a genuine normal tray Quit and approved exact maintenance transaction; ControllerConfirmedHealthy, one controller and unchanged pairing/sign-in route were confirmed. The prior runtime was retained. This controller is still a build-only distribution; no public .24.19/.24.20 Home runtime or controller release is implied. Automatic controller discovery/selection is not live; normal Agent runtime auto-update uses the existing separate verified route. Controller health or controller restore is not proof of runtime rollback.
- **Control Center:** .24.19 standalone Start-menu selection remains the local preview from the previous checkpoint. The old canonical companion and existing binding were preserved. The .24.20 controller upgrade enables the reviewed same-scope binding path, but rebinding the selected .24.19 companion still requires the parked agent and local owner confirmation; it was not completed at this checkpoint. Do not infer that the tray or Cafe Settings uses the new preview or that the independent .20 companion was published. Starter activation, independent automatic companion/controller updates and private-dashboard controls remain separate.
- **Update Managed Cafe:** [PR #333](https://github.com/fabjoncela/Cs-script/pull/333), hosted [syntax validation](https://github.com/fabjoncela/Cs-script/actions/runs/51784902534) and [managed fixtures](https://github.com/fabjoncela/Cs-script/actions/runs/51784902557), execute the actual Settings callback in the retained Home desktop bridge. Yes signals exactly once and requests closure; No, CS2 busy, missing listener or mixed Home/Core bridge refuse without closing or signaling. The installed .18 launcher callback and verified .20 controller manual-update functions match the tested source; no actual manual update click or new publication is claimed. Core retains its separate one-cycle foreground recheck.
- **Cross-mode compatibility:** native mode-capability tests reject switching an enrolled Core into Home without an approved package, guard Home settings against missing proof, and retain ordinary legacy mode selection where allowed. Core's first enrollment rejects Home state and HomePC mode; held Core runtime cannot include an Agent. Home startup, manual discovery, Starter and recovery require separately verified Home family, owner/pair and exact local gates. Web Runner retains its independent fixed-ticket/action and release route (Latest 0.7.15); no Home receiver, pairing or updater is introduced. The prior portable-path audit and these source/fixture results are not universal real-device acceptance. The new Starter's one-confirmation activation and auto-update still need separately verified paired acceptance.

## Managed graphics helper retention

The verified Core/Home launcher pins the graphics helper Git blob and the
immutable source commit containing that exact helper. Its per-user cache is
digest-scoped (`graphics-module-<Git blob SHA>.ps1`); the old shared public Web
Runner warmup cache can seed a scope only when its held bytes match the exact
pin. A retained runtime never fetches its helper from mutable main. A cold
scope uses the fixed immutable source, existing bounded HTTPS reader, exact
pin, syntax validation and atomic replacement. At managed action execution
the helper is read under a shared-read-only file lease and parsed from the
exact verified bytes, rather than executing a later pathname selection.
Current public Web Runner updater, legacy warmup path/literal and portable
action dispatch are not changed. Old immutable releases cannot retroactively
receive this correction; their old helper may still need the exact shared
cache. Native historical/current isolated fixture covers parallel scopes and
same-digest acquisition, offline rollback, owner mismatch, tamper refusal and
exact immutable repair without sending real commands or network requests.
The default-off, owner-only paired Core promotion requires an explicit canonical
approval row SHA-256 at dispatch, rechecked inside the genuine protected reviewer
job. Paired uploads target the exact newly created release ID with closed names,
no redirects, and incremental inventory checks; both tag sources and Latest
are rechecked. Separate operational authorization and protected admission remain
required; source tests alone do not enable the route.

**Installed-only Control Center proof candidate (source review):** Home27.1/Controller26.6 was independently observed after the approved runtime update. The separate fixed [installed-only native capture review](../launcher/control-center/native/INSTALLED271-NATIVE-CAPTURE-REVIEW.md) uses the existing controller status proof route and does not open the lifetime handoff lock, change enrollment, or grant operations. Exact receipt versions may only populate a future separately attested installed-only display; live lease, health, Starter and controls remain Unknown/disabled. The operational preflight and existing deployed UI stay unchanged. No compiled native artifact or UI admission yet.

### Control Center installed-only compatibility checkpoint
The Home 27.4 / retained Controller 26.6 independently attested native status
returned generic HomeStatusUnavailable; the paired Agent itself remained Ready.
A distinct active-selection proof review now keeps that native result Unknown,
validates exact current owner/pair/route/sealed selection and retained immutable
runtime/Controller proof separately, and never grants live health or controls.
Qualify current and previous exact retained Controller artifacts against current
and previous immutable Home releases before claiming installed-version
compatibility. Ordinary runtime features must not require a Controller rebuild.
The earlier six-pair hosted matrix covered Home 27.1, 27.3 and 27.4.
The next matrix targets immutable Home 28.2 and its closest prior 27.4
against both retained Controllers; no repeated older-runtime pairs.
Hosted matrix proof/ABI/projection is not actual paired owner acceptance. See
launcher/control-center/native/INSTALLED-PROOF-BUILD-PLAN.md and the
[exact Home 27.4 owner admission review](../launcher/control-center/native/INSTALLED274-OWNER-ADMISSION-REVIEW.md).
That review records the exact build-only candidate and its consumed, separately authorized one-time installed-only observation: Cafe/Agent 27.4 and retained Controller 26.6 verified, live health Unknown and controls disabled. It is not new invocation authority or production UI admission.
The installed-proof Windows source fixture compiles the actual native path
fence and checks that a held module rejects competing write/delete and ancestor
rename, then permits rename after release. It runs only in a disposable temp
tree; hosted CI still needs to run on the exact reviewed source.
Actual local Center admission and standalone uninstall remain separately gated.


### Core 28.2 manual hosted pilot review
The exact retained Core 28.2 runtime and setup from source b32b7c1b
and build run 52308715080 are independently verified build-only candidates.
The manual pilot accepts only the first genuine owner attempt, checks their
lightweight candidate tag and exact outer/inner hashes, and uses the
immutable Core 27.3 prior pair. The prior runtime annotation is pinned to
the exact one-hop commit and Setup uses the exact direct tag. Setup, Update
and Rollback receipts must agree; hosted evidence and protected promotion
remain separate. No routine release plan change, publication, or install
on an actual Cafe PC is implied.


The first genuine 28.2 manual pilot completed Setup and Update but its
Rollback fixture still expected the historical automatic reopen after a
child process was dispatched and failed its window-lock acquisition.
The retained immutable 27.3 entry deliberately forbids that reopen. The
corrected review requires the actual parent dispatch witness, preserved
previous selection and high-water floor, no automatic window reopen, and
a distinct new desktop lease and invocation that opens the exact prior
verified window without retrying the failed candidate. The existing
known-pre-dispatch fallback tests remain unchanged. New genuine hosted
acceptance is required; failing first-run evidence does not authorize
release publication.


The second hosted run 52313452614 reached the actual dispatched-failure
retention phase and exited its standard-user child successfully. The
supervisor still expected the historical receipt, and its bounded log
grammar rejected the new semicolon. The corrected closed receipt now
uses an allowed comma and the exact manual 28.2 supervisor branch;
the dedicated source fixture verifies Setup, Update, and both Rollback
receipt labels against the actual producers and log grammar. Neither
failed run constitutes publication authority.

### Core 27.3 fixed repair companion attended smoke (review only)
The independently verified build-only Repair and Restore companions for the
exact original Core 26.10 enrollment remain separate from the published
runtime and setup. The owner-only first-attempt hosted smoke checks the exact
retained build 52188935182, both closed three-file companion artifacts and both
immutable Core release pairs. A separate disposable standard-user observer
verifies the CMD and embedded native helper proof, real default-No decline,
explicit Yes and Restore, unchanged retained runtime/shortcut, and the actual
existing shortcut window. Historical smoke routes stay unchanged. This is a
source review until the actual hosted run succeeds; it is not distribution,
owner PC installation, or publication authority.
Actual disposable run 52335311806 passed immutable artifact/setup proofs,
initial shortcut/window and exact No decline, then the immutable companion
returned RecoveryRequired after Yes; Restore was not attempted. Cause is
unresolved. The current operator's separate optional in-memory recovery
diagnostic reports a closed stage/category and all-three-locks held journal
presence and Old/New/Mixed/Unknown entry-closure observation only; it never
prints raw exceptions, paths, receipts, hashes or owner details and changes
no recovery authority or result. It does not apply to the retained companion
or admit a new release.
A separate fixed original26.10-to-current28.2 build-only source review
reuses the exact historical wrapper/native fence while pinning immutable
current setup/proofs and the reviewed diagnostic operator. It never reruns
the failed 27.3 companion. Actual independently attested candidate proof,
separate disposable attended acceptance, and protected distribution remain
required. See launcher/managed/CORE-28.2-REPAIR-HANDOFF.md.

Standalone Center removal review now qualifies real disposable COM launch
metadata under native held read and full ancestor leases, exact same-byte
replacement refusal at the read-to-delete gap, and one native original link
deletion while shared base/slot bytes remain unchanged. No live Installed
Apps registration or removal; the helper remains disarmed pending genuine
owner/selection authority and separately approved registration.

### Core 28.4 inline FC exact retained review (source only)
Core 28.3 top-level splash build remains unpublished after actual candidate
window was not observed; its manual review draft is parked. The distinct
Core 28.4 inline logo build source b06dada5f4ddfb99d2c0775122f2371801d10ba8,
owner run 52369275326, retained artifacts 18081032503 and 18082300734 have
independently verified proof. A separate Manual284Review mode pins all exact
artifacts and the immutable Core 28.2 prior pair at b32b7c1bc2d9e2c480c648de003afd355829b31d.
It cannot admit the failed 28.3 build, routine mode or comparator mode.
Actual inline startup measurement must pass before owner-approved manual
Setup, Update and Rollback dispatch; the receipt remains explicitly
non-authorizing. Publication requires separate protected owner approval.
No runtime or installed state is changed by this source review.

### Core created-draft inventory propagation (source review only)
The exact protected Core 28.4 Both run 52373421643 verified both retained
artifacts, then stopped immediately after creating empty runtime draft
501397099; its fresh inventory did not match the expected ID. No asset
was uploaded and no release was published. The initial created-draft check
now allows at most four read-only inventory observations (three two-second
waits), and only if a successful well-formed list omits the exact target
while a direct read by the newly returned ID proves the pristine draft.
Wrong or duplicate IDs, malformed or failed reads, changed/nonempty drafts
and persistent absence still fail closed; the full matching inventory and
existing tag resolution remain mandatory before the first write. No retry
of draft creation, upload or publication, no automatic cleanup. A failed
existing draft requires separate exact owner-authorized cleanup and the
existing protected promotion approval; source fixtures are not publication.

## Core 24.2 exact companion enrollment checkpoint

Core portable Settings opens the managed enrollment handoff, never an installer. A separately authenticated Core 2026.12.24.2 companion is the no-paste first-enrollment route; it reuses exact GitHub proofs and a single setup confirmation. The .24.2 companion passed the disposable Windows No/Yes test and [immutable promotion](https://github.com/fabjoncela/Cs-script/actions/runs/51646621944); neither result enrolls existing physical PCs. Protected promotion may resume only the exact complete draft by release ID with all original approval and proof checks repeated; see [the companion release guide](../launcher/managed/CORE-ENROLLMENT-COMPANION-RELEASE.md).

### Runner 0.7.18 exact candidate evidence (review-only)

The fixed numeric
retained build/job/artifact acquisition and independent real proof readback
are documented in [native Runner publisher review](../web-runner/retained-publisher/NATIVE-PUBLISHER-REVIEW.md#exact-original-0718-candidate-read-only-acquisition).
Actual three-subject verification passed December 28; candidate evidence
does not authorize release. A separate actual authenticated REST read
confirmed typed `can_admins_bypass` is available; fixed native read-only
provider observation now rejects missing/true/untyped values and
checks exact bot run title/owner review/current main/branch policies.
Actual protected workflow, independently admitted release orchestrator
and real owner review still remain separate.
The current immutable Latest remains 0.7.17; no publication or readiness
flag changed.

### Runner exact retained hosted route (review source, default off)

The
[separate dispatcher and protected proof/transaction workflow](../web-runner/retained-publisher/HOSTED-PROTECTED-ROUTE.md)
uses an owner-only narrow Actions-write dispatch to the exact main bot run,
real separate reviewer/no-bypass environment, and a distinct Administration/
Actions-read policy credential. The held exact original 0.7.18 archive and
three independent proofs passed read-only acquisition; no publication,
credential activation, Latest switch, installed update or readiness flip is
claimed. Existing 0.7.17 remains admitted until separate native acceptance.

### Runner 0.7.18 post-publication acceptance route (source-only)

The fixed
[owner-dispatched disposable acceptance](../web-runner/RELEASE-0.7.18-REVIEW.md#exact-owner-dispatched-post-publication-acceptance-fixture)
requires actual new immutable public release numeric ID, independently
verified receipt SHA, exact retained archive/proofs and the same exclusive
Runner sequence. It reuses the native #511 actual .17-to-.18 and owned/
foreign/partial/tampered registration acceptance, excludes user PC and
backend writes, and cannot run before actual publication. PR tests only
parse/test source and synthetic metadata/refusal; actual acceptance
and separate backend accepted-version change remain distinct.

### Managed release fixture acceleration (review source)

Home 28.4 and 28.5
spent 209s and 213s respectively in one sequential disposable fixture step;
the actual runtime build was only 8s and 7s. The reviewed workflow now runs
three independent Windows fixture families plus the existing Core-only family
in parallel, retaining every prior command and selection condition. A strict
historical `fixtures` aggregate requires all selected shards to succeed;
`candidate` and Center build-only still wait for it. Exact tagged source,
attestation, retained artifact, protected promotion, and downstream pilot
checks are unchanged. The existing Core plan, README build inventory and selected status-only proof readers distinguish exact historical evidence from the closed new shard/aggregate layout; partial, failed or extra shards refuse. No cache, skipped verification, candidate overlap or
new release is introduced. Actual hosted wall-clock improvement requires
measurement on this reviewed workflow.

<a id="managed-protected-promotion-acceleration-review-source"></a>
### Managed protected-promotion acceleration and serial attestation reliability

The earlier parallel read route accelerated independent retained-run, artifact,
jobs and inventory GETs and attempted concurrent cryptographic subject
checks. Home restored its complete proven serial route after the protected
Home29.2 run 52415110380 refused before producing any draft. The independent
[Home native proof diagnostic evidence](../launcher/managed/HOME-EXACT-PROMOTION.md#native-proof-exit-code-follow-up-review-source-only)
now establishes a real native ZIP verification nonzero exit under parallel
validation, not merely a PowerShell stderr presentation issue.

The narrow source correction serializes Core's exact direct cryptographic
proof calls (runtime manifest then ZIP, Setup's one subject). Core keeps its
already proven independent metadata batch concurrent. Home's existing serial
route, held files, exact hash/size verification, exact pinned signer/source
arguments, immediate native nonzero refusal, all-success-before-write,
fresh policy/destination/Latest guards and immutable draft upload/readback
ordering are unchanged. No error suppression, retry, relaxed verification,
production release, installation or pairing change is introduced.

The actual Core proof-loop native fixture tests the same 22 arguments against
real held read-only synthetic files, verifies strict manifest-before-ZIP order
and single Setup proof, and demonstrates either subject's nonzero exit stops
before the mutation fence. Existing Core/Home publisher and paired workflow
fixtures still apply. Hosted source CI and actual protected publication
are separate gates.

### Control Center historical proof acquisition acceleration (review source)

The [exact history preparation](../launcher/control-center/INDEPENDENT-PROMOTION-REVIEW.md#parallel-read-only-acquisition-source-review-only)
uses three disjoint, concurrent read-only archive workers with a closed
all-success join before existing independent verifier/root and proof checks.
No protected review or downstream build, cryptographic, enrollment, or
publication gate is removed. Hosted timing and acceptance remain separate.

### Runner protected-inventory acceleration (review source)

The existing
[exact retained publisher](../web-runner/retained-publisher/HOSTED-PROTECTED-ROUTE.md#bounded-read-only-release-inventory-acceleration-review-source)
reads independent numbered metadata pages in bounded groups of four, drains
and validates every request, and checks closing first-page identity. The
complete fresh inventory, proof, genuine reviewer, numeric release mutation
ordering and no-retry fences remain. This source/local fixture work neither
arms nor publishes Runner 0.7.18; actual hosted publication timing is unknown.

### Exact Core 29.1 native FC comparator admission (review only)

The separate
owner-dispatched independent startup comparator admits only the verified
Core 29.1 build `52410265135` from `1e6552b007500252e623d8bafd2402e7745ea643`
against the exact immutable Core 28.4 public Setup/runtime pair. It checks the
closed nine-job build inventory, exact retained receipts, public baseline pins
and existing native proof/Setup gates. All three actual launches per version
must settle with fresh Backend and ownerless main windows; candidate requires
at least one bounded exact same-PID pre-main native FC observation. Missing
or ambiguous evidence cannot establish successful splash acceptance. The
receipt is review-only, not routine publication, installed state or paired
acceptance. Historical 28.2/28.3/28.4 comparison lanes remain unchanged.

### Exact published Core 29.1 Update and Rollback review (source only)

The already-published immutable regular Core 29.1 setup and runtime pair
(501650027 and 501649329) passed its actual disposable Setup/splash review
([52412889357](https://github.com/fabjoncela/Cs-script/actions/runs/52412889357))
before promotion. Core 28.4's original Setup/Update/Rollback run
([52372778476](https://github.com/fabjoncela/Cs-script/actions/runs/52372778476))
passed all three, but those lanes do not establish an exact 28.4 to 29.1
Update/Rollback. The older prepublication manual pilot explicitly refuses
an already-published candidate; do not weaken that rule.

The separately named [published 29.1 acceptance workflow](../.github/workflows/cafe-core-published-291-acceptance.yml)
has no release or install authority outside its disposable GitHub-hosted
standard-user matrix. It requires explicit owner dispatch on reviewed main,
first-attempt only, independently rechecks the original verified Core 29.1
build/receipt and both exact prior/candidate published immutable release pairs
by tag, numeric release/asset identities, size and digest, downloads only the
ten fixed public leaves, and reuses the existing native supervised
Update/Rollback fixture and held independently verified prior-entry rollback
projection. The [read-only preparation](../tools/cafe_core_published_291_acceptance.py),
[metadata refusals](../tools/test_cafe_core_published_291_acceptance.py) and
[pure native gate test](../tools/Test-CafePublished291Gate.ps1) do not execute
installation. The review writes no routine promotion receipt or release,
does not enroll or affect any gaming PC, and leaves the historical pilot and
publication routes unchanged. The exact original artifact must still be
available; expiry/changed identity fails closed. This is a source review,
not a claim that the additional hosted Update/Rollback lanes have passed.

The first genuine owner-dispatched run
([52927127019](https://github.com/fabjoncela/Cs-script/actions/runs/52927127019))
passed preparation, both prior installations/actual windows and both next
setup attestations; both two-version trials then failed before any recorded
candidate stage or selection. The previous fixture unconditionally creates a
new stage, while the actual 28.4 background-capable desktop can already stage
the now-public 29.1 release during its initial window. This is a reproduced
collision in the existing stage helper and a strong explanation for the
observed failure, not a proven hosted exception (the original catch omitted
that detail). The narrow hosted correction only reuses an existing exact
candidate after the retained independent proof, closed materialization, and
all four held byte digests/lengths match the independently verified public
inputs. Unknown or mismatched candidates fail closed; nothing is overwritten
or deleted. Bounded phase milestones distinguish runtime proof, existing
candidate reopening, and entry trial. The first run remains failed; a
distinct owner dispatch is required after review. No production code changed.

### Managed tagged-build gate correction (review source)

The first tagged Home
29.1 build (run 52410265261) passed the strict fixture aggregate, but Actions'
implicit transitive success check skipped `candidate` because the Core-only
shard was intentionally skipped. The selected fixture inventory is unchanged.
All affected downstream conditions explicitly require a non-cancelled run
and successful direct aggregate/candidate result alongside every original
lane predicate. This does not admit the prior candidate-less run or change
protected promotion; a new tagged build must prove actual candidate evidence.

### Runner fixed pre-POST source-change recovery (review source)

The original
owner dispatcher run 52411996350 refused because reviewed main moved while it
queued, before its sole POST; no publisher or target mutation occurred. Both
enable flags were disarmed. A separate exact one-time owner recovery input
requires that one authenticated failed run, closed job/step and original
source/log digest, exactly two dispatcher histories, absent target and zero
publisher history, unchanged candidate receipt/source and genuine existing
protected policy. No generic failed/uncertain replay, protected bypass or
publication is introduced. See the protected route review for exact evidence.

### Runner exact empty-draft continuation (review source, still disarmed)

The
reviewed pre-POST recovery dispatcher 52413777578 succeeded; its genuinely
owner-approved bot publisher 52413818344 then refused an ambiguous inventory
at the exact historical native source line after creating the original-source
tag and pristine draft 501645908 (zero assets). No public .18 exists and .17
remains immutable Latest. The explicit one-time continuation references only
that failed child, exact prior/second dispatcher and child run, job, source,
log and approval evidence, unchanged retained receipt and candidate lineage,
exact current main and target tag. Contents-read dispatcher treats fixed
private-draft visibility as incomplete evidence, never authority; the new
protected child must independently positively admit the exact existing pristine
numeric draft before first upload and receive a fresh genuine owner review.
No deletion, recreation, generic replay, alternate credential, or automatic
publication is introduced. Both production enable flags remain off until
separate reviewed approval. See the [exact protected continuation review](../web-runner/retained-publisher/HOSTED-PROTECTED-ROUTE.md#exact-empty-draft-continuation-after-observed-protected-refusal-review-source) for exact scope.

### Exact published portable 26.10 standalone acceptance (source review)

The [separate owner-dispatched hosted acceptance workflow](../.github/workflows/cafe-portable-published-2610-acceptance.yml) pins the actual immutable backend release 2026.12.26.10, launcher SHA-256 `bbb3124d24618a62e2a39a9e8c1c3aa133df0081c99348495312f7e0b8d98f37`, 980595 bytes. The [disposable standard-user fixture](../launcher/managed/hosted-core-routine/Test-CafeHostedPortable2610.ps1) reuses the hosted Core supervisor and real WinForms window witness pattern but launches the ordinary exact portable BAT, not the managed entry or test-mode payload. It requires the observed exact owner, PowerShell child of the actual CMD, visible dashboard and exact version label, normal close/exit, unchanged launcher bytes and absent Managed/Home state. No game, account login, update confirmation, pairing, enrollment or publication is authorized. PR checks parse source only; real hosted acceptance requires separate owner dispatch on reviewed main. The public artifact digest was independently observed; this source does not establish an actual window or paired Home redirect.
