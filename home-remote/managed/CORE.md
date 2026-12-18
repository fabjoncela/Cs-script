# Managed Cafe Windows core

This Windows PowerShell 5.1 module verifies and stages an already-downloaded release. It does not discover releases, launch a BAT, change pairing, register tasks, or restart anything.

## Provisioning and trust

The caller supplies an existing local per-user store (on a fixed drive); it must contain a publisher-key.xml provisioned through a trusted installation step. A release cannot enroll or replace its own key. Use ordinary RSA public-only XML with a 2048-, 3072-, or 4096-bit modulus and exponent 65537. Keep the corresponding private key out of this store and off client PCs. Do not pass a store writable by other Windows users. Junctions/symlinks in store or payload paths are rejected. The scheme does not defend against the Windows owner or an administrator replacing their own trusted key, updater, or state.

The release contains a strict UTF-8 JSON manifest, the raw detached RSA/SHA-256 PKCS#1 signature of those exact bytes, and a matching ZIP. Manifest schema 1 declares the release version, ZIP byte count and lowercase SHA-256, plus records for exactly cafe.bat and HomeRemote.ps1. The ZIP has only those two case-sensitive root entries (no folders, links, or other files). The BAT header version and its pinned add-on hash must match the package, and the BAT retains its CRLF line endings. The release keeps its signed manifest and signature alongside the two payloads. A staging attempt never replaces an existing release directory.

## Calling the core

| Call | Meaning |
| --- | --- |
| Stage-CafeManagedRelease -Root ... -ManifestPath ... -SignaturePath ... -PackagePath ... | Staged or AlreadyStaged contain the verified pair paths. InvalidRelease or UntrustedPublisher leave the pointer untouched. VersionConflict refuses a second package for the same version. |
| Get-CafeManagedCurrent -Root ... | Active returns the verified paths, Version, Confirmed, and HighWaterVersion. NoCurrent means the existing root has no pointer. InvalidCurrent never returns paths. |
| Switch-CafeManagedRelease -Root ... -Version ... -IdleCheck {...} | Activates a newer verified pair as unconfirmed. DeferredBusy leaves the selected version unchanged. PendingHealth prevents switching past an unconfirmed release. |
| Confirm-CafeManagedRelease -Root ... -Version ... | Call only after the expected agent has started and checked in. A stale callback cannot confirm the wrong version. |
| Rollback-CafeManagedRelease -Root ... -IdleCheck {...} | Explicitly restores only the previous confirmed, still verified local release. It does not erase pairings, change permissions, or permit another automatic attempt of the rejected version. Automated callbacks should supply -ExpectedCurrentVersion so a stale callback cannot roll back a different release. |

The first activation has no rollback target unless a baseline release was first installed and confirmed. Migration from a portable install should validate the baseline version separately and retain that portable path until the managed release is healthy. Compare remote versions against HighWaterVersion, not merely the current version, before downloading. A permanently failed first activation needs an explicit local recovery procedure; the core does not guess a replacement.

Switch, confirm, rollback, and staging promotion serialize through an exclusive file handle scoped to the store. Read-only status opens a complete pointer snapshot; the writer atomically moves or replaces the file and retains older version directories. A caller must hold its own no-new-jobs gate through the final IdleCheck, pointer switch, and restart boundary. The callback must return exactly Boolean true to permit switching and should inspect fresh process/job state. The core cannot prevent an independent program from starting CS2; the runtime owns that policy. A Busy or DeferredBusy result is not permission to stop someone else's process.

## Verification

Run home-remote/managed/Test-CafeManagedCore.ps1 in Windows PowerShell 5.1. It generates a temporary RSA key and synthetic signed release files, then checks invalid signatures, package tampering, archive layout, conflicting versions, process lock exclusion, idle rules, explicit confirmation, and rollback. It does not touch existing installed files or contact GitHub.
