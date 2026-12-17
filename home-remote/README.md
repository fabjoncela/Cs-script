# Café Home Remote pilot

The Windows tray app is named **Café Home Agent**. It embeds the Café dashboard favicon, so its icon does not require another download.

The desktop setup lives in `cafe.bat` under **Settings → Home PC → Home PC Remote Control**. It is unrelated to the café website user flow. Internet Café mode does not fetch or start the new agent. This pilot targets a single Windows PC and one Tailscale owner. It has no remote shell, no passwords for Windows sign-in, and no exposed LAN service.

## Run a controlled pilot

1. Set up the ProDesk dashboard using the [backend Home Remote guide](https://github.com/fabjoncela/cafelauncher-backend/tree/main/home-remote). Only private Tailscale Serve is supported.
2. Open the Serve address on your iPhone with Tailscale on. Press **Pair PC**. On the Windows PC (also able to reach the Serve URL), open Café Settings, select **Home PC**, open **Home PC Remote Control**, and paste the Serve origin and one-use secret. Check only the actions you want to expose. Windows exchanges the short-lived secret once for a separate device token protected via DPAPI for that user. The dashboard never needs your Windows password or PIN. The add-on registers a current-user, non-elevated sign-in task only after successful pairing. The task verifies the same pinned file again before starting the agent. If endpoint policy prevents task registration, leave Remote Control off and review it with the PC administrator.
3. From a development checkout, use **`cafe-test.bat`**. That mode can stage the adjacent `home-remote/HomeRemote.ps1` if its bytes match the SHA-256 pin in the launcher. Normal released builds fetch the PowerShell add-on only when you explicitly choose Install, and verify it against the launcher's pin. Pairing is not a release-publishing operation. The pilot uses a pinned digest from a trusted launcher; no separate add-on signing infrastructure is configured.
4. Confirm **Café ready** from the phone and test the chosen buttons. Results distinguish launch requested, app not found, and Steam detected; they never include local paths or credentials. Then power off Windows with **full shutdown**, keep AC and wired Ethernet connected, and test **Power on** from an iPhone on cellular. If no check-in appears, first verify local S5 wake and the PC's network/firmware before changing the dashboard. Sleep does not count. A powered-on PC with no signed-in Windows agent will still be shown as awaiting check-in; the dashboard has no pre-login heartbeat. Use a separate supported sign-in method. A physical fallback power controller is not implemented in the pilot.
5. To stop, unpair from the dashboard or choose **Unpair PC** in Café to stop the agent without uninstalling it. To uninstall, use **Remove add-on** in Café. If network revocation failed on Windows, the local agent still stops; use **Unpair PC** on the dashboard to revoke the device and stop offering Power On. Revocation cancels queued work but cannot undo a launch already in progress.

## Development checks

```sh
pwsh -NoProfile -File home-remote/Test-HomeRemote.ps1
```

The Windows tests simulate action logging and worker dispatch without pairing, launching apps, or waking a physical machine. The dashboard and its tests live in the backend repository. The pilot leaves the existing FACEIT code, stored credentials, and café web runner unchanged. Moving the older FACEIT-only payload out of the base launcher is separate from the tested new-agent packaging.

### Action logs and responsiveness

Completed desktop actions appear in **Show Logs** and in `%TEMP%\CafeLauncher.log` with the `[remote]` tag, the action outcome, and the Windows execution time in milliseconds. It records only fixed action names and outcome labels, never the pairing secret, tokens, or request identifiers. A launch request means Windows accepted the start, not that the app finished opening.

A ready Home PC checks for jobs about once a second and checks again immediately after reporting a result. It backs off to three seconds when not ready or the connection fails. Internet Cafe mode does not run the agent. The ProDesk dashboard refreshes more quickly only while an action is pending; starting Steam or another app may still take longer.


### Windows tray controls

After pairing, Windows shows a **Café Home Remote** icon in the notification area (it may be under the hidden-icons arrow). Right-click it to **Pause** or **Resume** new desktop launches, **Settings** (the same Home PC Remote Control dialog as in Café), **Open dashboard**, **Open logs**, or **Quit until sign-in or Start agent**.

- **Pause** prevents new remote desktop actions and keeps the dashboard connection alive. The dashboard reports **Agent not ready** rather than offline. Actions already started are not canceled. Closing Café itself does not pause the agent.
- **Quit** stops the agent without unpairing the PC or removing its existing sign-in task. To bring it back right away, open **Café → Settings → Home PC Remote Control → Start agent**. This uses the verified add-on's own non-elevated startup command; it does not ask for a new pairing secret.
- The dialog shows whether the local tray agent is running and how recent its last successful dashboard check-in was. A locally running agent can still be unreachable or be rejected by the dashboard. **Last power-on check** is separate history: after an agent check-in, it shows the latest dashboard wake time and Tailscale probe result when available. A reachable peer does not prove Windows sign-in. Older dashboards may send no history; Settings does not query the server directly. When updating the previous trayless build, the first **Start agent** replaces its recognized program while preserving the existing task's sign-in settings and pairing.
- While CS2 runs in the same signed-in Windows session, remote **Open Steam** and **Open NVIDIA Control Panel** are blocked rather than queued, so they cannot unexpectedly take focus after the game. Café logs the specific reason. Status, **Detect PC**, other permitted remote actions, and local Café buttons continue to work.
- **Unpair PC** in Café asks for confirmation, stops the agent, removes the sign-in task, and revokes dashboard access. To reconnect after unpairing, generate a new pairing secret. **Remove add-on** also deletes the installed agent. Neither is needed for a temporary Pause or Quit.

Windows acceptance checks: start from a paired PC, confirm the icon and connected status, pause and verify the dashboard reports not ready, resume and verify an authorized action works, Quit and confirm the agent stops while the pairing is retained, then use **Start agent**. Verify the icon and connection return without opening enrollment. Confirm duplicate starts produce only one tray icon. A test run without Windows validates the status, job dispatch and startup command logic, not the native notification area.
