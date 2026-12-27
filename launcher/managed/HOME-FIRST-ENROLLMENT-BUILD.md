# Home first-enrollment build-only operator

This separate workflow is a **build and evidence candidate only**, not a public
installer, production tag, consent grant or update feed. The earlier Home
setup review archive remains separate, as do Internet Cafe Core setup and
Web Runner.

The manually dispatched `cafe-home-first-enrollment-build.yml` accepts only
reviewed main. Its source is the exact workflow checkout. Supply the intended
immutable Home runtime version/source and minimum version plus exact
manifest, ZIP, runtime proof, controller EXE and controller proof SHA-256
values from **independent review**, never values supplied by a downloaded
archive. The controller and runtime must ultimately meet the existing
first-switch operator's shared approved version/source policy. Setup source
and runtime source are deliberately separate.

The archive contains the fixed repository-relative first-switch operator and
closed Home source dependency inventory, not the runtime, controller image,
verifier, trust root, keys, account state or pairing data. Canonical
`home-enrollment.json` binds the plan, exact bytes and hash of each leaf, and
`activationAuthorized:false`. The entire archive is attested under a
distinct workflow and exact source/signer digests. The verification API must
receive the independently approved plan, archive/proof digests, separately
provisioned and pinned Windows-signed GitHub CLI + trusted root. It never
imports or extracts archive members. The workflow independently verifies its
own build output only; the resulting evidence honestly leaves runtime/
controller independent verification and disposable activation false. It has
no release publication or activation capability.

## Remaining activation gate (future review)

1. An independently authenticated Home-specific bootstrap, not this
   downloaded archive, must supply the verifier/root and exact plan. The
   bootstrap must hold verified archive, proof, and all approved input
   handles through review, then provide a private exact source closure for
   the existing first-switch operator. It must not run setup from a
   downloaded ZIP merely because the manifest checks its own hashes.
2. Independently verify genuine immutable Home runtime and matching
   controller proof under their existing separate workflow/tag policies;
   inspect current paired standard-user owner, exact task action, current
   pairing and idle desktop. Keep Core and Web Runner unrelated.
3. One local default-No consent explains official copy/startup, rollback,
   and optional automatic updates. No ProDesk or signing passphrase.
   Existing legacy agent may still require one local Quit, because its
   old implementation cannot prove safe remote shutdown. A missing
   approved owner or task prohibits the first switch.
4. Use the existing verified first-switch transaction. Prove a bounded
   real no-job paired candidate and commit receipt before altering startup.
   Request one exact normal task start and verify persistent fresh check-in,
   official desktop route and pairing invariance. On failure restore the
   independently proven original route, no arbitrary kill or fallback.
5. Exercise genuine attested disposable standard-user setup and rollback,
   interruptions before/after route switch, wrong proof/source/root, user
   decline, stale task, concurrent launch, reboot/sign-in, and actual
   persistent no-job fresh check-in. No real personal credentials in this
   trial. Only after that and explicit separate approval can a distinct
   frozen setup family be considered for publication and connecting
   Home Settings. Until then no UI button/download or automatic activation.

## Delivery and verification (until an authorized Home bootstrap exists)

There is no installable Home first-enrollment download yet. Build proof alone
cannot introduce the first independent trust anchor. Do not use the regular
Core companion or a build-only Home ZIP as a replacement, and do not run an
entry advertised by a mutable BAT, ZIP or self-described hash.

For an existing paired Home PC, a future project-owner-approved delivery
must provide the independently authenticated Home-specific bootstrap in a
trusted project channel (for example a separately approved immutable release
and independently communicated exact bootstrap SHA-256). The bootstrap must
already know or independently acquire the approved verifier/root and exact
Home setup artifact/plan pins; it cannot rely on the installer to vouch for
itself. It must not ask the Windows user to paste artifact coordinates.

Until then a reviewer with independently sourced exact inputs may run the
read-only `Show-CafeHomeFirstEnrollmentReview.ps1` from independently reviewed
source, using the same ten named inputs as `Test-CafeHomeFirstEnrollmentBuildProof`.
Add `-ShowWindow` only in an attended desktop session. No input boxes, downloads,
activation or local setup are performed. It distinguishes:

- **Build proof verified, not installable:** existing Cafe is unchanged; wait
  for the separately authorized Home installer.
- **Verification failed:** do not run files from the download; obtain a new
  independently verified delivery from the project owner.

The eventual installer needs a distinct approved/released setup identity and
an independently accepted activation policy, not an alteration of
`activationAuthorized:false` in the existing build. After validating the
existing genuine pairing, owner, legacy startup route and idle state, it should
ask a single default-No question: “Set up the official managed Cafe and Home
Agent for this Windows account? Your existing pairing is preserved. If the
switch fails, the previous working route is restored.” Closing the dialog or
choosing No must make no changes. Automatic updates must be stated explicitly
in the approved choice. Older agents without authenticated graceful quit
support may still require a local tray Quit before switching. A successful
screen should follow only a verified persistent check-in and shortcut, not
merely an installer start or staging message.

Do not connect Home Settings to a build-only verification window as if it
were the finished switch. No new public asset, live owner approval, first
switch or startup change is authorized by this review.

## Independent delivery review (still no activation)

From an independently authenticated reviewer checkout, the build proof API
accepts the optional set `-RuntimeDirectory`, `-ControllerPath` and
`-ControllerProofPath` together. It checks the closed source syntax and direct
repository-relative module dependencies, validates the strict runtime version
floor, holds all five exact separately pinned runtime/controller files, and
uses the existing immutable published Home runtime and matching tagged
controller provenance policies. It returns
`HomeFirstEnrollmentDeliveryProofVerifiedNotAuthorized` only when both checks
succeed. It never imports anything from the archive, extracts or executes the
operator, provisions local trust, enables a route, requests consent, or installs.
The production authenticated delivery identity, one default-No local consent,
genuine persistent check-in and rollback tests remain separate required gates;
a build/review receipt cannot authorize them.

Historical equal-version build-only plans can still be inspected, but cannot
pass the distinct delivery gate; new builds must use an independently approved
minimum strictly below the candidate runtime, matching the existing runtime
proof contract. Run 51783759948 used equal .24.20 values, so it remains a
historical review, not a valid full-delivery candidate.

## Review-only companion and single-consent contract

`New-CafeHomeFirstEnrollmentReviewCompanion.ps1` builds only
`Review-Managed-Home.cmd` from an independently authenticated clean reviewer
checkout and separately approved plan/verifier/root/setup archive/proof pins.
It embeds the closed seven-leaf trusted reviewer source closure and exact
plan, not the setup operator from the downloaded archive. The generated
companion is itself not a trust anchor: the project owner must independently
authenticate and communicate its exact digest before it is used. No downloaded
file or self-reported hash can establish that trust.

Place the separately approved setup build/proof in a sibling `setup` folder,
the three independently pinned immutable Home runtime files in `runtime`,
the exact matching controller and its proof in `controller`, and pinned
signed `gh.exe` / `trusted-root.jsonl` in `trust`. The review companion
holds/rechecks the embedded source in a private temporary per-user folder,
invokes only its authenticated reviewer, and reports either verified review
or failure. It never executes any archive member, provisions enrollment trust,
modifies a product folder or task, enables update/Starter/Agent, or shows an
installation consent dialog. Do not deliver this as an install button.

`CafeHomeFirstEnrollmentConsent.psm1` separately implements the future local
single Yes/No dialog. No is the default; only exact native Yes enables the
explicitly stated verified automatic Home update preference. Closing/canceling
or a noninteractive session denies both fields. A future independently
authenticated activation bootstrap must call it only after exact release,
owner/route and idle prerequisites pass, then map its two typed fields into
`Install-CafeGitHubHomeFirstSwitch.ps1`. A false decision must not call the
transaction at all. The existing transaction fixture proves declined consent,
preview and rollback invariants; current tests do not authorize actual
activation. Production companion and setup release authority, held switch
and newly started persistent check-in/rollback still remain separately gated.

The generated CMD is intentionally inert when double-clicked. The separately
authenticated `Invoke-CafeVerifiedHomeReviewCompanion.ps1` outer reviewer
must receive an independent expected companion SHA-256, hold those exact
bytes, materialize only the reviewed body in private scratch and retain
the verified source handle through its fixed native Windows PowerShell
child. Direct execution or a wrong external digest cannot initiate review.
The child inherits no arbitrary environment or credentials. The generator
uses ordinary committed Git blobs, rejects hidden or filtered worktree
sources, and accepts only normal line-ending checkout normalization. The
future local Yes dialog also requires a matching non-elevated paired owner
and independently supplied current owner/route/idle eligibility callback
both before and after the dialog.

The reviewer builder disables Git replacement objects for every source query,
rejects repository/index/object/config redirection environment variables,
checks the exact Git root, and recomputes each held ordinary blob SHA-1
using the canonical Git object header and bytes before embedding it. Neither
a replace ref nor a hidden worktree change can substitute reviewed source.

## Post-commit persistent acceptance (source review only)

The first-switch transaction currently returns SwitchStagedForNextSignIn and
commits a protected active boot receipt. Its existing legacy-restart cleanup
correctly REFUSES to remove an active receipt, so the initial held no-job
probe alone cannot prove later persistent startup or authorize post-commit
rollback. `CafeManagedHomeFirstPersistentAcceptance.psm1` introduces a
separate, private first-persistent journal under a distinct exclusive
coordinator lease. It is bound by CurrentUser DPAPI to the exact owner,
session, pair, controller, agent/legacy-agent hashes, candidate version/source,
managed/legacy route identities and committed boot/route journal hashes.

Each native action receives a durable claim before submission. A scheduler
request is not success: native observations must bind a fresh after-request
ready, online, non-paused/non-busy persistent agent to the expected held
runtime, exact task/pair, controller and parent process identity and verified
official Desktop shortcut. A pre-existing/stale or mismatched process never
qualifies. Failure does not permit process killing or blind retry. Recovery
can claim a single exact legacy-route restore only after the bounded managed
startup interval, with fresh native proof that both workers are absent,
idle safety, unchanged authenticated pairing/route and exact committed receipt.
The old route must then be observed, submitted once, and independently
prove fresh exact legacy health; only then may a future authenticated native
adapter archive the original exact committed boot and route journal bytes in
retained recovery records. Final restoration requires both archives and the
proven live legacy route. Interrupted claims remain for explicit review and
are never replayed.

The fixture uses real Windows DPAPI and an exclusive scratch lease with
mock native adapter results. It does not register or start a task or modify
an enrolled account. No functions are exported and no production entrypoint
uses it. For production acceptance, compose the existing genuine
`hosted-home-route` InteractiveToken account/task test with
`hosted-home-tls` no-job HTTPS/DPAPI harness, independently approved immutable
Home setup/runtime/controller proofs and real native adapter observations.
The native post-commit rollback/receipt retention adapter and protected
production delivery authority are still required; this journal does not
supply those permissions or a claim of a real successful switch.

The ordinary journal initializer cannot create its own authority. The future
trusted first-switch commit must independently bind a single random acceptance
nonce into its authenticated committed-boot receipt and create its dedicated
one-time anchor. The source-only journal requires that preexisting, DPAPI-bound
anchor for the exact committed boot and independently increments its sequence
and exact ciphertext digest after every journal transition. Missing initialized
journal/anchor, stale authenticated journal or anchor snapshots, and any crash
between the two compare-and-set writes fail closed without replay. Tests
exercise those interrupted/replayed individual records. A same-account
rollback of both protected records together is not detectable by DPAPI alone;
the eventual genuine native commit/recovery path must retain the separate
trusted committed-boot one-time authority and not recreate it, and must not
treat a restored pair of files as permission to replay.

Each observation, durable claim, final exact recheck and bounded native
submission holds the existing shared Cafe activity fence. Future native
adapters must accept that existing fence and exact expected identity for the
route/process operation, not reacquire it or use an untrusted callback.
An owner/pair/route/idle/absence change between claim and action retains the
claim and refuses submission. A completed native receipt-retirement callback
must be followed by a fresh native clock and new legacy health observation;
expired health remains uncertain and unrepeatable. Tests cover changed pair
after claim and expired health after retirement.

The source-only coordinator samples its trusted native UTC clock only after
taking the activity fence and again after every observation, never confirms
from an old pre-fence timestamp, and uses that held fresh clock for the
restore deadline. Native observations/submissions have bounded completion
and reject late or backward timestamps. A scheduler request must report the
actual native submission UTC tick within the observed before/after interval;
the protected state distinguishes claimed, armed and submitted. No persistent
health can be confirmed without the actual request receipt. A slow/unknown
submission stays armed and can never be resent; bounded recovery still
requires fresh exact absence and the protected marker. The fixture advances
the clock inside both health observers and inside request/retirement callbacks
to prove that stale evidence and delayed receipts are refused.

### Private native scheduler submission receipt bridge

The existing native sign-in task route has two additional **private**, unwired
first-enrollment receipt modes. They do not replace or extend the exported
normal Start/Restart/Control Center routes. The future independently authorized
first-use coordinator must pass its already-held shared activity fence, exact
original authenticated owner/action/route and controller policy, a fresh
committed nonce/pair/idle/worker-absence verifier, and the bounded submission
floor. The native adapter repeats these checks against the existing registered
task and refuses unknown, changed, non-Ready or busy state. Managed start keeps
the exact approved controller file held. The legacy route remains the exact
original task and does not depend on a failed managed executable. Immediately
before the single native scheduler Run call, it captures actual UTC ticks;
only a genuine scheduler instance GUID mints the typed request receipt, not a
readiness claim. Missing, malformed or uncertain acknowledgement is not retried.

The native PowerShell fixture covers actual clock capture using a disposable
COM-shaped task mock, exact managed and legacy snapshots, missing/changed
guards, non-Ready and changed registration, wrong fence, future/expired
request floor and ambiguous responses. It does not access or start a real task.
No new permission, consent, production wiring, trust seed, publication or
paired installation is granted. The missing production prerequisite remains
an independently authenticated Home first-enrollment delivery/commit authority
able to bind the one-time anchor and provide the genuine native observation,
safe rollback and exact receipt-retention adapter for hosted acceptance.
