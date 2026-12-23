
# Managed Home Starter component updater (review only)

The Home controller should eventually update the optional Home Starter using
its own GitHub polling cadence and verification rules. Starter is a separate
component, not part of the Home Agent, regular Cafe, or public Web Runner
payload. No code in this review is wired to the running controller.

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
- Missing/unprovisioned/removed Starter, local Off, current pairing drift,
  unpair in progress, busy owner, damaged metadata or stale enrollment
  makes the update ineligible or deferred. No updater recreates consent,
  asks for credentials, starts disabled Starter, or contacts an old
  registration. A pin-free legacy Starter is never silently adopted.

## What has to be built before this can ship

1. A new native Starter must implement the VerifiedHomeStarterHostV1 protocol,
   stay available independently after a normal Home Agent quit, and request
   only the already-approved Managed Home sign-in task without storing its
   command line or reentering a legacy BAT. The old pilot EXE is fixed to the
   legacy path and embeds an exact legacy HomeRemote hash and pairing rules;
   replacing it would not produce a compatible managed Starter.
   The managed native process must wire the private loop and protected
   tray callbacks, close the exact task/idle/arm proof before advertising
   ready, and apply the protected one-attempt reservation across a process
   restart before accepting further grants.
2. Add the dedicated trusted GitHub-hosted build/attest and immutable publish
   workflow, producing the fixed executable and proof from reviewed main.
   Feed the immutable assets into the separately verified local seed
   preparer. Native first activation must reverify the held prepared seed
   and current owner/pair, launch the exact compatible listener, and only
   then write the active enrollment once its real fresh readiness is
   established. Existing signed pilot artifacts show historic ownership
   only; a re-pair does not convey permissions. No ProDesk signing or
   purchased Windows certificate is part of this plan.
3. Teach the updated native controller to stage releases in the isolated
   Starter slots and authenticate their retained build proofs at each use.
   Obtain real controller ownership, consent and Off witnesses, a fresh
   idle/CS2 gate, and a bounded nonce-bound process/image/boot/session health
   observation. Until real exclusive handoff and recovery are proven, keep
   the working receiver in place. A changed controller pin must explicitly
   reconcile an independently enrolled Starter receipt, never repin silently.
4. Exercise real one-time enrollment, opt-out, graceful handoff, failed trial
   recovery and genuine published-proof verification on a disposable Windows
   account, then use an approved paired pilot. Keep Web Runner and Home Agent
   normal updates separate. Do not create remote commands or auto-install a
   Starter while doing any part of this review.
