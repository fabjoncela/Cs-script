# Routine managed Cafe release routing (opt-in)

The reviewed main version plan is **.github/cafe-routine-release.json**. It is independent of the portable BAT header and Web Runner Latest. A routine version bump consists of reviewing and merging a change to that plan together with the intended release source. Set one family and a new version, for example:

```json
{"schema":1,"family":"Core","version":"2026.12.25.1"}
```

The initial plan is None. The repository variable CAFE_ROUTINE_RELEASES_ENABLED=true enables build and real pilot routing. For the first canary, leave CAFE_CORE_ROUTINE_PROMOTION_ENABLED unset so successful Core pilot evidence does not dispatch a promoter. After reviewing that pilot, the owner can enable CAFE_CORE_ROUTINE_PROMOTION_ENABLED=true and the separate protected Core environment policy CAFE_CORE_ROUTINE_PUBLISH_APPROVED=true once. Routine build and promotion routing both default off. Existing environment review settings remain as-is. No release, tag, test PC installation or new secret is created by merging these files alone.

## Family boundaries

- **Core** - runs the existing Core tagged build-only checks; retains the runtime and setup separately. The existing standard-user pilot can now produce the exact protected receipt automatically, after a clean verified Setup, actual previous-to-new UI update, and forced-failure rollback on three separate disposable hosted Windows accounts. One-time owner opt-in CAFE_CORE_ROUTINE_PUBLISH_APPROVED=true in the existing Core production environment is required for automatic receipt acceptance. Runtime publishes before Setup, both immutable non-Latest prereleases.
- **Home** - runs the existing Home tagged build-only checks. Publication uses the retained exact-build promoter and protected paired-pilot receipt; it does not enroll, switch, start or update the owner's PC itself.
- **Controller** - runs the existing Home-tag build-only workflow that retains the separately attested native controller. Never dispatches release publication or controller replacement. A new controller version must not reuse an existing Home release tag.
- **Starter** - runs the existing independent Starter tagged build-only workflow. Protected paired-pilot coordinates/source/run approvals remain required; the new protected main-only Starter exact retained publisher ships the artifact separately. If that reviewed promoter is unavailable, automation stops without falling back to legacy tagged publishing.
- **ControlCenter** - reserved until its own reviewed release family, proof, local lifecycle and pilot gates exist. No tag, build, or publication is attempted for this request.
- **None** - no requested release. The public Web Runner, portable Drive publishing and enrollment companion are not routed by this workflow.

## Normal release cycle

1. After a reviewed version-plan change merges to main, the router binds the request to the first-parent main commit that changed the plan, not an arbitrary branch or later documentation commit. It creates one exact lightweight version tag and dispatches the existing build-only workflow with the explicit publish flag false.
2. Wait for Windows fixtures, candidate attestation and retained artifact validation. A pending build is left alone; failed/expired/duplicate/conflicting runs or tags fail closed instead of silently rebuilding. A prior failed publication or partial draft is never overwritten or retried automatically. The build inventory is filtered by exact version tag rather than expected commit, so a historical run at a moved tag cannot disappear from review. A deleted tag with any prior dispatch is refused before recreation; mismatched returned refs also fail closed.
3. Core automatically dispatches the trusted main routine pilot from the exact tagged build, finds the latest previous immutable matching Core Runtime/Setup pair, independently verifies their actual proof and bytes, and runs real standard-user clean Setup, update with prior version retained, and failed startup rollback with no retry. The three successful jobs must produce identical exact receipt bytes. The protected publisher independently verifies the same successful hosted pilot attempt, unique receipt artifact and outer archive digest, current reviewed plan and source ancestry; it then uses the original exact-candidate validator and proof checks. After enabling the protected Core routine policy once, no owner-created receipt or manual GitHub dispatch is needed for ordinary succeeding versions. Existing environment review rules are not changed. A missing previous public pair, failed/expired pilot, incompatible trust change or partial release stops automation. The old explicit protected receipt path remains for recovery.
   Home/Starter still require real paired pilot evidence that a disposable hosted runner cannot create. Record the normal exact protected approval in the existing production environment; the authorized release/pilot process sets **CAFE_ROUTINE_PROMOTION_READY** to **Family|version|sourceSHA|buildRunId**. This is routing metadata, not evidence; never set it merely because CI passed. There is no automatic first Home/Starter enrollment or controller replacement.
4. The router dispatches the existing protected promoter when the automatic Core pilot succeeded, or the exact Home/Starter pointer matches its one current family's tested build. Core's second dispatch follows the successful Runtime publication, once the exact runtime exists; Setup still verifies that runtime's protected digest. Token-originated successful candidate/pilot and routine Core Runtime promotion jobs request a fixed reviewed main workflow_dispatch continuation using only actions:write and the existing GITHUB_TOKEN. The router validates the exact preceding run identity against the current plan, waits at most two minutes for terminal success, and re-checks current main before any dispatch. The continuation never grants release permissions. GitHub permits explicit workflow_dispatch using GITHUB_TOKEN; a ten-minute periodic fallback avoids depending on workflow_run chain-depth, suppressed token-created events, or a transient continuation failure. Manual router dispatch remains optional. A stale pointer for another family/version/source/run is ignored. On a failed attempt, investigate and use the established reviewed recovery flow, not an automatic retry.
5. Existing publishers still verify exact assets, proof, repository release lock and published immutable state. Web Runner remains Latest. Existing README component metadata updates show build-only versus published versions.

The router never initiates a paired pilot, changes trusted-root or signing policy, or treats a bare build/CI pass as permission to publish. Core routine receipts come only from its actual disposable Windows pilot, under the owner-approved protected policy. Automating Home/Starter paired evidence requires a separate supported deployment/test authority. The existing GitHub immutability read credential and protected environment configuration remain unchanged; no new secret, purchased Windows certificate, ProDesk private key or passphrase is needed. The owner can leave the feature off or choose a None plan at any time.

### Direct protected lock canary (verification only)

The proposed regular Core improvement requires a separate, repository-scoped Administration:read-only credential named CAFE_CORE_IMMUTABILITY_READ_TOKEN in the existing protected cafe-core-production environment. Never copy the Home credential or grant publishing or Actions write to the read-only credential. Existing required-reviewer protection remains unchanged.

The canary cafe-core-protected-lock-review.yml has only contents:read, uses fixed main source, and performs only the repository release-immutability GET with that credential. It produces a timestamp only after true; no publishing, install, tag, workflow dispatch, deployment, credential changes or other action is possible. A missing credential or non-true result fails closed. Do not dispatch until the owner has configured the correctly scoped credential; obtain the existing genuine independent reviewer approval. The canary proves verification only and is not a release authorization. A separate independently reviewed publisher change and exact release approval are required afterward. Current production publication and routine routes remain unchanged by this canary.

### Optional one-reviewer Core pair promotion (default off)

The separate `Both` selection on the existing main Core promotion workflow is an explicitly owner-dispatched release-set operation, not a routine continuation. It requires `CAFE_CORE_PAIRED_PROMOTION_ENABLED=true` and the independently configured `CAFE_CORE_IMMUTABILITY_READ_TOKEN` in `cafe-core-production` with only repository Administration:read. Do not copy the Home credential. Complete the existing verification-only protected canary with genuine reviewer approval before separately admitting this option. Missing policy, the existing reviewer, or a non-true release-lock response is never replaced with a fallback. Existing Runtime and Setup selections and the automatic routine route remain independent.

The protected job runs the fixed read-only immutability GET **after** its one reviewer approves. It freezes one complete exact existing protected `CAFE_CORE_APPROVED_PROMOTIONS` row for both artifacts (the row is still granted only after successful actual standard-user Setup, Update and Rollback). Both builds, artifact identities, all inner hashes, both attestations, family, exact source and both absent destinations are checked before any release write. The same frozen row is used on each publication and the existing ten-minute freshness requirement is rechecked before every mutation. Runtime must publish and verify immutable before Setup. The publisher authenticates paginated release inventory including drafts, verifies exact new draft ID and empty assets before upload, and rechecks exact full draft before final publication. All releases stay non-Latest immutable prereleases. Any refusal stops, including a partially completed pair; inspect exact state and use the separately authorized existing Setup-only recovery if Runtime is already immutable and exact. No automatic retry, replacement, fleet install, Home, Starter, Repair6 or Web Runner change. Source and disposable fixture success are not actual admission or production-pair acceptance.

## TODO: automatic Core installer pilot plan synchronization

The owner asked to eliminate the routine installer pilot version-plan mismatch. The verified Core 2026.12.26.5 candidate was refused because the reviewed main plan still named 2026.12.24.8; that refusal is correct, not a failed installer test. The separate immediate manual pilot correction does not establish this automation.

- Generate the reviewed Core version plan as part of the intended release source change, with one new version and exact first-parent source binding. Atomically resolve the candidate tag, successful build run and unique retained artifact identities, together with the immediately preceding compatible immutable public Runtime/Setup pair; reject missing/conflicting/changed versions, tags, source, run, artifacts or prior proof. Do not let later documentation commits silently change the intended source. Never infer approval from an arbitrary workflow input or permit a generic version override.
- Bind the exact retained manifest/runtime/Setup archive and GitHub attestation bytes and their digests to independently verified source, workflow and build identity. Verify the prior public pair afresh. Fail closed on stale or expired proof, missing or duplicate artifacts, partial publication, mismatches or incompatible trust changes, and do not silently rebuild/retry.
- Automatically run genuine isolated standard-user Setup, previous-to-candidate Update and induced-failure Rollback using the exact retained candidate and prior pair. Require identical exact receipts from all successful jobs, including restored previous launcher startup and unchanged unrelated shortcuts/Home enrollment. A skipped or mock test, build-only success or policy pointer alone is not promotion evidence.
- Revalidate the generated plan, immutable prior, exact pilot receipt and candidate before the existing protected publication route; keep the final genuine independent reviewer, default-off routine controls, read-only immutability checks and Runtime-before-Setup unchanged. No new credential, approval bypass, arbitrary override, live Windows/fleet install, Home/Controller/Starter/Web Runner release or Latest change. Add targeted missing/stale/conflicting-version and concurrent plan-change refusal tests before enabling this automation.

Implementation and actual routine acceptance remain queued.

### Source-only synchronization review increment

The Core .26.5 manually selected pilot later passed all three actual hosted
standard-user scenarios and the owner separately approved immutable Runtime
and Setup publication. This does not make the stale routine plan valid.
`tools/cafe_core_plan_sync_review.py` now provides two deliberately disconnected
read-only functions for a future reviewed plan generator:

- Before a managed Core bump, `initial_plan_proposal` produces canonical
  schema-1 plan bytes for the **same intended source PR**, after verifying an
  explicit managed Core version, current reviewed main base, absent target tags,
  and latest complete immutable prior Runtime/Setup pair/source/asset hashes.
  It does not write a plan, commit, tag, dispatch a workflow, or infer managed
  family/version from the portable BAT, README, or Home runtime.
- After that source PR is reviewed and merged, `bound_build_review` rechecks
  the proposal's exact prior snapshot and reviewed first-parent ancestry,
  confirms that the plan-changing source is the exact tagged build source,
  unique successful first-attempt run, both retained artifact IDs/digests and
  exact named proof/fixture steps. A later docs-only commit does not move the
  plan source. Stale/changed plan, prior pair, source, tag, failed or missing
  proof step, duplicate/expired artifact or build attempt fail closed. The
  result is a separate schema-2 review-only object explicitly requiring
  independent actual artifact proof/bytes and the real standard-user pilot;
  the existing router rejects it as an active plan or promotion receipt.

The isolated PR workflow runs offline fixtures only. It has contents:read and
no workflow_dispatch, publication, tag or production environment. Actual plan
creation/synchronization still requires the separately reviewed explicit owner
release-intent path; after that, the existing protected real Setup/Update/Rollback
and promotion chain must remain intact. No old plan or production flag changed.For Both, supply the SHA-256 of the selected complete canonical approval row
(array of one row, sorted keys, compact UTF-8 JSON without a trailing newline)
as paired_receipt_sha256 before reviewer approval. The protected job compares
the canonical protected row digest again after approval and declines any drift.
The paired path uses a fixed HTTPS upload host and created release ID, validates
the exact draft inventory after each upload, rechecks both final tags, and
checks Latest identity before and after publication. Any failure requires manual
readback; do not retry Both after a partial publication.
The same immutable Latest baseline is frozen before the first Runtime preflight
and carried through both preflights and both release stages. It covers release
ID/tag/immutable state and all sorted asset IDs, names, SHA-256 digests and sizes;
a missing, mutable or changed baseline fails closed. The final Setup read also
checks this original baseline, not a fresh per-stage snapshot.
