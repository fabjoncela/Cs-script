# Trusted Cafe bootstrap provisioning

The stable bootstrap and launcher release are deliberately separate. The signed runtime ZIP still contains exactly `cafe.bat` and `HomeRemote.ps1`. It never authenticates, installs, or replaces its own bootstrap or publisher key. Do not fetch a PowerShell installer from raw `main` or use a key/fingerprint sent by the ProDesk or found in the same download.

## Bootstrap delivery and trust

1. Get the **installer module itself** via a separately authenticated bootstrap. Preferred production option: an independently distributed, trusted Authenticode-signed Windows installer that embeds this reviewed module. For a one-PC pilot the owner can instead use a locally reviewed, independently authenticated checkout: verify the expected commit/module SHA-256 against an authenticated separate channel or a trusted signature before loading it. A hash in the same untrusted download is not independent.
2. The owner generates/keeps the RSA private XML offline. Use the same established release publisher key for this bootstrap and runtime reviews; the accepted public XML is the plain .NET `RSAKeyValue` format with exponent 65537 and 2048/3072/4096 bits. Compare the exact public file SHA-256 against the fingerprint received through the authenticated channel. Put only those public bytes at `%LOCALAPPDATA%\CafeLauncher\Managed\publisher-key.xml` using the trusted setup; the bootstrap installer requires this pre-provisioned external trust anchor and does not create or replace it. The public pin is not a password. Never copy, upload, or send the private key.
3. Review the Windows store ACL and ownership before using the installer. The bootstrap assumes that pre-provisioned per-user store is not writable by other accounts. It does not try to secure a PC against its administrator/the same owner replacing their own trust anchor or code.

## Build, validate, then provision

Load `CafeManagedBootstrapProvision.psm1` only from the trusted setup source, not the returned package. The release owner signs offline from the same reviewed checkout as the bootstrap-compatible runtime. The owner-controlled `-PublicKeyPath` is outside the distribution.

```powershell
Import-Module .\home-remote\managed\CafeManagedBootstrapProvision.psm1
New-CafeManagedBootstrapBundle -SourceDirectory . -OutputDirectory C:\Staging\bootstrap-review -SigningKeyPath X:\Offline\publisher-private.xml -PublicKeyPath C:\Verified\publisher-key.xml
Test-CafeManagedBootstrapBundle -BundleDirectory C:\Staging\bootstrap-review -PublicKeyPath C:\Verified\publisher-key.xml -PublisherKeySha256 $independentFingerprint
```

For an authorized first-time pilot, the already authenticated verifier can run `Install-CafeManagedBootstrap -BundleDirectory <folder> -PublisherKeySha256 <independent hash>` in the owner's normal, non-elevated session. It is confirmation-gated and accepts no alternate destination; it verifies then copies only in-memory verified bytes into a fresh staging directory beside the fixed `bootstrap` directory, verifies again and publishes with a non-overwriting rename. An identical installed bundle is idempotent. A different, partially present, redirected, or damaged bootstrap is an error, not permission to overwrite or delete it. Key rotation/bootstrap replacement are separate owner-reviewed recovery operations; the managed runtime updater cannot perform them. Importing this module does not do any setup; provisioning does not start an agent, change pairing/settings or install a shortcut/task.

## Exact format

The bundle contains only `cafe-bootstrap.manifest.json`, `cafe-bootstrap.manifest.sig`, and the known root files for one signed profile. `base` contains the seven Core, Desktop, GitHub, Migration, Setup, Supervisor and WindowsLifecycle modules plus `Start-CafeManagedDesktop.ps1`. `open-cafe` adds only `CafeManagedOpenCafeHandoff.psm1` and `Start-CafeManagedOpenCafeHandoff.ps1` together, with both explicit runtime pins. No runtime BAT, runner, keys, link, subfolder, or arbitrary file is shipped.

The signed manifest uses UTF-8 JSON schema 1 with `profile`, `publisherKeySha256` and exact `{name,sha256,bytes}` file records. The detached signature is raw RSA/SHA-256 PKCS#1 v1.5. Payload files are canonical UTF-8 without BOM and LF line endings so their exact bytes match the pinned runtime digest, independent of the Windows checkout line endings. The producer checks the BAT and agent's shared Core/Migration pin declarations, every recognized optional pin and both managed compatibility markers. The verifier bounds file count and byte sizes, checks manifest signature before parsing, and rejects reparse points/junctions, linked ancestors, hardlinks, aliases, duplicate declarations, and unsigned contents.

## Test and limits

Run `powershell.exe -NoProfile -File ./home-remote/managed/Test-CafeManagedBootstrapProvision.ps1`. It uses disposable RSA keys and installs only into disposable scratch directories. A normal fixture run checks pin drift, half a profile, signed malformed metadata, payload corruption, wrong trust anchor, hardlinks/junctions, successful install, and refusing another verified package over the first one. It does not execute downloaded modules, release anything, or touch the actual per-user Cafe store.

This does not expose a Settings installer or authorize enabling managed mode. Local route/legacy hand-off and independently verified runtime installation still need their own acceptance test. Keep the bootstrap/runtime compatibility check in release CI when changing any pinned module.

## Shared entry generations

Use the same offline signing and independently trusted publisher fingerprint with `New-CafeManagedBootstrapBundle -SharedEntry`. This closed profile contains only the Core verifier and shared BAT resolver; their hashes must match both checked-in pins. `Install-CafeSharedEntryGeneration` adds the exact bytes to the per-user `Managed\shared-bootstrap` store using their content hashes as filenames. Existing generations are not overwritten; the resolver is published after its verified dependency. This is not enrollment and does not create a launch marker, download new code, select a release, schedule a check, or reconfigure Home pairing. No production signing key or paired installation is exercised by the disposable Windows fixtures.
