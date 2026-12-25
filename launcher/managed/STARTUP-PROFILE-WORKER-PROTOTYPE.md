# Review-only startup profile worker prototype

On the paired-PC hardware, Windows PowerShell 5.1 ran the unchanged native
`Test-CafeStartupProfileRefresh.ps1` fixture with its actual extracted
launcher functions, fixed inert mocked transport (each of three reads
400 ms), and original UI-side validation/commit gates under two test-only
worker transports. No network, live UI, installed profile or settings,
remote action or package was touched.

| Sample | Existing isolated process worker dispatch/commit | Private runspace prototype dispatch/commit |
| --- | --- | --- |
| 1 | 195 / 1852 ms | 29 / 1322 ms |
| 2 | 201 / 1821 ms | 29 / 1308 ms |

Both transports passed actual existing fixture assertions: async dispatch,
UI-thread verified commit, delayed local edit, newer request, changed cache
file, failed backend/mirror retention, revision floor, independent normal
profile action, valid mirror fallback, stale mirror and pending local
intent. The prototype serializes the single child result before returning
to the original UI-side gates. A separate cooperative mock Sleep
cancellation requested BeginStop in 1 ms and observed Stopped at 26 ms; no
partial result was committed. The observed approximate 500 ms reduction
is a **mock profile freshness improvement hypothesis**, not real installed
startup, native proof time, or physical first paint.

Reproduce with `powershell.exe -NoProfile -NonInteractive -File tools/Test-CafeStartupProfileWorkerPrototype.ps1` on a
disposable native test machine/checkout. It wraps Start/Receive/Remove-Job
only in the fixture scope; no production loader reference or BAT edit.

Do not wire this into release before reviewing process-isolation behavior.
Real Get-CafeHttpBytes uses synchronous HttpWebRequest and modifies the
process-global ServicePointManager TLS protocol within the existing separate
worker process. A same-process runspace shares that static state; preserve
current behavior by independently reviewing a per-request/cancellable
transport or retain the original process isolation. Prove nonblocking
cancellation and bounded close with real inert hostile/slow local transport
in a disposable test; cooperative Sleep does not establish that a blocking
network read aborts. Test owner UI close, duplicate worker/cancel,
late response, max HTTP sizes, no partial commit, stale revision,
mirrored fallback and no additional network/polling. Maintain actual
first-paint ordering, verify portable BAT/seed cap and all modes, and
never change proof/security checks just for startup speed.

No production change or deployment is authorized by this prototype.


## Additional transport prototype (loopback, no production URL)

`tools/Test-CafeStartupCancellableTransportPrototype.ps1` starts a
disposable TCP fixture bound only to loopback with an ephemeral port. It
does not access user services or an external Internet endpoint. Native
Windows PowerShell 5.1 has a per-handler writable SslProtocols property;
setting TLS1.2 leaves process-global ServicePointManager.SecurityProtocol
unchanged. A prototype HttpClientHandler disables redirect, uses
ResponseContentRead with MaxResponseContentBufferSize, a linked
cancellation/deadline, and releases all response/client resources. Tests
observed valid fixed revision/body at 82 ms, canceled stalled headers/body
at 129/131 ms (120 ms CancelAfter), refused over-cap Content-Length and
chunked payload, refused redirect, and rejected a stalled body at 165 ms
(160 ms total timeout). No partial bytes were returned and every fixture
accepted exactly one local connection. Running in a bounded local disposable
process proves this HTTP transport's loopback behavior, not actual HTTPS
or UI close under DNS/TLS/proxy/service failures.

Production needs the existing exact HTTPS host allowlist and path/size/
revision/hash behavior, normal proxy policy (fixture deliberately disables
proxy because loopback), identical headers and mirror semantics, actual
real TLS and system-default policy review (not blindly force an older TLS
version), no ambient credentials or global TLS changes, bounded fallback,
and UI cancellation that invalidates current token first then requests
cancellation off the UI thread. ResponseContentRead+MaxResponseContentBufferSize
enforces the cap across unknown/chunked lengths. A fixed total deadline is
stricter than the current separate per-request/read timeouts and must be
reviewed as a deliberate fail-closed compatibility change, not silently
alter retries. No replacement of current startup worker until native
production-equivalent tests prove all paths. No production loader reference.


### Independent isolation/privacy review before implementation

A separate read-only reviewer verified that these files have no production
references. The loopback transport does not yet prove actual TLS handshake,
certificate/hostname validation, DNS/TLS stall, normal proxy and integrated
Windows authentication behavior, or UI close. Retain the existing exact
allowed HTTPS origins/ports and fixed expected path families; explicitly
reject userinfo, unexpected query/secret input, and all redirects even to a
same host. Keep fixed User-Agent, Accept and no-cache headers. Preserve
standard certificate/hostname checks; never add custom permissive
validation. Disable cookies and default/ambient credentials, do not add
authorization headers or proxy credential fallback. Validate true system
TLS policy and current platform compatibility without changing static
ServicePointManager. The actual startup implementation must retain normal
verified transport behavior or fail closed to reviewed existing worker,
not downgrade hosts, proof or authentication.

Use a closed result DTO of exact snapshot bytes/verified revision and
bounded stage/status only, never serialize credential/session/global data,
full URLs, response bodies in diagnostic text, or raw network exceptions.
A runspace shares environment and static assemblies; unlike a process it
is not an isolation/security sandbox. Execute only the fixed pure read
closure already supplied to the existing worker, not settings/credential/
task/write logic. Require same snapshot revision/hash + fresh UI token
before any existing commit. No mirror or retry after cancellation or
invalidated generation.

The prototype's fixture Remove-Job can synchronously Stop/Dispose for
controlled cleanup; **do not use that on the production UI thread**. UI
FormClosed invalidates current generation first and requests cancellation
off UI, returns/close without waiting, retains sole worker ownership until
bounded acknowledgment, then disposes off UI; no overlapping new request
or stale callback, no force-stop of current UI process. Test actual form
close vs completion race, 2/3 partial backend then mirror fallback,
cancel during DNS/TLS and slow headers/body, true HTTPS with trusted,
untrusted and mismatched fixture certificate, hostile proxy and total
workflow deadline. No live user URLs/credentials or security bypass.
Only after these native isolated acceptance tests and explicit reviewed
integration may the candidate replace the current process worker.


## Independent managed-package source candidate (not deployed)

The separate candidate injects five closed reviewed functions only while
building independently attested managed Core/Home packages. A 33-byte
non-executable raw BAT marker selects the exact generator location; the
original portable process worker is preserved and renamed only in the
packaged output for a fixed fallback before a candidate has started.
Legacy/RSA/portable generation remains unchanged apart from the marker.
Packages retain their original closed runtime file inventory and pinned
HomeRemote. No new executable, persistent service, updater, Home Agent
poll or public Web Runner change. Native transition/release fixture
confirmed raw 998778 bytes, generated seed 999639 and target 998779, CRLF,
861-byte pin overhead and exact proof behavior; the raw marker is not a
change to executable parser tokens.

Actual generated Home and Core scratch fixture source passed all existing
initial profile, stale edit/revision and mirror fallback cases with mocked
transport. Initial cold candidate dispatch including C# type compile was
about 200-245 ms, completion about 1598-1715 ms; baseline process samples
were 195-201 / 1821-1852 ms. Thus cold mock improvement may be modest,
and no genuine .18/other production first-paint or network timing is
established. It preserves first-paint ordering; do not lower the delay
because of this alone. Prior native hidden actual generated FormClosed
witness canceled in-flight/late-result races without visible UI and released
at 64/30 ms, exact candidate transport-body loopback passed capped
responses, redirect refusal, delayed header/body cancellation and unchanged
global TLS. The final late-blocking cleanup and injected timer-creation
failure cases are separate additional regression tests; their exact final
run must pass review before integration. The prototype's original mocked
runspace benchmark remains independent.

Candidate uses one exact-start read worker, the existing fixed pure
function closure, independently isolated runspace scope, closed serialized
snapshot and original UI-side stale token/selection/revision/owner gates.
The exact allowed backend origin/port and FabMode profile/graphics/CFG
paths, existing mirror origin/path and fresh GUID nonce, fixed headers,
no redirects/cookies/ambient default or proxy credentials, per-handler TLS,
max buffered response and cancellation passed loopback source test.
There is a 12-second absolute per-read limit rather than old separate
request/read timeout, and a 90-second whole worker cancellation deadline
(three backend plus four mirror reads, no mirror after cancellation).
This is a deliberate stricter failure-bound policy requiring exact review;
local pending profile remains untouched. The existing process worker is
only a pre-dispatch fallback (no duplicate in-flight requests).
FormClosed invalidates before requesting cancellation off the UI thread;
after 2+2 seconds a still-running native pipeline registers one late
terminal cleanup instead of disposing unsafely or blocking UI.

Before production release, still exercise actual standard-user disposable
HTTPS trusted/untrusted/mismatched certificate, normal/misconfigured proxy
and DNS/TLS stall, actual full window first-paint, native timer failure,
late cleanup, cancellation vs partial/mirror race and measured cold/warm
startup on authorized idle PC. Do not trust loopback alone for real TLS
or promise an FPS/first-paint improvement. Preserve existing standard
certificate verification and no user trust mutation. This candidate is
specifically excluded from the already built .20 release.
