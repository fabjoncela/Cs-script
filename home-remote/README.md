# Cafe Home Remote pilot

The Windows tray app is named **Cafe Home Agent**. It embeds the Cafe dashboard favicon, so its icon does not require another download.

The desktop setup lives in `cafe.bat` under **Settings → Home PC → Home PC Remote Control**. It is unrelated to the cafe website user flow. Internet Cafe mode does not fetch or start the new agent. This pilot targets a single Windows PC and one Tailscale owner. It has no remote shell, no passwords for Windows sign-in, and no exposed LAN service.

## Run a controlled pilot

1. Set up the ProDesk dashboard using the [backend Home Remote guide](https://github.com/fabjoncela/cafelauncher-backend/tree/main/home-remote). Only private Tailscale Serve is supported.
2. Open the Serve address on your iPhone with Tailscale on. Press **Pair PC**. On the Windows PC (also able to reach the Serve URL), open Cafe Settings, select **Home PC**, open **Home PC Remote Control**, and paste the Serve origin and one-use secret. Check only the actions you want to expose. Windows exchanges the short-lived secret once for a separate device token protected via DPAPI for that user. The dashboard never needs your Windows password or PIN. After pairing, **Start agent** can register a current-user, non-elevated sign-in task. Pairing itself starts only the current tray session. The task verifies the same pinned file again before starting the agent. If endpoint policy prevents task registration, leave Remote Control off and review it with the PC administrator.
3. From a development checkout, use **`cafe-test.bat`**. That mode can stage the adjacent `home-remote/HomeRemote.ps1` if its bytes match the SHA-256 pin in the launcher. Normal released builds fetch the PowerShell add-on only when you explicitly choose Install, and verify it against the launcher's pin. Pairing is not a release-publishing operation. The pilot uses a pinned digest from a trusted launcher; no separate add-on signing infrastructure is configured.
4. Confirm **Cafe ready** from the phone and test the chosen buttons. Results distinguish launch requested, app not found, and Steam detected; they never include local paths or credentials. Then power off Windows with **full shutdown**, keep AC and wired Ethernet connected, and test **Power on** from an iPhone on cellular. If no check-in appears, first verify local S5 wake and the PC's network/firmware before changing the dashboard. Sleep does not count. A powered-on PC with no signed-in Windows agent will still be shown as awaiting check-in; the dashboard has no pre-login heartbeat. Use a separate supported sign-in method. A physical fallback power controller is not implemented in the pilot.
5. To stop, unpair from the dashboard or choose **Unpair PC** in Cafe to stop the agent without uninstalling it. To uninstall, use **Remove add-on** in Cafe. If network revocation failed on Windows, the local agent still stops; use **Unpair PC** on the dashboard to revoke the device and stop offering Power On. Revocation cancels queued work but cannot undo a launch already in progress.

## Optional Play and FACEIT controls (review build)

The existing dashboard controls and pairing keep working while this feature is off. After a compatible ProDesk dashboard is deployed, first update the launcher at the Windows path already saved in the pairing. Quit the old tray agent without unpairing. Open **Home PC Remote Control** with the updated launcher, accept the pinned add-on update if prompted, and click **Start agent**. Do not install the review build over a paired production copy just to preview the dashboard.

On Windows, check only the new actions you want and click **Save allowed actions**. Saving keeps the original device token, dashboard address and launcher path. The new actions start unchecked; the existing selections remain as they were. Older dashboards fall back to basic controls while a compatible dashboard is unavailable. Both the launcher and agent have to support the new private actions before the dashboard can offer them.

- **Apply Profile**, **Apply Graphics** and **Play + Exec** use a pinned published profile revision. Pending local edits are not reset. Play + Exec also needs a signed-in Steam session.
- **FACEIT login (logFc)** and **Set up Repeek** use the existing local Home PC settings, verified helpers and consent. Complete any Chrome or FACEIT challenge/installation prompt on the PC. Neither the dashboard nor the phone receives credentials, prompts, local paths, or screenshots.
- The new controls require the unlocked interactive desktop. They do not start while CS2 is already active. If a PC state change or timeout leaves the result uncertain, the dashboard shows **Interrupted**; inspect the PC before trying again. A job may take up to 120 seconds, or 180 seconds for logFc. There is no remote cancellation or automatic retry. **Do All** requires separate opt-in plus logFc, Apply Profile, Apply Graphics, and Play + Exec.
- Test one action at a time, including denied permission, locked Windows, running CS2, pending local edits, a required local browser prompt, and a rollback to the old dashboard. Pause, Quit, Power On and basic actions should still work. Run the mock fixtures first; use a test or paired PC you explicitly intend to change for acceptance.

## Play session controls

After testing the compatible private dashboard and updated Home Agent together, opt in to **Close CS2** on Windows under **Home PC Remote Control > Save allowed actions**. On the private dashboard, look under **Play > Session controls**. The game is asked to close normally; the inline status and Activity distinguish a confirmed exit from an unconfirmed one. If you also opted in to **End CS2 task**, the dashboard can offer a separate warning and confirmation for the same instance. It expires shortly and is invalid if CS2 was restarted or the agent lost the original process. Never test either action during a match. No new action joins Do All or the default shortcuts.

**Shut down gaming PC (review only):** after both compatible versions are approved and installed, check only the separate shutdown permission under **Home PC Remote Control > Save allowed actions**. In Play > Session controls, open the shutdown confirmation, save work, check the confirmation and submit. Closing it without submitting does nothing. The agent refuses shutdown unless Windows is unlocked and CS2 is absent in all sessions, and requests a normal shutdown only. Windows may block shutdown on unsaved work. **Shutdown requested** acknowledges the request, not the physical power state; an unknown outcome must be checked locally before a new explicit request. No automatic retry, Do All step or shortcut. The session-control fixture mocks the native command and never shuts down Windows.

FACEIT Anti-Cheat sign-out is **not** wired to the dashboard. On a test Windows session, with CS2 closed and the verified FACEIT Anti-Cheat client visible, run `powershell -NoProfile -File home-remote/Test-FaceitAcSignOutPrototype.ps1` for a read-only check. The prototype requires the already-installed, hash-verified AutoHotkey runtime and does not download it. For a separately approved local acceptance test, the script's `-SignOut` option asks for confirmation before invoking the real client control. Check the resulting signed-out screen yourself. A missing or ambiguous control, different window, or unconfirmed result is not success.

## Development checks

```sh
pwsh -NoProfile -File home-remote/Test-HomeRemote.ps1
pwsh -NoProfile -File home-remote/Test-HomeSessionControls.ps1
pwsh -NoProfile -File home-remote/Test-HomeAgentUpdateHandoff.ps1
```

The Windows tests simulate action logging and worker dispatch without pairing, launching apps, or waking a physical machine. The dashboard and its tests live in the backend repository. The private pilot reuses the existing local FACEIT handlers without changing stored credentials or requiring the cafe web runner. Moving the older FACEIT-only payload out of the base launcher is separate from the tested new-agent packaging.

### Action logs and responsiveness

Completed desktop actions appear in **Show Logs** and in `%TEMP%\CafeLauncher.log` with the `[remote]` tag, the action outcome, and the Windows execution time in milliseconds. It records only fixed action names and outcome labels, never the pairing secret, tokens, or request identifiers. A launch request means Windows accepted the start, not that the app finished opening.

A ready Home PC checks for jobs about once a second and checks again immediately after reporting a result. It backs off to three seconds when not ready or the connection fails. Internet Cafe mode does not run the agent. The ProDesk dashboard refreshes more quickly only while an action is pending; starting Steam or another app may still take longer.


Check Steam and Open Steam use a matching standalone Home Agent lookup for regular local Steam installations. They use the original worker if the common lookup misses, and never retry an attempted launch. The agent poll rate and dashboard refresh are unchanged. For live acceptance, time one cold Open Steam and several warm runs on phone Wi-Fi and cellular; record Activity receipt separately from when Steam is usable. Only close Steam between runs if the user chooses to, and use the same Tailscale owner account.

### Windows tray controls

**Parent-loss review (source candidate, not yet deployed):** the verified GitHub
Home Agent can supplement existing boot gates with a one-time, process-local
observation of its native Controller parent. The retained handle is solely
negative evidence after it signals exit: it cannot attest mapped bytes, grant
permissions, or improve readiness. Missing, inaccessible, or indeterminate
observation leaves retained/older Controller behavior unchanged. A confirmed
exit blocks new work, reports not ready, preserves the exact existing result
and Control Center receipt flow, and never requests a restart/update yield or
Starter arm. A successful non-ready poll with no returned job and no unresolved
claim, result, modal, or Control Center work is required for the worker's own
natural drain. Uncertain outcomes remain non-ready for normal local Quit/Start;
no new forced exit, task change, or automatic restart is introduced. The
existing owner-initiated normal Quit and its existing timeout handling are
unchanged.

The native observer does not independently prove the parent's mapped image and
cannot conclusively recover a process already detached before observation.
The separate inert Windows fixtures test actual held-process loss and the
negative runtime dispatch/drain behavior without using an installed Agent,
pairing, scheduler task, real job or real credential. This review requires
independent source review, actual PS5.1 native fixture and retained-controller
qualification before it may be packaged or activated.

After pairing, Windows shows a **Cafe Home Agent** icon in the notification area (it may be under the hidden-icons arrow). Right-click it to **Pause** or **Resume** new desktop launches, **Settings** (the same Home PC Remote Control dialog as in Cafe), **Open dashboard**, **Open logs**, or **Quit until sign-in or Start agent**. On a verified GitHub Managed Home setup, **Open Cafe** requests the existing verified launch route only when Open Cafe is allowed in Home Remote Settings, the desktop is unlocked, CS2 is closed and the Agent is idle and not paused; it does not change permissions or retry an uncertain launch. **Open Control Center** uses the existing pinned companion. The local menu does not create another tray icon or arm Home Starter.

- **Pause** prevents new remote desktop actions and keeps the dashboard connection alive. The dashboard reports **Agent not ready** rather than offline. Actions already started are not canceled. Closing Cafe itself does not pause the agent.
- **Quit** stops the agent without unpairing the PC or removing its existing sign-in task. To bring it back right away, open **Cafe → Settings → Home PC Remote Control → Start agent**. This uses the verified add-on's own non-elevated startup command; it does not ask for a new pairing secret.
- The dialog shows whether the local tray agent is running and how recent its last successful dashboard check-in was. A locally running agent can still be unreachable or be rejected by the dashboard. **Last power-on check** is separate history: after an agent check-in, it shows the latest dashboard wake time and Tailscale probe result when available. A reachable peer does not prove Windows sign-in. Older dashboards may send no history; Settings does not query the server directly. A verified update stages a new digest-named file without replacing the old task's file. When idle, Quit the old tray agent and click **Start agent** in the *updated* Cafe dialog to switch. The current-user task retains its sign-in settings and uses the previous verified task package as a fallback if the new file fails verification or startup throws. The fallback does not retry on a deliberate Quit or merely because the dashboard is unreachable. Nothing is re-paired.
- While CS2 runs in the same signed-in Windows session, remote **Open Steam** and **Open NVIDIA Control Panel** are blocked rather than queued, so they cannot unexpectedly take focus after the game. Cafe logs the specific reason. Status, **Detect PC**, other permitted remote actions, and local Cafe buttons continue to work.
- **Unpair PC** in Cafe asks for confirmation, stops the agent, removes the sign-in task, and revokes dashboard access. To reconnect after unpairing, generate a new pairing secret. **Remove add-on** also deletes the installed agent. Neither is needed for a temporary Pause or Quit.

Windows acceptance checks: start from a paired PC, confirm the icon and connected status, pause and verify the dashboard reports not ready, resume and verify an authorized action works, Quit and confirm the agent stops while the pairing is retained, then use **Start agent**. Verify the icon and connection return without opening enrollment. Confirm duplicate starts produce only one tray icon. A test run without Windows validates the status, job dispatch and startup command logic, not the native notification area.

### Report an error

Right-click **Cafe Home Agent** and choose **Send error report...** after a failure. Review the component, build, action, step, outcome, elapsed time and report ID before sending. Nothing is uploaded on Cancel, from the regular poll, or from **Open logs**. The optional report uses the existing Sentry project but never attaches a log, local path, credentials, pairing material or PC information. Save the report ID if you need to follow up. Repeated clicks for the same failure don't re-send, including if the first send couldn't be confirmed.

Before enabling on real PCs, verify the project's IP-address scrubber (Sentry necessarily receives the HTTPS transport connection). Confirm any email notifications separately. Test locally with `powershell -NoProfile -File home-remote/Test-HomeErrorReport.ps1`. The fixture verifies preview/consent, bounded envelope fields and redaction with a stubbed send, and can produce a labeled synthetic envelope. It does not contact Sentry or change Windows pairing.
