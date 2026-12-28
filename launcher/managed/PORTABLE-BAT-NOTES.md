# Portable BAT implementation notes

These unchanged explanatory source comments were moved from the portable BAT to preserve the legacy updater's 1,000,000-byte limit. They document the same code, not new behavior.

- **Get-CafeInstalledRedirect:** A receipt is written exclusively by the existing verified setup/
- **Get-CafeInstalledRedirect:** maintenance transaction. Neither remote metadata nor the portable
- **Get-CafeInstalledRedirect:** updater can create a receipt. The path and options are never taken from it.
- **Get-CafeInstalledRedirect:** Match the same canonical protected Home boot binding used by
- **Get-CafeInstalledRedirect:** the controller. It independently checks pairing, launch mode,
- **Get-CafeInstalledRedirect:** active runtime proof, maintenance and desktop idle before UI.
- **Get-CafeInstalledRedirect:** The entry and receipt cannot be replaced while the launched route
- **Get-CafeInstalledRedirect:** is running. No command line, script or path is sourced from the receipt.
- **New-CafeSentryLogWorker:** Compile the transport only when Send Logs is pressed. The launcher does
- **New-CafeSentryLogWorker:** not load an SDK, open a connection, or run a Sentry worker at startup.
- **Apply-ProfileMouse:** Apply the requested acceleration to the active Windows session.
- **Apply-ProfileMouse:** SPI_SETMOUSE expects a pointer to three integers: threshold1, threshold2, acceleration.
- **Apply-ProfileMouse:** Apply pointer speed to the active Windows session.
- **Apply-ProfileMouse:** IMPORTANT: For SPI_SETMOUSESPEED, pvParam is the numeric value itself
- **Apply-ProfileMouse:** encoded as an IntPtr (1-20), NOT a pointer to a buffer.
- **Apply-ProfileMouse:** Ask Windows to reload the mouse settings. This notification is best-effort:
- **Apply-ProfileMouse:** failure here should not be confused with failure to write the registry.
- **Top-level launcher:** Windows display-mode API and NVIDIA NVAPI first-stage settings helper.
- **Top-level launcher:** Profile applies select the highest advertised refresh at the profile resolution;
- **Top-level launcher:** if that resolution is unavailable they keep the current resolution and maximize it.
- **Top-level launcher:** The display mode helper uses a byte-array placeholder for DEVMODE's 16-byte union,
- **Top-level launcher:** avoiding compiler/layout problems from the prior explicit union implementation.
- **Top-level launcher:** Set NVIDIA's driver-level Low Latency Mode for CS2 only. NVIDIA's DRS setter
- **Top-level launcher:** for this setting is unsupported by the public NVAPI SDK and currently needs
- **Top-level launcher:** an elevated process, so run a narrowly scoped helper and verify persisted
- **Top-level launcher:** values before reporting success. This does not change other game profiles.
- **Get-SteamLibraryRoots:** Cached roots are only hints: each is checked again and fresh registry/VDF
- **Get-SteamLibraryRoots:** data is still scanned so moved or newly added libraries are discovered.
- **Top-level launcher:** ==============================================================
- **Top-level launcher:** Automatic PC inventory; safe to run without administrator rights.
- **Top-level launcher:** ==============================================================
- **Top-level launcher:** ==============================================================
- **Top-level launcher:** Public GitHub updater: no token needed, never auto-runs new code.
- **Top-level launcher:** Compares local content to the main-branch Git blob SHA, verifies download.
- **Top-level launcher:** ==============================================================
- **Test-LauncherIsCurrent:** Chrome/Drive may preserve CRLF even when GitHub stores LF. Ignore just
- **Test-LauncherIsCurrent:** line-ending differences and an optional final newline for comparison.
- **Check-CafeLauncherUpdates:** The raw-content CDN can briefly lag behind the Contents API after a push.
- **Check-CafeLauncherUpdates:** Fall back only to the base64 payload from that same metadata response,
- **Check-CafeLauncherUpdates:** and enforce the exact same size and Git blob SHA before using it.
- **Check-CafeLauncherUpdates:** Verify that the embedded PowerShell can be PARSED before installing it.
- **Check-CafeLauncherUpdates:** In earlier releases, a correct GitHub hash was incorrectly treated as proof
- **Check-CafeLauncherUpdates:** that the replacement could launch. A hash does not verify syntax.
- **Check-CafeLauncherUpdates:** Raw GitHub .bat content can use LF-only line endings. cmd.exe on Windows
- **Check-CafeLauncherUpdates:** expects CRLF for reliable BAT interpretation. Verify original bytes above,
- **Check-CafeLauncherUpdates:** then normalize the verified payload BEFORE placing it on disk.
- **Check-CafeLauncherUpdates:** Stage beside the original and replace atomically when supported;
- **Check-CafeLauncherUpdates:** this avoids leaving a partially overwritten BAT after a crash.
- **Start-CafeLauncherUpdateCheckAsync:** Startup readiness ends once the background check has been dispatched;
- **Start-CafeLauncherUpdateCheckAsync:** the request remains visible as its own span in Startup & API Timings.
- **Start-CafeFaceitAntiCheatTile:** The direct Anti-Cheat continuation only recognizes an existing browser
- **Start-CafeFaceitAntiCheatTile:** session. With both permissions, use the existing origin-checked logFc
- **Start-CafeFaceitAntiCheatTile:** flow to sign in to the website first, then continue the expected account.
- **Top-level launcher:** ==============================================================
- **Top-level launcher:** PROFILE DEFAULTS - Edit in GUI, save locally or sync via backend
- **Top-level launcher:** Cloud profile settings: profiles/<ProfileName>.json (public read).
- **Top-level launcher:** CS2 .cfg files are stored with profile revisions in the backend; the public GitHub mirror exposes read-only copies.
- **Top-level launcher:** Local unsynced edits ALWAYS win over downloaded cloud settings.
- **Top-level launcher:** ==============================================================
- **Top-level launcher:** Public GitHub App client ID used only by the optional device sign-in flow.
- **Top-level launcher:** The corresponding app must enable device flow and repo Contents read/write.
- **Get-CafeSteamSubscribedWorkshopIDs:** Steam tracks an initialized game's lifetime against its owning process. Keep
- **Get-CafeSteamSubscribedWorkshopIDs:** Steamworks out of CafeLauncher's long-lived UI process so Steam sees CS2 exit
- **Get-CafeSteamSubscribedWorkshopIDs:** as soon as this short-lived subscription reader shuts down.
- **Get-CafeSteamSubscribedWorkshopIDs:** Drain both redirected pipes while the child is running. Waiting first can
- **Get-CafeSteamSubscribedWorkshopIDs:** fill a pipe for accounts with large Workshop lists and deadlock the reader.
- **Get-CafeSteamSubscribedWorkshopIDs:** Windows PowerShell 5.1 captures a JSON array as one nested Object[]
- **Get-CafeSteamSubscribedWorkshopIDs:** pipeline value here, so validating each item sees the whole array.
- **Get-CafeSteamSubscribedWorkshopIDs:** Parse the helper's strict JSON array format directly instead.
- **ConvertFrom-CafeWorkshopPublishedDetails:** GetPublishedFileDetails does not include consumer_appid in its public
- **ConvertFrom-CafeWorkshopPublishedDetails:** response. Only accept requested IDs, which come from CS2's local 730 folder.
- **Remove-CafeWorkshopManifestEntries:** Tokenize with source offsets so only the selected object blocks are removed;
- **Remove-CafeWorkshopManifestEntries:** preserve every other Steam-owned value, comment, and formatting byte.
- **ConvertFrom-CafeCS2CrosshairShareCode:** Share-code layouts documented by akiver/csgo-sharecode (MIT):
- **ConvertFrom-CafeCS2CrosshairShareCode:** https://github.com/akiver/csgo-sharecode/blob/main/doc/code_layout.md
- **ConvertFrom-CafeCS2CrosshairShareCode:** This PowerShell implementation is kept local so CafeLauncher needs no Node.js runtime.
- **New-CafeCS2StaticQuadrantRaster:** Geometry follows the CS2 client port in setposgg/cs2-crosshair. Pixel
- **New-CafeCS2StaticQuadrantRaster:** coverage and linear-light compositing follow the public crosshair.club
- **New-CafeCS2StaticQuadrantRaster:** reconstruction of csgo_crosshair.vfx; no external renderer is loaded.
- **Set-CafeCapturedBindsInCfg:** Empty actions are explicit CS2 unbinds or reviewed cleanup rows. The key is
- **Set-CafeCapturedBindsInCfg:** validated above and the exact CFG diff remains subject to user confirmation.
- **Set-CafeCapturedConvarsInCfg:** Remove retired settings only when Capture CS2 supplied their current
- **Set-CafeCapturedConvarsInCfg:** replacement/current control, so a partial or stale capture cannot erase
- **Set-CafeCapturedConvarsInCfg:** profile values that were not captured this time.
- **Get-GitHubJsonFromContentsApi:** The raw-content CDN served old profile data even with a unique query.
- **Get-GitHubJsonFromContentsApi:** Read mutable profile/graphics JSON through the API; callers keep their
- **Get-GitHubJsonFromContentsApi:** local copy if this request fails rather than falling back to raw CDN.
- **Refresh-ProfileFromGitHub:** Every refresh checks the latest commit touching the profile, even on
- **Refresh-ProfileFromGitHub:** a fresh install with no local verification metadata. Load by immutable
- **Refresh-ProfileFromGitHub:** commit SHA so a stale mutable branch response cannot win over GitHub.
- **Sync-ProfileToGitHub:** A successful PUT response confirms a commit, but read the committed
- **Sync-ProfileToGitHub:** files back before declaring sync complete or allowing local edits to
- **Sync-ProfileToGitHub:** lose their pending state. Use authenticated, no-cache Contents API reads.
- **Top-level launcher:** A closed dropdown must never steal mouse-wheel scrolling from the editor tab.
- **Top-level launcher:** Implement this in WinForms rather than relying on PowerShell MouseWheel handlers:
- **Top-level launcher:** by the time those handlers run, ComboBox may already have changed selection.
- **Show-ProfileEditor:** GetNewClosure() creates a dynamic module scope, so capture references to the
- **Show-ProfileEditor:** launcher's shared state dictionaries before wiring click handlers.
- **Show-ProfileEditor:** A docked layout and per-field cells prevent labels from painting over
- **Show-ProfileEditor:** neighboring numeric boxes at 100%, 125% and 150% Windows display scaling.
- **Show-ProfileEditor:** GetNewClosure() gives the event handler its own script scope. Capture
- **Show-ProfileEditor:** these configuration values before registering it so $script: does not
- **Show-ProfileEditor:** resolve to the closure module and produce an empty GitHub URL.
- **Show-ProfileEditor:** Editor open already refreshed this profile and its graphics preset; the
- **Show-ProfileEditor:** local snapshot is updated by Save/Sync handlers. Avoid a duplicate fetch
- **Show-ProfileEditor:** merely because the editor closed.
- **Start-LogihubDownloadWorker:** EncodedCommand with positional parameters does not reliably bind flags after
- **Start-LogihubDownloadWorker:** the encoded script; instead pass required data as environment-safe literals
- **Start-LogihubDownloadWorker:** embedded before encoding (validated, generated local paths).
- **Request-LogitechLiveDPI:** A cached upstream/older executable must never run; download the pinned fork
- **Request-LogitechLiveDPI:** automatically, keeping the last requested DPI until the download is verified.
- **Top-level launcher:** Better-logihub exposes machine-readable device records with explicit indexes.
- **Top-level launcher:** Only the original PRO X SUPERLIGHT and PRO X SUPERLIGHT 2 are supported here.
- **Invoke-GamingProfile:** ScalingMode is also stored in profiles/<Profile>.json for
- **Invoke-GamingProfile:** compatibility, but graphics/<Profile>.json is authoritative.
- **Invoke-GamingProfile:** Refresh and validate it before any profile action so Apply
- **Invoke-GamingProfile:** Profile and Apply Graphics cannot choose different scaling.
- **Invoke-GamingProfile:** Profile launch never starts G HUB, which can overwrite the requested mouse DPI.
- **Invoke-GamingProfile:** Web mode prepares the pinned helper in the background while profile settings run,
- **Invoke-GamingProfile:** then waits for verification before applying DPI and reporting the action result.
- **Invoke-GamingProfile:** Neither entry point writes onboard memory here.
- **Top-level launcher:** Reset the profile-managed bind, radar, sensitivity, FPS, and visibility defaults captured after CS2's in-game Reset to Default.
- **Top-level launcher:** Crosshair commands are omitted so the selected profile CFG remains the authority for crosshair settings.
- **Top-level launcher:** Play + Exec runs the reset baseline first, then the selected current profile
- **Top-level launcher:** CFG. It never changes Steam's persistent launch options or restarts Steam.
- **Reset-CafeWebPendingEditsAfterRunnerUpdate:** Only discard after the current primary-backend bundle has been fetched,
- **Reset-CafeWebPendingEditsAfterRunnerUpdate:** validated as one revision for every pending profile. If any read fails,
- **Reset-CafeWebPendingEditsAfterRunnerUpdate:** keep the local draft and stop the action.
- **Invoke-CafeWebPlayExec:** Resolve the latest published revision once, then fetch the complete
- **Invoke-CafeWebPlayExec:** immutable bundle for that revision instead of composing three latest reads.
- **Top-level launcher:** Independent CS2 graphics module; loaded ONLY when Apply Graphics is clicked.
- **Top-level launcher:** Strict hash pin prevents executing unreviewed modified remote module code.
- **Open-CafeHomeRemoteSettings:** The launcher already runs in STA. Show the pairing dialog on its UI thread,
- **Open-CafeHomeRemoteSettings:** not in a hidden PowerShell process whose first window is suppressed.

## Additional portable comments retained outside the one-megabyte BAT

- An ordinary BAT update grants no first-enrollment authority. Only a
- pre-existing, current-user protected entry binding may redirect the desktop.
- Do not open the portable GUI during an interrupted/active handoff, even
- if the committed receipt has not yet been recovered.
- Launch the held managed entry, not a mutable .lnk, not a path selected
- by the phone, and not the old portable payload.
- A binding was present but unreadable/mismatched: never open an
- unverified portable fallback on a managed account.
- Windows API for mouse settings
- Traditional desktop installation
- Microsoft Store / packaged app
- Last fallback
- Do not probe disconnected mapped/network drives during startup.
- New format: "path" "D:\\SteamLibrary". Old: "1" "D:\\SteamLibrary".
- Local Home Remote worker; separate from the existing cafe web protocol.
- Home Remote returns only Steam presence, not the full web inventory.
- Profile Apply installs its CFG without editing any Steam launch options.
- ActiveUser can remain cached in the registry after Steam exits.
- Backward-compatible entry point.
- Modern CafeLauncher dashboard. Profile actions remain separate and independently callable.
- Editable DPI input replaces the fixed-800 live button in tile 18.
- New-Tile "Set DPI 800 (Onboard)" 19 { Invoke-LogitechDpiButton -Onboard } # disabled until hardware tested
- PC detection remains available on demand through the existing Detect PC tool.

Managed mode is fixed by the approved installation. A rejected mode dropdown change restores its saved selection; Home-only controls and the Home settings entry do not fall back to the legacy package from Core. Local CFG fallback checks the existing per-user cfg-cache and already supported explicit/local sources. Do not put files in immutable managed release slots or scan Downloads for old BATs or CFGs.

## Dashboard FC icon byte budget (unchanged moved comments)

The following comments moved from `04-steam-cfg-home-safety.part` to preserve the exact portable byte cap. Executable tokens in that section are unchanged.

```powershell
        # Deduplicate only this fresh scan; no negative path result is retained.
    # Exact normalized spelling for negative probes (case-sensitive directories
    # can exist); positive root selection keeps its existing case-insensitive policy.
    # Only probe normal fixed-drive Steam executables in the long-running
    # runspace. Leave unusual installs to the existing timeout-bounded worker.
        # Check ancestors from the root before touching the target; a junction
        # can lead to a slow or unavailable volume despite a fixed drive letter.
    # Prefer the client whose ActiveProcess registry value supplied the user ID.
    # This avoids pairing an active account with another stale Steam install.
```
