# Shared verified Cafe entry

Draft only. Nothing here provisions a PC, installs a task, fetches an update, or publishes an artifact.

## Distributions

- **Internet Cafe:** `Release-Package.ps1 -CoreOnly` produces `cafe-core-runtime.zip` and its signed manifest (schema 2, distribution `InternetCafe`, tag `cafe-core-runtime-v<VERSION>`). The only ZIP entry is `cafe.bat`; neither signing nor staging needs `HomeRemote.ps1`. An enrolled account with no device settings defaults to Internet Cafe.
- **Home PC:** The existing `cafe-home-runtime` schema 1 bundle and defaults are unchanged. It binds the BAT and its matching agent. The desktop path requires explicit Home mode and separate Home migration approval with the same publisher fingerprint. The desktop marker alone does not enroll or pair the agent.
- The package and store verifiers require the expected distribution, an RSA signature on the exact manifest bytes, a matching ZIP digest, an exact file set, matching payload hashes, and a consistent version marker. They do not accept the other distribution as a fallback. In a core-only slot no agent file may be present.

## An installed account

New BAT copies, including renamed copies in Downloads, look for the same per-user approval marker and confirmed version under `%LOCALAPPDATA%\CafeLauncher\Managed`. The BAT checks the pinned resolver under `Managed\shared-bootstrap\<sha256>.ps1`; the resolver checks its own content-addressed core module and approved publisher fingerprint, then retains the desktop lease while running verified BAT payload bytes. Shared generations are immutable siblings: preprovision a new generation without replacing its predecessor. A first-generation managed BAT can then open a compatible, confirmed later payload using the original verifier. A damaged, unconfirmed, mismatched, or busy installation does not fall back. A never-provisioned BAT still runs normally. A test BAT uses its adjacent test entry and never opts in. Pre-existing BAT copies cannot retroactively gain the new entry code.

Neither the BAT nor the archive enrolls a public key or creates the launch marker. Before enrollment, a separately trusted installer must establish the publisher key and a verified confirmed package. For an owner-approved key, `New-CafeManagedBootstrapBundle -SharedEntry` signs exactly the resolver and core module, and `Install-CafeSharedEntryGeneration` verifies and adds those files without activating a runtime or setting the launch marker. Removal of the whole store is indistinguishable from a never-provisioned account to a portable BAT. A managed profile cannot switch mode from Cafe Settings until provisioning for the other distribution can be done as a safe transition.

## Still required before rollout

Build and test the trusted first installer and launch-time core-only updater, including an offline launch, recovery after interrupted provisioning, a Start menu shortcut, and rollback. Keep Internet Cafe free of the Home Agent, scheduled update tasks, and background polling. Keep the signed V1 selection format readable by older installed generations; do not remove generations still needed by distributed BATs. Home shortcuts and the phone handoff already hold the lease: their child verifies the signed payload and runs it directly, rather than reacquiring the lease in a BAT child. Pilot with an isolated Windows profile, then verify a paired Home installation separately before any production signing or publishing.

Run `launcher/managed/Test-CafeSharedEntry.ps1` in Windows PowerShell 5.1. It tests the actual BAT entry and test wrapper using harmless payloads, temporary profiles, and disposable signing keys. It rejects tampered generation artifacts and runs the intended payload through a saved first-generation BAT after a legitimate second generation and rollback. The Home handoff test executes a harmless signed payload through both the desktop and remote process paths. It does not contact a live dashboard or use any production trust material.
