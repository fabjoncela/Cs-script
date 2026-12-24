# Home first-enrollment build-only operator

This separate workflow is a **build and evidence candidate only**, not a public
installer, production tag, consent grant or update feed. The earlier Home
setup review archive remains separate, as do Internet Cafe Core setup and
Web Runner.

The manually dispatched `cafe-home-first-enrollment-build.yml` accepts only
reviewed main. Its source is the exact workflow checkout. Supply the intended
immutable Home runtime version/source and minimum version plus exact
manifest, ZIP, runtime proof, controller EXE and controller proof SHA-256
values from **independent review**, never values supplied by a downloaded
archive. The controller and runtime must ultimately meet the existing
first-switch operator's shared approved version/source policy. Setup source
and runtime source are deliberately separate.

The archive contains the fixed repository-relative first-switch operator and
closed Home source dependency inventory, not the runtime, controller image,
verifier, trust root, keys, account state or pairing data. Canonical
`home-enrollment.json` binds the plan, exact bytes and hash of each leaf, and
`activationAuthorized:false`. The entire archive is attested under a
distinct workflow and exact source/signer digests. The verification API must
receive the independently approved plan, archive/proof digests, separately
provisioned and pinned Windows-signed GitHub CLI + trusted root. It never
imports or extracts archive members. The workflow independently verifies its
own build output only; the resulting evidence honestly leaves runtime/
controller independent verification and disposable activation false. It has
no release publication or activation capability.

## Remaining activation gate (future review)

1. An independently authenticated Home-specific bootstrap, not this
   downloaded archive, must supply the verifier/root and exact plan. The
   bootstrap must hold verified archive, proof, and all approved input
   handles through review, then provide a private exact source closure for
   the existing first-switch operator. It must not run setup from a
   downloaded ZIP merely because the manifest checks its own hashes.
2. Independently verify genuine immutable Home runtime and matching
   controller proof under their existing separate workflow/tag policies;
   inspect current paired standard-user owner, exact task action, current
   pairing and idle desktop. Keep Core and Web Runner unrelated.
3. One local default-No consent explains official copy/startup, rollback,
   and optional automatic updates. No ProDesk or signing passphrase.
   Existing legacy agent may still require one local Quit, because its
   old implementation cannot prove safe remote shutdown. A missing
   approved owner or task prohibits the first switch.
4. Use the existing verified first-switch transaction. Prove a bounded
   real no-job paired candidate and commit receipt before altering startup.
   Request one exact normal task start and verify persistent fresh check-in,
   official desktop route and pairing invariance. On failure restore the
   independently proven original route, no arbitrary kill or fallback.
5. Exercise genuine attested disposable standard-user setup and rollback,
   interruptions before/after route switch, wrong proof/source/root, user
   decline, stale task, concurrent launch, reboot/sign-in, and actual
   persistent no-job fresh check-in. No real personal credentials in this
   trial. Only after that and explicit separate approval can a distinct
   frozen setup family be considered for publication and connecting
   Home Settings. Until then no UI button/download or automatic activation.
