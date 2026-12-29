# Promote a tested Managed Home runtime

This route publishes the exact Home runtime retained by a completed **build-only** GitHub Actions run. It does not rebuild, install the controller, replace any release or change Web Runner or Internet Cafe. Publishing to the normal Home tag family makes the verified runtime visible to all opted-in Home updaters; do not use this workflow to ship a deliberately broken build or as an unpublished paired trial.

1. Build on an exact `cafe-github-home-v<version>` tag with publication disabled. Record the successful source run ID and attempt; its Windows fixture and candidate jobs must pass. Do not rerun it in place of retained bytes. Download and independently verify the runtime manifest and ZIP against their retained GitHub attestation. Approve the exact build only after the required Home pilot or normal release gate; the controller was a separate artifact and is not promoted here.
2. In the existing protected `cafe-home-production` environment, record one exact authorization per intended tag in `CAFE_HOME_APPROVED_PROMOTIONS` (a JSON array). Fields: `tag`, `source` (the full commit), `runId`, `runAttempt`, `artifactId`, `artifactSha256` (the API digest without `sha256:`), and the downloaded file hashes `manifestSha256`, `runtimeSha256`, `proofSha256` (all lowercase hex). Do not add approval for a routinely built candidate in advance. Keep approval in the protected environment, not in the repository.
3. Dispatch **Promote exact tested Cafe Home runtime** from `main` for one version. It checks repository release locking, tag resolution, reviewed main ancestry, the original run and attempt, the unique retained artifact, each file digest, and the exact build proof before creating a draft. It verifies uploaded digests before making the release an immutable prerelease; it must not become the repository's latest release. Keep the existing protected environment gate; do not rerun the original builder with publication enabled to promote previously reviewed bytes.
4. Verify the immutable release and exact asset digests on GitHub. Check the paired PC separately for selection and a fresh check-in. An expired artifact needs new evidence and an exact new approval, not a silent rebuild. If a draft is left by a failed run, inspect it locally before taking any further publication action; this job never overwrites an existing draft or release.

An exact, one-use, locally approved Home rollback trial is a separate procedure. It refuses a genuine, independently verified candidate only on the approved PC; it is not justification to publish broken bits. Do not arm a normal future rollout candidate for forced refusal.

## Serial read reliability checkpoint

The genuine Home 29.2 protected promotion run `52415110380` was approved but
stopped in `CafePromotionParallelReads.psm1` before any target release/draft
was created. The generic batch error does not establish which read failed.
Local exact retained metadata and proof batches both passed; do not infer a
provider/cache cause. Home restores its previous known serial metadata and
both attestation checks, with fixed read-stage labels. Core's independent
parallel route is unchanged. No check, candidate receipt, exact provenance,
held-file boundary, immutable policy or write ordering changes. No retry of
an uncertain mutation, and no automatic dispatch after a failed run. A
separately authorized fresh protected workflow can use the same exact retained
receipt only after the target remains absent and original evidence still
verifies; genuine owner review remains mandatory.

Follow-up: reproduce the parallel helper failure in a genuine hosted, read-only
cold/warm metadata and attestation review (no publication), record the exact
failing fixed stage safely, and only re-enable Home parallelism after proof
of reliability. It is not a dependency of this serial recovery.

### Hosted independent parallel-read diagnostic (review source only)

The standalone [read-only diagnostic workflow](../../.github/workflows/cafe-home-promotion-read-diagnostic.yml)
and [measurer](Measure-CafeHomeParallelReads.ps1) pin the original Home29.2 retained
run, attempt, unique artifact digest and three file hashes. They do not read a
protected publication receipt, enter a production environment, invoke the
publisher, or write to GitHub. Only current exact main, original owner and
first-attempt explicit dispatch can reach the Windows jobs. Three independent
hosted jobs start with unchanged parallel, instrumented parallel, or direct parent-runspace serial
native reads; each then repeats the parallel stages after validated serial
metadata, exact files and proof reads. The diagnostic copy preserves the
original native call but returns only a fixed stage/status and elapsed time to
the log; native output is held in memory, never logged. A native exit/stderr or
transport refusal is not an established cause of the previous failure. The direct comparator captures redirected WinPS native stderr in memory and
distinguishes successful native exits with stderr from nonzero exits; the
original child Stop-on-stream semantics remain unchanged. A 45-second wait
can request stop but is not a guaranteed process deadline; the hosted job
timeout is the outer bound. The
unchanged parent batch reports only success/refusal; instrumented sibling
results are diagnostic rather than publish authority. No release/activation
code or Core/Home publisher behavior changes. Run the offline
[Test-CafeHomeParallelReadDiagnostic.ps1](Test-CafeHomeParallelReadDiagnostic.ps1)
fixture before requesting independent source review. Hosted proof must be
observed separately; after original artifact expiry the diagnostic refuses.

### Native proof exit-code follow-up (review source only)

Hosted read-only diagnostic run [52541972762](https://github.com/fabjoncela/Cs-script/actions/runs/52541972762)
localized the original failure: every metadata read and each direct serial exact
manifest/ZIP proof passed. Cold parallel proof verification failed in the
native Windows error stream for the ZIP subject; a separate original-first
lane also reproduced a warm parallel failure. This does not establish whether
the native process failed, emitted benign stderr, or whether trust/cache state
was involved. Production Home stays serial and Core is unchanged.

The existing read-only workflow adds a distinct exact owner confirmation
`diagnose-home-native-exit-52541972762-read-only` and same three fresh Windows
jobs (two native parallel-first, one native serial-first). It reuses the
original exact retained candidate, serial metadata/ancestry validator,
immutable file hashes, held files and exact attestation arguments. No protected
production environment, publication receipt, release mutation, install or
pairing is involved. [Native observer](CafeHomeNativeProofObserver.cs) launches
only the already validated two proof commands without a shell. Both native
byte streams drain concurrently into bounded buffers; no text is retained or
printed. Output is closed status, actual exit code (or Unknown), stdout/stderr
byte counts and elapsed time. A nonzero exit, empty output, capture/limit,
timeout or unconfirmed cleanup fails the diagnostic; successful exit with
stderr is recorded separately rather than silently accepted as proof of a
fix. Every job also independently runs the original direct serial exact
cryptographic proof checks. Process timeout requests termination of only the
launched child and bounded stream joins; the hosted job timeout is the outer
bound. No change to production verification is authorized by this diagnostic.

Run [the native fixture](Test-CafeHomeNativeProofObserver.ps1) on WinPS5.1:
exit0 with stderr, nonzero, dual pipe pressure, empty output, exact Windows argv
quoting, genuine concurrent children, output limit and confirmed timeout child
cleanup. Hosted evidence must be observed separately before any source-only
production repair is considered.

Hosted follow-up [52545000394](https://github.com/fabjoncela/Cs-script/actions/runs/52545000394)
confirmed the actual native process exits nonzero: both fresh native
parallel-first lanes reproduced ZIP exit 1 (138 stderr bytes, zero stdout);
one also failed warm (83 stderr bytes). Native serial-first returned zero exit codes for both subjects; every
independent direct serial cryptographic verification passed. Redirected
native exit 0 had zero output bytes in this observation and was conservatively
classified OutputEmpty; those receipts are not release proof authority. This
rules out a mere benign-stderr classification as the whole failure. The root
cause within the concurrent verifier remains unknown. Do not swallow errors,
retry failing proofs, or re-enable concurrent attestation solely for timing.

The [protected-promotion reliability correction](../../docs/CONTEXT-RELEASE.md#managed-protected-promotion-acceleration-and-serial-attestation-reliability)
keeps both Home and Core cryptographic subject verification synchronous, with
Core's already proven independent metadata reads remaining parallel. Home's
production serial route is unchanged.
