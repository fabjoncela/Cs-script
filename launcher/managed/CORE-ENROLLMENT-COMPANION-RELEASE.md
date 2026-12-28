# Regular Cafe no-paste enrollment companion distribution

This is a separate **regular Internet Cafe** enrollment artifact, not the
Home Agent, Home installer, Web Runner, or an authorization embedded in a
legacy BAT update. The existing public .24.2 Core release and proof pins are
unchanged.

## Build and test, then promote exact bytes

1. Review and merge source first; the tag must point at an exact reviewed main
   commit. For this fixed .24.2 enrollment only, create
   cafe-github-core-enrollment-v2026.12.24.2 at that commit and manually dispatch
   **Build and test exact regular Cafe enrollment companion** on the tag.
   The workflow attests the exact Setup-Managed-Cafe.cmd as its own subject,
   verifies source, tag, issuer, workflow and digest, and creates a fresh
   non-admin disposable Windows user. Test-side UI Automation must find the
   exact consent dialog of the companion process. It clicks No, confirms no
   enrollment; then it clicks Yes, requires real managed Cafe UI, verifies
   its actual shortcut and redirect receipt, and checks no Home task exists.
   No test consent injection or fixture bypass is in the companion. If the
   hosted desktop cannot expose the button or the managed window, the job
   fails; do not publish.
2. Only a passing run retains the two exact files and provenance:
   the CMD and companion-proof.jsonl. Review the run, job, original artifact
   archive digest, source, and exact two file hashes independently. Set
   CAFE_CORE_APPROVED_ENROLLMENT in the existing protected cafe-core-production
   environment with the following six fields (not example values):
   source, runId, artifactId, artifactSha256, subjectSha256, proofSha256.
   The environment must remain owner-reviewed and restricted to main.
3. Dispatch **Promote exact tested regular Cafe enrollment companion** on
   main. The existing read-only release-lock credential stays in its original
   environment; the publishing job receives only the fresh check timestamp.
   Promotion verifies the exact tag/run/artifact, the native proof/consent
   smoke, exact inventory and SHA-256s, and GitHub proof again. It refuses
   pre-existing releases and incomplete, ambiguous or unrelated drafts. If a
   verified upload already completed but publishing failed, the publisher can
   resume only the unique exactly matching complete draft by its release ID.
   It checks the approved tag/source, title, notes, asset names, sizes and
   hashes and never overwrites or uploads any replacement on recovery. It publishes an
   immutable non-Latest prerelease, verifies public digests, and confirms
   Web Runner Latest is unchanged.
4. Independently re-download and verify the published files; only then add
   a release link and independently reviewed exact digest to the official
   enrollment handoff. Deliver the approved identity through a trusted
   owner channel so a mutable old BAT or a downloaded CMD cannot authorize
   itself. Do not recommend a CMD fetched only through its own mutable
   download/hash. The user opens the independently authenticated companion
   and selects Yes once; no PowerShell paste or public certificate purchase.

## Verified public release receipt

[Regular Managed Cafe enrollment companion 2026.12.24.2](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-enrollment-v2026.12.24.2)
is public, immutable, and a non-Latest prerelease, release ID 496481597.
It contains only the exact tested companion and its GitHub proof.

- Reviewed source: `1661781fde207ddc0ca46a4fa1a742e08645dfc4`.
- [Hosted standard-user No/Yes smoke](https://github.com/fabjoncela/Cs-script/actions/runs/51644277154):
  No made no changes; Yes opened the real verified Core .24.2 window, wrote
  the owned Desktop shortcut and protected redirect receipt, and created
  no Home task. Original artifact ID 17791518049, archive SHA-256
  `180e3fadb22f6e39d2fd4427e6d5b4b26e2813cedd95cdc693a8870f933ceb0b`.
- The first promotion attempt uploaded both approved assets but draft tag
  lookup returned 404. The [protected ID-based recovery promotion](https://github.com/fabjoncela/Cs-script/actions/runs/51646621944)
  verified the exact complete draft and published that same ID without
  replacing assets.
- [Setup-Managed-Cafe.cmd](https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-core-enrollment-v2026.12.24.2/Setup-Managed-Cafe.cmd),
  18,156 bytes, SHA-256
  `6b4b21a8ebb571d2cd684151c5f8988f4cc10c4ab6a0463c87571544e4f5147e`.
- [companion-proof.jsonl](https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-core-enrollment-v2026.12.24.2/companion-proof.jsonl),
  12,129 bytes, SHA-256
  `72a71e3c2fbcaae92ba1ee882e19aadff2742cc7a4721b599020934789c5e6be`.

After publication, both exact assets were anonymously downloaded, checked
against the approved sizes and SHA-256 digests, and verified with the
independently pinned Windows-signed GitHub CLI and pinned trusted root, without
inheriting GitHub credentials for proof verification. The verified provenance
binds the subject to the exact source, tag, repository and reviewed workflow.
Web Runner Latest is still v0.7.15. The companion was not executed on the paired
Home PC or any physical Cafe PC by this release check. The public artifact is
not itself the owner's independent enrollment authorization; follow
[the trusted handoff](CORE-FIRST-ENROLLMENT.md#switch-from-portable-cafe).

These workflows operate only on the fixed .24.2 enrollment tag. A later
companion version must review its pinned source and artifacts and use a new tag,
not replace this one.
