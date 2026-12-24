# Disposable exact-native Starter candidate acceptance

This is read-only with respect to GitHub releases and the paired PC. It never
publishes, creates a Home/Starter task, changes real pairing, arms a Start Agent
request, or writes a promotion approval. Do not run the hosted harness locally.

After the actual paired `.23.3` baseline has been accepted and published as an
immutable Starter release, build a fresh higher version using the existing
tagged build-only workflow. Independently review its exact run, artifact ID,
archive SHA-256, and the version|source|manifest|ZIP|proof coordinates. Dispatch
**Disposable exact Cafe Home Starter native acceptance** on reviewed `main`
with those four candidate inputs. The workflow has only read permissions and
does not use any production environment or its secrets.

The hosted Windows VM downloads the three closed immutable baseline assets,
checks the current source tag, validates exact retained candidate build metadata
and ZIP bytes, and independently verifies both manifest and package attestations
with its independently obtained, Windows-verified GitHub CLI/root. Two newly
created, non-admin, disposable Windows profiles then exercise the actual exact
native bytes, canonical paths, immutable accepted-slot verification, protected
selection journal, controller-trial adapter, and native nonce/readiness opcode.
The fixture uses synthetic DPAPI enrollment, an inert controller binding (not a
real Home controller), no registered task, and a loopback-only HTTPS relay that
can return only a not-ready reply or a rejection. Its short-lived test TLS
certificate is trusted only by those disposable accounts; production validation
and production code are unchanged. No Tailscale or real backend is contacted.

- Success: prove native no-enrollment/non-selected/unknown-opcode refusal,
  actual old receiver heartbeat, exclusive single receiver, actual higher
  candidate nonce, exact protected confirmation, fresh new heartbeat, Off and
  duplicate refusal.
- Reject: prove the candidate contacted the fixture and received the deliberate
  real HTTPS failure, exact native child known exit and vacant exclusive loop;
  actual controller adapter rolls back the protected selection and restores the
  prior native heartbeat without lowering the attempted high-water version.
  Assert protected pairing and scoped consent bytes did not change in either
  scenario. No arbitrary Start task or remote request is offered.

On success the workflow produces `starter-native-acceptance.json` as test
evidence only. Inspect its exact source/build/public baseline and both scenario
logs before hashing and retaining it. This does not assert production Home
controller handoff, real private Serve consent, native task scheduling, actual
paired update/rollback, or independent owner approval; those remain separate
checks in the exact promotion and paired pilot runbook. A failed/expired run
provides no promotion evidence, and no false receipt should be made from it.

This fixture cannot run before the approved `.23.3` immutable baseline and
exact retained higher build exist. Source parsing and the existing disposable
policy fixtures are prerequisites, not substitutes for that hosted run.
