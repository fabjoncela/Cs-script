# Core stable-entry repair companions (maintainer review, not delivery approval)

The immutable regular Core runtime/setup .24.8 remain unchanged. This distinct attended repair replaces only the verified stable entry for an already enrolled .24.5 or .24.6 account. No Home or Web Runner update is involved. Preserve runtime selection, shortcut, settings, credentials, prior entry and explicit owner default-No. This is not a new setup or silently installed update.

## Independently verified build and genuine acceptance

- Exact companion source: `ad7327355cc9477966617d6fa0c154fe4a3ab6bd`; GitHub-hosted review workflow `cafe-core-repair-handoff-review.yml`, run 51675387056 attempt 1, four artifacts, all successful. No release published by that workflow.
- Real .24.6 smoke: run 51784643086 attempt 1, source `1beddf55cb7d133a71d5d09877cfc84867ecebae`, result SUCCESS. Real disposable standard user enrolled independently verified immutable public .24.6, actual Cafe shortcut opened; default No left entry and receipt unchanged; exact .6→.8 repair returned CoreEntryUpgraded and reopened retained .6 using existing shortcut; actual Restore returned PreviousEntryRestored and reopened retained .6. Final receipt: “PASS: exact repair No, Yes and Restore preserved the selected Core runtime and existing shortcut.”
- .24.5 artifacts independently verified but genuine .5 acceptance is **pending**. Its separate test-only workflow uses exact public .5 source and assets, and the shared fixture permits only the two fixed source/version combinations with matching workflow. Do not claim .5 acceptance until its own hosted receipt passes.

| Original | Operation | artifact ID | archive SHA256 | command SHA256 | proof SHA256 |
|---|---|---:|---|---|---|
| .24.6 | Upgrade | 17805020660 | 596c15919024575c3b23a72af58f8eed56ea1e64367090b5c17ed1f86a18bc9e | 644e821e943cc3d02c260f2a1f57a593f62d71a9b6e9f943f607193e2027735e | 4204f59ba85db4fba6daf9a30b0fa273715c3be50f5359107b2da3bbf5737713 |
| .24.6 | Restore | 17805175335 | e8cc79c2691e2c16da777735d4f686f5b4f39d0678d87625ecc961f1840aa157 | 4c459cb36d9e97a4ac1c35211eb9c677296504f16723d0bea987714585268bca | d3fae06754ee58292f885678d14e547e6ea4923a35c8bc65f9e5660774773df5 |
| .24.5 | Upgrade | 17805140081 | 0327490c284d7d46e2c4458a54bd6dff9405dd1fb9f36027e9c28e8819d0ca7f | 272d25e3bf2269f40a8a019810f482c83dc1e3762ae8ac40407bc238bc6e1835 | 7270429f25a4209479b4d02db06f7b11296b140e5bf02ccdd50d149cbe3ba5ff |
| .24.5 | Restore | 17805046285 | 25fbf0000979f46123a8d5764d2e667ab57b2777ef3ecace95c51d43d1166f47 | 77e90c6c1e0c0f5e49175926c7d22322ae54f479c3fd788e92f6e11f81324710 | 340d947aa8eb1eac1a2aea072f28cee6f6049bc5422d38083b3e0d2afbd4993e |

## Proposed exact separate release delivery (requires owner approval; nothing published here)

1. Require successful real hosted acceptance for the exact pair to deliver, and review actual source/receipt and unique unexpired artifacts. Download archives anew and verify API archive digest, exact two-file inventory, bounded length, command/proof names and SHA256 table. Independently verify each command against its corresponding proof bundle, the independently frozen GitHub verifier and trusted root, exact repository, signer workflow, signer/source digest, main ref, issuer, SLSA predicate, and hosted runner policy. Verify reproducible bytes remain identical; don't rebuild or retag the reviewed artifact.
2. Confirm immutable releases are enabled by repository API, original .24.5/.24.6/.24.8 public runtime/setup assets remain unchanged, and latest remains the existing Web Runner release. Use distinct proposed tags for operation/version so each release can contain the exact command filename and unrenamed `repair-companion-proof.jsonl` (two files only): `cafe-github-core-entry-repair-v2026.12.24.6-to-2026.12.24.8`, `cafe-github-core-entry-restore-v2026.12.24.6-to-2026.12.24.8`; analogous .5 tags only after real .5 acceptance. Each previously absent tag must point directly to exact companion source, never mutate a tag.
3. Prepare a draft prerelease with `make_latest=false`, exact two assets, explicit attended old-version scope, exact source and successful receipt link. Verify every draft asset's metadata and independently redownload hash before public transition. No overwrite, no release/latest or updater changes. Abort on existing tag mismatch or unrecognized asset.
4. Following explicit owner approval for exact public delivery, publish existing verified drafts as prereleases. Recheck `immutable=true`, exact source/tag/asset inventories, hashes, independent provenance verification of anonymous public downloads and unchanged latest/Web Runner/regular releases. Keep any failed verification honest and do not publish remaining uncertain companion.
5. Users of an exact affected old enrollment need the matching Repair command, as a local attended action. Offer corresponding Restore separately. Public .24.8 first enrollment already has the corrected entry; do not offer this repair to a new account, Home Mode, unrecognized enrollment, or different old setup. No automated raw command execution or release promotion by this documentation.

Archive artifacts expire Dec 31, 2026 at approximately 22:07 UTC. Until delivery is independently verified, this table is evidence for review only, not a public installation instruction.

## Protected .24.6 only promotion implementation (source review)

The dispatch-only `cafe-core-repair6-promote.yml` is built specifically for accepted .24.6. It cannot publish .24.5. It uses the existing protected read-only immutable-policy check, then the protected Core production environment and explicit exact-pair variable approval:

`CAFE_CORE_REPAIR6_APPROVED=publish-core-24.6-repair-and-restore:ad7327355cc9477966617d6fa0c154fe4a3ab6bd:51675387056:51784643086`

Do not set this variable or dispatch until the owner approves the two exact attended companions above. There is no automatic continuation. Restore is published first; Repair remains unpublished if Restore verification fails. Existing tags/releases are rejected, never overwritten. Both exact drafts must be independently downloaded and proof-verified before public promotion. A partial publication or draft failure requires maintainer review rather than automatic cleanup or overwrite. Public immutable assets and unchanged baseline release inventory and Web Runner Latest are rechecked. Nothing in this source change installs, updates, enrolls or modifies a PC.
