# Dormant Home Starter receiver

This feature-branch source is for the independently authenticated receiving
controller. It is not a released installer. There is no task writer, service,
startup preference change, process creation, pairing reset, dashboard request,
automatic activation or enrollment in this module.

The receiver checks the receiving ordinary interactive Windows owner/logon,
unlocked unambiguous session, absence of CS2, and an exclusive reservation
of the existing Home Agent session mutex. Even an existing unclaimed agent
mutex is refused. It accepts only paired legacy Home Mode with no managed
store (including incomplete or redirected state) or pending unpair. It compares the complete current
owned logon task XML/owner/DACL digest and its prior action digest, confirms
the exact recognized prior versioned route, and holds the old signed-off
add-on and exact current `Device.json` against writes or deletion through
publication. It does not decrypt the paired credential. A missing, queued,
running or unfamiliar task, active/uncertain Windows session, or nonmatching
pairing or prior fallback refuses installation. The checks do not observe
an arbitrary server-side queued job; the current no-worker reservation
prevents a local job running. Any paired pilot still needs verified idle
dashboard and Windows evidence.

Windows may omit `RunLevel` from the stored task XML even though the native
task principal reports integer `LeastPrivilege` (0). Only that exact default
is accepted, and only when the native principal also agrees on interactive
logon and the approved owner. The receiver adds the explicit default to a
disposable validation view, then applies the existing strict route checks.
It continues to pin the original XML/owner/DACL snapshot and rechecks it;
no normalization is written and the explicit and omitted snapshots have
different digests.

The independently approved source passes
`Confirm-CafeHomeStarterPilotPackage` in offline scratch first. The receiver
holds and re-verifies the closed inventory, signed native capability and
separate owner/pair/origin policy before it copies anything into the
receiving profile. It re-verifies the copy in a unique same-volume stage,
writes a private immutable intent journal, and atomically moves the new
versioned add-on and then the whole `StartBroker` subtree into absent
names. Rechecks occur between moves. The prior task stays on the old exact
version. Neither prior pairing, previous package nor existing StartBroker
subtrees are overwritten. The journal records only identity digests and
asset hashes, not credentials or the pairing file. The fixture's old add-on
may be inert; a local test can instead supply the exact public legacy source
bytes from an independently verified offline file.

An uncertain attempt leaves the journal for review, never blindly retries
or replaces an existing name. Before a broker has been published, if the
new versioned agent is still the exact file and no broker now exists, the
receiver tries to roll it back using the validated Windows file handle.
It cannot remove a different file by name. If a broker already exists or
its directory publication was uncertain, preserve it and receipts for
review; do not recursively delete it. No restoration of Task Scheduler
state is necessary because it is not altered.

## Separately supervised same-logon pilot

1. Authenticate the receiving controller, candidate private launcher,
   independently approved signed package with owner-specific approval, and
   exact previous add-on. The receiver source does not establish trust in
   itself, and neither public Cafe update nor a dashboard reply is such
   authority. Real artifacts, installation approval and tested rollback
   remain prerequisites. Do not publish receiving SID/pair/Serve evidence.
2. After dormant receipt readback, use the separately approved Home Starter
   Settings action for exact local **opt-in**. It may enroll its scoped
   bearer only with explicit local consent; dormant provisioning did not
   do so. Require idle local and backend readback before each later action.
3. In a supervised same-logon pilot, independently launch only the fixed,
   exact verified prepared Starter under the ordinary unlocked paired
   Windows owner. First use the exact compatible pilot agent, prove explicit
   armed Quit, claim once, bound readiness and local Off. Do not use the
   old Settings **Start agent** button to start the pilot. The ordinary
   Windows sign-in task remains on the prior verified add-on as rollback.
   No scheduled repeat, permanent startup, remote arbitrary command,
   automatic return after Quit, or task transition is part of this pilot.

The native Task Scheduler API has no conditional commit against another
editor. This path intentionally takes the old action as a read-only
invariant rather than offering fake atomic task replacement. Native fixture
tests use disposable RSA approval, real filesystem, and an unregistered
Task Scheduler definition to corroborate the omitted default; the transaction
task/idle probe is synthetic. They neither read a live task/profile nor run
an agent.
