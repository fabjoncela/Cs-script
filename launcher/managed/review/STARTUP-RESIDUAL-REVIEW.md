# Startup residual diagnostic review (not a production source change)

The exact Core .26.4 matched hosted review, run 51970373706, aggregate receipt
artifact 17919674633 SHA-256 `6d746f57956c6ef852dbf7986a04aa9d4480e42d58c85d449dbb43c1ce8e5c5d`, recorded three starts with fresh Backend. Median first-visible 3396 ms;
mandatory proof 645 ms; held parent preflight 310 ms; child host boot 146 ms;
child reverify 63 ms; child payload prep 25 ms; child parse/invocation 350 ms;
payload entry to paint 1140 ms. Existing V2 compile 71 ms and layout 267 ms
leave roughly 802 ms of other initialization (these are separate median
stages, not a complete reconstructed stopwatch timeline). The Home .405
Explorer baseline also found ~1.66s dispatch-to-window, while #416's native
parallel staging fixture did not consistently improve elapsed time. Do not
weaken proof, parsing, held paths, local authority or immutable source.

The existing `CafeTimingTrace` already collects fixed local startup rows with
start offset, elapsed, completion and outcome. It uses its own app-relative
clock initialized after the timing helper is loaded; this is **not** the
parent V2 payload-entry clock, and must not be subtracted directly from
another clock. The review module projects only closed known numeric stages
and fixed state labels. Missing, incomplete, failed or post-paint rows are
explicitly -1; Later groups are excluded. Parent rows remain visible but
excluded from additive coverage. An interval union rather than a sum avoids
nested/double-counted durations. The remainder is *unattributed in this
clock*, not known device work or automatically avoidable time. No raw row
name, private URI, account/profile identifier or process path is emitted.

The external source-review transform adds 8 exact timing blocks for 5 spans:

- initial work after the existing launcher-initialization row begins, before
  profile definition (already measured native helper span may overlap);
- profile definition completion to device settings;
- existing `Load-FaceitDeviceSettingsAtStartup` call itself (no changed
  permissions, freshness, data reads or error semantics);
- device settings completion to existing local profile settings row;
- profile settings completion to dashboard construction.

The existing detailed dashboard, profile/device and helper rows otherwise
remain unchanged. Core's hidden Tools/DPI work is Later; absent row does not
mean zero milliseconds. No code/profile actions, layout or startup behavior
are moved or replaced. The exact source transform accepts independently
pinned held bytes only, requires unique ordered top-level anchors, verifies
native syntax, removes each exact inserted block and checks the original byte
hash. It returns a distinct in-memory `StartupResidualSourceReviewOnly`
candidate, does not write or run it, and cannot authorize or install it.

## Fixture evidence

Native Windows PS5.1: bounded numeric union/refusal, duplicate and nonfinite
refusal, no private-data projection, actual native timing-class snapshot
compiled from the exact known timing-only C# source and exercised with a
synthetic interval, raw source structural transformation/reversal, negative
wrong-source/duplicate-anchor/reinstrumentation tests passed. The exact
independently verified archived Core 26.6 and Home 26.8 payloads also passed
native syntax and original hash reconstruction:

| Archived review payload | Original SHA-256 | In-memory diagnostic candidate SHA-256 |
|---|---|---|
| Core26.6 | `2764dcfee3204a1811506f654753c2cc96442b76aeae4b16548018c7c4db15ef` | `bf35412470600e0b1ba35d14a4d9642cfcce2fd714088e42286a1fb9ea31acfc` |
| Home26.8 | `8b78f1a72bb70375748a9e0a1b90a93b2d0ea56521f8e78b55111b995b9a2554` | `8a5edb2620042599137f9d976a28df6e96e3fdce0b2158f8435768a70f410ce3` |

No diagnostic candidate is materialized or executed. This measures only a
native synthetic timing interface, not actual startup timings for the five
new spans. The PR-only job runs the inert fixture. Future measurement needs a
separately reviewed, independently attested diagnostic-only candidate and
ordinary disposable standard-user first-paint observer; collect the bounded
numeric projection alongside the existing V2 clock, no live PC changes or
performance claim. Do not wire this experiment into normal builds or releases
until independent review and matched evidence warrant it.
