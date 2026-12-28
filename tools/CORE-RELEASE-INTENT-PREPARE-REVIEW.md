# Core managed release intent preparation (review only)

This isolated helper does not write the active routine release plan, commit,
tag, dispatch a workflow, issue a receipt, install, or publish. It supplies a
deterministic plan and separate review object for the *next* explicitly selected
managed Core version; it does not repair or reinterpret a retained manual build
whose original plan was stale.

After independently reviewing the selected same-repository source PR/head and
current main base, run the helper from its independently reviewed tool checkout;
--repo points to a separate clean checkout of that exact source PR. The existing
fixed-repository read transport needs only an authorized read credential through
the existing GH_TOKEN environment; never put a real token on a command line.
Example (placeholders, **not** live approval):

    python -B tools/cafe_core_release_intent_prepare.py --repo <source-checkout> --version <explicit-Core-version> --base <reviewed-main-sha> --source <source-pr-head-sha> --pr-number <source-pr-number>

Only JSON goes to stdout on success. Save the review result separately if
needed. It includes the canonical plan UTF-8 text (terminal newline included),
its SHA-256, the existing committed plan digest, source commit/tree/PR identity,
and the original closed pre-build proposal required by the existing
cafe_core_plan_sync_review.py. The API and local source are re-read; old or
changed main, PR, tags, releases, dirty checkout, changed plan, missing exact
latest immutable Runtime/Setup pair, or stale/conflicting managed version are
refusals. The review result is deliberately not a valid active plan, pilot
receipt, promotion authorization or proof.

The next separate scope is an owner-reviewed source PR update: verify this
exact result and current base/source again, add only the emitted plan bytes to
the same intended source PR, preserve the intended source tree except for the
exact reviewed plan change, verify the resulting PR and fresh current base,
and obtain approval before merging or dispatching. A later main or PR change
requires a new explicit review; do not rebase silently or recycle existing tags.
The generated plan is not itself an approved change to repository flags. In
particular, never edit the existing stale plan to fit an already-built candidate.

After actual merge, existing first-parent plan source verification and
bound_build_review from #454 recheck exact source, retained tagged build,
prior pair and candidate artifact metadata. For separately selected manual
pilots use #458 closed receipt review and #462 exact archive-byte review.
Actual independent native manifest/runtime/setup proof, held prior bytes,
disposable standard-user Setup, Update and failed-start Rollback, and genuine
protected release approval remain mandatory; no source review output substitutes
for them. This isolated source change does not modify the active router,
promotion workflow, current plan, settings or status-card source.

Offline fixture (no network, no real credentials, no active plan writes):

    python -B -m unittest discover -s tools -p test_cafe_core_release_intent_prepare.py -v
