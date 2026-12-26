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

## Disposable Home Desktop staging comparison

In Windows PowerShell 5.1, build the full-bundle benchmark with
`-Fixture -DesktopStagingFixture -DesktopStagingWorkers 1`, then build it
with 2, 4 or 8 workers into separate new output directories. This mode
replaces only the embedded controller entry with a fixed inert PowerShell
script and retains the 39 original controller modules. The script checks
that all 40 staged files deny write access when the child starts.
It does not import the real controller or open a runtime.

Run each `CafeManagedUpdateHost.Fixture.exe --home-desktop` in the same
ordinary Windows session with standard output redirected. A successful
sample reports the bounded native stage duration as
`CAFE_FIXTURE_STAGE_MS=<integer>` and exits 23 after the inert child
confirms the held files. Use an outer stopwatch only for host-to-fixture
exit timing. Rotate launch order across worker counts and run a separate
warm-up for each build. These measurements cover the native stage and inert
child; they do not measure enrolled Home startup or first Dashboard paint.

The parallel path is opt-in for benchmark and review executables. It runs the
same path validation, exact resource comparison, and read-only sharing
checks for every resource. It joins the workers before starting the
child or disposing any held files, even on failure. The benchmark output
has no controller maintenance capability and cannot be promoted as a
controller.


### Real controller entry review pair

A local sequential reference uses the standard builder with
`-ReleaseCandidate -ControllerVersion <test-version>`. Add
`-DesktopStagingReview` for the eight-worker Home Desktop variant. Use the
same source, explicit version, and fresh output directories. Both variants
embed the real controller and the same 41-resource inventory. The review
variant has a distinct `UnsignedDesktopStagingReview` result. The standard
release job still requires `UnsignedReleaseCandidate` and does not enable
the review switch. The executable keeps the normal installed path and
owner requirements and the controller keeps the runtime proof and launch
gates. This local build mode does not confer attestation or enrollment.

The separate `cafe-home-desktop-staging-fixture.yml` PR-only workflow compiles
only the four inert fixture bundles in sealed disposable scratch and runs
those exact digests under an independently verified ordinary loaded Windows
profile. Each worker setting 1, 2, 4, and 8 must produce exit 23 with an
exact bounded stage timing after all 40 file write-sharing checks. It also
requires unique embedded-resource tamper refusal (exit 66, no stage/child
boundary), exact helper collision ownership preserving the foreign sentinel,
and the actual native RunVerified exception cleanup without child launch.
The held-file and cleanup assertions are not bypassed to collect timing.
This is a disposable inert staging test, not an enrolled Home Explorer A/B,
not an attestation, and not permission to publish or deploy the review mode.