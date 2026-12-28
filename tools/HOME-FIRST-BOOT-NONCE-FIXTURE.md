# Disarmed Home-only first persistent boot receipt review

No production module changed, no exported entry, no files installed or released.
Source basis: main cd67f88bdacb985c1c5bc6362c79836f649ad010 (readback);
existing boot writer/reader source at main 07d9f528, blob
c8152be6a5ba557b5077983d93cf0e371392cb8f, existing persistent acceptance
blob abcb10705261a99dcd87a401e382c00b846603e3.

The production old schema2/3 reader and writer remain untouched. Schema4
preserves every field, preserves prior explicit auto-updates consent, and
adds only acceptanceNonce. This separate private proposal seals canonical
bytes with existing root-bound DPAPI entropy. It verifies the exact
independently supplied expected protected-receipt SHA before unprotecting,
then equals the expected canonical record including nonce. It accepts only the same object reference of a privately create-new, share-none fixture handle under a unique direct TEMP child with non-reparse directory chain. It is explicitly a trusted fixture seam, not a validator of arbitrary native handles. No production handle identity/final-name/single-link guarantee is claimed; the real independent commit must use the existing native path/handle authority. It deliberately returns sealed bytes rather
than publishing a boot file or an anchor.

**Not authority:** the future independently trusted native first-install
commit must validate the original base receipt, exact paired owner, matching
runtime and Controller, trusted verifier/root, exact route and native
activity fence, generate its nonce, hold the exact verified slot, and
commit this sealed receipt plus the existing one-time journal seed. A distinct
monotonic commitment issuer must authenticate the receipt SHA, nonce and
complete enrollment identity across interruption/replay. The journal anchor
already binds committedBootSha256 and nonce; it is therefore not embedded
back into this receipt (avoids circular digest). The external commitment
cannot be derived from both local DPAPI files. Rolling both files back is not
detectable from DPAPI alone, so neither this proposal nor the fixture is a
production rollback proof.

Native disposable fixture: schema2 and schema3 conversion with unchanged
original input; exact schema4 roundtrip; old receipt and old nonce refusal
against new expected commitment; missing/wrong commitment; wrong owner,
Controller, modified and appended sealed bytes, unknown fields, old schema downgrade, wrong root, shared/renamed foreign handles, attempted rename of own exclusive fixture lease, and closed fixture lease. Synthetic digest/nonce fixture input is an assertion
fixture, never a genuine Setup authority. Native Windows execution remains
required; no local PowerShell runtime on the cloud machine.

Future integration needs an independently reviewed authority before admitting
schema4 into existing boot readers (all call sites, especially update enable,
controller rebind, legacy rollback). Existing schema3 path and consent
semantics stay exact. Neither Core installer nor dormant Starter owns this
authority. Only after matching runtime+Controller build with actual native
commit and independent anchor, test genuine standard-user InteractiveToken
sign-in, persistent fresh check-in and rollback via existing transaction and
one-shot acceptance journal. No duplicate review dialog or per-user trust
bootstrap accepted. Current inert review remains disarmed.
