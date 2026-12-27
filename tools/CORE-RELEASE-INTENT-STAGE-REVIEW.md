# Core reviewed release plan staging (isolated future integration)

This is stacked on the read-only Core release-intent preparation. It is
source-only, and does not use the current Core 27.1 manual pilot or update the
existing stale main plan. Do not apply it to an already-built manual candidate.

## Next ordinary Core release

1. The owner selects an explicit new managed Core version and the exact
   independently reviewed source PR. Run the existing read-only intent
   preparation from its reviewed tool checkout against a separate clean
   checkout of that exact future source PR. Review the intended changes,
   canonical plan and immutable prior pair.
2. Obtain separate, explicit owner approval of the exact review result. Its
   canonical digest is SHA-256 of the sorted-key compact ASCII JSON plus a
   single LF, identical to the prep CLI's stdout logical line. If saving the
   JSON through a shell changes its line endings, load and reserialize it with
   Python json.dumps(sort_keys=True, separators=(",",":"), ensure_ascii=True)
   plus one LF before hashing. Do not confuse this review identity with an
   authorizing token or GitHub reviewer.
3. Only after that approval, run the staging command from the same reviewed
   tool checkout, pointed at the future clean source PR checkout:

       python -B tools/cafe_core_release_intent_stage.py --repo <source-checkout> --version <explicit-version> --base <reviewed-main-sha> --source <reviewed-source-head-sha> --pr-number <number> --approved-intent-sha256 <approved-review-digest> --stage-exact-plan

   It reuses the existing fixed-repository authorized **read** transport via
   GH_TOKEN; no token argument or new credential. It rechecks the entire
   exact intent twice, prepares only a full-context patch to the single tracked
   plan with precise old and new Git blob identities, checks it, and applies
   it into the local worktree/index using git apply --index without force or
   3-way. It never commits, pushes, tags, dispatches, adjusts policy or runs
   a pilot. The result identifies the exact staged path and plan digest.
   Close concurrent editors and do not run a concurrent Git operation on this
   checkout. If readback or application becomes uncertain, inspect this local
   checkout before another action; the helper will not restore, force, retry,
   or commit an unobserved state.
4. Independently review the one staged plan change. Check the existing code
   source tree stayed exactly reviewed, the latest main/base and source PR
   remain exact, and the output plan bytes/hash match; commit only that
   approved plan to the **same** source PR. Review and merge under the
   existing owner process. Do not bypass a protected reviewer or enable a
   release/promotion policy through this command.
5. The existing router already responds to the exact reviewed plan-changing
   merge on main. With the existing routine build/pilot switch separately
   enabled by the owner, it will create one exact candidate tag, dispatch
   build-only, verify retained artifacts and start actual disposable Windows
   Setup, previous-to-candidate Update and induced failed-start Rollback.
   No routine manual dispatch is needed for an ordinary successful reviewed
   version. Failed or stale evidence stops rather than retrying. The
   automatic Core promotion policy is separate and unchanged; leaving it
   disabled keeps successful routine pilot evidence awaiting owner review.
   The protected exact publication workflow, genuine approvals, prior proofs
   and immutable Runtime-before-Setup requirement are not altered here.

This source-only helper uses no production writes or active workflow changes.
The local disposable fixture covers actual Git index changes, no commit or
repeat, malformed approvals, dirty state, concurrent evidence changes and
failed apply/no replay. Run offline:

    python -B -m unittest discover -s tools -p test_cafe_core_release_intent_stage.py -v
