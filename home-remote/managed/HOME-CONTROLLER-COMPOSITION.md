# Home controller composition review

This wires the reviewed native dispatcher to the Home transaction and its Windows lifecycle and route adapters. It builds an **unsigned review executable**, not a production installer. Do not publish or provision it until the signed-input process, route recovery and paired-account Windows pilot are verified.

## Trust inputs

The native dispatcher is the only supported entry. The PowerShell entry recognizes one exact native-parent path, command line, same Windows owner and session, and re-verifies the controller's pinned production publisher and detached signature before calling the individual operation adapter. All data paths are fixed under the real Windows per-user LocalApplicationData path. No network payload or caller-supplied route, command, signing key, or release path is accepted.

As well as the four existing controller entry files, a separately approved offline setup must stage **Managed\home-setup-input**:

- **home-setup-policy.json** and raw RSA SHA-256 PKCS#1 signature **home-setup-policy.sig**, signed by the independently trusted, public-pin-matched Home publisher.
- **release**: the exact signed Home pair manifest, signature and ZIP.
- **bootstrap**: the independently approved signed matching Home bootstrap bundle.

The signed local policy has exactly: integer **schema** 1; **scope** CafeHomeLocalSetupApproval; **ownerSid** for the existing paired Windows account; **controllerSha256** exactly matching the signed EXE; **legacyLauncherPath** and independently verified **legacyLauncherSha256** for the approved normal Cafe copy; **legacySignInArgumentsSha256** for the exact recognized legacy sign-in command arguments (not a hash supplied from an untrusted task snapshot); **runtimeVersion** for the approved Home pair; and **homeBootstrapManifestSha256**. The policy is local to the authorized account and should not be posted publicly. Production signing and per-PC provisioning are separate; there is no fallback to GitHub main, guessed metadata, the latest arbitrary package, or a runtime-supplied key.

A future generic setup can avoid publisher-signing per-PC data: a single signed release policy can pin the EXE, Home runtime version and manifest digest, Home bootstrap manifest digest, approved legacy BAT/add-on releases, and exact supported task template families. An independently authenticated installer can resolve the local paired launcher after explicit consent, verify the bytes against those published pins, derive the task argument pin from the approved template and verified add-on digest (not the on-disk task alone), and store the resulting local consent and ownership proof in a protected fixed slot. That generic enrollment path is not implemented here.

The only local settings reads are Home mode and whether the existing pairing file and pending-unpair marker are present. The credential file is not opened or edited by the controller. The Home worker's usual authenticated connection is unchanged.

## Operational boundaries and pilot gaps

- **Migrate:** the user must confirm in the controller, quit the old tray normally, close old Cafe windows and leave CS2 idle. Process and desktop checks are fail-closed for unreadable state. The old tray mutex is checked again in the transaction capture/park step; no process is killed. Since the user stopped it intentionally, rollback does not restart it. The candidate reaches the existing verified health gate before Desktop or sign-in route changes. A preexisting Cafe.lnk is not overwritten and an absent sign-in task remains absent. Desktop or task external writers must be excluded during migration. A legacy launcher version cannot be assumed to participate in the managed fence until the disposable pilot verifies its operational boundaries.
- **Desktop:** runs only the existing verified Desktop bridge. It either selects the exact approved legacy launcher before commit or the confirmed managed route later. It never searches another BAT.
- **Sign-in:** uses the verified managed one-shot startup after commit. On successful migration the controller attempts to record the current sign-in baseline without reopening the tray. An uncommitted or interrupted transaction does **not** start a fallback agent from this controller; route recovery must be tested before production and explicit recovery review must take priority over a new install.
- **Scheduled:** invokes only the existing signed, fenced Home update host and its persisted cadence. It creates no schedule and does not start an absent agent. Do not install the separate scheduled-task route until that native production setup step is independently reviewed.

Fixture checks exercise detached signatures and fixed input bindings with inert EXE bytes and an ephemeral test authority. Building in a scratch directory and trying the unsigned EXE there must refuse the wrong install location. Existing transaction and route fixtures test rollback with fakes; they are not proof that a real paired account can migrate, survive an interruption, log out/in, and recover. No production publisher material is used by tests.
