
# Managed Cafe supervisor harness

This is a Windows PowerShell 5.1 integration module, not an installer. It does not register a task, start or stop a real program on its own, or modify pairing. Its default staging adapter verifies immutable signed GitHub releases using the existing downloader and package core. Production must explicitly opt in through the separate migration/bootstrap.

## One run and cadence

Call Invoke-CafeManagedSupervisor -Root <managed-store> -Lifecycle <local-adapters> -RunTrigger Startup or Scheduled. The migration/launcher bootstrap should supply the same per-user store in both cases. The first enabled run can check GitHub; later runs share a four-hour persisted default minimum interval. A signed staged update or a pending recovery is reconsidered locally before checking the feed. The supervisor adds no dashboard heartbeat or network poll to the agent. Start-up and background scheduling belong to the future bootstrap; do not put the supervisor in the current remote polling loop.

If the feed is unavailable, the verified current pair and pairing stay in place. Staged work waits while a job, launch, or CS2 is active, or while the current agent has no recent successful check-in. The previous confirmed pair must still verify before recovery. A failed new build cannot be pulled again automatically because the core retains its higher version after rollback.

## Runtime adapter contract

Pass a trusted local hashtable with these script blocks. Never build the adapters from a remote request, download response, or release metadata.

| Callback | Input and result |
| --- | --- |
| IsEnabled | Store path. Return exactly Boolean true only after the migration marker and its trusted publisher fingerprint validate and the PC is in Home Mode. |
| IsIdle | Store path. Return exactly Boolean true only when the old agent is coordinated for an update, no interactive Cafe work is in progress, and CS2 is not running. Use Test-CafeManagedCS2Idle in the same interactive session. Type errors, probe failures, or exceptions defer. External game launches do not participate in the fence; recheck before starting or stopping managed processes. |
| RestartExpected | Verified release (Version, LauncherPath, AgentPath), plus UTC request ticks. Use only that local verified release, identify the old managed process rather than matching a generic PowerShell process, and do not try to interrupt active work. Start or return the newly started process as ProcessId and ProcessStartedUtcTicks. Do not block indefinitely; bound the stop/start work. If it cannot restart, return no usable ticket. |
| ReadHealth | Verified release. Read a fresh local status snapshot and validate that the PID is still the expected managed process for this Windows session. Return BuildVersion, AgentSha256, ProcessId, ProcessStartedUtcTicks, LastSuccessfulPollUtcTicks, and Boolean Connected. A successful poll must mean the authenticated dashboard request returned, not just that the tray is alive. The probe does not send a separate network request. |

The supervisor verifies exact build, the verified HomeRemote.ps1 SHA-256, PID, process creation, and a fresh poll at or after the requested restart. The callback's local status must be produced by the expected agent and must not trust dashboard-provided version or health fields. The candidate must be able to send an ordinary heartbeat while the activity fence is held; it must advertise unavailable and claim no job until its build is both selected and confirmed. Do not use the ordinary Ready field as the confirmation signal. Snapshot and process probes should be quick and bounded independently; the supervisor's own retry window defaults to 45 seconds.

## Shared job and launch fence

Enter-CafeManagedActivityFence -Root returns a file handle with an exclusive, cross-process Windows share. Hold it for a complete managed job or launcher handoff. If another process owns it, return no work rather than bypassing it. In the production agent, obtain it before polling as ready (and hold it until any claim has completed and its result is reported); if unavailable, poll only as not ready. Also reject work while the current pointer is unconfirmed, invalid, or not the running build. This check must happen inside the same fence. A safe adapter can cache signed release verification at process startup and refresh upon pointer change; it need not hash megabytes per heartbeat. The managed desktop/phone launch target must obey the same pointer and fence rules. For long-running interactive Cafe sessions, retain an independent owned-process idle check until they exit.

The supervisor takes this same fence before the final eligibility check, then keeps it through pointer switch, process health, and immediate rollback. It journals recovery intent before switching. If a later external CS2 launch blocks recovery, it leaves the candidate unavailable and retries local recovery when invoked again. A crash releases the file handle; the pointer and journal still prevent an unconfirmed agent from claiming jobs. Separate supervisor.lock serializes startup and scheduled runs. Neither fence makes unmanaged executables cooperate; do not activate automatic updates while an unfenced portable/legacy agent controls this PC.

## Status and remaining integration

Get-CafeManagedSupervisorState is read-only. It returns a fixed readable message, SelectedVersion, StagedVersion, LastObservedVersion and LastObservedUtcTicks, last release-check time, and recovery-required state. Only a supervisor run that has just witnessed an authenticated matching check-in returns RunningVersion. A persisted observation is historical, not a current readiness assertion. State, pairing, publisher keys, and the active pointer are separate; no raw exception, credentials, or remote payloads enter the status journal.

Before enabling on a real PC: install/bootstrap the trusted local modules, complete one-time migration and initial healthy baseline confirmation, use a stable task/shortcut/phone launch adapter, wire the job and launch fence on both sides, implement bounded process restart and expected-build authenticated heartbeat identity, provision the trusted publisher key, and publish a signed eligible immutable release. Then run paired-PC acceptance cases for active jobs, active CS2, failed startup/health, and a Windows restart. The current production agent is not wired to this harness.

Run Test-CafeManagedSupervisor.ps1 on Windows PowerShell 5.1. It uses actual signed disposable packages and fake authenticated heartbeat/process callbacks; no real program or GitHub release is touched.

## Trusted one-shot host

An independently authenticated, non-elevated local Home controller can call
`Invoke-CafeManagedHomeUpdateHost` from the trusted
`CafeManagedBootstrapProvision.psm1` module, with the owner-approved
`PublisherKeySha256`, a `Startup` or `Scheduled` trigger, and a trusted
`LocalRouteIdleCheck`. The callback must prove the owner desktop is available
and that any legacy agent or local launcher handoff is idle; it must not depend
on dashboard claims or blindly return true in production. The host verifies
the closed signed Home bootstrap profile before loading any dependency and
holds the verified local files throughout the bounded run. Desktop-session,
uncertain handoff, pending unpair, CS2, exact process identity, authenticated
health and the activity fence all still gate a switch. When enabled, the
existing supervisor shares a persisted four-hour feed cadence across both
triggers and can retry a staged local candidate without polling GitHub.

This host is not a task registration, tray startup change, or activation of
self-update. It never cold-starts a newly migrated or untracked agent. Before a
real pilot, use the approved publisher key and signed baseline, finish the
authenticated installation/controller and task/shortcut transition, and
explicitly run the paired acceptance cases. The public Web Runner and ordinary
Home Agent distribution are unchanged. Bootstrap provisioning fixtures test
the verified host boundary without scheduling, network, running a real worker,
or reading pairing contents.

## Home Mode enrollment and scheduling (review only)

Home activation should offer one update opt-in when the trusted installer has
already completed verified Home migration. Then the authenticated installer
can configure the scheduler itself. Turning on Home Mode alone must not
install an unverified controller, trust a downloaded publisher key, enroll a
machine-wide service or trigger updates on Internet Cafe PCs.

`CafeManagedTaskPlan.psm1` is the offline, creation-only task plan for the
installer. It binds one fixed controller and scheduled trigger to the paired
non-elevated signed-in Windows user. It rejects unknown or modified existing
entries and suppresses a duplicate exact entry. The review-only
`Install-CafeManagedHomeUpdateTask` adapter in `CafeManagedTaskApply.psm1`
additionally checks the real interactive owner, Home pairing and exact
verified signed pair, independent publisher/controller hashes, and stop-ack
capability before allowing creation. It uses create-only Task Scheduler COM
registration with the interactive token and no stored password; existing
entries require review, not replacement. It is not called from Home Mode
today. The trusted, self-verifying controller executable and signed paired
installer release are still prerequisites; no task is registered by loading
the module.

At request time the controller must require a fresh exact live managed agent,
and the host must distinguish an authenticated maintenance stop from a
user's Quit or Unpair. A stale process descriptor is not permission to
restart the tray; a prior transaction marker alone cannot prove ownership of
a stop. A known in-flight maintenance handoff may restore a verified prior
build only when the user has not canceled it. Otherwise leave the tray
stopped, preserve the verified fallback and report that local repair is
needed. Complete the signed paired-PC update/rollback and power-loss recovery
pilots before wiring this plan to Home Mode.


## Scheduled controller route

The controller's scheduled route checks the exact enrolled, enabled, non-elevated task before calling the Windows lifecycle supervisor. The idle callback rechecks enrollment so a disabled, removed, or changed task prevents switching. The route neither creates a task nor cold-starts a manually quit agent. The caller must still authenticate the installed controller and owner independently and supply trusted idle evidence. This module does not install or activate the controller.
