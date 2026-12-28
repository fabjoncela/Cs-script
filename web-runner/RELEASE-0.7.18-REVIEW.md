# Web Runner 0.7.18 registration repair review (not published)

Published and accepted Runner remains **0.7.17**. This candidate changes only
the four version literals (runtime, two assembly versions, Windows manifest)
over the reviewed owned-registration reconciliation already merged in #482
and the code-only release guard in #483. The old publisher refuses 0.7.18
and later before compilation; a separate retained-byte promotion route
requires a genuine independently configured Runner-specific approval gate.
Never reuse a Home/Core approval or a default-unprotected environment.

## Closed build-only workflow

After exact source review and a source-only merge with [cafe-code-only],
a genuine owner may dispatch the dedicated workflow on main at the exact
reviewed SHA. It runs native install/compatibility/registry tests and the
existing actual published 0.7.16→0.7.17 disposable-hosted update. It builds
0.7.18 separately and attests the exact executable, SHA-list and release
manifest. The four-file retained archive contains those three and the
GitHub proof bundle. Contents permission is read-only; there is no release,
tag, production environment, live PC, server configuration or action route.
Independently review the artifact digest, closed ZIP entries, version/hash/
size/manifest fields, and cryptographic proofs from a separately trusted
GitHub verifier/root bound to exact source/ref/workflow and first attempt.
Do not publish by rebuilding or installing an unattested detached binary.

The actual 0.7.18 managed image proof deliberately requires an immutable
versioned GitHub release; this detached candidate cannot satisfy that gate,
and no fake proof is acceptable. Native source fixtures are not a claim of
actual published .18 repair, browser acceptance or physical-PC testing.
The legacy .17 server readiness contract stays explicit-only and exact.
After independent build proof and genuine protected publisher approval,
publish those exact bytes as a new immutable Runner release; do not replace
.17 or use a Home/Core release. Independently verify live assets/manifest/
size/hash and proof, use a fresh disposable Windows account to exercise
the ordinary .17→.18 update plus absent-check-key repair, foreign/machine/
partial/tampered refusal and both registry views. Keep real production
acceptance separate, with a coordinated .18 server exact-version flip only
after this disposable evidence and explicit approval. A version mismatch
must remain Unknown/no automatic launch, never accept both versions by
loosening the readiness acknowledgement gate. If any evidence fails,
keep .17 admission or roll back the configuration to the verified release;
do not claim .18 installed, repair successful, or auto-readiness enabled.


## Disarmed post-publication acceptance fixture

`tools/Test-WebRunnerPublished18AcceptanceReview.ps1` is intentionally not
wired to execute. Native PR CI parses its source only. A later separately reviewed owner-only hosted
workflow (bounded job timeout, no actual paired PC) with independently protected exclusive Runner release sequencing must obtain the exact
independently reviewed retained artifact and a separately approved closed
receipt. The receipt has `schema` 1, `version` 0.7.18, exact build
`source`, immutable future `releaseId`, `proofSha256`, and exactly three
`assets` keyed by the existing public filenames, each with exact
`id`, `size`, `sha256`. Its full byte SHA-256 must be supplied from the
independent approval, never calculated from a newly downloaded unreviewed
receipt. No real .18 release or receipt exists yet.

The fixture pins the actual immutable .17 release and all three asset
identities. It verifies the future .18 retained candidate and all three
genuine GitHub proof subjects, exact published release metadata and
versioned bytes, direct/one-hop exact target source tag and Latest API release identity plus manifest immediately before creating any synthetic
per-user install/registration. It then exercises normal action-free
warmup from exact .17 (requiring Latest stay pinned by exclusive release sequencing), checks .18 binary readback and both owned registry
views, absent-check recovery, tampered prior-image refusal and subsequent
repair, foreign and partial check key refusal. Subsequent .18 warmups use the fixed after-update path to suppress a new update discovery without granting repair authority. Machine-wide conflict
coverage remains the isolated native registry fixture; the post-publication
script never creates machine registrations. Existing published .16→.17
fixture remains unchanged and is required before .18 promotion. The
future .17→.18 result cannot be inferred from source compilation or
a detached candidate.
