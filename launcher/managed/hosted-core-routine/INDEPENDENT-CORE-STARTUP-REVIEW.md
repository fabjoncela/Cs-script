# Independent Core 24.8 → 25.1 hosted startup review

This disposable reviewer is deliberately separate from `cafe-core-routine-pilot.yml` and the routine publication plan. It uses the existing standard-user setup/update/rollback harness, requires owner-dispatched main and independently pinned unpublished candidate inputs, and emits evidence of type `IndependentStartupReviewOnly` (not a production or routine approval). It never changes the active routine plan, publishes releases or touches any paired/Home PC.

The exact selected baseline is immutable regular Core 24.8 (source `8a22583c9fc90ba2295300de1d1a23c18636175c`). The candidate is the separately dispatched Core 25.1 build-only tag at `2073358624a6a95c0b1f8de0da93d0ad3519f7ec`. Review the exact attempt, both retained artifact identities/archives and five inner file pins before dispatch. Candidate freshness/revision/cancellation and real HTTPS/proxy gates were independently exercised in PR #326, and native graphics helper retention in PR #318; the review does not read private profiles or claim live network data was tested.

The standard-user startup observation starts a local monotonic timer immediately before using the actual installed Desktop shortcut and ends when the exact owner's verified launcher window first becomes visible to the native window observer. This is an upper-bound observable first-window time, not a visual frame-paint profiler; the 200ms observer polling and disposable VM variance matter. Setup observes the new runtime. Update and Rollback observe the old baseline before exercising genuine verified update/failed launch recovery, so the timing comparison is illustrative rather than a controlled performance claim. No guaranteed sub-second startup claim is made. Actual user PC speed is a separate measurement after an authorized release/pilot.

## Matched same-host measurement

Optional `matched_startup=true` runs the exact Update scenario on one disposable Windows VM and one freshly enrolled standard-user profile. After the initial warmup, it launches the exact existing 24.8 shortcut three times, performs the separately verified normal update, then launches the exact 25.1 shortcut three times. Each measurement starts at the same native shortcut invocation, observes the exact child PID/owner/verified BAT and first visible root, and waits for both startup checks and the current read-source label. Backend/Mirror indicates a fresh verified read; LocalFallback/Pending is not fresh-ready, and must never be combined into a fresh-data median. No profile action, credential access, revision emulation, stale-cache promotion or production setting is involved. Timing collection is read-only and subject to native observer resolution. Optional diagnostic header reports only the two app-internal numerical fields (paint and checks); a missing field is `-1`, not zero. No raw logs, paths, profile fields or endpoint data are emitted.

After both repeated measurements, the fixture holds the exact candidate BAT read-only and exclusively, starts the actual shortcut, verifies that the retained 24.8 UI opens, releases the lock and confirms the candidate byte digest did not change. The existing runtime state reader verifies the persisted previous version/source and high-water floor. This tests an actual retained-slot-open failure after successful promotion in the disposable account, separately from the already successful failed-first-launch rollback. The explicit typed receipt is `IndependentMatchedStartupReviewOnly` and is not a publishing receipt. timings include native observer overhead and are intended for matched comparative diagnosis, not a sub-second guarantee.

## Separate exact 25.2 diagnostic stage trial

`diagnostic_stage=true` accepts only `cafe-github-core-v2026.12.25.2` at the reviewed stage-diagnostics source `f895bb77a3779f3283b8db49dcd044bd4a76672d`, with an independently pinned successful owner build-only attempt, runtime/setup artifacts and file hashes. It cannot be combined with matched startup review. It creates a fresh standard user on one hosted Windows VM, independently verifies and installs the matching unpublished setup/runtime, then warms up and measures three actual Desktop shortcut launches. No baseline or production install is replaced. The previous matched 24.8/25.1 receipt stays separate.

The observer reads only the exact verified owner's footer after checks settle. It accepts a bounded `CafeStartupStagesV1` accessibility description via UIA HelpText or exact-owner native WinForms MSAA footer description, validates all thirteen numerical fields and the matching source enum, and prints two fixed redacted numeric lines per trial. No UI actions for diagnostics, no other accessible fields or profile content, no raw logs or external write. Missing stages, undocumented values, wrong source or impossible bounds fail the test rather than reporting guessed results. Result receipt kind is `IndependentDiagnosticStagesReviewOnly`; it is not a publishing or routine authorization.

## Post370 exact public Core 25.3 versus proposed Core 26.1 (review only)

The earlier startup measurements do not include PR #370. This distinct mode
uses the actual immutable public Core 2026.12.25.3 baseline (source
e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea and all five exact public asset
digests) and a single proposed unpublished Core 2026.12.26.1 candidate from
reviewed main 2a20e9f41fdb992a6cea383fd09bf736663f08a9, which includes #370.
No candidate tag/build is created by this source review.

After independent source review and Windows fixture CI pass, verify the
candidate coordinates again and obtain the unique retained owner-dispatched
build-only archive pair from the existing tagged builder with publication
disabled. Verify both archive identities, exact attempt and all five file
hashes and GitHub attestations independently. Then dispatch the protected
read-only independent startup reviewer on main with diagnostic_stage=true,
post370_comparison=true, all other review flags false, and the exact closed
candidate receipt. The public baseline is freshly downloaded from its
immutable releases, with API inventory, known SHA-256 pins and real setup
proof all checked. Do not use a mutable main artifact, repeat a candidate
build in place of retained bytes, or allow a candidate release/draft.

The reviewed native harness runs the exact installed Desktop shortcut on the
same disposable Windows VM in two fresh, separate standard-user profiles:
the public baseline first and the unpublished candidate second, each normal
initial startup plus three timed starts. The observer validates the exact
owner, BAT, first visible native window and bounded stage descriptions.
All timed starts must settle with a fresh Backend source (stricter than
accepting Mirror; no stale/fallback/pending reads count). Report first
visible window, payload/UI first paint, fresh profile and settled latency,
stage breakdown, individual runs and medians. Fixed ordering, observer
polling and VM/network variation limit the result; it is not a stopwatch
measurement of the owner's PC or a guarantee of sub-second startup.

The sole receipt kind IndependentPost370DiagnosticComparisonReviewOnly has
published=false and carries both source identities and nine bounded
observations per version. It is not a routine release/promotion receipt.
No live PC, pairing, Home, Web Runner or release policy is changed; actual
update/rollback is separate.

### Exact V2 compile/layout measurement

The isolated diagnostic_stage mode additionally accepts only Core 2026.12.26.2 from c097715a23a9bccab2628000fdd68d9982bd74cf, which includes merged #380. It requires the exact independently verified build-only receipt, the immutable 25.3 reference metadata, successful fixture/candidate jobs, explicitly skipped publication/routine jobs and an empty candidate release/draft inventory. It runs only one clean hosted Setup and three fresh Backend starts. Every start must supply V2 compile/layout detail, and all three are retained separately in an IndependentCoreCompileLayoutReviewOnly receipt. No prior build is reinstalled or compared on this host; previous 25.3/26.1 observations remain historical reference only. No publication route, generic candidate acceptance or approval weakening is introduced.

### Exact lazy Tools same-host startup comparison

The Post370 comparison mode also permits exactly Core 2026.12.26.3 from 8c127422582ccfcbebfbd13122978ac5445adf22 (merged lazy Tools #383 and V2 #380). It retains the public immutable .25.3 reference, uses the exact independently verified candidate run/archive/file receipt, successful fixture/candidate jobs, explicitly skipped publication/continuation jobs, and no occupied candidate release/draft. It installs each exact version only into its own disposable standard-user profile on the same hosted Windows machine, then captures three fresh Backend starts each (baseline first, candidate second). The candidate requires all three complete V2 compile/layout observations. Result kind IndependentCoreLazyToolsComparisonReviewOnly is not releasable authorization. Prior review scopes remain closed and unchanged. Fixed ordering and three samples limit causal conclusions; compare actual times and variance rather than assuming a gain.

### Exact lazy Settings A/B (build-only, planned)

The existing Post370 mode also admits exactly Core 2026.12.26.4 from f5965f5388204b7ad6e7909cc6d5fa71f897e79b (includes #393 lazy hidden Settings). The immutable .25.3 baseline, exact build receipt, skipped publication/continuation, no candidate release/draft, separate disposable setup profiles, same hosted machine, three fresh Backend starts each and full candidate V2 details remain mandatory. Receipt kind IndependentCoreLazySettingsComparisonReviewOnly is not a release authorization. The measurement compares cumulative changes against .25.3, not causal Settings-only speed; no actual new result is claimed before the run.
