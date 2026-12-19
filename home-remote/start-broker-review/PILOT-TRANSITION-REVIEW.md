# Home Starter launcher and legacy sign-in transition

Opt-in pilot review only. This is not a released installer or rollout
switch. Neither stock Cafe nor either frozen Starter payload changed.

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

The separate [pilot Settings host](Open-CafeHomeStarterPilotSettings.ps1)
is not imported or offered by the normal BAT. It must be independently
authenticated, run explicitly in ordinary Windows PowerShell 5.1 STA, and
given an explicit Enable or Disable choice; the compatible agent must
already have been provisioned from the separately verified private bundle.
The host holds and verifies the exact approved local agent file, imports
only the fixed Setup functions, and loads the canonical Windows PowerShell
Security module by absolute system path before opening any Settings offer.
The signed owner-specific policy and default-No local confirmation still
control enable/Off. This host never launches an agent or rewrites a task.
The signed agent source is stored separately as
[`pilot-agent/HomeRemote.ps1`](pilot-agent/HomeRemote.ps1); the normal
launcher, Home add-on pin, downloads and managed release remain unchanged.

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

1. Independently authenticate the separate Settings host and full
   signed pilot bundle. The existing official .15 portable download keeps
   its exact original bits. Do not use a generic auto-update as the pilot
   trust bootstrap.
2. Verify the owner's ordinary session, same exact unmodified pairing
   file, no CS2/job or running legacy session, and both approved add-on
   hashes. Install the pilot files **side-by-side** only. Preserve exact
   old pinned inputs and verified versioned fallback. Don't create a new
   sign-in preference or change the existing task during the first pilot.
3. The read-only receiver keeps the existing task on the verified old agent
   as rollback. The exact route-journal fixture above is a model for a
   separate future change, not the first pilot: Task Scheduler has no true
   conditional commit against an external editor, and real task writes,
   new sign-in behavior and cross-session exclusion are not proved here.
4. Prove independently authorized, same-logon opted-in armed Quit, native
   Start, durable local Off and the unchanged prior fallback before a
   wider rollout. No automatic startup is part of this pilot.

The native PowerShell fixture checks the actual standalone Settings host
components and frozen legacy argument renderer, complete XML/ACL
preservation, exact previous-slot fallback, real temporary pairing handle
and replay/failed acknowledgment cases. It does not start a process, invoke
Task Scheduler, contact a backend, or read an existing profile. The separate
package-verification fixture supplies the disposable cryptographic checks.
