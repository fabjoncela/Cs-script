# Home runtime proof measurement

The managed Home desktop launch must open the exact locally selected, attested runtime, not trust an earlier success or its file timestamps. The current retained path already launches the two independent GitHub proof verifiers in parallel, holds the exact proof and materialized payload bytes against write/delete sharing, and checks the archive inventory and materialized bytes again before dispatch. Keep all of these checks, including the independently pinned verifier/root digests and Windows Authenticode check. Do not move any trust gate after first paint.

## Disposable Windows measurement

Measured with Windows PowerShell 5.1 on the paired-PC hardware, but exclusively with scratch copies of the attested Home .24.15 build-only runtime (source `bd35a88647da37486d2044d432cba5d417d67d64`, run `51652820005`) and independently pinned GitHub CLI/root; no installed runtime, pairing, account, task, or dashboard action was touched. This is a proof benchmark, not a controller installation or release approval. The first cold process included ~188 ms PowerShell process age at script entry and ~93 ms for module import; these are approximate initialization measurements, not native-controller startup totals.

| Stage | First sample | Warm samples |
| --- | ---: | ---: |
| Verifier SHA-256 | 124 ms | 53-55 ms |
| Trusted root SHA-256 | 7 ms | <1 ms |
| Windows Authenticode | 217 ms | 194-195 ms |
| Open/read the held proof inputs | 27 ms | 2 ms |
| Both independent GitHub proof processes (parallel) | 170 ms | 108-112 ms |
| Closed ZIP/payload inventory | 171 ms | 31-44 ms |
| Complete measured proof | 722 ms | 393-408 ms |
| Complete retained-slot verification | 572 ms (after warm-up) | 398-417 ms |

An independent fresh-process retained-slot run before the stage benchmark measured 810 ms on first entry and 400-418 ms on subsequent opens. These are machine-dependent observations, not performance thresholds. The first entry includes cold PowerShell/.NET/module initialization. Reopening and comparing the materialized payload paths after archive validation adds little (~4-12 ms in warm measurements); it is not a meaningful startup bottleneck. The two proof processes already overlap. Hash and Authenticode checks dominate the warm path; removing or caching them would change the security boundary. Avoid such a change for a sub-second path. Prefer improvements to the non-proof UI, startup initialization, and independent API/profile work, and compare end-to-end timing separately.

The fixture was rerun after rebasing on current main with the independently verified .24.16 build-only artifact (source `bbf11453f429c028727dcd91802d033c43b9d7ec`, run `51654687594`): 197 ms process age, 95 ms import; proof 731 ms first sample and 400-404 ms warm; retained slot 589 ms after warm-up and 414-416 ms warm. All tamper, lease, source and trust-pin checks passed again.

## Repeat the fixture

Run `launcher/managed/Measure-CafeHomeRuntimeProof.ps1` in a fresh `powershell.exe -NoProfile -NonInteractive` process with the exact release directory, `-Version`, trusted `-MinimumVersion`, independently approved `-SourceSha`, independently authenticated `-VerifierPath`, `-TrustedRootPath`, `-IndependentVerifierSha256`, `-IndependentRootSha256`, and optional `-Iterations` (1-10, default 5). Source revision and trust digests must come from independent review/enrollment evidence, not the release being measured. Use a verified build-only artifact or immutable release. No GitHub release discovery is performed; existing Windows Authenticode policy remains in effect.

The fixture copies inputs to a unique temporary directory, obtains the actual attestation twice in the same parallel verification route as production, validates the closed archive, and only materializes the verified bytes. It then invokes the real retained-slot opener with an isolated intake root and measures each fresh call. It reports JSON lines, verifies all five held inputs deny writes until released, and independently rejects same-length modifications to each of `cafe.bat`, `HomeRemote.ps1`, ZIP, manifest and proof bundle, plus wrong source, verifier and root digests. It restores the exact scratch bytes and requires a final fresh proof. It never executes the runtime or writes to the installed Cafe directory and removes only the scratch directory it created. All those positive and negative cases passed on the exact artifact above.