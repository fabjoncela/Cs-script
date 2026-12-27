# Installed-proof only: 27.1 artifact evidence (review checkpoint)

This is candidate artifact identity evidence and a reviewed source checkpoint,
not an independently attested compiled host or admitted UI capability. The
27.1 public runtime was subsequently installed on the paired PC; that actual
installation is distinct from this source review and is not evidence that the
new host has run. The old operational Owner266 host remains unchanged.

## Candidate current Home runtime

Protected publish run 52126459527 passed; immutable non-Latest prerelease
499672789, tag cafe-github-home-v2026.12.27.1, source commit
8f53b2a87694ecf1dbb0303f1e35a24d92ee56eb. The three downloaded assets
matched the build-only artifact 17982346772 (run 52124844087), the immutable
API readback and independently reviewed exact attestation.

- Repository: fabjoncela/Cs-script
- Workflow: .github/workflows/cafe-managed-github-release.yml
- Runtime version: 2026.12.27.1
- Runtime ref: refs/tags/cafe-github-home-v2026.12.27.1
- Runtime source: 8f53b2a87694ecf1dbb0303f1e35a24d92ee56eb
- Runtime manifest SHA-256: be4501b8788d0549b378e1ff278910228a39a461b037928c6b7743c13cdfe530 (382 bytes)
- Runtime ZIP SHA-256: 459ac1dc953704ec48164ef0016f37a68f35a18e24e4438265d744fe79b1b3b2 (310916 bytes)
- Runtime proof SHA-256: d17884e66acf05207263533dd8326c5bc1d301088ceadbc2c0b365de6503e1eb (12070 bytes)
- Agent SHA-256: ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98
- Launcher SHA-256: 67dfefce74b47d5277435ab5bc376ef0bdb1f4c1956006782398dfc0a0938754

The agent payload digest is unchanged from 26.10; a short agent build
self-report cannot distinguish the two runtime releases. The launcher and
retained package proof are required.

## Existing separately verified retained Controller

Published 27.1 is runtime-only. It does not include a new Controller.
The prior independently verified Owner266 build input identifies the
retained Controller, with exact currently observed installed EXE digest
matching this pin:

- Controller version: 2026.12.26.6
- Controller ref: refs/tags/cafe-github-home-v2026.12.26.6
- Controller source: 555e0cb0227683f16892f19279eb5c94f964e2f0
- Controller EXE SHA-256: 93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894
- Controller proof SHA-256: 2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1
- Prior reviewed verifier SHA-256: 0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab
- Prior reviewed root SHA-256: 5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940

These Controller/verifier/root coordinates are historical independently
reviewed proof pins, not proof of a fresh operational lease or an updated
host. Reverify the exact artifacts and current held verifier/root before manufacturing the dedicated native host. The new review-only manifest
now binds the exact separately scoped materialized inputs; it is not the
independently attested compiled-host identity. No production admission exists.

## Actual read-only paired checkpoint

At 2026-12-27 15:03:53 UTC the local Agent self-report was online/ready,
and the private dashboard owner route returned HTTP 200 with 26.10 runtime
and 26.6 Controller. The retained 26.10 BAT digest was
887bb2600dc0e2835ca17746bf83eecc07b7f0885cced21026fb95be90c467da;
no retained 27.1 BAT was observed. Automatic adoption of 27.1 was not
confirmed. Existing Home controller bytes matched the retained 26.6 pin.

After the user-approved normal tray exit and guarded Start, at approximately
15:17:25–28 UTC, the local Agent and private owner dashboard both confirmed
27.1 Ready/Online, exact retained five runtime bytes and retained 26.6
Controller matched; the task was Running with its matching parent, existing
pairing and task remained unchanged, and Starter was Absent. These previous
operational observations do not supply a new installed-only host receipt.

Before a live installed-only observation, use the current actual selected
runtime, exact held proof and independently verified dedicated host,
not these documentation values or the user's next desired release.
Operations, Starter, live lease and agent health in installed-only output
remain explicitly Unknown/disabled and never infer authority.
