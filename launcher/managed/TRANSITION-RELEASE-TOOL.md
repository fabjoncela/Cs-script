# Build the authenticated portable transition pair

Only run the reviewed generator on a release workstation. Its eight setup asset digests, both workflow commits, the seed BAT digest, and the exact target BAT digest from the independently signed core runtime manifest must be approved separately from the input directory. An installer bundle, a mutable GitHub branch, or the candidate's own reported checksums cannot authorize these inputs. The setup asset bytes must correspond to the same immutable target release.

1. Prepare two pin-free BAT templates: the reviewed compatible lower-version seed, and the exact same-version BAT from the approved signed runtime ZIP. Do not change the signed runtime BAT to contain installer hashes. The generator checks exact existing markers, version order, native CRLF, PowerShell parse and the current legacy updater size limit.
2. Import the reviewed CafeManagedTransitionRelease.psm1 and call New-CafeManagedTransitionRelease with SeedTemplate, SeedVersion, IndependentlyApprovedSeedTemplateSha256, TargetRuntimeBatTemplate, TargetVersion, ApprovedSignedRuntimeBatSha256, SetupAssetDirectory, IndependentlyApprovedSetupPins, ApprovedSourceCommit, ApprovedSignerCommit, OutputDirectory, and ReleaseInputsIndependentlyApproved. The approved pins map is Installer, Signer (setup-policy.json), Publisher, Bridge, Verifier (the attestation PowerShell module), Gh (Windows-signed GitHub CLI), Root and Proof. OutputDirectory must be new and outside the source checkout.
3. The tool locks and verifies the exact input files and uses only the existing verification paths in CafeManagedInstallerAttestation.psm1, pinned GitHub build provenance, and the independently approved Windows-signed CLI. It does not start CafeManagedSetup.exe. It emits seed/cafe.bat, target/cafe.bat, and catalog.json only after proof. Review and independently authenticate both emitted digests. The originals and signed runtime remain unchanged.
4. A pin-free old BAT cannot use its generic Yes to enroll. Deliver the seed independently; don't use the existing updater from a pin-free build as the sole trust bootstrap. Once the seed is trusted, the exact higher-version portable target must be available through the updater's authorized channel. The currently supported updater fetches main/cafe.bat; the generator never changes main or publishes. Both BATs share the same next-version setup pins so the replacement can redeem the one-use receipt. The seed also checks the exact CRLF-normalized replacement SHA-256 before replacing the installed BAT; the target does not embed its own digest.
5. Before enabling ordinary users: test the real prompt on a fresh standard Internet Cafe Windows profile, verify the displayed consent and actual shortcut launch, no duplicate or Home Agent, offline fallback, and a second signed version/rollback. Treat an older BAT handed out without this catalog as portable until independently transitioned. Current installer/assets alone do not enable the feature.

## Separate .15 portable/setup review with the existing signed .14 runtime

`New-CafeManagedTransitionReleaseWithRuntime14` is a separate review-only
lane, not a relaxation of the same-version tool above. It accepts only the
default-off, pin-free `2026.12.19.14` seed template and the independently
approved pin-free `2026.12.19.15` **portable** target. The portable target
SHA is not the signed core launcher SHA. The exact .15 setup EXE and proof,
eight setup pins and approved workflow commits still follow the preceding
GitHub attestation policy. Use the same setup parameters as above (without a
version parameter), plus `TargetPortableTemplate`,
`IndependentlyApprovedTargetPortableTemplateSha256`,
`RuntimeAssetDirectory`, `SharedEntryAssetDirectory`,
`RuntimeReleaseEvidencePath`, `SharedEntryReleaseEvidencePath`, and
`IndependentlyApprovedRuntimePins`.

Supply the following independently authenticated inputs for that second pin
map. Save the exact API responses obtained and reviewed through an
authenticated GitHub channel for the two immutable releases **outside** the
closed runtime and shared-entry directories. Pin the response bytes
separately; do not use a JSON file generated from the inputs as evidence
for itself.

| Pin | Directory | File |
| --- | --- | --- |
| Manifest | runtime | cafe-core-runtime.manifest.json |
| Signature | runtime | cafe-core-runtime.manifest.sig |
| Package | runtime | cafe-core-runtime.zip |
| Publisher | runtime | publisher-key.xml |
| SharedManifest | shared entry | cafe-bootstrap.manifest.json |
| SharedSignature | shared entry | cafe-bootstrap.manifest.sig |
| SharedCore | shared entry | CafeManagedCore.psm1 |
| SharedResolver | shared entry | Resolve-CafeSharedEntry.ps1 |
| RuntimeRelease | separate evidence file | exact runtime API response |
| SharedEntryRelease | separate evidence file | exact shared-entry API response |

The two release names are `cafe-core-runtime-v2026.12.19.14` and
`cafe-shared-entry-v2026.12.19.14`. Their approved API evidence must match
the exact published, immutable asset tables. The existing release and
bootstrap verifiers check the signed Internet Cafe core ZIP and
`shared-entry` generation under the same separately approved publisher.
The signed launcher must contain that resolver's exact pin. After verifying
the independently approved .15 setup proof, the generator checks the EXE's
metadata and reads its embedded resources without starting it. The verified
EXE must have foreground provisioning enabled and contain this exact .14
runtime, publisher and generation. Run a different installer candidate from
a fresh Windows PowerShell process so the Framework's reflection-only
assembly identity cache cannot be confused with previous candidates.

The output is still only the two portable review BATs and `catalog.json`.
The new schema 2 separately records the portable target template, .15 setup
proof/pins and .14 runtime/resolver proof. It cannot sign, upload or activate
anything. The original command still emits the schema 1 same-version catalog.
Windows fixture tests use a disposable signing key and a local compiled EXE
inspected only as metadata. They do not prove the actual .15 EXE has been
built, approved, published, or exercised on a fresh Cafe profile.
