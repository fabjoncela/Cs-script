# Isolated FutureAuto49 review delivery (not an installer)

The local `review/auto49-reconcile-current` branch combines this disarmed
review source with `origin/main` at `a1c1e4e`. The merge retained the current
Home 27.4 Agent pin and native parent-exit observation. A terminal native
parent now refuses Controller maintenance preparation and acknowledgment;
the disconnected local maintenance fixture covers both refusals. The fixed
manual workflow still accepts only its original named review branch, so this
reconciliation branch cannot be dispatched as a build candidate. The closed
FutureAuto49 archive fixture and local recovery/rollback tests pass, but no
new artifact, production approval or paired acceptance follows from this
merge.

The separate workflow cafe-home-future-auto49-review-build.yml is proposed for
the exact owner-reviewed branch review/home-controller-future-auto49-delivery,
not main or any production Home tag. It accepts an exact source SHA plus one
review version and lower floor. It builds matching runtime and native controller
from that same checked-out commit/version, checks the Auto49 executable only
by reflection, attests the runtime and controller as distinct review subjects,
and verifies the exact branch/workflow/source proofs before creating the
separate schema-2 Auto49 review archive. That resulting archive is independently
attested as a third review-only subject. Its plan binds both matching candidate
proofs and bytes, its own source closure, and the exact version floor. The
unchanged legacy reader must refuse it. None of these artifacts satisfy the
production tag/workflow proof policy. No production environment, publish flag,
release tag, setup or activation step exists in this workflow.

The Auto49 source-archive reader also checks the native maintenance adapter's
fixed script coordinate. Its only allowed sibling `.ps1` reference is
`Install-CafeGitHubHomeControllerUpgrade.ps1`, which belongs to the separately
closed native controller resources rather than the 50-leaf source archive.
Changing that coordinate fails the review archive even if the script parses.
The portable redirect and lifecycle guards now refuse v2, v3 and v4 controller
rebind markers in either file or directory form; the disconnected fixture
checks each marker without touching the installed Home root.

The uploaded build-only artifact contains the exact runtime/manifest and its
proof, controller image/proof, closed Auto49 archive/proof, plan and evidence.
Hosted runner-local proof checks are not independent acceptance: obtain the
exact archived output and run independent GitHub provenance, digest, manifest,
resource and closed ZIP validation from independently trusted verifier inputs.
No release or install authority may be inferred. Production approval writer,
committed native boot identity, genuine persistent same-pair acceptance and
safe reconciliation of the dormant controller-bound Starter remain separate
required work.

GitHub manual dispatch requires the workflow to exist on the default branch.
Later explicit approval would be needed to admit ONLY the disarmed workflow
definition on main, and push the reviewed branch source. Main executes no job
because the fixed ref gate only accepts the named review branch. Do not merge
the V4 source stack into main to make the workflow dispatchable. Preserve
historical Legacy42 production builder and verifier unchanged. This local
draft does not create a PR, publish, dispatch, add trust pins or authorize
anything on the gaming PC.
