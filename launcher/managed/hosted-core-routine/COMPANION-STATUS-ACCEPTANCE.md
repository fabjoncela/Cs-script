# Hosted Control Center status-provider acceptance (#20)

Review-only harness, not a live rollout or a dispatched hosted test. No actual paired Windows account is involved. The companion candidate must exist and be independently accepted before running this test.

## Exact public Core baseline

The immutable `.24.6` Core runtime and setup both point to `d0f715540e22993ba20dcfc0cc760745d97ca7f1`; independently verified public metadata reported the following assets:

| Asset | SHA-256 |
|---|---|
| `cafe-core-runtime.manifest.json` | `bfba5e496fa6f76fc245fce69835d5ed104a4bb1903fcd2ea89a276e431f01df` |
| `cafe-core-runtime.zip` | `baeaa8d74891d2db39c4d4534bff63fe975e31e08a98eca69c1cf3c40e638523` |
| `runtime-proof.jsonl` | `f561b0a4d6584e127fc84833db5bc80e4419653fdb82e2701f15b293d37fa0a5` |
| `cafe-core-setup.zip` | `ccfe4d73a7d5e330e7646c714d919c6bbdec6a26a2db1cc26567bbeccc63f09b` |
| `core-setup-proof.jsonl` | `56b9736e52432c8cc2c4659a10af8564659df532477243e5c3a6c665a18f19c8` |

Release IDs 496585841 and 496587218, immutable prereleases. A future workflow must download anonymously by exact names, check lengths/digests and source/tag identity, and run the existing independent setup proof and normal standard-user installation in the disposable `CafeCoreTest<8hex>` Windows profile. Do not install in the GitHub runner supervisor's own profile or the real paired PC.

## New companion inputs still blocked on build

Use only the future reviewed Home-family managed release build-only companion artifact `cafe-control-center-review-not-installed` (exact final reviewed source and version greater than `.24.18`, e.g. `.24.19` when approved). Need exact source, tag, successful build run and attempt, artifact ID/outer digest, and individual companion and proof digests. The artifact must have exactly `CafeControlCenter.ps1` and `control-center-proof.jsonl`. Verify same-repository hosted workflow, exact tag/source and no publish, and download exact retained archive bytes. Do not use a raw `main` script or the separate future Control Center proof family until its installer/selection integration is actually trusted.

## Supervisor integration (future separate dispatch-only review)

Reuse `Test-CafeHostedCoreSetup.ps1`/`Invoke-CafeHostedCoreSetupChild.ps1` disposable account lifecycle. Keep existing Core acceptance workflows unchanged, but add a separate read-only workflow gate and `StatusAcceptance` scenario only after review. The supervisor must be the approved GitHub-hosted workflow on main with `contents:read/actions:read`, never a live PC or arbitrary workflow. Copy the trial into its unique `CafeCoreHostedPilot-<32hex>` ProgramData folder and pass only expected disposable SID and fixed exact input receipt. Under that folder copy the exact two companion artifact members under `companion`, and only reviewed installer/proof dependency files from the exact companion source under `trusted-companion-checkout` (including `launcher/control-center/CafeControlCenterInstall.psm1` and its existing independent attestation dependencies). The child has read-only access to these inputs, no GitHub/Actions tokens. Preserve existing trusted Core setup and local read-only trust copies. The future workflow must independently verify every reviewed source file and candidate artifact before copying. Do not allow caller-defined script/module paths or merge/publish permissions.

After genuine `.24.6` installation and normal exact Cafe desktop startup/close in the disposable account, dot-source `Invoke-HostedCoreCompanionStatusTrial.ps1` and call `Invoke-HostedCoreCompanionStatusTrial -ExpectedSid <exact disposable SID> -FixtureRoot <approved ProgramData fixture> -CompanionVersion <exact> -CompanionSource <exact> -CompanionSha256 <exact> -CompanionProofSha256 <exact>`.

The child refuses ordinary/wrong identity, nonstandard/elevated account and non-disposable profile before path/proof access. It independently validates the genuine companion through the existing trusted `Read-CenterVerifiedAsset` policy, runs exact held approved script bytes `-NoShow` (does not install or select the companion), and uses the exact asynchronous worker API. Actual assertions: fast entry observation is not a proved runtime or update claim; deep retained proof reports exact `.24.6` version; only one Core row; stale timestamp is not current; a blocked per-process loopback proxy does not interfere with retained offline proof (no system network settings modified); tampered disposable payload is never reported verified; restore exact payload and reverify; all original route/state/receipt/proof/payload digests match, no Home directory/enrollment created. One-row/no-creation evidence does not itself prove absence of every attempted Home file read; the source provider branch and separate negative adapter unit tests establish that boundary. Do not claim full external network-disconnect testing from the per-process proxy test, or actual visible UI acceptance from `-NoShow`.

Native local negative fixture: `powershell.exe -NoProfile -NonInteractive -File launcher/managed/hosted-core-routine/Test-HostedCoreCompanionStatusTrial.ps1` verifies wrong/ordinary account refusal only, never creates a Windows account or accesses installed route/proof. Hosted actual deep proof and tamper trial remain unrun until exact candidate artifact and dedicated reviewed supervisor integration are present.

## Home and Starter acceptance remains blocked separately

Current integrated status provider intentionally reports Home runtime and Starter deeper proof unavailable. Actual Home proof producer must be in the independently approved matched future controller closure, using the same exact retained active selection/owner/task identity and non-mutating validated result shape; old controller must continue to return unavailable, not infer health or semantic version from path or `AgentStatus.json`. A future disposable hosted Home fixture must use a distinct clean standard-user profile, approved exact Home controller/runtime/companion artifacts and a synthetic local backend + newly synthesized pairing approval, no real owner tokens, credentials, protected files or task identity. Exercise fresh ready vs paused/late/missing status, selected proof tamper, controller mismatch, Starter absence/off/legacy-only, stale binding and genuine current managed Starter proof after exact supported enrollment. Do not operate on actual paired account or live backend. Until matching producer/proof and approved fixture exist, only the existing source/negative fixture is evidence; no Home/Starter actual acceptance is claimed.
