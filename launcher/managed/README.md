# Shared verified Cafe entry

Draft only. Nothing here provisions a PC, installs a task, fetches an update, or publishes an artifact.

## Distributions

- **Internet Cafe:** `Release-Package.ps1 -CoreOnly` produces `cafe-core-runtime.zip` and its signed manifest (schema 2, distribution `InternetCafe`, tag `cafe-core-runtime-v<VERSION>`). The only ZIP entry is `cafe.bat`; neither signing nor staging needs `HomeRemote.ps1`. An enrolled account with no device settings defaults to Internet Cafe.
- **Home PC:** The existing `cafe-home-runtime` schema 1 bundle and defaults are unchanged. It binds the BAT and its matching agent. The desktop path requires explicit Home mode and separate Home migration approval with the same publisher fingerprint. The desktop marker alone does not enroll or pair the agent.
- The package and store verifiers require the expected distribution, an RSA signature on the exact manifest bytes, a matching ZIP digest, an exact file set, matching payload hashes, and a consistent version marker. They do not accept the other distribution as a fallback. In a core-only slot no agent file may be present.

## An installed account

New BAT copies, including renamed copies in Downloads, look for the same per-user approval marker and confirmed version under `%LOCALAPPDATA%\CafeLauncher\Managed`. The BAT checks the pinned local resolver; the resolver checks the pinned core module and approved publisher fingerprint and retains the desktop lease while running verified BAT payload bytes. A damaged, unconfirmed, mismatched, or busy installation does not fall back. A never-provisioned BAT still runs normally. A test BAT uses its adjacent test entry and never opts in. Pre-existing BAT copies cannot retroactively gain the new entry code.

Neither the BAT nor the archive enrolls a public key or creates the launch marker. A separate trusted installer must provision the key, corresponding resolver and module, and a verified confirmed package. Removal of the whole store is indistinguishable from a never-provisioned account to a portable BAT. A managed profile cannot switch mode from Cafe Settings until provisioning for the other distribution can be done as a safe transition.

## Still required before rollout

Build and test the trusted first installer and launch-time core-only updater, including an offline launch, recovery after interrupted provisioning, a Start menu shortcut, and rollback. Keep Internet Cafe free of the Home Agent, scheduled update tasks, and background polling. Provide a stable bootstrap compatibility policy before distributing the BAT widely; a published entry pins the resolver it understands. Reconcile the Home shim's existing desktop lease with the shared loader so it does not recursively acquire the lease in a BAT child. Do not bypass it with an environment flag. Pilot with an isolated Windows profile, then verify a paired Home installation separately before any production signing or publishing.

Run `launcher/managed/Test-CafeSharedEntry.ps1` in Windows PowerShell 5.1. It tests the actual BAT entry and test wrapper using harmless payloads, temporary profiles, and disposable signing keys, including mode separation, verified launches, tampering, locking, and rollback. It does not contact a live dashboard or use any production trust material.
