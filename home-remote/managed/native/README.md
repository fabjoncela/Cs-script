# Native Home controller and unsigned release candidate

The controller handles scheduled updates, Windows sign-in, and Desktop launch from a verified committed clean enrollment or the separately verified legacy-route path. Clean setup is driven by the local Install-CafeManagedHomeBaseline.ps1 phases, not the old Settings migration command. The default native build still refuses production output. ControllerPreview is for offline checks only. ReleaseCandidate builds the actual native controller for independent release review and detached manifest preparation; the result is unsigned and cannot be installed. It does not allow deployment, or establish a passed paired Windows install, update, or rollback.

The Windows x64 .NET Framework launcher accepts one case-sensitive argument:

| Argument | Embedded entry's Operation value |
|---|---|
| --home-migrate | HomeMigrate |
| --home-sign-in | HomeSignIn |
| --home-desktop | HomeDesktop |
| --scheduled | Scheduled (already in CafeManagedTaskPlan) |

The EXE accepts no caller path, URL, credential or additional flag. No startup alias is defined. The native manifest requests the current token with no elevation; the host rejects elevated administrators, services, and noninteractive sessions. A production executable runs only from the Managed entry's fixed local path, taken from Windows rather than the caller's environment: **%LOCALAPPDATA%\CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe**.

The builder compiles a closed set of reviewed entry and module snapshots as private embedded resources, with their exact byte digests. The host validates all resources before starting PowerShell, rechecks the extracted bytes and holds read locks through the child's exit. Scratch is a fresh, access-restricted current-user directory, not the installed store. The host invokes the fixed Windows PowerShell 5.1 executable via **-File**, not encoded commands or evaluation of caller arguments. It does not bypass execution policy, load PowerShell profiles, or use the caller's module search path or Cafe-specific environment flags. It passes through the script's exit code; dispatcher results are 64 for rejected arguments, 65 for an unsuitable user/session/location, 66 for bad embedded bytes, and 70 for staging or launch failure. No generic recovery commands are evaluated.

Future composition must implement consent, paired Home ownership, trust checks, slot/route recovery and update throttling itself. The native launcher is only dispatch and transport. Review any change to the builder's closed dependency names. The build checks literal sibling imports in each embedded PowerShell snapshot, including transitive dependencies, and rejects unbundled imports before compiling. This is a packaging check, not evidence that the controller or its route proofs are ready. Use the separately authenticated setup and the [detached controller release preparation](../HOME-SETUP-CONTROLLER-PACKAGE.md) for production approval; the embedded digests detect byte inconsistency, not publisher identity. The user's PowerShell policy may block some scripts; do not weaken it. Any necessary independent code signing is a release concern.

In ordinary non-elevated Windows PowerShell 5.1, run **Test-CafeManagedUpdateHost.ps1**. It compiles only **CafeManagedUpdateHost.Fixture.exe** to a disposable location, exercises each fixed dispatch and rejects extra arguments and a modified resource. The fixture entry/dependency return fixed exit codes only. No real route, installer, credentials, schedule, update, or deployment is involved.

The inert native status fixture also exercises an unnamed, kill-on-close job
for the dedicated read-only status wrapper only. Test-CafeHomeStatusJobProcessFixture.ps1
runs a test-only root/child/grandchild chain and verifies normal completion
and forced termination of that exact test root both remove its descendants.
Other controller routes do not enter this job. No paired PC task, process,
or real status is read by these tests.


The existing Home native route prequalification workflow also runs the exact
inert native status/descendant fixture under a separate disposable
non-elevated interactive Windows account. The trusted hosted supervisor
compiles only the inert fixture from exact tracked sealed source, never
executes it, and grants the new standard user read/execute-only access to
the bounded output. The child verifies its exact digest and inert resource
shape before invoking Test-CafeManagedUpdateHostStatusFixture.ps1, also
used by the ordinary native fixture, which calls the actual descendant
test. It requires the closed native positive/negative grammar, stderr
rejection and actual child/grandchild termination. The ordinary full native
fixture retains its separate dispatch, embedded dependency and wrong-owner
assertions; the hosted prebuilt status test does not claim these ran.
No release candidate, actual Home enrollment or genuine retained runtime
status receipt is produced. A passing fixture is not paired Home
compatibility, activation or release proof.

The read-only native HomeStatus child has its own explicitly redirected and
immediately closed standard input. It never consumes caller input; GUI-hosted
standard-user launches had stalled with an inherited open input handle. The
11-second launch-inclusive native deadline, held resource verification,
execution policy, stdout receipt grammar and any-stderr refusal are unchanged.
The disposable test requires the first cold invocation to pass and also tests
nested job descendant cleanup on normal and terminated wrapper exits. There is
no retry, alternate input mode, actual controller admission or release proof.