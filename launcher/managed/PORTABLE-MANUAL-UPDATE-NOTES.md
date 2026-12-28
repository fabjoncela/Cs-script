# Portable BAT implementation notes: manual update budget

These original explanatory comments were moved from the portable launcher to leave space for the managed update controls under the legacy 1,000,000-byte metadata limit. No executable token changed.

- **Test-CafeWebDoAllOptionalFaceitEnabled**: Fixed source setting: never controlled by a profile, environment or server.
- **Top-level launcher**: Portable Logitech HID++ CLI, downloaded from our tested SHA-256 pinned release.
- **Check-CafeLauncherUpdates**: File.Replace can be unavailable on network/FAT volumes.
- **Top-level launcher**: Parse custom DPI text; reject empty, decimal, negative and out-of-range values.
- **Top-level launcher**: Replace the active CS2 sensitivity command without changing binds or comments.
- **Top-level launcher**: Sentry project DSN is a public, send-only identifier; no user login is needed.
- **Show-ProfileEditor**: Use the captured shared dictionary, not script: scope in this closure.
- **Get-CafeDoAllFaceitSession**: Checking existing Chrome windows is intentional; no new browser is needed.
- **Export-ProfileValues**: Preserve the dictionary as ONE pipeline object on Windows PowerShell 5.1.
- **Install-ProfileCfg**: Windows PowerShell 5.1 uses TLS 1.2 when supported by the system.
- **Sync-ProfileToGitHub**: Replace a malformed/older file with the validated editor preset.
- **Select-SuperlightDevice**: Trust the CLI model_id, not a receiver name containing 'Superlight'.
- **Top-level launcher**: Read-only NVIDIA compatibility inventory; no automatic driver installation.
- **Write-CafeHomeDoAllDetail**: Telemetry failure must not block Steam, FACEIT, or any existing action.
- **Draw-CafeCS2CrosshairPreview**: Keep each authored-resolution pixel an integer-sized preview block.
- **Show-ProfileEditor**: CFG remains authoritative unless this profile has unsynced local edits.
- **Get-FaceitLoginHelperPath**: Probing must not terminate a separately running interactive logFc.
- **Write-CafeHomeDoAllOutcome**: Preserve the prior evidence; reporting must not change an action.
- **Apply-ProfileMouse**: Write only the Windows registry values that do not already match.
- **Show-ProfileEditor**: One CS2 menu entry updates both established profile fields.
- **Show-ProfileEditor**: One shared action powers the editor button and dashboard shortcut.
- **Get-CafeDoAllAntiCheatState**: Read-only helper: never opens a window or submits credentials.
- **Top-level launcher**: CS2 user settings captured only on demand; keyed by target profile.
- **Top-level launcher**: Result records are separate from diagnostic INFO/WARN/ERROR logs.
