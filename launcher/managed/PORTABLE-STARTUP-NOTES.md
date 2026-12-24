# Additional portable BAT implementation notes

Exact implementation comments relocated from the portable BAT to preserve the legacy metadata size limit. No executable token changed.

- **Save-ProfileSettings**: Build a full independent snapshot before writing to disk. Do NOT index
- **Save-ProfileSettings**: $settings[$name] immediately after assignment: in some Windows PowerShell
- **Save-ProfileSettings**: hosts a missing/empty pipeline output caused a null-array exception here.
- **Open-CafeHomeRemoteSettings**: Stage at the pinned version path. A sign-in task may still
- **Open-CafeHomeRemoteSettings**: need the old flat file, or an earlier versioned package.
- **New-CafeCS2StaticQuadrantRaster**: The game's shader attenuates the outline before combining
- **New-CafeCS2StaticQuadrantRaster**: it with the fill, then applies the fill's opacity again.
- **Top-level launcher**: The portable web runner sets these values only for a verified, claimed
- **Top-level launcher**: Detect PC request. This branch exits before the Windows dashboard is built.
- **Top-level launcher**: Capture the version represented by this process at startup. The BAT on disk
- **Top-level launcher**: can be replaced while its already-open PowerShell UI is still running.
- **Start-LogihubDownloadWorker**: Separate PowerShell process: no GUI-thread network I/O. Only this
- **Start-LogihubDownloadWorker**: known embedded script runs, and only the SHA-verified binary is cached.
- **Sync-ProfileToGitHub**: The profile CFG is the canonical sensitivity source. Read it on every
- **Sync-ProfileToGitHub**: sync so even unrelated profile edits cannot publish an invalid CFG.
- **Open-CafeHomeRemoteSettings**: Managed Home already holds the attested runtime. Its Settings must
- **Open-CafeHomeRemoteSettings**: use that exact add-on, not stage a second portable HomeRemote package.
- **Get-CafeCfgFileSha256**: Hidden Windows PowerShell workers do not always have Get-FileHash
- **Get-CafeCfgFileSha256**: available. Use the same SHA-256 directly without module auto-loading.
- **New-Tile**: Track pointer position over the entire row, including its child buttons.
- **New-Tile**: Avoid a white hover border against the dark dashboard.
- **Top-level launcher**: Keep recent entries from the previous launch so failed automatic restarts
- **Top-level launcher**: remain visible after the user opens CafeLauncher manually.
- **Wait-CafeDoAllSteamSession**: A private Do All opt-in does not silently grant the separate
- **Wait-CafeDoAllSteamSession**: permission to launch Steam when it is not already open.
- **Set-CafeCapturedConvarsInCfg**: If CS2 saved both spellings, prefer its newer spelling and do not
- **Set-CafeCapturedConvarsInCfg**: reintroduce the legacy command after it has been removed.
- **Get-CafeWebDoAllCredentialPresence**: Inspect only the selected profile's local sources, without decrypting,
- **Get-CafeWebDoAllCredentialPresence**: importing or fetching anything to decide a Web Do All skip.
- **Top-level launcher**: Hover feedback belongs only to the active dashboard. Clear it immediately when
- **Top-level launcher**: another window (including the profile editor) takes focus.
- **Top-level launcher**: Track the primary REST quota from responses the launcher already receives.
- **Top-level launcher**: This deliberately makes no additional request to GitHub.
- **Sync-ProfileToGitHub**: Adopt the verified remote snapshot before the caller clears SyncPending
- **Sync-ProfileToGitHub**: and persists the local profile file.
- **Top-level launcher**: Profile cards are built once from the ordered profile registry, then only five are attached to the dashboard at a time.
- **Load-ProfileSettings**: Old versions saved ONLY locally: protect edits from being replaced by cloud defaults.
- **Test-CafeHomeUnlockedDesktop**: WTS active alone includes locked sessions; require the current Default input desktop too.
- **Test-CafeHomeManagedWorkerLease**: A sharing violation is expected. Access denied or an absent path is not a held lease.
- **Test-CafeHomeManagedWorkerBinding**: Require this worker's actual creator, not just a known live PID somewhere on the PC.
- **Check-CafeLauncherUpdates**: Version prevents downgrades; Git blob SHA detects builds that forgot a version bump.
- **Apply-ProfileMouse**: Read back the live speed using SPI_GETMOUSESPEED, which DOES require a pointer.
- **Start-FaceitAntiCheatForSelectedProfile**: A direct tile click omits this optional reference. Passing $null binds as an error.
- **Top-level launcher**: Legacy standalone shortcuts are disabled; profile actions handle NVIDIA and CFG setup.
- **Get-ProfileGraphicsHistory**: The newest path commit is the current version. Keep the next three older versions.
- **Request-LogitechLiveDPI**: Device discovery and DPI errors must propagate separately to the step result.
- **Check-CafeLauncherUpdates**: Ignore older/unversioned GitHub builds; the SHA handles same-version changes.
- **Top-level launcher**: Home Remote writes from a separate process; show its new entries while Logs is open.
- **Top-level launcher**: Field controls live in isolated table cells: labels can never cover adjacent inputs.
- **Top-level launcher**: One asynchronous download at a time. WinForms timer handles completion on UI thread.
- **Apply-ProfileMouse**: Verify that the requested values are present in the current user's profile.
- **Top-level launcher**: Internet Cafe startup never loads, inspects, or downloads the Home Remote package.
- **Get-CafeHomeManagedFileDigest**: Repository module digests use strict UTF-8, no BOM, LF line endings.
- **Launch-ProfileApps**: Profile-specific website is optional; standalone Launch All retains Spotify.
- **Request-LogitechLiveDPI**: Latest-click-wins: a later profile changes the target DPI, not the download.
- **ConvertFrom-CafeCS2VideoText**: Translate CS2's reversed FSR enum back to the editor/profile order.

## Dashboard first paint and initial checks (source-only performance review)

- First dashboard paint now records the native WinForms Paint event; that event arms the existing delayed startup timer once. It is measured after executing the verified launcher body and after the timing class has loaded, not from the original click, BAT bootstrap, proof, or PowerShell process creation.
- Startup checks finish only when both independent initial paths have terminated: selected FabMode snapshot (verified, explicitly retained local/pending, superseded or failed) and automatic update (processed or intentionally skipped). Dispatch is not completion. This is not an all-success indicator. The footer says the checks are finished; the existing profile source/validation labels and update logs preserve the actual outcome.
- A compatible managed Core controller can separately discover optional verified update candidates after the current approved Cafe window opens. Its subtitle explicitly shows the check while pending and only offers an exact proof-verified candidate. That optional proof is not required for local/profile startup readiness and is not hidden inside the dashboard startup duration; retained older controller/runtime combinations preserve their existing foreground update behavior.
- The startup FabMode profile fetch and update HTTP worker already overlap. The backend profile/graphics/CFG reads remain sequential within the profile worker; their matching-revision/hash and UI-side revision/late-write checks remain unchanged. On-device profile and device-mode loads remain synchronous before controls, as they protect pending edits and Home features. Profile actions still obtain their own fresh snapshot or the existing explicit offline fallback confirmation; the startup hint never authorizes execution.
- The Settings status/Starter availability inspection is deferred to the Settings tab selection and repeats before each entry. No cached credential status or old Starter route is treated as current. If an inspection throws, selection is canceled and can be retried; normal Home/Internet Cafe mode checks remain intact. Retained log hydration and PC diagnostics were already on-demand.
- Disposable native Windows PS5.1 regression: offscreen dock-filled WinForms first-paint fixture measured roughly 49 ms first construction, 6 ms repeated; no user window displayed. Existing isolated profile worker with three 400 ms mocked responses dispatched in 179 ms and committed in 1872 ms (one local sample). Before this milestone/Settings change the same mock measured 197/1851 ms; these are fixture timings, not an actual production startup speedup. Full installed cold/warm click-to-paint and real Home Settings proof savings need separately authorized measurement. Keep proof and local state validation before execution.
- Extra concurrent backend component retrieval is deferred, not disabled functionality. It would need a bounded independent transport, exact revision consistency, mirrored fallback and cancellation/late-write tests. Portable BAT has a strict legacy 1,000,000-byte metadata cap. The independently pinned transition seed also adds 861 bytes to the generated artifact (for the tested version width), so the raw BAT ceiling alone is insufficient. The transition fixture now preflights the actual generator, compares the emitted seed and target sizes, and preserves the cap on each; this review measured 998,730 raw, 999,591 generated seed and 998,731 generated target bytes. Headroom comes only from audited blank-line cleanup and tab-equivalent indentation in the two ordinary dashboard functions, with exact executable parser tokens and protected marker text unchanged. Do not enlarge the cap or split executable code without separate reviewed compatibility work.
