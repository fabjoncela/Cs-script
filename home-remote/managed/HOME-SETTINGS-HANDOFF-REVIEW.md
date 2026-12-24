# Verified Desktop to tray Settings handoff (source review)

The existing official managed Cafe Settings dialog runs from a verified held
Desktop payload, but does not own the live controller Boot and thus cannot
show the real Starter setup/Prepare pilot callbacks. Do not copy those
callbacks into a portable or standalone Settings window or initiate enrollment
from a second host.

The new Home-only runtime marker and controller listener implement a fixed
Settings request only. The official Desktop verifies its held context and
matches a fresh local Agent snapshot to the current verified runtime's build,
process ID, start timestamp and session. The pipe name derives from the exact
owner, current pair, controller, runtime version/source, session and Agent
PID/start. The controller uses an owner-only protected DACL and kernel local
client restriction (PIPE_REJECT_REMOTE_CLIENTS), first-instance and one-client
native pipe. Both peers verify local native PID/session and the expected server
start identity; the server additionally checks the authenticated client owner
SID. Wire data is only fixed request/ready/commit/accepted bytes, never a
command, path, pairing secret, arbitrary argument, runtime or setup approval.
Each connection is consumed once; timeout/disconnect/wrong identity/rejected
eligibility does not queue a future request. An unconfirmed committed request
is not retried automatically. Acceptance means the tray accepted the local
Settings request, not that the dialog has already painted or setup succeeded.

The official Desktop button closes its normal Settings window and releases its
named modal mutex BEFORE sending the fixed request. A new controller+new runtime
are both required. Older controllers show a disabled action and manual tray
instruction; older/stopped/restarted or mismatched Agents refuse the fixed
request and show manual tray Settings guidance. The tray's existing timer, not
a service or network loop, consumes the request. The commit path rechecks local
unlocked desktop, no CS2 or active job, exact managed release and current owner/
pair/route, and acquires existing activity and Settings modal mutexes. It releases
the activity fence before running the existing Settings item on the same STA
thread, retaining modal exclusion so no duplicate window can open. Starter
approval and enrollment remain their existing separately confirmed operations.
No new controller resource leaf is required; the private protocol is in the
existing independently attested SignIn module. A fresh controller and runtime
must be built and independently verified together; no changes to .18 or live PC.

Native fixtures: real owner ACL, kernel local-only pipe, peer PID/session, exact
one-shot handshake, wrong identity/negative eligibility, changed commit guard,
actual isolated Desktop callback, stale/no replay; actual tray callback using
existing activity/modal fences with no lease held during Settings event, CS2/
busy/invalid proof refusal, and source check that Desktop releases first. Existing
HomeRemote, readiness, managed setup and Home sign-in recovery suites pass. No
real desktop launch, enrollment, or installed process change was performed.
