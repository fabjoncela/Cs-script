# CafeLauncher context: Troubleshooting and verification

Back to [maintainer context](../context.md). These implementation notes were moved without dropping historical information. Verify current checkout, origin/main, and live evidence before treating a historical checkpoint as current. Code paths and test commands are relative to the repository root unless specified.

## Verification

**Home Agent Open Cafe tray startup:** actual paired Home 28.2 and 28.4 tray requests received the verified launch witness and logged local settings loaded, but never reached dashboard ready. The ordinary native desktop entry did reach dashboard ready. An exact copied 28.4 source WinPS 5.1 STA disposable construction fixture reproduced the nested invocation failure: the `Update-CafeDashboardRoundedRegion` WinForms `GetNewClosure` event could not find its function when the payload ran in a child call scope. Source review changes only that verified disposable child to dot-source its held payload in its process script scope; the existing proof, handshake, owner/desktop/CS2 checks and no-replay contract remain. Dedicated held lease names are refused in the payload before launch witness and both exact held handles survive through child exit. `home-remote/managed/Test-CafeHomeTrayDashboardScope.ps1` exercises the actual hidden dashboard construction (historical nested refusal, normal Desktop and corrected tray success); `Test-CafeManagedAgentHandshake.ps1` exercises the genuine disposable child handoff, real WinForms closure, held Settings scope and reserved-variable refusal. Source/fixture evidence only; actual public Home runtime and paired tray acceptance remain separate.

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

### Home Remote reliability and rollout checks

This describes the checked-out code, not the version currently installed on the paired PC. The update handoff, result reporting, and launcher were validated with offline Windows PowerShell 5.1 fixtures. The normal Home Agent add-on verifies and stages a startup candidate separately from the existing task and package. An idle handoff preserves the prior verified fallback and existing pairing. The signed managed launch and updater are not enabled by this work.

A compatible ProDesk uses the existing v2 poll to receive a fixed Play blocker and to offer optional action timing. The Home Agent measures elapsed preflight and worker time locally, rather than comparing a PC clock to the server clock. An active Do All may negotiate fixed terminal reason codes and a compact record of which of Profile, Graphics, and Play + Exec were confirmed complete. An unconfirmed step is not proof of no change. The agent never sends account data, paths or raw worker output; legacy dashboards keep their original result format.

If the result post fails transiently, the agent makes bounded retries of that same result for that same job, not a new action. Authentication/invalid or expired claims are not transient. Backend verification and live latency comparison are separate; test a disposable-account sign-out/sign-in before releasing the Windows update handoff. See the [ProDesk reliability plan](https://github.com/fabjoncela/cafelauncher-backend/blob/main/context.md#home-remote-reliability-plan).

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

### Cafe window startup and deferred profile refresh

Managed Core/Home loading art is inserted only into the exact attested runtime package (`CafeManagedFcSplash.cs`), not the raw portable BAT or the stable verified entry/controller. After the existing mandatory proof/payload parse and existing single startup C# compilation, a guarded interactive managed launch may dispatch a tiny rounded translucent native FC ring. It uses a private background thread with nonactivating disabled owned HWND, no taskbar/main-window identity, no new compiler/process, no UI reentrancy or main-thread wait. A short worker-only suppression interval avoids flashing on fast launches; the original actual main Paint or close cancels it, failures/watchdog dispose it, and the existing inline footer remains the fallback. Headless/action/test/high-contrast routes skip it. Exact independent package reversal rejects altered or duplicated insertion. Native private-desktop tests exercise actual WM_PAINT, hidden owner, exact ownerless main modal Paint and cleanup; they do not establish visible physical desktop startup or installed readiness. A genuine disposable hosted startup comparator is required before publishing the candidate; do not use local fixture timings as end-to-end launch timings.

**Core 28.3 splash startup comparison (review only):** exact immutable Core 28.2 baseline and independent owner attempt-1 build 52361556144 (source 75374d24) use the existing hosted standard-user matched startup workflow, separate default-off splash mode. Each version opens its actual verified shortcut once immediately after fresh profile setup, then twice more; receipt binds exact candidate and baseline bytes and fresh Backend stage evidence. First opening is fresh-account, not reboot/OS-cache cold; baseline then candidate share one hosted host. Internal Paint and external click-to-visible/settled clocks remain distinct. No timing success, release or deployment is implied by source tests. Hosted attempt 52364579884 correctly admitted exact artifacts but failed before setup at the standard-user identity phase; the old phase did not distinguish a real token/profile failure from a new redundant child requirement for supervisor-only GitHub owner/attempt environment that the fresh Windows profile process is deliberately not given. The scope correction retains the unchanged hosted supervisor owner/attempt gate and real child non-admin SID, session, clean-profile, exact role/source/scenario and proof checks; the child does not import GitHub variables or tokens. Source fixtures are not a successful retrial. Corrected actual run 52366727940 passed genuine 28.2 setup and three fresh Backend samples (external first visible 4627/3963/4039 ms, settled 6678/6941/5803 ms, internal uiPaint 1569/1389/1374 ms). Candidate 28.3 setup proof and shortcut creation passed, but its first exact managed window was not observed within 30 s; no candidate timing or receipt. Root cause is unknown, and release remains blocked. A separate exact 28.4 inline-splash lane reuses the same baseline/harness without changing 28.3 pins; pinned to independently verified owner build 52369275326, exact merged source b06dada5, separate retained runtime and setup archives/proof. No 28.4 timing or publication is inferred from source/build evidence. Future missing-main diagnostics report only fixed process/window categories, never caption, path, PID, or acceptance.


The desktop entry must verify the selected runtime, hold its protected desktop lease and validate its PowerShell payload before execution. Do not move proof or route verification behind the visible window. The controller now reuses the already read verified BAT text rather than parsing the same payload twice; it records bounded local startup stages without credentials or profile contents.

The first FabMode profile refresh is read-only network work dispatched after the window becomes visible. Its isolated worker receives only the profile identity/configuration needed for the fixed backend/mirror endpoints and returns a verified snapshot, never writes local profile settings or opens approval dialogs. The UI thread verifies source and revision again and applies only when the selected profile, pending edits, cache timestamp and request state remain unchanged. A new action, local edit, profile change or stale revision discards the delayed result; ordinary actions still obtain their own fresh verified data. Preserve the offline cached profile and normal revision-rollback confirmation. Native PowerShell 5.1 fixtures simulate delayed backend reads, mirror fallback, stale data, edits and external cache changes. This is reviewed source behavior, not yet a measured production launch or published release.

### Runner exact hosted provider-read diagnostic (review only)

The exact owner continuation dispatcher 52417855621 failed with the closed
`provider-read` category before reaching its sole dispatch call. Actual
provider readback found no new child, exact original-source tag, the preserved
pristine draft 501645908 (zero assets), and immutable .17 Latest. Both enable
flags are disarmed. Owner-local independent provider reads passed, but that
credential context does not reproduce the hosted Actions token.

The separate [manual diagnostic workflow](../.github/workflows/web-runner-provider-read-diagnostic.yml)
uses the same hosted contents-read/actions-write permission shape solely to
observe identical fixed GET paths with the job's ordinary token; it has no
publisher/approval/release mutation path or protected secret. It requires
exact owner/main/first-attempt identity, current source input and a fixed
confirmation. The [diagnostic script](../tools/cafe_runner_dispatch_read_diagnostic.py)
reports only closed HTTP status/JSON root labels and exact fixed masked-log
pin status, never raw bodies, logs, credentials or redirects. The original
failed source is pinned for historical compare/content reads. Local fixtures
do not establish hosted visibility; one separately reviewed actual run is
required. This is diagnosis, not authorization to replay any prior dispatch.

Actual hosted diagnostic [52537793595](https://github.com/fabjoncela/Cs-script/actions/runs/52537793595),
job 162547449039 at exact source be92421fbe07a6f3b8d875224a6dd088a0454995,
owner-dispatched attempt 1 completed successfully: all 33 other fixed JSON
GETs returned HTTP 200 with expected root, all three masked historical
logs matched their byte pins, and only the fixed authenticated numeric
draft GET returned HTTP 403. Owner readback independently found original
draft 501645908 still pristine and .17 immutable Latest. The old dispatcher
recognized 404 but not 403; its failure was before its sole POST.

The source-only correction classifies only this exact authenticated GET
403 as a distinct visibility-unavailable sentinel, never absence or draft
admission. A contradictory visible inventory, any wrong/nonempty draft,
other path or status, unknown run history, or altered proof still refuses.
The exact one-shot fourth-request input is
`continuation_failed_publish_run=52413818344` together with
`draft_read_failed_run=52417855621`. It independently checks the exact
third failed dispatcher/job/source/steps and masked log byte pin; a new
attempt requires exactly the three known historical owner runs, one current
genuine owner run, and exactly the original failed child. No generic
retry lane is introduced. The unchanged protected publisher repeats the
complete exact pristine draft/inventory read with its separately authorized
contents-write token before any upload, requires independent retained proof
and fresh genuine reviewer at each mutation, and never creates another
tag/draft. No release flags, secrets or assets were changed by this review.

Before requesting any new protected publication, the separate owner
[preflight workflow](../.github/workflows/web-runner-draft-visibility-preflight.yml)
must execute the historical dispatcher guard functions at current source
with the original same job-token permissions and a closed GET-only
adapter. It reads the exact three historical owner requests and original
failed child, including the third job/log pin. It prints only closed
target inventory and numeric-draft visibility labels. It never invents
a current dispatcher run, calls dispatch(), accepts a POST, receives a
release flag or protected secret, or substitutes its result for publisher
authority. A passing preflight remains read-only and cannot authorize
a new owner request or protected review.

Actual protected publication [52540137651](https://github.com/fabjoncela/Cs-script/actions/runs/52540137651)
succeeded after genuine owner review; original numeric 501645908 is public
immutable Latest 0.7.18. Independent anonymous reads of all versioned
and Latest assets and all three original strict attestations matched;
prior .17 remained immutable. The actual separate disposable acceptance
[52541060622](https://github.com/fabjoncela/Cs-script/actions/runs/52541060622)
job 162558697195 verified exact published and retained proof, completed
the normal .17 -> .18 warmup/update and repaired the missing check key
in both views. The next fixture mutation failed before testing the
tampered prior-image behavior because PowerShell Registry provider
Get-Item supplied a read-only handle (line 258 in the exact original
source). This is not a Runner refusal and later scenarios are untested.
The fixture-only correction explicitly opens the exact disposable HKCU
check key writable in Registry64, compares prior string or absent
metadata, sets only the two fixed values and reads them back. Native
scratch test reproduces the actual read-only error, exercises the new
helper against a unique non-protocol HKCU fixture, proves wrong prior
and occupied metadata refusal, and verifies cleanup. No ACL change,
production binary, real Runner registry key, live PC or backend change.
A separate new owner acceptance must retain the same immutable receipts
and full test sequence; never rerun the failed job or infer full
acceptance from earlier partial PASS observations.

The unrelated readiness PR CI run 52541807477 failed because the historic
real .16 -> .17 updater fixture required .17 to remain Latest after the
approved immutable .18 publication. Its corrected test verifies historical
immutable .17 independently, then admits only the currently exact reviewed
.17 or .18 Latest identity, immutable metadata, canonical executable
asset ID, size, digest and manifest. It exercises the actual .16 updater
to this exact destination, with the existing both-view, missing-key and
foreign-route checks. Latest must still match before and after the run.
Unknown versions and mismatches fail closed. This is not a substitute
for the separate .17 -> .18 protected publication acceptance.
