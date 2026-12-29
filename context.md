# CafeLauncher — Codex Project Context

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


Start with [architecture and maintenance](docs/CAFE-MAINTENANCE.md) for ownership, operations, tests and the proposed Control Center. The topic documents below retain implementation details and historical checkpoints; the original heading links remain as compatibility pointers.

**Parked - Faster Cafe startup and verification in C# (owner request; deferred plan, not active queue):** after measuring the actual critical path, move suitable deterministic startup/verification work into precompiled, independently verified native C# using the existing managed entry/host boundary. Keep all mandatory proof, held-file, revision, pairing, rollback and permission gates before executing a candidate; no trust-cache bypass or stale data. Preserve Portable/Core/Home/Web Runner separation and Windows PowerShell fallback. See the phased [C# startup and verification migration TODO](docs/CSHARP-MIGRATION.md#queued-todo-faster-startup-and-verification-in-c). No implementation, release or installation is included in this note.

**Parked - Do All/action orchestration in C# (owner request; deferred plan, not active queue):** after the current reliability and startup work, migrate suitable deterministic action sequencing, state/result handling and cancellation to the shared typed C# layer one step at a time. Reuse the existing Managed Cafe and Web Runner action contracts and verified Windows PowerShell adapters/fallback; preserve action order, explicit user consent, fresh profile/revision, Steam/FACEIT/CS2 and mode/permission checks, bounded outcomes, partial/unknown/error reporting, and no replay on uncertain effects. Measure before/after, exercise native/PowerShell same-input parity and actual entry-point failures before any separate approved rollout. No action or UI rewrite now.

**Parked - PC Diagnostics/discovery logic in C# (owner request; deferred plan, not active queue):** continue from the existing Steam-library discovery and CS2 target validation, migrating deterministic discovery/normalization and bounded result reporting where measured useful. Preserve fresh on-demand enumeration and revalidation, exact Steam/CS2 identity, current fallback ordering, no persistent stale or negative-result cache, no new permissions, and the verified PowerShell fallback. Compare native and PowerShell results on identical disposable inputs (missing, ambiguous, invalid, and changed paths), measure cold/warm scan cost, and qualify actual supported mode entry points before a separate approved rollout. No implementation or live hardware/game action is authorized by this parked note.

| If changing... | Start here |
| --- | --- |
| Portable launcher, profiles, graphics, credentials or startup | [Feature map](#feature-map), [profile persistence](#local-persistence-and-backend-sync), [FACEIT assistance](#home-pc-faceit-login-assistance), [startup](#cafe-window-startup-and-deferred-profile-refresh). |
| Regular setup, Desktop redirect or updates | [Core first enrollment](launcher/managed/CORE-FIRST-ENROLLMENT.md), [Core entry updater](launcher/managed/CORE-LAUNCH-UPDATE.md), [exact companion promotion](launcher/managed/CORE-ENROLLMENT-COMPANION-RELEASE.md). |
| Home Agent, controller, Starter or dashboard | [Home Remote](#private-home-pc-remote-control), [runtime/controller pilot](#github-attested-managed-runtime-and-home-pilot), [Starter maintenance](#managed-home-starter-settings), [backend deployment](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#private-prodesk-home-remote-dashboard). |
| Packaging, provenance, releases or CI | [GitHub runtime and setup](launcher/managed/GITHUB-RUNTIME-RELEASE-REVIEW.md), [exact Home promotion](launcher/managed/HOME-EXACT-PROMOTION.md), [verification](#verification), [generated component versions](README.md#latest-component-versions). |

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

**Read-only release dashboard:** `dev.ps1 dashboard -Online` (or `-Json`) produces a current timestamped candidate / promotion / published / installed table using the existing fixed-repository GitHub metadata and proof-step/retained-artifact readers. Direct equivalent: `py -B tools/cafe_release_dashboard.py --format json`. If the already-authorized trusted GitHub CLI is not on PATH, use `-GitHubCli <absolute gh.exe path>` (Python `--gh <path>`). It distinguishes a skipped candidate from a green overall workflow, independently identifies protected owner review via the pending-deployments endpoint, and never treats a successful promotion run as publication or a release as installation. The bounded recent-run scope and Unknown statuses are explicit; Controller's prior verified build is shown separately when runtime-only attempts omitted it. No credentials, device identifiers, local pairing or installed proof files are read or included; private installed acceptance remains Unknown unless independently checked elsewhere. CLI Markdown/JSON is emitted to stdout only. The existing [Sync README component versions workflow](https://github.com/fabjoncela/Cs-script/actions/workflows/sync-component-versions.yml) also renders the read-only Markdown in a separate GitHub Actions Summary job with contents/actions read permissions, checking out only main without persisted credentials. Its optional manual dashboard_only flag defaults false (preserving existing sync semantics); selecting true skips the README write job and refreshes only Summary. Nothing in the summary authorizes release operations; do not commit private PC evidence. Existing releases, router, approvals and protected deployment behavior stay unchanged.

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

Core portable Settings opens the managed enrollment handoff, never an installer. A separately authenticated Core 2026.12.24.2 companion is the no-paste first-enrollment route; it reuses exact GitHub proofs and a single setup confirmation. The .24.2 companion passed the disposable Windows No/Yes test and [immutable promotion](https://github.com/fabjoncela/Cs-script/actions/runs/51646621944); neither result enrolls existing physical PCs. Protected promotion may resume only the exact complete draft by release ID with all original approval and proof checks repeated; see [the companion release guide](launcher/managed/CORE-ENROLLMENT-COMPANION-RELEASE.md).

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

Managed Core/Home loading art is inserted only into the exact attested runtime package (`CafeManagedFcSplash.cs`), not the raw portable BAT or the stable verified entry/controller. After the existing mandatory proof/payload parse and existing single startup C# compilation, a guarded interactive managed launch may dispatch a tiny rounded translucent native FC ring. It uses a private background thread with nonactivating disabled owned HWND, no taskbar/main-window identity, no new compiler/process, no UI reentrancy or main-thread wait. A short worker-only suppression interval avoids flashing on fast launches; the original actual main Paint or close cancels it, failures/watchdog dispose it, and the existing inline footer remains the fallback. Headless/action/test/high-contrast routes skip it. Exact independent package reversal rejects altered or duplicated insertion. Native private-desktop tests exercise actual WM_PAINT, hidden owner, exact ownerless main modal Paint and cleanup; they do not establish visible physical desktop startup or installed readiness. A genuine disposable hosted startup comparator is required before publishing the candidate; do not use local fixture timings as end-to-end launch timings.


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

**Runner 0.7.18 exact candidate evidence (review-only):** The fixed numeric
retained build/job/artifact acquisition and independent real proof readback
are documented in [native Runner publisher review](web-runner/retained-publisher/NATIVE-PUBLISHER-REVIEW.md#exact-original-0718-candidate-read-only-acquisition).
Actual three-subject verification passed December 28; candidate evidence
does not authorize release. A separate actual authenticated REST read
confirmed typed `can_admins_bypass` is available; fixed native read-only
provider observation now rejects missing/true/untyped values and
checks exact bot run title/owner review/current main/branch policies.
Actual protected workflow, independently admitted release orchestrator
and real owner review still remain separate.
The current immutable Latest remains 0.7.17; no publication or readiness
flag changed.
**Runner exact retained hosted route (review source, default off):** The
[separate dispatcher and protected proof/transaction workflow](web-runner/retained-publisher/HOSTED-PROTECTED-ROUTE.md)
uses an owner-only narrow Actions-write dispatch to the exact main bot run,
real separate reviewer/no-bypass environment, and a distinct Administration/
Actions-read policy credential. The held exact original 0.7.18 archive and
three independent proofs passed read-only acquisition; no publication,
credential activation, Latest switch, installed update or readiness flip is
claimed. Existing 0.7.17 remains admitted until separate native acceptance.

**Runner 0.7.18 post-publication acceptance route (source-only):** The fixed
[owner-dispatched disposable acceptance](web-runner/RELEASE-0.7.18-REVIEW.md#exact-owner-dispatched-post-publication-acceptance-fixture)
requires actual new immutable public release numeric ID, independently
verified receipt SHA, exact retained archive/proofs and the same exclusive
Runner sequence. It reuses the native #511 actual .17-to-.18 and owned/
foreign/partial/tampered registration acceptance, excludes user PC and
backend writes, and cannot run before actual publication. PR tests only
parse/test source and synthetic metadata/refusal; actual acceptance
and separate backend accepted-version change remain distinct.
**Managed release fixture acceleration (review source):** Home 28.4 and 28.5
spent 209s and 213s respectively in one sequential disposable fixture step;
the actual runtime build was only 8s and 7s. The reviewed workflow now runs
three independent Windows fixture families plus the existing Core-only family
in parallel, retaining every prior command and selection condition. A strict
historical `fixtures` aggregate requires all selected shards to succeed;
`candidate` and Center build-only still wait for it. Exact tagged source,
attestation, retained artifact, protected promotion, and downstream pilot
checks are unchanged. The existing Core plan, README build inventory and selected status-only proof readers distinguish exact historical evidence from the closed new shard/aggregate layout; partial, failed or extra shards refuse. No cache, skipped verification, candidate overlap or
new release is introduced. Actual hosted wall-clock improvement requires
measurement on this reviewed workflow.

**Managed protected-promotion acceleration (review source):** The Home and
Core publishers now issue their fixed retained-run/artifact/jobs/inventory
GETs (and Home's immutable source-ancestry comparison) concurrently in one
bounded native WinPS 5.1 batch; they still accept only the complete exact
metadata before any download. Independent cryptographic subject checks run
concurrently only after exact files are held and checked. Every started read
joins before subsequent policy/credential checks, and any failed sibling
fails the entire batch before publication. Fresh policy, destination,
immutable Latest, own-draft/asset checks, numeric upload and Runtime-before-
Setup publication remain synchronous and unchanged. Approval environment,
protected reviewer, dispatch, release identity and no-retry behavior are
unchanged. The offline actual Home publisher fixture proves simultaneous
native reads and proofs, rejects failed siblings and invalid command scope,
and preserves the exact mutation ordering. Local read-only timing with the
existing verified Home 28.5 subjects is not a hosted promotion.

**Control Center historical proof acquisition acceleration (review source):**
The [exact history preparation](launcher/control-center/INDEPENDENT-PROMOTION-REVIEW.md#parallel-read-only-acquisition-source-review-only)
uses three disjoint, concurrent read-only archive workers with a closed
all-success join before existing independent verifier/root and proof checks.
No protected review or downstream build, cryptographic, enrollment, or
publication gate is removed. Hosted timing and acceptance remain separate.

**Runner protected-inventory acceleration (review source):** The existing
[exact retained publisher](web-runner/retained-publisher/HOSTED-PROTECTED-ROUTE.md#bounded-read-only-release-inventory-acceleration-review-source)
reads independent numbered metadata pages in bounded groups of four, drains
and validates every request, and checks closing first-page identity. The
complete fresh inventory, proof, genuine reviewer, numeric release mutation
ordering and no-retry fences remain. This source/local fixture work neither
arms nor publishes Runner 0.7.18; actual hosted publication timing is unknown.

**Dashboard FC icon (source review):** The existing main WinForms dashboard
uses the same geometric white FC/ring on transparent-corner dark artwork for
its native small and large window icon, before HWND creation. The source-only
239-byte 32px ICO (small/large native icon handles; Windows scales display size) is embedded exactly in the BAT and decoded in memory;
no new process, file write, wait, registry or AppUserModelID change. The
native icon fixture verifies the real small/large HWND icons and taskbar
eligibility; actual Explorer grouping and visual paired acceptance remain
separate. Existing shortcuts, targets, receipts and closed managed archive
contracts are unchanged; raw BAT association and shortcut artwork need a
separate verified migration, not a registry workaround.

**Exact Core 29.1 native FC comparator admission (review only):** The separate
owner-dispatched independent startup comparator admits only the verified
Core 29.1 build `52410265135` from `1e6552b007500252e623d8bafd2402e7745ea643`
against the exact immutable Core 28.4 public Setup/runtime pair. It checks the
closed nine-job build inventory, exact retained receipts, public baseline pins
and existing native proof/Setup gates. All three actual launches per version
must settle with fresh Backend and ownerless main windows; candidate requires
at least one bounded exact same-PID pre-main native FC observation. Missing
or ambiguous evidence cannot establish successful splash acceptance. The
receipt is review-only, not routine publication, installed state or paired
acceptance. Historical 28.2/28.3/28.4 comparison lanes remain unchanged.

**Managed tagged-build gate correction (review source):** The first tagged Home
29.1 build (run 52410265261) passed the strict fixture aggregate, but Actions'
implicit transitive success check skipped `candidate` because the Core-only
shard was intentionally skipped. The selected fixture inventory is unchanged.
All affected downstream conditions explicitly require a non-cancelled run
and successful direct aggregate/candidate result alongside every original
lane predicate. This does not admit the prior candidate-less run or change
protected promotion; a new tagged build must prove actual candidate evidence.


**Control Center durable installed-only status (review source):**
The [durable installed-status review](launcher/control-center/DURABLE-INSTALLED-STATUS-REVIEW.md)
implements a private dynamic current-selection and immutable retained-proof
correlation slice, with closed version-only receipt and no live authority.
Genuine Home 28.4/28.5 disposable proof tests passed; a separately attested
host, real paired observation and reviewed UI migration remain required.

- Durable installed-only Control Center review: dynamic exact current immutable Home selection/source and retained five-file proof under bounded ordinary activity/Center install fences, independent source-only native adapter and distinct 19-row host closure; historical `.28.3` selected companion / 26.6 controller lineage retained and no per-runtime repin. Native actual public proof disposable checks for `.28.4/.28.5`, strict compiled transport and local diagnostic tests passed. Build-only workflow `cafe-control-center-durable-status-build.yml` requires reviewed source and owner dispatch; separately attested host/holder, genuine paired receipt and reviewed canonical UI admission+rollback are still needed. No actual pairing, component, operational authority or local UI changes. See `launcher/control-center/DURABLE-INSTALLED-STATUS-REVIEW.md` and `DURABLE-STATUS-DIAGNOSTICS-REVIEW.md`.

**Runner fixed pre-POST source-change recovery (review source):** The original
owner dispatcher run 52411996350 refused because reviewed main moved while it
queued, before its sole POST; no publisher or target mutation occurred. Both
enable flags were disarmed. A separate exact one-time owner recovery input
requires that one authenticated failed run, closed job/step and original
source/log digest, exactly two dispatcher histories, absent target and zero
publisher history, unchanged candidate receipt/source and genuine existing
protected policy. No generic failed/uncertain replay, protected bypass or
publication is introduced. See the protected route review for exact evidence.

- Ordinary Home Control Center route (disarmed review): current shared Settings/tray entry pins legacy `.19`, so separate `.28.3` canonical and status holders do not affect those normal buttons. Preserve literal `.28.3` proof anchor and old `.19` fallback. New prospective exact Home-only managed dual transform keeps raw portable/Agent bytes unchanged and can switch both ordinary entrypoints once a distinct durable holder is independently attested and genuinely owner-admitted. See [ordinary durable launch review](launcher/control-center/DURABLE-STATUS-ORDINARY-LAUNCH-REVIEW.md); synthetic source plan fixtures are not release/admission proof.

**Durable installed-status holder (source review only):** A distinct holder verifies its own future independently attested subject, the exact native host/manifest and canonical .28.3 companion, and renders the current accepted installed-version receipt across Home updates. Unknown/stale diagnostics are bounded and redacted; missing dependency proof after self verification shows a safe Unknown view. The separate [owner-dispatched retained holder build](launcher/control-center/DURABLE-STATUS-HOLDER-REVIEW.md#separate-hosted-holder-build-only-route-review-source) requires an actual independently reviewed native run/artifact/plan and real proof before generating or attesting holder source; no release, activation, package wiring or installed migration. The existing canonical and fallback paths remain unchanged.
