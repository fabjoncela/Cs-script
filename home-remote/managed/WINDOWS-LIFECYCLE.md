
# Managed Cafe Windows lifecycle adapter

This is the Windows counterpart of the offline supervisor harness. It provides the four lifecycle callbacks, but it does not install a task, change a launcher or pairing path, take over a legacy agent, or start anything by import alone. This review build implements the optional handshake in HomeRemote.ps1; the production agent and existing tray/pairing state are not changed by importing this module.

## Enabling a verified managed agent

The bootstrap calls New-CafeManagedWindowsLifecycle -Root <store> -InteractiveIdleCheck <trusted local policy> and gives the returned callbacks to the supervisor. Use 64-bit Windows PowerShell 5.1 in the signed-in owner's session. The real adapter accepts only the fixed per-user CafeLauncher\Managed store. Enablement verifies the migration marker and its publisher fingerprint, Home PC mode, and that the regular Device.json exists, without reading its contents or changing its DPAPI token. The bootstrap idle policy must account for an open managed Cafe launcher, legacy work/hand-off, and full job fencing. The Windows adapter always checks CS2 again in the same session.

The supervisor or managed startup bootstrap must hold the shared activity fence while calling RestartExpected, until the supervisor confirms or defers recovery. Do not use the adapter as an independent remote process launcher. AllowColdStart is for an explicitly proven first migration or managed startup with no legacy agent; don't enable it as a generic way to bypass a missing descriptor. The ordinary supervisor should use the default (do not claim an untracked agent). Migration before its final marker also needs a narrowly scoped bootstrap authority to check readiness, rather than weakening real enablement.

## Exact, local handshake

Only the current signed verified pair is considered. The launcher must retain its pinned agent SHA-256, and the agent must opt in with an exact line consisting of "# CAFE_MANAGED_AGENT_V1". The hidden non-elevated Windows PowerShell bootstrap independently verifies and runs the exact bytes, receiving only the local selection, SHA-256, and a random 32-byte nonce represented by 64 lowercase hex digits. No passwords, tokens, remote actions, or arbitrary URLs are included. It removes inherited CAFE environment flags. Before invoking the agent it waits up to eight seconds for a matching launch record, so a supervisor that crashes mid-spawn does not leave an untracked agent that can accept jobs.

The future agent must accept the explicit startup argument set: -Mode Agent -PackageHash <sha256> -ManagedRoot <store> -ManagedVersion <release version> -ManagedNonce <nonce>. The agent validates all fields and its live process identity against the descriptor before continuing. It verifies that the fixed bootstrap copies of CafeManagedCore.psm1 and CafeManagedMigration.psm1 match the canonical UTF-8/LF source pins embedded in the signed agent and managed BAT; absent, redirected, or modified files do not authorize managed start or jobs. Compatible bootstrap modules must be provisioned separately through the trusted local installer, never fetched from mutable main by the agent. Keep all files below the same fixed local managed store. Don't accept redirected paths, foreign nonce records, or missing/unknown fields. The adapter limits each JSON record to 4 KiB, the agent to 2 MiB, and the launcher to 4 MiB. Descriptor writes are atomic. Files are trusted local state under the signed-in Windows user, not protection against an administrator or that same owner replacing the bootstrap code.

| File relative to managed store | Exact fields, schema 1 |
| --- | --- |
| runtime/agent-launch.json | schema, nonce, buildVersion, agentSha256, pid, processStartedUtcTicks |
| runtime/agent-health.<nonce>.json | All launch identity fields, plus updatedUtcTicks, lastSuccessfulPollUtcTicks, connected, ready, inFlight |
| runtime/agent-stop.<nonce>.json | All launch identity fields, plus requestedUtcTicks, requestId |
| runtime/agent-stop.<nonce>.json.ack | All stop fields plus acknowledgedUtcTicks |

All tick fields are numeric UTC .NET ticks. Connected, ready and inFlight are actual JSON booleans. Agent status should be atomically refreshed by the normal local heartbeat writer. LastSuccessfulPollUtcTicks changes only on a successful authenticated dashboard poll. Health is unacceptable if the file is older than eight seconds or the last poll older than thirty seconds. To confirm a candidate the supervisor additionally checks the new process/ticket and the successful poll after the restart request. While selected but unconfirmed, the managed agent may make its ordinary authenticated poll with ready=false and no permissions, must not claim/execute jobs, and must report ready=false and inFlight=false; otherwise the adapter rejects its health.

The parent validates the exact encoded bootstrap command, executable path, Windows SID, Windows session, PID, and process creation ticks for every recognized process. A missing process and an unreadable/mismatched live PID are different; neither grants an ordinary scheduled run authority to restart it. Matching one file, an executable name, or a PID is not enough to authorize a stop.

## Graceful stop and remaining wiring

A recognized process is asked to stop only when a fresh matching snapshot proves no in-flight work and the idle policy still succeeds. The candidate must be compatible before this request is written. The agent should accept its own bound stop record only while idle, freshly requested (for example within 30 seconds), and exit without unpairing. An agent ignores old or foreign stop messages. The parent waits at most twelve seconds for exit plus bounded identity checks, allowing the existing six-second heartbeat request to finish, and does not kill a process, guess at stale identity, or start a second agent after timeout. A failed agent that is alive but never reveals a trustworthy idle snapshot requires local recovery rather than forced termination. Do not delete previous verified files or modify the existing task to recover that case.

Remaining before production: a trusted bootstrap for startup, task and shortcut migration with coordinated legacy hand-off; the optional pinned desktop-session-backed Open Cafe bridge and production idle wiring; publisher key provisioning and signed eligible release; live paired Windows acceptance. Existing installed agent, UI, paths, task, dashboard, and pairing remain untouched by these offline tests.

Run Test-CafeManagedWindowsLifecycle.ps1 and Test-CafeManagedAgentHandshake.ps1 in Windows PowerShell 5.1. It produces disposable correctly signed packages and simulates process records and graceful exit. The test verifies loader syntax, nonce binding, maintenance-only health, no takeover or stop of unknown/stale/busy processes, and safe timeout. It never launches the fixture agent or a native consumer application.

A signed agent must support CAFE_MANAGED_STOP_ACK_V1 before maintenance. Its
worker acknowledges the fresh random request only when it wins arbitration
with manual Quit and has no active action. The exact identity, nonce, challenge
and timestamps must match before the parent may replace the exited process.
Only the same adapter invocation may carry that acknowledgment into immediate
rollback if the native process start definitively returned no process. Missing
or stale descriptors, unacknowledged exits, and ambiguous process creation
fail closed rather than overriding a normal Quit. A later scheduled run cannot
reuse the old disk acknowledgment. Migrate an older signer-approved baseline
through a separate local setup before enabling the updater.

## Separate Home sign-in launch permit

The independently authenticated local Home sign-in controller can invoke
Start-CafeManagedHomeAgentAtSignIn only for an already committed, signed
managed pairing, with the expected SID and independently approved publisher
fingerprint. The per-user, non-elevated controller verifies its own closure
before import and supplies the local desk/legacy-idle policy. The Windows
adapter also checks Home mode, pairing presence, pending unpair and CS2.
The entry derives its actual Windows logon SID from the current token and the OS boot timestamp from Windows, not
caller-supplied or dashboard identifiers.

The first successful call records the current logon baseline without starting
or stopping the agent. A later distinct sign-in reserves that session before
spawning the verified selected agent. It refuses an existing or unknown
tracked process and never attempts a stop. Each boot/logon SID pair keeps its own
receipt so a second task execution, a normal Quit, or an uncertain start
cannot trigger a duplicate. Failures do not modify pairing or the task. A Windows logon SID that repeats after a reboot gets a separate receipt, and
missing OS boot or token identity fails closed.
LaunchRequested is a bound process/descriptor result, not a successful
dashboard check-in.

The existing maintenance host and Quit behavior are unchanged. This is not the
native sign-in task writer or the migration's legacy transition bridge. The
authenticated installer and a disposable Windows sign-out/sign-in pilot remain
required before connecting this entry to the existing owned logon task.

## First managed baseline candidate

The locally authenticated Home installer may call
`New-CafeManagedWindowsMigrationCandidate` only after acquiring the verified
activity lease and proving the old agent is idle and cannot claim a new job.
The adapter starts only the signed unconfirmed selection. It binds a native
nonce and actual process identity to the migration coordinator's separate
challenge and accepts only a fresh authenticated check-in with no readiness or
in-flight job. The candidate receives no dispatch until migration commits.

On rollback the adapter requests an acknowledged stop of that exact candidate;
it does not force a stop or relaunch the old agent. An uncertain process result
requires local recovery. The controller still owns the legacy-route policy,
route journal and pairing preservation; this adapter does not install a
Windows task, write a shortcut, select a publisher, or run from Cafe Settings.

## Fresh sign-in observation

The consumed request records the new Windows logon SID, boot, session, launcher version, verified agent digest and a per-request nonce before process creation. LaunchRequested still means only that Windows accepted the exact process start. Get-CafeManagedHomeSignInCheckIn is read-only and checks the current non-elevated owner token, a distinct logon, the consumed request, the independently verified current release, the exact live process, and a fresh successful dashboard poll from that process. An old receipt, lost or uncertain start, duplicate session or ordinary Quit cannot report success or trigger a retry. This does not prove both Windows routes, replace the independent commit and worker witnesses, or authorize installing a sign-in task.

After a bound Home migration, the Windows lifecycle also refuses an update or rollback candidate without the owner-wide worker lock. Keep a compatible signed fallback.

Run Test-CafeManagedNativeExitWitness.ps1 in Windows PowerShell 5.1 to verify real process-handle evidence with a disposable child. The native updater acquires the handle before asking its verified worker to stop and retains it through the bounded wait. A missing or reused PID is not proof of exit; the matching worker acknowledgement is still required. This does not prove legacy-agent retirement or the absence of another Windows session.
