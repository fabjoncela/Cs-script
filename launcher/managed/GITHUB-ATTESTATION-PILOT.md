# Managed Cafe: GitHub build verification pilot

This standalone verifier checks a downloaded artifact against a GitHub Actions build attestation. It does not install or execute that artifact, contact the ProDesk, create shortcuts or tasks, accept update consent, or change `cafe.bat`. It is **not** an Authenticode signature, a Windows trust enrollment, or a replacement for the existing installer trust check. The regular Update prompt and production behavior are unchanged.

Use Python 3.8+ for the pilot only. Use a current, independently verified copy of the [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify) and independently authenticated [Sigstore trusted-root data](https://cli.github.com/manual/gh_attestation_trusted-root). The operator passes a local approval policy and its **independently obtained** SHA-256. Do not generate approval by reading hashes from the same mutable download that supplies the artifact. Never run a verifier supplied by the candidate release.

The approval policy is a JSON object with these string fields:

| Field | Approved value |
| --- | --- |
| `repository` | Exact `owner/repo`. |
| `workflow` | Exact `.github/workflows/<name>.yml` in that repository. |
| `source_ref` | Exact `refs/tags/…` or `refs/heads/…` observed in the proof, always accompanied by the exact approved source commit. The pilot allows an exact branch ref to exercise released test artifacts signed from demand-driven workflows; this alone does not approve a production release. |
| `source_sha`, `signer_sha` | Exact 40-character lowercase commit SHAs for the build source and the signer workflow respectively. For a non-reusable signer these may be the same. |
| `verifier_sha256`, `root_sha256`, `artifact_sha256` | Exact 64-character lowercase SHA-256 of the trusted CLI executable, trusted-root file, and approved artifact. |

Verify only from an already-downloaded bundle and independently authenticated trust inputs:

```text
python launcher/managed/cafe_attestation_pilot.py --policy policy.json --policy-sha256 <approved-policy-sha256> --verifier <approved-gh-executable> --root trusted_root.jsonl --bundle provenance.jsonl --artifact <downloaded-artifact>
```

The pilot uses bounded local snapshots and passes the independently approved repository, workflow, commit, source ref, GitHub OIDC issuer, SLSA provenance type, and GitHub-hosted runner requirement to the standard verifier. It does not issue arbitrary workflow assertions from predicate text. A missing or invalid input, nonzero verifier, or timeout is a rejection. An exit of zero proves that the CLI verified those particular artifact bytes under the exact pilot policy; those temporary bytes are removed and the tool does not certify a later path or execution.

```text
python -m unittest discover -s launcher/managed -p test_cafe_attestation_pilot.py -v
```

## Cafe-built preview

`New-CafeAttestedPreview.ps1` builds the checked-out core-only launcher, signs the inner runtime and bootstrap with a throwaway local key, verifies the closed archive inventory, and emits `cafe-managed-preview.zip`. It never executes a packaged script or places the private key in the archive. The GitHub workflow runs the disposable Windows installation, shortcut, rollback, and unsigned refusal tests before attesting the preview. It runs on main only, has no publishing credentials, and retains the clearly marked preview and proof as short-lived Actions artifacts, not a public Cafe release or updater input.

Run it locally with Windows PowerShell 5.1 and a fresh output directory under an existing local folder:

```powershell
& ./launcher/managed/New-CafeAttestedPreview.ps1 -OutputDirectory (Join-Path $env:TEMP ('CafePreview-' + [guid]::NewGuid().ToString('N')))
```

The workflow approves neither its throwaway key nor a Windows installer, and the package must never be added to the production Update prompt.

## Before any rollout

1. Move an approved release candidate to a dedicated, protected GitHub-hosted workflow with pinned actions and a fixed versioned release tag. Do not use the preview workflow identity as a production signer. Attest only exact reviewed build outputs; do not accept arbitrary paths, repositories, workflows or artifact inputs.
2. Establish a separately trusted distribution channel for the verifier, trust root and transition approval policy. In particular, choose how existing portable BATs obtain this first trust input without fetching its authority from the candidate release. Define rotation, expiry, revocation, downgrade protection and a separately approved runtime package identity. The pilot's explicit input is not a production enrollment solution.
3. Package and independently review a Windows-native integration. Standard Cafe PCs must not need Python, GitHub credentials, or a manually configured verifier. Preserve explicit consent to managed setup, the verified-byte handoff through installer start, rollback, and portable fallback. Do not disable the existing Authenticode check in the BAT.
4. Prove opt-in, shortcut creation, a second verified update, offline behavior, and rollback in a disposable Windows account before setting production pins. The paired Home Agent is still a separate migration.
