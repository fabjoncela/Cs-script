# CafeLauncher — Home PC & FACEIT Auto-Login Implementation Plan

**Status:** Implementation complete on `codex/faceit-home-mode-automation-20261113`; live GitHub and FACEIT validation remain outstanding.
**Purpose:** Introduce optional Home PC features using an encrypted private-repository credential store and AutoHotkey v2, while preserving all existing internet café behavior. Windows Credential Manager is a later migration option.

## 1. Objective and design principles

Add a **Settings** tab with **Internet Café** (default) and **Home PC** environments. Internally, Home PC is an **optional feature layer**, not a separate launcher or duplicated application logic.

The initial Home PC feature is experimental FACEIT login automation for both **faceit.com** and the **FACEIT Anti-Cheat app**. For prototype testing, CafeLauncher encrypts each profile's credentials and saves the encrypted data in the user-designated private repository `https://github.com/fabjoncela/faceitstuff.git`. CafeLauncher decrypts the selected profile's credentials locally at runtime and keeps plaintext only in memory for the login flow. Never put plaintext credentials in `cafe.bat` or any repository. Persistent Windows Credential Manager storage is deferred until the user explicitly requests that later phase. Browser confirmation, CAPTCHA, Google challenges, and 2FA are deferred; automation must not bypass them.

**Non-negotiable compatibility rule:** Missing, unreadable, or invalid device settings must result in the existing Internet Café behavior. No login automation or AutoHotkey dependency handling runs in Internet Café mode.

## 2. High-level architecture

```mermaid
flowchart TD
    A[CafeLauncher startup] --> B[Read device settings]
    B --> C{Home features enabled?}
    C -->|No / missing settings| D[Existing CafeLauncher behavior]
    C -->|Yes| E[Existing behavior plus optional features]
    E --> F{FACEIT automation enabled?}
    F -->|No| G[Normal FACEIT launch]
    F -->|Yes| H[FACEIT automation module]
    H --> I[Private GitHub repo: encrypted records]
    I --> M[CafeLauncher decrypts locally with DPAPI]
    H --> J[Portable AutoHotkey v2 helper]
    J --> K[FACEIT website login]
    J --> L[FACEIT Anti-Cheat official login flow]
```

Use feature flags to isolate the optional module from profile application, graphics, DPI, and existing launch functionality.

## 3. Settings tab and UI

Add a **Settings** tab containing:

- **Device environment:** Internet Café (default) or Home PC.
- **Home PC → FACEIT Automation:** master enable switch.
- **Website auto-login:** independent checkbox.
- **Anti-Cheat auto-login:** independent checkbox.
- **Credentials:** Choose a CafeLauncher profile and Save, Update, or Delete that profile's credentials in the private credential repository. CafeLauncher encrypts before saving and decrypts locally when needed; never display stored passwords. Support separate entries for each profile (for example, FabMode and BrileMode).
- **AutoHotkey v2 deployment:** Portable (preferred), with optional local installation only if necessary.
- **Status and troubleshooting:** show whether credentials, runtime, website session, and Anti-Cheat login are ready, without logging secrets.

Switching to Home PC should expose options without automatically enabling automation or downloading anything. Switching back to Internet Café disables the optional automation but does not silently delete credentials; provide an explicit delete action.

## 4. Local configuration

Store device-specific preferences in:

`%LocalAppData%\CafeLauncher\DeviceSettings.json`

Example **default**:

```json
{
  "Environment": "InternetCafe",
  "HomeFeatures": {
    "FaceitAutomation": {
      "Enabled": false,
      "WebsiteAutoLogin": false,
      "AntiCheatAutoLogin": false,
      "CredentialStoreRepository": "https://github.com/fabjoncela/faceitstuff.git",
      "CredentialTargetsByProfile": {
        "FabMode": "CafeLauncher/Faceit/Profile/FabMode",
        "ArliMode": "CafeLauncher/Faceit/Profile/ArliMode",
        "BrileMode": "CafeLauncher/Faceit/Profile/BrileMode",
        "ArmlMode": "CafeLauncher/Faceit/Profile/ArmlMode",
        "OliMode": "CafeLauncher/Faceit/Profile/OliMode",
        "Provmode": "CafeLauncher/Faceit/Profile/Provmode"
      },
      "AutoHotkeyDeployment": "Portable"
    }
  }
}
```

Keep this separate from `Profiles.json`, profile CFG files, graphics configuration, and GitHub-synced data. The configuration contains preferences and credential *references*, never passwords. Validate values and fail closed to Internet Café behavior if configuration cannot be trusted.

## 5. Credential protection and storage

### Prototype credential storage — private repository with CafeLauncher encryption

Use the user-designated private repository `https://github.com/fabjoncela/faceitstuff.git` as the encrypted per-profile credential store. CafeLauncher itself performs encryption before writing credentials and decryption after reading them; do not delegate plaintext handling to a separate script or helper.

Requirements:

1. Encrypt each profile's credential record locally in CafeLauncher before it enters the repository working tree, Git history, or a GitHub request. Encrypt the account identifier and password together.
2. Use Windows DPAPI with `CurrentUser` scope so the encrypted records can be decrypted only by CafeLauncher running as the same Windows user on this PC. Do not store or sync a decryption key.
3. Decrypt only when the selected profile's login flow needs credentials; keep plaintext in memory for the shortest practical time, then release references. Do not claim perfect memory erasure in managed runtimes.
4. Save distinct records under the stable CafeLauncher profile identifiers. Never fall back to another profile's record.
5. Use the user's existing GitHub authentication setup for the private repo. Never embed a GitHub token in `cafe.bat`, DeviceSettings, or repository files; never log tokens or credential payloads.
6. Before implementation, verify the supplied remote is accessible to the user and is private. If repo access is unavailable, stop the sync action and keep the encrypted local record without exposing credentials.
7. Keep this store separate from CafeLauncher profile settings, CFG files, and other synced data. Do not use it on shared internet café machines.

The `CredentialTargetsByProfile` mapping in DeviceSettings identifies each profile's record in this repository. Saving should encrypt locally before any write or sync; website and Anti-Cheat workflows may decrypt the selected profile's same record when their official interfaces permit it.

### Later persistent-storage option — Windows Credential Manager

If the user later requests a migration, replace or supplement the repository store with Windows Credential Manager under the current Windows user account, using a distinct target for each CafeLauncher profile (for example, `CafeLauncher/Faceit/Profile/FabMode`).

Requirements:

1. Save, update, retrieve, and delete FACEIT credentials per CafeLauncher profile using distinct Windows Credential Manager targets.
2. Never put plaintext passwords in JSON, CFG, GitHub, logs, PowerShell scripts, environment files, or temporary files.
3. Never pass passwords in process command-line arguments.
4. Keep decryption and secure handoff inside CafeLauncher where practical; do not write credentials to disk for AutoHotkey to consume. Use a short-lived, access-controlled IPC mechanism only if a separate helper is unavoidable.
5. Minimize how long plaintext credentials remain in memory; do not claim perfect memory erasure in managed runtimes.
6. Do not use credential storage or automation on shared internet café machines.

The currently selected CafeLauncher profile determines which target is retrieved when the user invokes a FACEIT website or Anti-Cheat launch action. Missing credentials for that profile must produce setup guidance; never fall back to another profile's credentials. Website and Anti-Cheat workflows for the selected profile may use the same FACEIT account where their official interfaces permit it. An already-authenticated browser session should be reused instead of typing credentials unnecessarily.

Profile selection chooses which credentials to offer; it does not create simultaneous FACEIT sessions. If the browser or Anti-Cheat is already authenticated as a different account, detect that mismatch where possible and stop for the official sign-out/account-switch flow or manual confirmation. Do not claim a profile switch succeeded solely because credentials were submitted.

## 6. AutoHotkey v2 — portable-first

Proposed source layout:

```text
CafeLauncher/
├── cafe.bat
└── Scripts/
    └── FaceitAutomation/
        ├── FaceitLogin.ahk
        ├── FaceitAntiCheat.ahk
        └── AutomationHelper.ps1
```

Suggested local runtime location:

```text
%LocalAppData%\CafeLauncher\Tools\AutoHotkeyV2\AutoHotkey64.exe
```

**Dependency policy:**

- Internet Café: do not detect, download, install, or invoke AutoHotkey for this feature.
- Home PC with FACEIT automation disabled: no AutoHotkey dependency needed.
- Home PC with automation enabled: look for a compatible v2 runtime, then offer the official portable runtime if missing.
- Verify runtime source, version, and integrity before execution.
- Only offer conventional installation if portable execution is unavailable or unsuitable; do not silently install.
- Prefer execution without administrator privileges.
- Keep automation scripts modular and testable independently of the launcher.

## 7. FACEIT website login workflow

1. Open `https://www.faceit.com/` in Chrome using the existing launcher approach where applicable.
2. Check whether the user is already signed in.
3. If not signed in, locate the login interface.
4. Retrieve the selected profile's encrypted credential record and decrypt it inside CafeLauncher immediately before authentication.
5. Use AutoHotkey v2 to interact with the supported login UI for testing, without exposing secrets through logs, arguments, or temporary files.
6. Submit the login and verify success or report a meaningful failure; avoid assuming fixed delays prove success.
7. If Google confirmation, CAPTCHA, 2FA, or another challenge appears, stop/wait for manual completion. Handling these challenges is out of scope for the first phase.

Consider that UI coordinates, page layouts, localization, and browser focus can change; prefer robust window/control detection over hard-coded screen positions.

## 8. FACEIT Anti-Cheat login workflow

1. Start FACEIT Anti-Cheat using CafeLauncher's existing executable detection and launch logic.
2. Detect whether Anti-Cheat is already authenticated.
3. If login is required, invoke its **official authentication flow**.
4. Use AutoHotkey v2 only for supported desktop/browser UI interactions; reuse an authenticated browser session where possible.
5. Wait for and detect a successful authenticated state, or report that manual verification is required.
6. Do not inject into Anti-Cheat, tamper with protected processes, bypass security controls, or attempt to defeat authentication checks.

**Research/testing checkpoint:** Confirm the actual current FACEIT Anti-Cheat login sequence before implementing selectors, keystrokes, or state detection. Full unattended login is not guaranteed.

## 9. Existing button behavior

| Action | Internet Café | Home PC with automation enabled |
|---|---|---|
| Apply profile (FabMode, etc.) | Unchanged | Unchanged |
| Apply Graphics | Unchanged | Unchanged |
| DPI application | Unchanged | Unchanged |
| Launch Profile Apps | Existing flow | Existing flow plus optional FACEIT automation using the selected profile's credential target |
| Launch FACEIT Anti-Cheat | Existing flow | Existing launch plus official authentication helper using the selected profile's credential target |
| Edit Profile | Unchanged | Unchanged |
| Settings | Environment selection | Additional Home PC controls |

Do not trigger FACEIT login just by clicking **Apply Profile**. Keep login automation connected to the appropriate launch action or an explicitly enabled separate action. A login failure must not block unrelated launcher actions.

## 10. Error handling and security

- Default to Internet Café behavior for missing/corrupt settings.
- Require explicit Home PC and feature opt-in before accessing credentials or invoking AutoHotkey.
- If credentials are absent, show setup guidance; never attempt empty-password submission loops.
- Resolve credentials only from the currently selected profile's target; never silently reuse another profile's credentials.
- When the current authenticated FACEIT session belongs to a different profile/account, require the official account-switch flow or manual confirmation before proceeding.
- If the portable runtime is missing, offer setup rather than crashing or changing café behavior.
- Detect already-authenticated sessions to avoid duplicate login attempts.
- Use bounded retries, timeouts, and user-visible failure states.
- Avoid plaintext credentials in process arguments, logs, crash reports, clipboard history, and temporary files. If simulated typing is used, recognize that desktop automation has security and reliability limitations.
- Do not bypass CAPTCHA, 2FA, Google verification, or FACEIT protections.
- Never sync plaintext credentials to GitHub; the credential repository may contain only DPAPI-encrypted records.

## 11. Implementation phases

### Current implementation status (2026-12-15)

Implemented on branch `codex/faceit-home-mode-automation-20261113`: device-local Home PC / Internet Café settings (defaulting to Internet Café with automation disabled), isolated per-profile credential records encrypted/decrypted by CafeLauncher with DPAPI `CurrentUser`, encrypted-record synchronization through the configured private Git repository, a portable pinned AutoHotkey v2 runtime, a website login helper that pauses for user review and manual challenges, and optional FACEIT website / Anti-Cheat launch controls. Automated checks cover parsing, Settings tab/control construction, simulated environment and toggle persistence in an isolated fixture, profile isolation, encrypted local-repository sync, settings fail-closed behavior, and the portable helper's syntax/EOF path. A live launch logged that the dashboard was ready, but the desktop UI tool did not expose its window for visual review; no credentials were entered.

GitHub confirms the target repository is private and grants the connected account push access. CafeLauncher was tested through this PC's Git authentication: it cloned the repository, pushed a DPAPI-encrypted dummy FabMode record, and pushed a deletion. The current `main` tree no longer contains that file; GitHub returned 404 when checked. The dummy ciphertext remains in Git history, but contains no real FACEIT credentials. Real profile credentials were not used. A real FACEIT login, CAPTCHA/2FA completion, account identity, and the Anti-Cheat sign-in sequence have not been tested. Recent user attempts failed, but the launcher log recorded only a generic warning. The launcher will now log a safe failure stage and error type on the next attempt. The user must verify the exact `accounts.faceit.com` host before choosing OK; the OAuth URL is not copied to the clipboard. Website assistance still asks the user to click FACEIT's Log in button because OAuth parameters are generated for each attempt. It does not prove authentication succeeded. The account mismatch detection and official sign-out flow remain a later phase.

### Phase 1 — Settings and isolation
- [x] Add Settings tab and environment selector.
- [x] Create validated device-local settings file.
- [x] Add optional feature flags and ensure default café behavior.
- [x] Run launcher parser and UI-construction regression checks; full live visual review remains outstanding.

### Phase 2 — Encrypted per-profile credential repository
- [x] Verify private visibility and authenticated access to `https://github.com/fabjoncela/faceitstuff.git`; the connected account can push and CafeLauncher completed an encrypted dummy-record push/delete test through this PC's Git authentication.
- [x] Implement CafeLauncher-side encryption/decryption with Windows DPAPI `CurrentUser` scope.
- [x] Add profile-specific Save / Update / Read / Delete and sync behavior for encrypted records; validate against a local bare Git remote.
- [x] Automated and live sync checks confirm test plaintext is absent from repository files and Git command arguments. The synthetic ciphertext test record remains in Git history after deletion from the current tree.

### Phase 3 — Portable AutoHotkey v2
- [x] Detect/download the pinned official runtime only when the Home PC feature is enabled.
- [x] Add verified official portable download and local cache.
- [x] Implement helper launch and stdin credential handoff without writing credentials into a helper file or command line.
- [x] Keep conventional installation out of scope; the portable runtime is sufficient.

### Phase 4 — FACEIT website automation
- [ ] Live-verify the current browser login flow and signed-in state; not performed to avoid interacting with an authenticated personal browser or entering credentials.
- The user reports that the direct `https://www.faceit.com/en/login` path returns “Target lost”; clicking Log in from the FACEIT landing page opens `accounts.faceit.com/login` with OAuth parameters generated for that attempt. Website assistance opens the landing page and uses AutoHotkey to invoke its visible Log in button. If the control cannot be identified, click it manually. For Matchmaking, AutoHotkey verifies the official account host and the new Chrome form, fills the named fields, and invokes the visible Log in button. If it cannot verify or submit the form, continue manually in Chrome. FACEIT generates the OAuth parameters for each attempt.
- [x] Add AutoHotkey field targeting and submission for the verified Chrome matchmaking form.
- [x] Leave CAPTCHA/2FA/Google verification to the user and report that sign-in still needs manual confirmation.
- [ ] Verify actual success/failure reporting with the user's FACEIT account.

### Phase 5 — FACEIT Anti-Cheat automation
- [ ] Verify the current official Anti-Cheat sign-in sequence; live UI was not tested.
- Public-doc research found that FACEIT's Anti-Cheat **Login button** relies on Windows having a default browser configured ([FACEIT support: Login button does not work](https://support.faceit.com/hc/en-us/articles/15014031963036-Login-button-does-not-work)). This does not document the complete authentication sequence or expose a reliable account-identity check. Keep sign-in inside FACEIT's official UI and browser flow. The installed client exposes a Login with Faceit button through Windows UI Automation.
- The user manually observed the Anti-Cheat Login button opening `accounts.faceit.com/login` with client-generated OAuth parameters. Anti-Cheat assistance must use that already-open page and preserve its redirect flow; CafeLauncher must not replace it with the generic `faceit.com/en/login` page, copy its query parameters, or claim that sign-in succeeded. The user verifies the exact official host before typing. CAPTCHA and 2FA remain manual.
- [x] Reuse the existing Anti-Cheat launch logic and expose opt-in website assistance when the client requests sign-in.
- [x] Add AutoHotkey support for the official Login with Faceit control and verify control discovery on the installed client. Full sign-in still requires live validation.
- [ ] Verify authentication status and manual challenge behavior with the user.

### Phase 6 — Validation and rollout
- [x] Automated default-settings, selected-profile isolation, encrypted record lifecycle, local Git sync/import/delete, plaintext exclusion, and fail-closed checks.
- [x] Download and verify the pinned portable AHK runtime; validate helper syntax and EOF behavior without credentials.
- [ ] Test on a fresh install and on an existing café installation.
- [ ] Visually review Home PC settings persistence and controls in the live launcher.
- [ ] Test two real profile credentials, account-session mismatch handling, and official sign-out (the mismatch/sign-out feature itself is later scope).
- [x] Confirm authenticated GitHub sync on this Windows user with a synthetic encrypted record; separately verify that another Windows user cannot decrypt.
- [ ] Test already-logged-in website and Anti-Cheat sessions, missing credentials, unavailable runtime, failed login, and challenges with the user present.
- [ ] Test switching Home PC → Internet Café → Home PC and verify a Deep Freeze café PC remains unaffected.
- [x] Source and automated checks confirm no embedded credentials or plaintext in repository artifacts; real credentials have not been entered.

## 12. Future expansion

Keep Home PC conveniences as independently enabled modules. Possible later features: Windows startup integration, personal app shortcuts, automatic Steam startup, local session preferences, and device-specific automation. Do not duplicate CafeLauncher core logic.

### Later phase — Windows Credential Manager migration (only after explicit user request)

- Migrate each profile's record from the encrypted private-repository store to a distinct Windows Credential Manager target.
- Keep CafeLauncher responsible for decryption and secure handoff; never display stored passwords.
- Add a verified migration path that avoids logging or writing plaintext and preserves the encrypted repository copy until the user confirms migration.
- Do not begin this phase until the user explicitly asks to move from the repository store to Windows Credential Manager.

### Later phase — FACEIT account mismatch and sign-out

- Associate each profile's FACEIT credential target with its expected public account name, stored locally as non-secret metadata.
- Before website auto-login, identify the currently signed-in FACEIT account through the visible official UI and compare it with the selected profile's expected account.
- If a different account is signed in, offer to use FACEIT's official website Logout control, then verify the browser is signed out before attempting the selected profile's login. FACEIT documents this sign-out flow in its [navigation guide](https://support.faceit.com/hc/en-us/articles/14996885023516-Navigating-FACEIT).
- If the current account cannot be identified confidently, stop and ask the user to confirm or sign out manually; do not submit credentials into an uncertain session.
- Treat Anti-Cheat sign-out separately. First confirm that its current official authentication flow supports sign-out or account switching; automate only that supported flow and verify the resulting account state. Do not assume website logout switches the Anti-Cheat session.
- Make account switching explicit and visible because website logout signs out the active browser session. Do not clear cookies, edit browser storage, or manipulate authentication tokens to switch accounts.

## 13. Definition of done

The implementation code is in place on the feature branch. Completion of live rollout validation still requires confirming private-repository access and testing FACEIT website / Anti-Cheat behavior in the user's session. The existing café workflow defaults remain unchanged; Home PC automation is opt-in; credential records are DPAPI-encrypted before repository storage; AutoHotkey v2 is portable and optional; and CAPTCHA/2FA remains manual. No successful FACEIT authentication is claimed by the automated checks.
