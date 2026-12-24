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

Reproduce with `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy
Bypass -File tools/Test-CafeStartupProfileWorkerPrototype.ps1` on a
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
