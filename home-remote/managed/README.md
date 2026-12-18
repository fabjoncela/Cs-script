# Managed Cafe runtime foundation

This is offline-testable scaffolding for Home Mode. It does not register a task, replace a paired agent, select a production launcher, modify the public Web Runner, or publish an update. The portable `cafe.bat` path still works.

## Release contract

- One package contains only the production `cafe.bat` and its matching `HomeRemote.ps1`. CI must validate both. The BAT release marker, the embedded Home Remote SHA-256 pin, and the signed release manifest must agree.
- The GitHub tag is `cafe-home-runtime-vYYYY.MM.DD.N`. Attach `cafe-home-runtime.zip`, `cafe-home-runtime.manifest.json`, and `cafe-home-runtime.manifest.sig`. Publish as a stable immutable release, **not** as the repository's Latest release: the public Web Runner has its own Latest download. Keep the signing private key out of this repository, the ProDesk, and normal Windows installations.
- The installation's trusted publisher public key must be provisioned once, through a separate trusted setup. It must never come from the release feed or from the ProDesk. The downloader rejects mutable, draft, and prerelease releases, accepts only the fixed artifact names, and verifies through the managed core before staging. The ProDesk is not contacted and cannot supply update URLs or select packages.
- A release check is **staging only**. It can return that the key is missing, GitHub could not be reached, there is no eligible update, verification failed, or the verified package was staged. No result from the downloader starts an executable or changes the active release. Rate-limit the caller independently of the job poll.

## Before any live automatic update

1. Set up the publisher trust anchor and do an offline signing test with the chosen release process. Do not ship test keys. Publish a matched release without changing the Web Runner download.
2. Add explicit migration for one Home PC. Leave the old pairing, launcher path, and scheduled task alone until the managed pair starts and checks in. Prove the desktop shortcut and **Open Cafe** resolve the same active release. Test/portable builds must not select or update it.
3. Coordinate the local agent job gate, dashboard offer of new jobs, and an idle/CS2 check. Stage first; block new work during the actual switch, change only the verified active pointer, start the new agent, and confirm an expected-version heartbeat. On failure restart the previous verified pair without resetting pairing or permissions. A scheduled updater should be installed and enabled only as part of explicit migration.
4. Show the running agent and launcher release and clear states for staged, deferred, verified healthy, or still using the previous release. Preserve basic controls if GitHub or a new optional protocol feature is unavailable.

Run the managed fixture tests in a disposable directory. Do not use a live Home Remote pairing, a real signing key, or the installed Home Mode directory during development.
