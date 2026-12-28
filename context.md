# CafeLauncher — Codex Project Context

This file gives Codex and maintainers the operational context needed to work safely in this repository. **Always follow the checked-out source tree.** The generated state block below reports the launcher release marker, not whether that code has shipped to `main`.

<!-- BEGIN GENERATED LAUNCHER STATE -->
- Launcher release: `2026.12.26.10`
- Generated from the unique `# CAFE_RELEASE` marker in `cafe.bat` by `tools/Update-Context.ps1`.
<!-- END GENERATED LAUNCHER STATE -->

## Maintainer quick index

Start with [architecture and maintenance](docs/CAFE-MAINTENANCE.md) for ownership, operations, tests and the proposed Control Center. The sections below retain implementation detail and historical checkpoints.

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

**Current checkpoint:** [December 26 verified release and paired Home status](docs/VERIFIED-RELEASE-STATUS-2026-12-26.md) supersedes the historical December 24/25 release and installation snapshots below.

**Evidence:** Source, verified build, published artifact, deploy, disposable Windows pilot and paired-PC acceptance are separate. Check origin/main, immutable assets and fresh endpoint or PC evidence as appropriate. Portable, Core, Home runtime, Home controller, Starter and Web Runner all have independent versions.

**Portable source maintainability stage 2 (source-only checkpoint):** The twelve ordered raw CRLF [canonical portable source sections](docs/PORTABLE-SOURCE-CANONICAL.md) are now the editable source; `cafe.bat` remains the same tracked generated delivery artifact. Generate from source; never edit the generated BAT directly. Version marker lives in `01-bootstrap.part`; shared-feature packing and automatic version updates regenerate the BAT. Hooks/CI reject source/working/staged drift. Initial artifact bytes and all runtime, package and release contracts are unchanged. C# plans remain parked.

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
session is busy. See [Verification](#verification) for additional exact tests.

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

## Architecture and shipping status

CafeLauncher combines a Windows desktop launcher, a separate browser-to-Windows runner, and an opt-in private remote agent. The normal `cafe.bat` remains a portable hybrid BAT with a PowerShell/WinForms UI and no EXE build requirement. The separate Web Runner is compiled. Managed Home auto-update is proven at agent startup and while Windows stays running on one paired pilot; the regular Cafe GitHub setup/update route is separate from Home and from the historical .15 pilot.

| Surface | Where it runs and what it does | Shipping status |
| --- | --- | --- |
| **Cafe desktop** | [`cafe.bat`](cafe.bat) runs local Steam/CS2, profiles, graphics, CFG and Home-only FACEIT assistance on the signed-in Windows PC. [`graphics/ApplyGraphics.ps1`](graphics/ApplyGraphics.ps1) is separately hash-pinned. | Portable updates come from Cs-script; validated BAT releases are also copied to Drive. The independently verified `.14` enrollment seed offered managed setup only on the exact historical `.15` transition. Older pin-free copies remain portable. |
| **Public Cafe web actions** | [`web-runner/`](web-runner/) is a separately installed Windows protocol handler on the PC opening the browser. It runs fixed, backend-ticketed launcher actions on that local PC. | Separate runner release and package validation. It is not the Home Agent and does not wake or control the gaming PC from a phone. |
| **Private Cafe Home Remote** | Phone/laptop browser → private Tailscale Serve dashboard on ProDesk → one paired [`HomeRemote.ps1`](home-remote/HomeRemote.ps1) in the gaming PC's signed-in session. ProDesk, not the Windows agent, sends the local Wake-on-LAN packet. | Private dashboard and normal Home Agent path are shipping. The dashboard uses one PC pairing shared by owner devices; Windows still checks local action permissions. Full-shutdown wake over cellular was verified by the owner. A deployed dashboard or fresh repo commit does not prove the paired PC has the matching running agent. |
| **Managed Cafe** | [`launcher/managed/`](launcher/managed/) owns core-only setup, the stable launcher entry and one-use update consent; [`home-remote/managed/`](home-remote/managed/) owns Home packages, migration and rollback. | Regular Cafe 2026.12.24.8 setup/runtime use separate immutable GitHub-verified releases; see the current generated versions table for later publications. Independent one-time per-user setup creates the Desktop shortcut and portable redirect binding without a Home startup task. See the [generated component table](README.md#latest-component-versions) for publication/build evidence and the [current verification checkpoint](#december-25-current-verified-status) for paired observations. Do not infer installed status from a build or release. This is not general Home enrollment. |

**Web Runner connection review:** Published 0.7.17 and the backend's merged
check-only nonce route are separate from the merged action-scheme registration
guard. That guard refuses foreign, partial, machine-wide or cross-view-conflicting
entries and requires immutable old-image proof before replacing a different
canonical managed command. The check-only route's post-entry reconciliation
remains optional and cannot delay a pending action claim. The public page uses
passive fresh same-session contact after paint and a deliberate check-only
button; a first installation cannot be silently proved through a custom
protocol without possible browser consent. Hosted Windows review exercises the
exact published 0.7.16 to 0.7.17 update and registry repair, and its workflow
must rerun when that update fixture changes. The backend's disposable browser
fixture simulates the native ACK; genuine installed Runner and browser consent
acceptance remain unverified. The 0.7.18 build-only route is not publication or
installation authority.
The disarmed retained publisher identity review models a separate actual
GitHub Actions bot initiator and sole genuine owner reviewer with protected
self-review refusal; it does not admit a publisher or the 0.7.18 release.
The dedicated Runner environment, independently established no-admin-bypass
evidence, and real protected approval remain prerequisites.

**Published Home fixes:** [PR #207](https://github.com/fabjoncela/Cs-script/pull/207) fixed the legacy **Switch to managed Cafe** error and [PR #208](https://github.com/fabjoncela/Cs-script/pull/208) added local Starter Settings. The separately verified [Home .3](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.23.3) and [Home .4](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.23.4) releases are immutable, non-Latest prereleases. The paired PC adopted .4 automatically during an uninterrupted Windows session on December 23 at approximately 11:07–11:08 Europe/Tirane; the exact running build and fresh ready check-in were verified.

**Historical .23.6 Home / .23.3 Starter build-only checkpoint:** the combined [Home 2026.12.23.6 build-only run](https://github.com/fabjoncela/Cs-script/actions/runs/51298962086) built and verified the runtime and controller from source b36aac81298c9190c8195a6a329683d4ee15d7b1. The independent [Starter 2026.12.23.3 build-only run](https://github.com/fabjoncela/Cs-script/actions/runs/51301180534) built and verified the dormant Starter package/receiver from source a01fc4b92ea37dda5bf5324fbcc933d8219d64e5. Both publication jobs were skipped. [PR #220](https://github.com/fabjoncela/Cs-script/pull/220) added exact-artifact Home promotion code at 87e39ff0d13f2eb24ceb95cfe997a2a5d7520850; that merge did not publish Home or Starter, change installed pairing, or run a paired trial. Do not treat build/proof success as a live update, Starter activation, or rollback verification on the gaming PC.

The .6 controller build-only candidate failed the paired native startup resource gate with exit 66 after an approved staged replacement on December 23. Its separately added maintenance capability marker was not counted by the native resource reader. The approved Restore transaction restored the previous controller and protected runtime selection, and .4 checked in ready with the existing pairing. This verifies controller maintenance recovery, not runtime-update rollback. The fix admits only the exact release-only maintenance marker and tests the actual release candidate resource gate. Keep .6 unpublished; build and verify a fresh candidate. Also run the preflight proof and installer in separate Windows PowerShell processes; repeated ReflectionOnlyLoad of the same image can fail in one application domain.

**GitHub Managed Home Desktop route:** the controller now handles `--home-desktop` directly for authenticated GitHub Home enrollment. It verifies the committed controller/route, Home mode and pairing, reads only the confirmed runtime selection under the activity fence, and holds the exact GitHub-verified launcher and desktop lease while its foreground UI runs. CS2, pending runtime/controller maintenance, and competing desktop launches defer or fail closed. It never selects an arbitrary BAT or silently falls back to portable after a rejected enrollment. A completed enrollment creates `Cafe.lnk` through the existing create-only Windows Desktop adapter; existing shortcuts or an existing shortcut ownership proof are preserved. The link uses the fixed controller entry, so later runtime updates require no shortcut change. On the existing pilot .4, the desktop shortcut was absent; these changes are not paired-tested or published yet. Legacy BATs remain intact until the new route is verified, and the configured recovery BAT must remain available until its legacy recovery dependency is retired.

**Home controller maintenance diagnosis:** the .24.1 local Stage attempt deferred before changing anything because the new idle desktop check called a private module function by bare name from a GetNewClosure scope. Capture FunctionInfo before closing over it. The installer reports each transaction stage and a specific idle reason (CS2, desktop/recovery lease, session, route or agent occupancy), using only fixed codes and exception type/category, never raw exception text or pairing data. The bounded local `controller-maintenance.log` is under the Managed directory; logging failures do not affect the transaction. Regression tests cover the real private-command closure, contested desktop lock, changed route and redaction. The independently verified .24.1 candidate remains unchanged; use the corrected, independently authenticated installer source to stage it.

**Paired .24.1 controller startup:** corrected independent installer staged all four authenticated files and returned `ControllerStagedForHealthCheck`; native task started and exited 75 with no fresh agent status, review still pending and no Desktop shortcut. Read-only boot verified retained .4 runtime and exact sign-in route, and prelaunch function setup was verified without starting a live tray. The failure is not yet isolated past the native boot/tray boundary. Keep the authenticated recovery available; do not publish .24.1 or remove legacy files. Add safe phase/result diagnostics for native sign-in, tray start/return/exception and maintenance confirmation; keep health callback free of shortcut provisioning. Once the previous controller is restored, test a fresh verified controller candidate. Create the shortcut only through the approved route after successful health, or during ordinary completed enrollment startup.

**Historical paired controller checkpoint, December 24:** [Home runtime 2026.12.24.4](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.24.4) auto-updated at normal startup. [PR #232](https://github.com/fabjoncela/Cs-script/pull/232) reproduced the failed protected-review reread in a real PowerShell script-file callback and fixed the controller scope, safe deferred recovery, and controller-bound Starter guard. The [build-only controller .24.7](https://github.com/fabjoncela/Cs-script/actions/runs/51611733431) passed all Windows checks, independently verified proof, and on December 24 at 16:17 Tirana successfully staged, authenticated a real no-job poll, finalized the review, and checked in online with a single retained .24.4 agent. Pairing was unchanged. Then-installed controller SHA-256: 2621447178673c28ca92010d4dbb9d521ab0f0eb7e64dfe9ab171dbdf8f2bd3a; the .24.7 runtime was not published. The later .24.8 controller replaced it (see the Desktop follow-up). One local owner/pair-bound permission permits subsequent verified maintenance with no repeated Y, and same-user graceful quit works. Older controller trials .24.3 through .24.6 restored healthy prior controllers; this is controller recovery, not a real runtime rollback test. Managed Starter enrollment is separate and not active on the paired PC; controller-bound Starter receipt rebinding remains future work before replacing a controller with such an enrollment.

**Desktop route follow-up:** the official `Cafe.lnk` was created pointing to the fixed verified native entry with `--home-desktop`. The first real shortcut launch verified the selected package, but a WinForms callback failed to resolve a launcher function in the controller module scope. The fix runs the exact held payload at top level in a dedicated STA runspace, with the same local settings/pair gate and leases retained. A real diagnostic launch opened the full CafeLauncher CS2 Setup Center, and a regression fixture exercises the WinForms callback and restores environment/leases. The exact [build-only .24.8 controller](https://github.com/fabjoncela/Cs-script/actions/runs/51615021759) was installed at 16:47 Tirana on December 24, controller SHA-256 33cbfe8578157408c3e93c77fe8b7c282ddf608791999479e947fd3141e0a589, ControllerConfirmedHealthy. The installed Desktop link opened the actual CS2 Setup Center at 16:49 after a transient activity-lock busy message; retained .24.4 agent remained online and pairing unchanged. Existing legacy recovery references remain protected; no old Cafe BATs were found on the paired Desktop. Future controller releases should additionally test the packaged installed-link journey, real window and read-only Settings navigation in an interactive disposable Windows fixture; The subsequent source fix waits up to 2.5 seconds for the activity lock before displaying a precise Busy message; it rechecks CS2 and retains all runtime verification gates. A real disposable lock fixture verifies transient acquisition and timeout. The installed .24.8 controller does not yet contain that retry. Web Runner Latest remains 0.7.15.

**Home Settings follow-up:** The real desktop Home Remote settings previously displayed the review-required label even inside a verified launch; it only recognized the tray context. The new verified desktop lease gate recognizes Managed Home and uses the exact attested sibling HomeRemote script, not a second portable add-on. The legacy Starter Settings cold start checked a native file identity type before the first pinned read initialized it. The fixed ordering holds approval bytes, verifies the signed policy, then checks the held identities; local-only historical retirement still requires exact signed ownership and the current verified pairing. Read-only probing on the paired PC confirmed HistoricLocalOnly after the fix, with no Off/Remove action. Home 2026.12.24.9 was published immutable and automatically adopted on the paired PC after the verified controller .24.9 was installed and the retained tray exited. The actual Desktop shortcut opened the full CS2 Setup Center. The real Starter modal still refused, however: the dedicated Windows PowerShell runspace registered ConvertTo-SecureString as the genuine Microsoft.PowerShell.Security snap-in with no module path. A cold isolated WinForms callback using exact held runtime bytes reproduced SecurityInitFalse on the old check. The corrected initializer verifies the exact native manifest export, same implementing type, GAC provenance, and expected registered security snap-in, rejecting shadow commands. The corrected paired read-only callback returned HistoricLocalOnly; no Off/Remove or pairing change. Native isolated WinForms and historic ownership fixtures passed. This additional source fix requires a new verified Home runtime; do not claim the .24.9 Starter modal is fixed. Local maintenance quit on the old tray sometimes deferred despite idle status because the one-shot request can meet a transient activity fence. New local-only bounded retry retains the single same-instance event for up to 15 seconds only after an activity-busy result, cancels on any other guard refusal, and logs safe result codes. Native fixtures verify transient acquisition, CS2 cancellation and timeout; it never force-quits or retries a remote job.

**Controller maintenance single-approval pilot:** On December 24, the .24.2 candidate passed staging and entered the retained .4 tray, but the required health gate returned VerifiedTrayTrialFailed before confirmation. Restore brought .4 back online. Do not publish .24.2. StageAndCheck in the independently authenticated local installer combines exact verified staging, one start of the unchanged sign-in task, a bounded fresh check-in observation, and automatic exact previous-controller restore and restart only when the candidate has definitely exited unconfirmed. One local approval covers the transaction; a running or uncertain task is never stopped or restored over. On December 24, the published .24.3 runtime automatically installed at normal startup and checked in online (verified exact hash and one worker). The .24.3 controller trial staged, reached the paired poll with no job, but the confirmation returned Rejected; the single-approved transaction automatically restored the previous controller and restarted the retained .24.3 agent, which checked in fresh. This proves automatic controller recovery, not runtime rollback. Subsequent code binds the callback to the originating controller module, adds fixed finalization reasons and avoids repeated CIM alias confirmation prompts; the exact paired acceptance remains to be confirmed.

**Automatic controller maintenance TODO (owner now requests this as a priority):** Normal Home Agent runtime auto-updates already work after enrollment. Controller replacements currently require the paired Windows user to approve a local maintenance handoff. Later, consider a separate minimal, independently GitHub-verified controller updater with one-time explicit opt-in, fixed release family and provenance, idle/CS2/desktop/remote-job gating, exact owner and existing pairing, atomic staged replacement, fresh paired check-in, and automatic recovery to the previous verified controller. Leave ordinary Quit and Off respected; no unattended arbitrary command execution, ProDesk passphrase or purchased certificate. Must not weaken existing verification or rollback. A same-owner Windows-session one-shot graceful Quit request is implemented in source; it uses the existing idle fence, rejects CS2 and active work, and does not force-stop or expose a dashboard action. It is not live until a verified runtime containing it is installed. The local controller maintenance opt-in is implemented in source as an owner/pair-bound CurrentUser-protected consent receipt, with Enable/Disable/Status and a single local dialog. The exact verified StageAndCheck installer can use that saved consent without a console Y prompt; the local graceful Quit helper signals only the current verified same-session agent, and normal idle/CS2/job checks still apply. Both need release and paired verification. Automatic discovery of new controller releases remains future work; no new background service or backend command is added.

**Mode boundary:** Internet Cafe mode does not fetch or start the Home Agent, pair a PC, or install a Home startup task. Home features must remain opt-in. The public Web Runner is independent of both modes. For exact deploy state, use the [backend context](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#private-prodesk-home-remote-dashboard) and the paired PC's reported build, not the launcher release marker.

## GitHub-attested managed runtime and Home pilot

- The verified Windows startup controller preserved pairing and the previous verified fallback during the initial `.1` cutover. [PR #204](https://github.com/fabjoncela/Cs-script/pull/204) merged the GitHub Home update and rollback path to main (`3e07d02`). After the verified controller upgrade, starting the agent automatically downloaded the [immutable Home `2026.12.23.2` release](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.23.2). One agent checked in ready with its existing pairing. The Home release did not become GitHub Latest or alter the separate Web Runner.
- Auto-update requires one-time local opt-in. It checks at startup and every four hours during an idle signed-in session, staging only newer immutable GitHub Home releases. Downloads run outside the tray and remote-job loop. The idle tray yields to its controller, never to a dashboard command. Games, a locked desktop, foreground Cafe, remote jobs and Pause defer the switch. Normal tray Quit never reopens it. The .2 to .4 switch during an uninterrupted session was observed and verified on the paired PC.
- The **Update Managed Cafe** Settings action (source implementation; requires a release containing the corresponding verified runtime and controller/entry) reuses the existing official updater. In Managed Home, accepting the local prompt signals only the already-running same-user Home controller to check early, then voluntarily closes Cafe. The controller's fixed session-local owner-only event is bound to the current pairing, controller, runtime version and source; no command, path, version or release is accepted from the UI. Normal idle/CS2/job/Pause/desktop gates, immutable proof, authenticated trial/check-in/rollback, and the separate scheduled Starter cadence remain unchanged. If the controller is older/off or not enrolled for auto-update, the button cannot queue a request. In Core, accepting asks the verified parent to run its existing foreground update/consent/reopen cycle again after the child closes; no Home component is installed. Older Core parent entries still check immediately when the user closes and reopens the official shortcut. The legacy portable update and Web Runner routes are unchanged. The controller log records fixed manual discovery start/outcome codes; a queued request is not evidence that a release installed.
- A candidate cannot dispatch work until its fresh paired check-in confirms the protected selection. A failed trial preserves the last verified runtime and is not automatically retried; restart after interruption reads the same protected state. Rollback passed Windows fixtures but has **not** been exercised on the paired PC. Do not publish a bad release to test it.

The dedicated `.github/workflows/cafe-managed-github-release.yml` prepares exact core-only or Home runtime archives without an owner signing key, under separate `cafe-github-core-v...` and `cafe-github-home-v...` tags. It attests both the manifest and ZIP with GitHub-hosted build provenance and exercises genuine verification before retaining review artifacts. `launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1` requires independently pinned Windows GitHub CLI and trust root, fixed repository/workflow/issuer, exact tag and source commit, hosted runner, closed family inventory, matching version and a strictly newer high-water version. It does not expose an executable path or authorize any live activation. Existing RSA verification and Web Runner behavior are unchanged.

Build-only review runs do not publish or activate a package. Production Home publication is separately protected and publishes checked immutable assets without making them Latest. Do not use a review archive, old unsigned candidate or throwaway key to replace an installed publisher, task or pairing. See `launcher/managed/GITHUB-RUNTIME-RELEASE-REVIEW.md` for intake and provenance.

## Backend integration in the current launcher

The client uses the CafeLauncherBackend API for profile, graphics, CFG, and graphics-history reads. When the API is unavailable, it reads the public `cafelauncher-backend-mirror` snapshot after checking the manifest hashes. A mirror revision older than the latest revision this PC has verified is rejected; mirror-sourced values require confirmation before Edit, Apply, Play + Exec, or Apply Graphics because the mirror may lag a backend update this PC has not seen. A primary backend revision lower than this PC's saved revision triggers a warning that defaults to cancel; continuing requires explicit confirmation of an intentional restore. There is one cloud behavior; there is no GitHub-only mode switch. Active profile writes go only to the backend. The launcher keeps failed edits in a local pending queue and verifies successful backend writes by reading them back. Before another profile-editor save, an uncertain queued write must be retried, explicitly discarded after fetching the backend version, or left untouched by canceling. Retry uses the exact queued payload. Sync requires a session token held in memory; a restart requires the token again. Pending edits left by the older GitHub-based launcher remain blocked until explicitly resolved.

The dashboard's top-right read-source label shows the most recent cloud source: Backend API, GitHub fallback, or local data when both cloud reads fail. GitHub API remaining-request status is visible only while the verified mirror is the active fallback.

### Three-repository flow

| Repository | Role |
| --- | --- |
| `Cs-script` | Windows BAT, public Web Runner, private Home Agent, and managed installer/updater source. The ordinary launcher updater downloads `cafe.bat` here; a validated `main` BAT is also copied to Google Drive. |
| `cafelauncher-backend` | Authoritative profile/graphics/CFG API and database; public web action tickets and launcher packages; separate private Home Remote dashboard, queue, Wake-on-LAN relay and dashboard deployment. These are separate services/release paths. |
| `cafelauncher-backend-mirror` | Generated, public, read-only fallback snapshot of backend data. The backend mirror worker publishes it; do not edit generated data files directly. |

Launcher code and backend deployment follow separate paths:

```mermaid
flowchart LR
    CS["Cs-script main<br/>launcher source"] --> CI["Launcher validation"]
    CI --> DRIVE["Google Drive<br/>distribution copy"]
    CS -. "launcher checks here and downloads updates" .-> LAUNCHER["Running CafeLauncher"]
    BACKEND_REPO["Backend repo main"] --> BACKEND_CI["Tests and schema check<br/>against Cs-script main"]
    BACKEND_CI -->|"if checks pass"| SERVICE["Deploy backend service"]
```

At runtime, profile data follows this path:

```mermaid
flowchart LR
    LAUNCHER["CafeLauncher"] -->|"profile, graphics, CFG, and history reads; authorized saves"| API["Backend API and database"]
    API -->|"mirror worker publishes generated snapshot"| MIRROR["GitHub mirror repo"]
    LAUNCHER -. "if API is unavailable: verify manifest, hashes, and revisions, then read" .-> MIRROR
```

In plain terms:

- **Launcher updates:** The running launcher checks Cs-script GitHub for a newer `cafe.bat`. If the user accepts, it downloads from GitHub, checks the file size, Git blob hash, and PowerShell syntax, then backs up and replaces the local file. Separately, validated `main` releases are copied to Google Drive for distribution.
- **Profile reads:** The launcher requests profile, graphics, CFG, and history data from the backend API first. If that is unavailable, it verifies the mirror manifest, hashes, and revisions before using mirror data; mirror-sourced actions can require confirmation because the mirror may lag.
- **Profile saves:** Save & Sync sends the profile, graphics, and CFG bundle to the backend with its expected revision. The launcher reads the result back; an uncertain failed save stays in the local pending queue. The backend mirror worker publishes generated data to the read-only mirror.
- **Backend deployment:** A push to the backend repo's `main` runs tests and a schema check against Cs-script; a passing `main` revision is deployed. Other branches run checks without deploying to production.
- **Backend launcher releases:** The backend has a separate immutable release API. The web runner checks its latest launcher manifest and reuses a locally cached package after validating size and SHA-256. It also checks the current Cs-script `main` launcher through the fixed GitHub Contents API endpoint and prefers it only when its validated `CAFE_RELEASE` version is newer and it supports the requested action. GitHub content is checked against its exact size and Git blob SHA, cached for three minutes, then refreshed using the saved ETag; a 304 reuses verified bytes, while changed content is downloaded and hash-checked. If GitHub cannot be reached, the runner continues with the verified backend package. This makes merged launcher fixes available to web actions without manually publishing each package; `tools/Publish-WebActionPackage.ps1` remains available for deliberate immutable backend releases. The ordinary CafeLauncher updater and Google Drive distribution still use their existing path.

The backend integration ships as part of the launcher through its established Google Drive distribution. The separately hash-pinned graphics module can accept a preset supplied by the launcher, so Apply Graphics uses the backend or verified mirror preset.

The read-only profile viewer in the sibling `CafeLauncherBackend` repository loads its profile list, sections, field labels/groups, and enum labels from `/v1/viewer-schema`; ordinary profile and graphics values are rendered from the API response. When changing launcher profile fields, the profile roster, graphics schema, or profile/graphics/CFG API contract, run the cross-repository profile schema parity check. Backend CI checks against current `Cs-script` main, and this repository's `.github/workflows/profile-schema-parity.yml` checks launcher changes against backend main. New launcher fields/profiles must be added to backend validation and viewer metadata first; the backend can safely expose additions before the corresponding launcher change merges. Do not deploy the backend unless deployment was requested.

Web Play + Exec installs and SHA-verifies the selected profile CFG and reset baseline in the detected, pinned CS2 `game\csgo\cfg` folder. After asking Steam to launch CS2, it waits up to 60 seconds for the CS2 process; Steam accepting the request alone is not treated as a successful launch. A detected process confirms startup and the CFG launch request, but does not read back each in-game setting. Apply Graphics separately writes and reads back the selected Steam account's video config and reports unsupported settings.

Main project files:

- `AGENTS.md` — entry-point instructions Codex automatically reads; directs it to this context file.
- `cafe.bat` — launcher UI, profile persistence and sync, Windows/NVIDIA operations, module loader.
- `profiles/<ProfileName>.json` and `graphics/<ProfileName>.json` — retained profile/graphics files in this repository; the running launcher reads current cloud data from the backend API or its verified public mirror.
- `graphics/ApplyGraphics.ps1` — validated CS2 video settings editor and backup/replace logic.
- `tools/Test-*.ps1` — Windows PowerShell 5.1 tests, mostly fixture or mock based.
- `tools/Publish-WebActionPackage.ps1` — requires the exact independently approved clean source commit, launcher SHA-256, graphics Git blob and SHA-256, checks the launcher's graphics pin and compiles an inert checker from the exact approved Web Runner source for all seven named actions. Use `-OfflinePreflightOnly` for no network or token, or `-PreflightOnly` to read only the current backend manifest without upload. Actual publishing additionally requires an exact clean approved backend publisher source, the fixed backend origin, explicit PUBLISH confirmation and existing separate publisher token. Redirects are refused. This does not update the Web Runner binary, Latest, Core/Home artifacts or Drive.
- `.github/workflows/cafe-syntax.yml` — Windows PowerShell validation in CI.

## Feature map

| Area | Implementation | Focused verification |
| --- | --- | --- |
| Profile editor, persistence, and backend sync | `cafe.bat`: `Show-ProfileEditor`, `Refresh-ProfileFromBackend`, `Sync-ProfileToBackend`, `Start-CafeBackendRetryHealthCheck` | `Test-ProfileSave.ps1`, `Test-BackendRetry.ps1`, `Test-BackendMirrorFreshness.ps1`, `Test-GitHubSyncAuth.ps1`, `Test-ProfileCfgSensitivity.ps1` |
| Profile and CFG history | `cafe.bat`: `Show-ProfileEditor`, `ConvertFrom-CafeBackendProfileHistory`, `Get-CafeBackendProfileHistoryRevision` | `Test-ProfileHistory.ps1` |
| CS2 graphics apply and history | `graphics/ApplyGraphics.ps1`; `cafe.bat`: `Invoke-GraphicsOnly`, `Get-ProfileGraphicsHistory`, backend/mirror history adapter | `Test-Graphics.ps1`, `Test-GraphicsHistory.ps1`, `Test-GraphicsHistoryAsync.ps1`, `Test-GraphicsHistoryUI.ps1`, `Test-NvidiaCompatibility.ps1`, `Test-NvidiaDvcFallback.ps1` |
| CS2 settings capture, Extras editor, and crosshair share-code import/preview | `cafe.bat`: `Get-CafeCS2GraphicsCapture`, `Get-CafeCS2UserConvarsCapture`, `Get-CafeCS2UserKeysCapture`, `ConvertFrom-CafeCS2UserConvarsText`, `ConvertFrom-CafeCS2UserKeysText`, `Show-CafeCS2CaptureOptionsDialog`, `Show-CafeCS2CaptureReviewDialog`, `Invoke-CafeCS2CaptureReview`, `Show-CafeCS2ExtrasDialog`, `ConvertFrom-CafeCS2CrosshairShareCode`, `ConvertTo-CafeCS2CrosshairPreviewModel`, `Draw-CafeCS2CrosshairPreview`, `Show-CafeCS2CrosshairPreviewDialog` | `Test-CS2GraphicsCapture.ps1`, `Test-CfgSensitivitySync.ps1`, `Test-CrosshairShareCode.ps1` |
| Steam/CS2 discovery, CFG install, and Play + Exec | `cafe.bat`: `Get-SteamLibraryRoots`, `Install-ProfileCfg`, `Get-CS2SteamLaunchArguments`, `Start-CS2WithProfileCfg` | `Test-SteamPathDiscovery.ps1`, `Test-ProfileCfgInstall.ps1`, `Test-SteamLaunchOptions.ps1` |
| Web profile actions, FACEIT-gated Do All, and result mapping | `cafe.bat`: `Get-CafeFaceitAcLoginStatus`, `Wait-CafeFaceitAcLogin`, `Invoke-CafeWebApplyProfile`, `Invoke-CafeWebApplyGraphics`, `Invoke-CafeWebPlayExec`, `Invoke-CafeWebDoAll`; `graphics/ApplyGraphics.ps1`; `web-runner/CafeLauncherWebRunner.cs` | `Test-CafeLauncher.ps1`, `Test-WebPlayExec.ps1`, `Test-WebProfileActions.ps1`, `Test-WebRunnerCompatibility.ps1`; backend action tests in `cafelauncher-backend/test_backend.py` |
| Workshop cleanup | `cafe.bat`: `Get-CafeWorkshopCleanupSnapshot`, `Remove-CafeWorkshopItems`, `Show-CafeWorkshopCleanupDialog` | `Test-WorkshopCleanup.ps1` |
| Home PC FACEIT login assistance | `cafe.bat`: `Get/Save-FaceitDeviceSettings`, `Protect/Unprotect-FaceitCredentialRecord`, per-profile encrypted sync status, `Sync-FaceitCredentialRepository`, `Install-FaceitPortableRuntime`, `Invoke-FaceitProfileLogin`; AutoHotkey tries the official Log in controls on the Chrome landing page and in the Anti-Cheat client, with a manual fallback; neither flow replaces the generated OAuth URL | `Test-CafeLauncher.ps1`, `Test-FaceitAutomation.ps1` |
| Logitech live DPI | `cafe.bat`: `Set-LogitechLiveDPI`, `Invoke-LogitechDPISetAndReadback` | `Test-LogitechDPI.ps1`, `Test-SuperlightDevice.ps1` |
| Action result reporting, PC diagnostics, and fallback GitHub quota display | `cafe.bat`: `Set-StepResult`, `Write-Log`, `Add-LiveLogLine`, `Get-PCDiagnostics`, `Set-CafeGitHubRateLimitDisplay` | `Test-StepResults.ps1`, `Test-GitHubRateLimit.ps1` |

`Get-PCDiagnostics` retains its default text report for the Windows dashboard. Its additive `-AsObject` mode performs only local Steam/CS2 path and active-session detection, without the diagnostics dialog, hardware scan, or installed-app scan. It returns schema version 1 with the detected Steam executable and library paths, the uniquely validated CS2 install/config paths when available, and a boolean indicating whether the current Windows user has an active Steam session. It omits the Steam account ID. `NOT_UNIQUELY_DETECTED` means the existing no-prompt discovery did not return one validated CS2 config target; this may mean no install or multiple installs.

The optional web-action plan and request/result contract are in [`plans/cafelauncher-web-app-plan.md`](plans/cafelauncher-web-app-plan.md) and [`plans/cafelauncher-web-action-protocol.md`](plans/cafelauncher-web-action-protocol.md). The `web-runner/` source claims short-lived requests, verifies the cached/downloaded launcher against the backend release manifest and checks for a newer verified GitHub `main` version, then dispatches Apply profile, Apply game graphics, and Play + Exec through structured action modes; Detect PC remains available to runner/API diagnostics but is not shown in the player web UI. Profile action tickets pin the current backend revision; the runner passes it to CafeLauncher, which fetches and verifies the immutable profile/graphics/CFG bundle for that exact revision. The browser profile summary revision is checked at ticket creation and refreshed once if stale. A newer GitHub launcher is selected only if its version is newer than the backend package and it supports the requested action; backend bytes remain the fallback when GitHub is unavailable. The page attempts a runner warm-up on open, throttled to once every four hours per browser profile. It updates the runner and primes only hash-verified launcher and helper caches; it does not apply settings. Windows/browser may ask before opening the local protocol handler, and first-time runner setup remains required. Web actions expose a Stop action control; the backend records the browser's request and the runner polls it while PowerShell is active. A stop before PowerShell starts is CANCELED; stopping a live action terminates the runner's PowerShell process and reports INTERRUPTED because earlier changes may already have happened. Runner v0.7.3 accepts a complete schema-checked action result after it has been stable for two seconds, then closes a lingering PowerShell host rather than waiting for its timeout. Runner v0.7.4 includes safe timeout diagnostics in the result; profile and graphics actions report separate action-return, JSON-serialization, and result-file-write stages to identify where a missing final result stalled. Runner v0.7.5 automatically selects a newer hash-verified GitHub `main` launcher over an older backend package. Runner v0.7.6 performs the page-open warm-up, downloads the pinned profile helper caches when needed, and passes backend-pinned profile revisions to CafeLauncher. The page polls action results at a maximum one-second interval. A rolling local runner log at `%LOCALAPPDATA%\CafeLauncher\Runner\logs\runner.log` records startup, result detection, timeouts, and final backend delivery without request IDs, tokens, or action-result contents. The result panel can download a privacy-filtered text report containing timestamps, runner version, progress events, and result steps; raw local paths and device data are omitted.

Web runner v0.7.1 adds per-user Windows Installed apps metadata (display name, publisher, version, language, and a working uninstaller) during setup. This gives Windows a standard signal that its self-install completed, addressing the Program Compatibility Assistant prompt reported on multiple PCs. Web runner v0.7.10 also embeds an explicit Windows application manifest with `requestedExecutionLevel=asInvoker` and Windows 10/11 compatibility metadata. This prevents legacy installer-detection heuristics from treating the self-copying per-user runner as an unmanifested setup program; the release workflow runs a regression check that the manifest is present and passed to the compiler. The earlier Installed apps registration remains in place. The PCA warning was reported on a fresh friend-PC install; the manifest fix is intended to prevent recurrence, but must still be verified on a clean Windows PC after release. The uninstaller removes the current-user protocol registration and its own runner file without administrator rights. Web runner v0.7.2 caches the pinned Logitech helper during setup and verifies its SHA-256; if setup cannot reach GitHub, Apply Profile retries and reports helper preparation before profile settings start. Web runner v0.7.3 accepts a complete schema-checked action result after it has been stable for two seconds, then closes a lingering PowerShell host rather than waiting for its timeout. Web runner v0.7.4 includes safe timeout diagnostics (whether the local result file exists and the last progress stage) in interrupted action results. Apply Profile and Apply Graphics report the action-return, JSON-serialization, and result-file-write boundaries separately. The runner writes a rotating local diagnostic log to `%LOCALAPPDATA%\CafeLauncher\Runner\logs\runner.log`, excluding request IDs, bearer tokens, and result contents. Web graphics terminal results convert the internal `APPLIED` outcome to the API-accepted `SUCCESS` step status before upload; the API rejects unknown step statuses. Web runner v0.7.5 checks the verified GitHub `main` launcher on each action and prefers it when its release version is newer than the immutable backend package and the requested action is supported; if the GitHub check fails, the verified backend package remains usable. This removes the need to manually publish the backend package for ordinary merged launcher updates. Runner v0.7.0 adds cancellable action polling while retaining automatic runner updates: each click checks the immutable Cs-script GitHub release manifest, verifies downloaded bytes against size and SHA-256, installs a newer version side-by-side, updates the per-user protocol registration, and resumes the pending action. The first download still needs to be opened once to install/register the protocol. After a runner update, the first successful action refreshes any profiles with pending local edits from verified primary-backend snapshots, then clears those pending edits and queues; the one-time marker is consumed, so edits made later are not silently discarded. If the primary backend cannot provide verified current snapshots, local edits remain and the action stops. Under Deep Freeze, if LocalAppData and the per-user protocol registration are reverted, staff must provision the base image or repeat setup after each reset; runner updates on a restored older image happen on that image's first web action.

The four web actions use one immutable primary-backend profile/graphics/CFG history bundle and fail closed on unresolved local edits or stale revisions. Web Apply Profile does not require Steam to be signed in: it accepts Steam account ID 0, while requiring the Steam executable, one uniquely detected CS2 installation, and a validated CFG directory. Before CFG installation it rechecks the Steam session state and pinned CS2 target; the selected profile CFG is shared by that CS2 installation rather than stored under one Steam account. Apply Graphics remains account-specific and requires an active Steam account to select that account's cs2_video.txt. When LaunchApps is enabled, Apply Profile uses the shared Launch-ProfileApps routine to start Steam and FACEIT, open matchmaking and the configured profile site, and open Mouse Pointer Options; it skips G HUB to protect the applied live DPI. Apply Graphics does not launch those apps. Play + Settings uses the existing pinned CFG installation and Steam launch safeguards. See the current Do All workflow below for FACEIT verification and recovery. The live detector and screenshot sample were verified on this workstation. On 2026-12-16, the full Do All chain was exercised live: Apply Profile, Game Graphics, and Play + Settings all ran in order and CS2 launched. Game Graphics and launch succeeded; Apply Profile returned PARTIAL because NVIDIA PhysX selection and scaling override still require manual confirmation. Do All preserves the names of partial substeps in its result and avoids implying that CS2 failed to start. Cafe-PC variation remains untested. The verified graphics loader, web progress, pinned helper verification, structured results, stop control, and interrupted-result safeguards remain shared with the individual web actions. The web page uses the self-installing runner, which registers cafelauncher:// for the current Windows account without admin rights. Reset-protected cafe PCs still need staff provisioning in the saved image or maintenance cycle. Automated tests use mocks and do not launch FACEIT, Steam, or CS2; production HTTPS, protocol activation, Deep Freeze persistence, and cafe-PC action parity remain unverified. Keep ordinary double-click behavior unchanged.

Use this map to locate the implementation and focused test. The full verification command list is below.

## Lightweight Cafe opening logo (review source)

The [FC splash review](docs/PORTABLE-FC-SPLASH-REVIEW.md) uses a single static ring/wordmark drawn on the existing desktop UI thread after verified dispatch, before the existing main window. No new process, artificial wait, animation timer or action/test/headless popup. The existing measured main first Paint remains the handoff; managed verification is unchanged. Actual startup latency reduction is not claimed.

## Managed Cafe local action status card (review source)

The existing managed-only Dashboard profile details area reserves a right-hand 36% column for the action status card, without covering the version/source header or changing profile selection, button layout or permissions. The action card uses a single title-left/status-right header row, with unchanged action/step/last-result labels spanning both columns; this visual-only change gives the result 22px more space. The card consumes an invocation-bound native callback, in-memory local step/effect evidence and explicitly scoped Do All/Repeek structured results; it does not read logs from disk, start a worker, or open another window. RUNNING is yellow, FAILED red, confirmed COMPLETED green, and PARTIAL/unknown amber (system text colors in high contrast). The last result remains visible while another action is running. A return without evidence never becomes COMPLETED: native Play + Exec distinguishes a Steam launch request from confirmed game startup, pending Logitech work remains partial, and Capture only reports staged editor values, not a save. Existing action dialogs, Live Logs, safety checks and remote Runner behavior remain unchanged. The disposable native UI fixture tests layout at the minimum usable profile pane, evidence and mode isolation; no actual gaming action or live installation is performed.

## Profile editor and CS2 graphics UI

`Show-ProfileEditor` contains one tab control. The **Mouse** tab contains Windows mouse controls and the per-profile **CS2 sensitivity** field, labeled separately from Windows pointer speed. Windows pointer speed choices display only their position from `1/11` through `11/11`; the underlying Windows speed values and apply behavior are unchanged. The selected profile's CFG is the only saved source of truth: Edit reads its `sensitivity` command from the backend or verified mirror, and Apply installs that CFG without a JSON override. Legacy `CS2Sensitivity` values in older profile JSON are ignored; exports omit the field. Every profile CFG must contain exactly one valid sensitivity command, checked on read, before Apply, and in CI.

Profile Apply and **Play + Exec** install the selected named CFG through `Install-ProfileCfg`. Profile, graphics, and CFG values come from one verified cloud snapshot for the action. If no cloud snapshot is available, the user must confirm before a local cached/launcher-adjacent CFG is used; the prompt identifies its path and SHA-256. Installation validates CFG sensitivity and verifies both baseline and selected CFG bytes with streaming .NET SHA-256, including in headless Windows workers where `Get-FileHash` may be unavailable; the retired standalone `at.cfg` workflow and embedded fallback are removed.

Typing a value or using **Capture CS2** stages a local pending CFG sensitivity. **Save Locally** keeps that draft in the local profile cache as `PendingCfgSensitivity`, never in the cloud profile JSON. **Save & Sync to Backend** previews and writes the selected CFG bundle, verifies its read-back, and then clears the draft. Capture CS2 is the explicit action that reads the active Steam account's saved sensitivity; opening Edit defaults to the selected profile CFG. The **CS2 / Apps** tab contains the CFG filename/URL, app launch options, and per-profile CS2 graphics controls for:

- CS2 resolution width and height, aspect ratio, fullscreen/windowed mode.
- Highest supported refresh or a user-selected exact Hz.
- NVIDIA scaling: stretch to fill, preserve aspect ratio, or center without scaling.
- NVIDIA profile Apply starts with a read-only capability scan for Windows display modes, Digital Vibrance, Hue, NVIDIA DRS settings, and display-scaling APIs. Unsupported or uncheckable operations are skipped and logged.
- Digital Vibrance uses the extended interface when available. Its legacy fallback queries the supported range, maps the requested percentage to that range, applies it, and verifies read-back. The legacy Digital Vibrance and Hue interfaces are private/undocumented; success is reported only after verification.
- Profile Apply sets NVIDIA Hue to **359°** by default and verifies the driver read-back. Older profile values of `-1` (driver default) are migrated to 359°; the profile editor still allows a custom 0°–359° value.
- DRS settings are handled individually: supported values are written and read back, while rejected or unavailable settings are reported. Display resolution uses advertised modes and verifies the selected mode. GPU scaling validates the topology, applies, and reads back.
- The global NVIDIA DRS apply also sets **Power management mode** to **Prefer maximum performance** and disables the global G-SYNC feature flag (`0x1094F157`), verifying both values after saving and affecting all 3D applications. The user confirmed that flag also turns off the G-SYNC Control Panel state on this workstation, so Apply reports it as APPLIED when the saved flag reads back Off; it does not automate the checkbox UI itself. Each profile Apply also attempts **Low Latency Mode Ultra** only on the NVIDIA profile associated with `cs2.exe`; it writes the pre-rendered-frame, Ultra-enable, and Ultra-mode values, saves, then verifies them in a fresh DRS session. This uses an elevated temporary PowerShell helper and may show a UAC prompt. NVIDIA does not support changing Low Latency Mode through the public NVAPI SDK; the earlier in-process setter returned `-160`, so the new path follows the newer DRS call form used by RHI. A verified driver-profile value does not prove a latency change in game. Current CS2 graphics presets all request in-game Reflex **Enabled + Boost**, which may make the driver setting redundant.
- PhysX processor is requested as global **Auto-select** on profile Apply. An elevated helper first uses NVAPI's compute topology to identify the unique driver-recommended PhysX GPU and converts its physical handle to the driver's GPU ID. It synchronizes that ID under `NVAPI\physxGpuId` and `Parameters\NVAPI\physxGpuId`, and writes `Global\NVTweak\NvCplPhysxAuto=1` plus the matching `Parameters\Global\NVTweak\NvCplPhysxAuto=1` for each NVIDIA registry family found. Writes are read back in each family and rolled back together if a write fails. If recommendation lookup is unavailable, it preserves one existing nonzero GPU ID only when all existing family IDs agree; conflicting/malformed IDs fail closed. The result remains **UNVERIFIED** because registry read-back does not prove the active Control Panel selection; Apply opens NVIDIA Control Panel and asks the user to check the PhysX dropdown. The NVIDIA scaling override checkbox remains manual. Profiles do not change brightness; NVIDIA Control Panel's default is 50%.
- While the profile editor is open, wheel messages over the active Mouse, NVIDIA / Display, or CS2 / Apps tab are intercepted and scroll that tab, including when the pointer is over an input or dropdown. The original message is consumed so the control cannot change its value or selection; the filter is removed when the editor closes.
- The editor shows a **Frame Pacing** section before **Presets**; captions and dropdown options match the CS2 menu. Each setting occupies its own full-width row, with its caption on the left and one control on the right. Anti-aliasing is one dropdown combining the existing `MSAASamples` and `CMAA` profile fields, with no schema change. Older saved values that are no longer offered remain visible as a preserved value until the user chooses a current menu option.

### Potential follow-up: verify CS2 preset application

- CS2 FSR values are reversed from the editor choice order in `setting.videocfg_fsr_detail`: editor/profile values remain `0=Disabled, 1=Performance, 2=Balanced, 3=Quality, 4=Ultra Quality`, while CS2 stores `0=Disabled, 1=Ultra Quality, 2=Quality, 3=Balanced, 4=Performance`. This was confirmed in-game: applying profile Performance (`1`) showed Ultra Quality, and applying profile Ultra Quality (`4`) showed Performance. `graphics/ApplyGraphics.ps1` translates on apply, and `ConvertFrom-CafeCS2VideoText` translates back on capture; the profile schema and existing profile meanings stay unchanged.
- For other suspect settings, confirm behavior against a config captured before and after changing each setting in CS2. If a selector alone does not apply the choice, map the profile choice to every required video-config field and make Capture read back those values. Keep profile JSON field names and established meanings stable.
- References: [CS2 Options Menu config guide](https://steamcommunity.com/sharedfiles/filedetails/?id=3046217806) (community guide; documents menu choices and associated config values); [ValveSoftware CS2 issue #4155](https://github.com/ValveSoftware/csgo-osx-linux/issues/4155) (issue report includes a `cs2_video.txt` sample); [sample `cs2_video.txt` on GitHub](https://github.com/gucu112/cs2-config/blob/master/cs2_video.txt). These are useful investigation references, not an official Valve specification of the setting callbacks.

Each profile's canonical preset is stored independently in `graphics/<ProfileName>.json`: `FabMode`, `ArliMode`, `ArmlMode`, `OliMode`, `BrileMode`, and `Provmode`. The editor validates and displays the selected profile's file; Apply Graphics validates that same profile name before using its settings.

- FabMode, ArliMode, ArmlMode, OliMode, and Provmode default to 1280×960 4:3 fullscreen. Provmode currently copies OliMode's profile and graphics values.
- BrileMode defaults to 1920×1080 16:9 fullscreen.
- Presets request the highest advertised refresh for the selected CS2 resolution. A saved 360 Hz value does not prove the monitor supports 360 Hz.

The editor can copy only CS2 graphics fields from another profile or reset current editor values from that profile's canonical preset. Copying starts with a **Choose a profile to copy from...** placeholder; **Copy graphics** stays disabled until another profile is selected. Neither action saves automatically. Apply Graphics reports confirmed/applied and changed fields, skipped fields, display-mode fallback details, NVIDIA scaling verification, and the backup path. Partial results are shown as warnings.

The **CS2 / Apps** editor's **Capture from CS2** action first asks which groups to read: **Graphics**, **Sensitivity**, **Crosshair**, **Viewmodel**, **HUD and Radar**, **Audio**, and individual bind groups for **Movement**, **Jump**, **Crouch**, **Walk**, **Use**, **Voice**, **Reload**, **Inspect**, **Scoreboard**, **Attack**, **Secondary attack**, **Drop**, **Weapon slots**, **Grenade keys**, and **Scroll wheel**. The **Viewmodel** group also includes supported `switchhands` binds.

- Capture requires CS2 to be closed. It reads selected values from the active Steam account's `cs2_video.txt`, `cs2_user_convars_0_slot0.vcfg`, `cs2_machine_convars.vcfg` (for Audio), and `cs2_user_keys_0_slot0.vcfg` as applicable, then rechecks the active account. Readers validate file sizes, supported names and values; missing entries leave the profile's current values alone.
- A review table compares the selected profile value with the saved CS2 value. Graphics options use readable choices (including the existing CS2-to-profile FSR mapping); console variables show their CS2 menu label and command name. Bind rows show the key, current profile action, captured action, and **Will replace** status for a key collision.
- The user can uncheck individual rows and choose **Import selected** or **Cancel**. Cancel leaves staged data unchanged. Import stages only accepted rows in the selected profile's editor state. Capture does not save, sync, or modify game files.
- Reviewed graphics values flow through the existing graphics preset controls. Reviewed console variables and binds stay pending for the selected profile CFG and use the existing Save Locally / Save & Sync flow, including the exact CFG diff confirmation before a remote write. Other CFG binds remain untouched; duplicate bindings for an imported key are rejected as ambiguous.
- When a reviewed graphics capture includes `RefreshHz`, importing it adds that field even if the current preset uses `Highest` and has no explicit refresh field; the resulting preset uses `Exact` with the captured rate.
- Supported console-variable groups include sensitivity, crosshair, grenade-crosshair, scope-dot, viewmodel, HUD/radar, and the explicit numeric/boolean audio set. The capture schema accepts supported values only after validation. Bind actions use an explicit allowlist for common movement, combat, interaction, weapon-slot, grenade-slot, voice, reload, and viewmodel hand-switch actions; scroll-wheel keys can use a single supported action. Explicit saved unbinds are reviewed when they match a supported current profile or launcher-baseline action. If a captured action is also still bound to another key that CS2 did not list, Capture shows an optional **Possible leftover** row that can be checked to clear the old key; the user decides whether to remove that old bind. Missing saved binds are never cleared automatically.
- When sensitivity is imported, it appears on the **Mouse** tab. A captured push-to-talk key also updates the profile's existing voice-key field so Save & Sync does not overwrite it with an older value.
- The implementation and parser/review fixtures are in `tools/Test-CS2GraphicsCapture.ps1` and `tools/Test-CfgSensitivitySync.ps1`; the graphics fixture retains FSR mapping checks.

### CS2 Extras editor

The **CS2 / Apps** profile editor has an **Edit Extras** action that opens a separate modal window with Crosshair, Viewmodel, HUD and Radar, Audio, and Binds sections. It reads the selected profile CFG plus the launcher's baseline, overlays any already-staged values, and shows CS2-style setting names beside command names. The convar catalog includes the supported capture names and recognized settings already in the selected profile CFG.

- Each setting can be edited directly; entering `0` is a real numeric value. Blank values and the **Reset selected to default**, **Reset section to defaults**, or **Reset selected group** buttons stage removal of that profile's override. Reset is stored as a separate pending sentinel and removes the matching CFG line during Save & Sync; it does not write `0` or `unbind`.
- Binds show the current profile action and editable action. Common movement, jump, crouch, walk, use, reload, voice, inspect, scoreboard, attack, drop, weapon-slot, grenade-slot, and scroll-wheel actions are available through an explicit action list.
- Scroll-wheel option lookup supports both profile hashtables and ordered staged bind maps.
- Staging bind replacements asks for confirmation and names the key/action changes. Moving push-to-talk identifies the old key that will be removed and keeps the profile's separate voice-key field in sync. Only one push-to-talk key may remain active.
- The existing **Push-to-talk key (CFG)** selector and Extras Binds editor share the same staged PTT choice. Extras displays the selector's current choice. If the selector disagrees with a staged PTT bind, saving removes that stale generic bind and sync uses the selected profile voice-key value; matching PTT actions staged by Extras or Capture remain intact. Explicit reset markers and unrelated staged binds are preserved.
- Extras stages into the same per-profile pending convar/bind maps as Capture CS2. It changes no CS2 files or remote data by itself. **Save Locally** persists the pending maps; **Save & Sync to Backend** applies them to the selected profile CFG with the existing exact diff confirmation and read-back verification.
- The CS2 / Apps editor's **Paste Viewmodel** action accepts semicolon/newline-separated commands for `viewmodel_fov`, `viewmodel_offset_x/y/z`, `viewmodel_presetpos` (0-2), `cl_prefer_lefthanded`, and safe `bind KEY switchhands` commands. It validates every command before staging anything, applies per-setting numeric ranges, and merges into that profile's pending CFG convars/binds while preserving other staged and saved values. Built-in presets cannot be mixed with custom offsets; selecting a built-in preset stages removal of custom viewmodel overrides, while custom values default to preset position 0. Hand-switch binds are staged without execution, and cannot take over the selected push-to-talk key. Repeated pastes update matching keys while retaining earlier ones; **Save Locally** or **Save & Sync** commits them through the existing profile flow. Pasted text is never executed as console input.
- Regression fixtures for CFG reset sentinels, numeric zero, added bind groups, and editor wiring are in `tools/Test-CfgSensitivitySync.ps1` and `tools/Test-CS2GraphicsCapture.ps1`.

The **Mouse** tab can also import a pasted crosshair share code offline. It supports legacy `CSGO-...` versions 1, 3, and 4 plus current `CS...` version 1, validates the base-57 code and checksum, and shows the decoded convars and conversion notes before staging. Share-code import merges decoded crosshair and scope-dot convars into the selected profile’s staged settings, preserving sensitivity and any other staged groups while incoming crosshair values replace matching staged crosshair keys. It changes no game files and waits for Save & Sync and the existing CFG diff confirmation before publishing. Legacy-v1 codes lack a source-resolution field and can only be approximated; weapon-dependent gap and retired outline thickness are called out when present.
- The decoder is a local PowerShell implementation based on the documented layouts in `akiver/csgo-sharecode` (MIT); CafeLauncher does not require Node.js or network access to decode. Attribution and license text are in `THIRD_PARTY_NOTICES.md`. Scope-dot and grenade-crosshair convars are supported by the selected profile CFG writer.

### CS2 crosshair visual preview

CafeLauncher adds a custom WinForms confirmation dialog before crosshair values are staged. `ConvertTo-CafeCS2CrosshairPreviewModel` validates the decoder output; `Draw-CafeCS2CrosshairPreview` draws using the panel's `Paint` event and .NET `System.Drawing`. It renders cross, circle, square, dot-only, and quadrant style families separately. Static Quadrant (style 9) uses the decoded quadrant-size ratio for four short diagonal ring arcs with outer radius `max(1, gap) + thickness`; length does not affect this style. `New-CafeCS2StaticQuadrantRaster` evaluates radial and angular edge coverage, fill and outline opacity, and linear-light color blending per native game pixel, then `Draw-CafeCS2CrosshairPreview` enlarges the raster with nearest-neighbor sampling. The geometry follows the MIT-licensed [`setposgg/cs2-crosshair`](https://github.com/setposgg/cs2-crosshair) port of the 2026-10-08 CS2 client; attribution is in `THIRD_PARTY_NOTICES.md`. The raster math was independently implemented after studying the public [crosshair.club renderer](https://crosshair.club/static/js/cs2-crosshair-render.js?v=1791479013), which reconstructs the September 30, 2026 game shader. For the user's style-9 share code, the 16×16 native RGBA raster on the solid Stone background matches that public renderer byte for byte. This validates agreement with the public reconstruction, not with a lossless CS2 capture. The dialog defaults to a warm stone color like the user's reference and also offers dark, light, and locally drawn foliage-like backgrounds. Dragging and recentering only move the preview; they do not change imported settings. **Import** stages values only after a successful initial paint; fixed-position preview labels are undocked so decoded settings and Import/Cancel remain visible. Canceling, closing the dialog, or a rendering error leaves the profile's staged values unchanged. Dynamic/recoil styles are shown at rest, and missing source resolution uses a labeled 1080p reference scale. Half outlines, non-quadrant styles, foliage compositing, screenshot scaling, and game postprocessing remain approximations. The implementation prompt and acceptance notes are in [`prompts/cs2-crosshair-visual-preview.md`](./prompts/cs2-crosshair-visual-preview.md).

The **CS2 / Apps** editor can load earlier graphics revisions from the backend history API, with validated mirror history as a fallback.

- The commit list is cached per profile for 24 hours; manual refresh bypasses the cache.
- Restore fetches and validates the chosen version, then fills the editor without saving or applying it. Saving or syncing remains a separate user action.
- History works offline only when the version is already listed in the fresh cache. Fetching an older preset requires internet.
- The background completion callback receives its profile and WinForms controls through the worker instance's `RequestContext` property; it does not depend on nested PowerShell closure captures. Empty history and HTTP 404 show the no-earlier-versions state, while other failures remain visible and retryable. The request URI and status are logged for diagnosis. `tools/Test-GraphicsHistoryUI.ps1` covers callback wiring and UI recovery. See [graphics history loading diagnosis](./GRAPHICS_HISTORY_LOADING_DIAGNOSIS.md).
- Mirror history lookup and URI validation are covered by `Test-GraphicsHistory.ps1`; normal history reads use the backend API.

### Profile and CFG history

The profile editor includes a **Profile + CFG history** section in the **CS2 / Apps** tab, beside the existing graphics controls. Its backend-only **Load history** / **Refresh history** request lists earlier saved revisions for the selected profile, omitting the current revision. If a refresh fails, the error remains visible and previously loaded choices remain available; the user can retry. There is no GitHub mirror history fallback for these bundle revisions.

**Restore selected version** fetches the chosen immutable backend revision, validates its profile, graphics, and CFG bundle, then stages the profile settings and CFG in the open editor. It leaves the CS2 graphics preset unchanged and does not directly write the local game CFG or backend. **Save Locally** persists the staged values as pending; **Save & Sync to Backend** reviews the CFG diff and creates a new backend revision. The staged CFG is persisted with pending local edits so it survives closing and reopening the launcher. `tools/Test-ProfileHistory.ps1` covers history validation, backend detail loading with a mock, CFG staging, and retry UI behavior.


Dashboard **Apply Graphics** is a separate action from the normal profile Apply and **Play + Exec** buttons. Saving in the editor does not apply the settings immediately.
- Local Windows dashboard redesign (source review only until a future verified release): a single color-coded dropdown lists the six ordered profile keys (display labels FabMode, Arli, Brile, Arml, Oli and Prov). Edit profile and Do All are adjacent; Apply profile, Game graphics and Play + Exec are primary; logFc, rdyrepeek and Capture CS2 settings are secondary. Selection is display-only and invalidates an old in-flight FabMode startup result without running an action or synchronously fetching data. The selected-profile card shows current in-memory details, backend revision and honest local/pending/fallback status. Apply, Graphics, Play, Edit and Capture retain their existing refresh and confirmation logic.
- Dashboard visual polish retains the exact profile/action routing: Do All is the single accent call to action, individual main actions use stronger outline and typography than the secondary quick actions, and the selected-profile status uses honest verified/warning/neutral text and matching contrast. Native button and keyboard handling remain in place without per-resize rounded regions on profile actions; high contrast uses system colors for the profile area. Hidden native tests cover text contrast, draw events, tab order, 960/1080/1280 widths and simulated 125/150% scaling. This is source-level verification, not a measured first-paint or deployed visual result.
- Local Do All is explicitly user-triggered and pins a freshly verified primary-backend profile revision (no synthetic Web Runner environment or pending reset). It reuses the existing Steam/CS2 preflight and three ordered action results, stops on failed/partial/unknown steps, skips logFc if the selected profile has no saved credentials or the active PC mode disables FACEIT assistance, and never includes shutdown. No remote action or pairing authority changes. Profile controls are disabled during an action; each click captures its selected profile. Native hidden tests cover routing, keyboard-ready dropdown, width/font scaling layout and generated Home/Core compatibility. No paired installation or physical monitor acceptance is claimed.
- Opening Edit fetches one complete profile/graphics/CFG snapshot and reuses it for the profile fields, graphics settings, sensitivity, and voice bind. If the backend read fails, that same open uses the one verified mirror snapshot; if both cloud sources fail, existing local fallback confirmations apply without repeating cloud reads.
- Normal Apply reads the selected profile's graphics preset through the same backend-first adapter and uses its `ScalingMode` as authoritative. Mirror-sourced data requires explicit confirmation before profile actions. Apply Graphics fetches the preset immediately before changing CS2 and also confirms mirror data; local fallback requires explicit confirmation.
- Before an action or editor open, `SyncPending` offers backend sync, deliberate discard after a fresh backend fetch, or cancel. Older GitHub pending edits are preserved and blocked until explicitly resolved. A failed backend or mirror read never silently discards local edits.
- Without pending edits, backend and mirror unavailability requires explicit confirmation before local fallback.

- The Mouse tab's pointer-speed editor uses the classic Windows Mouse Properties slider's 11 levels, mapped to the same underlying MouseSensitivity values (1, 2, 4, ..., 20). The apply logic remains unchanged. Existing custom intermediate values are retained unless the user actively chooses a dropdown level.

### Local persistence and backend sync

- **Save Locally** writes profile settings, `GraphicsSettings`, pending CFG sensitivity, and captured CS2 console variables/binds to `%LOCALAPPDATA%\CafeLauncher\profiles.json`. It marks that profile `SyncPending` with `PendingTarget=Backend` and saves the last verified backend revision.
- **Save & Sync to Backend** creates an atomic queue file under `%LOCALAPPDATA%\CafeLauncher\backend-pending\` before the network write. The bundle contains one profile, graphics preset, CFG text, and an expected revision. The backend sync token is held only in memory and never written to the queue or log. A restart requires fresh authorization.
- The sync uses `PUT /v1/profiles/{name}/sync`. The client reads the new backend bundle back and compares submitted values before clearing pending state. A failed write, conflict, or read-back mismatch keeps the local edit and queue for retry. A matching bundle after an interrupted response is treated as already accepted.
- While the launcher remains open with a token, an asynchronous health probe can trigger retry. A conflict requires user review; it must never overwrite automatically. The public GitHub mirror is a read fallback and is never a client write target.
- Pending edits saved by an older GitHub-based launcher are marked `GitHubLegacy` and block backend actions until the user resolves or exports them with the older launcher. They are never silently redirected.
- Profile, graphics, and CFG reads prefer the backend. If it fails, the client verifies mirror paths and SHA-256 hashes from one mirror manifest before using the snapshot. A mirror revision below the last verified profile revision saved on this PC is rejected to prevent a known rollback. A mirror can still be behind an unseen backend update, so the launcher requires explicit confirmation before using it for an action. Primary backend revisions below the saved revision also warn and default to cancel; choosing No cancels that read without falling through to a mirror retry. Apply and Play + Exec reuse the same verified profile/graphics/CFG snapshot. If no cloud snapshot is available, a local CFG requires confirmation showing its path and SHA-256. Apply Graphics uses a launcher-supplied preset from this source order; the separate module remains hash pinned.
- The backend stores profile and graphics data at `profiles/<ProfileName>.json` and `graphics/<ProfileName>.json`; these paths are mirrored publicly with the CFG and graphics history.
- The CFG stays authoritative for sensitivity. A selected CFG write previews exact line changes, preserves unrelated commands and binds, and is verified by backend read-back. Crosshair alias migration remains: `cl_crosshairgap` → `cl_crosshair_gap`, `cl_crosshairsize` → `cl_crosshair_length`, and `cl_crosshairthickness` → `cl_crosshair_thickness`.
- The pointer-speed editor preserves a nonstandard saved value when its dropdown is unchanged; if a standard choice differs from the initial value, it saves that choice even if WinForms did not raise the selection event.

## Runtime behavior and safety boundaries

- Startup PC detection is informational. It must not change monitor settings.
- The startup update check asks before downloading a different verified GitHub build. Choosing Yes verifies the downloaded BAT, saves a backup, replaces the launcher, and restarts automatically without a success acknowledgment dialog; installation or restart failures still show guidance.
- A normal profile Apply refreshes the selected profile immediately before applying mouse/NVIDIA settings, installing its CFG, and optionally launching configured apps. Play + Exec also refreshes the selected profile before installing its CFG. Neither starts CS2 with normal profile Apply nor writes persistent Steam launch options.
- `Launch-ProfileApps` is the shared app-launch routine for the Windows UI. Web Apply Profile skips this routine and reports it as skipped, so the web action does not start FACEIT Anti-Cheat, Steam startup, or configured helper apps. Normal Windows profile Apply and standalone Launch All keep their existing behavior.
- Web actions write bounded, path-free local progress records to a runner-owned temporary directory. The WebRunner forwards stage start and finish events while PowerShell runs; stage completion details include local elapsed seconds. The web page shows the current stage timer, and the downloadable action report records server-side gaps between progress events. Progress upload failures do not interrupt local actions. Apply Profile reports its snapshot/preflight and individual profile steps; Apply Graphics reports snapshot, helper verification, and graphics application; Play + Exec reports session checks, bundle fetch, CFG writes, and Steam launch; Do All first checks Steam sign-in and the CS2 install, then verifies or recovers the selected FACEIT session before applying any profile settings. Automated tests do not launch FACEIT, Steam, or CS2.
- **Launch All** and the manual **Change DPI** input/button are in **Tools & Apps**. The DPI panel matches the other tool tiles at 198×58 px, with a compact input beside its action button. Manual DPI still validates the entered value and applies it through the existing Logitech action.
- Run summaries report step totals and per-setting requested values, targets, outcomes, and verified values where available. NVIDIA scaling entries include profile, human-readable mode and NVAPI mode number, Windows display target, outcome, and NVAPI result/read-back or failure detail.
- LIVE LOGS keeps successful per-setting rows compact; full requested, target, actual, and detail fields remain in `%TEMP%\CafeLauncher.log`. The viewer uses one row per entry, horizontal scrolling, status/value colors, and bold profile/action names. Selected text can be copied with Ctrl+C or the right-click **Copy** menu item.
- The viewer loads current-session entries and available retained history (up to 2,000 lines) the first time **Show Logs** is opened, using a byte-length snapshot of the current log file. A background task seeks from the end of the snapshot and reads only the last 2,000 physical lines, folding multiline entries without holding the log-write lock. A WinForms timer polls task completion and appends up to 15 formatted entries per tick, so loading does not depend on a background-worker completion callback and the dashboard stays responsive. Log writes made during loading are queued and appended after the snapshot, and Clear Logs is disabled until loading completes. If reading or display fails, the next open retries. The session log retains the last 2,000 lines across launches, including exception stack traces. Startup exceptions are appended so a manual reopen preserves automatic-restart failures.
- Apply Graphics writes its field-level result summary to the same logs and shows a result dialog. No separate history file is created.
- **Send Logs** beside LIVE LOGS uploads `%TEMP%\CafeLauncher.log` as a raw Sentry Envelope attachment only after the user presses the button. It compiles a small C# `BackgroundWorker` and uses .NET Framework `HttpWebRequest`; there is no Sentry SDK or startup Sentry activity.
- The DSN is a public, send-only project identifier set in `cafe.bat`; no cafe user login or persistent credential is required. Each press uses a distinct event ID and fingerprint. On HTTP success, the UI displays the report ID; on failure, the log stays local.
- The launcher does not enforce an upload size limit or filter usernames and paths. Sentry's own limits apply. Email notifications are configured in Sentry; the email does not contain the raw attachment. The configured alert target and notification setup are maintained in Sentry.
- Apply Graphics marks `panelOverride=not-read-or-set` in the NVIDIA scaling log. The launcher cannot verify or toggle NVIDIA Control Panel's “Override the scaling mode set by games and programs” checkbox.
- A successful NVAPI mode-2 read-back confirms GPU scaling at Apply time. It does not confirm the checkbox is enabled or that CS2 retained the mode at launch.
- If CS2 opens with black bars, compare the applied resolution/aspect and display target, then check the override checkbox manually. The launcher does not monitor manual CS2 launches.
- Steam/CS2 discovery checks registry and running-client locations, Steam `libraryfolders.vdf`, and a revalidated local library-path cache. Disconnected mapped drives are skipped. The launcher validates `appmanifest_730.acf` (`appid`, safe `installdir`) and expected CS2 folders.
- If the CFG folder is relocated, discovery searches at most 1,200 directories and depth 8 inside a confirmed CS2 install. A missing or ambiguous install is never auto-selected: interactive install asks the user to choose and confirm the exact existing `game\csgo\cfg` path; silent profile Apply skips and logs the reason.
- CFGs go in the confirmed game install; `cs2_video.txt` goes under the current Steam account's `userdata` tree. Steam executable discovery prioritizes the running client so graphics account IDs match the active client path. CFG writes are SHA-256 verified; graphics writes recheck account and path before replacement.
- **Play + Exec** installs `cafelauncher_profile_baseline.cfg` with captured defaults for profile-managed binds, radar, sensitivity, FPS, and visibility, and enables the developer console with `con_enable 1`. The baseline does not set crosshair values. The selected profile CFG runs last and sets a crosshair only if it contains crosshair commands; ArliMode, OliMode, and ArmlMode intentionally leave theirs unset until each player's settings are confirmed.
- Bind defaults come from installed `user_keys_default.vcfg` when the user's key override file is empty. `r_low_latency` is not guessed from reset values; each profile CFG explicitly sets it to `2` after the baseline.
- Steam launches with `+exec cafelauncher_profile_baseline.cfg +exec <profile>.cfg`, so the selected profile runs last. This clears omitted profile binds such as ArliMode's `MWHEELDOWN` and `CAPSLOCK` leftovers without `unbindall`; the baseline is limited to profile-managed settings.
- If CS2 is already running, the app refreshes/installs the selected CFG and presents both console `exec` commands in order. If the console is off, enable it in Settings > Game first. This action does not persist Steam launch options or apply mouse/display settings.
- Logitech live DPI uses BetterLogiHub and validates the selected mouse identity before writes and read-backs.
- The standalone dashboard Change DPI field starts blank because it is independent of saved profiles; entering a supported whole-number DPI is required before applying it.
- If the ordinary operation fails, only the original PRO X SUPERLIGHT (`pro_x_wireless_mouse`) gets a host-mode fallback: recheck the mouse and current mode, switch to host only when needed, verify the mode, retry DPI, and verify the requested value.
- A successful fallback leaves the mouse in host mode. If it fails after a mode switch, the launcher attempts and verifies restoration to onboard mode. The PRO X SUPERLIGHT 2 keeps its helper-specific behavior.
- The fallback does not write onboard DPI memory. Reconnect-triggered reapply remains deferred.
- **Possible later Superlight 1 fallback (not implemented):** investigate only if both BetterLogiHub live DPI paths fail. OpenMouse's `mouse-protocol` project has a Logitech HID++ implementation. Its supported-device list identifies the original G Pro X Superlight as PID `0xc094` (also called `PRO X Wireless`, product ID `4093`) and lists HID++ direct support.
- The useful reference is the Logitech protocol package/driver (`@openmouse/protocol/logitech`), not its browser UI. It is not a drop-in Windows helper; integration would need a Windows HID++ transport or native helper, runtime feature discovery, exact model targeting, serialized commands, DPI range validation, and read-back.
- Begin with read-only detection, then test one live DPI write on the exact SL1 hardware. OpenMouse documents live DPI as host-mode/volatile; do not write onboard profile memory. The SL1 uses profile format 4; do not reuse the Superlight 2 format-7 layout.
- The upstream `mouse-protocol` license is AGPL-3.0-or-later. Before adapting it into a redistributed build, retain required notices and review source and distribution obligations. This is a research lead; do not implement automatically.
- **Apply Graphics** requires CS2 to be closed, detects the active Steam account at the write boundary, changes only recognized keys in that account's `cs2_video.txt`, backs up before replacing, verifies the result, and restores on failure where possible.
- The CS2 refresh choice applies to the selected **game resolution**, independently of Windows desktop resolution. `Highest` chooses the highest advertised progressive rate for that resolution. `Exact` applies only if the exact resolution/Hz is advertised; otherwise it preserves existing display values and reports why.
- **Deferred TODO - Windows desktop refresh preference versus highest supported (potential issue, December 26; do not implement or test live until explicitly requested):** The full profile editor lets the user explicitly set Windows `RefreshHz` (30–600 Hz). Fresh authoritative backend bundles showed 1920×1080 with saved desktop refresh 300 Hz for Provmode revision 2 (also 300 in revision 1), and 360 Hz for FabMode, ArliMode, BrileMode, ArmlMode and OliMode. The owner confirmed the screenshot showed 300 Hz, consistent with the read-only backend result; the served public `web/app.js` directly interpolates the saved integer. No live application test was conducted or actual display failure observed. FabMode revisions 6–9 retained 360 Hz for desktop and CS2; the latest revisions changed CFG or game resolution, not refresh policy.
  - Current common `cafe.bat` path `Invoke-GamingProfile` → `Apply-NvidiaGamingSettings` → `FabDisplayNative.TrySetDisplayMode` selects the highest advertised progressive Windows refresh at the configured desktop resolution, treating saved `RefreshHz` as a hint. If the preferred resolution is unavailable, it retains the current resolution and attempts its highest supported rate; unavailable hardware/enumeration is skipped or reported, not confirmed. The actual installed Managed Home 2026.12.26.6 payload SHA-256 `9aff9d9c6b966c6496b1307b3f30bc430fcee08707013afb87fc3b54401d7760` contains the same highest/hint behavior (lines 3331/3345), and its profile summary (14373) still displays the saved numeric hint. The public backend summary `web/app.js` similarly shows the saved number, without proving the applied monitor mode. This may be a misleading label and/or a mismatch with the user's intentional exact preference; do not assume the existing highest policy is wrong or change it without deciding expected behavior first. Other independent profile settings should still apply under their normal gates even if display selection is unavailable.
  - CS2 graphics refresh is separate: `Invoke-CafeGraphicsPresetCore` invokes verified `graphics/ApplyGraphics.ps1` (resolution-specific `GetHighestRefreshForResolution` / `IsAdvertisedMode`), and `Get-CafeCS2ResolutionLabel` / public `formatCs2Resolution` report the saved policy. Fresh data: FabMode and ArliMode are 1280×960 Exact 360 Hz, BrileMode is 1920×1080 Exact 360 Hz; ArmlMode, OliMode and Provmode are 1280×960 Highest with no explicit game Hz. Highest dynamically chooses supported game-resolution refresh; Exact requires the advertised resolution/Hz or preserves existing display values. Do not copy Windows refresh hints into CS2, change presets, or infer actual game/monitor refresh from either summary.
  - Future safe acceptance: first review the intended Windows policy/label with the owner. Use isolated Windows mode fixtures advertising both 300 and 360 Hz at the same resolution, verify selected mode and actual readback versus saved hint, and separately check requested/confirmed CS2 config refresh for Highest/Exact. Cover unavailable preferred resolution, unavailable exact game Hz, missing enumeration and refusal/fallback without forcing a mode; assert independent profile actions and truthful requested-versus-confirmed outcomes. Compare Portable fallback, regular Managed Cafe/Core, Managed Home and public Web Runner shared actions, preserving trust, mode separation, existing settings and current safe game/Steam gates. Only after reviewed fixtures and separate owner approval consider a live idle hardware test with known recovery; no forced display change, CS2 launch or profile/CFG write occurred during this read-only audit.
- NVIDIA preflight defines overall NVAPI availability by calling `NvAPI_Initialize` and balancing a successful initialization with `NvAPI_Unload`; the DLL path is used only for version reporting. Per-setting capability probes still verify each operation independently. Every full Apply XProfile operation, including Apply Profile started by the web runner, now runs a separate desktop-color step regardless of the profile's ApplyNvidia setting. It requests neutral brightness 50%, contrast 50%, and gamma 1.00 values on the primary display. The step probes NVIDIA's legacy `nvcpl.dll` `dtcfgex` interface only after all three current slider values can be read, then checks setter status and read-backs; it skips writes if the values cannot be captured and restores captured values after a partial failure. On this Windows 11 RTX 5070 / driver 621.01 system (2026-11-14), the documented getters and setters returned status 7 with the command buffer unchanged, and a 49% brightness probe through both `dtcfgex` and `rundll32,...,dtcfg` did not move the NVIDIA Control Panel slider. The live neutral-settings helper therefore skipped slider writes, applied and read back a linear Windows GDI gamma ramp for `DISPLAY1`, and then the test restored the original ramp byte-for-byte. The panel showed 50% brightness, 50% contrast, and gamma 1.00 before and after. Current slider control through the legacy API is unsupported/unverified on this driver; the GDI ramp neutralizes the output curve without changing those slider values. Windows, HDR, display-mode changes, and color-management software can reset or override the ramp. PhysX Auto-select uses an elevated registry helper that synchronizes the NVAPI GPU ID and Auto flag across all detected Global and Parameters registry families, reads each copy back, and rolls back on write failure. Its fallback preserves an existing nonzero ID only if all detected family IDs agree. The result is **UNVERIFIED** because registry read-back cannot establish the live Control Panel selection. The undocumented `NvAPI_GPU_PhysxSetState` interface ID was probed through `nvapi_QueryInterface` on this workstation and was not exposed by the current driver; its call signature was not found in public references, so CafeLauncher does not invoke it. Tests do not prove live hardware behavior. Do not perform live mouse, DPI, display, or other device writes as a test without user authorization.
- Workshop Cleanup is a separate **Tools & Apps** action. Its behavior and safeguards are described in [CS2 Workshop Cleanup](#cs2-workshop-cleanup).
- **Public profile mirror graphicsRevision (verified December 24):** The public main manifest at generation 19 contains the field and a history path/hash for all six profiles. The exact manifest blob e372a5595cfcf91a2a32339c7f90b5326d2c14b0 stayed stable across checks. All live public graphics/history hashes match, current graphics equals history head, and Windows PowerShell 5.1 in-memory mirror consumer accepted all six histories, omitted current revisions and validated historical preset selection; altered bytes were rejected. FabMode carries graphics revision 5 with older 3, 2, 1; other profiles have only an initial graphics revision. No rebuild or deployment needed for this TODO. Still separately verify current authoritative backend generation if required and actual Edit XProfile offline use without applying or saving settings; see [maintenance runbook](docs/CAFE-MAINTENANCE.md#profile-mirror-verification-and-recovery).
- **Desktop color settings verification (2026-11-14):** On Windows 11 with an RTX 5070 and NVIDIA driver 621.01, the legacy `dtcfgex` export was present, but brightness, contrast, and gamma getter/setter commands returned status 7 without modifying the command buffer. A live 49% brightness probe via both `dtcfgex` and the documented `rundll32,...,dtcfg` entry point left the panel at 50%. The guarded CafeLauncher helper now refuses slider writes unless it can first read all current values, then applies and verifies the `DISPLAY1` linear GDI gamma ramp; a live call succeeded, and the test restored the original ramp exactly. NVIDIA Control Panel showed 50% brightness, 50% contrast, gamma 1.00 both before and after. Slider automation remains unsupported/unverified on this driver; the neutral output ramp is verified for this display, but resets/overrides from Windows, HDR, mode changes, or color-management software remain possible.
- **Deferred TODO — reconnect-triggered DPI reapply (do not implement unless explicitly requested):**
  - Listen for Windows mouse/receiver disconnect and reconnect notifications, then re-detect the supported mouse and reapply the selected profile's live DPI with a small bounded retry count.
  - Avoid constant polling, identify the mouse rather than only its receiver, and log a clear result if it does not reconnect.
  - Do not start implementation, add background monitoring, or change DPI behavior without an explicit request.
- **Deferred TODO — ZOWIE DyAc Premium control (not implemented):**
  - Investigate an explicit action for DyAc/DyAc 2 Premium on supported BenQ ZOWIE monitors. Verify the exact monitor model and whether the official XL Setting to Share `.mccs` profile pathway supports the setting.
  - Prefer supported profile/software mechanisms over undocumented DDC/CI writes. Keep startup detection informational; report when a model or setting cannot be verified.
  - Do not change monitor OSD settings automatically during detection or normal Apply.
- **PC diagnostics Steam discovery (implemented in review source):** One on-demand text or object scan discovers Steam library roots once, passing the snapshot to existing Steam/CS2 resolvers. Later scans rediscover and revalidate roots; no new persistent snapshot. Steam priority and CS2 validation remain unchanged. See Test-SteamPathDiscovery.ps1.
- **Startup & API Timings** is a dashboard tool backed by a per-launch in-memory trace. It reports the app-observed time to dashboard readiness and startup-path completion, plus launcher initialization sub-stages, dashboard layout/helper/action-tile/profile-card/DPI/log setup phases, retained log hydration, on-demand PC diagnostics, automatic update-check dispatch, and HTTP/API request spans. Initial profile commit and content requests are named with the profile and grouped as startup work. Later profile refreshes remain grouped as later work. Each request shows its host/path without query strings, individual elapsed wait, outcome, and HTTP status where available; overlapping operations remain individual spans and are not summed as sequential work.
- This review branch also has [optional monotonic startup stage markers](docs/STARTUP-STAGE-MARKER-REVIEW.md) for a disposable external observer. They do not establish release proof, fresh profile state, or cold/warm performance results.
- The trace starts before dashboard initialization, retains at most the latest 500 operations, and stores no request/response bodies, credentials, device codes, query data, profile contents, or full account identifiers. It is neither persisted nor uploaded. Opening or refreshing the timing dialog reads the in-memory snapshot and makes no network requests. Requests performed in the separate Logitech helper process are shown as app-observed external-process wait time, including helper verification overhead.
- `tools/Test-StartupApiTimings.ps1` checks delayed and failed mocked operations, parallel overlap, startup/later grouping, startup totals, query-secret removal, and that the dialog adds no requests. It does not launch the app or contact a network service.
- Never store GitHub tokens in files, logs, or profile JSON. Do not enter a token on a shared cafe PC.

## CS2 Workshop Cleanup

The standalone **Workshop Cleanup** tile appears only in **Tools & Apps**. It is separate from dashboard profiles, startup detection, profile Apply, and CS2 launch. It operates only on CS2 App ID `730` and local `<SteamLibrary>\steamapps\workshop\content\730\<WorkshopID>` directories.

### Scan and classification

- The scan requires one running Steam client with a signed-in account. It reads subscription IDs through Steamworks `ISteamUGC::GetSubscribedItems` in the installed CS2 Steamworks runtime and verifies the active account before and after the call.
- Local `appworkshop_730.acf` files do not establish subscription state. CafeLauncher parses them to validate app ID, installed state, download/update flags, and manifest stability.
- Steam's ACF format is undocumented. If Steamworks state is unavailable or a library containing CS2 Workshop data has an untrusted manifest, disable all cleanup candidates.
- Public `GetPublishedFileDetails` metadata supplies optional titles/descriptions only. Failed metadata requests fall back to numeric IDs and do not affect cleanup classification.
- Unsubscribed manifest entries whose content folders are already missing appear as zero-size candidates.

### Selection and removal safeguards

- The dialog lists Workshop name, ID, description, estimated size, and keep/removable/unknown status.
- **Select all** and **Select unsubscribed** are separate controls. Both select only safe candidates; the latter filters by the active-account Steamworks subscription result.
- Subscribed IDs are protected across detected libraries. Unknown items and items containing reparse points cannot be selected. Manifest download/update flags or nonempty Steam download/temp directories block cleanup.
- The user confirms the exact count, IDs, and estimated total. Immediately before removal, CafeLauncher rescans the account, subscriptions, and manifests, compares the state signature with the preview, requires CS2 to be closed, and rechecks paths and contents.
- Removal deletes only the selected numeric-ID directories. It never changes subscriptions. When manifest records are also removed, CafeLauncher atomically removes only the selected unsubscribed IDs from `WorkshopItemsInstalled` and `WorkshopItemDetails`, creates a timestamped `.bak`, and verifies the updated VDF before replacing Steam's file.
- Scan and removal outcomes are logged without credentials or full account identifiers.

### Verification

**Docs-only PR CI:** The syntax workflow preserves historical validation job names, but an exact event/base/head/merge-tree planner may select lightweight checks only for modifications of the fixed README/context and two maintenance prose files. Generated metadata remains byte-identical; context freshness still runs on Windows. Unknown paths, additions/deletions/renames/mode changes, policy, shared source, workflow, release metadata, main pushes and dispatch retain the full existing native suite. The planner uses the already-reviewed base implementation and never treats lightweight PR checks as native or release acceptance. Publish and protected release gates are unchanged.


`tools/Test-WorkshopCleanup.ps1` covers VDF parsing, the stale details-versus-subscription regression, metadata decoding/app validation, selection filters, subscribed-item protection, multi-library keep behavior, incomplete/busy manifest refusal, account/subscription/manifest rechecks, confirmation gating, path containment, and selected-folder-only removal.

- The fixture test uses temporary data only; it does not touch live Workshop data.
- A real-account scan-only comparison remains a live smoke test because Steam may not be signed in on the development workstation.

Repository workflow, protected file requirements, and documentation maintenance rules are in [`AGENTS.md`](./AGENTS.md).

## Verification

**Home controller update discovery:** Before [PR #398](https://github.com/fabjoncela/Cs-script/pull/398), the isolated worker assigned to Windows PowerShell's read-only `$HOME`. The PowerShell 5.1 fixture extracts the exact worker and exercises empty, accepted, rejected and malformed results plus network and proof exceptions. It checks that staged candidates are disposed and that a remote check returns discovery status without offering a version for application. The controller requires a separately verified build and paired maintenance check before the fix can be reported as installed.

**PowerShell source validation:** The Core CI gate waits for a separate Windows PowerShell 5.1 AST check. It scans tracked scripts, modules and manifests, the PowerShell payload in `cafe.bat` and embedded here-string templates. The native controller packaging fixture runs the same check on extracted controller resources and runs the discovery fixture against the packaged worker. The legacy managed GitHub staging function uses a non-reserved managed root variable; the exact current source pins in the ordinary Home Agent, generated portable launcher and legacy Core operator are coordinated. The Windows lifecycle fixture checks that both Home and Core staging preserve an inherited read-only HOME. No reserved-write baseline exception is needed. Frozen Starter and previously published package identities remain unchanged; this source change does not authorize publication or replacement of an installed bootstrap. Reads and ordinary `$null` output sinks are allowed. The scanner does not execute templates or evaluate dynamic code generation.

Run from the repository root in Windows PowerShell 5.1:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CafePowerShellReservedWrites.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\home-remote\managed\Test-CafeHomeRemoteUpdateDiscovery.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CafeLauncher.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-StartupApiTimings.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-ContextFreshness.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-GitHubSyncAuth.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-GitHubRateLimit.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-ProfileSave.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-BackendRetry.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-BackendMirrorFreshness.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CfgSensitivitySync.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-ProfileCfgSensitivity.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CrosshairShareCode.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-Graphics.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-GraphicsHistory.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-GraphicsHistoryAsync.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-GraphicsHistoryUI.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-ProfileHistory.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-NvidiaCompatibility.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-NvidiaDvcFallback.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-SteamPathDiscovery.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-WorkshopCleanup.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-CS2GraphicsCapture.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-EditorComboWheel.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-LogitechDPI.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-SteamLaunchOptions.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-SuperlightDevice.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-StepResults.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Context.ps1 -Check
```

GitHub Actions runs these Windows PowerShell 5.1 checks in the existing Profiles and CS2 jobs:

- Backend sync authorization and CS2 graphics capture.
- Graphics history, including its async worker, and Steam/CS2 path discovery.

Changes to those test scripts trigger CI on pull requests and pushes to `main`.

The `publish-drive` job runs after all five validation jobs for pushes to `main` and manual dispatches from `main`.

- It skips pushes that did not change `cafe.bat`.
- When configured, it posts the validated release to the Apps Script endpoint in `tools/google-drive-sync/Code.gs`. The script updates the existing `cafe.bat` in the configured Drive folder in place, preserving its Drive file ID and folder link. Publication requires the endpoint to confirm full UTF-8 content equality (`unchanged: true`), repeating the same request once after a write. The job logs the matching source SHA-256.

The checks cover:

- Parser/formatting and profile Apply's backend-or-verified-mirror graphics scaling authority and fail-closed behavior.
- Mocked local persistence and the legacy GitHub sync helper; backend sync authorization and in-memory token handling without network or GUI.
- Per-profile CFG sensitivity presence/format, CFG-backed editor/apply contracts, and legacy JSON-field removal.
- Graphics fixtures, legacy DVC range mapping without hardware writes, read-only NVIDIA capability inventory, mocked Steam launch arguments, and status reporting.

A real CS2/Steam account and monitor smoke test remains separate.

## Home PC FACEIT login assistance

The web **rdyrepeek** action requires runner 0.7.13, Home PC FACEIT assistance, Portable AutoHotkey, and Chrome. It prefers a unique active FACEIT window or uses the sole Chrome window. The installed-extension path checks the verified popup or opens one dedicated Chrome tab and reuses it for settings, extension details, or the official Store listing. Polling advances as soon as a control or document is verified rather than sleeping fixed intervals. Already-on switches require one pass; after a change, both switches are rechecked without writing again.

If Repeek is absent, rdyrepeek opens the official Chrome Web Store listing and can invoke its Add to Chrome button once. Confirm Add extension yourself in Chrome and leave the Store tab selected. The same run waits up to 55 seconds for the official listing to expose Remove from Chrome; it never clicks or sends keys to the permission prompt. After confirmed installation, it opens the verified Repeek settings document, checks/enables General and Match Ready, and attempts to close only the settings tab it created. The result distinguishes a verified closure, unresolved closure, and a popup path that opened no tab. On timeout or ambiguity it leaves Chrome open for inspection. Read-only source and mocked result checks are in `tools/Test-RdyRepeek.ps1`; live Chrome/runner verification remains separate.

The web page offers **logFc** below **Do All**. The runner sends the ticket's selected profile to the same local sign-in routine used by the desktop row. Windows Home PC settings, saved credentials, and the expected account name remain local. The web action reports progress and failures on the page, including account mismatches, without launcher confirmation dialogs. It requires runner 0.7.12 or newer and a launcher that supports the `logfc` action. Browser verification remains manual when FACEIT requests a challenge. One logFc run per Windows session can hold the shared lock at a time.

New and invalid device settings fail closed to Internet Cafe mode with FACEIT automation disabled. The Settings tab supports a separate Home PC mode, master opt-in, website and Anti-Cheat toggles, selected-profile credentials, encrypted repository sync, deletion, and optional portable AutoHotkey v2 setup. Existing Apply Profile and Apply Graphics actions do not initiate FACEIT login.

CafeLauncher protects the account identifier and password together with Windows DPAPI `CurrentUser` scope before writing the per-profile record to `%LOCALAPPDATA%\CafeLauncher\FaceitCredentialStore` or the configured Git working tree. The encrypted record is profile-bound. The repository source is fixed to `https://github.com/fabjoncela/faceitstuff.git`; Git runs without a shell, command prompts are disabled, and the implementation relies on the user's existing Git credential helper. Only encrypted records may enter Git. DPAPI `CurrentUser` data is tied to this Windows user and machine; copying repository ciphertext to another PC does not migrate the secret. Deleting a record removes it from the current repository tree but cannot erase prior Git history.

The portable AutoHotkey v2 package is downloaded from the official AutoHotkey site, SHA-256 checked against its sidecar, version checked, and cached under `%LOCALAPPDATA%\CafeLauncher\Tools\AutoHotkeyV2`. Login secrets are handed to the short-lived helper over standard input; the helper script and process command line contain no credentials. AHK failures report a safe stage and error type to CafeLauncher logs. AutoHotkey uses Windows UI Automation to invoke a visible, enabled Log in control on the verified Chrome landing page or Login with Faceit in the detected Anti-Cheat client. The user can click it manually if the control is unavailable. Launcher logs record the button helper exit code. Credentials are sent as UTF-8 bytes through the private input pipe, including on Windows PowerShell 5.1. Matchmaking opens a new Chrome window and uses Windows accessibility to validate the new FACEIT Connect form and its exact account host. The helper fills the named fields and invokes the visible Log in button. If it cannot identify the new form or submit it, the user can continue manually in Chrome. Each profile can save its own expected FACEIT name on the device. FabMode defaults to Unn4m3d. A blank name disables automatic account selection for that profile. The helper checks for a fresh official Anti-Cheat OAuth page and an exact visible account button. Anti-Cheat continues without a CafeLauncher confirmation dialog. If the fresh chooser offers a different account, the helper stops and CafeLauncher displays an account mismatch warning. Missing or unverified choosers are reported in the log. CAPTCHA/2FA/Google challenges remain manual. Submitting the website form does not by itself verify the website session. The Anti-Cheat helper requires the expected profile name, a visible Logout button, and the exact Connected status in the native app. It checks existing sessions and waits up to 15 seconds after using the account chooser. A verified connection completes quietly. An existing session whose account cannot be verified stops with a warning. A connection timeout is logged. Standalone FACEIT Matchmaking also checks the bottom-left sidebar for the selected profile before attempting sign-in and again if the login button is unavailable. An existing matching session completes quietly. Each profile row has a logfc button. It opens Matchmaking in a new Chrome window and checks the account button in the bottom-left sidebar. If needed it submits that row profile's saved credentials, then waits up to 90 seconds for the expected name so the user can finish FACEIT challenges. It opens Anti-Cheat only after the sidebar account matches. Account mismatches show one warning and stop. The normal path has no confirmation dialog. The dashboard displays progress and the final status in the profile hint. Official sign-out remains later work.

`tools/Test-CafeLauncher.ps1` constructs the Settings tab and simulates Home PC → Internet Cafe → Home PC environment/toggle changes against an isolated temporary settings file, including a masked password control. `tools/Test-FaceitAutomation.ps1` uses DPAPI and an isolated local bare Git repository; its optional runtime check downloads/verifies AutoHotkey and validates the helper's syntax/EOF path without credentials or browser interaction. GitHub confirmed `fabjoncela/faceitstuff` is private with push access. A live sync test through this PC's Git authentication cloned it, pushed a DPAPI-encrypted dummy record, then pushed its deletion; the file is absent from the current `main` tree. The synthetic ciphertext remains in Git history; no real FACEIT credentials were used. The live launcher logged that the dashboard was ready, but the desktop UI tool did not expose its window for visual review. Real FACEIT login/challenges, verification by a different Windows user, and the Anti-Cheat sequence remain outstanding. See `CafeLauncher_Home_Mode_FACEIT_Automation_Plan.md` for the complete plan and remaining checks.

## Per-profile optional website (2026.10.30.3)

Edit Profile > CS2 / Apps exposes a custom website URL and enable checkbox. Apply with Launch Apps opens FACEIT Matchmaking, then the validated per-profile URL only if enabled. The URL and enabled flag persist through the existing local/cloud profile JSON export/import. Old profiles default to Metastack with the second website enabled. Standalone Launch All retains Spotify. Invalid imported URLs are ignored, and launch-time validation falls back to Metastack. The release number is generated from cafe.bat.

## Compatibility update watch

`.github/workflows/cs2-update-watch.yml` runs the standalone Python watch on a GitHub-hosted runner at 07:17, 15:17, and 23:17 Europe/Tirane. It continues to check Valve's release-note feed and Steam announcement RSS for launcher dependencies. It also checks NVIDIA's GeForce RSS and detail pages for driver releases, NVIDIA's official NVAPI SDK commit stream, and NVIDIA Profile Inspector releases. NVIDIA findings are filtered to driver-profile/DRS settings, display modes and scaling, vibrance/hue, Low Latency, PhysX, G-SYNC, and profile-setting metadata. General GeForce articles do not alert unless they mention a relevant setting and behavior change. Only qualifying changes produce email. It uses the same SMTP secrets, `CS2_WATCH_ENABLED` variable, and `cs2-watch-state` branch as the Valve watch; no additional GitHub configuration is required. The watch does not run on cafe PCs or use an AI API.

Setup on the default branch:

1. In **Settings > Secrets and variables > Actions**, set `SMTP_HOST`, `SMTP_PORT` (465 for TLS or 587 for STARTTLS), `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM` and `SMTP_TO` as repository secrets. Use SMTP credentials supported by the email provider.
2. In **Actions > CafeLauncher compatibility update watch**, run `dry-run` to preview findings, then `test-email` to verify delivery. Neither mode updates alert history.
3. Set the Actions variable `CS2_WATCH_ENABLED` to `true`. Run `live` manually or wait for the next scheduled check. The workflow uses its built-in token to create and update the `cs2-watch-state` branch through Git. That branch contains only a timestamp and announcement fingerprints. If branch rules apply, permit the workflow to write to this branch.
4. Run the live check again to verify that previously emailed changes stay quiet. If switching from the ChatGPT watch, pause it once GitHub delivery is verified.

The initial alert window is 24 hours. Subsequent checks resume from the last successful check and revisit at least two weeks of notes for edits. A fetch or SMTP failure keeps the previous window available for retry. Runs are serialized. If SMTP accepts an email and Git then fails to persist its receipt, retrying can send that email again. Rules may miss changes that Valve describes without naming an affected setting or behavior.

Run the focused tests with `python3 -B -m unittest discover -s scripts -p 'test_cs2_update_watch.py'`.

## CS2 editor layout

In CS2 / Apps, Extras occupies row 28 and optional website controls occupy rows 29–30, preventing overlap with the reviewed CS2 capture controls. The update-watch workflow and scripts are part of the launcher repository.

## Private Home PC Remote Control

The existing Settings page exposes Home PC Remote Control only in Home PC mode. The base launcher includes a small install entry point and allowlisted local action dispatch; it never fetches the separate agent in Internet Cafe mode. The opt-in Windows agent lives in `home-remote/HomeRemote.ps1`; Cafe checks the file against a launcher-pinned SHA-256 digest. The separately run [ProDesk dashboard](https://github.com/fabjoncela/cafelauncher-backend/tree/main/home-remote) uses Tailscale Serve owner identity, one-use device enrollment, scoped polling, expiring claims, and local wired Wake-on-LAN. It does not reuse the public Web Runner's URI protocol or action queue. The agent checks Home PC mode and local action permissions before running anything. The Windows tray app is named **Cafe Home Agent**, distinct from the Web Runner and the ProDesk dashboard. It embeds the Cafe dashboard favicon so the verified add-on needs no separate icon download. Its menu provides Pause/Resume, Quit, and local navigation shortcuts. Pause keeps the dashboard connection and denies new desktop launches; Quit keeps pairing and the existing sign-in trigger. Home PC Remote Control shows whether the agent is running, its last successful dashboard check-in, and its last power-on check separately. It can start the verified paired agent without enrollment. If Start agent is blocked by a running CS2 session during the handoff, the button shows Waiting for CS2, then offers an explicit retry after exit. Remote Open Steam, Open NVIDIA Control Panel, and Open Cafe are blocked during CS2 in the same interactive session. They are not deferred. Check Steam (Detect PC) and local actions still work. Existing FACEIT behavior is unchanged. See [pilot and validation instructions](home-remote/README.md).

### Home Remote Play and FACEIT

The private dashboard can request five fixed Windows actions after the paired PC explicitly opts in to each one: **Apply Profile**, **Apply Graphics**, **Play + Exec**, **FACEIT login (logFc)**, and **Set up Repeek**. New permissions default off; change them on the PC via **Home PC Remote Control > Save allowed actions** without re-pairing. A compatible launcher at the already paired path and the corresponding SHA-256-verified Home Agent are both required. **Do All** is separately opted in and requires logFc plus all three Play permissions.

The agent advertises usable permissions through /device/v2/poll, checks them again when receiving a job, and reports fixed outcome codes to /device/v2/result. Older servers receive basic permissions only over v1; a v2 action/result never falls back to v1. Windows validates the named action and canonical profile, uses the pinned immutable profile revision for profile writes, preserves unsynced changes, and checks that the interactive desktop is active/unlocked and that CS2 is not running before dispatch. FACEIT credentials, challenges, local paths, logs and detailed results stay on the PC. Existing local FACEIT settings still apply; any Chrome or FACEIT prompt must be completed at the PC. No Web Runner or public protocol registration is required. Nothing changes for Internet Cafe mode.

**Steam action fast path:** Check Steam and Open Steam reuse the primary launcher lookup inside the already-running Home Agent for a normal fixed-drive installation. They still observe pairing, action permissions and the same-session CS2 guard before Open Steam. Misses or unusual paths go to the old timeout-bounded worker, but a failed launch is never attempted again. Polling, Activity refresh, job claiming and idempotency are unchanged. The launcher and pinned Home Agent resolver definitions must match; the fixture checks for drift.

### Managed Home Starter Settings

Open the GitHub-verified Managed Home launcher using **Open Cafe**, then choose **Settings → Home Starter Settings** next to **Home PC Remote Control**. The Home .4 release build embeds the fixed settings functions in its attested launcher; no extra downloaded host, new runtime files, dashboard actions, or Core/Web Runner updater changes. The settings route uses the existing GitHub-verified launch and held launcher/desktop handles, not an environment flag alone.

The maintenance panel offers only **Turn off phone Start Agent** and **Remove Home Starter**, with fresh local default-No confirmation for each action. The verified Managed Home launch binds the exact current pairing and private dashboard origin. The fixed Starter's prior signed policy must authenticate the same Windows owner and exact legacy helper separately. If only the pairing tag changed, these two independent checks permit local maintenance; the old Starter is never re-enrolled, provisioned, or granted a new credential. The panel does not contact the old dashboard or open either pairing's credentials, and it does not claim remote revocation. It holds the exact proof and current pairing, records durable Off before cleanup, and preserves Cafe, controller, pairing, Home Agent, and its Windows sign-in task. A different owner/origin, unrecognized helper, changed current pairing, tamper, or missing proof disables the actions. An interrupted cleanup is retryable under the same fixed allowlist and authenticated owner. This was merged in PR #208 and shipped in the immutable Home .4 prerelease. Windows package, verified Open Cafe, approval, Off and removal-recovery fixtures passed. No paired-PC installation or removal was observed.

### Managed Home Starter auto-update (review only)

The controller can reuse Home's immutable GitHub discovery, proof verifier, and protected rollback transitions for an independently enrolled optional Starter. The review separates Starter assets, protected owner/current-pair receipt and slots from Home Agent and Core. It never installs or restores a missing component, enables an Off Starter, repins a legacy approval, or touches live settings. The current legacy pilot uses a pinned legacy agent and is not a valid upgrade seed. The private first-seed operation now stages only a dormant Starter after independent GitHub proof and new Windows-local opt-in, with the current pairing and Home controller retained. It refuses existing legacy/Off and unpair in progress. Retained-proofs and the built native nonce/PID/image probe are tested; they never activate a dormant seed. The reused Starter polling protocol has a fixed, consume-once adapter for the exact managed Windows sign-in task. The real tray handler and private loop now have tested protected Quit/arm and one-attempt transitions; no menu is exposed without the verified receiver route. The exact native receiver, registered controller entry, scoped non-dispatch trial, heartbeat-gated tray, immutable release publisher, and guarded startup-update/rollback paths build in review. Verified Windows Settings first-use setup and the paired, exact private Serve challenge are wired in local review. Accepted slot hashes are checked offline on retained startup and rollback. Legacy removal remains explicitly separate, and an actual paired trial still needs verified immutable release inputs and the reviewed backend route. See [the Starter update review](home-remote/managed/GITHUB-HOME-STARTER-UPDATE-REVIEW.md).

The [exact Starter promotion review](launcher/managed/STARTER-EXACT-PROMOTION.md) separates protected paired-baseline and higher disposable-candidate approvals, retains exact attested build-only artifacts, and never copies the release-policy credential from its original read-only environment. It is not a live enrollment or update.

### Home Agent Starter: private pilot removal

- The private dashboard and the signed Windows Starter were verified together on the paired PC. After **Pause → Quit and allow remote start**, one dashboard request started one signed agent and the dashboard recorded a fresh ready check-in. This is a same-login pilot; stock Cafe does not install it and the normal Windows sign-in task was not changed.

- **Legacy review source, not released:** the independently authenticated private pilot Settings host offers **Remove Home Starter** beside the phone Start Agent switch. The legacy Cafe settings shortcut passed 16 disposable Windows tests in local review `bcf0469`; the existing approval does not match the current Managed Home pairing. The separate Home .4 local retirement path is described above. It can act only with independently authenticated legacy ownership and verified current Managed Home context, never by accepting a mismatched approval as new remote consent. No live removal was performed.
- Removal requires the unchanged signed owner/agent/pair policy, explicit local Yes (default No), and the existing Off transaction before any deletion. Under the existing Settings, loop, and lifecycle fences, only the exact Starter EXE, protected consent/scoped credential/lifecycle records, pinned AgentLifecycle modules, and recognized consumed-request receipts are removed. The durable StarterOff marker, empty fence files, Settings verification closure, signed proof, provision receipt, directories, and unknown files remain as inert retry evidence. A busy or changed file is left for explicit retry; nothing kills the regular agent, clears pairing, or edits a task. Dashboard revocation remains best-effort and visibly unconfirmed if not acknowledged. No Starter startup entry exists in this pilot. Run the disposable removal fixture and verify ordinary Cafe and agent startup before rollout; no installed PC may be changed without owner approval.

### Normal Home Agent update and Windows sign-in

The Home PC add-on installer stages each launcher-pinned script at a fixed, digest-named file under the existing per-user HomeRemote folder. It does not overwrite the old flat file or an older pinned candidate when downloading. Until activation, the previous task can still boot its original verified package. On the PC, let remote work finish, Quit the old agent in the tray, then select **Start agent** in the updated Cafe dialog. A live agent or running CS2 defers changing the startup task. A recognized same-user task switches only its verified action, retaining its sign-in trigger. Pairing itself does not opt in to Windows sign-in startup; **Start agent** registers the task if none exists. The new action can fall back to the previous task's package if the new file is invalid or startup throws; a synchronous Start failure restores the prior task. A clean Quit or a healthy but disconnected tray does not trigger fallback. This does not prove dashboard connectivity. Neither path resets pairing or permissions. This is the normal Home-only add-on path, not enablement of the signed managed updater. Run **Test-HomeAgentUpdateHandoff.ps1** for mock coverage and verify sign-out/sign-in on a disposable Windows account before rollout.

Home Remote Settings opened from the verified Managed Home tray shows **Already on Managed Cafe** only while the controller’s verified runtime handles and Home pairing gates still pass. A separate launcher window can see a setup record but cannot verify it; it directs the user to tray Settings without trying the old signed migration installer. The settings status itself never switches an installation.

### Agent build shown in Home Remote Settings

The authenticated poll can report the first 12 lowercase hex characters of the running verified add-on's SHA-256 as X-Cafe-Agent-Build. The optional X-Cafe-Agent-Release is only sent when a locally paired or managed launcher had exactly one release marker and one add-on pin matching the running agent at startup; managed candidates must also match their signed launcher digest. The agent caches those two public identifiers for its process lifetime. This does not identify a PC or user. Legacy and v2 polls use the same body and cadence as before, and no action, result, enrollment, or revocation request carries these fields.

### Private Do All worker startup

The private Do All worker derives its progress and stop file location from the local configuration path passed into its isolated runspace. A setup failure before the local worker starts is published as a failed outcome instead of leaving the claim pending; an acknowledged stop before launch publishes skipped. The fixed action scope, cancellation handshake, and one-job limit remain unchanged. The Windows runspace fixture checks both cases without launching any desktop process.

During a tracked Do All, a server may advertise the boolean do_all_detail_v1 capability on its first progress response. Compatible Windows workers can then attach only a stage-specific, fixed Steam or FACEIT status code on the existing progress call. Older servers and launchers keep stage-only progress. The worker never sends process output, a path, a profile account name, or credentials. A Steam launch request is not proof the app opened; Steam readiness uses the existing active-session check. Progress remains best effort, so a short-lived detail may not be visible between polls.

### Home Remote reliability and rollout checks

This describes the checked-out code, not the version currently installed on the paired PC. The update handoff, result reporting, and launcher were validated with offline Windows PowerShell 5.1 fixtures. The normal Home Agent add-on verifies and stages a startup candidate separately from the existing task and package. An idle handoff preserves the prior verified fallback and existing pairing. The signed managed launch and updater are not enabled by this work.

A compatible ProDesk uses the existing v2 poll to receive a fixed Play blocker and to offer optional action timing. The Home Agent measures elapsed preflight and worker time locally, rather than comparing a PC clock to the server clock. An active Do All may negotiate fixed terminal reason codes and a compact record of which of Profile, Graphics, and Play + Exec were confirmed complete. An unconfirmed step is not proof of no change. The agent never sends account data, paths or raw worker output; legacy dashboards keep their original result format.

If the result post fails transiently, the agent makes bounded retries of that same result for that same job, not a new action. Authentication/invalid or expired claims are not transient. Backend verification and live latency comparison are separate; test a disposable-account sign-out/sign-in before releasing the Windows update handoff. See the [ProDesk reliability plan](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#home-remote-reliability-plan).

### Managed Cafe: regular enrollment pilot and separate Home rollout

**Rollout status** — [PR #179](https://github.com/fabjoncela/Cs-script/pull/179) shipped the .15 portable target for approved Internet Cafe enrollment. The [Home updater foundation](https://github.com/fabjoncela/Cs-script/pull/108) and transaction helpers are source components. Home Mode still needs a trusted controller, matching publisher-signed Home runtime and bootstrap, and a paired Windows pilot before activation.

#### Windows publishing preference: no purchased public certificate

The Cafe owner does not plan to buy a public Windows code-signing certificate. For any task that appears to require a Windows Authenticode signature, first identify what actually needs it: Windows policy, software distribution, or a check Cafe owns. Find and test a no-purchase alternative for the specific task before recommending a certificate. Prefer independently pinned GitHub build attestations for Cafe-managed installer verification when they fit, or use a trusted distribution channel or an independently authenticated per-user setup. GitHub proof does not turn a file into a Windows-signed executable or override Windows policy. If a signature remains unavoidable, explain which requirement makes it unavoidable and leave the affected path disabled rather than weakening verification. No central PC management system is currently available for this cafe fleet. Confirm the alternative really supports the intended Windows versions, BAT/PowerShell behavior, and install mode. Do not assume those alternatives are already enabled.

The preference is not approval to skip signatures, install a self-signed trust root on cafe PCs, trust a hash shipped with the same mutable update, or use an unsigned BAT to authorize new persistent setup. Ordinary portable launches and existing Home pairing remain usable when managed enrollment is unavailable.

#### One-time managed setup through the normal update

The goal is no manual shortcut creation per PC. A supported older BAT still uses its normal update prompt and restarts into the bridge build. The current legacy updater verifies bytes against the GitHub Contents API and checks syntax; this is not an independent publisher signature. A successful BAT update must never by itself enroll the managed publisher, approve a new signing key, or execute an installer whose only trust proof came from that same update.

- **Release prerequisite:** Deliver a separately authenticated installer verified by the approved GitHub build-proof route or the independent Authenticode route, plus the pinned Cafe runtime public key. Keep signing outside the ordinary BAT update and off client PCs. A pre-approved fleet can have the installer trust provisioned centrally; on an unprepared PC without a trusted publisher route, keep the legacy BAT usable and offer a verified install instead of silently trusting a key from the download.
- **Bridge:** On the first ordinary launch after accepting an eligible update, attempt the trusted installer once for the signed candidate. Do nothing in test mode, on an incompatible/untrusted client, when already healthy, or when activation must wait for idle. Do not search Downloads, add an Internet Cafe scheduled task, or rewrite older copies. An older BAT can join only if its updater can reach the supported bridge version.
- **Prepare and commit:** Verify the distribution and stage its files separately under the existing per-user Managed root. Test the confirmed launcher entry before redirecting compatible BATs. Create the current user's **Cafe** Desktop shortcut to the stable verified entry, preserving unknown or user-modified links. Existing pairing and Home Agent actions remain unchanged without separate Home migration consent; a core-only installation never stages an agent. On failure before commit, leave the legacy BAT and prior shortcut usable and present the next step.
- **Second update is a rollout gate:** When running a managed launch, the existing BAT disables its legacy updater. Test a second signed core-only update at launch, offline startup, interrupted install, bad signature, already-installed users, a shortcut name already taken, and rollback before enabling automatic migration. Run the disposable Windows profile pilot before an idle paired Home pilot. No automatic setup, production publisher pin, or installer is enabled by this plan.

**Regular Cafe live GitHub setup/update and historical pilot evidence:**

- **Native core-only installer ([PR #133](https://github.com/fabjoncela/Cs-script/pull/133)):** `New-CafeManagedInstaller.ps1` builds an asInvoker `CafeManagedSetup.exe` from approved signed runtime and resolver inputs. `CafeManagedFirstInstall.psm1` stages and verifies a fresh per-user core store before publishing it. The Desktop helper keeps unrelated shortcuts intact. It does not migrate a paired Home PC or provision a Home Agent.
- **Update handoff ([PR #134](https://github.com/fabjoncela/Cs-script/pull/134)):** A provisioned transition could show **Update Cafe and set up the official copy and Desktop shortcut**. The bridge records explicit consent only after the verified BAT replacement. On restart it consumes the receipt once and checks the exact installer before launch. The GitHub route verifies the expected repository, workflow, tag and commits with an independently pinned Windows-signed GitHub CLI and local proof. This is an alternative to the older installer Authenticode route, not a way around Windows policy. Missing or failed verification leaves Cafe portable. See [UPDATE-BRIDGE.md](launcher/managed/UPDATE-BRIDGE.md).
- **Release state:** The [2026.12.19.10 managed setup pilot](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-managed-setup-v2026.12.19.10) is a public, immutable, non-Latest prerelease. The exact EXE and GitHub build proof were independently verified; all eight release assets were checked after publication. It is not a rollout and is not offered by Cafe Update. Web Runner Latest and its silent update path are unchanged.
- **Opt-in pilot entry point:** The [operator runbook](launcher/managed/PUBLISHED-SETUP-PILOT.md) describes verifying the fixed .10 release or explicitly installing it on an unpaired, non-elevated Internet Cafe Windows account. It does not turn the ordinary updater on or change Home pairing.
- **.15 managed Cafe enrollment pilot:** The [immutable .15 installer](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-managed-setup-v2026.12.19.15) reuses the signed .14 Internet Cafe runtime. The [exact hosted public-download test](https://github.com/fabjoncela/Cs-script/actions/runs/50527606812/job/155906649165) verified real anonymous setup asset fetch, one-shot consent, the Desktop shortcut, and no Home task. The later [full Windows run](https://github.com/fabjoncela/Cs-script/actions/runs/50530894046/job/155916928643) fetched the published seed, checked its independent SHA-256, launched it in a fresh non-admin profile and exercised live GitHub Update → Yes, backup, CMD restart, one setup start and the managed shortcut. [Drive confirmed matching text](https://github.com/fabjoncela/Cs-script/actions/runs/50530455833/job/155916750660) for main SHA-256 `9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5`. Ordinary PCs check on launch. Web Runner Latest was `cafelauncher-web-runner-v0.7.15`. The [independent portable proof release](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-portable-transition-v2026.12.19.14-to-v2026.12.19.15) supplies the approved .14 enrollment seed and its exact .15 target. Main .15 is the target for the verified seed only; older pin-free clients stay portable and cannot silently enroll. Do not treat the target itself as verified seed delivery. None of this changes Home pairing, Home startup, Web Runner Latest, or the immutable .14 runtime.

The exact historical .15 transition is not an offer on current main. The regular Cafe GitHub route now has public immutable [2026.12.22.4 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.4), [2026.12.22.4 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.4), [2026.12.22.5 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.5) and [2026.12.22.5 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.5). The [staged Windows pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51298841335) proved clean setup of both releases, foreground Update → Yes, and a failed .22.5 startup reopening .22.4 without retry. The [public Windows smoke](https://github.com/fabjoncela/Cs-script/actions/runs/51301569857) verified anonymous public discovery, clean .22.5 setup through the real Desktop shortcut, and a real public .22.4 → .22.5 download, approval and launch with the prior slot retained. The [protected promotion receipt](launcher/managed/CORE-STANDARD-USER-PILOT.md) holds the exact published runtime/setup asset digests and source. Web Runner Latest stays v0.7.15; the rollout does not install or change Home Mode.

- **Public update recheck:** The [fresh Windows acceptance rerun](https://github.com/fabjoncela/Cs-script/actions/runs/50530894046/job/155950739328) independently passed live public `.14` seed → `.15` update, one installer launch, signed `.14` managed runtime, working `Cafe.lnk`, and no Home task. GitHub `main`, the locked transition target, and the anonymous Drive BAT matched byte-for-byte. This older rerun did not enroll arbitrary pin-free copies or certify the newer GitHub Core route.
- **Current regular Cafe use:** Follow the independently authenticated [first enrollment guide](launcher/managed/CORE-FIRST-ENROLLMENT.md) once per Windows account. It verifies the outer bootstrap, approved trust roots, setup and runtime before the local consent prompt. Subsequent launches through the Desktop shortcut can offer a new verified Core update with Update → Yes; no Home Agent, pairing, scheduled task or background polling is added. No physical Cafe fleet migration or gaming PC change is claimed.
- **Later pilot updates:** The [operator update](launcher/managed/OPERATOR-UPDATE.md) checks first without network access, then applies a newer signed Internet Cafe runtime only after explicit approval. It retains the existing shortcut and previous signed version, rejects Home Mode, and does not add polling or a task.
- **Internet Cafe trust gate:** A legacy portable Update → Yes authorizes only a BAT replacement; it cannot activate Managed Cafe. The explicit trusted GitHub first-use route is live, but legacy copies need an independently authenticated one-time handoff to use it. Do not add an update that grants itself setup authority, bypasses Windows policy, or relies on filenames, mutable metadata or a trust root supplied by the candidate.
- **Legacy Switch to managed Cafe button:** this Settings control only opens an exact Home migration controller verified under the legacy publisher pin. It does not download or start an unsigned installer. The active GitHub Home controller is a different route and need not be switched again (see the published Home fixes above).
- **Home setup transaction:** The [local transaction](home-remote/managed/HOME-SETUP-TRANSACTION.md) checks independently signed Home release, bootstrap and route intent. It plans the owned routes under the activity lock and only permits Desktop creation and then sign-in action replacement after release confirmation and commit. Missing commit evidence, ambiguous ownership, sign-in authority or changed routes block the writes. Interrupted finalization rechecks exact before/after snapshots. [Native task recognition](https://github.com/fabjoncela/Cs-script/pull/178) binds omitted XML RunLevel to live COM least privilege.
- **Paired Home Mode activation gate:** use the separate Home migration, never the core-only installer. The GitHub Home first switch preserved the established pairing and now has a verified startup auto-update on the pilot. In-session idle updating has been verified; the runtime trial fallback still needs a paired test. Do not weaken the requirement to defer while CS2 or remote work is active.

- Windows release tooling can prepare exact unsigned runtime and bootstrap manifests for a separate encrypted signer. Only manifests and detached signatures cross the machine boundary. Existing signature checks reject unsigned or modified outputs; this preparation does not enroll or activate a managed release.

#### Updated portable BAT as a managed redirect (verified enrolled Core path)

Published portable BAT source must remain at most 1,000,000 bytes while legacy Update checks enforce that ceiling. The syntax test now refuses larger BATs; long non-executable explanatory comments were retained in [portable BAT implementation notes](launcher/managed/PORTABLE-BAT-NOTES.md), with exact non-comment PowerShell token sequence preserved. Managed runtime archives have their separate proof/size limits.

A compatible BAT update retains the normal atomic portable replacement/backup and still has no enrollment authority. When its next desktop launch sees the current Windows account's authenticated Home boot binding or the Core stable-entry binding installed by verified setup, it checks the exact fixed managed entry path and SHA-256, keeps the entry and receipt held, then starts the existing Home --home-desktop controller or Core entry BAT. The existing route verifies the runtime and remains responsible for pairing, mode, CS2/idle/desktop gating and managed updates. It does not use an arbitrary shortcut, scan/download other BATs, launch Web Runner, change pairing or provision trust. Managed, Web Runner, Home-action and test payloads skip this desktop redirect to avoid recursion. A missing binding leaves ordinary portable operation unchanged; a present but altered binding fails closed.

New trusted Core first-enrollment setup commits github-core-portable-redirect.v1 atomically with the stable entry; an older already-enrolled GitHub Core account can be repaired once using a separately authenticated newer setup wrapper with -RepairPortableRedirect, supplying its exact independently approved **original** setup archive/proof/version/source and verifier/root pins. Repair locks the existing desktop route, validates the active held Core slot and compares all installed entry modules and the generated entry to the reconstructed original plan; it creates only the protected redirect binding, never changes the stable entry, runtime, shortcut, task or profile. Older pin-free BATs without Managed Cafe cannot silently install Managed Cafe just by approving the legacy Update Yes dialog. The enrolled Core redirect passed the disposable Windows pilot and the portable BAT shipped; do not infer a paired Managed Home redirect test or let missing bindings authorize enrollment.

#### Intended behavior after enrollment

- In both modes there is one official copy **per Windows account**, in the fixed `%LOCALAPPDATA%\CafeLauncher\Managed` root. A supported BAT can act as a redirect only after a separately verified installation and protected entry binding; it does not bootstrap trust on first launch. A supported BAT opened from Windows Search, Desktop, Downloads, or a different folder routes to the same verified core, regardless of names such as `cafe (4).bat`. Do not scan Downloads, trust filenames or timestamps, or remove duplicates.
- The official **Cafe** Start menu and Desktop shortcuts and the Home Agent's **Open Cafe** action target the same fixed verified entry point. Use a guarded internal entry to avoid launching the launcher again. Older BATs already downloaded cannot gain the redirect retroactively; leave them alone. Keep `cafe-test.bat` separately named and unable to change the production pointer, install a production package, or take over the agent.
- **Internet Cafe Mode:** Verify and install only the core launcher. No Home Agent, pairing data, Home add-on download, scheduled task, background update check, or additional polling. Keep the normal launch-time update experience, but update the official copy instead of the clicked download. Shared Windows accounts share a copy; distinct Windows accounts do not. On reset-protected PCs, staff should test persistence or provision the signed core in the maintenance image; do not silently bypass reset policies.
- **Home Mode:** Only enable Home components on explicit opt-in. After one-time **Switch to managed launcher** migration, the official launcher and Home Agent activate as a verified matched version. Preserve pairing, consent and user data outside the versioned package. Leave the existing routes in place on failed migration.

#### Trust, updates and repair

- Bootstrap from an independently trusted installer or authenticated launcher with a fixed trust root. Do not bootstrap trust from an unsigned BAT, the same mutable download, a key bundled with an unverified manifest, a raw script on main, or inputs from the dashboard. Verify publisher signature, package hashes, fixed dependencies and version/channel compatibility before launch. For a core-only install, do not fetch the Home runtime or run Home tooling.
- GitHub Releases are the signed source of truth; the backend handles dashboards and remote jobs, not executable selection. Stage downloads separately and switch the active version atomically only after verification. In Home Mode, check on agent startup and every few hours, not on every dashboard poll, then defer activation while CS2 or a remote job is running and prevent new work during the switch. No per-update prompt after Home setup. Verify the restarted agent reconnects with the expected version and preserve the previous verified package for rollback. If offline or a package is rejected, keep the last verified version. If none is usable, offer **Repair Cafe** without falling back to arbitrary BATs.
- Verify the public Web Runner download before and after the first separately authorized Home release. The managed release must be immutable, signature/hash verified, and **not Latest**. Confirm the repository's immutable-release setting will not break Web Runner publication before changing it. Auto-updater enablement, release publishing and migration are distinct from committing review code.

#### Separate portable .15 review from the signed .14 runtime

The review-only transition generator has a dedicated .15 setup/portable path which reuses the exact independently approved, signed .14 Internet Cafe runtime and shared-entry generation. It requires separate approval of the .15 portable template and installer provenance, verifies the compiled installer embeds those exact .14 assets without running it, and records both versions separately in its review catalog. The existing same-version generator and catalog stay unchanged. This code does not publish, activate or install anything.

#### Future plan: hands-off managed release publishing

**Paired rollback proof (review only).** The Windows update-state fixture now exercises the real tray's fresh,
not-ready maintenance-poll gate with a simulated dashboard and rejects the exact trial confirmation there. The
controller restores the previously selected runtime; the candidate cannot dispatch and remains recorded as
attempted. This is not a test on the paired PC. Never manufacture a failed public release or stop a working
agent to simulate a failure.

Updating an already-updating controller is a separate maintenance prerequisite. Its protected selection is
bound to the controller digest, and the original installer accepts only schema-2 enrollment. The private
read-only rebind planner preserves the selected version, source and high-water mark, rejects pending or
damaged state, and returns protected bytes for the next controller plus the exact prior digest. Disposable
Windows tests stage and restore all four exact files, reject drift, and preserve the original recovery journal
separately. Schema-3 operator maintenance requires a capable executable with independently verified GitHub
build proof, the existing controller and exact startup route, and an idle single-session handoff. The new
controller starts the same selected runtime and requires its fresh paired, not-ready maintenance poll before
any jobs. Only its exact version/source/nonce/process may finalize, when pairing and the four files still match.
Success archives the v2 recovery bytes without overwriting older records and normal updates resume. If health
is not confirmed, the installer can explicitly Restore the exact four prior files after the new controller exits.
This controller maintenance flow and its refusal cases are tested in fixtures, not deployed or run on a paired PC. Do not reset pairing or downgrade the high-water mark.

The local Request-CafeLocalHomeRollbackTrial operator entry requires the paired Windows owner, explicit
local default-No approval, an idle single desktop with the agent quit, a verified controller startup route and
the exact next immutable Home candidate. A protected 30-minute receipt binds the controller, pairing, current
selection and candidate version/source. A fresh, not-ready candidate poll can consume it once before dispatch,
then normal rollback keeps the prior runtime while recording the tested candidate as attempted on this PC.
Expired, wrong-pair and wrong-candidate receipts cannot refuse health. There is no dashboard control or release
flag and no other PC is affected. Use an independently verified, trial-capable controller and a newer genuine
candidate, then start the normal Home Agent locally while idle. Confirm the consumed receipt and protected
selection plus a fresh check-in from the prior version; no live paired proof has been run.

**Historical plan and remaining work.** GitHub-attested Home publication and startup auto-update reached the paired pilot. The independently verified regular Cafe setup/update route passed staged and public Windows tests and is live for explicit first enrollment. An old BAT alone cannot opt its Windows account into the managed route. The prior `.15` pilot is unchanged.

1. **Build and publish:** Use a dedicated, protected GitHub-hosted release workflow with pinned actions. Trigger only on an actual reviewed version bump; bind the release to the exact tested commit and new version tag. Produce separate Internet Cafe core and Home Agent packages. Run Windows checks before [attesting the exact release bytes](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations). Use the minimum workflow permissions. Stage assets and their proofs in a draft, verify the inventory, and publish only if every check passes. Fail closed on version reuse, conflicting drafts, or partially uploaded assets. Explicitly publish the managed tags **not Latest** and verify the Web Runner's Latest release and download still match.
2. **Verify the update itself:** Extend the managed runtime updater, not just the first installer, to verify the exact downloaded archive and manifest against the [GitHub build proof](https://docs.github.com/en/actions/concepts/security/artifact-attestations). Keep verifier and trust-root approval independent of the candidate. Bind proof to the approved repository, workflow identity, GitHub-hosted execution, source/tag/commit, expected distribution, and version; reject preview proofs, mismatched bytes, unexpected files, and downgrades. A mutable release listing or download URL is not authority. Test the [offline verification](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/verify-attestations-offline) path; keep the last verified local version working if GitHub or proof retrieval is unavailable.
3. **Transition without weakening trust:** Use an independently authenticated, tested transition release to enroll the GitHub proof route. Keep the existing ProDesk signing key encrypted and the current signature checks in service until the new verifier is deployed and rollback is proven. Do not put the private key or its passphrase into Actions, the dashboard, or an unattended server job. Workflow identity or trust-root changes require separate review; a candidate cannot approve its own trust policy.
4. **Roll out separately:** Keep Internet Cafe updates launch-time only with no background agent. Home Agent updates remain opt-in and use the existing idle, CS2, one-job, health-check, and rollback guards; never re-pair to update. Test the first consent/update and a second automatic update on a clean Internet Cafe Windows account, then on a separately approved paired Home PC. Exercise tampering, network loss, interruption, failed restart, and rollback before enabling routine auto-publish.

#### Tray status and Check Readiness

- Show the actual running agent and launcher versions, last successful dashboard check-in, and **Ready**, **Paused**, **Dashboard unreachable**, or **CS2 open: launches blocked**. Where verifiable, show job stage and elapsed time and an update waiting for idle. Keep **Pause**, **Quit** and **Unpair** distinct; show the version still in use after a failed update.
- Add a local, on-demand **Check Readiness** action with the selected profile and first actionable blocker. Keep connectivity separate from Do All readiness. Check permitted actions, Steam installed/closed/active session, CS2, and FACEIT/Anti-Cheat only when passive evidence is available. If Steam is closed, report sign-in **unverified**, not signed out; it may auto-open during Do All if allowed. Missing passive FACEIT evidence means **Not verified**. Do not start apps, install or generate a helper, sign in, launch CS2, change settings, report account data, or depend on the public Web Runner. The real action must still recheck all gates.

#### Build and rollout checklist

1. Verify the currently published Do All path on the existing paired PC in a separately approved live test. Record the launcher release and actual running agent build, and leave the pairing and local permissions unchanged.
2. Test the shared launcher with renamed and duplicate BATs, Windows Search/shortcuts, separate Windows accounts, the test launcher, offline boot, tampered or interrupted downloads, missing managed copy and rollback. Check that the only permitted target is the verified copy under the fixed per-user directory.
3. Test a one-PC Home migration with verified signed artifacts and the existing pairing, launcher/update rollback, stale version, CS2 running and a job in progress. Confirm Desktop and Home Remote Open Cafe resolve to the same managed version. Verify the public Web Runner Latest download is unaffected.
4. Test a clean Internet Cafe account and a reboot of a reset-protected test PC. Verify zero Home downloads, installs, startup tasks or background polling and confirm the existing launch-time update experience. Ship the shared default only after both modes pass. Tray and readiness fixtures can be built independently of live rollout.

The first-install candidate adapter binds fresh Home Agent check-in to the exact signed process while dispatch stays disabled. Its rollback requests a stop of that exact process only. It does not change a launcher shortcut, Windows sign-in task or pairing.

The [Home Desktop transition selector](https://github.com/fabjoncela/Cs-script/pull/137) passed Windows checks for the earlier publisher-signed route. That review used harmless children to verify exact legacy fallback and fail-closed behavior on damaged migration state; it did not install its own task or shortcut. The later GitHub Home pilot is described separately above.

**Historical signed-route evidence, separate from the GitHub Home pilot:** the [Home rollback transaction](https://github.com/fabjoncela/Cs-script/pull/149) and [Windows transaction tests](https://github.com/fabjoncela/Cs-script/actions/runs/50530789547) covered signed migration, rollback, worker conflicts and interrupted writes. The [native recovery run](https://github.com/fabjoncela/Cs-script/actions/runs/50531104574) used an inert owner task and real Desktop link, with simulated pairing and worker checks. The [Start Home Agent listener](https://github.com/fabjoncela/Cs-script/pull/181) and [private dashboard control](https://github.com/fabjoncela/cafelauncher-backend/pull/34) require a separately verified Starter opt-in. These are not evidence of live rollback or general enrollment.

### Managed Home review: recovery and single-worker prerequisites

The review binds the exact signed route intent in the atomic Home migration record. Recovery rejects a publisher-only record or a different signed intent before reading or changing routes. The separate committed-intent witness and fresh worker/sign-in evidence remain required.

New Home Agents use an owner-only Windows global mutex in addition to the existing per-session mutex. Every enrolled and rollback agent must participate in the same lock; an older agent or the independently signed Starter pilot cannot be assumed to honor it. A disposable Windows process test proves contention and release, not a real second signed-in desktop. Before release, test the same-owner login boundary with the authenticated controller and verified compatible fallback; never claim exclusivity from an old build or from an idle dashboard alone.

**Managed agent wiring (review only):** the signed candidate can report version-, digest-, PID-, session- and nonce-bound local health while unavailable for jobs. Managed dispatch requires the migration marker, confirmed exact signed pair, verified local bootstrap copies, and the shared exclusive activity lock from readiness polling through result delivery. The paired BAT path and permissions stay unchanged; managed Play/FACEIT uses the separately verified managed BAT. The legacy updater is suppressed only when launched through the managed desktop route. Managed **Open Cafe** is advertised only with its separately pinned Desktop bridge and local permission. The bounded acknowledgment confirms the verified launch request, not window readiness; no acknowledgment never replays the job. A claimed launch without proven exit keeps a durable guard so the updater defers instead of replacing a possibly active Cafe session. This does not install a task, publish a release, or migrate this PC.

The review-only existing sign-in task adapter snapshots the exact owned task XML and its owner, group and DACL, verifies the known legacy action and controller pins, and applies or rolls back only the existing action. It neither creates a task nor changes sign-in consent. Windows PowerShell fixtures cover drift, ownership, idle state, and rollback without accessing a real task. The separate native Home Desktop adapter creates only an absent current-user `Cafe.lnk`, checks the fixed authenticated controller, and removes only the exact link proven by the route journal and local protected record during rollback. Both routes still need the trusted installed Home controller, installer composition and a disposable-account pilot.

**Before enabling the pilot:** test an update with CS2 running and a job in progress; bad signatures, interrupted downloads, offline GitHub, failed restarts, and recovery; moving a portable BAT and starting a test build; and migration with an already paired PC. Verify the shortcut and phone button open the same production copy and that no rollback resets consent or pairing.

### Play session controls

The paired Home Agent advertises **Close CS2** and **End CS2 task** only to a compatible private dashboard and only after local opt-in under **Home PC Remote Control > Save allowed actions**. End also requires Close permission and a separate phone confirmation tied to a recent unconfirmed close. The worker recognizes one local Steam app 730 installation in the active, unlocked Windows session, requests a normal close of its verified window, and waits briefly for exit. A single in-memory Windows process handle binds an optional force request to the same CS2 process for at most 60 seconds; it is not a fresh process-by-name kill and never escalates automatically. Windows uses the documented KernelBase object-identity entry point; local tests compare only inert handles, never a live game. No Steam or FACEIT process is targeted. Results are fixed codes and only the same receipt may be retried. Public Web Runner, Do All, standard Internet Cafe mode, and the launch-time CS2 guard are unchanged.

**Shut down gaming PC (deployed, local opt-in off by default):** a separate permission in Home PC Remote Control and `shutdown_v1` negotiation are required. Advertise `shutdown-pc` only with an unlocked desktop and verified absence of CS2. Before requesting normal Windows shutdown once, the agent rechecks Home mode, pairing, local permission, pause/quit, desktop and CS2 across sessions. No forced closure, elevation or fallback. Acknowledgment means Windows accepted the request, not that power-off completed. Uncertain results never replay the claim. The implementation in [PR #200](https://github.com/fabjoncela/Cs-script/pull/200) is merged and passed Windows CI. On December 25 a read-only acceptance check verified the private Play > Session controls shutdown confirmation and compatibility between Managed Home runtime `2026.12.24.18` and dashboard revision `68f489141eb6`. The check did not change local permission or request an actual shutdown; real power-off remains unverified. No shortcut, Do All, pairing, Web Runner or legacy Starter changes.

**Rollout:** source merge does not update every paired agent. Check the connected agent build before enabling a control. On legacy installs, start the matching verified Home Agent from Home PC Remote Control while idle; no new pairing is needed.

**FACEIT Anti-Cheat sign-out is local prototype only.** The private phone button stays disabled. The prototype looks for the installed, signed client's actual Logout and Login with Faceit controls via accessibility, never a guessed coordinate, and never stops the process, service, or driver. A real signed-in client and an authorized local test are still needed to verify the supported control and resulting state before remote wiring. See the [backend session controls plan](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#play-session-controls).

### ProDesk dashboard deployment and ownership

**Deployed and verified.** `Cs-script` owns the Windows Home agent and the opt-in `cafe.bat` integration. The Linux dashboard, Wake-on-LAN relay, and updater live in [`cafelauncher-backend` on `main`](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#private-prodesk-home-remote-dashboard). Internet Cafe mode does not fetch or start the Home agent.

The ProDesk runs the dashboard as a dedicated non-root service on a separate loopback listener behind **private Tailscale Serve**, not Funnel. Its dashboard-only updater pulls `main`, waits for pending actions to finish, checks health, and rolls back a failed deployment. It does not restart the public API or mirror.

**ProDesk updater status (December 19):** The owner verified installation of the restart-gate-aware deploy helper. The separate automatic helper update wrapper is merged in the backend, but its one-time service setup is not confirmed on the ProDesk. Dashboard updates and updates to the deploy helper are separate.

**Acceptance test passed (December 18, 2026):** the phone dashboard woke the gaming PC from a full shutdown (S5) over a **4G cellular connection**. Tailscale reachability was recorded, and the dashboard returned to **Cafe ready** after Windows sign-in.

**Optional follow-up:** [plan a Home PC-only pre-sign-in service for explicitly approved noninteractive tasks](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#wake-confirmation-and-later-startup-work). No such service is installed. The desktop controls still require Windows sign-in. Cafe does not configure Windows automatic sign-in, capture a Windows password, or send it to the dashboard. Any Windows sign-in behavior is configured and verified locally; a Tailscale reply or a sent wake packet does not establish desktop readiness.

### User-initiated error reporting

The tray's **Send error report...** previews the latest structured diagnostic for the current Cafe Home Agent session. It does not read or attach the launcher log. Only after confirmation, it sends a single Sentry envelope to the same send-only project as the legacy Cafe launcher. The event contains a Home Agent tag, its verified package build digest, fixed action/stage/outcome labels, bounded stage timing, and the displayed report ID. It excludes pairing data, file paths, raw exceptions, and account or network details. A successful send only means Sentry accepted the report, not that it sent an email. An uncertain response is not retried automatically. The public dashboard reports its own and Web Runner failures separately. Public relay and Sentry project configuration are independent from Home Agent pairing and polling.

### Desktop FACEIT Anti-Cheat button

When Home FACEIT assistance and both **Website login assistance** and **Anti-Cheat login assistance** are enabled, the Tools & Apps tile uses the existing `logFc` browser-first flow. It can fill the official website sign-in form with the selected saved profile, verifies the expected browser account, then continues Anti-Cheat. Without both opt-ins, the tile keeps the existing Anti-Cheat-only behavior and does not enable website credential use. Account-mismatch checks, manual challenges, and unrelated launcher/remote actions are unchanged.

The standalone Tools & Apps button opens the installed client, then performs the existing optional sign-in assistance. It must omit the optional PowerShell `LogfcDetail` reference if the caller did not provide it; passing null broke the desktop button after launching the client. The `logFc` workflow still forwards its real reference and WebAction flag. Keep these routes distinct: the standalone tile uses browser-first `logFc` only for the selected Home profile with both login opt-ins; `logFc` fills the saved credentials only on the guarded official browser form, waits for user-completed 2FA or CAPTCHA, verifies the expected website account, then opens/continues Anti-Cheat. The older Anti-Cheat-only route cannot fill that website form: it looks for a fresh official account chooser and the expected **Continue as** account; an absent or ambiguous chooser must not be treated as successful or as proof of a wrong account. **Launch All**, website-only sign-in, remote allowlists, and manual-only settings retain their separate behavior. Do not start a second logFc while one is running, weaken the origin/account checks, or forward an unset typed reference through the button. Run `tools/Test-CafeFaceitTileRouting.ps1` and `tools/Test-CafeFaceitButtonBinding.ps1` together (mock app and sign-in only).

**Post-login verification:** Success requires the installed Anti-Cheat window to expose the selected profile's exact visible account name, Logout, and Connected. Logout may render before the name or Connected. Allow that intermediate state to settle within the existing 15-second wait, both for an already open client and after Continue as. Keep unknown or nonmatching names unverified if the wait expires; do not infer the account from website sign-in or Connected alone. `tools/Test-CafeFaceitAntiCheatWait.ps1` tests the bounded wait using fake states and a separately verified AutoHotkey v2 runtime. A live test on 2026.12.19.8 confirmed that sign-in could succeed even while the earlier verifier showed an unverified warning.

If Anti-Cheat opens but automation cannot see its controls, first check Windows privilege levels. An administrator startup entry elevated Anti-Cheat above normal Cafe; using a normal user Startup shortcut fixed the confirmed local mismatch. Do not elevate Cafe, change the Anti-Cheat service/driver, or merge PR #199 as a substitute for the startup fix.

### Do All: Steam, logFc, then play

The public dashboard requires Web Runner 0.7.15+ and a verified launcher with the new Do All marker, so an older cached launcher cannot silently run the old chain. The private dashboard additionally requires an unlocked paired Windows PC and explicit local permission for Do All, logFc, Apply Profile, Apply Graphics, and Play + Exec. Both run Steam/CS2 preflight and check the selected FACEIT session unless the public-only exception below applies, then Apply Profile, Apply Graphics, and Play + Exec at the pinned revision. The read-only check can reuse a verified Chrome session and the expected connected Anti-Cheat account without another sign-in. Otherwise, logFc is attempted once, with a bounded 30-second window to complete prompts manually if necessary. Explicit account mismatch stops the run. A mismatched or unverified FACEIT account stops normal progression. Before CS2 launch, verify Anti-Cheat is still connected as the expected account. Do not send passwords, challenge responses, local paths, or account data to a dashboard. Private Activity shows fixed stages and allowlisted FACEIT blockers on compatible servers, and can request Stop without releasing the job claim until Windows returns or the lease expires. An interrupted job may have changed settings; do not replay automatically.

Do All opens a closed local Steam client at most once and waits up to 45 seconds for its running signed-in session. In Home Remote, this also requires the existing Open Steam permission. It never enters Steam credentials; distinguish a closed client, another Windows session, startup timeout and a running client awaiting sign-in. No profile or FACEIT action follows an unavailable Steam session.

**Public Web Runner only:** when the selected profile has no saved FACEIT credential in the local cache or cached credential repository, Do All skips logFc and its final Anti-Cheat check, reports FACEIT as skipped and not verified, and continues the guarded Steam/CS2 steps. No other profile is inspected and the skip decision does not decrypt, import, or fetch credentials. Inaccessible or malformed paths fail closed; a saved credential keeps normal wrong-account, sign-in, and final Anti-Cheat checks. The fixed launcher function Test-CafeWebDoAllOptionalFaceitEnabled enables this only in this launcher source. This is live in the GitHub-main launcher feed via [PR #212](https://github.com/fabjoncela/Cs-script/pull/212); the hosted 2026.12.22.2 source was rechecked for the enabled gate. The existing Web Runner v0.7.15 remains GitHub Latest and needs no new Runner release. A cached older launcher will not gain behavior until it selects the current verified launcher. No new real FACEIT/Steam/CS2 action was run for this verification. Do not add an environment, remote setting, or profile override to this gate. Private Home Do All and the Web Runner update mechanism are unchanged.

### Home Agent managed self-update

See [GitHub-attested managed runtime and Home pilot](#github-attested-managed-runtime-and-home-pilot) for installed pilot behavior and evidence limits. The older publisher-signed staging and lifecycle fixtures remain separate; they do not enable GitHub-managed updates or change an installed task or pairing.

Normal portable Cafe, Internet Cafe mode and the private dashboard do not enroll a Windows account or choose runtime files. A verified local controller with explicit consent owns Managed Home startup, idle staging, activation and rollback.

### Cafe window startup and deferred profile refresh

**Core 28.3 splash startup comparison (review only):** exact immutable Core 28.2 baseline and independent owner attempt-1 build 52361556144 (source 75374d24) use the existing hosted standard-user matched startup workflow, separate default-off splash mode. Each version opens its actual verified shortcut once immediately after fresh profile setup, then twice more; receipt binds exact candidate and baseline bytes and fresh Backend stage evidence. First opening is fresh-account, not reboot/OS-cache cold; baseline then candidate share one hosted host. Internal Paint and external click-to-visible/settled clocks remain distinct. No timing success, release or deployment is implied by source tests. Hosted attempt 52364579884 correctly admitted exact artifacts but failed before setup at the standard-user identity phase; the old phase did not distinguish a real token/profile failure from a new redundant child requirement for supervisor-only GitHub owner/attempt environment that the fresh Windows profile process is deliberately not given. The scope correction retains the unchanged hosted supervisor owner/attempt gate and real child non-admin SID, session, clean-profile, exact role/source/scenario and proof checks; the child does not import GitHub variables or tokens. Source fixtures are not a successful retrial.


The desktop entry must verify the selected runtime, hold its protected desktop lease and validate its PowerShell payload before execution. Do not move proof or route verification behind the visible window. The controller now reuses the already read verified BAT text rather than parsing the same payload twice; it records bounded local startup stages without credentials or profile contents.

The first FabMode profile refresh is read-only network work dispatched after the window becomes visible. Its isolated worker receives only the profile identity/configuration needed for the fixed backend/mirror endpoints and returns a verified snapshot, never writes local profile settings or opens approval dialogs. The UI thread verifies source and revision again and applies only when the selected profile, pending edits, cache timestamp and request state remain unchanged. A new action, local edit, profile change or stale revision discards the delayed result; ordinary actions still obtain their own fresh verified data. Preserve the offline cached profile and normal revision-rollback confirmation. Native PowerShell 5.1 fixtures simulate delayed backend reads, mirror fallback, stale data, edits and external cache changes. This is reviewed source behavior, not yet a measured production launch or published release.

### December 24 verified Core 24.2 and portable rollout

Portable 2026.12.24.2 is on main and published to Drive; the raw BAT is 996,537 bytes, below the legacy 1 MB GitHub metadata ceiling. For an already-enrolled Windows account with a verified protected route, the compatible BAT opens the official managed copy. A generic old BAT update cannot authorize first enrollment. New Core first setup creates the protected route; earlier .22.4/.22.5 Core setup can use the independently verified original setup repair in the current [guide](launcher/managed/CORE-FIRST-ENROLLMENT.md). No Home Agent, task or pairing is installed by regular Core.

The exact Core .24.2 artifacts, built from 4a1bd5d290b027e107a1f94c715a93c908ee933c in [build-only run 51628872406](https://github.com/fabjoncela/Cs-script/actions/runs/51628872406), passed [the disposable standard-user pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51629416719): actual first setup/desktop window, .22.5 to .24.2 update, an induced startup failure restoring .22.5, and direct updated BAT redirect opening the verified managed Cafe window. The regular Core runtime is separate from Home Agent and public Web Runner. The [portable startup optimization](https://github.com/fabjoncela/Cs-script/pull/239) keeps the mandatory proof gates before startup; initial profile reads are background-only, and deferred data cannot overwrite newer requests or local edits. The [parallel Core validation](https://github.com/fabjoncela/Cs-script/actions/runs/51628402064) completed all original checks in 107 seconds on main. The [README component versions](README.md#latest-component-versions) are maintained from exact GitHub release/build metadata and do not report a PC's installed state.

### Opt-in routine GitHub release routing (review implementation)

The independent [routine release plan](launcher/managed/ROUTINE-GITHUB-RELEASES.md) binds a reviewed managed-family version bump to its exact first-parent main source and dispatches the existing tagged build-only workflow automatically when the owner enables the default-off policy. For routine Core, one-time protected owner policy permits an actual hosted standard-user Setup/Update/Rollback pilot to generate the identical exact receipt from all three successful jobs, then the publisher revalidates its source, attempt, artifact and digest. Home/Starter retain real paired pilot evidence and the exact tested-pilot routing pointer and existing protected receipt; no untested artifact, failed run, conflicting tag, partial draft or mutable release is automatically promoted. Core Runtime then Setup, Home and optional Starter use their current independent protected publishers. Controller requests remain build-only; Control Center is reserved pending its own reviewed production route. No Web Runner, Drive, Home pairing, live Windows or signing-policy changes. Local fixture coverage does not mean routine publication is enabled.

**Optional Core pair publication (review/default off):** the exact owner-only `Both` route uses one existing protected Core reviewer and performs a fresh independent repository lock read afterward. It freezes the whole approved Runtime/Setup pair, verifies both before writes, keeps the ten-minute check and immutable Runtime-before-Setup, and refuses changed/occupied destinations. Existing single-package and routine paths stay available. Admission still requires the separate least-privilege read-only Core credential, successful protected canary, and explicit policy; no credential, setting or release is changed by this source review. See the [release guide](launcher/managed/ROUTINE-GITHUB-RELEASES.md#optional-one-reviewer-core-pair-promotion-default-off).

**TODO: synchronize the Core installer pilot plan automatically.** A verified Core 2026.12.26.5 build was refused by the routine pilot because the reviewed version plan still named 2026.12.24.8. Keep the exact-plan refusal intact; automate generation and review of coherent version, source, build/run, tag and prior immutable Runtime/Setup evidence instead. The [pilot-plan design](launcher/managed/ROUTINE-GITHUB-RELEASES.md#todo-automatic-core-installer-pilot-plan-synchronization) must still run genuine standard-user Setup, Update and Rollback before the protected final reviewer. The immediate manual candidate pilot is separate; this is a queued automation design, not an enabled release path.

Routine release progression uses an explicit main-only continuation from successful token-originated build/pilot and automatic Core Runtime publication workflows, with only actions:write in the continuation job. It waits for the exact current-plan run to reach terminal success before the same protected router may advance. A ten-minute scheduled fallback handles suppressed workflow_run events or failed dispatch; no promotion switch, approval or release is enabled by this change.

Routine router and read-only Core plan admission inventory workflow dispatches by exact version tag, not only the expected commit, so a former source at a moved tag remains a conflict. A missing tag with any prior tagged run is refused before creation; no automatic rebuild or replacement follows ambiguous history. Incomplete, changed or duplicate paginated workflow-run inventories also refuse review.

Ordinary future hosted Core Rollback derives its receipt mode from the exact independently attested prior Setup member, not a version threshold or a child-selected label. The standard-user trial holds and checks that installed member hash, requires the actual dispatched-failure retention and distinct verified prior invocation for the dispatch-aware mode, and rejects conflicting or duplicate observations. Historical manual routes stay separate; the next intentional real hosted pilot must pass before promotion.

### Private Home Remote Control Center (review)

The private dashboard negotiates an extension to the paired v2 poll. The verified Managed Home tray reports the held Cafe and Home Agent runtime version. Tagged builds report the version embedded in the Controller image. The independently enrolled managed Starter reports its running version through its scoped poll.

Start uses the existing one-shot Starter and requires local arming. Pause, Resume, Restart and Check for updates each require opt-in in the verified Home Agent tray settings. Consent binds to the current pairing file without changing its bytes. Requests share normal Home Remote job admission and recheck desktop, CS2 and activity guards. Restart uses guarded tray yield and verified reentry in the same Controller invocation, confirmed by a fresh ready poll. Check reuses verified Home and eligible Starter discovery without selecting or activating a candidate. Controller update status remains Unknown pending a verified production discovery route. Windows uninstall, unpair, startup settings and repair have no action in this protocol.

Source review only. Compatible verified Windows artifacts and authorized paired-PC acceptance are required before rollout.

### Regular managed Core background update check (review)

Core startup opens the held, independently verified retained current runtime before optional GitHub discovery. A separate bounded runspace reuses the existing Core candidate intake and proof verification without writing the active route. The parent freshly reopens the exact candidate and holds its proof/payload while sending a single fixed offer to the current verified child over an inherited read-only anonymous pipe. Only after full proof does the in-window header show the exact verified available version; it does not steal focus or display unverified availability. Clicking requires existing explicit default-No consent and closes the current window before candidate selection. The parent binds consent to exact version, source and launcher SHA-256, rechecks proof/idle/high-water, and uses existing launch confirmation and rollback. If the candidate changes, the game starts, the check is canceled, or discovery fails, the working runtime remains unchanged. Manual Update Managed Cafe still uses its existing explicit recheck; portable startup already checks after first window and Home Agent and Web Runner are unchanged. Older installed Core entry controllers continue their existing foreground behavior until independently updated through the trusted setup route. Native held-child/pipe/banner/runspace fixtures are disposable; no live install or rollout is claimed.

### December 24: verified local Control Center acceptance (.17 paired pilot)

On the paired gaming PC, the exact Home `.17` build-only companion from [run 51657264287](https://github.com/fabjoncela/Cs-script/actions/runs/51657264287), source `e1b31205b7c4f3648d8d0b21d524a42f2368a692`, passed independent GitHub proof. The first install created only the verified companion and its Start-menu shortcut; after separate local owner approval the exact current controller and same pair were bound with schema 5. The actual Start-menu window opened. A fresh read-only acceptance check verified the installed companion/shortcut, all ten named bound actions, unchanged pair-file and normal sign-in task identity, and the restarted `.17` Agent online and ready (build `1f3f136b6a6b`). The existing task remains enabled and running. The companion was installed from approved build-only proof; no separate public companion release or broad rollout is implied. The existing legacy Starter is not proof of managed Starter activation, and the new controls were not all executed against the live PC. See [maintenance and follow-up](docs/CAFE-MAINTENANCE.md#future-cafe-control-center).

The separate [status-only Home-family Center candidate](launcher/control-center/STATUS-ONLY-CANDIDATE.md) is a build-only source increment; it composes the reviewed UI into an exact distinct subject with no operational callbacks, leaves Home version status Unknown before independent admission, and preserves the canonical .19. The official Home-family workflow has a default-off isolated candidate job with no publication/continuation. Native host/policy, independent genuine proof and separately authorized attended Switch/rollback remain required; no live status or installation claim.

The next exact [status-only selected companion host plan](launcher/control-center/native/INSTALLED-PROOF-BUILD-PLAN.md#distinct-status-only-selected-companion-host-source-only) extends only the owner-gated build-only proof route: it binds the reviewed new subject to its future real isolated hosted artifact, exact immutable Home runtime and retained Controller, and requires its exact selected shortcut plus separate old .19 rollback proof. The distinct generated command is read-only; no actual artifact or admission policy exists from this source work, and installed/UI authority remains unchanged.

Before any admission, audit of the genuinely verified build-only status-only host run 52345571953 found a 20/21-resource native pathname fence mismatch (fixed-bundle proof had not exercised that fence). The old artifact is not eligible for UI/live acceptance. A separate fixed 21-row capability preserves the older 20-row entry and passes disposable actual Windows count and tamper/refusal tests. A fresh exact corrected host build and attestation remain mandatory; no owner operation occurred.

The corrected verified status-only Center host run 52347880785 passed actual independent proof and reflection-only 21-row corrected-call inspection, not a live trial. The separate [status-only holder review](launcher/control-center/STATUS-ONLY-HOLDER.md) pins and verifies the real external companion/host/manifest/plan proofs, displays only independently observed installed versions and Unknown live health on a bounded read-only native check. Actual disposable genuine-proof form and tamper refusal passed, no owner native check. Holder own attestation and separately attended admission/shortcut must preserve the canonical selected shortcut and .19 rollback; no installed change.

The separately attested read-only holder run 52353135669 is genuine; [attended separate holder admission/rollback review](launcher/control-center/STATUS-ONLY-ADMISSION.md) verifies five exact subjects, stages only the new holder digest slot and distinct verified shortcut under existing local idle/scope fences, and removes only that original link by native identity on attended rollback. Actual disposable real-artifact/COM stage and rollback passed; canonical .19 Switch/rollback and actual paired status observation remain separately authorized, not performed. The first visible attended shell safely deferred before consent at the unavailable controller SHA command; a second diagnostic also deferred, no live changes. A process-only fixed-system WinPS 5.1 module bootstrap is reviewed separately to restore genuine standard SHA/Authenticode/JSON command resolution; no machine-wide module-path change or weakened verification. The real owner bootstrapped preflight and separate holder staging passed with exact .19/paired scope unchanged; canonical Switch deferred before native consent on existing activity-lock sharing. Dedicated exact-pair Switch review takes native consent before a bounded 2.5s sharing-only activity acquisition, then fresh eligibility, desktop and existing canonical install gate; no forced Agent exit, operation replay or new authority.

### Deferred TODO #19-25: Control Center reliability, diagnostics and UX

Queue after #18 (private Home Remote mini Control Center). Plan only; do not start now. Reuse the existing verified companion selection, protected local lifecycle, release proof, idle/CS2/job/desktop gates and rollback instead of another updater or permanent service.

- **#19 - Independently verified companion auto-update:** check on suitable existing local launch/idle entry points, stage only exact reviewed immutable companion releases, verify provenance and bytes, leave the previous verified shortcut/slot usable, preserve current-user binding authority, and confirm successful launch/health before committing the selection; rollback on failure without silent rebind or uncertain repeat. No new service, scheduled task or network polling loop.
- **#20 - Accurate versions, health and update status:** the current technical grid shows Managed Cafe/Controller Version Unknown, Running Not verified and Update Not checked even on the verified healthy `.17` PC. Use the existing trusted installed runtime selection/manifest, controller proof and current exact route/process/Agent fresh check-in witnesses to report installed semantic versions and actual health/running state, separately from latest compatible verified release/update availability. Reuse bounded discovery and existing quota/backoff; never infer from filenames, GitHub Latest, registration presence or stale status. Missing or legacy-only Starter is not an active managed Starter; show unknown/unavailable when its exact ownership and health cannot be proven. Keep private-dashboard scope separate from Windows local controls.
- **#21 - One-click safe repair:** invoke only existing independently verified recovery entry points with current-owner/local confirmation and retained rollback; unavailable when exact repair authority or proof is missing. Never force-stop, delete generic folders, disable startup or change pairing as a repair shortcut.
- **#22 - Local activity/errors:** add a small bounded redacted history showing component, verified build, named action, safe stage, timestamp and requested/deferred/confirmed outcome; no raw logs, credentials, tokens, task arguments, pairing or network/account details.
- **#23 - Simpler local Control Center UX:** redesign the technical grid into component cards or similarly clear grouped status and version indicators. Put everyday actions (Open Cafe, agent status/Start/Pause/Resume, Check updates, Refresh) where they are easy to find. Tuck away advanced maintenance/Startup/repair and other sensitive controls in a clearly labeled local advanced section; retain exact authority, existing confirmations, disabled/unavailable explanations and safe progress/errors. Do not duplicate existing updater/repair implementations or expose new remote permissions. Check normal Core and Managed Home layouts separately and test accessibility, small-window/DPI behavior and action availability.

- **#24 - Legacy Home Starter migration safeguard:** detect an obsolete/historical pilot helper (including old-pair scope or no fresh verified running state) and show Migration needed, not Active. Normal Home Agent updates intentionally do not overwrite this separately enrolled helper. Offer only explicitly owner-approved local migration through existing verified Starter retirement/enrollment and update authority: authenticate exact historical ownership, durably record Off/tombstone and required retirement acknowledgment, preserve current Home Agent pair, ordinary sign-in task and proof history, recover interrupted/uncertain cleanup, then require a separate verified current-pair enrollment and normal automatic updates. Do not silently re-enroll, repin old consent, unpair or claim success from file presence; refuse when ownership or acknowledgement is uncertain.

- **#25 - Final cross-mode compatibility audit (last):** audit every new feature and option after the preceding queue is complete. Compare Home Mode, regular Internet Cafe/Core and portable Cafe against the separate public Web Runner. Verify option visibility and permissions, non-admin install/update/rollback, old portable redirect only for an already verified enrolled copy, local Control Center actions and their fail-closed unavailable states, and Home-only pairing/private commands/Agent/Controller/Starter never on regular cafe PCs. Keep the public Web Runner release, protocol and local-runner behavior unchanged. Exercise representative disposable standard-user Windows first, then explicitly approved paired-PC tests where safe (no live match, destructive test or broad rollout by inference); document verified behavior and remaining limits by mode.

Test interrupted update/repair/migration, stale/missing inventory, failed launch/rollback, lost retirement acknowledgment, log bounds/redaction and UI behavior using disposable fixtures before any approved paired acceptance.

### TODO #26-32: shared Cafe / Web Runner feature parity and separate Home Starter setup

Owner-requested queue, in the exact order below. The audit and isolated source contracts #26–27 are reviewed/merged; actual browser editor/save/CS2 Settings, expanded action/parity acceptance and Home Starter completion remain unfinished. See the [current checkpoint and active unfinished queue](docs/VERIFIED-RELEASE-STATUS-2026-12-26.md#later-december-26-checkpoint-and-active-unfinished-queue) for verified status. Reuse the existing verified feature owners, public profile/API and fixed Windows action routes rather than duplicate logic or introduce a new updater. Do not duplicate the separate component-decoupling architecture assignment already handed to Codex.

1. **#26 - Audit both versions:** inventory Windows Cafe versus the public Web Runner, identify missing Web Runner features and find the existing reusable implementation, public API or schema for each. Separate web editing and server-side work from actions that genuinely require the local Windows PC.
2. **#27 - Shared feature contracts:** define/reuse common schemas, validation, defaults and feature logic across Windows Cafe and Web Runner so they interpret the same inputs consistently, without relaxing proof, access or freshness gates.
3. **#28 - Edit Profile in the web app:** add the missing profile editor using the existing authoritative profile API, current revision/history semantics, validation and explicit save; reuse existing fields rather than introduce an incompatible second profile format.
4. **#29 - CS2 Settings in the web app:** add the graphics/config editor and history through the matching existing APIs; for changes that must reach local CS2, invoke only the verified Windows apply route with the existing Steam/account/path, revision and safe-write checks. Editing is not applying.
5. **#30 - Remaining Windows features:** add the other explicitly scoped, reusable Web Runner actions incrementally after the audit, reusing their existing feature implementation and safe action contracts. Do not introduce arbitrary commands or private Home-only actions.
6. **#31 - Parity tests:** test identical inputs and expected outputs across portable BAT, Managed Cafe and Web Runner, including failure, stale/missing input and mode-boundary cases. Preserve the working versions and independent release routes. Home Agent, Home Controller and Home Starter remain separate; ordinary features should not require updating them, except when their own verified capability contract actually changes. The broader component decoupling remains the separate Codex assignment. Run the final cross-mode audit in #25 after these applicable features as well.
7. **#32 - Separate Home Starter setup:** add a bounded setup flow that briefly uses the verified automatic normal tray Quit and Start controls where that setup needs an idle agent, so the owner does not normally have to quit it manually. Reuse the exact bound, graceful, one-shot controls, existing pair/idle/CS2/job/desktop checks and fresh ready check-in; require genuine local owner consent where missing, preserve normal Quit/Off meaning, and stop on uncertain/failing outcomes rather than force-close or replay. This belongs in the Home queue, not the public Web Runner; no new Starter enrollment or authority is implied.

Managed Home lifecycle / portable compatibility (source review): a managed
or unresolved enrollment is an exclusion fence, never authority from a
portable launcher path. The Settings Start Agent button must not stage a
legacy package or recreate an old PowerShell sign-in task: close Cafe and
use the verified Control Center Start, then verify a fresh dashboard poll.
Managed Unpair / Remove add-on / mode-conversion legacy cleanup remain
explicitly blocked until an authenticated joint retirement transaction
can preserve or safely retire the protected Home enrollment, startup and
pairing. Existing managed state is not deleted by portable fallback;
temporary Pause/Quit remain available. Ordinary verified legacy Home
startup and cleanup are unchanged; unrecognized native/unknown tasks
are not removed. No managed pairing/config migration is inferred from
a stale downloaded BAT.

Regular Core .24.8 stable-entry repair (source review): the immutable public
.24.8 Runtime and Setup remain unchanged. A separately approved fixed local
repair/restore handoff for exact original .24.5 or .24.6 enrollment (normal
minimum floor .19.14) reuses the existing verified stable-entry transaction,
with one default-No confirmation, independent operator-module and public
setup/proof pins, and no change to current runtime selection or shortcut.
An older .24.2 enrollment running a later runtime is not an eligible .24.5/.24.6
original setup. Unknown, mixed, busy or Home accounts refuse rather than
fall back. See `launcher/managed/CORE-24.8-REPAIR-HANDOFF.md` for owner handoff,
separate build-only GitHub-provenance workflow and exact evidence. Native
disposable exact public setup proof and file/DPAPI transaction tests passed;
the real .24.6 entry and background consent/rollback already passed hosted
run 51668862911, not the newer convenience wrapper. The new companion still
requires reviewed build proof, separate approved handoff and wrapper smoke;
it is not a released or installed .24.8 feature.


### December 24 current verified / review-only checkpoint

- **Regular Internet Cafe Core:** immutable public [Runtime 2026.12.24.8](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.24.8) and [Setup 2026.12.24.8](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.24.8) are published, with verified hosted normal first setup and genuine stable-entry maintenance/update/rollback evidence. The exact corrected public .8 entry passed hosted run 51668862911 for original .6 enrollment, background No/Yes and rollback. Later [PR302](https://github.com/fabjoncela/Cs-script/pull/302) is source-only for separate regular Core .5/.6 repair/restore companion; see [repair handoff](launcher/managed/CORE-24.8-REPAIR-HANDOFF.md). All four fixed repair/restore companion build proofs were independently verified. The genuine wrapper smoke source merged PR305 (30608192); hosted smoke run 51672230676 is pending at this checkpoint. Owner-reviewed distribution/selection is still separate; public .8 assets unchanged. Original enrollment, not current runtime version, determines eligible repair. No Home components in regular Core.
- **Managed Home:** published immutable [Home runtime .18](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.24.18) is the paired-PC selected running Agent observed matching retained .18 payload and fresh Ready/Online status. Its working .17 native controller is separately versioned. [Home .19 candidate](https://github.com/fabjoncela/Cs-script/actions/runs/51666517423) remains a build-only preview; no public .19 or .20 Home runtime release at this checkpoint. New .20 manual controller/runtime compatibility is held pending exact companion slot binding source review and independent prequalification; do not confuse scope with #9 auto-controller updates or publish/activate based on a build-only proof.
- **Independent Control Center preview:** canonical .19 companion passed actual hosted standalone [Switch/rollback 51670780800](https://github.com/fabjoncela/Cs-script/actions/runs/51670780800) and [Core status 51670142072](https://github.com/fabjoncela/Cs-script/actions/runs/51670142072). Hosted standalone Switch does not create a paired owner/controller binding. The owner separately approved and completed local .19 standalone Switch at 22:39 local: the exact new Start-menu digest slot selected; old canonical .17, all five .18 runtime files, pairing, exact route/task XML, existing native controller and protected binding stayed unchanged; no pending recovery. Actual new UI painting was not observed. Tray/Settings still use older existing integration, and same-scope binding to the selected .19 slot remains deferred until reviewed compatible controller binding + .20 integration. Preserve exact previously proven .17 slot and task/Agent. Do not infer active Home/Starter from companion GUI status or registration. Trusted Home/Starter status producer, automatic companion refresh and #9 automatic controller selection are separate future reviewed work, not active. Controller replacement is manually reviewed with saved maintenance consent, exact pending recovery, and fresh check-in; confirmed postcommit downgrade is not the pending rollback path.
- **Starter/first Home enrollment:** historical Starter retirement safeguards and owner-bound Desktop-to-tray handoff are merged source-only ([PR288](https://github.com/fabjoncela/Cs-script/pull/288)); bounded first-use diagnostic source merged [PR299](https://github.com/fabjoncela/Cs-script/pull/299). Current .18 Settings pilot preparation reported generic failure before coordinates input, no Starter enabled and no root cause verified; do not retry or bypass exact Boot authority. Future production Enable should discover only the independently verified immutable Starter release and use the existing owner/pair + one local consent, no paste-a-key, second pairing or ProDesk passphrase; advanced build-only pilot coordinates remain distinct. This is not live and does not enable phone Start Agent. PR297's typed optional first-switch consent fix and PR300's closed [Home first-enrollment build-only archive](launcher/managed/HOME-FIRST-ENROLLMENT-BUILD.md) are source-only review; no activation authorization, public Home setup or install by those merges. Exact independent proof and genuine disposable standard-user paired setup/rollback still required.
- **Startup performance:** [Managed Home .18 read-only checkpoint](launcher/managed/HOME-18-STARTUP-CHECKPOINT.md) records current fresh Agent, previous native dispatch stage values and an optional first-paint/profile-freshness measurement plan. There is no measured actual .18 UI first-paint or wall-clock startup yet. Keep proof/security before dispatch, pending edits safe and future pure-read worker optimization separate from release/maintenance changes.

All component families remain distinct. Public Web Runner is not changed by these source/test activities. Preserve ASCII Cafe spelling.

### December 25 current verified status

This historical snapshot superseded the December 24 checkpoint at the time; see the [December 26 current checkpoint](docs/VERIFIED-RELEASE-STATUS-2026-12-26.md) for later actual releases and paired acceptance. Distribution versions are independent; the [generated component table](README.md#latest-component-versions) still describes release/build evidence, not installations.

- **Regular Internet Cafe Core:** public immutable runtime and setup 2026.12.24.8 remain the latest verified releases at this checkpoint; .24.2 is historical. A clean standard-user setup, existing enrollment update and rollback were tested on hosted Windows. More recent Core repair and Activity acceptance used the actual disposable standard-user callback, with no Home state or controls created ([acceptance details](launcher/control-center/ACTIVITY-REVIEW.md#genuine-hosted-core-acceptance-2026-12-25)). No fleet migration is claimed.
- **Managed Home:** the public immutable [runtime .24.18](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-home-v2026.12.24.18) is retained and was observed running with a fresh Ready/Online paired check-in. The independently verified [controller .24.20](https://github.com/fabjoncela/Cs-script/actions/runs/51674327369) was locally installed on one paired pilot after a genuine normal tray Quit and approved exact maintenance transaction; ControllerConfirmedHealthy, one controller and unchanged pairing/sign-in route were confirmed. The prior runtime was retained. This controller is still a build-only distribution; no public .24.19/.24.20 Home runtime or controller release is implied. Automatic controller discovery/selection is not live; normal Agent runtime auto-update uses the existing separate verified route. Controller health or controller restore is not proof of runtime rollback.
- **Control Center:** .24.19 standalone Start-menu selection remains the local preview from the previous checkpoint. The old canonical companion and existing binding were preserved. The .24.20 controller upgrade enables the reviewed same-scope binding path, but rebinding the selected .24.19 companion still requires the parked agent and local owner confirmation; it was not completed at this checkpoint. Do not infer that the tray or Cafe Settings uses the new preview or that the independent .20 companion was published. Starter activation, independent automatic companion/controller updates and private-dashboard controls remain separate.
- **Update Managed Cafe:** [PR #333](https://github.com/fabjoncela/Cs-script/pull/333), hosted [syntax validation](https://github.com/fabjoncela/Cs-script/actions/runs/51784902534) and [managed fixtures](https://github.com/fabjoncela/Cs-script/actions/runs/51784902557), execute the actual Settings callback in the retained Home desktop bridge. Yes signals exactly once and requests closure; No, CS2 busy, missing listener or mixed Home/Core bridge refuse without closing or signaling. The installed .18 launcher callback and verified .20 controller manual-update functions match the tested source; no actual manual update click or new publication is claimed. Core retains its separate one-cycle foreground recheck.
- **Cross-mode compatibility:** native mode-capability tests reject switching an enrolled Core into Home without an approved package, guard Home settings against missing proof, and retain ordinary legacy mode selection where allowed. Core's first enrollment rejects Home state and HomePC mode; held Core runtime cannot include an Agent. Home startup, manual discovery, Starter and recovery require separately verified Home family, owner/pair and exact local gates. Web Runner retains its independent fixed-ticket/action and release route (Latest 0.7.15); no Home receiver, pairing or updater is introduced. The prior portable-path audit and these source/fixture results are not universal real-device acceptance. The new Starter's one-confirmation activation and auto-update still need separately verified paired acceptance.

## Shared profile / CS2 editor architecture (Managed Cafe and Web Runner)

`shared-features/ProfileEditorContractV1.json` is the language-neutral
contract for Cafe profile, graphics, CFG, history and Web Runner boundaries.
Both Edit Profile interfaces use the same authoritative Cafe backend
(`fabjoncela/cafelauncher-backend`), not separate Windows and web profile
stores. The backend keeps a single `profile_revisions` history per canonical
profile: each revision stores profile JSON, CS2 graphics JSON and CFG text
together. Both write routes use backend `validation.py` (`normalize_profile`,
`normalize_graphics`, `validate_cfg`) and reject stale expected revisions;
web saves additionally compare the base digest. An unchanged bundle does not
create another revision. A successful new revision is visible to both
interfaces on a fresh read; a local pending draft or a mirror is not a separate
authoritative backend or proof that a save happened.

- **Managed Cafe / Windows:** `Show-ProfileEditor` and
  `Get-CafeBackendSnapshot` read the existing `/v1/profiles`, `/v1/graphics`
  and CFG endpoints as one verified snapshot. Save & Sync uses
  `Sync-ProfileToBackend` with `PUT /v1/profiles/<profile>/sync`, the existing
  session-only backend sync bearer token, expected revision and validated
  profile/graphics/CFG bundle. Exact read-back is required before clearing a
  local queued edit. No web password or browser session is required by this
  existing Windows flow.
- **Web Runner dashboard:** the public HTTPS `/editor` uses separate
  `profile-password-v1` authentication, creating a short-lived cookie scoped
  to one canonical profile and credential generation. Its editor save route
  writes the same backend revision history, with revision/base-digest CAS,
  route-bound idempotent receipts, explicit Save, history restore as a draft,
  and opaque CFG (player saves must preserve the current CFG). Public reads
  remain read-only; ordinary Web Runner actions remain passwordless. Apply
  is separate from Save and requires a fresh scoped editor session, saved
  revision, explicit confirmation and matching editor/Runner origins. The
  Windows Runner's local execution and safety gates remain authoritative.

In both interfaces DisplayPolicy is canonical read-only `ApplyPreset`:
Windows and backend normalize every accepted preset to that value. Do not
offer PreserveCurrent as a persistable edit. Graphics RefreshPolicy and exact
settings remain editable.

The independently authorized private owner-only Profile Admin is separate
from the public editor and existing Home Remote controls. It may manage
profile-scoped resets and the privileged admin edit route under its own
private admission; no public admin endpoint is exposed. A short-lived,
one-use, profile-bound password reset grant may be redeemed through the
public HTTPS `/profile-reset` page at the configured origin. Passwords use
memory-hard salted verifiers; an atomic reset consumes its grant, advances
credential generation and invalidates previous sessions for that profile
only. FACEIT/Steam credentials, sync/publish tokens, local paths and arbitrary
commands never enter the public editor. Existing Home pairing, Controller,
Agent, Starter, action and legacy sync/publish authorities remain separate.

Deployment evidence: the public per-profile editor and private Profile Admin
were enabled and verified on December 27, 2026; the exact backend preview
revision `5365e4d` was independently observed deployed. Default-off remains
the safe configuration for a new installation; source availability is not
proof that a particular deployment is enabled. The public editor already
includes local-only browser crosshair share-code and viewmodel previews:
preview input is not sent, saved or applied. For extended crosshair/viewmodel
editing, reuse the existing Windows decoder/validation and shared browser
preview/parity contracts rather than create duplicate schemas or a separate
profile store; any future CFG edit/save/apply must retain its own authorization
and existing revision and execution guards. Browser preview does not prove
native game appearance or actual Windows apply; live owner save/Apply and
remaining feature parity are separate acceptance work.

See `shared-features/ProfileEditorPerProfileAuthPlan.md` for the original scope
and acceptance contract and the backend's `context.md` for its current route
and storage implementation. Ordinary profile features do not require Home
component updates or a new Web Runner trust/registration route.

## Managed graphics helper retention

The verified Core/Home launcher pins the graphics helper Git blob and the
immutable source commit containing that exact helper. Its per-user cache is
digest-scoped (`graphics-module-<Git blob SHA>.ps1`); the old shared public Web
Runner warmup cache can seed a scope only when its held bytes match the exact
pin. A retained runtime never fetches its helper from mutable main. A cold
scope uses the fixed immutable source, existing bounded HTTPS reader, exact
pin, syntax validation and atomic replacement. At managed action execution
the helper is read under a shared-read-only file lease and parsed from the
exact verified bytes, rather than executing a later pathname selection.
Current public Web Runner updater, legacy warmup path/literal and portable
action dispatch are not changed. Old immutable releases cannot retroactively
receive this correction; their old helper may still need the exact shared
cache. Native historical/current isolated fixture covers parallel scopes and
same-digest acquisition, offline rollback, owner mismatch, tamper refusal and
exact immutable repair without sending real commands or network requests.
The default-off, owner-only paired Core promotion requires an explicit canonical
approval row SHA-256 at dispatch, rechecked inside the genuine protected reviewer
job. Paired uploads target the exact newly created release ID with closed names,
no redirects, and incremental inventory checks; both tag sources and Latest
are rechecked. Separate operational authorization and protected admission remain
required; source tests alone do not enable the route.

**Installed-only Control Center proof candidate (source review):** Home27.1/Controller26.6 was independently observed after the approved runtime update. The separate fixed [installed-only native capture review](launcher/control-center/native/INSTALLED271-NATIVE-CAPTURE-REVIEW.md) uses the existing controller status proof route and does not open the lifetime handoff lock, change enrollment, or grant operations. Exact receipt versions may only populate a future separately attested installed-only display; live lease, health, Starter and controls remain Unknown/disabled. The operational preflight and existing deployed UI stay unchanged. No compiled native artifact or UI admission yet.

### Control Center installed-only compatibility checkpoint
The Home 27.4 / retained Controller 26.6 independently attested native status
returned generic HomeStatusUnavailable; the paired Agent itself remained Ready.
A distinct active-selection proof review now keeps that native result Unknown,
validates exact current owner/pair/route/sealed selection and retained immutable
runtime/Controller proof separately, and never grants live health or controls.
Qualify current and previous exact retained Controller artifacts against current
and previous immutable Home releases before claiming installed-version
compatibility. Ordinary runtime features must not require a Controller rebuild.
The earlier six-pair hosted matrix covered Home 27.1, 27.3 and 27.4.
The next matrix targets immutable Home 28.2 and its closest prior 27.4
against both retained Controllers; no repeated older-runtime pairs.
Hosted matrix proof/ABI/projection is not actual paired owner acceptance. See
launcher/control-center/native/INSTALLED-PROOF-BUILD-PLAN.md and the
[exact Home 27.4 owner admission review](launcher/control-center/native/INSTALLED274-OWNER-ADMISSION-REVIEW.md).
That review records the exact build-only candidate and its consumed, separately authorized one-time installed-only observation: Cafe/Agent 27.4 and retained Controller 26.6 verified, live health Unknown and controls disabled. It is not new invocation authority or production UI admission.
The installed-proof Windows source fixture compiles the actual native path
fence and checks that a held module rejects competing write/delete and ancestor
rename, then permits rename after release. It runs only in a disposable temp
tree; hosted CI still needs to run on the exact reviewed source.
Actual local Center admission and standalone uninstall remain separately gated.


### Core 28.2 manual hosted pilot review
The exact retained Core 28.2 runtime and setup from source b32b7c1b
and build run 52308715080 are independently verified build-only candidates.
The manual pilot accepts only the first genuine owner attempt, checks their
lightweight candidate tag and exact outer/inner hashes, and uses the
immutable Core 27.3 prior pair. The prior runtime annotation is pinned to
the exact one-hop commit and Setup uses the exact direct tag. Setup, Update
and Rollback receipts must agree; hosted evidence and protected promotion
remain separate. No routine release plan change, publication, or install
on an actual Cafe PC is implied.


The first genuine 28.2 manual pilot completed Setup and Update but its
Rollback fixture still expected the historical automatic reopen after a
child process was dispatched and failed its window-lock acquisition.
The retained immutable 27.3 entry deliberately forbids that reopen. The
corrected review requires the actual parent dispatch witness, preserved
previous selection and high-water floor, no automatic window reopen, and
a distinct new desktop lease and invocation that opens the exact prior
verified window without retrying the failed candidate. The existing
known-pre-dispatch fallback tests remain unchanged. New genuine hosted
acceptance is required; failing first-run evidence does not authorize
release publication.


The second hosted run 52313452614 reached the actual dispatched-failure
retention phase and exited its standard-user child successfully. The
supervisor still expected the historical receipt, and its bounded log
grammar rejected the new semicolon. The corrected closed receipt now
uses an allowed comma and the exact manual 28.2 supervisor branch;
the dedicated source fixture verifies Setup, Update, and both Rollback
receipt labels against the actual producers and log grammar. Neither
failed run constitutes publication authority.

### Core 28.3 splash exact retained manual review (source only)
The separately verified build-only Core 28.3 runtime and setup from splash
source `75374d24dc44967bd4273fb01dd5d3f04715636a`, run `52361556144`,
artifacts `18079315222` and `18077128536`, are pinned for a new exact manual
review. Both immutable Core 28.2 prior tags point directly to source
`b32b7c1bc2d9e2c480c648de003afd355829b31d`. The owner-only first attempt
and separate `Manual283Review` gate pin the actual artifacts, prior asset
inventory and genuine dispatched-failure/no-reopen/distinct-prior witness.
Historical 28.2 and ordinary proof-bound rollback remain separate. The new
manual receipt name is explicitly non-authorizing. Actual startup comparator
success is required before dispatch; actual standard-user Setup, Update and
Rollback and separate protected approval are required before publication.
The routine plan stays inactive and no Home/Runner or live pairing changes.
### Core 27.3 fixed repair companion attended smoke (review only)
The independently verified build-only Repair and Restore companions for the
exact original Core 26.10 enrollment remain separate from the published
runtime and setup. The owner-only first-attempt hosted smoke checks the exact
retained build 52188935182, both closed three-file companion artifacts and both
immutable Core release pairs. A separate disposable standard-user observer
verifies the CMD and embedded native helper proof, real default-No decline,
explicit Yes and Restore, unchanged retained runtime/shortcut, and the actual
existing shortcut window. Historical smoke routes stay unchanged. This is a
source review until the actual hosted run succeeds; it is not distribution,
owner PC installation, or publication authority.
Actual disposable run 52335311806 passed immutable artifact/setup proofs,
initial shortcut/window and exact No decline, then the immutable companion
returned RecoveryRequired after Yes; Restore was not attempted. Cause is
unresolved. The current operator's separate optional in-memory recovery
diagnostic reports a closed stage/category and all-three-locks held journal
presence and Old/New/Mixed/Unknown entry-closure observation only; it never
prints raw exceptions, paths, receipts, hashes or owner details and changes
no recovery authority or result. It does not apply to the retained companion
or admit a new release.
A separate fixed original26.10-to-current28.2 build-only source review
reuses the exact historical wrapper/native fence while pinning immutable
current setup/proofs and the reviewed diagnostic operator. It never reruns
the failed 27.3 companion. Actual independently attested candidate proof,
separate disposable attended acceptance, and protected distribution remain
required. See launcher/managed/CORE-28.2-REPAIR-HANDOFF.md.

Standalone Center removal review now qualifies real disposable COM launch
metadata under native held read and full ancestor leases, exact same-byte
replacement refusal at the read-to-delete gap, and one native original link
deletion while shared base/slot bytes remain unchanged. No live Installed
Apps registration or removal; the helper remains disarmed pending genuine
owner/selection authority and separately approved registration.
