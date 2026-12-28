# Verified Home native parent lifetime review (not installed)

## Evidence and current behavior

Controller 2026.12.26.6 source `555e0cb0227683f16892f19279eb5c94f964e2f0`
starts a fixed system PowerShell child in `CafeManagedUpdateHost.cs::RunVerified`,
waits synchronously for it, and normally returns the child's exit result.
The native parent does not own a graceful parent-loss notification. Windows
can leave its child alive if the parent terminates first. The paired PC was
observed with one fresh verified tray process, absent parent/controller,
and exact sign-in task Ready. An orphan was established, but the historical
cause of the parent's exit (external interruption, failure, or other cause)
was not. The task is originally configured with unlimited execution time.
The existing precise Quit request correctly refused the detached route; the
operator used ordinary tray Quit and the existing verified Start once.
Do not weaken that refusal, change the task, or infer new start authority.

Runtime 2026.12.26.10 source
`d02cce218c6dd93d3a8d885b1a891c10ec77b261`
executes the tray synchronously in the PowerShell child. Its process-local
slot/image/handoff locks remain open while it runs. Its regular poll,
post-poll dispatch and status ticker verify the retained runtime but not the
native parent's continued lifetime. A fresh tray check-in therefore does
not establish a functioning native controller or maintenance route.

## Small, backward-compatible evidence adapter

The review-only module demonstrates reconstructing an exact native parent
from the observed PowerShell worker and authenticated Controller digest,
instead of requiring a new Controller-provided field. Its prerequisites are
the original held verified boot receipt, owner, exact installed native image,
and actual process identity, not user-supplied PID, arbitrary environment
variables, process name alone, or task status. It checks canonical non-link
paths, same Windows SID/session, genuine OS parent/child relationship, parent
creation before child creation, exact approved native image SHA-256, and
retains process handles and the current-path native image lease. A path
digest plus a running PID cannot prove which bytes were originally mapped
through rename/replacement or other identity races. The eventual adapter
must independently retain the exact verified native boot-image/route
binding; it must not treat this observer or current-path hash as independent
boot authority. If that binding is unavailable, keep the status Unknown and
do not integrate or activate the new fence as if qualified. It observes one CIM
identity snapshot at admission, not CIM/hash work every timer tick.
A held native parent exit is terminal for that boot. Missing/indeterminate
evidence is **Unknown**, never reconstructed from a reused PID.
The real disposable fixture creates and waits for an inert process pair.

This is a source-only review, not a packaged runtime contract. The reviewed
module deliberately exports no functions or operational authority. To
integrate without requiring a Controller bump, embed the tested observer in
the existing single-file Home runtime's verified boot path, and derive its
root, digest and worker PID exclusively from that process-local verified
boot. Keep its genuine handles only until the existing runtime finally
disposes them. Do not require a new ABI property on older Controllers or
change first-enrollment/probe/legacy/portable/regular Cafe. Missing evidence
must never be represented as native controller readiness. Qualification of
the runtime-only route with the retained Controller is required before
shipping; keep the currently working installed version if qualification
fails rather than weakening the gate.

## Lifecycle and operational guards to wire only after native fixture review

* At verified boot observation, retain one native lifetime witness. Return
  Unknown for inaccessible/missing/invalid evidence. Do not change the
  scheduler task, startup preference, pairing, or update records.
* Admit only when the existing readiness predicate is true and no work,
  claim-in-doubt or receipt is outstanding, in addition to the verified
  parent and independently held boot authority. Gate `Test-HomeGitHubAgentDispatch` under existing proof and activity
  checks both before poll and again after receiving a claim, immediately
  before execution. Gate `Get-HomeCenterPoll`, `Invoke-HomeCenterRequest`,
  tray manual update, Starter arming, restart and update yield using the
  same observation. The worker and UI must make transitions under their
  existing shared state/activity fence; never hold a lock while waiting.
* In the timer, report parent availability as Unknown/Exited independently
  of fresh Agent status. Do not advertise Ready, request/claim new work, or
  pretend an independently verified controller is present when unavailable.
  The pure review decision is not itself a fence; wire it atomically.
* Parent loss with an existing claimed/uncertain job, pending receipt or
  active operation permits completing the already-owned work and reporting
  only its result. Do not re-execute, replay or force-terminate it. A race
  between a ready poll and observed loss must result in bounded not-ready
  refusal before new dispatch; preserve the backend's exact acknowledgment
  and uncertain result semantics.
* After the job/receipt drains, a known exact parent exit allows graceful
  ordinary exit using the existing local tray lifecycle. It must not be
  reported as intentional Starter arm, Controller maintenance acknowledgment,
  remote restart, or update handoff. Unknown evidence remains non-ready and
  requires normal local Quit/Start if it cannot be resolved; do not invent
  recovery. Keep user-authorized ordinary Quit and explicit Start semantics.
* No Job Object KILL_ON_JOB_CLOSE, process kill, task stop/replay, automatic
  restart, new remote permission, or status override. Existing protection
  against detached local Quit must remain strict.

Test matrix before release: native process pair and real ordinary parent
exit with live inert child; wrong hash/path/owner/session, PID reuse and
parent creation after worker refusal; absent/indeterminate witness; loss
latched; idle/mid-job/claim-in-doubt/receipt-pending dispositions; existing
phase/recovery/Starter semantics. Re-run Windows PS5.1, real native task and
retained .26.6 runtime qualification in a disposable isolated environment,
then separately approved paired acceptance.
