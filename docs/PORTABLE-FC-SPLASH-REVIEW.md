# Lightweight FC loading review

Interactive desktop STA only. Both portable and Managed Cafe GUI payloads may show this surface after the existing verified redirect/managed dispatch has completed, never the redirect parent itself. Action/test/headless routes skip it. Same process, no timer, no delay, no separate image asset or extra framework. The ring is static; no animation or startup-speed claim. Close on actual main Paint before the existing background-work timer, and dispose on error/finally. Managed Core and legacy child errors exit the existing process; actual Home Desktop uses a dedicated STA ReuseThread runspace, whose disposal destroys the native window even on early startup failure (tested with a hidden handle). No new process, runspace or changed parent trust path. Before any release, compare measured cold/warm real desktop first Paint against the unchanged baseline. The offscreen artwork cost is not startup overhead; if first Paint regresses materially, skip the splash or use the existing in-window placeholder.

The Core-only stage probe transforms the exact first-Paint statement including Close-CafeSplash, preserving both the optional stage timestamp and the existing dashboard-ready timestamp before disposal. Reverse attestation fixtures consume that same exact pair.

### Artwork-only optimization evidence

The FC uses three fixed vector strokes and an arc instead of loading/measuring a font or decoding an embedded image, with the same static antialiased white ring and dark backing. Visual styles are initialized before the first Form; the existing later visual-style call remains intact. Five fresh WinPS 5.1 processes for each variant, alternating run order, ten offscreen Form + bitmap renders each (not a displayed startup):

- Font text baseline cold: 73.09, 61.95, 68.82, 63.81, 63.69 ms; median 63.81, maximum 73.09.
- Geometric FC cold: 51.48, 51.61, 51.12, 50.83, 51.52 ms; median 51.48, maximum 51.61 (19.3% lower median).
- Nine subsequent warm renders per process: font 4.26–5.77 ms, vector 4.23–5.69 ms.

Both use the same Form/style/backing/ring and disposable DrawToBitmap route. These values are not a real launch or estimated first-paint overhead.

## Comments moved for portable byte budget

The following explanatory comments are preserved verbatim from reviewed source; executable logic was not modified.

### 07-faceit.part

```powershell
        # Windows PowerShell can lose ExitCode after WaitForExit unless the
        # exact Process object's native handle is retained before waiting.
    # Transport timeout/unavailable (-1/-2) is not the completed helper code 20.
```

### 11-dashboard-startup.part

```powershell
    # Only successful local Managed Cafe Do All or Repeek may omit the
    # information dialog, and only if the action's own card rendered its
    # result. Preserve warnings, failed/skipped/partial/unknown and portable UI.
            # PhysX is deliberately disabled. Its exact informational notice
            # remains fully visible in the card and logs. Any unexpected
            # completion warning or unverified FACEIT notice stays a dialog.
            # Exit 40 also reports COMPLETED, but its settings-tab closure
            # warning still needs the existing dialog. Only 0/41 are clean.
```

### 10-actions.part

```powershell
    # Only these two exact per-effect producer codes can exempt a SKIPPED
    # setting from profile partial status. Never use detail text or warnings.
        # Keep warnings/skips visible even if after the former eight-row cap.
        # Full internal evidence, never only the bounded display rows.
        # A completed read-only probe can lose the active website tab after
        # OAuth. Fresh exact proof from this invocation is not a cached login.
        # Only local Do All gains specific bounded text; existing remote reason
        # contract remains closed. Never emit exception paths/account names.
    # Only the local GUI can carry same-run exact website evidence into its
    # bounded manual wait. Remote/public behavior remains unchanged.
```

### 03-apps-hardware.part

```powershell
        # Optional app candidates must not leave an error in the desktop runspace.
    # Temporarily disabled until active NVIDIA selection can be verified.
    # No PhysX registry writes, helper elevation, GPU lookup or UI action.
```
