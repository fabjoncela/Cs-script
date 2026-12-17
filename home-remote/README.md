# Café Home Remote pilot

The desktop setup lives in `cafe.bat` under **Settings → Home PC → Home PC Remote Control**. It is unrelated to the café website user flow. Internet Café mode does not fetch or start the new agent. This pilot targets a single Windows PC and one Tailscale owner. It has no remote shell, no passwords for Windows sign-in, and no exposed LAN service.

## Run a controlled pilot

1. On the ProDesk, save `dashboard.py` to a service account's directory. Run it with Python 3.10+ as a non-root user. Start with the two Tailscale status commands below. Pick an **unused** HTTPS port, for example 8443, and an unused loopback port, for example 8765. Never repurpose an existing Serve/Funnel port or reset the configuration.
2. Set these private service environment variables (examples only). Use the **gaming PC's wired MAC** and the broadcast address of the ProDesk's wired interface on the **same LAN** as that PC. Neither port forwarding nor a public endpoint is needed.
   - `CAFE_HOME_ORIGIN=https://your-prodesk.your-tailnet.ts.net:8443` (the exact Serve address, no final slash)
   - `CAFE_HOME_OWNER=your-tailscale-login`
   - `CAFE_HOME_MAC=02:00:00:00:00:01`
   - `CAFE_HOME_BROADCAST=192.168.1.255`
   - `CAFE_HOME_DB=/private/writable/directory/home.sqlite3`
   - `CAFE_HOME_PORT=8765`
3. Start `python3 dashboard.py`. After confirming port 8443 is unused and tailnet access is limited to the authorized devices, add the private endpoint:

   ```sh
   tailscale serve status
   tailscale funnel status
   tailscale serve --bg --https=8443 http://127.0.0.1:8765
   ```

   The service trusts the owner header that [Tailscale Serve inserts and sanitizes](https://tailscale.com/docs/features/tailscale-serve). Do not put this loopback origin behind Funnel, Cloudflare Tunnel, a general proxy, or a public interface. Access-control protection for Cloudflare is a separate follow-up. Do not expose this port to users or containers you don't trust on the ProDesk. For a persistent install use a dedicated user or user service; keep the database private. If rolling back, remove only this HTTPS port with `tailscale serve --https=8443 off` (verify it is yours first) and stop the Python service.
4. Open the Serve address on your iPhone with Tailscale on. Press **Pair PC**. On the Windows PC (also able to reach the Serve URL), open Café Settings, select **Home PC**, open **Home PC Remote Control**, and paste the Serve origin and one-use secret. Check only the actions you want to expose. Windows exchanges the short-lived secret once for a separate device token protected via DPAPI for that user. The dashboard never needs your Windows password or PIN. The add-on registers a current-user, non-elevated sign-in task only after successful pairing. The task verifies the same pinned file again before starting the agent. If endpoint policy prevents task registration, leave Remote Control off and review it with the PC administrator.
5. From a development checkout, use **`cafe-test.bat`**. That mode can stage the adjacent `home-remote/HomeRemote.ps1` if its bytes match the SHA-256 pin in the launcher. Normal released builds fetch the PowerShell add-on only when you explicitly choose Install, and verify it against the launcher's pin. Pairing is not a release-publishing operation. The pilot uses a pinned digest from a trusted launcher; no separate add-on signing infrastructure is configured.
6. Confirm **Café ready** from the phone and test the chosen buttons. Results distinguish launch requested, app not found, and Steam detected; they never include local paths or credentials. Then power off Windows with **full shutdown**, keep AC and wired Ethernet connected, and test **Power on** from an iPhone on cellular. If no check-in appears, first verify local S5 wake and the PC's network/firmware before changing the dashboard. Sleep does not count. A powered-on PC with no signed-in Windows agent will still be shown as awaiting check-in; the dashboard has no pre-login heartbeat. Use a separate supported sign-in method. A physical fallback power controller is not implemented in the pilot.
7. To stop, unpair from the dashboard and disable or remove the add-on in Café. If network revocation failed on Windows, the local agent still stops; use **Unpair PC** on the dashboard to revoke the device and stop offering Power On. Revocation cancels queued work but cannot undo a launch already in progress.

## Development checks

```sh
python3 -B -m unittest discover -s home-remote -v
pwsh -NoProfile -File home-remote/Test-HomeRemote.ps1
```

The tests simulate the HTTP browser→agent handshake, LAN packet, and PowerShell worker without signing into Windows, registering a real task, or waking a physical machine. The pilot leaves the existing FACEIT code, stored credentials, and café web runner unchanged. Moving the older FACEIT-only payload out of the base launcher is separate from the tested new-agent packaging.

### Action logs and responsiveness

Completed desktop actions appear in **Show Logs** and in `%TEMP%\CafeLauncher.log` with the `[remote]` tag, the action outcome, and the Windows execution time in milliseconds. It records only fixed action names and outcome labels, never the pairing secret, tokens, or request identifiers. A launch request means Windows accepted the start, not that the app finished opening.

A ready Home PC checks for jobs about once a second and checks again immediately after reporting a result. It backs off to three seconds when not ready or the connection fails. Internet Cafe mode does not run the agent. The ProDesk dashboard refreshes more quickly only while an action is pending; starting Steam or another app may still take longer.
