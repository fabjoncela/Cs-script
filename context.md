# CafeLauncher â€” Codex Project Context

This file gives Codex and maintainers the operational context needed to work safely in this repository. **Always follow the checked-out source tree.** The generated state block below reports the launcher release marker, not whether that code has shipped to `main`.

<!-- BEGIN GENERATED LAUNCHER STATE -->
- Launcher release: `2026.12.26.10`
- Generated from the unique `# CAFE_RELEASE` marker in `cafe.bat` by `tools/Update-Context.ps1`.
<!-- END GENERATED LAUNCHER STATE -->

## Maintainer quick index

| Topic | Detailed notes |
| --- | --- |
| Architecture, feature logic and safety boundaries | [Architecture](docs/CONTEXT-ARCHITECTURE.md) |
| Releases, updates and dated evidence | [Release](docs/CONTEXT-RELEASE.md) |
| Diagnostic procedures and real verification commands | [Troubleshooting](docs/CONTEXT-TROUBLESHOOTING.md) |
| Deferred requests, planned compatibility work | [TODO](docs/CONTEXT-TODO.md) |

Recent review notes live under [Runner 0.7.18](docs/CONTEXT-RELEASE.md#runner-0718-exact-candidate-evidence-review-only), [release acceleration](docs/CONTEXT-RELEASE.md#managed-release-fixture-acceleration-review-source), [durable Control Center status](docs/CONTEXT-ARCHITECTURE.md#control-center-durable-installed-only-status-review-source), [durable holder and ordinary launch](docs/CONTEXT-ARCHITECTURE.md#durable-control-center-holder-and-ordinary-launch-source-review), and [startup measurements](docs/CONTEXT-TROUBLESHOOTING.md#cafe-window-startup-and-deferred-profile-refresh). Check fresh evidence before treating any review note as live.


**Keep this index short.** Update the owning linked topic document when implementation or evidence changes: Architecture for current behavior/contracts, Release for dated builds/rollouts and proof gates, Troubleshooting for diagnostics/tests, TODO for pending/parked work. Add or revise the relevant section rather than appending a new history paragraph here; link a dedicated component review when appropriate. Keep one authoritative statement per topic, label source/fixture/build/published/installed evidence separately, and preserve existing heading anchors and the generated state block. Update the index only for a new topic/link, essential contract or navigation change. The same rule is in [AGENTS.md](AGENTS.md).

Start with [architecture and maintenance](docs/CAFE-MAINTENANCE.md) for ownership, operations, tests and the proposed Control Center. The topic documents below retain implementation details and historical checkpoints; the original heading links remain as compatibility pointers.

**Parked C# plans:** Startup/verification, Do All orchestration and PC Diagnostics/discovery remain deferred; no implementation or release is authorized. See the [parked migration plans](docs/CONTEXT-TODO.md#parked-c-migration-plans-owner-deferred).

**Dependency-aware reading:** The smaller docs and portable parts are navigation, not isolation. Start with the change's topic, then follow relevant callers, adjacent implementations, schemas, packaging/verification and tests. Read only the related paths, but do not edit one file blindly. Preserve combined generation, shared source and cross-mode parity; run the applicable full-artifact/embedded-source checks and targeted fixtures.

**Architecture changes require context updates:** In the same implementation change update the owning linked context topic to describe actual component relationships and distinguish source/fixture/build from live status. For shared contracts update affected context in both Cs-script and cafelauncher-backend as coordinated reviews; update this map when dependencies change.

**Keep the dependency map current:** Whenever related source/callers, contracts, packaging, generated output, test entrypoints or linked paths change, update the affected row below and its owning topic in the same commit. Verify affected file links and heading anchors against the actual checkout; do not leave stale references or assume a smaller part has no dependencies.

| If changing... | Start here |
| --- | --- |
| Portable launcher, profiles, graphics or credentials | [Feature map](#feature-map), [profile persistence](#local-persistence-and-backend-sync), [FACEIT assistance](#home-pc-faceit-login-assistance), [ordered portable source](docs/PORTABLE-SOURCE-CANONICAL.md), including [packed device-flow helper](shared-features/GitHubDeviceFlowWorker.cs), [packed optional NVIDIA helper](shared-features/NvidiaLowLatencyHelper.ps1) and [packing fixture](tools/Test-CafeGitHubDeviceFlowPacking.ps1). For profile edits also inspect [profile/editor contract](shared-features/ProfileEditorContractV1.json), [graphics apply](graphics/ApplyGraphics.ps1), [shared backend/mode parity](docs/SHARED-FEATURE-PARITY-AUDIT.md), [profile-save fixture](tools/Test-ProfileSave.ps1) and [graphics fixture](tools/Test-Graphics.ps1). |
| Cafe startup, window or managed launch | [Startup diagnostics](#cafe-window-startup-and-deferred-profile-refresh), [canonical dashboard part](launcher/portable-source/11-dashboard-startup.part), [window icon and AppID](docs/CONTEXT-ARCHITECTURE.md#dashboard-fc-icon-source-review), [bootstrap native helper](launcher/portable-source/01-bootstrap.part), [main form handle](launcher/portable-source/10-actions.part), [native shell fixture](tools/Test-CafeDashboardIcon.ps1), [verified managed entry](launcher/managed/CORE-LAUNCH-UPDATE.md), [runtime attestation](launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1), [package transforms](home-remote/managed/Release-Package.ps1), [startup timings](tools/Test-StartupApiTimings.ps1), [shared lazy Tools review](launcher/managed/CORE-LAZY-TOOLS-REVIEW.md), [native lazy Tools fixture](tools/Test-CafeCoreLazyToolsTab.ps1) and [runtime parity fixture](launcher/managed/Test-CafeManagedGitHubRuntimeAttestation.ps1), [trusted early Home artwork](docs/PORTABLE-FC-SPLASH-REVIEW.md#earlier-trusted-native-home-entry-artwork-review-only), [native FC fixture](launcher/managed/Test-CafeManagedFcSplash.ps1), and [native entry fixture](home-remote/managed/native/Test-CafeManagedUpdateHost.ps1). |
| Regular setup, Desktop redirect or updates | [Core first enrollment](launcher/managed/CORE-FIRST-ENROLLMENT.md), [Core entry updater](launcher/managed/CORE-LAUNCH-UPDATE.md), [exact companion promotion](launcher/managed/CORE-ENROLLMENT-COMPANION-RELEASE.md), [published 29.1 post-publication disposable review](docs/CONTEXT-RELEASE.md#exact-published-core-291-update-and-rollback-review-source-only). |
| Home Agent, controller, Starter or dashboard | [Home Remote](#private-home-pc-remote-control), [runtime/controller pilot](#github-attested-managed-runtime-and-home-pilot), [Starter maintenance](#managed-home-starter-settings), [normal Agent startup preference](launcher/control-center/README.md#automatic-home-agent-startup-preference), [stable Starter/Controller transition plan](home-remote/managed/STARTER-CONTROLLER-STABLE-IDENTITY-PLAN.md), [review-only compatibility policy](home-remote/managed/CafeStarterCompatibilityReview.psm1) and [pure WinPS fixture](home-remote/managed/Test-CafeStarterCompatibilityReview.ps1), [transition consistency fixture](home-remote/managed/Test-CafeStarterTransitionConsistencyReview.ps1), [backend deployment](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#private-prodesk-home-remote-dashboard); for shared Settings/tray behavior check both [Agent](home-remote/HomeRemote.ps1) and [dashboard source](launcher/portable-source/11-dashboard-startup.part) plus [shared tray/dashboard fixture](home-remote/managed/Test-CafeHomeTrayDashboardScope.ps1). For update tray display also read [phase contract](docs/CONTEXT-ARCHITECTURE.md#home-cafe-update-tray-indication-review-source-only), [controller monitor](home-remote/managed/CafeManagedGitHubHomeSignIn.psm1), [native discovery fixture](home-remote/managed/Test-CafeHomeRemoteUpdateDiscovery.ps1), [tray fixture](home-remote/Test-HomeRemote.ps1) and [boot fixture](home-remote/managed/Test-CafeHomeIdleMonitorStartup.ps1). For dormant Starter preservation review (disconnected, no authority), see [preflight contract](home-remote/managed/DORMANT-PRESERVATION-PREFLIGHT-REVIEW.md), [local evidence seam](home-remote/managed/CafeStarterPreservationPreflightReview.psm1) and [native disposable fixture](home-remote/managed/Test-CafeStarterPreservationPreflightReview.ps1), [fixed native observer](home-remote/managed/native/NativeStarterPreservationObserver.cs), [observer adapter](home-remote/managed/native/NativeStarterPreservationAdapter.ps1) and [native closed bundle fixture](home-remote/managed/native/Test-NativeStarterPreservationSource.ps1), [exact build-only workflow](.github/workflows/cafe-starter-preservation-native-observer-build.yml), [fixed archived input preparation](home-remote/managed/native/Prepare-NativeStarterObserverBuild.ps1), [historical archive recovery fixture](home-remote/managed/native/Test-RetainedStarterHistoricalEvidence.ps1) and [verified build-only host](home-remote/managed/native/Build-NativeStarterObserverReadOnly.ps1). |
| Control Center installed-version status or entry route | [Durable status and retained proof](launcher/control-center/DURABLE-INSTALLED-STATUS-REVIEW.md), [bounded diagnostics](launcher/control-center/DURABLE-STATUS-DIAGNOSTICS-REVIEW.md), [holder and hosted proof](launcher/control-center/DURABLE-STATUS-HOLDER-REVIEW.md), [ordinary Settings/tray launch](launcher/control-center/DURABLE-STATUS-ORDINARY-LAUNCH-REVIEW.md), [single canonical Center and diagnostic integration plan](launcher/control-center/DURABLE-STATUS-ORDINARY-LAUNCH-REVIEW.md#one-canonical-control-center-owner-requested-integration-plan), [native fixture](launcher/control-center/Test-CafeCenterDurableInstalledStatusReview.ps1), [holder fixture](launcher/control-center/Test-CafeCenterDurableStatusHolderReview.ps1) and [dual-route fixture](launcher/control-center/Test-CafeCenterDurableStatusLaunchRouteReview.ps1) (also run by the [ordinary managed release package fixture](.github/workflows/cafe-managed-github-release.yml)), [managed package composition](home-remote/managed/Release-Package.ps1) and [exact runtime attestation fixture](launcher/managed/Test-CafeManagedGitHubRuntimeAttestation.ps1). |
| Runner protected publication or exact retained continuation | [Release evidence](docs/CONTEXT-RELEASE.md#runner-exact-empty-draft-continuation-review-source-still-disarmed), [protected route](web-runner/retained-publisher/HOSTED-PROTECTED-ROUTE.md), [owner dispatcher workflow](.github/workflows/web-runner-retained-dispatch.yml) and [dispatcher](tools/cafe_runner_protected_dispatch.py), [protected publisher workflow](.github/workflows/web-runner-retained-publish.yml), [proof/transaction module](web-runner/retained-publisher/CafeRunnerNativePublisherReview.psm1), [publisher wrapper](web-runner/retained-publisher/Invoke-CafeRunner018ProtectedPublish.ps1), [dispatcher fixtures](tools/test_cafe_runner_protected_dispatch.py), [native publisher fixture](tools/Test-CafeRunnerNativePublisherReview.ps1), [hosted read diagnostic](docs/CONTEXT-TROUBLESHOOTING.md#runner-exact-hosted-provider-read-diagnostic-review-only) and [diagnostic fixture](tools/test_cafe_runner_dispatch_read_diagnostic.py), [same-token preflight](.github/workflows/web-runner-draft-visibility-preflight.yml), [read-only adapter](tools/cafe_runner_draft_visibility_preflight.py), and [preflight fixtures](tools/test_cafe_runner_draft_visibility_preflight.py), [published disposable acceptance](tools/Test-WebRunnerPublished18AcceptanceReview.ps1), and [writable native fixture](tools/Test-CafeRunnerAcceptanceWritableFixture.ps1), [historical/current published update CI](tools/Test-WebRunnerPublishedUpdate.ps1), and [exact Latest selection fixture](tools/Test-CafeRunnerPublishedLatestFixture.ps1). |
| Packaging, provenance, releases or CI | [GitHub runtime and setup](launcher/managed/GITHUB-RUNTIME-RELEASE-REVIEW.md), [exact Home promotion](launcher/managed/HOME-EXACT-PROMOTION.md), [read-only parallel diagnostic](launcher/managed/HOME-EXACT-PROMOTION.md#hosted-independent-parallel-read-diagnostic-review-source-only), [native proof exit follow-up](launcher/managed/HOME-EXACT-PROMOTION.md#native-proof-exit-code-follow-up-review-source-only), [serial attestation reliability](docs/CONTEXT-RELEASE.md#managed-protected-promotion-acceleration-and-serial-attestation-reliability), [verification](docs/CONTEXT-TROUBLESHOOTING.md#verification), [generated component versions](README.md#latest-component-versions) and [read-only release dashboard](tools/cafe_release_dashboard.py) / [dashboard tests](tools/test_cafe_release_dashboard.py). |

[Component compatibility](launcher/managed/COMPONENT-COMPATIBILITY-PLAN.md) describes the Home V1 update gate and the optional Home runtime-only review build. Home feature builds can retain a compatible installed controller and Control Center. The Home archive still binds Cafe to the exact Agent bytes.

**Current checkpoint:** [December 26 verified release and paired Home status](docs/VERIFIED-RELEASE-STATUS-2026-12-26.md) supersedes the historical December 24/25 release and installation snapshots (not a claim of present state).

**Evidence:** Source, verified build, published artifact, deploy, disposable Windows pilot and paired-PC acceptance are separate. Check origin/main, immutable assets and fresh endpoint or PC evidence as appropriate. Portable, Core, Home runtime, Home controller, Starter and Web Runner all have independent versions.

**Portable source maintainability stage 2 (source-only checkpoint):** The twelve ordered raw CRLF [canonical portable source sections](docs/PORTABLE-SOURCE-CANONICAL.md) are now the editable source; `cafe.bat` remains the same tracked generated delivery artifact. Generate from source; never edit the generated BAT directly. Version marker lives in `01-bootstrap.part`; shared-feature packing and automatic version updates regenerate the BAT. Hooks/CI reject source/working/staged drift. Initial artifact bytes and all runtime, package and release contracts are unchanged. C# plans remain parked. Legacy GitHub device-flow helper extraction is byte-exact after existing gzip expansion (5,773 bytes of portable headroom recovered); no auto sign-in, eager startup import or new feature is introduced.

## Developer command reference

Run in the **Cs-script repository root**, using Windows PowerShell 5.1 for
PowerShell fixtures (not PowerShell 7). The fixed dev.ps1 wrapper reuses the
existing commands below. Select the tests for the changed component rather than running
unrelated suites repeatedly. Stop on nonzero exit, inspect the actual
failure, and keep source/fixture/build/published/installed evidence separate.

**Short wrapper commands (no prompts or operational authority):**

```powershell
.\dev.ps1 help
.\dev.ps1 check
.\dev.ps1 status
.\dev.ps1 status -Online
.\dev.ps1 test -Component Portable
.\dev.ps1 test -Component Home
.\dev.ps1 build -Component Runner
.\dev.ps1 release
.\dev.ps1 release -Online
.\dev.ps1 dashboard -Online
.\dev.ps1 dashboard -Online -Json
```

The default check is local: CRLF-aware Git diff, exact working/staged canonical
source and embedded packer parity, context freshness and PowerShell source checks. Status uses the local known origin/main ref;
explicit Online refreshes that tracking ref and reads GitHub. Release is
only the managed plan and portable version dry-run (Online adds read-only
release metadata). Build accepts Runner only and returns an unsigned unique
TEMP output; Core/Home require their separate verified build workflow. Test
requires a component from help and runs the fixed relevant existing fixtures.
No command publishes, installs, starts Cafe, creates a release tag or
dispatches a workflow. Online commands require an already authorized gh.exe
on PATH; they do not ask for or expose credentials. Use
tools/Test-DevCommands.ps1 for the actual local wrapper fixture.

**Read-only release dashboard:** `dev.ps1 dashboard -Online` (or `-Json`) produces a current timestamped candidate / promotion / published / installed table using the existing fixed-repository GitHub metadata and proof-step/retained-artifact readers. Direct equivalent: `py -B tools/cafe_release_dashboard.py --format json`. If the already-authorized trusted GitHub CLI is not on PATH, use `-GitHubCli <absolute gh.exe path>` (Python `--gh <path>`). It distinguishes a skipped candidate from a green overall workflow, independently identifies protected owner review via the pending-deployments endpoint, and never treats a successful promotion run as publication or a release as installation. The bounded recent-run scope and Unknown statuses are explicit; Controller's prior verified build metadata is shown separately when runtime-only attempts omitted it, and the standalone Control Center row retains its own previous verified build metadata when a newer attempt is pending or fails. Neither is compatibility or installed-device acceptance. No credentials, device identifiers, local pairing or installed proof files are read or included; private installed acceptance remains Unknown unless independently checked elsewhere. CLI Markdown/JSON is emitted to stdout only. The existing [Sync README component versions workflow](https://github.com/fabjoncela/Cs-script/actions/workflows/sync-component-versions.yml) also renders the read-only Markdown in a separate GitHub Actions Summary job with contents/actions read permissions, checking out only main without persisted credentials. Its optional manual dashboard_only flag defaults false (preserving existing sync semantics); selecting true skips the README write job and refreshes only Summary. Nothing in the summary authorizes release operations; do not commit private PC evidence. Existing releases, router, approvals and protected deployment behavior stay unchanged.

Direct commands remain available when a narrower underlying test is useful.

**Check the checkout and generated metadata:**

```powershell
git status --short --branch
git branch -vv
git fetch --no-tags origin main
git log -1 --oneline origin/main
git diff --stat origin/main...HEAD
git -c core.whitespace=cr-at-eol diff --check
git -c core.whitespace=cr-at-eol diff --cached --check
py -B tools/cafe_portable_source.py check
py -B tools/cafe_portable_source.py check --index
py -B shared-features/pack_sources.py --check
py -B shared-features/pack_sources.py --check-index
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Context.ps1 -Check
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-ContextFreshness.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CafePowerShellReservedWrites.ps1
```

Fetch only refreshes the named remote-tracking reference; it does not merge
or change working files. The metadata check is read-only. To refresh generated
README/context metadata or install repository-local Git hooks in a new clone,
use the respective existing scripts below; these do change local files/config.
Review their diff before committing.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Context.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Install-GitHooks.ps1
```

**Build or test a component locally:**

```powershell
# Launcher source and timing
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CafeLauncher.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-StartupApiTimings.ps1
# Profiles / graphics / discovery
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-ProfileSave.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-Graphics.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-SteamPathDiscovery.ps1
# Core packaging/lifecycle review (disposable fixture, not a trusted release)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\launcher\managed\Test-CafeManagedInstallerBuild.ps1
# Home update discovery (fixture, not a paired update)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\home-remote\managed\Test-CafeHomeRemoteUpdateDiscovery.ps1
# Web Runner local native build and compatibility
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('CafeRunnerDev-' + [guid]::NewGuid().ToString('N'))
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\web-runner\Build-WebRunner.ps1 -OutputPath (Join-Path $scratch 'CafeLauncherWebRunner.exe')
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-WebRunnerCompatibility.ps1
# Control Center disarmed fixture
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\launcher\control-center\Test-CafeCenterStandaloneShortcutLeaseReview.ps1
```

The local Runner build is unsigned/unattested scratch output, never the
installed handler. The managed installer test uses disposable fixture keys
and test output only; those keys are not production signing material.
ExecutionPolicy Bypass applies to the individual reviewed test process, not
a machine policy change. For an authorized interactive development UI smoke
test, run .\cafe-test.bat from this checkout (updates disabled); it still
opens an application, so do not start it while the user's gaming/action
session is busy. See [Verification](docs/CONTEXT-TROUBLESHOOTING.md#verification) for additional exact tests.

**Release and CI status (read-only / dry run):**

```powershell
# Compare the portable version-bump behavior for the reviewed commit range
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Auto-Bump-CafeRelease.ps1 -PreviousCommit origin/main -EventCommit HEAD -DryRun
Get-Content .\.github\cafe-routine-release.json -Raw
# Existing GitHub CLI, using an already authorized account
gh pr list --repo fabjoncela/Cs-script
gh run list --repo fabjoncela/Cs-script --limit 10
gh release list --repo fabjoncela/Cs-script --limit 20
# Set these to the exact numeric PR/run and exact known release tag from the above lists
gh pr checks $PrNumber --repo fabjoncela/Cs-script
gh run view $RunId --repo fabjoncela/Cs-script --json headSha,status,conclusion,jobs
gh api "repos/fabjoncela/Cs-script/releases/tags/$ReleaseTag" --jq '{id,tag_name,immutable,draft,prerelease,assets:[.assets[]|{id,name,size,digest}]}'
gh workflow view cafe-routine-releases.yml --repo fabjoncela/Cs-script --yaml
```

The portable DryRun does not write the BAT or its generated metadata. The
routine plan affects managed release routing independently of the portable
marker and Web Runner Latest. Actual tag creation, workflow dispatch, merge,
promotion, publish, install, or pairing change is not a status command;
follow the existing reviewed release workflow and separate exact approvals
in [routine release routing](launcher/managed/ROUTINE-GITHUB-RELEASES.md).
A GitHub CI pass alone is not an artifact attestation, paired-PC acceptance,
or protected publication approval.

**Read-only Control Center owner preflight admission:** An exact independently attested build-only native `--verify-owner` host may be observed once on the eligible paired PC under explicit owner authorization without first creating or qualifying a disposable Windows environment. The current [owner266 policy](launcher/control-center/native/OWNER266-NATIVE-PREFLIGHT-BUILD-REVIEW.md#read-only-owner-admission-policy) requires independent host/proof verification, exact installed Home identities, real owner/pair/binding, idle unlocked desktop and no active CS2/Cafe/remote work, plus before/after state review. Ambiguous evidence defers. This changes only the prerequisite for a read-only observation; it does not establish eligibility, install or activate the independent Control Center, or relax its separate production acceptance.

### Release trust going forward

**Web Runner release admission:** Source-only Runner merges must carry the existing
`[cafe-code-only]` marker in the actual main push head commit message. The
Runner publication job skips that push before build, while ordinary reviewed
version-bump pushes and explicit main-branch dispatch retain the existing
immutable-release byte checks. Editing the release workflow itself no longer
starts its release run. Review CI and the source-only eligibility fixture remain
separate from publication.

For future Managed Cafe and Home Agent releases, GitHub Actions must
automatically generate artifact attestations for the exact release files.
Windows must verify the expected repository, release workflow, source,
package family, and allowed version before staging or activation. Do not
require the owner to run a ProDesk signing script, enter a signing passphrase,
or buy a Windows code-signing certificate. GitHub build proof does not replace
Windows Authenticode or remove Windows security prompts. Do not introduce
unsigned or hash-only silent updates, and leave Web Runner updates unchanged.

The GitHub-verified Home update route is live on the paired pilot described below. The regular Cafe GitHub setup/update route is published separately; physical PCs do not self-enroll from legacy portable BATs.

The automatically generated README version table reports the independent Cafe Control Center family separately from the Home runtime/controller and the local preview. Its latest verified build-only evidence is not installation, publication or activation; automatic discovery and updates for the independent companion remain disarmed until the independently authenticated companion, trusted host and genuine local native/paired enrollment and acceptance are available. See [independent promotion review](launcher/control-center/INDEPENDENT-PROMOTION-REVIEW.md).

## Branch and shipping rules

- Continue work on the currently checked-out branch by default. Do not create a new branch for each task or change; create a branch only when the user explicitly asks for one. A branch is a line of development, not a substitute for a commit: keep related edits together on the current branch and make commits only when requested.

- `main` is the production source. A `codex/*`, `feature/*`, or other non-main branch is testing/development until merged. A feature present in a testing branch is **not** shipped just because it is documented here or pushed to GitHub.
- Describe behavior from the current checkout. When discussing release status, compare the current branch with `origin/main`; do not infer production behavior from branch-local code.
- The release marker reports the launcher file's version; it does not prove that the current branch's code has shipped to `main`.
- When running or testing a development checkout, use `cafe-test.bat`, not `cafe.bat`. The wrapper launches the adjacent `cafe.bat` from that checkout, disables automatic and manual launcher updates, and labels the window `TEST BUILD`. This does not change `CAFE_RELEASE`; use plain `cafe.bat` for normal launcher behavior.
- The main CafeLauncher validation workflow watches changes to `cafe.bat`. On `main`, if a launcher change did not change `CAFE_RELEASE`, it increments the date-based release marker, refreshes `README.md` and `context.md`, validates them, and commits the update. It then publishes that exact resulting commit to Google Drive. If a change already includes a release bump, it preserves that version. The workflow uses serialized release updates so closely spaced merges do not race each other; the retry rebase sets the GitHub Actions bot identity before replaying its metadata commit.

The Core enrollment handoff and immutable companion review are documented in the [Core 24.2 checkpoint](docs/CONTEXT-RELEASE.md#core-242-exact-companion-enrollment-checkpoint). Physical PC enrollment remains separate.

## Cafe spelling

- Use the ASCII spelling **Cafe** (or **cafe** in running text) for product names, UI labels, docs, and generated messages. Keep the existing **CafeLauncher**, `cafe.bat`, and protocol identifiers unchanged. Do not introduce an accented form in source or rendered output.

## Essential profile and graphics contracts

- **Mouse** tab contains Windows mouse controls and the per-profile **CS2 sensitivity** field. See [profile editor](docs/CONTEXT-ARCHITECTURE.md#profile-editor-and-cs2-graphics-ui).
- The editor loads earlier graphics revisions from the backend history API, with validated mirror history as a fallback; see [profile and CFG history](docs/CONTEXT-ARCHITECTURE.md#profile-and-cfg-history).
- The commit list is cached per profile for 24 hours; manual refresh bypasses the cache. See [profile and CFG history](docs/CONTEXT-ARCHITECTURE.md#profile-and-cfg-history).
- `GraphicsSettings`, `profiles/<ProfileName>.json` and `graphics/<ProfileName>.json` are documented in [backend integration](docs/CONTEXT-ARCHITECTURE.md#backend-integration-in-the-current-launcher).

## Architecture and shipping status
See [Architecture and shipping status](docs/CONTEXT-ARCHITECTURE.md#architecture-and-shipping-status).

## GitHub-attested managed runtime and Home pilot
See [GitHub-attested managed runtime and Home pilot](docs/CONTEXT-RELEASE.md#github-attested-managed-runtime-and-home-pilot).

## Backend integration in the current launcher
See [Backend integration in the current launcher](docs/CONTEXT-ARCHITECTURE.md#backend-integration-in-the-current-launcher).

### Three-repository flow
See [Three-repository flow](docs/CONTEXT-ARCHITECTURE.md#three-repository-flow).

## Feature map
See [Feature map](docs/CONTEXT-ARCHITECTURE.md#feature-map).

## Lightweight Cafe opening logo (review source)
See [Lightweight Cafe opening logo (review source)](docs/CONTEXT-ARCHITECTURE.md#lightweight-cafe-opening-logo-review-source).

## Managed Cafe local action status card (review source)
See [Managed Cafe local action status card (review source)](docs/CONTEXT-ARCHITECTURE.md#managed-cafe-local-action-status-card-review-source).

## Profile editor and CS2 graphics UI
See [Profile editor and CS2 graphics UI](docs/CONTEXT-ARCHITECTURE.md#profile-editor-and-cs2-graphics-ui).

### Potential follow-up: verify CS2 preset application
See [Potential follow-up: verify CS2 preset application](docs/CONTEXT-TODO.md#potential-follow-up-verify-cs2-preset-application).

### CS2 Extras editor
See [CS2 Extras editor](docs/CONTEXT-ARCHITECTURE.md#cs2-extras-editor).

### CS2 crosshair visual preview
See [CS2 crosshair visual preview](docs/CONTEXT-ARCHITECTURE.md#cs2-crosshair-visual-preview).

### Profile and CFG history
See [Profile and CFG history](docs/CONTEXT-ARCHITECTURE.md#profile-and-cfg-history).

### Local persistence and backend sync
See [Local persistence and backend sync](docs/CONTEXT-ARCHITECTURE.md#local-persistence-and-backend-sync).

## Runtime behavior and safety boundaries
See [Runtime behavior and safety boundaries](docs/CONTEXT-ARCHITECTURE.md#runtime-behavior-and-safety-boundaries).

## CS2 Workshop Cleanup
See [CS2 Workshop Cleanup](docs/CONTEXT-ARCHITECTURE.md#cs2-workshop-cleanup).

### Scan and classification
See [Scan and classification](docs/CONTEXT-ARCHITECTURE.md#scan-and-classification).

### Selection and removal safeguards
See [Selection and removal safeguards](docs/CONTEXT-ARCHITECTURE.md#selection-and-removal-safeguards).

### Verification
See [Verification](docs/CONTEXT-ARCHITECTURE.md#verification).

## Verification
See [Verification](docs/CONTEXT-TROUBLESHOOTING.md#verification).

## Home PC FACEIT login assistance
See [Home PC FACEIT login assistance](docs/CONTEXT-ARCHITECTURE.md#home-pc-faceit-login-assistance).

## Per-profile optional website (2026.10.30.3)
See [Per-profile optional website (2026.10.30.3)](docs/CONTEXT-ARCHITECTURE.md#per-profile-optional-website-202610303).

## Compatibility update watch
See [Compatibility update watch](docs/CONTEXT-TODO.md#compatibility-update-watch).

## CS2 editor layout
See [CS2 editor layout](docs/CONTEXT-ARCHITECTURE.md#cs2-editor-layout).

## Private Home PC Remote Control
See [Private Home PC Remote Control](docs/CONTEXT-ARCHITECTURE.md#private-home-pc-remote-control).

### Home Remote Play and FACEIT
See [Home Remote Play and FACEIT](docs/CONTEXT-ARCHITECTURE.md#home-remote-play-and-faceit).

### Managed Home Starter Settings
See [Managed Home Starter Settings](docs/CONTEXT-ARCHITECTURE.md#managed-home-starter-settings).

### Managed Home Starter auto-update (review only)
See [Managed Home Starter auto-update (review only)](docs/CONTEXT-RELEASE.md#managed-home-starter-auto-update-review-only).

### Home Agent Starter: private pilot removal
See [Home Agent Starter: private pilot removal](docs/CONTEXT-RELEASE.md#home-agent-starter-private-pilot-removal).

### Normal Home Agent update and Windows sign-in
See [Normal Home Agent update and Windows sign-in](docs/CONTEXT-RELEASE.md#normal-home-agent-update-and-windows-sign-in).

### Agent build shown in Home Remote Settings
See [Agent build shown in Home Remote Settings](docs/CONTEXT-RELEASE.md#agent-build-shown-in-home-remote-settings).

### Private Do All worker startup
See [Private Do All worker startup](docs/CONTEXT-ARCHITECTURE.md#private-do-all-worker-startup).

### Home Remote reliability and rollout checks
See [Home Remote reliability and rollout checks](docs/CONTEXT-TROUBLESHOOTING.md#home-remote-reliability-and-rollout-checks).

### Managed Cafe: regular enrollment pilot and separate Home rollout
See [Managed Cafe: regular enrollment pilot and separate Home rollout](docs/CONTEXT-RELEASE.md#managed-cafe-regular-enrollment-pilot-and-separate-home-rollout).

#### Windows publishing preference: no purchased public certificate
See [Windows publishing preference: no purchased public certificate](docs/CONTEXT-RELEASE.md#windows-publishing-preference-no-purchased-public-certificate).

#### One-time managed setup through the normal update
See [One-time managed setup through the normal update](docs/CONTEXT-RELEASE.md#one-time-managed-setup-through-the-normal-update).

#### Updated portable BAT as a managed redirect (verified enrolled Core path)
See [Updated portable BAT as a managed redirect (verified enrolled Core path)](docs/CONTEXT-RELEASE.md#updated-portable-bat-as-a-managed-redirect-verified-enrolled-core-path).

#### Intended behavior after enrollment
See [Intended behavior after enrollment](docs/CONTEXT-RELEASE.md#intended-behavior-after-enrollment).

#### Trust, updates and repair
See [Trust, updates and repair](docs/CONTEXT-RELEASE.md#trust-updates-and-repair).

#### Separate portable .15 review from the signed .14 runtime
See [Separate portable .15 review from the signed .14 runtime](docs/CONTEXT-RELEASE.md#separate-portable-15-review-from-the-signed-14-runtime).

#### Future plan: hands-off managed release publishing
See [Future plan: hands-off managed release publishing](docs/CONTEXT-RELEASE.md#future-plan-hands-off-managed-release-publishing).

#### Tray status and Check Readiness
See [Tray status and Check Readiness](docs/CONTEXT-RELEASE.md#tray-status-and-check-readiness).

#### Build and rollout checklist
See [Build and rollout checklist](docs/CONTEXT-RELEASE.md#build-and-rollout-checklist).

### Managed Home review: recovery and single-worker prerequisites
See [Managed Home review: recovery and single-worker prerequisites](docs/CONTEXT-RELEASE.md#managed-home-review-recovery-and-single-worker-prerequisites).

### Play session controls
See [Play session controls](docs/CONTEXT-ARCHITECTURE.md#play-session-controls).

### ProDesk dashboard deployment and ownership
See [ProDesk dashboard deployment and ownership](docs/CONTEXT-TROUBLESHOOTING.md#prodesk-dashboard-deployment-and-ownership).

### User-initiated error reporting
See [User-initiated error reporting](docs/CONTEXT-TROUBLESHOOTING.md#user-initiated-error-reporting).

### Desktop FACEIT Anti-Cheat button
See [Desktop FACEIT Anti-Cheat button](docs/CONTEXT-TROUBLESHOOTING.md#desktop-faceit-anti-cheat-button).

### Do All: Steam, logFc, then play
See [Do All: Steam, logFc, then play](docs/CONTEXT-TROUBLESHOOTING.md#do-all-steam-logfc-then-play).

### Home Agent managed self-update
See [Home Agent managed self-update](docs/CONTEXT-RELEASE.md#home-agent-managed-self-update).

### Cafe window startup and deferred profile refresh
See [Cafe window startup and deferred profile refresh](docs/CONTEXT-TROUBLESHOOTING.md#cafe-window-startup-and-deferred-profile-refresh).

### December 24 verified Core 24.2 and portable rollout
See [December 24 verified Core 24.2 and portable rollout](docs/CONTEXT-RELEASE.md#december-24-verified-core-242-and-portable-rollout).

### Opt-in routine GitHub release routing (review implementation)
See [Opt-in routine GitHub release routing (review implementation)](docs/CONTEXT-RELEASE.md#opt-in-routine-github-release-routing-review-implementation).

### Private Home Remote Control Center (review)
See [Private Home Remote Control Center (review)](docs/CONTEXT-ARCHITECTURE.md#private-home-remote-control-center-review).

### Regular managed Core background update check (review)
See [Regular managed Core background update check (review)](docs/CONTEXT-RELEASE.md#regular-managed-core-background-update-check-review).

### December 24: verified local Control Center acceptance (.17 paired pilot)
See [December 24: verified local Control Center acceptance (.17 paired pilot)](docs/CONTEXT-RELEASE.md#december-24-verified-local-control-center-acceptance-17-paired-pilot).

### Deferred TODO #19-25: Control Center reliability, diagnostics and UX
See [Deferred TODO #19-25: Control Center reliability, diagnostics and UX](docs/CONTEXT-TODO.md#deferred-todo-19-25-control-center-reliability-diagnostics-and-ux).

### TODO #26-32: shared Cafe / Web Runner feature parity and separate Home Starter setup
See [TODO #26-32: shared Cafe / Web Runner feature parity and separate Home Starter setup](docs/CONTEXT-TODO.md#todo-26-32-shared-cafe--web-runner-feature-parity-and-separate-home-starter-setup).

### December 24 current verified / review-only checkpoint
See [December 24 current verified / review-only checkpoint](docs/CONTEXT-RELEASE.md#december-24-current-verified--review-only-checkpoint).

### December 25 current verified status
See [December 25 current verified status](docs/CONTEXT-RELEASE.md#december-25-current-verified-status).

## Shared profile / CS2 editor architecture (Managed Cafe and Web Runner)
See [Shared profile / CS2 editor architecture (Managed Cafe and Web Runner)](docs/CONTEXT-ARCHITECTURE.md#shared-profile--cs2-editor-architecture-managed-cafe-and-web-runner).

## Managed graphics helper retention
See [Managed graphics helper retention](docs/CONTEXT-RELEASE.md#managed-graphics-helper-retention).

### Control Center installed-only compatibility checkpoint
See [Control Center installed-only compatibility checkpoint](docs/CONTEXT-RELEASE.md#control-center-installed-only-compatibility-checkpoint).

### Core 28.2 manual hosted pilot review
See [Core 28.2 manual hosted pilot review](docs/CONTEXT-RELEASE.md#core-282-manual-hosted-pilot-review).

### Core 27.3 fixed repair companion attended smoke (review only)
See [Core 27.3 fixed repair companion attended smoke (review only)](docs/CONTEXT-RELEASE.md#core-273-fixed-repair-companion-attended-smoke-review-only).
