# Core hosted Windows fixture balancing (source-only)

Do not remove checks to reduce CI time. The historical required job names,
Core aggregate dependency/result gate, all workflow event/PR/push conditions,
checkout behavior and release/publication jobs stay unchanged. No new runner
job, artifact trust or cache is introduced.

Two prior real hosted syntax runs (seconds from first to last job log line,
including that job's setup/checkout but not its preceding queue):

| Existing job | #500 run 52143934559 | #509 run 52148081391 |
|---|---:|---:|
| Core launcher/timing | 107.9 | 120.2 |
| Core managed installers | 116.8 | 116.6 |
| Core managed startup transport | 105.1 | 102.3 |
| Core managed lifecycle | 109.5 | 91.5 |
| Core Home worker | 65.8 | 78.5 |

In #509 the launcher/timing step that exercised raw startup timing and
profile refresh took 34.2s (job 161252347122). Installer portable
transition alone took roughly 34.3s between its prior and final fixture
completion messages (job 161252347153). Managed worker startup did both
generated families in sequence, including ~29–34s each of profile refresh,
plus the existing native cancellation/transport checks (job 161252347185).
The required aggregate itself took 0.23s; Windows job starts varied by
nearly 48s across the same run. Total workflow elapsed includes runner
queues and unrelated parallel jobs; do not infer a guaranteed saving.

The source review retains the exact full default `Both` invocation of
`Test-CafeManagedStartupProfileWorker.ps1`. The existing required
PowerShell source job gains the unchanged raw startup timing and
profile refresh invocations (same shell step) plus a fresh PS5.1 generated
`-Family Home` invocation. Home runs the original shared hidden
FormClosed cancellation and exact loopback transport check once, as
before. Core's existing managed startup job runs the same generated
`-Family Core` checks including its own lazy Tools and Settings, skips
only the Home-only shared block it never sourced, and retains its
parallel backend, V1/V2, and PR-only TLS suites. The portable transition
test keeps its original exact fresh native PowerShell invocation and
exit guard, now in the Core managed startup job. Existing installer
assembly isolation and remaining fixture order remain intact.

Local static inventory comparison found no removed `Test-*.ps1`
references and exactly one additional generated-worker reference (split
Home/Core). All job IDs, the required Core aggregate block and the
release/publication blocks are byte-identical to the parent workflow.
Independent review and hosted actual native both-family, raw startup,
transition and existing required gate tests must pass.

Expected balance based on the prior timings is approximately 95–109s
per long shard rather than 120s, but this is not a measured improvement.
Compare actual same-check inventory and runner timing after native CI;
report both per-job duration and first-log-to-aggregate completion,
including queue variability. Never skip tests, shorten security/timeout
fixtures, weaken failure propagation or publish from this review.
