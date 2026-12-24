# Regular Cafe exact artifact promotion

The [standard-user Windows pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51296400024) tested source `e8369c6073549e90abd0477da68d24d6e60b8606` in three disposable Windows profiles. Real Cafe opened via the new Desktop shortcut after verified `.22.4` setup. A real `.22.5` launched after approval with `.22.4` retained. A separate run induced a Windows startup file-sharing failure for `.22.5`; the prior verified `.22.4` UI reopened without retry. The staged pilot did not publish or touch a physical Cafe or Home PC. The later public smoke and publication receipt below are separate.

The [`.22.4` candidate](https://github.com/fabjoncela/Cs-script/actions/runs/51295823258) setup ZIP SHA-256 is `f28da941c7284da029c42fe3a247cc812a07fe6784bf9a3a6a42614e9f601dca`; setup proof SHA-256 is `46b185afe56a8cef5d4ffaae2571e9c68f64e4931325fdf8f27095ef5fdd4e70`. The [`.22.5` candidate](https://github.com/fabjoncela/Cs-script/actions/runs/51295840087) corresponding digests are `98d31af4318dcbcbf4701326a9e9631ae7e38c200b433e4f6126000169339132` and `de6b6d419cbf59073c705c66237e876200e201754bbc9bbd3e98cda65b06abd0`. These are independently attested archives and proof envelopes, not Windows Authenticode signatures.

## Live rollout receipt

The three-asset Runtime and separate two-asset Setup are public and immutable for both versions. They were promoted exactly from the original tested GitHub Actions bytes, not rebuilt. Protected publishing receipts:

- [2026.12.22.4 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.4) ([run](https://github.com/fabjoncela/Cs-script/actions/runs/51299910998)); [2026.12.22.4 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.4) ([run](https://github.com/fabjoncela/Cs-script/actions/runs/51300798464)).
- [2026.12.22.5 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.5) ([run](https://github.com/fabjoncela/Cs-script/actions/runs/51300109857)); [2026.12.22.5 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.5) ([run](https://github.com/fabjoncela/Cs-script/actions/runs/51301002574)).
- Anonymous re-download and proof verification matched all ten exact runtime/setup assets. The [post-publication Windows smoke](https://github.com/fabjoncela/Cs-script/actions/runs/51301569857) proved the real public .5 first install and real public .4-to-.5 update; rollback was proved with the same bytes in the [pre-publication pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51298841335). Web Runner Latest remained v0.7.15. No physical fleet or paired Home PC was migrated.

## Owner release setup (configured for this rollout)

1. In repository Settings → Environments, create `cafe-core-production`, require the owner or another authorized reviewer and restrict deployments to the **main branch only**, no tags. Keep it distinct from Home. An owner who cannot review their own run can have another authorized actor start it; do not relax approval.
2. The approved Home release-policy permission is used only by a no-checkout, read-only job for the exact repository immutable releases GET. It emits only the check time; neither the Core environment nor publisher receives this secret. The Core job rejects a check older than ten minutes and confirms the final immutable release after upload. If the read fails or approval takes too long, rerun rather than bypassing the check. Do not copy the credential, change its scope, expose it outside the read job, or change Home deployment settings.

3. After distinct approval for the intended release(s), store the matching approved receipt(s) below as the environment variable CAFE_CORE_APPROVED_PROMOTIONS (a JSON array). Dispatch **Promote exact tested Cafe Core artifact** from main for the version and select Runtime first, then Setup. Review each protected deployment. Downloads must match the original run, artifact ID, archived digest, original GitHub build proof and all exact tested file hashes. No rebuild is permitted. If the retained Actions artifacts expire on 2026-12-30, fail closed and build and test a new version instead of silently replacing the approved bytes. Runtime has just three assets; the separately immutable Setup release has the ZIP and proof only. Both are non-Latest. Home and public Web Runner are untouched.
4. The setup ZIP and proof can be downloaded from the exact cafe-github-core-setup-v version release after it is published. Follow the [first enrollment guide](CORE-FIRST-ENROLLMENT.md) to acquire the independent verifier. A fresh regular Cafe PC uses first setup only once, while an enrolled PC offers ordinary launch-time Update → Yes. Legacy BAT updates alone do not establish setup trust. Public discovery and first setup after publication have their own smoke test above.

```json
[
  {
    "tag": "cafe-github-core-v2026.12.22.4",
    "source": "e8369c6073549e90abd0477da68d24d6e60b8606",
    "runId": 51295823258,
    "artifactId": 17646262533,
    "artifactSha256": "26785abac5437cd732d33932600079749b446932f5d8eb97b273e776f1ea2514",
    "manifestSha256": "4713f8569a6bacf07c4ee7272c535e248111b90277e0b17284ecba55a5f514b6",
    "runtimeSha256": "8cfbcd6375ad03fd30f339407dc6e1b260caa5631164ecfd169414e2fa18eaa0",
    "proofSha256": "0861069d39368a9b9196a85396048a727be9da9ba758ca89a26effce8370836c",
    "setupArtifactId": 17647710005,
    "setupArtifactSha256": "5c3a37957425319c9bc1e625a2c26f3a8881cf915f69b0c81c122ecb7d783d94",
    "setupSha256": "f28da941c7284da029c42fe3a247cc812a07fe6784bf9a3a6a42614e9f601dca",
    "setupProofSha256": "46b185afe56a8cef5d4ffaae2571e9c68f64e4931325fdf8f27095ef5fdd4e70"
  },
  {
    "tag": "cafe-github-core-v2026.12.22.5",
    "source": "e8369c6073549e90abd0477da68d24d6e60b8606",
    "runId": 51295840087,
    "artifactId": 17646377827,
    "artifactSha256": "dfb3cd0b933ca8ef57f13d24f6a926515817a7575ae1e8d7bd554b4c38d61b2a",
    "manifestSha256": "25867a4aa7dd23ea7216bfdee2146c12c77687fec25ef306f50c73092103b54b",
    "runtimeSha256": "14a209a7e771c2769d88bf244ce304f58f8460b22802fc175747d878d268adcf",
    "proofSha256": "5f70b57d4a7017527120ee780187b0e1bc16e4914776b615d03bb2ae4472de9a",
    "setupArtifactId": 17646253111,
    "setupArtifactSha256": "7f8b3b78c37f8fb982ffc25d7a665e28f7118f0ff7245c985cfeb9efb6740606",
    "setupSha256": "98d31af4318dcbcbf4701326a9e9631ae7e38c200b433e4f6126000169339132",
    "setupProofSha256": "de6b6d419cbf59073c705c66237e876200e201754bbc9bbd3e98cda65b06abd0"
  }
]
```

## Core 2026.12.24.2 release receipt

- Source `4a1bd5d290b027e107a1f94c715a93c908ee933c`, [retained build-only run](https://github.com/fabjoncela/Cs-script/actions/runs/51628872406), [real standard-user pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51629416719). All four scenarios passed, including first setup, previous-version update, induced rollback, and updated portable BAT redirect.
- [Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.24.2) [exact promotion](https://github.com/fabjoncela/Cs-script/actions/runs/51629737035) and [Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.24.2) [exact promotion](https://github.com/fabjoncela/Cs-script/actions/runs/51630209866) are separate immutable non-Latest prereleases. All five published files were anonymously downloaded and matched the independently verified originals. The public Web Runner Latest remains 0.7.15.
- The [post-publication Windows smoke](https://github.com/fabjoncela/Cs-script/actions/runs/51630621924) passed exact anonymous asset discovery, real first setup and actual .22.5-to-.24.2 update after Yes, retaining the previous version; test-only PR #241 was closed unmerged. No physical Cafe fleet or paired Home PC was changed by these hosted tests.
- [First enrollment or older Core redirect repair](CORE-FIRST-ENROLLMENT.md) has the exact new setup and independent wrapper/source hashes; it keeps the prior original setup proof for record-only repair. Never infer first enrollment authority from legacy Update Yes.