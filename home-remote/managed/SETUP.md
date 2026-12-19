# Managed Cafe Settings setup preflight

This is a local validation and route-transaction helper, not an installed Settings action. It does not call COM, Task Scheduler, the dashboard, GitHub, or the launcher. No real Desktop or sign-in entry is written by this module. Its tests use disposable signed fixtures, a filesystem journal under a temporary root, and in-memory stand-ins for the two Windows routes.

## Preflight

`Test-CafeManagedSetupReadiness` accepts the known paired production launcher, the identical current launcher source, the local release directory, the independently supplied public-only publisher XML plus its SHA-256 fingerprint, an `IsEligible` callback, and `-ExplicitConsent`. The actual Settings host must check Home Mode, current owner/session, trusted caller and stable sign-in ownership before returning true. A test build, unpaired portable copy, or Internet Cafe mode must not enter setup.

The preflight reuses migration/core to validate the publisher, signed exact pair, BAT/add-on pin and the non-downgrade rule in a disposable store. No activity lease can be obtained and preflight cannot create a candidate, launch a process or publish routes. The compatible signed pair declares both `# CAFE_MANAGED_LAUNCH_V1` and `# CAFE_MANAGED_AGENT_V1` in the first 32 lines. `ReadyToPrepare` is not installed or migration-ready by itself. The real migration must verify these inputs again under the trusted bootstrap, not trust an old preflight result.

## Route transaction

The trusted local migration host may use `Publish-CafeManagedSetupRoutes` as its `PrepareRoutes` callback, passing the candidate selected by core, explicit consent, and its actual pre-held `activity.lock` lease. Only the exact unconfirmed verified managed candidate qualifies. The advisory preflight does not authorize the mutation. The host must already have checked fresh candidate health with the migration coordinator.

The route adapter is instantiated locally, never from a release, remote job, or browser. It handles two fixed identifiers only: `Desktop` (one recognized Cafe shortcut) and `SignIn` (the existing user's recognized Cafe task action). `ReadRoute(name)` returns a canonical Base64 byte snapshot or null for no entry; `PlanRoute(name,before)` returns the exact desired local transition-route bytes; `CompareAndSetRoute(name,expected,replacement)` compares and updates only that owned route and returns Boolean success. The existing task's user, trigger, run level, enabled/disabled status, settings and other actions must not be changed. An absent sign-in entry stays absent. The production writer must validate its resource identity and each allowable payload, even during recovery; the module does not deserialize generic commands into Windows.

`setup-routes.json` records the exact before/after snapshots before either write. Keep the journal in the private per-user managed store; snapshots may contain local paths and should contain no token, secret, or password. A failed write restores only values still matching this transaction, in reverse order, by compare-and-set. If another program/user changed a route, do not overwrite it: keep the journal and return `RecoveryRequired`. Reopening with `Repair-CafeManagedSetupRoutes` and the same activity fence can recover from interruptions. Before the marker it restores old values; after a valid marker it only retires the journal if the prepared values still match. Never overwrite an unknown task/shortcut or recreate a missing pairing.

## Blockers before attaching a real Settings control

1. Install the bootstrap through an independently authenticated distribution that pins the expected modules and publisher fingerprint in the local Windows setup. The release ZIP contains only BAT/add-on and must not supply or replace its own bootstrap/trust anchor.
2. Supply a trusted current-user Windows writer that can snapshot/compare/restore the exact owned `.lnk` and Task Scheduler action under the shared gate, leaving sign-in preferences untouched. Validate ownership before rewriting; unrelated routes aren't covered by this consent.
3. Implement and test the **transitional** bootstrap route. A route prepared before `migration.json` must still use the recognized legacy installation; after commit both routes use the confirmed managed pair. `Start-CafeManagedDesktop.ps1` is managed-only and cannot serve as the precommit transition shim as-is. The candidate agent launch must use the fixed managed root, independently pinned Core/Migration modules, a fresh `runtime/agent-launch.json`, and exact signed version/hash/nonce/process health. No bootstrapping or agent process registration is provided here.
4. Exercise real paired-PC migrations, without changing the original pairing or opted-in actions. Test every crash window, task/shortcut ownership conflict, Windows sign-in, active jobs and CS2, and old-path recovery on a failed migration before enabling scheduling or publishing a baseline.

Run `powershell.exe -NoProfile -File ./home-remote/managed/Test-CafeManagedSetup.ps1`. Tests simulate fail-before-write, fail-after-write, interrupted setup, preexisting absent startup, drift, success, and review-only validation. Fixture keys are disposable; no owner's key or actual Windows route is used.

## One-time consent for silent Home Agent updates

Only a trusted installed Home controller may call the scheduling adapter in
CafeManagedTaskApply.psm1. Call Install-CafeManagedHomeUpdateTask with
RequestConsent from the explicit local Settings/setup action. The older
HomeUpdateOptIn switch is for controllers that have already captured this
specific approval in the current interactive Windows session. Do not use
pairing, an ordinary update approval, or a dashboard action as consent.

The adapter checks the current non-elevated paired user, signed managed
pair and migrations, exact controller executable digest, and compatible
agent before prompting. No is the default. A recognized existing enabled
task returns AlreadyConfigured without asking or rewriting it. A conflicting
or unreadable task needs review. The controller and enrollment evidence are
rechecked before the create-only registration; registration is read back.
There is no password, elevated service or changes to pairing. The task
triggers at Windows sign-in in the paired account and checks periodically.
The verified update host applies its own cadence, idle/CS2/claim fences,
health checks, and rollback without a per-update prompt.

Test with home-remote/managed/Test-CafeManagedTaskApply.ps1 and the offline
task plan fixture. They do not register a real task. The trusted Windows
controller, its certified first install and paired migration must still be
released and tested together before this can be enabled. This consent is
for the Home Agent only, not the Web Runner or Internet Cafe launcher.

### Desktop transition selection

The authenticated local controller can call
Get-CafeManagedHomeDesktopTransition with its owner check and independently
approved publisher and legacy launcher hashes. An absent or corrupt journal,
corrupt marker, confirmed candidate without the marker, or inaccessible state
requires recovery; it never opens an arbitrary fallback. A prepared journal
can expose only the exact verified legacy BAT under both a read handle denying
writes and the shared activity fence. The trusted native bridge keeps those
handles for the synchronous legacy launch, suppress self-update for that run,
and releases both on every outcome. After a valid commit, the selector returns
ManagedReady only; release the selection fence and call the pinned managed
Desktop shim, which independently takes its own leases and revalidates the
confirmed runtime. The selector never runs apps or changes Windows routes.

The signed controller, native route writer, actual desktop/sign-in bridge
entry points, and candidate health/migration on a disposable paired PC remain
separate steps. The setup fixture verifies the journal state, held locks,
pinned legacy bytes, interrupted migration and lost-marker cases without
reading any paired PC data.

### Native Desktop bridge

The independently authenticated local Home controller can import the reviewed
CafeManagedHomeDesktopTransition.psm1 dependency closure and call
Invoke-CafeManagedHomeDesktopBridge with the expected owner SID, publisher
fingerprint and exact legacy BAT digest. The entry is non-elevated, current-
user Home-only, and refuses pending unpair. Pairing is checked only for
existence. Precommit, keep both handles until a fixed hidden CMD executes the
verified legacy BAT (with its self-updater suppressed). After commit, use
the existing signed managed launcher and let it acquire and revalidate its
own locks. No portable fallback after marker loss.

Test-CafeManagedHomeDesktopTransition.ps1 exercises both native launch paths
using harmless scripts and a disposable signed candidate. It never reads a
paired config, creates a Desktop shortcut, registers a task, or runs real Cafe.
The native shortcut writer is separate (below). It and the sign-in bridge
still need the signed Home controller. Core installer and ordinary Home routes
are unchanged.

### Home Desktop shortcut action adapter

`New-CafeManagedHomeDesktopShortcutRoute` supplies the **Desktop** side of
the route journal to the authenticated, non-elevated local Home installer.
Compose its three callbacks with the **SignIn** callbacks by route name. The
Desktop route is fixed to `Cafe.lnk` in the paired user's actual local
Desktop directory. It points to the exact authenticated
`Managed\entry\CafeManagedUpdateHost.exe --home-desktop`. The controller must
launch the verified legacy route before commit and the confirmed managed route
after commit; a plain BAT or a downloaded URL is not a substitute.

Planning creates and verifies a native Unicode Shell Link in the managed
store and records its exact bytes in `setup-desktop-link.bin`, protected for
the current Windows account and bound to this target, desktop path, and
controller digest. No final Desktop link is written by planning. Apply holds
the verified controller file and uses a same-directory create-only move; a
preexisting link is never replaced. Rollback requires both the matching
journal snapshot and that locally protected proof. It compares the exact link
bytes through a handle that blocks writes and replacements, then marks that
same file for deletion (no delete by name) and refuses reparse points and
hard links. If proof or route has changed, stop for recovery, don't recreate
or remove it. If an existing `Cafe.lnk` blocks setup, leave it untouched and
tell the owner why.

Native Windows fixtures exercise reading a Unicode space-containing target
through the Shell, create-only publication, exact rollback (including when
the target changes), proof corruption, concurrent replacement, locks,
redirected paths and a shared hard link. Fixtures use a disposable test
directory, not the real Desktop or pairing. The managed sign-in controller,
installer composition and disposable-account pilot are still separate.

### Existing sign-in task action adapter

`New-CafeManagedHomeSignInTaskRoute` in
`CafeManagedHomeSignInTaskRoute.psm1` supplies the **SignIn** side of the route
journal. It is not an installer or startup command. Only the independently
authenticated local Home installer may construct and compose it with the
Desktop adapter while holding the setup fence and with explicit consent.
It also needs the paired user's independent pin of the **verified exact
legacy Arguments string** (SHA-256 of UTF-8) and the authenticated installed
controller executable hash. Never derive the legacy pin from the journal or
whatever task happens to be present.

Only the existing root `\CafeLauncherHomeRemote` task is eligible. The
adapter checks the real non-elevated interactive user's SID, the task owner,
principal and per-user logon trigger, and the exact legacy PowerShell action.
An absent task stays absent. The desired action is the fixed local
`Managed\entry\CafeManagedUpdateHost.exe --home-sign-in`; its bytes are
pinned while planning and applying. No user/password, new task, task start,
pairing change, or legacy Run-key write is performed. The full snapshot stores
task-definition XML and owner/group/DACL, not a generic command. Only
Command and Arguments change; enabled status and other task data stay as
they were. Rollback validates both directions independently and can restore
the exact old action even if the new controller has been damaged.

Windows Task Scheduler does not provide atomic compare-and-swap against
external editors. The writer compares the exact known state again immediately
before an existing-task action-only update and then reads it back; conflicts or
unknown post-write state stay in the route journal for review. No concurrent
administrator or other task editor should be operating during migration.
This implementation was verified with native Windows PowerShell and a fake
scheduler object, not using an actual task write. The writer does not set any
security descriptor or try to read audit policy requiring elevated permissions. Validate scheduler
XML/descriptor round-trip and sign-in on a disposable Windows account before
connecting it to the paired PC. Do not route a task to the controller before
its verified **precommit legacy / postcommit managed** sign-in dispatcher
exists and passes pilot tests.
