# Owner-reviewed offline Cafe Home release gate

Use this runbook for the first managed rollout. It deliberately does **not** install a GitHub Actions secret or publishing workflow. The PowerShell module packages and verifies; it never creates a tag, uploads a release, changes repository settings, or starts a live agent. Publication requires an authorized owner to perform and verify the short release steps below.

## Before packaging

- Complete the paired Windows migration and update acceptance cases. Identify the exact reviewed commit on `fabjoncela/Cs-script` `main`, with the launcher metadata/version bump finished and the Windows and cross-component checks green. Review release approval and the expected source hashes independently of the artifacts.
- In the trusted release checkout, refresh `origin/main` over HTTPS while online. Then use the clean local `main` at exactly that reviewed SHA in the offline signing environment. The preparer refuses a detached HEAD, non-main branch, wrong origin, dirty checkout, or a mismatch among reviewed SHA, local main, and the refreshed remote-tracking main. It exports regular input files from the reviewed Git object, not from the working directory.
- Provision the publisher's private XML only on the offline signer, outside the checkout and output. Verify the exact public-key SHA-256 from its authenticated delivery channel. No private key in Actions, GitHub, ProDesk, manifests, or release artifacts. No configured key means stop, not fallback to an unsigned release or a test key.
- The owner must confirm repository immutability is already enabled via authenticated GitHub admin-read evidence. Enabling it is a separate repository-wide policy decision, not part of this workflow. It may affect future releases of other assets. If it is absent or cannot be confirmed, stop. Inspect the Web Runner release served by `/releases/latest` and save the raw authenticated REST response as `previous-latest.json` before any changes.

## Offline package build

```powershell
Import-Module .\home-remote\managed\CafeManagedOfflineRelease.psm1
New-CafeManagedReleasePreparation -SourceDirectory . -OutputDirectory C:\Review\cafelauncher-release -ReviewedCommit $reviewedSha -ReleaseTag $runtimeTag -ReleaseTitle $runtimeTitle -SigningKeyPath X:\Offline\publisher-private.xml -PublicKeyPath C:\Verified\publisher-key.xml -PublisherKeySha256 $independentFingerprint -ApprovedForPreparation
```

For version `YYYY.MM.DD.N`, the exact runtime tag is `cafe-home-runtime-vYYYY.MM.DD.N` and the title is `Cafe Home Runtime YYYY.MM.DD.N`. The validated directory has:

- `runtime/`: only `cafe-home-runtime.zip`, `cafe-home-runtime.manifest.json`, and `cafe-home-runtime.manifest.sig`. The three bytesets must match the publication plan. The prepare command also proves the real updater's core accepts that runtime package.
- `bootstrap/`: a separately signed, exact allowlist bundle matched to the managed runtime's source pins. Deliver that through independently authenticated [local provisioning](BOOTSTRAP-PROVISION.md), **not** as runtime release assets. The raw installer/module and publisher fingerprint need their separate trusted channel; they cannot authenticate themselves.
- `publication-plan.json`: a local readout with reviewed commit, expected tag/title, file hashes/lengths, and bootstrap profile. Not a signature or evidence of GitHub publication. Keep the reviewed artifacts/readout together.

## Evidence and handoff

From an authenticated **online** owner session, inspect these fixed REST endpoints and save an evidence JSON for each gate. Check HTTP status explicitly. In particular, a 403, rate-limit, failed authentication, or other request error is not a 404 and does not prove absence. The checker is offline: it validates the content of operator-captured evidence, not its authenticity or freshness. Use only freshly observed GitHub results and do not edit an observed result to make a gate pass.

| Evidence field | Verify from GitHub |
| --- | --- |
| `schema`, `repository` | Set `schema` to integer `1`; the repository must be exactly `fabjoncela/Cs-script`. |
| `mainCommit` | `GET /repos/fabjoncela/Cs-script/git/ref/heads/main`: require HTTP 200 and `object.type=commit`; record the exact `object.sha`. |
| `immutabilityEnabled` | `GET /repos/fabjoncela/Cs-script/immutable-releases`: require HTTP 200 and JSON `enabled: true` from the authorized admin-read account. |
| `tagStatus`, `tagRef`, `tagCommit` | `GET /repos/fabjoncela/Cs-script/git/ref/tags/<exact tag>`: record HTTP status. On 200 record exact `ref` and resolved commit SHA; if `object.type=tag`, resolve through Git Tags API until the reviewed commit is reached. On a verified 404 set ref/commit to JSON null. |
| `releaseStatus`, `release` | `GET /repos/fabjoncela/Cs-script/releases/tags/<exact tag>`: record HTTP status and unmodified JSON response on 200, or null on verified 404. Use authenticated owner access that can see drafts. An owner can also verify the draft by release ID if the tag endpoint does not expose it; do not report no draft based on a limited account. |
| `latest` | `GET /repos/fabjoncela/Cs-script/releases/latest`: save the unmodified JSON response. It must still match the captured Web Runner Latest identity and the three original download asset IDs and sizes, plus digests if provided. |

```powershell
Test-CafeManagedReleasePublicationGate -Phase Fresh -PreparationDirectory C:\Review\cafelauncher-release -EvidencePath C:\Review\github-fresh.json -PreviousLatestPath C:\Review\previous-latest.json -PublicKeyPath C:\Verified\publisher-key.xml -ReviewedCommit $reviewedSha -PublisherKeySha256 $independentFingerprint
```

1. Run **Fresh** before any tag or release write. It requires both verified 404s and the unchanged Web Runner Latest. An existing tag, a partly created release, or any uncertain result stops this run. Do not force-push, use an upload overwrite option, edit unknown drafts, or recycle burned versions. Use one operator/approval at a time.
2. Only after authorization and Fresh passes, create one new tag on **exactly** the reviewed commit. Push that single new ref normally, never force; if the tag already exists or a remote operation is uncertain, stop and resolve ownership before any next operation. Verify the exact remote ref and peeled SHA. Create a draft with that existing tag, exact title, the three verified runtime uploads, and Latest explicitly off. With GitHub CLI, the documented guards are `gh release create <tag> <three explicit file paths> --repo fabjoncela/Cs-script --verify-tag --draft --latest=false --title <exact title> --notes <approved notes>`. Do not pass a wildcard or a bootstrap file.
3. Refresh all evidence and run **Draft**. It checks the existing exact tag SHA, draft/stable flags, title and all three GitHub upload SHA-256 digests/lengths. Keep it a draft if any field is absent/mismatched, anything else was attached, or main changed. If an upload failed before completing, do not clobber files or auto-resume from an unknown state.
4. After explicit approval, publish exactly that checked draft, never as Latest or prerelease. When using the Releases REST API, update the exact validated release ID and explicitly use JSON `{"draft":false,"prerelease":false,"make_latest":"false"}`. Refresh all evidence immediately and run **Published**, requiring the same tag SHA, `immutable: true`, stable non-draft release, matching uploaded bytes, and original Web Runner Latest. Also confirm the existing Web Runner latest download on its usual route. If a check fails, stop rollout and report it; do not delete/replace an immutable asset or silently mark a different release as Latest.

The GitHub immutability setting determines whether assets and tags lock after publication; a published immutable release can still be marked Latest later, so keep the separate Latest check. An automated publishing job can be considered after the pilot with approval gates and no exposure of the offline key. Neither this runbook nor release preparation enables the PC updater.

References: [Repository immutability REST settings](https://docs.github.com/en/rest/repos/repos#check-if-immutable-releases-are-enabled-for-a-repository), [REST releases and make_latest](https://docs.github.com/en/rest/releases/releases#update-a-release), [Git refs](https://docs.github.com/en/rest/git/refs#get-a-reference), [Git tag objects](https://docs.github.com/en/rest/git/tags#get-a-tag), [GitHub CLI release creation](https://cli.github.com/manual/gh_release_create), [What immutable releases lock](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases).

Local test: `powershell.exe -NoProfile -File ./home-remote/managed/Test-CafeManagedOfflineRelease.ps1`. It packages the actual local integrated source with an ephemeral key in scratch, then feeds the three gates simulated responses. It does not query/publish GitHub or modify the installed PC.

## Separate encrypted signer

Use detached preparation when the normal build PC should never hold the
private key. Run Release-Package.ps1 with PrepareDetached, SourceDirectory,
OutputDirectory and the independently pinned public XML. Add CoreOnly for
the Internet Cafe runtime. Build the matching resolver/Home bootstrap with
New-CafeManagedBootstrapBundle using PrepareDetached instead of
SigningKeyPath; use SharedEntry only for the core generation.

These folders are unsigned. Keep the archive and payload on the build PC.
Transfer only the manifest bytes to the owner-approved signing machine, and
compare their SHA-256 values against the independently reviewed list before
unlocking the key. Sign the exact bytes with OpenSSL SHA-256 RSA PKCS#1 v1.5
using the encrypted key, not a reserialized JSON document. Return only the
detached .sig files; never move or decrypt the private key on the build PC.
Place each signature beside its own manifest. Run the existing release and
bootstrap verifiers against the exact version, independently approved key
and expected inventory before considering artifact upload. A missing or wrong
signature remains a refusal; the runtime trust policy is unchanged.

Test-CafeDetachedRelease.ps1 exercises Home/core runtime and Home/shared
bootstrap preparations, unsigned refusal, acceptance after signing and
tamper refusal. It never installs or publishes anything.
