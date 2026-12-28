# Home desktop matched startup benchmark plan (review only)

Target: verified Cafe shortcut/first paint under one second without stale
profile actions. The currently merged hidden Tools work avoids thirteen
hidden buttons and one manual-DPI panel before first paint; its actual
wall-clock benefit is **unknown**. Native hidden-UI test success is not a
startup benchmark.

## Exact candidate admission

Compare Home 2026.12.27.3 (closest prior immutable runtime) to future
2026.12.27.4 built from exact reviewed source
`07d9f528f5ab384edcfeda5dc78a70c07ceaf9f5`. 27.1 is a separate optional
historical reference and should not replace the closest baseline. At plan
creation 27.3 public release ID 499777651 was observed immutable, non-draft,
prerelease, tag `cafe-github-home-v2026.12.27.3`, exact source
`0b714a60df57955614bf17aba59e5b1bd0802832`; ask GitHub for this metadata
again before use. Exact 27.3 asset pins:

| Asset | ID | bytes | SHA-256 |
|---|---:|---:|---|
| cafe-home-runtime.manifest.json | 953327679 | 382 | 4f6b715c22a87f8e30caad57a4681bc8cef73b848bc082bbe5e07296ccc9329c |
| cafe-home-runtime.zip | 953327683 | 311764 | 6f8d1bc71742ecdacaf9f88b2bd0eba5baf142a85506296f2bed2e6e524a6422 |
| runtime-proof.jsonl | 953327680 | 11808 | c62508b8594e8325ebf7908c7e8a9a74d9ea8c3905bfbb3542a9a4decaf66c32 |

27.1 tag resolved to `8f53b2a87694ecf1dbb0303f1e35a24d92ee56eb` but
the bounded public metadata read failed; it remains unknown for this plan.
27.4 now has immutable public release ID 499954128, non-draft prerelease tag
`cafe-github-home-v2026.12.27.4`, and exact source
`07d9f528f5ab384edcfeda5dc78a70c07ceaf9f5`. Its observed asset pins
are below; recheck release/tag metadata before use.

| Asset | ID | bytes | SHA-256 |
|---|---:|---:|---|
| cafe-home-runtime.manifest.json | 954176143 | 382 | 481d8a831af658775eda3694d72323c6b5d59291d0db645f545809579b7b1d74 |
| cafe-home-runtime.zip | 954176141 | 316278 | 725ffe82430ff6b19b2f6b6ceabb7eb86dc9fb6e83f06380b49913eacc994398 |
| runtime-proof.jsonl | 954176140 | 11898 | 93e28f71684831e2598d16a03d860ee8382c5b63bb276d789c8c228cf8f63276 |

Publication alone is not install authority. Retain Controller 26.6 only if the
independently approved enrollment and exact verified compatibility route
already establish it for the disposable account. Do not use a raw portable
BAT, untrusted verifier/trust root, the local unsigned Codex 01c7be5 package,
ad-hoc signing key, or fabricated receipt.

Use the existing independently pinned verifier/root and production
`Test-CafeGitHubRuntimeRelease` / retained slot verification. Verify source
ref, commit, attestation signer workflow/digest, exact release identity,
closed ZIP inventory and hashes. A missing/expired artifact, mismatch,
permission failure or unverifiable candidate stops admission. Do not
install, publish or activate anything from this plan.

## Two different scopes

1. **Proof-only comparative measurement:** the existing independent
   [Measure-CafeHomeRuntimeProof.ps1](Measure-CafeHomeRuntimeProof.ps1)
   already measures exact authenticated scratch release and retained-slot
   proof with real Windows trust checks, independently pinned verifier/root,
   bounded iterations, and tamper/lease-negative checks. Same disposable
   Windows host, alternating version order, fresh PowerShell per cold
   process observation and warm repeated verified opens. This never
   executes the payload and needs only independently verified release
   inputs. Record per-run stage/proof timings and Unknown. Do not add these
   results to another clock to infer a first-paint time.
2. **Actual shortcut/UI measurement:** requires separate owner approval,
   verified same-family disposable enrollments, real paired boot receipt,
   authenticated Controller and fixed native sign-in/desktop route with
   unchanged task, independently verified selected runtime and rollback.
   The existing hosted Home route prequalification creates only an inert
   standard-user task witness; it cannot authorize an installed Home
   runtime or create a real paired boot receipt. The current first-enrollment
   authority blocker must be resolved first. Do not create fake production
   proof, pair the gaming PC, invoke the runtime directly, or install a
   runtime-only release as a first-enrollment seed. Until this premise is
   genuinely available, full Home shortcut/first-paint evidence is blocked.

## December 28 proof-only observation

The exact 27.3 and 27.4 immutable release assets were downloaded into
disposable scratch and their sizes/SHA-256 values matched the public release
metadata above. The local trusted `gh.exe` and root matched the pinned hashes
in source; Authenticode reported Valid. `Measure-CafeHomeRuntimeProof.ps1`
used those inputs with a 27.1 floor and two iterations per version. It
executed no Cafe payload or installed component.

| Version | Release-proof total ms, iterations 1/2 | Retained-slot proof ms, iterations 1/2 | Final fresh proof | Script exit |
|---|---:|---:|---|---|
| 27.3 | 733 / 331 | 565 / 430 | Passed | 0 |
| 27.4 initial | 702 / 395 | 572 / 430 | Passed | 1: scratch cleanup denied access to its copied `gh.exe` |
| 27.4 cleanup-retry rerun | 708 | 562 | Passed | 0 |

Each run rejected modified payload/proof files and wrong source, verifier and
root pins. The initial 27.4 cleanup failure meant that run as a whole did not
pass; the bounded same-path cleanup retry subsequently passed on a fresh
one-iteration run. The first run's intermediate proof rows remain diagnostic.
Neither set measures
shortcut dispatch, Paint, fresh profile settlement or a cold desktop launch.
No startup improvement follows from these numbers. The generated 27.4 scratch
directory is retained because cleanup failed; it is not an installed slot.

## Actual UI harness integration after genuine admission

Reuse the established disposable standard-user supervisor shape and exact
native UIA/MSAA observation techniques from
`hosted-core-routine/Invoke-HostedCoreMatchedStartupTrial.ps1`, not Core's
EncodedCommand or Core-only V1/V2 timing-footer identity. For Home, establish
the exact shortcut target, admitted fixed Controller/native parent, actual
same-owner session/PID/start-time lineage and single newly opened Cafe
window before any UI read. Require the expected selected version/runtime
proof and no outstanding handoff, CS2, other window, active command, job or
competing maintenance at every trial. Fail uncertain identity; never
enumerate or emit unrelated process command lines or private values.

Each run: start one ordinary verified shortcut using the external monotonic
clock. Observe the exact same window's first visible state and terminal
`Checks finished` footer; record separately as external click-to-first-
visible and click-to-settled (first visible is not proof of actual Paint or
usable profile). Read the exact existing fixed footer/source label; only
Backend source with the expected currently selected profile and exact
revision checked independently is comparable as fresh. Mirror,
LocalFallback, LocalPending, Checking and Unknown remain separate outcomes;
never count as a fresh Backend trial. No profile Apply, capture, launch,
login, settings write or update is needed. Reuse existing exact stale-read
regressions (pending local edits, changed profile selection/request, current
revision and digest, fallback, canceled window) independently: elapsed time
does not authorize an action, and fresh action data is still verified by its
ordinary action entry.

After settling, select only the existing **Tools & Apps** tab; record
click-to-ready Tools controls for both versions because 27.4 defers their
construction. Invoke only **Startup & API Timings**, read its exact numeric
header—not raw timing rows, paths, account or profile data—and close that
dialog and the same observed Cafe window normally. Never force-close an
unrelated process or repeat an uncertain launch. Confirm the admitted slot,
pair/task/Controller/route and settings remain unchanged; if a trial fails,
stop and preserve the previous verified runtime as the approved fallback.

The existing Home controller dispatch log uses one bounded, timestamped line
per attempt with stage values ending at `PayloadDispatch` or `Aborted`;
there is no version/PID in the row. Only consume one genuinely appended line
from the known ordinary trial on an independently pinned controller, under
exclusive trial sequencing; missing/duplicate/rolled/full or ambiguous rows
are Unknown. Do not trim/rewrite the file. This record is not a stopwatch
click-to-window trace. The app dialog's DashboardReadyMs/StartupElapsedMs
uses the launcher-relative timing clock, not the external monotonic clock.
Report these separately, never sum or subtract between clocks.

The new review-only `hosted-home-route/CafeHomeStartupNumericReview.psm1`
parses the exact existing UTC fixed-stage line and exact en-US numeric
dialog heading/read-source label. It emits only bounded numeric values and
fixed labels; missing values remain null/Unknown; an existing stage clipped at 60000 ms
is emitted as a lower bound (at least 60s) and excluded from exact stage
medians. Duplicate/unexpected, nonnumeric/coerced values or mixed clock
inputs are rejected. It does not read files, prove identity,
operate the UI, launch or install anything. Its hosted fixture exercises
only synthetic numeric input, **not proof, enrollment or measured timing**.
Other UI locales or uncertain values remain Unknown rather than guessed.

## Trial matrix and report

Use the same disposable hosted Windows image, physical/synthetic test
hardware, network endpoint, verified controller/trust pins, identical fresh
profile/revision and exact ordinary route. At least three fresh-process cold
and three warm normal openings per version; label cold as fresh process
first launch on the same host (not reboot or OS-cache flush) unless a
separate matched boot experiment is performed. Alternate paired order
A/B, B/A, A/B to limit order effects; avoid concurrency. No clearing caches,
credentials, settings or network data to manufacture a speedup.

Retain source/artifact/proof pins and fixed per-run numerical values:
external first-visible, settled, time to Tools entry, app paint and checks,
native proof/dispatch stages, read-source/freshness classification,
completion/failure and Unknown fields. Report median and worst per metric,
per version and cold/warm group, known/unknown counts and exact sample
values, including outliers/failures. Compare only like-for-like fresh Backend
rows and report exclusions. Under-one-second physical first paint requires
a correlated real Paint witness on the actual verified route; the present
Home app clock and external first-visible witness cannot establish that
alone. Keep all mandatory verification before opening and preserve normal
fresh action verification.
