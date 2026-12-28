# Home Starter one-shot control transport (review only)

This is the local Windows adapter for the backend's proposed starter
enrollment and revocation. It is not part of Cafe Settings or the installer.
There is no task, scheduler, loop, endpoint deployment, or production change.

| Local operation | Fixed HTTPS POST | Authorization | Body | Exact success |
| --- | --- | --- | --- | --- |
| Enroll | `/device/starter/enroll` | Current full paired `SecureString` | `{"opt_in":true}` | `{"token":"…"}`, a URL-safe 43-character scoped secret |
| Revoke | `/device/starter/revoke` | Existing scoped `SecureString` only | `{}` | `{"ok":true}` |

Call the exported `Request-CafeHomeStarterEnrollment` and
`Request-CafeHomeStarterRevocation` only from an independently trusted
local Home controller. It must verify the pairing and approve the exact
private Tailscale Serve origin; a `.ts.net` hostname alone does not establish
that it is private or trusted. The adapter accepts only a canonical
`https://device.tailnet.ts.net[:port]` authority, confirms the same
non-elevated paired interactive Windows account, and refuses test mode.
There is no endpoint/path/method input. The .NET transport uses normal
Windows TLS validation, no redirects, proxy, Windows credentials, cookies,
or HTTP response cache, and bounded one-shot I/O. It never logs a response
or credential. HTTP can require a temporary plaintext authorization header;
the returned starter token is created from bytes as a read-only
`SecureString`, and the temporary buffers are cleared.

The caller owns both input secrets and must dispose them. Only a successful
enrollment returns a `ScopedToken`; dispose it after handing it to the
separately verified local protector. Require fresh, explicit consent before
opening the full paired token for enrollment. Recheck the current pairing,
approved origin and local consent before storing, then activate the local
starter only after verified local setup. If the response is lost or invalid,
the server may still have rotated the scoped credential; don't silently
retry or turn on the local starter.

Record local Off and the local stop/restart barrier **before** attempting
revoke. A network failure must not reopen the local starter or trigger a
fallback with the full paired credential. The adapter returns no secret
from revoke or any failure. `Unavailable` is not proof that the remote
operation happened or didn't happen; restore nothing locally on that basis.

Run `Test-CafeHomeStartBrokerEnrollment.ps1` in Windows PowerShell 5.1.
The fixture checks request settings without making a request, and exercises
exact envelopes, response refusal, secret scope, and consent guards with
inert fake tokens. No network socket, paired PC, existing credential,
Windows task, or production endpoint is used.
