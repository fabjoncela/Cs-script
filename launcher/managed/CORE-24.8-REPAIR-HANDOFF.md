# Repair an existing regular Managed Cafe entry

The already published immutable Core 2026.12.24.8 Runtime and Setup are
unchanged. Successful normal Runtime updates do not replace the stable entry.
The old .24.6 stable entry could show a verified background update but fail
when Yes was selected. The corrected .24.8 stable entry was exercised with
genuine .24.6 enrollment, explicit No and Yes, and candidate launch failure
with rollback in [hosted Windows run 51668862911](https://github.com/fabjoncela/Cs-script/actions/runs/51668862911).
The .24.7 runtime/setup were never published.

## One-time repair (exact .24.6 companions published)

The independently reviewed .24.6→.24.8 [Repair companion](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-entry-repair-v2026.12.24.6-to-2026.12.24.8) and [Restore companion](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-entry-restore-v2026.12.24.6-to-2026.12.24.8) were published as immutable prereleases in successful protected promotion [51864027619](https://github.com/fabjoncela/Cs-script/actions/runs/51864027619). The exact owner-approved original .24.6 enrollment is still required; this does not publish the .24.5 variant, authorize other original setups or newer runtime versions as substitutes, or provide a generic repair. The independently approved companion hash and local consent below remain required.

1. Confirm which setup originally enrolled the regular Windows account. If it
   originally used the exact .24.5 or .24.6 setup, with the normal minimum
   floor 2026.12.19.14, and the stable entry has not subsequently been
   replaced by a different setup, request the matching owner-approved repair
   companion. A current **runtime** version is not enough to choose the
   original setup. For example, an account that originally used .24.2 and
   now runs .24.6 needs a different independently reviewed repair. The
   current companion will not guess or install over it.
2. Obtain `Repair-Managed-Cafe-2026.12.24.6-to-2026.12.24.8.cmd` (or the
   exact `.24.5-to-2026.12.24.8.cmd` variant) from the owner via a trusted
   channel, after independent build provenance and hash verification. A
   mutable README, the file alone, or its own printed hash is not approval.
3. Close Cafe and CS2 normally. Double-click the approved repair file as the
   normal Windows user, not as administrator. The single local confirmation
   defaults to **No**. Select **Yes** to repair, or **No** to leave everything
   unchanged. Wait for the result message and close the command window.
4. After a successful repair, open the **existing Cafe shortcut**. Settings,
   credentials, runtime selection and shortcut remain unchanged. The next
   verified update works through the existing background banner/consent.

This is not a Home PC repair, first installation, portable launcher update,
silent automatic patch, or new background service. If the original protected
enrollment or closure does not match the selected supported pair, repair
refuses. If the account is busy, close Cafe/CS2 normally and retry. Never run
repair as administrator or bypass Windows security warnings. No server,
ProDesk signing key, passphrase or paid certificate is required.

For explicit recovery or reversal, the owner can supply the separately
approved `Restore-Managed-Cafe-2026.12.24.6-to-2026.12.24.8.cmd` (or .24.5
variant) matching the original enrollment. It asks once before recovering
the previous stable entry using the same exact proofs. It does not downgrade
the selected runtime. If a transaction leaves an unresolved recovery journal,
stop and use this independently approved recovery route; do not delete the
journal, trust files or runtime selection. A failure to verify or recover
must remain visible instead of launching an unverified portable copy.

## Owner review and build proof

The source-only handoff consists of `Repair-Managed-Cafe24_8.ps1`, a
deterministic `New-CafeCoreRepairHandoff24_8.ps1` builder and an independent
review workflow `cafe-core-repair-handoff-review.yml`. The four fixed outputs
have exactly one approved old setup/version, operation and fixed new setup.
There are no user-supplied URLs, archive paths, trust pins or unrestricted
commands. The handoff checks the already-installed verifier and trusted
root against independent approved hashes and checks the verifier Windows
signature. All seven operator modules have separate independent pins for
the exact reviewed .24.8 raw LF bytes and exact Windows CRLF checkout bytes
used in the successful hosted acceptance. The handoff accepts only those
raw hashes, deterministically converts them to CRLF, checks the exact
independently approved Windows hashes, and holds both sets while importing
only the approved Windows bytes. This is not a generic line-ending fallback.
Both setup archives and proof bundles are pinned to the immutable public
release bytes. It holds those exact verified inputs
while calling the existing operator. No module is imported out of a
downloaded setup archive before its independent proof is verified.

After code review and merge, dispatch the **build-only** workflow on main
with its exact reviewed source SHA. The four independent artifacts include
separate GitHub companion provenance; this does not publish or authorize
installation. Independently retrieve the exact retained artifact, check its
archive digest and closed inventory, verify each companion subject with the
independently pinned verifier/root, repository, explicit main source ref,
exact approved source and fixed workflow signer digest. Verify the candidate
before independently communicating the approved companion hash to the owner
or Windows account. Do not replace the established independent bootstrap
with a raw GitHub download or a hash provided by the untrusted downloaded
file itself. A production companion handoff requires separate approval and
an actual disposable normal-user confirmation/launch smoke; this review
workflow intentionally never executes the attended wrapper or publishes a
release.

The native source fixture checks supported/unknown coordinates, exact pins,
one default-No consent, four reproducible fixed handoffs, and no alternate
launch path. Its optional `-ExactReviewRoot` mode verifies the actual public
.24.5/.24.6/.24.8 setup archives and proof bundles, reconstructs the exact
approved .24.8 raw operator closure and both deterministic old/new entry
plans, then exercises native DPAPI receipt and stable-entry file transactions
in a disposable directory. State and shortcut witnesses are inert fixture
files, not claims of a real window test. The real prior .24.6 enrollment,
shortcut and UI were separately tested by run 51668862911; that run did not
execute this later convenience wrapper. No paired PC, Home Agent, Web Runner,
release tag, signing or server changes are part of this handoff.
