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

Release receipt: the exact companion passed the [hosted standard-user No/Yes
smoke](https://github.com/fabjoncela/Cs-script/actions/runs/51644277154) at
source `1661781fde207ddc0ca46a4fa1a742e08645dfc4`. The approved files were
independently downloaded and verified. The first promotion attempt retained
the exact two uploaded assets in draft release ID 496481597; a tag lookup
returned 404 before publication. This is **not a published release**. Resume
only the exact verified draft through the protected promotion workflow.
Do not use a draft workflow artifact as enrollment authority. The new workflows
operate only on the fixed .24.2 enrollment tag. A later companion version must
review its pinned source and artifacts and use a new tag, not replace this one.
