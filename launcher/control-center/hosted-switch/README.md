# Genuine Home-family Control Center Switch acceptance (review only)

Separate fixed test-only workflow `cafe-control-center-switch-acceptance.yml`
requires a reviewed main-only manual dispatch on GitHub-hosted Windows; the PR
job only runs syntax/guard and metadata negative fixtures. Read permissions
only. No runtime publication, production switch, owner account, live pairing,
task registration, credentials, remote commands or agent/controller install.

The exact old Home .17 (run 51657264287, artifact 17796883122) and new Home .19
(run 51666517423, artifact 17801700544) review companions and proofs are
hard-pinned in the resolver and supervisor. The resolver verifies both exact
remote tags, reviewed source ancestry, exact successful build-only run/attempt,
closed build-job inventory, retained archive SHA/ID/length and unpublished
.19 runtime. The artifact downloader independently checks archive digest;
the Windows supervisor checks both extracted subject/proof digests and exact
source-module git-blob digests. An unrelated release or other candidate
is not accepted. This is deliberately not a generic updater or promotion gate.

The supervisor creates one fresh, non-admin hosted test profile and seals
its prepared inputs read-only. The worker has a synthetic HomePC mode setting
but no real or synthetic pairing, Home binding, controller or agent. It uses
only the original verified public-function first install and two-version
Switch/Rollback routes with genuine pinned independent GitHub proof. The
worker removes inherited tokens, uses its own disposable verifier working
directory, and reports only bounded allowlisted phase/result text. The
approved disposable workflow, not a click on a real PC, is the test consent.

Acceptance requires:

- Genuine .17 base and real Start-menu shortcut open the native, responsive
  Control Center window, and its exact just-started child closes gracefully.
- WhatIf and a tampered disposable candidate do not alter old selection.
- A foreign shortcut remains byte-for-byte intact; no new slot created.
- Genuine .19 Switch selects the exact digest slot and native shortcut,
  preserves canonical .17 and exact shortcut backup, and opens/closes actual
  unmodified genuine .19 native UI.
- Genuine .17 rollback selects the old exact digest slot, preserves both
  genuine slots and both exact shortcut backups, and opens/closes the actual
  old native Control Center.
- No Managed/HomeRemote state, Home binding or Home tasks created.

A title/handle/responding/normal-exit witness of the exact started child proves
the actual native UI opened; it does not claim a real paired Home component is
ready or any function is authorized. The worker uses no injected marker or
modified attested UI, no arbitrary process search and no generic clicks.

Local readiness checks: Python negative fixtures, Windows PowerShell syntax
and deliberate missing-home-host-flag refusal. No local Windows account,
installed files, live shortcut or native UI launch. Running the actual
standard-user test remains a separately reviewed hosted dispatch.
