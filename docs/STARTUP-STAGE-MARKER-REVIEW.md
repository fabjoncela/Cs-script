# Optional startup stage markers (review branch)

This branch ports the earlier diagnostic-only payload markers onto current
`main` source. Set `CAFE_STARTUP_STAGE_MARKERS=1` and
`CAFE_STARTUP_STAGE_LOG` to a new direct child of the process `%TEMP%` directory named
`CafeStartupStage-<32 lowercase hex digits>.log` to
record monotonic timestamp/frequency rows for payload entry, form construction,
first Paint, profile settlement, and update settlement. Each canonical stage
is recorded at most once per launch even if completion callbacks repeat.
The marker does not select a release, satisfy proof, establish profile
freshness, or authorize an action. Invalid locations and marker failures
are ignored. The first marker uses create-new and refuses any existing leaf;
the file remains held read-share-only until the window closes. Readers must
allow the writer to remain open (read access with FileShare.ReadWrite).
Nested paths, pre-existing linked TEMP ancestry and path switching are refused.

The in-memory Startup & API Timings dialog remains the ordinary app timing
view. These opt-in rows are for a disposable external observer comparing the
same process's stages with separately measured managed/native dispatch. This
source change has no matched cold/warm desktop results and is not a verified
release. Do not install the older unsigned detached package from the prior
startup branch. The [matched Home benchmark plan](../launcher/managed/HOME-STARTUP-MATCHED-BENCHMARK-PLAN.md)
still requires exact authenticated releases and genuine disposable admission
before any full Home shortcut measurement.

`tools/Test-StartupApiTimings.ps1` parses the current BAT payload and exercises
enabled, disabled, invalid-stage, and outside-TEMP marker behavior without
launching CafeLauncher.
