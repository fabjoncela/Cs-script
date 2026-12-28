# Home proof status: future controller producer (not deployed)

The existing public Home runtime/controller and build-only .19 Control Center are unchanged. The separate .20 diagnostic controller candidate is not amended or re-tagged; this is for a later reviewed controller (e.g. .21), with the same legacy-compatible 41-resource inventory. The separate Auto49 controller family remains a different fixed compatibility contract and is not implicitly accepted. The source-only next controller embeds the fixed Home status producer inside its existing verified SignIn resource, before native resource hashing and dependency admission. This keeps the same 41 resource leaves. No new service, task, remote action, portable fallback, credential export or control permission.

- Fixed `--home-status` operation: ordinary current-user interactive session, exact installed controller and protected owner/controller receipt, same current pairing read lease and registered task route, retained runtime proof and exact selection before/after. Existing activity lock only; busy/ambiguous/missing state returns unavailable, not offline. No new handoff lock and no second Agent. Controller digest is not a semantic Controller version. Only an exact bounded native stdout receipt is emitted; no file, raw error, path, PID, owner, URL, raw pairing or other user data. The caller must hold and independently verify the exact controller image and understand this fixed capability; older controller/companion remains unverified, never try another arbitrary command. This standalone path does not claim Starter or a running Home Agent heartbeat.
- Trusted same-process `ComponentStatus` callback: available only inside the controller-held verified Home Boot. Existing receipt, owner, route, exact held payload and current pairing are rechecked; Starter enrollment/selection is read under the existing fence and pair/receipt leases. A Starter version is shown only for held retained proof, and receiver readiness only with the same-logon/current-boot/process/digest fresh heartbeat. Off, pending recovery, changed route and stale/unavailable observations remain distinct and fail closed. No consumer is wired to the current .19 companion or phone dashboard. Do not serialize the Boot object or expose a generic callback.

## Native fixtures versus real proof

Native PS5.1 tests verify wrong-owner and pending/changed Boot refusal, readonly automatic variable fence, exact bounded JSON projection positive/negative from inert proof-result fixtures, fixed native dispatch, stdout/stderr isolation, malformed receipt refusal and embedded producer presence. Native positive transport fixture proves only the closed output path; the independently attested active Home/Starter positive is not yet proven in a disposable account.

## Future disposable acceptance (required before activating UI)

1. Build an independently attested future controller with this exact producer and unchanged resource closure, and a future companion whose exact local host binding explicitly admits the controller capability. Keep previous immutable Home/companion bytes and pairing untouched. Do not reuse the genuine .19 candidate as if these source changes were present.
2. Use a fresh standard-user hosted Windows account with unique fixed reviewed fixture name/root, genuine proof inputs, a separate synthetic dashboard/pair and owner-approved fixture-only startup task. No live PC, real pairing, saved credentials or network command. Enroll exact Home controller/runtime via documented genuine route; prove one managed sign-in task/held agent and current protected receipt.
3. Run genuine standalone status with closed native capture (when idle). Assert exact runtime version/digests, correct owner/controller and selection, no extra output or status writes, no extra task/worker. Hold activity fence to verify timely unavailable; release, verify again. Corrupt only disposable materialized payload, stale selection or test receipt, assert no verified version. Restore exact bytes/route and independently recheck. Test wrong owner/controller, replaced route and pending journal. Prove unchanged pairing/task/payload hash for read-only operation. Offline retained proof uses pinned local trust root, not public network.
4. In the actual trusted Home agent process, exercise the fixed same-process callback only after held route and genuine synthetic Starter opt-in. Check exact seed and updated Starter versions, wrong pair/controller/slot, Off, pending transaction, wrong session/logon/boot, stale heartbeat and process mismatch. No generic callback over IPC; when no trusted held callback is available the companion shows unknown. Freshness is a snapshot, never a remote Start permission. Keep the UI nonfunctional until the genuine callback and future approved local consumer are proven.
5. Verify public Web Runner and regular Core route remain independent. Use the existing .24.6 Core genuine status result (run 51670142072) as previous evidence only. New producer versions and actual paired behavior need their own acceptance, release proof and explicit approval.

## Review-only closed consumer projection

`CafeControlCenterHomeStatusConsumerReview.ps1` is the matching strict native
receipt parser and display projection. It is not compiled into the .19
companion. The future independently verified host must capture the fixed
operation from the exact approved controller and supply the fresh observation
time, bound digest, and separately attested controller version (if available).
The consumer rejects duplicate, malformed, additional, unbound and stale
receipt data; closed unavailable and recovery reasons keep all versions
unknown. The proved runtime supplies installed Cafe and Agent versions,
but process and check-in observations remain separate. The standalone
producer lacks Starter proof and verified update discovery; those remain
Unknown / Not checked. Never treat the version input or the parser alone as
authority; actual held native proof capture and hosted positive acceptance
remain mandatory before connecting this reviewed consumer to the UI.

Run `Test-CafeControlCenterHomeStatusConsumerReview.ps1` in native PS5.1:
inert positive producer-result shape, wrong controller/version, mismatching
reported Agent build, stale/future time, duplicate fields, oversized and
unknown receipt input, and recovery all tested. No live Windows state read
by this fixture, no publication, no new approved capability.

## Review-only fixed transport

The next source-only bridge uses a DPAPI-protected existing local binding
and separately admitted exact controller capability/version. It retains a
read-only controller handle and exact pair file lease, excludes Core or
pending recovery, invokes only the fixed native status argument, captures at
most 515 stdout characters and one stderr character with a single deadline,
checks the process exit, rejects anything except the one canonical receipt
line, revalidates the held digest and the owner/pair/mode after capture, and
projects the receipt with a separate reported process/check-in observation.
No arbitrary executable, caller-selected command, output file or raw error is
permitted. Missing or changed evidence returns Unknown. The paired .20/.19
selection is unchanged; no independent capability/version pin is admitted by
this review. Do not compile or activate it until the exact separately
reviewed companion host supplies true independent proof and the prescribed
genuine hosted positive/negative acceptance passes.

The source-only transport fixture tests closed output/newline rules, rejected
stderr and exit code, oversized or extra output, wrong controller digest,
test mode and a foreign held path. It does not launch a native producer or
access the paired PC and does not establish that the native transport works
on a real verified installation.

The reviewed transport now verifies Home mode before probing any Home state,
holds the exact DPAPI local-control binding bytes as well as controller and
pairing, compares approved capability sets, and refuses all current controller
rebind/intent/claim/helper-migration, independent enrollment, desktop recovery
and unpair markers before and after capture. The caller's whole observation
is dated from function entry, not receipt arrival; final UTC is read only
after the local process observation. The native status host rejects any child
stderr and budgets 11 seconds from native entry, refusing child launch after
that bound. It owns its exact newly created read-only PowerShell child; the
caller must not kill the wrapper before that cleanup. Whole descendant-tree
containment (including a nested proof-verifier process in a timeout) still
requires a separately reviewed native containment and hosted negative test
before operational compilation/admission. No current UI integration.

## Separate native process-tree containment review

The fixed read-only --home-status route now admits its own current native
wrapper into a new unnamed, non-inheritable Windows Job Object with
KILL_ON_JOB_CLOSE before reading resources or launching any child. Failure
to establish containment (including a host whose existing job disallows a
nested job) fails closed with no child launched. The job does not permit
breakaway and its only handle is retained until wrapper process exit, so
PowerShell and any nested proof verifier inherit containment atomically at
process creation. There is no process enumeration, caller PID, or attachment
to another process. All other native routes avoid the job. The native
11-second whole-operation deadline and read-only capture remain unchanged.

The same existing inert native fixture now tests the real Windows job
behavior with a test-only PowerShell root, child and grandchild using the
exact compiled fixture's containment implementation. Both normal root exit
and exact test root termination leave child and grandchild exited. The
fixture also runs the fixed native closed stdout/strict stderr tests. It
does not access or change the paired PC, publish, grant independent
capability authority, compile a live companion or prove genuine hosted
retained Home/Starter acceptance. Independent source review and actual
disposable positive/negative host acceptance remain required before
connecting the transport to the UI.
