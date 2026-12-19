# Draft: build proof for the exact Cafe .14 to .15 portable pair

This is a **main-based, undispatched, build-only draft**. It contains no disposable-user acceptance workflow. The .15 installer is already an
immutable non-Latest prerelease; this workflow does not publish or replace it.
It deliberately does not change `cafe.bat`, Web Runner, GitHub Latest, Windows
setup/approval state, or any release. There is no release write permission, no
private signing key and no installed launcher in this job. The GitHub OIDC
signing operation only attests the two build subjects.

## Fixed inputs, from independent review

| Role | Expected SHA-256 |
| --- | --- |
| .14 portable seed | e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63 |
| .15 portable target | 9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5 |
| .15 setup executable | 318ac02615cb84768575b193b709afce44bdedf99b42fb27f5eba9e00c5fdf2a |
| .15 setup GitHub proof | 6afa4caaafeaa17170d73811b4d38d34d461f62b33e99a714f0ec9f770b39c7b |
| .15 setup verification policy | d4de8a0a4d1bad1d6d0303a06cee6451a4cb437c5e77410d3bd915bf337726b5 |
| .14 signed core launcher bytes | 931a994b0c49f8405cdb9c7e988664ae59581cc482457ec41d02257a6edfd720 |

The generator is frozen at `dae233fb3bd0438bb3e8d1ee6ff1b59e4b9c97ef`.
The independent seed template is checked out at
`dc3ef21416c18254dc38d5bbb0f50765f026b6a5`. Its approved .15 template changes
only the marker and is also independently pinned. The stage verifies protected
setup artifact `17325521295` from run `50526424608` and source
`730608bdbe2d1ca97a13f8819d8ac55f1a579d5f`, public immutable setup release
`489359041` (exact eight files, not Latest), and public immutable signed .14
core/shared releases `489311513` and `489311602`. Actual public setup bytes
are freshly downloaded and pinned; the frozen generator verifies the installer
proof, both signed .14 manifests, the archive and the shared entry. No manifest,
catalog, API response or candidate approves its own hash.

## Before anyone dispatches

1. Independently review the exact workflow commit, all dependency digests and
   existing [disposable public-asset acceptance](https://github.com/fabjoncela/Cs-script/actions/runs/50527606812/job/155906649165).
   That run used real GitHub asset downloads from an empty cache, but injected
   the approved Contents/raw response and exercised the real restart loop
   separately, not a full production BAT relaunch.
2. Explicitly configure and inspect the dedicated repository environment
   `cafe-portable-transition-proof` with independent required reviewers,
   no self-review or admin bypass, and only the exact tag
   `cafe-portable-transition-v2026.12.19.14-to-v2026.12.19.15` allowed by a
   deployment tag rule. Use a ruleset that prevents moving the exact tag. Do not
   reuse or weaken the existing installer protection. **Stop** if these controls
   are missing: GitHub can auto-create an unprotected environment of that name,
   and a workflow-level check is not a substitute for protection.
3. GitHub must discover the independently reviewed workflow definition on main before a future tag workflow_dispatch is possible. Only after an authorized merge and verification, independently set environment variables `CAFE_PORTABLE_PROOF_REVIEWED_COMMIT`
   to the reviewed tag commit and `CAFE_PORTABLE_APPROVED_SEED_SHA256` /
   `CAFE_PORTABLE_APPROVED_TARGET_SHA256` to the digests above using the prior
   reviewed test record, not staged output. The helper rejects any different
   repository, event, workflow, tag, commit or pins. The operator must also type
   `APPROVE EXACT .14 TO .15 PORTABLE PROOF ONLY`. This draft does not create
   tags, environments, reviews, credentials, permits or releases.
4. Treat even workflow artifacts in the public repository as potentially
   externally accessible. Do not dispatch until independently authorized to
   attest and expose these exact bytes as build candidates. A successful run
   retains two separate named archives, each BAT and its own GitHub proof.
   Do not accept one subject if the other failed; nothing here promotes an
   artifact, chooses Latest, or makes an automatic update available.

## Independent consumer gate (not implemented by this workflow)

Before any later controlled download/transfer, an independent verifier must
obtain the expected role-specific SHA-256 values, repository, exact protected
workflow path and reviewed commit, exact ref and trusted GitHub verification
root from a trusted channel other than the candidate assets. Use the official
GitHub CLI to verify each bundle against the offline trusted root, matching the
repository, workflow, signer digest, source digest/ref, GitHub OIDC issuer and
GitHub-hosted runner; require exact SHA-256 and role for each independently.
Verify both subjects and their archive identities, fail closed if a proof or
any pin is missing, and keep the BAT bytes unchanged. This produces evidence
for a separately authorized delivery/enrollment channel; it is not trust by
itself.

An existing unpinned portable installation does **not** become enrolled by
downloading from mutable main or a URL offered by its own updater. This
draft provides no bootstrap trust policy, deployment authorization,
distribution path, controlled pilot, offline/rollback evidence, or second
signed runtime. Until those gates are decided independently, public Latest,
normal BAT updates, and production activation are untouched.
