# Cafe Control Center
Offline Windows PowerShell 5.1 / WinForms view. It is a local UI, not a service. Launch from a trusted checkout with powershell.exe -NoProfile -STA -File launcher/control-center/CafeControlCenter.ps1. A released Start menu shortcut must point to the independently verified per-user installed copy and use the system Windows PowerShell path with -NoProfile -STA -WindowStyle Hidden -File. This source does not create a shortcut or install itself.

Inventory and ownership boundaries:

| Component | Local evidence | Existing authority for changes |
| --- | --- | --- |
| Managed Cafe | Protected github-core-state.v1 or github-home-active.v1; presence is not proof or version | Core verified foreground entry and installer; Home controller's confirmed slot and rollback. Never start a raw BAT selected by the inventory. |
| Home Agent | Pairing file presence only, bounded AgentStatus.json, matching current-session process stamp, exact CafeLauncherHomeRemote registration status | Existing Home Agent Settings and tray lifecycle; preserve pairing and task unless an explicitly approved dedicated route authorizes change. Task presence is not proof of ownership. |
| Home Controller | Exact entry/CafeManagedUpdateHost.exe presence only | Existing independently verified controller installer, protected rebind, local maintenance consent, and rollback. |
| Home Starter | Managed HomeStarter enrollment record presence only | Existing independently authenticated Starter Settings Off and Remove; new enrolled Starter and legacy pilot are distinct. Never remove Cafe, pairing, or normal sign-in while removing Start Agent from phone. |
| Support files | GitHub proof/selection receipts, manifests, verified entry modules, Home native receiver and probe, optional FACEIT UI helpers and settings | Owned by the relevant exact installer or existing lifecycle; not standalone services or independently removable buttons. |
| Web Runner, public dashboard, server, Steam and FACEIT apps | Outside this Windows local component scope | Not modified by Control Center. |

Unknown installed versions remain unknown. A live Agent may expose a build digest, not a semantic version. Controller presence is not verified health. Update availability is not checked by the UI: offline refresh does not download, decrypt pairing, enroll, write settings, or contact GitHub. Normal Cafe mode does not probe Home status or registration. Native test exercises actual WinForms controls against disposable data.

Unsupported actions are not shown and never fall back to generic task starts or arbitrary execution. Future installed entry, actionable status, idle-aware updates, repair, rollback and uninstall must be connected through the existing protected authority, not inferred from inventory records. Keep Quit (stop now), disabling startup, and uninstalling separate. Preserve data and credentials by default.

Cafe Settings and the Home Agent tray pass only fixed, already owned local actions after checking the exact companion bytes at CafeLauncher/ControlCenter/CafeControlCenter.ps1. Cafe can open the existing Home Agent settings, the existing authenticated Starter settings when visible, and the existing Managed Update prompt when visible. The live tray delegates Pause/Resume and graceful Quit to its current handlers; the new Quit control refuses active work or CS2. It does not change startup or authorize the phone-start arm. Those entry points report a missing or mismatched companion instead of launching an arbitrary file.

A trusted installer must still package the same companion bytes and create its standalone Shortcut. Until that is implemented and tested there is no production Control Center, and independent startup, update, repair, rollback and uninstall controls remain unavailable. The underlying Settings and tray operations continue to work independently.
