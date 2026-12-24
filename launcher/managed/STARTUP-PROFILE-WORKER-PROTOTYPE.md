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
