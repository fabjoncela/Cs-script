# Managed Home .18 read-only startup checkpoint (December 24)

No Cafe window was launched, closed, clicked or changed during this review.
The installed .18 runtime file SHA-256 is
`43ace5c16e27737f3cdc6f8e31feabee47393a90b6749732a4443b287de4e33e`;
its fresh Agent status reported matching build prefix, Ready and Online,
with a poll about 1.5 seconds old at observation. This is a local read-only
freshness observation, not a new package attestation or paired startup test.
The Cafe Setup Center window was not open. The .18 runtime is an immutable
published Home release, not a controller or standalone companion version.

## Existing measured startup stages

The fixed bounded desktop-startup log contained five prior successful
PayloadDispatch samples before the .18 slot directory last-write timestamp. They are **not an
actual .18 first-paint measurement**. This logger does not include a runtime
version per line; do not infer which exact older release supplied each line.

| Stage | Five observed prior sample times (ms) | Median (ms) |
| --- | --- | ---: |
| Runtime proof | 643, 658, 735, 649, 647 | 649 |
| Activity fence acquisition | 33, 215, 494, 31, 637 | 215 |
| Controller bootstrap | 237, 243, 284, 239, 272 | 243 |
| Native staged host | 266, 262, 257, 247, 257 | 257 |
| Recorded stage sum to payload dispatch | 1809, 1989, 2451, 1817, 2441 | 1989 |

These are recorded stage times/sums, not stopwatch click-to-window latency.
The five samples cover only native/managed dispatch before WinForms payload
initialization; they omit all UI and first-paint work. Stage sums must not
be added blindly to fixture timings or described as total physical startup.
Ordinary proof also includes independently pinned verifier/root, exact
retained slot, held files, actual GitHub attestations and exact materialized
payload. An independent scratch proof benchmark is documented in
[HOME-RUNTIME-PROOF-TIMING.md](HOME-RUNTIME-PROOF-TIMING.md).

## What startup actually does in .18

- In managed Home the native controller verifies owner, route, local
  activity/desktop gates, pair binding, selected runtime and independently
  attested held payload **before** dispatching the BAT's verified GUI
  script. Do not move any identity/proof/lease check after first paint.
- Local device mode/profile and pending changes are loaded synchronously before
  the UI because they constrain controls, edits, profile actions and Home
  eligibility. Dashboard tiles are built in the current verified process.
- Native WinForms Paint records DashboardReadyMs, which starts a one-time
  350 ms timer. It is measured from the in-memory launcher timing class,
  not from the original click or controller boot. The timer dispatches
  Start-CafeInitialProfileRefresh and Start-CafeLauncherUpdateCheckAsync.
  The latter **intentionally skips the portable raw-main update** in managed
  Home/shared verified payload, marking that startup path complete; separate
  verified Home runtime/controller lifecycle is unchanged. Portable startup
  performs its own bounded update HTTP worker. Core background candidate
  discovery is separate again and optional.
- Initial FabMode refresh runs an isolated Start-Job with fixed pure
  read/parse helpers; pending local changes are retained without a remote
  overwrite. The worker reads backend profile, graphics and CFG in sequence,
  checks the same positive revision for all three and validates their full
  contents. If needed the mirror fallback obtains its current manifest,
  then exact expected file paths and checksums. On UI completion, the
  selection, token/revision, editing/pending state and current modal owner
  are rechecked before applying. Pending, superseded, failed and successful
  are all terminal; do not label the footer as an all-success indicator.
- Existing 60-second backend retry timer is inert unless a backend token
  and an eligible pending local sync are present, no worker busy, and its
  queue file exists. Normal profile actions obtain their own fresh verified
  snapshot or existing explicit offline fallback. No new periodic network
  or Home polling should be added.
- Settings readiness/credential presence/Starter inspection is deferred to
  the Settings tab and repeated at entry; it is not stale-cached. Retained
  logs, PC hardware diagnostics, graphics history and other optional tools
  remain on demand.

## Optional real .18 timing test (separate explicit approval)

Only when the user is idle, no game/match or maintenance and no active job:
allow one ordinary official managed Cafe opening. It should first display
Cafe Setup Center, then terminal startup checks; wait for the footer (do not
launch another instance or press a remote command). Open the Tools & Apps tab, then its tile **Startup & API Timings** on that very window. Report the displayed
Dashboard first-paint (launcher-relative), startup completion duration and
initial selected-profile worker rows/outcomes. If the user wants wall-clock
click-to-first-paint, use a separate passive timing witness of the existing
window/process startup; no forced close, repeat or synthetic click. Combine
only timestamps proven to belong to the same opening. Optional repeat cold
and warm with explicit permission; preserve normal managed proof, no
cache manipulation, no game, no profile apply, no update consent or
pair changes. The timing dialog's data is in memory, so a closed earlier
window has no retrospective first-paint/fresh-profile measurement.
The bounded generic log cannot reconstruct the in-memory timings.

## Future, independent optimization review

Measure before changing anything. Existing scratch fixture with three
mocked 400 ms replies showed about 179 ms dispatch and 1872 ms completion;
these are not real .18 network/paint times. A pure-read fixed isolated
runspace instead of a new Start-Job process could reduce launch/process
overhead after first paint while preserving verified output schemas and
UI stale-write guards. Test separate candidate worker with exact fixtures:
same snapshot/revision/hash, timeout/cancellation, worker termination,
offline mirror fallback, pending edits, changed selection/token, disabled
form and rapid close. Only after dispatch no longer blocks UI consider
reducing the fixed first-paint delay; do not remove first-paint ordering.

The three backend reads are independent transport requests, but no result
may commit until all positive revisions match and snapshot validation
succeeds. A bounded parallel read (maximum three) with identical timeouts,
fallback and cancellation may reduce only profile freshness latency,
not verified first paint. The mirror's manifest precedes expected asset
reads and remains authoritative. Reuse underlying capped reads; avoid extra
requests or overlapping refreshes and publish no partial snapshot.

Activity-fence wait varied in the earlier native log. Investigate a
redacted phase/cause histogram in isolated tests (existing Agent poll,
job or UI lease) before optimizing. Never shorten/skip an exclusive
ownership proof or allow an unsafe concurrent job. The old retained proof
checks are already independent and parallel; removing pinned verifier hash,
Authenticode, archive inventory or materialized comparison is not a valid
performance improvement. Any new source work needs its own native and
portable seed-size checks and review PR; this note makes no implementation
change.
