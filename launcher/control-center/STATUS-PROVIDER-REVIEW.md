# Control Center status provider review

This source-only provider keeps the existing Id, Component, Version, Health,
Running, Startup and Update row contract used by the WinForms view. Additional
VersionState, ReasonCode, CheckedUtc distinguish an exact verified build from a
local observation, unavailable proof and stale observations. It is not imported
as a loose installed neighbor; a future combined release must include it in
exact canonical bytes of the independently approved single-file companion.

The combined UI calls Get-CafeCenterVerifiedStatus only in a background read-only runspace of
that companion, using its trusted fixed-profile reader and exact controller/Core
entry proof functions. The first paint must show Not checked / Unknown and
must not wait for file hashes, DPAPI, process observation or proof. Use one
bounded probe per refresh, retain no file handles past probe completion, cancel
or defer the result if it exceeds the UI deadline, and label previous observations
stale at 15 seconds. No new network discovery, background service, task writes,
launcher execution, raw portable fallback, pairing data export or updater action.

The current implementation verifies the known current-user Core stable entry
using the existing protected receipt + held bytes (not active runtime proof),
and independently bound Home controller image using the current pair-bound
Control Center receipt + held digest (not controller health or semantic version).
A Core pending entry-maintenance journal or conflicting family evidence refuses
verification. Regular mode never probes Home components. Local AgentStatus is
bounded and a fresh exact PID/start/session match is required before displaying
reported build, readiness or dashboard check-in; these remain explicitly local
observations, not installed runtime verification. Starter files and Off markers
are reported as observed records only, not confirmed retirement/health. Update
status remains Not checked, never Up to date inferred from missing proof.

Remaining proof-specific adapters: exact current semantic Core/Home runtime
selection + retained runtime attestation (avoid starting a desktop or acquiring
exclusive live handoff lock), semantic controller version from a separately
attested owner/pair-bound controller metadata receipt (current schema 1-5 discards
version/source; prior controller baseline is not controller version), and exact
Starter active enrollment, runtime proof and receiver heartbeat under its own
verified authority. Do not promote plain marker/status/presence to verified.
Those producers and bounded background integration must be reviewed before
claiming all components have verified active version/health. The source-review slice is now combined into the revised proof-pinned companion, but no installed version was changed.

## Deep proof producers and background worker (phase 2; source review)

The fixed Core proof adapter parses only the literal AST data of the held,
DPAPI-bound generated stable entry. It never runs that BAT. It requires the
exact five expected closure paths, hashes each held module before import,
validates owner and original independent verifier pins, and calls the actual
existing Read-CoreState / Open-CoreDesktopSlot read-only retained proof route
inside an isolated worker. State digest and recovery journal are checked
before and after proof. Raw/dynamic entry input is refused. It returns a
semantic active runtime version only after exact retained proof succeeds.

The Home controller read-only status producer is intended to run in the
trusted, exact independently bound controller module context. Standalone
verification accepts only the held approved current controller image, signed-in
owner, committed task route and exact current pair. It opens the existing
activity lock without creating files, reads the authenticated selection, releases
the gate during offline retained proof, and reacquires/rechecks the route,
receipt and selected runtime before returning verified active version/digests.
Busy, changed or unavailable evidence is not a stopped/healthy result. For the
live verified controller path, a separate held-Boot read-only producer uses its
existing exact Home runtime handles and current route. It checks the Starter
under its existing update lock and owner/pair/controller receipt, confirmed
selection and exact retained executable proof. Existing protected heartbeat
reader checks the current boot/logon/session/PID/start/executable digest;
absence is only NotConfirmed. Off/pending/legacy evidence is not approval.
These functions do not create enrollment, task, marker, update state or
scoped credential; they are not exported or wired into any existing installed
controller. The standalone Home/Starter positive proof path needs genuine
verified-controller hosted fixtures and integration before release.

Start-CafeCenterStatusJob copies a fixed approved companion function closure to
an isolated runspace. Call it after first paint; fast observation and optional
retained Core proof are separate jobs (IncludeRetainedProof). Poll
Read-CafeCenterStatusJob via a UI timer. It never waits for EndInvoke until
completion, discards stale/deadline/cancel results after 15 seconds and requests
asynchronous stop/drain. No replacement job may overlap stopping cleanup; this
is a UI deadline, not a claim the offline native verifier has already exited.
Actual native isolated worker and cancellation fixtures pass.

Controller semantic version remains unavailable on schema1-5 receipts: the
bound digest identifies the exact approved controller binary but the receipt
never stored its attested tag version/source. A future independently approved
schema metadata upgrade must bind those exact approved coordinates to the
current controller digest and pairing in the same protected receipt, never
infer them from a runtime baseline. New Home controller status route and
companion resource compatibility need coordinated independent proof upgrade.
