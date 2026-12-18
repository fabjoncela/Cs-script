# One-time Home PC migration (offline integration)

`CafeManagedMigration.psm1` coordinates an explicit migration using a trusted Windows host adapter. The coordinator and fixtures are local; there is no installed adapter, Settings button, Desktop shortcut, task, deployed agent change, public release, or automatic updater here.

## Where state belongs

- The production adapter must pass the fixed per-user `%LOCALAPPDATA%\CafeLauncher\Managed` root. GitHub, the ProDesk, and a phone command cannot choose it.
- Existing Home Remote pairing, selected actions, and user data remain in `%LOCALAPPDATA%\CafeLauncher\HomeRemote\Device.json` and other existing CafeLauncher paths. Migration must not decrypt, copy, rewrite, enroll, or revoke pairing. The adapter may inspect local eligibility without reading the token.
- Provision a separate local public-only RSA XML and its lowercase SHA-256 fingerprint via authenticated setup, independent of the release files and ProDesk. Migration validates the fingerprint before writing the key, respects an existing identical pin, and will not replace a key. Never supply a private key on the PC. The baseline release is staged with `Stage-CafeManagedRelease`, must not be older than the paired BAT, and cannot choose its own key.
- `migration.json` is the atomic routing commit record, not the active-release pointer. It contains only `{schema:1,publisherKeySha256:<hash>}`. Until written, both launch routes are legacy even if a candidate pointer already exists. Afterward, both resolve the same signed confirmed managed BAT through `Get-CafeManagedLaunchSelection`. Once the installed bootstrap knows the PC is migrated, call with `-RequireManaged` to fail closed if the marker is missing. A corrupt key, marker, BAT, or unconfirmed managed pointer must not select a portable build instead.

## Host contract before wiring

`Invoke-CafeManagedMigration` takes the fixed root, locally paired `LegacyLauncherPath`, the current `SourceLauncherPath` (must be that same production path), the independent `PublisherKeyPath` and `PublisherKeySha256`, local `ReleaseDirectory`, a `HostAdapter` table, and explicit `-ExplicitConsent`. Cafe test mode and a portable copy not already selected by the paired window cannot migrate. The caller must keep normal PowerShell warnings, paths, credentials, and callback output out of remote Activity.

| Adapter key | Must do |
| --- | --- |
| `IsEligible(oldPath)` | Return Boolean true only from the trusted local settings flow for the paired Home PC, current owner/session, expected verified bootstrap and matching production launcher. Check Home Mode, existing pairing, startup ownership, and no disable/unpair pending. Recheck live state each time. |
| `TryEnterFence(root)` | Return an exclusive `IDisposable` shared job/switch lease, or null. The old agent, candidate, local launch paths, and updater need the same no-new-work contract; a separate mutex not held by the old worker is insufficient. |
| `IsIdle()` | Return Boolean true only when CS2, a Cafe launcher session, and any job or local state-changing action are idle for the handoff. The known settings window initiating migration can be excluded when it cannot issue further actions. |
| `StartCandidate(candidate)` | Briefly suspend the recognized old agent without interrupting a job. Start only the verified `AgentPath` in candidate/check-in-only mode using existing pairing and return a fresh process identity (PID plus creation identity). Never register a candidate as the production startup entry point before the local health check. Keep callback nonblocking. |
| `ReadCandidateHealth(candidate, identity)` | Return null while pending. Then return exactly `{ProcessIdentity, Version, AgentSha256, Nonce, CheckedIn}` with values from a fresh check-in of that process, tied to the passed challenge including version and digest. Fresh readiness cannot be inferred from an old dashboard online dot. Enforce bounded, nonblocking I/O; coordinator times the poll but cannot interrupt arbitrary adapter code. |
| `PrepareRoutes(oldPath, candidate)` | Return Boolean true only after both Desktop and agent shortcut/bootstrap actions point to the same trusted resolver and sign-in configuration remains safe. Before the marker, both must still resolve legacy. Snapshot old task and shortcut so this is reversible, retain trigger/principal/preferences, and leave unrelated shortcuts alone. |
| `RestoreLegacy(oldPath, candidate)` | Stop only the recognized candidate, restore prior task and shortcut bytes/actions as needed, and resume the original exact agent while the lease is held. Do not alter pairing/allowed actions; return Boolean success. |

The coordinator holds the lease from the final idle check through health, confirmation, terminal marker write or restoration. A failed initial activation has no earlier managed release to roll back to. Its staged files/pointer remain quarantined without the routing marker, and no supervisor should act on that store. Do not retry or delete a pointer automatically. `RecoveryRequired` and `RestoreRequired` are explicit local recovery outcomes; retain the original launcher and inspect the failed adapter without re-pairing. The production host still needs a crash-recovery policy for its task and processes before pilot use.

## Windows verification

Run `powershell.exe -NoProfile -File ./home-remote/managed/Test-CafeManagedMigration.ps1`. The fixture uses synthetic pairing/sign-in, a disposable signed release, and simulated runtime callbacks. Test real task/shortcut handoff, exact-version check-in, interrupted transition recovery, and a real paired Windows PC only after implementing the trusted host adapter and shared job fence. Publishing a runtime release or provisioning the actual owner's publisher key is separate work.
