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
2. Wait for Windows fixtures, candidate attestation and retained artifact validation. A pending build is left alone; failed/expired/duplicate/conflicting runs or tags fail closed instead of silently rebuilding. A prior failed publication or partial draft is never overwritten or retried automatically.
3. Core automatically dispatches the trusted main routine pilot from the exact tagged build, finds the latest previous immutable matching Core Runtime/Setup pair, independently verifies their actual proof and bytes, and runs real standard-user clean Setup, update with prior version retained, and failed startup rollback with no retry. The three successful jobs must produce identical exact receipt bytes. The protected publisher independently verifies the same successful hosted pilot attempt, unique receipt artifact and outer archive digest, current reviewed plan and source ancestry; it then uses the original exact-candidate validator and proof checks. After enabling the protected Core routine policy once, no owner-created receipt or manual GitHub dispatch is needed for ordinary succeeding versions. Existing environment review rules are not changed. A missing previous public pair, failed/expired pilot, incompatible trust change or partial release stops automation. The old explicit protected receipt path remains for recovery.
   Home/Starter still require real paired pilot evidence that a disposable hosted runner cannot create. Record the normal exact protected approval in the existing production environment; the authorized release/pilot process sets **CAFE_ROUTINE_PROMOTION_READY** to **Family|version|sourceSHA|buildRunId**. This is routing metadata, not evidence; never set it merely because CI passed. There is no automatic first Home/Starter enrollment or controller replacement.
4. The router dispatches the existing protected promoter when the automatic Core pilot succeeded, or the exact Home/Starter pointer matches its one current family's tested build. Core's second dispatch follows the successful Runtime publication, once the exact runtime exists; Setup still verifies that runtime's protected digest. Token-originated successful candidate/pilot and routine Core Runtime promotion jobs request a fixed reviewed main workflow_dispatch continuation using only actions:write and the existing GITHUB_TOKEN. The router validates the exact preceding run identity against the current plan, waits at most two minutes for terminal success, and re-checks current main before any dispatch. The continuation never grants release permissions. GitHub permits explicit workflow_dispatch using GITHUB_TOKEN; a ten-minute periodic fallback avoids depending on workflow_run chain-depth, suppressed token-created events, or a transient continuation failure. Manual router dispatch remains optional. A stale pointer for another family/version/source/run is ignored. On a failed attempt, investigate and use the established reviewed recovery flow, not an automatic retry.
5. Existing publishers still verify exact assets, proof, repository release lock and published immutable state. Web Runner remains Latest. Existing README component metadata updates show build-only versus published versions.

The router never initiates a paired pilot, changes trusted-root or signing policy, or treats a bare build/CI pass as permission to publish. Core routine receipts come only from its actual disposable Windows pilot, under the owner-approved protected policy. Automating Home/Starter paired evidence requires a separate supported deployment/test authority. The existing GitHub immutability read credential and protected environment configuration remain unchanged; no new secret, purchased Windows certificate, ProDesk private key or passphrase is needed. The owner can leave the feature off or choose a None plan at any time.

## Fresh lock after protected review

The Core promoter still requires the existing Core production reviewer and exact
manual/routine approval. Its first post-approval step requests a fixed read-only
main workflow in the existing Home production environment; only that workflow can
read the existing immutable-policy credential. The reader checks the active exact
parent promote job and approval history, binds a single receipt to the parent run,
attempt, main source and random request nonce, and never receives release write
permission. The protected publisher independently verifies the exact successful
child run, unique retained archive digest, receipt identity and ten-minute
freshness before its unchanged publisher checks. It uses actions:write strictly
for this fixed dispatch. No external environment rule or secret is changed.

This avoids expiring the proof while the owner is deciding whether to approve.
Runtime and Setup still publish in dependency order, and the existing routine
router chains them automatically when its reviewed opt-in is enabled. Required
reviewer approvals are never simulated; the read-only child cannot publish.
If main moves, the child fails closed; re-review and use a fresh normal run.
Older runs with a pre-approval lock more than ten minutes old cannot safely
publish; cancel only exact stale queued runs (never active release writes), then
dispatch a fresh version once the owner is available for the genuine review.
