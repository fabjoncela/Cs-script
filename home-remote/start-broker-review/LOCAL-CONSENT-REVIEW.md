# Home starter local enrollment review

These source helpers are not exposed by current Cafe Settings. A future trusted Home
installer must validate the independently approved private Serve origin, current pairing,
exact signed starter and agent payloads, and visible local opt-in before contacting the
backend enrollment endpoint with the full paired bearer. The backend issues a separate
start-only credential. Pass it as a SecureString to the local record producer, never
log it or accept a server-provided path, scope or origin.

The first-run producer checks the exact current paired Device.json hash, verifies the
signed starter approval and publishes starter-scoped.json with a DPAPI CurrentUser
credential first. It publishes the independently bound starter-consent.bin last. A
crash between them leaves no usable consent. It never writes starter-lifecycle.bin,
which belongs to the compatible local agent after a genuine deliberate Quit. It also
does not create or run a task or a process.

Disable remote start must create the local StarterOff barrier first, then allow the
trusted controller to stop the reviewed broker task and revoke the scoped credential
without touching the full pairing. The barrier wins even when backend/revoke traffic
is unavailable. This review refuses to clear it or overwrite existing records; a future
re-enable must prove the old instance is stopped and retire the exact old credentials,
then obtain fresh explicit opt-in and a new scoped credential.

Windows fixtures use an isolated folder and synthetic bearer only. They confirm the
existing broker reader accepts the emitted protected credential, the consent binds the
exact Home version/owner/pair/origin/agent, changed pairing is rejected, refused calls
leave no records, and disabling is sticky. No real starter credential, task, listener,
network request or installed profile was written.
