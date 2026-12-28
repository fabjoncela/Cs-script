# Durable installed-status diagnostics (source review only)

The separately reviewed native status capability produces exactly one bounded
Windows CRLF-terminated line. A verified exit zero is:

    {"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"YYYY.MM.DD.N","agent":"YYYY.MM.DD.N","controller":"YYYY.MM.DD.N","nativeStatus":"Unknown","observedUtcTicks":<18-digit UTC ticks>}

Runtime and Agent must be the same semantic version. Controller must equal the
separately independently admitted Controller version, not a hash-prefix guess.
Every version is a real Gregorian date and positive revision number. Fresh
proof must be within 15 seconds and nonfuture at capture, and duplicate or
older accepted timestamps do not refresh history. Any other success-shaped
output is refused.

A native exit 71 may carry exactly:

    {"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"<closed category>"}

The only native categories are OwnerScope, ActivityBusy, SelectionUnavailable,
ImmutableReleaseUnavailable, RetainedProofUnavailable, ScopeChanged,
SelectionChanged, CaptureExpired and ProjectionUnavailable. Exit 69, 70 and
72 map only to fixed admission, containment/capture and bundle/host classes.
Other exit values and malformed output map to fixed generic refusals. Any
stderr or over-limit output refuses; raw text, paths, IDs, digests, credentials,
exceptions, stack traces and exit numbers never reach diagnostic display.

The new CafeCenterDurableStatusDiagnosticsReview.psm1 supplies the following
pure source-review components to an independently reviewed future holder:

* ConvertFrom-CafeCenterDurableStatusCaptureReview parses the closed native
  capture and returns a fixed Outcome and either a typed receipt or null.
* New-CafeCenterDurableStatusHistoryReview starts per-window state pinned to
  the independently admitted Controller semantic version.
* Add-CafeCenterDurableStatusCaptureReview is the sole acceptance path;
  Add-CafeCenterDurableStatusEventReview may record only closed nonverified
  transport events. Neither calls the native host, retries a request or
  changes local configuration.
* Get-CafeCenterDurableStatusDisplayReview projects verified installed
  versions while fresh, explicit LastVerifiedStale and the actual last
  accepted version/timestamp after expiry/failure, or Unknown before any
  acceptance. Starter, native live status, live lease and Agent health
  remain Unknown; controls false and OperationAuthority None in all states.
* Get-CafeCenterDurableStatusDiagnosticLogReview gives up to 12 readable
  timestamp/category/label/bounded-millisecond rows. The log stays in the
  holder's memory; no default disk file, telemetry, public dashboard posting,
  environmental inspection or raw native exception capture. Unrecognized
  rows are not rendered.

The parser is a structural projection, never a source of trust or local
admission. A future native/holder build must authenticate its own exact
resources, the current installed selection, independent release proof and
owner scope before passing any capture. Existing fixed status hosts, their
receipts, .28.3 canonical selection, .19 rollback and existing holders are
unchanged. No actual installed observation or release is claimed by this
module.

Native Windows PowerShell 5.1 fixture:

    powershell.exe -NoProfile -NonInteractive -File ./launcher/control-center/Test-CafeCenterDurableStatusDiagnosticsReview.ps1

It covers multiple genuine-shaped semantic dates, malformed/unknown/private
output refusal, exact error category grammar, wrong controller and runtime
pair, future and 15-second expiry, duplicate/older timestamp rejection,
retention of actual prior version after failure, subsequent new receipt,
clock regression, bounded log and no live/control/operation authority.
Fictional inputs establish structural refusal only, not paired-PC proof.
