# CafeLauncher context: Deferred work and compatibility follow-ups

Back to [maintainer context](../context.md). These implementation notes were moved without dropping historical information. Verify current checkout, origin/main, and live evidence before treating a historical checkpoint as current. Code paths and test commands are relative to the repository root unless specified.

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

## Compatibility update watch

`.github/workflows/cs2-update-watch.yml` runs the standalone Python watch on a GitHub-hosted runner at 07:17, 15:17, and 23:17 Europe/Tirane. It continues to check Valve's release-note feed and Steam announcement RSS for launcher dependencies. It also checks NVIDIA's GeForce RSS and detail pages for driver releases, NVIDIA's official NVAPI SDK commit stream, and NVIDIA Profile Inspector releases. NVIDIA findings are filtered to driver-profile/DRS settings, display modes and scaling, vibrance/hue, Low Latency, PhysX, G-SYNC, and profile-setting metadata. General GeForce articles do not alert unless they mention a relevant setting and behavior change. Only qualifying changes produce email. It uses the same SMTP secrets, `CS2_WATCH_ENABLED` variable, and `cs2-watch-state` branch as the Valve watch; no additional GitHub configuration is required. The watch does not run on cafe PCs or use an AI API.

Setup on the default branch:

1. In **Settings > Secrets and variables > Actions**, set `SMTP_HOST`, `SMTP_PORT` (465 for TLS or 587 for STARTTLS), `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM` and `SMTP_TO` as repository secrets. Use SMTP credentials supported by the email provider.
2. In **Actions > CafeLauncher compatibility update watch**, run `dry-run` to preview findings, then `test-email` to verify delivery. Neither mode updates alert history.
3. Set the Actions variable `CS2_WATCH_ENABLED` to `true`. Run `live` manually or wait for the next scheduled check. The workflow uses its built-in token to create and update the `cs2-watch-state` branch through Git. That branch contains only a timestamp and announcement fingerprints. If branch rules apply, permit the workflow to write to this branch.
4. Run the live check again to verify that previously emailed changes stay quiet. If switching from the ChatGPT watch, pause it once GitHub delivery is verified.

The initial alert window is 24 hours. Subsequent checks resume from the last successful check and revisit at least two weeks of notes for edits. A fetch or SMTP failure keeps the previous window available for retry. Runs are serialized. If SMTP accepts an email and Git then fails to persist its receipt, retrying can send that email again. Rules may miss changes that Valve describes without naming an affected setting or behavior.

Run the focused tests with `python3 -B -m unittest discover -s scripts -p 'test_cs2_update_watch.py'`.

### Deferred TODO #19-25: Control Center reliability, diagnostics and UX

Queue after #18 (private Home Remote mini Control Center). Plan only; do not start now. Reuse the existing verified companion selection, protected local lifecycle, release proof, idle/CS2/job/desktop gates and rollback instead of another updater or permanent service.

- **#19 - Independently verified companion auto-update:** check on suitable existing local launch/idle entry points, stage only exact reviewed immutable companion releases, verify provenance and bytes, leave the previous verified shortcut/slot usable, preserve current-user binding authority, and confirm successful launch/health before committing the selection; rollback on failure without silent rebind or uncertain repeat. No new service, scheduled task or network polling loop.
- **#20 - Accurate versions, health and update status:** the current technical grid shows Managed Cafe/Controller Version Unknown, Running Not verified and Update Not checked even on the verified healthy `.17` PC. Use the existing trusted installed runtime selection/manifest, controller proof and current exact route/process/Agent fresh check-in witnesses to report installed semantic versions and actual health/running state, separately from latest compatible verified release/update availability. Reuse bounded discovery and existing quota/backoff; never infer from filenames, GitHub Latest, registration presence or stale status. Missing or legacy-only Starter is not an active managed Starter; show unknown/unavailable when its exact ownership and health cannot be proven. Keep private-dashboard scope separate from Windows local controls.
- **#21 - One-click safe repair:** invoke only existing independently verified recovery entry points with current-owner/local confirmation and retained rollback; unavailable when exact repair authority or proof is missing. Never force-stop, delete generic folders, disable startup or change pairing as a repair shortcut.
- **#22 - Local activity/errors:** add a small bounded redacted history showing component, verified build, named action, safe stage, timestamp and requested/deferred/confirmed outcome; no raw logs, credentials, tokens, task arguments, pairing or network/account details.
- **#23 - Simpler local Control Center UX:** redesign the technical grid into component cards or similarly clear grouped status and version indicators. Put everyday actions (Open Cafe, agent status/Start/Pause/Resume, Check updates, Refresh) where they are easy to find. Tuck away advanced maintenance/Startup/repair and other sensitive controls in a clearly labeled local advanced section; retain exact authority, existing confirmations, disabled/unavailable explanations and safe progress/errors. Do not duplicate existing updater/repair implementations or expose new remote permissions. Check normal Core and Managed Home layouts separately and test accessibility, small-window/DPI behavior and action availability.

- **#24 - Legacy Home Starter migration safeguard:** detect an obsolete/historical pilot helper (including old-pair scope or no fresh verified running state) and show Migration needed, not Active. Normal Home Agent updates intentionally do not overwrite this separately enrolled helper. Offer only explicitly owner-approved local migration through existing verified Starter retirement/enrollment and update authority: authenticate exact historical ownership, durably record Off/tombstone and required retirement acknowledgment, preserve current Home Agent pair, ordinary sign-in task and proof history, recover interrupted/uncertain cleanup, then require a separate verified current-pair enrollment and normal automatic updates. Do not silently re-enroll, repin old consent, unpair or claim success from file presence; refuse when ownership or acknowledgement is uncertain.

- **Starter/Controller stable identity (owner-requested design):** follow the [staged compatibility and authenticated rebind plan](../home-remote/managed/STARTER-CONTROLLER-STABLE-IDENTITY-PLAN.md). Start with isolated pure compatibility policy only; preserve the current protected-state guard until actual authenticated migration, rollback and separate acceptance pass.
- **Starter V2 fresh install (owner-requested design only):** [fresh-install architecture](../home-remote/managed/STARTER-V2-FRESH-INSTALL-PLAN.md) applies only to a genuinely fresh unpaired Windows installation or disposable new account without prior or unknown Cafe enrollment. Plan minimal Starter, independent signed/attested component releases, compatible protocol and rollback, one update experience, native lifecycle scope and redacted diagnostics. Existing Controller/Starter migration remains separate and is not authorized by this work.

- **#25 - Final cross-mode compatibility audit (last):** audit every new feature and option after the preceding queue is complete. Compare Home Mode, regular Internet Cafe/Core and portable Cafe against the separate public Web Runner. Verify option visibility and permissions, non-admin install/update/rollback, old portable redirect only for an already verified enrolled copy, local Control Center actions and their fail-closed unavailable states, and Home-only pairing/private commands/Agent/Controller/Starter never on regular cafe PCs. Keep the public Web Runner release, protocol and local-runner behavior unchanged. Exercise representative disposable standard-user Windows first, then explicitly approved paired-PC tests where safe (no live match, destructive test or broad rollout by inference); document verified behavior and remaining limits by mode.

Test interrupted update/repair/migration, stale/missing inventory, failed launch/rollback, lost retirement acknowledgment, log bounds/redaction and UI behavior using disposable fixtures before any approved paired acceptance.

### TODO #26-32: shared Cafe / Web Runner feature parity and separate Home Starter setup

Owner-requested queue, in the exact order below. The audit and isolated source contracts #26–27 are reviewed/merged; actual browser editor/save/CS2 Settings, expanded action/parity acceptance and Home Starter completion remain unfinished. See the [current checkpoint and active unfinished queue](VERIFIED-RELEASE-STATUS-2026-12-26.md#later-december-26-checkpoint-and-active-unfinished-queue) for verified status. Reuse the existing verified feature owners, public profile/API and fixed Windows action routes rather than duplicate logic or introduce a new updater. Do not duplicate the separate component-decoupling architecture assignment already handed to Codex.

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

## Parked C# migration plans (owner-deferred)

**Parked - Faster Cafe startup and verification in C# (owner request; deferred plan, not active queue):** after measuring the actual critical path, move suitable deterministic startup/verification work into precompiled, independently verified native C# using the existing managed entry/host boundary. Keep all mandatory proof, held-file, revision, pairing, rollback and permission gates before executing a candidate; no trust-cache bypass or stale data. Preserve Portable/Core/Home/Web Runner separation and Windows PowerShell fallback. See the phased [C# startup and verification migration TODO](CSHARP-MIGRATION.md#queued-todo-faster-startup-and-verification-in-c). No implementation, release or installation is included in this note.

**Parked - Do All/action orchestration in C# (owner request; deferred plan, not active queue):** after the current reliability and startup work, migrate suitable deterministic action sequencing, state/result handling and cancellation to the shared typed C# layer one step at a time. Reuse the existing Managed Cafe and Web Runner action contracts and verified Windows PowerShell adapters/fallback; preserve action order, explicit user consent, fresh profile/revision, Steam/FACEIT/CS2 and mode/permission checks, bounded outcomes, partial/unknown/error reporting, and no replay on uncertain effects. Measure before/after, exercise native/PowerShell same-input parity and actual entry-point failures before any separate approved rollout. No action or UI rewrite now.

**Parked - PC Diagnostics/discovery logic in C# (owner request; deferred plan, not active queue):** continue from the existing Steam-library discovery and CS2 target validation, migrating deterministic discovery/normalization and bounded result reporting where measured useful. Preserve fresh on-demand enumeration and revalidation, exact Steam/CS2 identity, current fallback ordering, no persistent stale or negative-result cache, no new permissions, and the verified PowerShell fallback. Compare native and PowerShell results on identical disposable inputs (missing, ambiguous, invalid, and changed paths), measure cold/warm scan cost, and qualify actual supported mode entry points before a separate approved rollout. No implementation or live hardware/game action is authorized by this parked note.
