# Isolated FutureAuto49 review delivery (not an installer)

The local `review/auto49-hosted-reconciled-20261228` branch starts from
`review/auto49-reconcile-current`, which combines this disarmed review
source with `origin/main` at `a1c1e4e`. The merge retained the current
Home 27.4 native parent-exit observation. Commit `33b8881` pins the merged
Home Agent bytes in the portable launcher and advances its release marker to
`2026.12.26.12`. A terminal native
parent now refuses Controller maintenance preparation and acknowledgment;
the disconnected local maintenance fixture covers both refusals. The fixed
manual workflow on `main` still accepts only its original named review branch.
This separate local branch changes its own three ref checks to
`review/auto49-hosted-reconciled-20261228` for a possible new, exact-source
hosted build-only review. It has not been pushed or dispatched. The closed
FutureAuto49 archive fixture and local recovery/rollback tests pass. At exact
source `33b8881`, a local Home runtime package prepared for attestation and an
unsigned native Controller candidate built with synthetic version
`2026.12.28.1`; they are compile checks only, without hosted provenance,
signature, production approval or paired acceptance.

The separate workflow cafe-home-future-auto49-review-build.yml is present on
`main` but dispatches only the exact owner-reviewed branch
`review/home-controller-future-auto49-delivery`, not a production Home tag.
The first-attempt dispatch [52125764536](https://github.com/fabjoncela/Cs-script/actions/runs/52125764536)
passed at source `2e8f83a454ca40e7d518a249723cd3180157abbd` and retained
build-only artifact `17982468637` (`cafe-home-future-auto49-review-not-for-install`,
archive SHA-256 `543152d445d14531d311401073913bce7ea58c54072b1d90e274d2253f21c1bb`).
Those coordinates do not cover the later local reconciliation branch.
Independent local extraction of that exact older artifact found nine fixed,
non-reparse files. The runtime manifest/ZIP, Controller EXE and Auto49 archive
each passed GitHub attestation verification with the source-pinned Authenticode
valid `gh.exe` and trusted root, exact workflow/ref/source, GitHub OIDC, SLSA v1
and hosted-runner restriction. The exact `2e8f83a` source reader accepted the
closed 50-leaf Auto49 archive, its Legacy42 reader rejected it, and the native
Controller resource check used reflection only. The review plan selects
`2026.12.27.2`, whereas the paired PC's later Home runtime is 27.4; neither
this older artifact nor those offline checks qualify that installed state.
The workflow accepts an exact source SHA plus one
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

Main executes no Auto49 review job automatically because its fixed ref gate
accepts only the original named review branch and an exact owner dispatch.
The new branch's workflow still requires a manually supplied reviewed source
SHA matching the checked-out commit, first-attempt owner dispatch, one review
version and a lower floor. Independent review of its final source/ref and
hosted provenance remain necessary; the successful older build is not proof
of the merged local code.
Do not merge the V4 source stack into main to make the workflow dispatchable. Preserve
historical Legacy42 production builder and verifier unchanged. This local
reconciliation does not create a PR, publish, dispatch, add trust pins or authorize
anything on the gaming PC.
