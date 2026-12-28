# Home 27.4 installed-selection owner admission review

Status: exact build-only candidate independently checked and observed once
under a separate owner-authorized read-only capture. This file
does **not** admit its execution on a paired PC or add it to the production
Control Center. The owner266 `--verify-owner` admission is limited to its
26.10 build and cannot be reused for this different host or route.

## Candidate identity

The closed four-file artifact is `17999776727` from first-attempt manual
workflow [52169699730](https://github.com/fabjoncela/Cs-script/actions/runs/52169699730),
source `66a2d5ee8e6fbfed61bae6178e26dae0fb999109` on `main`, archive
SHA-256 `53e9dd651be9b9bd704ecfe9c574896795a6b565f89d499911f14af0668592d1`.
GitHub currently reports expiry at `2027-01-03T20:52:42Z`; recheck the exact
metadata before use and refuse an expired or replaced artifact.

| Exact file | Bytes | SHA-256 |
| --- | ---: | --- |
| `approved-plan.json` | 1186 | `3dcb2b3ef476f219a64c101b471ded80ea68fea28fe53e791799ecdc0504c255` |
| `CafeControlCenterInstalledProof.exe` | 634368 | `27f2dcb858559c395dbed231fbf03c7d32bda65ef182f4ea4218e6d57cd4816c` |
| `installed-proof-manifest.json` | 1385 | `da7eebbd13ea50b4913a2a98c6576981241745130a18131cdba195b0df328a57` |
| `installed-proof-host-proof.jsonl` | 11657 | `c910322a089b41c670f9d9ee048c52ccd945c46e85a8fb891f01a046c28e4460` |

The canonical plan selects `InstalledActiveSelectionProofOnlyV1`, exact Home
runtime `2026.12.27.4`, Agent SHA-256
`5a32403eaaf3e6742221d7971f4412e7c1d8822bdc66bf45ef3620db11f96835`,
and retained Controller `2026.12.26.6` with its separate proof pins. The
manifest declares `operationAuthority: None` and `controlsEnabled: false`.
The executable, manifest and plan are separate attestation subjects; all
three need independent verification against the exact repository, workflow,
main source, hosted runner, pinned verifier and trusted root. Artifact or
manifest self-consistency alone is insufficient.

## Prior one-time read-only observation (closed)

On 2026-12-27 UTC the independently verified candidate above was held with
its exact proof, plan, manifest and independently pinned verifier/root. A
separately authorized eligible owner observation of only
`--verify-installed-selection` returned exit 0 after 8019 ms. The closed
`InstalledActiveSelectionProofOnlyV1` result identified installed Cafe/Agent
27.4 and retained Controller 26.6, with `nativeStatus: HomeRuntimeVerified`,
`liveHealth: Unknown`, and controls disabled. No install, binding, permission,
operational command or retry was performed. This is historical observation
of that exact selection, not current status, UI admission, new invocation
permission or future release qualification. Do not repeat that consumed
one-time observation based on this record.

## Separate owner admission gate

For any future distinct one-time `--verify-installed-selection` observation, a separate
exact owner admission must review this candidate and the hosted native path
fence's write/delete/ancestor-rename refusal evidence. The current
production Center has no installed-only host admission. The candidate must
not be copied into its installed slot or launched through its operational
routes. No policy in the older owner266 review grants this new route.

The local disposable Windows fixture `Test-InstalledSelectionPathFence.ps1`
compiles the actual native fence and observed sharing violations for a
competing module write, module delete and ancestor rename; rename succeeded
after release. It is included in the installed-proof source CI workflow for a
future exact-source run. The fence source blob is `6bc7c867395d8af2f4a2c83873d421f13af465f0`
at both the candidate's `66a2d5e` commit and this review branch. This later
source fixture does not attest or admit the already-built candidate above,
and is not paired-PC acceptance.

On the existing paired account, a fresh read-only precheck would need to
establish full held runtime/Agent and Controller bytes and proofs, exact
selection, same owner and pair, canonical task/shortcut/route, unlocked
active desktop, no CS2/Cafe or active remote job, no uncertain prior action,
and free activity/installer locks. Capture pairing/binding digests,
selection, task, permissions, installed hashes, Agent/Controller/Starter and
pending state before and after. Any missing, changed or raced fact defers
execution. After separate admission, permit at most one non-elevated owner
invocation with only `--verify-installed-selection`; bound output, exit and
duration. Timeout or uncertain outcome is not retry authority.

An eligible result may show the exact installed selection while native
status stays `Unknown`. It cannot establish live health, Starter enrollment,
update readiness, operation permission or installation success. The existing
[installed-only plan](INSTALLED-PROOF-BUILD-PLAN.md) remains the authority for
the source and production separation.
