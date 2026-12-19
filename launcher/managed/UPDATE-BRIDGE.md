# Ordinary Cafe update handoff (review only)

The BAT now has the optional GitHub release integration and the one-use consent seam for an ordinary update. The production pin catalog is empty: the current build uses the original update prompt and skips setup, downloads and receipts. No rollout, trust enrollment, signed installer or production key is included.

1. The independently authenticated transition build must explicitly tell the user that **Yes** both updates Cafe and sets up one managed copy and a Desktop shortcut, then use the released updater's normal staged verification and replacement. On exact success only, call `Save-CafeManagedUpdateBridgeReceipt` with both **trusted caller observations** `ManagedSetupExplicitlyAccepted` and `VerifiedUpdateReplaced`, and the final installed BAT path, version and SHA-256. The caller must not set these observations for the old update-only Yes dialog, a failed replacement or an ordinary new launch. Only a BAT with both `# CAFE_UPDATE_MANAGED_PROMPT_V1` and `# CAFE_SHARED_MANAGED_V1` is eligible.
2. Pass the independently authenticated installer artifact SHA-256, exact approved Authenticode signer pin and runtime publisher public-key SHA-256 to both endpoints. The installer must be a separately signed, reviewed, non-elevated `CafeManagedSetup.exe` whose contents and pinned runtime publisher are bound by the approved artifact digest. Deliver it and the public key through the authenticated release channel. Do not obtain trust or pins from the local receipt, mutable BAT download, GitHub blob checksum, same unverified bundle, ProDesk, or a private key on the client.
3. Only after the approved BAT bytes replace the current copy, the opt-in handler compares the installed BAT against the expected CRLF-normalized SHA-256 and stages fixed, size-bounded assets from the exact versioned GitHub Releases path. It verifies all asset hashes before use; the bridge and tool remain held against replacement during import and invocation. On the approved portable launch following replacement (no additional network lookup), call `Invoke-CafeManagedUpdateBridge` with the exact same trusted inputs and the local approved installer/public-key paths. The receipt lives only in the intended user's `CafeLauncher/UpdateBridge` and binds the SID, exact launcher path/content/version and all approved pins. It expires in five minutes. It does not store executable arguments, a download location or a trust anchor. The receipt is removed under an exclusive lock before starting the independently verified installer; rejects and launch failures cannot replay a consumed receipt.
4. Continue portable startup whenever the bridge cannot proceed. Test runs, elevated/system sessions, paired or Home mode, existing Managed stores, and a running CS2 are excluded. `InstallerStarted` means Windows started the exact approved executable, not that managed setup succeeded; only the installer's verified transaction may publish managed routing or create Cafe.lnk. No receipt check creates a scheduled task, changes a certificate store or writes a desktop shortcut.

## Remaining rollout gates

Obtain the real Windows publisher signing route and independent runtime publisher pin; package the reviewed bootstrap and signed payload into the independently authenticated installer; configure the same approved release policy in the transition and target builds. The normal prompt is only replaced when the target BAT has the bridge marker, approved pins exist, and the current account is an eligible Internet Cafe account. The verified installer must own managed startup and use the tested signed core-update path; it must not update the portable BAT once managed. Run the disposable Windows profile through the actual prompt, install, second signed update, offline launch and rollback before publishing. Older copies that only give update consent must first reach that transition build; the legacy approval is not a shortcut-install approval.

Run `launcher/managed/Test-CafeManagedUpdateBridge.ps1` in Windows PowerShell 5.1 for fixture checks. The positive launch is mocked; the native negative check exercises `Get-AuthenticodeSignature` on inert unsigned bytes. No trust is enrolled and no real installer is launched.

`tools/Test-CafeManagedGitHubBridgeWiring.ps1` additionally checks the actual BAT call ordering, the inactive production policy, expected replacement bytes and pinned cache behavior. It uses inert fixture files and does not fetch or launch an installer.

## Native installer build

On Windows PowerShell 5.1, build the self-contained **Internet Cafe** setup with
`New-CafeManagedInstaller.ps1`, passing the signed runtime and shared-entry
directories, the independently approved package publisher pin and public key,
the exact release version, and a new output directory. The builder reuses the
closed-bundle checks and embeds only the verified files in an asInvoker
`CafeManagedSetup.exe`. The installed EXE uses the existing per-user setup
transaction and rejects caller-supplied arguments. It does not enroll a Home
Agent, change pairing, start a task, or use the network. It respects Windows
PowerShell policy; a blocked install does not disable that policy.

Build output is **unsigned**, not suitable for the Update prompt. Sign the EXE
through the approved publisher; calculate its approved SHA-256 after signing.
Do not add the build output or disposable keys to the release pin catalog.
The legacy updater trust route is unchanged. The GitHub
attestation preview is not a Windows publisher signature on this EXE.

`Test-CafeManagedInstallerBuild.ps1` compiles with Windows' .NET Framework toolchain,
checks the closed resource list, exercises invalid argument handling, and rejects
a mismatched package publisher pin. A signed executable run from the real update
consent flow is a distinct release test.

## GitHub-attested option

An approved transition can use `Scheme='GitHubAttestation'` instead of the
legacy Authenticode installer route. This replaces only the check on
`CafeManagedSetup.exe`; the CLI verifier itself is the exact independently
pinned **Windows-signed GitHub CLI**. This mode never falls back to running the
installer without proof. It needs no GitHub account or Python on the PC.

- Keep version-specific `Installer`, `Publisher`, `Bridge`, and `Verifier` pins;
  in this mode `Verifier` is the SHA-256 of
  `CafeManagedInstallerAttestation.psm1` and `Signer` binds the exact
  `setup-policy.json`. Add `Gh`, `Root`, and `Proof` pins for the independently
  approved `gh.exe`, `trusted-root.jsonl`, and `setup-proof.jsonl` bytes.
  Receipt schema 2 binds the approval to the specific verification mode as
  well as the existing Windows user, launcher bytes, version, and release pins.
- The independently approved policy is a JSON object with string fields
  `version`, `repository`, `workflow`, `sourceRef`, `sourceSha`, `signerSha`,
  `installerSha`, `publisherSha`, `verifierSha`, `rootSha`, and `proofSha`.
  The three latter digests must match the corresponding BAT pins. The
  verifier requires `fabjoncela/Cs-script`,
  `.github/workflows/cafe-managed-setup-release.yml`, the exact
  `refs/tags/cafe-managed-setup-v<version>`, and approved signer and source
  commits. It checks GitHub's OIDC issuer, SLSA provenance, and rejects
  self-hosted runners. It uses local proof and trust root with no inherited
  GitHub credentials. The held files cannot be modified or deleted between
  verification and launch.
- The tag-only release-candidate workflow uses the `cafe-managed-setup`
  environment and independently approved `CAFE_CORE_PUBLISHER_SHA256`.
  Configure that environment with release-owner approval and protected tags
  before using it. Build from separately signed core and shared-entry assets
  on the exact release tags; the runtime private key stays offline. The
  workflow only retains a candidate and proof, never publishes or enrolls
  them. It does not accept the preview identity or its disposable key.
- Publish the reviewed candidate and checked sidecars only after independent
  release approval. The transition and updated **portable** BATs must have
  the same approved pins. The signed **managed** runtime stays free of those
  installer pins; otherwise the installer would embed its own digest.
  Do not infer approval from a legacy Yes, a candidate's own checksum, or an
  unsigned transition BAT delivered solely by the legacy updater. Older
  installations require an independently authenticated transition. Windows
  policies still apply and the installer does not become Windows-signed.

The public BAT ships without production policy pins. Before setting them,
verify a real production-tag proof and run a full consenting transition on
a disposable Windows account, including shortcut creation, offline fallback
and a second verified update. No signing certificate purchase is needed for
this route; trusted initial delivery and the separate runtime publisher key
are still required.
