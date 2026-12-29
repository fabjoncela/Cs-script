# Lightweight FC loading review

## Managed-only native loading artwork candidate (review only)

The raw portable launcher remains unchanged and under its byte ceiling. The managed Core/Home package inserts `CafeManagedFcSplash.cs` into the existing one-time C# compilation after the mandatory verified payload route. A background native worker creates one hidden owner and one disabled, nonactivating, layered tool window using synchronous `UpdateWindow` to paint a static rounded FC ring. No extra executable/compiler call, WinForms Form, main-thread message pump, input activation, topmost style or artificial minimum display is added. Actual first dashboard Paint and close signal cancellation independently of the existing readiness marker; quick launch, failure and a five-second watchdog suppress/dispose the artwork. The raw portable inline footer remains intact. No pre-proof splash is attempted.

The exact native helper passed actual private-desktop HWND checks: quick cancel no paint, genuine `WM_PAINT` with nonempty complex clip, hidden owner and expected styles, splash not becoming process main window, ownerless real WinForms modal first Paint and prompt cleanup, error cancellation and watchdog cleanup. The final local native fixture observed splash paint around 120–130 ms (including 100 ms worker-only suppression), real main Paint and cleanup around 198 ms, and watchdog cleanup around 5.1 sec. These are isolated native test timings, not end-to-end Cafe startup or physical display observations. Five alternating fresh WinPS5.1 exact C# compilation samples: baseline [175,170,179,170,164] ms, modified [190,205,178,184,178] ms, median delta +14 ms. There is no measured additional synchronous wait, but actual genuine disposable hosted startup comparator must independently establish visible main/dashboard and startup timings before publication. If missing/slow, preserve the working previous release. No installation or publication is authorized here.

For future exact hosted startup comparisons, the same already verified payload PID and creation identity now produce a separate bounded diagnostic `PHASE: native FC ...`. The observer verifies class `CafeFcSplash` plus 32 lowercase hex characters, title FC, hidden owner from the same process, disabled nonactivating layered tool window, native visible/not-cloaked and bounded in-monitor rectangle before any visible main. After the original UIA main timestamp, it observes ownerless native main separately. A missing observation is NotObserved or Unavailable, never proof of a skipped/failing visual; no extra minimum display, polling delay, new version admission, or readiness/timing contract change. The exact observer and real native helper private-desktop test passed class/ownership/pre-main and late/simultaneous refusal; genuine hosted active-desktop comparison remains required.

## Corrected inline loading mark (review only)

The pre-main separate Form candidate Core 28.3 was rejected. Actual hosted comparator 52366727940 independently verified both artifacts and the candidate's real setup/shortcut, but no exact candidate main window was observed within 30 seconds. Baseline Core 28.2 produced three genuine fresh Backend observations. No candidate startup time or readiness was established; no .28.3 publication is authorized by this result. The old modeless splash can interfere with the parameterless modal main ShowDialog ownership or Process.MainWindowHandle selection; the exact failed-window cause is not established.

Instead, draw a small static geometric FC ring in reserved left padding of the existing main footer label only while its existing checks-reading text is present. Existing label text, accessibility, main ShowDialog, first Paint marker and startup timer remain unchanged. On actual checks-settled text, both the mark and its reserved padding disappear. No extra Form, HWND owner, worker, asset, waiting, animation or input capture; headless/test/action dispatch skips. Native hidden Form+Label fixtures check the real HWND owner/parent, mark pixels and removal. This does not show a pre-main splash during mandatory verification; the safe existing main view opens first. Compare actual genuine fresh-profile and repeat launch stages before release. A material penalty or any missing first Paint stops release.

## Rejected separate top-level artwork evidence (historical)
The rejected candidate previously rewrote Core first Paint to dispose a separate splash. The corrected inline candidate restores the exact prior Core producer/reverse-attestation first-Paint shape and removes both separate Form lifecycle and early visual-style initialization.

### Artwork-only optimization evidence

The FC uses three fixed vector strokes and an arc instead of loading/measuring a font or decoding an embedded image, with the same static antialiased white ring and dark backing. Visual styles are initialized before the first Form; the existing later visual-style call remains intact. Five fresh WinPS 5.1 processes for each variant, alternating run order, ten offscreen Form + bitmap renders each (not a displayed startup):

- Font text baseline cold: 73.09, 61.95, 68.82, 63.81, 63.69 ms; median 63.81, maximum 73.09.
- Geometric FC cold: 51.48, 51.61, 51.12, 50.83, 51.52 ms; median 51.48, maximum 51.61 (19.3% lower median).
- Nine subsequent warm renders per process: font 4.26–5.77 ms, vector 4.23–5.69 ms.

Both use the same Form/style/backing/ring and disposable DrawToBitmap route. These values are not a real launch or estimated first-paint overhead.

## Comments moved for portable byte budget

The following explanatory comments are preserved verbatim from reviewed source; executable logic was not modified.

### 07-faceit.part

```powershell
        # Windows PowerShell can lose ExitCode after WaitForExit unless the
        # exact Process object's native handle is retained before waiting.
    # Transport timeout/unavailable (-1/-2) is not the completed helper code 20.
```

### 11-dashboard-startup.part

```powershell
    # Only successful local Managed Cafe Do All or Repeek may omit the
    # information dialog, and only if the action's own card rendered its
    # result. Preserve warnings, failed/skipped/partial/unknown and portable UI.
            # PhysX is deliberately disabled. Its exact informational notice
            # remains fully visible in the card and logs. Any unexpected
            # completion warning or unverified FACEIT notice stays a dialog.
            # Exit 40 also reports COMPLETED, but its settings-tab closure
            # warning still needs the existing dialog. Only 0/41 are clean.
```

### 10-actions.part

```powershell
    # Only these two exact per-effect producer codes can exempt a SKIPPED
    # setting from profile partial status. Never use detail text or warnings.
        # Keep warnings/skips visible even if after the former eight-row cap.
        # Full internal evidence, never only the bounded display rows.
        # A completed read-only probe can lose the active website tab after
        # OAuth. Fresh exact proof from this invocation is not a cached login.
        # Only local Do All gains specific bounded text; existing remote reason
        # contract remains closed. Never emit exception paths/account names.
    # Only the local GUI can carry same-run exact website evidence into its
    # bounded manual wait. Remote/public behavior remains unchanged.
```

### 03-apps-hardware.part

```powershell
        # Optional app candidates must not leave an error in the desktop runspace.
    # Temporarily disabled until active NVIDIA selection can be verified.
    # No PhysX registry writes, helper elevation, GPU lookup or UI action.
```

## Exact managed FC Core 29.1 admission (review only)

The combined tagged source `1e6552b007500252e623d8bafd2402e7745ea643` and
owner build [52410265135](https://github.com/fabjoncela/Cs-script/actions/runs/52410265135)
completed the selected four fixture shards, aggregate, runtime and Setup
proofs (no publication). The exact runtime and Setup archives were independently
read, SHA-256 checked, cryptographically verified with the pinned trusted
verifier/root and byte-compared against an independent local scratch build.
The prior public Core 28.4 Runtime and Setup (release IDs 501442772 and
501443487) were independently resolved to exact direct source `b06dada5...`,
immutable metadata and all five exact public file bytes and native proofs.

The independent comparator has a distinct exact 29.1 diagnostic lane, using
this published 28.4 pair as baseline, not historical 28.2. Existing hosted
standard-user Setup, immutable baseline, no-credential and source/receipt
checks are unchanged. All three first/repeat starts per version must reach
fresh Backend and ownerless exact main HWND, and at least one candidate
native FC observation must precede its measured main-visible time. Missed
polling/suppression stays NotObserved/Unavailable and is not accepted as
observed. It retains all nine timing/stage rows and three closed native FC
rows in the separate `IndependentCoreManagedSplashComparisonReviewOnly`
receipt; no Setup or runtime publication authority follows. Actual hosted
startup and shell taskbar presentation remain unverified until observed.

## Earlier trusted native Home entry artwork (review only)

Actual installed Home29.2 opening was reported as showing FC for only the last
~0.2 seconds. The paired read-only desktop timing record showed roughly 1.94 s
before PayloadDispatch, including 663 ms RuntimeProof, 271 ms native staging,
251 ms controller bootstrap and 226 ms enrollment-route verification. The
current managed runtime begins its native art only after payload dispatch,
existing Add-Type compilation and a 100 ms worker-only suppression. Moving
payload code cannot recover the pre-dispatch interval without executing
unverified package code. The exact visual timestamp was not instrumented on
that installed run.

The separate [native Home controller](../home-remote/managed/native/CafeManagedUpdateHost.cs)
now optionally compiles the existing fixed [artwork](../launcher/managed/CafeManagedFcSplash.cs)
with its [Home-only observer](../home-remote/managed/native/CafeHomeNativeEarlySplash.cs).
The already trusted controller renders an art-only, nonactivating, disabled
tool HWND after its exact native path and embedded-resource checks, before
stage materialization and runtime proof. No credential, trust, pairing,
activity, enrollment or runtime validation is moved or skipped. There is no
new process, runtime compiler, framework, fixed minimum duration, synchronous
wait or untrusted payload instruction. The existing native worker checks high
contrast/CS2 and suppresses artwork on uncertainty.

The existing fixed child is bound only after Process.Start. Artwork cancels
when a normal ownerless visible window of that exact child appears, on child
exit, early refusal or the existing watchdog. If an earlier trusted controller
renders the same mark while an older/runtime fallback does so later, the
parent cancels only after the child's exact visible FC native class/title
appears, retaining a seamless best-effort handoff rather than suppressing a
fallback with an environment flag. Existing controller versions with no
early art keep the runtime fallback. Portable and regular Core entry routes
are not changed to pre-proof artwork.

The private-desktop [native fixture](../launcher/managed/Test-CafeManagedFcSplash.ps1)
observed early art paint at 17, 35, 28 and 19 ms after Start; actual inert child
main or fallback handoff dismissed the parent mark while the exact child
window was still visible; child exit also dismissed it, and an unrelated
same-build visible child did not. The existing quick cancel,
main ownerlessness, failure and watchdog passed. These are native isolated
art timings, not end-to-end Cafe startup or evidence of physical monitor
visibility. The unsigned scratch controller build retains the exact closed
resource inventory. A separately authenticated native controller candidate,
compatible pairing/Starter authority, and exact genuine disposable Home
shortcut comparison must pass before any installation. The existing paired
Controller26.6 is not modified; this runtime-only release cannot adopt the
new native entry path by itself.
