# CafeLauncher repository instructions

Before making repository changes, read [`context.md`](./context.md) and inspect `git status --short --branch`, `git branch -vv`, and the relevant diff. `context.md` describes the current checkout's architecture and branch-aware rules; it does not claim that testing-branch changes are in production `main`.

When running or testing a development checkout, launch it with [`cafe-test.bat`](./cafe-test.bat), not `cafe.bat`. The test wrapper launches the `cafe.bat` beside it with update checks disabled. Use plain `cafe.bat` for the normal launcher behavior.

Preserve unrelated user files and edits. Do not use destructive Git cleanup/reset commands. The editable portable source is `launcher/portable-source/*.part`; `cafe.bat` is a tracked generated delivery artifact. Preserve exact CRLF and section order, do not edit generated `cafe.bat` directly, and run `py -B tools/cafe_portable_source.py generate` after source changes. When changing `graphics/ApplyGraphics.ps1`, update its pinned Git blob SHA in the owning source part and bump the sole canonical `CAFE_RELEASE` marker in `01-bootstrap.part`. After changing embedded shared features, run `py -B shared-features/pack_sources.py` to refresh canonical parts and regenerate.

Before commits, merges, or pushes, the configured `.githooks` refreshes/checks the generated release metadata in `context.md`. If a hook refreshes it, review and commit the context change, then retry. New clones should run `tools/Install-GitHooks.ps1`. CI also checks context freshness. On `main`, GitHub Actions automatically bumps `CAFE_RELEASE` when a `cafe.bat` change arrives without a version bump, then validates and commits the generated release metadata. The bot updates the canonical bootstrap marker and generated BAT together. Hooks and CI refuse working/staged source-artifact mismatch.

Do not push, merge, or change remote profile data unless the user requested it. Keep repository workflow rules here. Maintain documentation by topic, not by appending a new work-history paragraph to `context.md`:

- [Architecture](docs/CONTEXT-ARCHITECTURE.md): implementation, UI, persistence, component/mode ownership and safety contracts.
- [Release](docs/CONTEXT-RELEASE.md): dated build/publication/installation evidence, release routes and proof gates. Distinguish source review, disposable fixture, verified build, immutable publication, deployment and paired-PC acceptance.
- [Troubleshooting](docs/CONTEXT-TROUBLESHOOTING.md): diagnostics, verification procedures and failure evidence.
- [TODO](docs/CONTEXT-TODO.md): pending/deferred work, owner requests and parked plans.

Update the existing relevant section or dedicated component review, link it from the owning topic when needed, and avoid duplicating evidence across documents. Keep `context.md` as the short maintainer index, essential contracts, developer command reference and original heading compatibility pointers. Change it only for a new topic/link, essential contract or navigation change; preserve every existing heading anchor and the generated launcher-state block. Do not hand-edit generated metadata or imply a live release from source or fixture results.

Small files are not isolated components. Before editing, follow the [dependency-aware context map](context.md#maintainer-quick-index) and inspect the owning source, adjacent implementations/callers, shared contracts, generated outputs and relevant tests. For example, profile edits can affect graphics, backend schema/history and Web Runner parity; startup changes can affect the verified entry, payload parsing/attestation, packaging transforms and launch timing. Do not edit one section blindly or weaken a cross-mode contract. Read the related files rather than every file in the repo; regenerate and verify the complete portable artifact and embedded/mirrored source where required.

Before implementing a feature, check for existing shared logic, APIs and validation. Reuse them when appropriate instead of duplicating them. Keep platform-specific UI and security boundaries separate.

Whenever implementation changes architecture or component relationships, update the relevant linked context topic in the same change to describe the actual new contract and evidence level (not a plan as live). If the contract spans Cs-script and cafelauncher-backend, update the affected context in both repositories as coordinated review changes, even when only one repository needs runtime code changes.

Maintain the dependency map in the same change whenever a source/caller relationship, shared contract, packaging transform, generated artifact, relevant test or linked path is added, removed, renamed or changes ownership. Recheck the affected Markdown links and section anchors against the current checkout before committing, and revise the map and owning topic rather than leaving stale references.

For an independently attested, build-only Control Center native owner **read-only** `--verify-owner` preflight, do not create or require a disposable Windows VM, account, or paired fixture before an explicitly owner-authorized observation on the actual eligible paired PC. Follow the current [owner266 admission policy](launcher/control-center/native/OWNER266-NATIVE-PREFLIGHT-BUILD-REVIEW.md#read-only-owner-admission-policy): verify the exact host and proof independently, inspect the real owner/session and installed Home state, and fail closed on any mismatch or uncertainty. This exception does not admit an installer, activation, enrollment writer, or publication.

## Developer commands

Use the existing [developer command reference](context.md#developer-command-reference)
for exact component-specific build, tests, CI and release status commands.
Quick checks from the repository root (Windows PowerShell 5.1):

```powershell
.\dev.ps1 help
.\dev.ps1 check
.\dev.ps1 status
.\dev.ps1 test -Component Launcher
.\dev.ps1 build -Component Runner
.\dev.ps1 release
.\dev.ps1 dashboard -Online -Json  # read-only exact recent candidate/review/published metadata
```

Use the targeted existing test script for the changed component; build into
disposable output and keep it separate from installed/published files. Use
read-only GitHub CLI status commands with an existing authorized account.
Do not treat a local test, CI pass or scratch build as deployment or release
approval. Actual publication/install still follows the separate reviewed
workflow and owner/proof gates.

## Asynchronous graphics history UI

The profile editor's GitHub graphics-history request completes asynchronously. Do not let its `RunWorkerCompleted` callback depend on PowerShell local variables captured through nested event-handler closures. Put the profile, dialog, controls, and per-editor state in the worker's `RequestContext` before starting it, and have the callback read that context from its sender. Keep all result/error UI updates in `Set-CafeGraphicsHistoryUi`; an HTTP 404 for the history path means no prior versions are available, while other errors should remain visible and retryable. When changing this flow, run `tools/Test-GraphicsHistory.ps1`, `tools/Test-GraphicsHistoryAsync.ps1`, and `tools/Test-GraphicsHistoryUI.ps1`. See [`GRAPHICS_HISTORY_LOADING_DIAGNOSIS.md`](./GRAPHICS_HISTORY_LOADING_DIAGNOSIS.md) for the symptom, root cause, and request flow.
