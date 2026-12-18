# Managed Cafe Home runtime release package

This is the offline package producer and verifier, not an installer or a release publisher. It does not access the network, change a Windows install, or set up an automatic release. Keep the ordinary BAT and public Web Runner distribution unchanged.

## Build and verify before publishing

1. On an offline Windows signing machine, select the exact reviewed commit of **Cs-script**. Confirm the BAT version (`# CAFE_RELEASE=YYYY.MM.DD.N`) is new and that the managed launcher/agent have passed their Windows integration checks.
2. Supply the authorized owner's RSA private key as an external .NET XML file (`RSAKeyValue`, 2048-4096 bits). The separate public XML file must be the exact key pinned by the released updater. Keep the private file outside every checkout and release folder. Never put it in GitHub, GitHub Actions, logs, or attachments. Do not use ephemeral test keys for a real release.
3. The output directory must not exist. Build and verify with Windows PowerShell 5.1:

```powershell
powershell.exe -NoProfile -File .\home-remote\managed\Release-Package.ps1 `
  -SourceDirectory . -OutputDirectory C:\Staging\cafe-runtime-2026.12.18.4 `
  -SigningKeyPath X:\offline\cafe-owner-private.xml -PublicKeyPath C:\Signing\cafe-owner-public.xml

powershell.exe -NoProfile -File .\home-remote\managed\Release-Package.ps1 `
  -ReleaseDirectory C:\Staging\cafe-runtime-2026.12.18.4 `
  -PublicKeyPath C:\Signing\cafe-owner-public.xml -ExpectedTag cafe-home-runtime-v2026.12.18.4
```

4. Once publication is authorized, create a stable GitHub release for the **same commit**, with a tag of the form `cafe-home-runtime-vYYYY.MM.DD.N`. Attach exactly the three files below and publish without marking it as Latest (e.g. set `make_latest` to `false` when creating the release). Web Runner uses `/releases/latest/download`; verify it still points to the existing Web Runner assets. Never overwrite a published runtime tag or replace its assets. Use a new BAT version and tag for fixes.

## Artifact contract

- `cafe-home-runtime.zip`: exactly two root entries, `cafe.bat` and `HomeRemote.ps1`, with the checked-in bytes unmodified. The BAT has CRLF line endings and its existing embedded Home Remote SHA-256 pin must match the add-on. No test launcher, scripts directory, configuration, secret, or bootstrap executable belongs in this archive.
- `cafe-home-runtime.manifest.json`: UTF-8 without BOM. Contains `schema` integer `1`, `version` (from the BAT), `packageSha256` (lowercase SHA-256), `packageBytes` (integer), and `files` with `{name, sha256, bytes}` for each payload file. The verifier checks the exact entry names, lengths and hashes, signed version, and the BAT/add-on pin, without extracting or executing anything.
- `cafe-home-runtime.manifest.sig`: the binary detached RSA/SHA-256 PKCS#1 v1.5 signature over the exact manifest bytes; not Base64 or hexadecimal. Any text or line-ending conversion breaks the signature.

If GitHub or the network is unavailable, no package is produced by the updater discovery path and the signed running version should stay in place. The producer only handles a local, trusted checkout; it never fetches a launcher or an add-on from a branch tip. Local fixture tests verify the package producer; they do not establish production release readiness.

## Test locally

```powershell
powershell.exe -NoProfile -File .\home-remote\managed\Test-ReleasePackage.ps1
```

The test generates disposable fixture keys and checks round-trip verification, exact release contents, key/tag mismatches, signature and payload corruption, malformed or extra entries, and a BAT/add-on pin mismatch. It neither launches Cafe nor signs anything with an owner key.
