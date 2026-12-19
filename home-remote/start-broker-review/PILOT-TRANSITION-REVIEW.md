# Home Starter launcher and legacy sign-in transition

Feature branch only. This is not a live installer or rollout switch. Neither
published Cafe nor either frozen Starter payload changed.

## The compatibility blocker

The immutable regular .15 portable BAT
(`9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5`)
still authorizes ordinary HomeRemote
`ff7955a2e2564c3410a7734835abb4183b65dded5108cafd93675e7391012c24`.
Same exact pin at the verified main source. The frozen Starter review needs
`15da56539c9d655946ed15b59358b16017a1b7678c3ae91330e3122a84594a9f`.
Copying a newer add-on into a versioned folder does not change the current
Cafe Settings loader. Changing only the sign-in task also doesn't work:
the old Settings **Start agent** handler uses the old verified package hash
and can switch the task back. Never overwrite the flat add-on or repin the
normal launcher globally for this private pilot.

The candidate launcher adds a separate **Home Starter pilot** Settings
choice. The normal Home Remote button, default pin and updates are
unchanged. The explicit choice checks only the fixed locally staged pilot
bytes; it has no download and no fallback. It imports only the exact
reviewed Setup functions from those held bytes. Test runs, Internet Cafe,
and managed execution are refused. The signed owner-specific policy and
locally scoped consent flow still control enable/Off. The button doesn't
rewrite, register or run a sign-in request, and does not launch any agent.

## Exact sign-in review

`New-CafeHomeStarterPilotTransitionReview` verifies the closed bundle using
the exported `Confirm-CafeHomeStarterPilotPackage`. Its independent inputs
include the exact prior legacy add-on, exact existing task action SHA-256,
full owner/task XML/owner-and-DACL snapshot, current pair tag, private Serve
approval and the exact signed Starter build. The task must be the existing
owned non-elevated root `CafeLauncherHomeRemote` logon task. It preserves
all other task XML and security, changes only the fixed PowerShell
arguments, and proposes exact primary pilot and prior legacy fallback
digests. An absent or foreign task is never invented. Offline validation
can emit a verified stage; it isn't an activation decision.

The disposable transaction adapter holds the exact `Device.json` open
without write/delete sharing, verifies the named bytes again at commit,
and refuses a pending unpair. It models a durable before/after journal and
conditional action-only write/readback. If a write acknowledgment is lost,
it restores the original only if the task still matches its exact proposal.
An unknown third state is not overwritten. It is deliberately restricted to
an offline test profile and has no Task Scheduler adapter or registration.

## Required before a paired pilot

1. Independently authenticate the separate candidate launcher and full
   signed pilot bundle. The existing official .15 portable download keeps
   its exact original bits. Do not use a generic auto-update as the pilot
   trust bootstrap.
2. Verify the owner's ordinary session, same exact unmodified pairing
   file, no CS2/job or running legacy session, and both approved add-on
   hashes. Install the pilot files **side-by-side** only. Preserve exact
   old pinned inputs and keep an independently verified old versioned
   fallback before changing the fixed task action. Don't create a new
   sign-in preference or touch unrelated task settings.
3. After separate explicit local approval, persist the exact route
   journal and compare/re-read the actual owned task while holding the
   paired snapshot and local activity gate. Task Scheduler does not expose
   a true CAS primitive against an external editor. The fixture does not
   prove real task writes, reboot/recovery or general cross-session
   exclusion. Keep the old launcher available for rollback, but do not
   click its old **Start agent** during the pilot: historic copies can
   explicitly reselect their own old pin and change the action. Treat such
   drift as a stop-for-review condition, not a cue to overwrite.
4. Prove exact old recovery, new ordinary sign-in, opted-in armed Quit,
   native Start and durable local Off on a disposable paired Windows
   profile before approving any actual receiving account.

The native PowerShell fixture checks the actual candidate launcher
components and frozen legacy argument renderer, complete XML/ACL
preservation, exact previous-slot fallback, real temporary pairing handle
and replay/failed acknowledgment cases. It does not start a process, invoke
Task Scheduler, contact a backend, or read an existing profile. The separate
package-verification fixture supplies the disposable cryptographic checks.
