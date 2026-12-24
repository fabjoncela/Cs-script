# Exact GitHub-verified Home Starter promotion

This separate component is optional. No Core, public Web Runner, Home Agent,
or Home controller update enrolls or replaces it.

## Required protected environment

Before dispatching promotion, the owner must explicitly create and verify the
dedicated cafe-home-starter-production environment. Require an authorized
reviewer and deployment policy restricted to the main **branch only**, not
tags, to block even historical tag workflows from obtaining its approval.
Never run a publication into an automatically created unprotected environment.
No private credential is copied into this environment. The main promotion
workflow uses the already existing cafe-home-production environment in a
separate no-checkout, no-write job for the exact immutable-releases GET only.
It emits only a timestamp; the Starter publisher cannot read that secret.
The immutable-release check must be no older than ten minutes at publication.

Do not dispatch the old tag publish option. The reviewed tag workflow now
refuses it and builds only; existing tagged source is kept intact. Dispatch
**Promote exact tested Cafe Home Starter artifact** on reviewed main, and enter
the exact approved version. The protected environment variable
CAFE_STARTER_APPROVED_PROMOTIONS is a JSON array of exact owner-reviewed
receipts, never a version-only authorization. All digests and IDs are mandatory.

- A **PairedBaseline** receipt has fields tag, source, runId, artifactId,
  artifactSha256, manifestSha256, runtimeSha256, proofSha256, approvalKind,
  pairedTrialEvidenceSha256. The last is the independently reviewed SHA-256
  of a privately retained, non-secret pilot evidence record for the exact
  source/artifact, current owner/pair, real scoped enrollment, successful
  native receiver heartbeat, explicit Quit/allow Start Agent and one
  authenticated Start Agent roundtrip. Do not invent this record or store
  private pairing credentials or tokens in it.
- A **DisposableUpdate** receipt has the same common fields and
  approvalKind, candidateTestEvidenceSha256, baselineTag instead of the
  paired trial digest. Keep the older PairedBaseline receipt in the same
  protected variable. The owner reviews an actual isolated/disposable
  candidate test report for the exact newer artifact, including real nonce
  trial and candidate guard results, failure recovery, same pairing/task
  scope and no unexpected start. Hash and retain that report independently.
  The publisher checks that the referenced older paired baseline approval
  exists, matches an immutable public Starter release and exact tag/source
  and three asset hashes. It refuses same-version or reused artifact bytes.
  A disposable candidate approval is not a claim that the real paired
  automatic update has already happened.
- The evidence hashes record the owner's independent review; a hash field
  alone cannot prove that a physical-device test occurred. The separate
  required reviewer must inspect that evidence before authorizing any
  deployment. The publisher independently checks the original successful
  exact tag build-only run (fixture and candidate jobs, no publishing job),
  retained artifact ID and archive digest, exact closed manifest/ZIP/proof
  bytes, native payload inventory and actual hosted GitHub attestations.
  It never rebuilds a candidate for promotion.

The publisher verifies immutable repository policy again before publishing,
and preserves Web Runner Latest. A pre-existing fully uploaded draft can
resume only by one exact matching release ID, title, note, source and
closed matching asset names/sizes/digests. Partial, ambiguous, unrelated or
already published candidates are refused rather than replaced.

## Identified baseline, not yet approved for publication

The retained [Starter .23.3 build-only run](https://github.com/fabjoncela/Cs-script/actions/runs/51301180534)
completed successfully; its publication job skipped. Source
a01fc4b92ea37dda5bf5324fbcc933d8219d64e5; artifact 17648364868, expiry
December 30, 2026 09:46 UTC. Raw ZIP archive SHA-256
ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737.
The exact three-file inventory and SHA-256:

| File | SHA-256 |
| --- | --- |
| cafe-starter-runtime.manifest.json | bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20 |
| cafe-starter-runtime.zip | f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b |
| runtime-proof.jsonl | 0c9f38cb10f9390a211c25b3275116f501063039cf777e3c29e836011ea07d8e |

The ZIP contains only CafeHomeStartBroker.exe (459,264 bytes, SHA-256
bd0804578f3d0796a46448575f4d5c8f8e316d6032dc6ad4caaa098c2a448873).
The independent pinned GitHub CLI, trusted root, exact source tag and
Starter workflow verified both manifest and ZIP without inherited credentials.
These prove authentic build-only bytes, not paired consent or an installed
receiver.

1. Keep existing Home pairing/controller/agent startup task. Explicitly
   retire a recognized historical local-only Starter using its own separate
   Home Starter Settings Remove consent. This is not adoption. The backend
   must provide the approved private Serve enrollment route for the current
   pairing and an available scoped registration. If a current active/used
   registration blocks enrollment, stop for a separately authorized exact
   retirement route; the unused-only route cannot retire it. Never unpair
   to force enrollment.
2. With CS2 closed and Home idle, in verified Windows tray settings,
   choose **Prepare Starter pilot**, enter the exact coordinates
   version|source|manifest SHA|ZIP SHA|proof SHA from the approved build
   (not its archive hash), and select the verified extracted three-file
   folder. Explicit local Yes only stages the dormant seed.
3. Choose **Set up Home Starter** separately; explicit local Yes obtains the
   scoped current-pair authorization, then the non-dispatch native nonce
   trial and verified receiver startup. Require a fresh protected heartbeat
   and real permitted tray Quit/allow Start Agent. Exercise one authorized
   dashboard Start Agent roundtrip, then record the exact actual baseline
   trial evidence. Only then approve and promote the .23.3 baseline.
   Confirm the published release and post-publication proof without
   reinstalling or changing Home's pairing.
4. Build a new higher-version Starter tag from reviewed main (for example,
   2026.12.24.1, if still unused). Do not rewrite .23.3. Exercise the exact
   candidate in a disposable/isolated environment, record the actual test
   evidence and retain its artifact; protect the DisposableUpdate approval
   with the older baseline record. Publish the new immutable non-Latest
   Starter candidate after separate owner review. The normal .13 controller
   may then discover only that newer public package under its own idle
   policy and original Starter opt-in. This removes the impossible
   requirement to perform a production automatic update before publication.
5. Verify a real paired .23.3-to-newer idle update, exact exclusive receiver
   handoff and new heartbeat, retained old slot/floor and one later permitted
   Start Agent roundtrip. Observe no change to Home Agent task/pairing,
   Core and Web Runner. Failure must not recreate consent or enable an Off
   Starter; retain the old verified slot for the documented known-exit
   rollback. Prove actual rollback before describing recovery as live.

No genuine paired baseline or later auto-update test was run by this source
change. The protected Starter environment was absent at the last authorized
read-only check; no settings, credentials, tags, releases or PC state changed.
