# Native Home controller dispatch (scaffolding)

The draft controller dispatches scheduled updates, Windows sign-in, and Desktop launch only when the fixed installed controller matches the publisher-signed route intent and the committed per-user approval. It does not yet implement the initial Windows setup and enrollment. The setup transaction retains the exact signed intent and signature; the controller requires the committed digest and prepared witness before using them. Do not use the inert fixture or this preview as a production controller. The normal build explicitly refuses to emit a production executable. The local session observer checks the documented Windows Terminal Services inventory twice and defers on ambiguity; it is an extra gate, not proof that no legacy worker exists. Use -ControllerPreview only for an offline build check; the filename is deliberately not the installed controller name.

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
