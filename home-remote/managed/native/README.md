# Native Home controller dispatch (review)

The fixed Home entry now composes the existing Windows adapters. See [composition, signed inputs and pilot gates](../HOME-CONTROLLER-COMPOSITION.md). The ordinary builder emits an unsigned review EXE only. It never signs or installs it. If the reviewed entry or any fixed dependency is missing, the builder refuses to produce output. Do not rename or approve the inert fixture as a production controller.

The Windows x64 .NET Framework launcher accepts one case-sensitive argument:

| Argument | Embedded entry's Operation value |
|---|---|
| --home-migrate | HomeMigrate |
| --home-sign-in | HomeSignIn |
| --home-desktop | HomeDesktop |
| --scheduled | Scheduled (already in CafeManagedTaskPlan) |

The EXE accepts no caller path, URL, credential or additional flag. No startup alias is defined. The native manifest requests the current token with no elevation; the host rejects elevated administrators, services, and noninteractive sessions. A production executable runs only from the Managed entry's fixed local path, taken from Windows rather than the caller's environment: **%LOCALAPPDATA%\CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe**.

The builder compiles a closed set of reviewed entry and module snapshots as private embedded resources, with their exact byte digests. The host validates all resources before starting PowerShell, rechecks the extracted bytes and holds read locks through the child's exit. Scratch is a fresh, access-restricted current-user directory, not the installed store. The host invokes the fixed Windows PowerShell 5.1 executable via **-File**, not encoded commands or evaluation of caller arguments. It does not bypass execution policy, load PowerShell profiles, or use the caller's module search path or Cafe-specific environment flags. It passes through the script's exit code; dispatcher results are 64 for rejected arguments, 65 for an unsuitable user/session/location, 66 for bad embedded bytes, and 70 for staging or launch failure. No generic recovery commands are evaluated.

The native launcher is only dispatch and transport. The composed entry and adapters check consent, paired Home ownership, trust, and update eligibility. Recovery and real paired-account pilot gates remain. Review any change to the builder's closed dependency names. Use the separately authenticated setup and the [detached controller release preparation](../HOME-SETUP-CONTROLLER-PACKAGE.md) for production approval; the embedded digests detect byte inconsistency, not publisher identity. The user's PowerShell policy may block some scripts; do not weaken it. Any necessary independent code signing is a release concern.

In ordinary non-elevated Windows PowerShell 5.1, run **Test-CafeManagedUpdateHost.ps1**. It compiles only **CafeManagedUpdateHost.Fixture.exe** to a disposable location, exercises each fixed dispatch and rejects extra arguments and a modified resource. The fixture entry/dependency return fixed exit codes only. No real route, installer, credentials, schedule, update, or deployment is involved.
