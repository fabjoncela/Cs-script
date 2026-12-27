# Fixed Core 26.10 → 27.3 stable-entry repair handoff (review only)

The public immutable Core Runtime and Setup 27.3 are published (protected run
52161819811, release IDs 499954414 and 499955037). Ordinary runtime updating
does not replace the independent stable entry. New regular Core accounts
enrolled with 27.3 Setup already receive its corrected entry. Existing
accounts whose **original** enrollment is exactly 26.10 can qualify for the
separate stable-entry maintenance route. The current runtime version alone
is not sufficient; do not use this on Home, Web Runner, portable or a
different original enrollment.

The exact disposable hosted standard-user review
[52186527852](https://github.com/fabjoncela/Cs-script/actions/runs/52186527852)
passed on main 66a2d5ee8e6fbfed61bae6178e26dae0fb999109. It verified both
published predecessor and candidate setup/runtime pairs, created the actual
old Core shortcut, upgraded the stable entry without changing selection or
shortcut, observed the real same runtime window, rejected uncertain replay,
and explicitly restored the prior entry. This qualifies the trusted operator
transaction, not execution of this new convenience wrapper.

## Existing exact operator route

Use Invoke-CafeVerifiedCoreEntryMaintenance only from separately authenticated
operator source at the exact tested commit above. Never execute a raw
download as its own authority. On an eligible normal Windows account,
close Cafe and CS2, independently verify and hold both approved public Setup
archives/proof bundles and the original installed GitHub verifier/trust-root
pins. Original and new setup coordinates are fixed:

- Original: 2026.12.26.10, source d02cce218c6dd93d3a8d885b1a891c10ec77b261,
  archive SHA-256 2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05,
  proof SHA-256 0db1cdd7e39d2ef5596a62c1ee97320674792f70830010d0c70d3881f1a0250b.
- New: 2026.12.27.3, source 0b714a60df57955614bf17aba59e5b1bd0802832,
  archive SHA-256 2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154,
  proof SHA-256 e5782bf84918e3cfc5ced3fb5b9532af9bd008102a0c691dbc9043a4648403c4.
- Original enrollment source/version must remain the original coordinates
  above; the independently approved minimum floor remains 2026.12.19.14.
- Restore uses the same verified inputs, with Operation Restore rather than
  Upgrade. Do not delete a recovery journal or rewrite the selected runtime.
- The installed owner-bound redirect receipt, stable closure and retained
  active runtime are verified by the existing operator before writes. An
  unknown receipt, busy account, altered closure, or unexpected setup refuses.

The exact old/new pins are embodied in the new handoff script; its operator
source is pinned independently of the candidate setup itself. Both exact raw
LF and exact Windows CRLF copies of the seven closed modules are verified
and held, with a separate owner-only disposable staging directory. The
one-click CMD embeds a fixed compiled native path-fence DLL; the build-only
workflow attests both subjects and the retained artifact contains the CMD,
the exact DLL and shared proof. Runtime verifies the embedded DLL hash and
loads its bytes in memory, never compiling or loading an unpinned path.
Native relative FILE_CREATE returns the actual created directory handle (no reopen adoption window); create-new leaf operations and held ancestry prevent
redirection, existing-target truncation and sharing/rename during imports.
Downloads stream bounded stdout to held CreateNew files; module and setup
closure identities, hashes and exact directory inventory are checked before
and after import and the operator call. A held empty directory reserves the exact optional Home Starter import pathname so it cannot become an unverified late-added leaf. Deliberately retain bounded public-only
scratch rather than delete pathnames after closing the identity fences. The
already enrolled trust verifier and root are verified using independent
fixed hashes, including the verifier's Windows signature.

## Proposed one-click companion

This source drafts only two fixed, deterministic CMD deliverables:
Repair-Managed-Cafe-2026.12.26.10-to-2026.12.27.3.cmd and
Restore-Managed-Cafe-2026.12.26.10-to-2026.12.27.3.cmd. No caller-selected
paths, other original versions, or automatic portable fallback. Each
requires one normal-user local confirmation, default No. It never chooses
an arbitrary old BAT, enrolls a new account, changes selection, or changes a
task/shortcut. No routine runtime update or Home agent can activate it.

Before distribution, the exact source needs independent review, native PR
fixture pass, an owner-only first-attempt reviewed main build-only workflow,
independent retrieval and verification of both closed three-file companion artifacts and both attested subjects
(exact source and workflow signer), and a separate hosted disposable **actual
attended wrapper** smoke, not just the operator test above. Then require
separate genuine protected publication and independently approved delivery
hash. The older .24.6→.24.8 companions and their promotion policy remain
unchanged. No new route is published or enabled by this review.
