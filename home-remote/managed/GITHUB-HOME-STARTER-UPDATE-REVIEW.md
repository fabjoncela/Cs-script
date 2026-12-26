
# Managed Home Starter component updater (review only)

The Home controller should eventually update the optional Home Starter using
its own GitHub polling cadence and verification rules. Starter is a separate
component, not part of the Home Agent, regular Cafe, or public Web Runner
payload. The review adds a fixed controller entry in source; it has not been
installed or enabled on any paired PC.

## What this review proves

- Immutable release discovery has a separate
  cafe-github-starter-vYYYY.MM.DD.N family. A Starter cannot be selected
  as a Home or Core update. The same fixed GitHub REST allowlist, immutable
  publication, exact tag commit, strict asset set and version floor apply.
- Candidate verification uses the existing pinned GitHub CLI/root and its
  exact GitHub workflow, commit, ref and hosted-runner proof checks. It
  requires the separate cafe-starter-github-release.yml signer workflow,
  a manifest declaring HomeStarter and VerifiedHomeStarterHostV1, and a ZIP
  containing only the exact CafeHomeStartBroker.exe. It returns a review-only
  receipt only after the exact held manifest, ZIP, and proof also match the independently resolved immutable release digests. Neither it nor the locator selects or executes the payload.
- The private review transaction reuses Home's atomic DPAPI state and version
  high-water logic in a distinct HomeStarter store. It needs the existing
  authenticated Home route and its controller handoff lease, a separate
  current-owner Starter enrollment bound to the current pairing and exact
  first verified seed, fixed held component slots, and a separate Starter
  fence. There is no enrollment creation or broad removal operation.
- The controller would stage a new candidate beside the old receiver.
  Beginning a trial leaves the old confirmed selection and bytes intact.
  Only exact health, same pair and single receiver ownership can confirm
  the candidate. Recovery clears only a pending selection, keeps the old
  confirmed slot and remembers the failed attempt. Review health/idle and
  process facts are simulated; the module does not start or park a process.
- The Windows-local first-seed preparer uses the protected Home boot
  receipt to select the independently installed verifier and root. It
  confirms the ordinary owner/route, initial pair, idle Windows session
  and genuine immutable Starter proof before asking for default-No
  confirmation. With a held activity/owner/pair fence, it writes the
  exact seed and proof to a fresh directory, verifies the readback, and
  publishes create-only. Only a DPAPI-bound starter-first-pending.v1 is
  written. It cannot start the candidate or satisfy the active
  starter-enrollment.v1 check. Existing legacy or managed Starter state
  is refused even if dormant; no in-place replacement/adoption.
- The dormant reader reopens only exact, held seed inventory, checks the
  protected current pairing and all receipt hashes, re-verifies immutable
  GitHub proof, and keeps the executable and its proof held. A separately
  compiled Windows readiness fixture then exercises the fixed prepare-check
  opcode and compares a short local nonce, PID, session, image and version.
  This probe is not evidence of a working listener. Its standalone output
  has a different filename and is not an eligible release payload.
- The new private managed poll adapter uses the existing one-action Starter
  protocol. Polling requires current local host enrollment; only an armed
  owner session can acknowledge readiness or request the fixed task. Its existing-task route
  matches the protected managed task snapshot, exact controller, ordinary
  owner, and Ready/least-privilege/IgnoreNew native settings. It consumes
  a fresh local run ticket before a parameterless request to the existing
  task, and never edits tasks, retries lost acknowledgements, or accepts
  commands or process paths from the server. Transport and native task
  dispatch are simulated in these tests.
- The actual tray click handler distinguishes normal Quit from an explicit
  Quit and allow Start agent, which stays hidden without a slot-supplied
  trusted local receiver route. Paused, ordinary, busy, failed-drain and
  update-yield exits do not arm. After successful worker disposal the tray can
  publish a protected local record while still holding its owner gate. At
  read time the independently verified receiver must observe that exact tray
  has exited. The encrypted record is bound to owner, controller, pairing,
  boot and logon; a new run or verified quit rotates the server barrier
  epoch. The receiver loop owns a local stop signal, rechecks enrollment
  every iteration, and exits after a possibly accepted dispatch. The protected
  lifecycle can reserve one start attempt and revoke that epoch durably even
  if the receiver later crashes; the native supervisor still needs to use this
  reservation at the fixed Task Scheduler boundary. The
  production native host, actual Windows tray menu and persistent task are
  not enabled in this review.
- The new fixed x64 native receiver package and closed resource inventory
  build locally. Outside the fixed managed slot Windows tests verify that
  both prepare and listening operations are refused. An enrolled worker
  requires the current protected Home controller, immutable Starter proof,
  exact own image, current pairing, separate wrapped Start credential and
  an exclusive loop lease. It reserves a protected quit epoch before the
  existing least-privilege Task Scheduler operation. The separate optional
  logon task targets the stable verified controller's fixed HomeStarter
  opcode and cannot overwrite another task. This startup route launches
  only the retained confirmed slot; it cannot start a pending candidate or
  create enrollment. Trial orchestration fixtures exercise exact process
  exit before rollback, lost confirmation, ambiguous stop, and local Off.
- The dedicated GitHub signer workflow builds only from an exact reviewed
  Starter tag, attests and verifies both artifacts, and can publish only
  through the separate approved environment with the exact paired-pilot SHA
  and immutability enabled. It never becomes the latest release for Web
  Runner. No GitHub release run, attestation, or publication was requested
  or executed in this local review.
- Exact native trial now exchanges a bounded inherited nonce and connects to
  the same scoped Starter endpoint with ready=false only. The first seed
  uses its dormant proof and inert scoped credential; the update trial uses
  the protected pending selection and exact nonce. Both obtain the native
  loop exclusively, report only a matching empty response, and exit before
  dispatch. The real Windows controller startup stages a newer immutable
  candidate under Home's idle fence and protected journal, waits for the old
  receiver to release its loop, and restores the held retained version on
  proven failure. After a confirmed trial, success additionally requires a
  fresh protected running receiver heartbeat; definite vacancy permits
  automatic rollback without discarding the attempted version's floor.
  Unknown occupancy or local Off is never overridden. The managed tray
  reads the authenticated living receiver heartbeat before exposing its
  explicit armed Quit action. The existing four-hour Home idle monitor can
  stage a separate immutable Starter candidate away from the tray and yield
  at the same established idle boundary instead of waiting for another
  sign-in. A consumed arm remains permanently used, but the independently
  enrolled receiver can stay resident in not-ready mode for a later new
  deliberate Quit. No work here modifies the Home Agent task.
- Missing/unprovisioned/removed Starter, local Off, current pairing drift,
  unpair in progress, busy owner, damaged metadata or stale enrollment
  makes the update ineligible or deferred. No updater recreates consent,
  asks for credentials, starts disabled Starter, or contacts an old
  registration. A pin-free legacy Starter is never silently adopted.

## What has to be built before this can ship

1. The verified tray's **Settings â†’ Enable Home Starter** entry now uses
   a local default-No opt-in and the relay's reviewed private Serve proof
   route to obtain a new scoped credential with the existing paired
   credential. The proof is a fresh one-use challenge bound to the current
   pairing, exact origin and owner. The backend counterpart must be deployed
   before an authorized pilot; the old endpoint is never used as fallback.
   Active and merely Off legacy Starters are untouched. Only after the
   separate explicit Remove has taken away the old fixed runtime and
   protected Start files does this new opt-in proceed; any legacy Off
   tombstone stays in place and is never reused as consent. A lost
   enrollment response requires explicit local recovery.
2. Exercise the native nonce/health trial on a disposable Windows account
   and authorized backend fixture before publishing. Ordinary prepare-check
   is not health, and the normal listener requires an already active receipt.
   Existing signed pilot
   artifacts show historic ownership only; a re-pair does not convey
   permissions. No ProDesk signing or public Windows certificate is required.
3. Verify the startup and idle update policy against a real published proof,
   including no GitHub connectivity during retained boot/rollback. Online
   candidate discovery commits exact immutable coordinates to the
   DPAPI-protected slot; retained startup checks those held bytes offline.
   A slow start is not failure: a free loop alone cannot authorize rollback,
   which also requires exact termination of the process originally launched.
   Until real exclusive handoff and recovery are demonstrated, keep the
   working receiver in place. A changed controller pin must explicitly
   reconcile an independently enrolled Starter receipt, never repin silently.
4. Exercise real one-time enrollment, opt-out, graceful handoff, failed trial
   recovery and genuine published-proof verification on a disposable Windows
   account, then use an approved paired pilot. Keep Web Runner and Home Agent
   normal updates separate. Do not create remote commands or auto-install a
   Starter while doing any part of this review.

An interrupted trial whose exact child exit was not proven remains pending after a controller restart. A vacant receiver lease is not permission to recover it; keep the retained proof and journal for deliberate recovery instead. The normal same-controller known-exit rollback still works.

If the dashboard may have issued the scoped credential but Windows never received it, the verified Settings screen can ask the local owner separately to retire an unused registration. The paired private route verifies a fresh intent-specific nonce. The backend refuses if the receiver ever polled or had a Start request. A confirmed retirement does not enroll again or change pairing: the owner may choose Enable Home Starter again. Neither issue has been tested on the paired PC.

### Build-only paired pilot before publishing

The advanced controller `StarterReviewPrepare` and `StarterReviewedPilotTrial` callbacks are private, in-process review-only routes. An independently approved maintainer harness must supply the exact reviewed tag/source/manifest/ZIP/proof coordinates directly, not ask the owner to paste them. Preparation additionally accepts only a fixed local `CafeLauncher/StarterReviewInput/<32-hex>` directory containing exactly the three bounded build-only assets. The exact candidate must have a confirmed 404 on its fixed GitHub Starter release tag; network errors or published tags are refused. The pinned signer/source/tag/byte proof is verified before and after the explicit local default-No preparation consent as appropriate. Preparation stages only the protected dormant seed; no dashboard registration, task or listener is created.

For actual private baseline acceptance before public promotion, the separate `StarterReviewedPilotTrial` callback must receive those same independently approved coordinates and reverify that exact dormant seed, current owner/pair/controller, idle and existing fences. It requires its own explicit local default-No review-trial consent, then reconfirms unpublished status before durable changes. The genuine same-pair registered listener trial, rollback/unknown-outcome fences, and private Serve proof use the existing lifecycle. This is not the public production Enable and never publishes anything. A future separately verified maintainer harness is still needed to exercise these private callbacks in a disposable profile or an independently approved paired acceptance. Do not invoke them through the phone, arbitrary CLI args, environment variables, portable fallback or untrusted local files.

Ordinary **Enable Home Starter** no longer displays a coordinate/pilot button and never falls back to unpublished inputs. A dormant seed prepared by an advanced review must match a genuinely published immutable release before ordinary Enable will offer consent.
Normal Enable preflights the independently verified compatible release in a disposable scratch directory (or verifies the exact retained dormant seed). It shows one default-No local consent only after proof. It reuses the existing paired Agent owner and current private Serve proof; no second pairing, key or manual release information. After Yes, local owner/route/idle/receipt gates recheck, and selected manifest/ZIP/proof/EXE digests must still match the exact preflight before enrollment. Decline removes only the attempt's scratch files. Separate interrupted-registration recovery may still need its own explicit authorization, never an automatic retry. No new UI or behavior is live until compatible updated Home runtime/controller are independently tested and released.
Use the separate [protected main exact Starter promotion](../../launcher/managed/STARTER-EXACT-PROMOTION.md), not the historical tag publish option. A paired baseline needs its exact real trial evidence; an independently reviewed higher disposable candidate can be published against that genuine immutable baseline before measuring the paired automatic update. The dedicated owner-reviewed main-only environment must already exist and the original Home release-policy credential remains isolated in the existing read-only environment. The publisher never silently rebuilds or copies that credential. Source/fixture success does not establish a real paired trial or publication.

## Rollout checklist for Starter updates and removal

- **Historical pilot:** The verified Managed Home desktop **Home Starter Settings** panel already places **Remove Home Starter** beside **Turn off phone Start Agent**. It authenticates the original helper and the present Windows owner/pairing independently. A historical registration is local-maintenance-only. Do not import, enable, or auto-update it, or contact the old dashboard. Removal preserves the primary Cafe and Home Remote files plus the normal Windows sign-in task. Confirm local removal separately; a busy or interrupted attempt stays Off and can be retried using the same authorized local Settings. Existing approval to use the updater is not approval to remove the old helper.
- **GitHub-verified Starter:** This is a different optional component with its own enrollment receipt, runtime slots and optional Starter sign-in task. The historical Remove handler does not own those objects. Do not claim it removes a GitHub-enrolled Starter or point it at the managed slots. The managed retirement implementation now uses an independently authenticated route in verified Home Agent Settings (separate from historical Settings): write the managed Off fence first, serialize with the same update and native loop locks, require exact process exit, verify the optional Starter task by owner/action before affecting it, and preserve the ordinary Home Agent task and current pairing. It deletes only exact EXEs verified by the retained immutable proofs and the separately bound Starter scoped credential; the inert proof ZIPs, protected enrollment/update receipt and Off marker remain for repeat/recovery. The separately owned optional task is disabled and removed only after the receiver exits; no arbitrary process is killed. After complete cleanup an owner/controller/current-pair-bound DPAPI receipt pins all retained evidence, including consumed request ledgers. The same held Home idle and handoff scope verifies quiescence again and atomically archives the closed root to Managed/HomeStarterRetired/<id>. An interrupted or altered archive stays Off in its canonical root, continuing to block controller replacement and new enrollment. A completed archive permits later verified controller replacement and a new explicit local setup, never silent re-enrollment. The current verified Remove flow now also requires acknowledgment from the private dashboard active retirement endpoint using the existing full pairing and exact Starter scoped credential, fresh owner-only Serve challenge and durable DPAPI local evidence. The helper is already Off and quiesced; its scoped credential remains encrypted until an acknowledgment is persisted. A missing/uncertain response keeps local Off and blocks archive/re-enrollment; retry only via another explicit local Remove. A previously acknowledged receipt lets interrupted cleanup resume without another network call. Neither success nor recovery enrolls a new Starter. The backend route must be deployed compatibly before the real paired pilot. Do not assume the dashboard's unused-registration retirement is suitable once a receiver has polled.
- **Two-version Windows pilot:** First pass disposable native removal (interrupted/repeated cases), controller trials, protected selection, optional task, package/retained-proof and release locator fixtures. Use the approved current controller and paired private Serve proof route. Use the separately approved advanced review harness for an exact build-only candidate; ordinary **Enable Home Starter** is exclusively for independently verified immutable public releases. A build-only trial must not be silently activated from that normal UI. Confirm idle and signed-in conditions, exact native receiver health, single explicit Quit/start attempt, unchanged ordinary task and pairing, and normal sign-in. Existing merely Off or historical receivers must not become the seed.
- **Immutable publication only after acceptance:** Use a fresh `cafe-github-starter-vYYYY.MM.DD.N` tag on reviewed main and dispatch the tag workflow with `publish_starter=false` to build only. Verify the exact Actions run and retained artifact, not just tag existence. Follow the separate [protected main exact promotion](../../launcher/managed/STARTER-EXACT-PROMOTION.md): retain an owner-reviewed PairedBaseline receipt with the actual paired first-use trial evidence; only a successful exact build-only artifact may be promoted from the protected main-only environment. The original read-only immutability credential stays in its existing environment. Never dispatch the historical tag publish option, rebuild, or replace unknown bytes under an existing tag.
- **Update acceptance:** Review the next exact independently verified artifact in an isolated/disposable candidate trial. A higher DisposableUpdate approval requires the retained paired-baseline approval and its genuine immutable public release; publish that higher exact candidate only after the separate owner review. Then test real paired idle-only automatic update, fresh protected heartbeat, candidate crash, Off/unpair racing the last idle check, and offline retained startup. A definite known-exit failure may restore the earlier verified receiver without lowering the version floor. Unknown occupancy, Off, missing enrollment, or mismatched pairing must not start or restore any receiver. Verify separate normal Home Agent and Web Runner behavior throughout.


### Interrupted first enrollment with a scoped receipt only

A native false-ready trial can fail after the server issued the scoped
credential and Windows wrote its owner/controller/pair-bound DPAPI
`starter-scoped.v1`, but before `starter-enrollment.v1` exists. This is
**not an active enrollment** and has no ordinary update or Remove authority.
The early fixed-path classifier reports PartialStarterRecoveryRequired
without reading or decrypting that receipt; an unsafe path reports
PartialStarterStateUnverified. Enable/Prepare/Trial and normal Off/Remove
still stop. Settings distinguishes this interrupted case, advises keeping
the files and current pairing, and does not offer another setup attempt as
a recovery method.

The existing scoped server retirement route can authenticate the current
paired credential and exact scoped token and acknowledge exact evidence.
However the native active retirement scope/acknowledgement and completed
archive require the real active enrollment receipt/hash and closed active
inventory; the absent receipt cannot be replaced with dormant metadata.
Unused-registration recovery also refuses a receiver that has already
polled. Therefore no supported partial-specific local recovery/retirement
or archival authority exists yet. Do not delete or rename the inert root,
replace the credential, unpair, fabricate an active receipt, or attempt
remote retirement alone to force re-enrollment. A future reviewed recovery
requires genuine default-No owner consent, held verified dormant proof and
exact DPAPI scoped envelope, same current pair/controller, exact receiver
and optional-task absence under activity/dispatch/loop fences, a separate
durable partial-retirement acknowledgement bound to the existing server
scope, and a closed partial archive preserving all evidence. Until then
stop and report the block. Disposable fixtures verify that scoped-only
metadata cannot enter update, normal retirement or active archive and that
all protected evidence is preserved. This source change grants no new
recovery action, backend approval or deployment.
