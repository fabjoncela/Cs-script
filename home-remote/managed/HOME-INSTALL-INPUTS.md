# Review the exact signed Managed Home migration inputs

This offline command verifies a candidate **controller, Home runtime and Home bootstrap together** before anyone carries those bytes to a Windows installation. It does not read or write an installed Cafe profile, open pairing, launch or install anything, inspect a scheduled task, or invoke GitHub. Use the checked-out verifier source only after separately authenticating the reviewed checkout. It is not a replacement for the Settings opener or the production controller.

Supply three independent manifest hashes from the approved release record, not hashes obtained only from the untrusted artifact download. The public-only XML must match the existing pinned publisher. The controller and runtime versions are explicit and can differ.

~~~powershell
Import-Module .\home-remote\managed\CafeManagedHomeInstallPreflight.psm1
Test-CafeManagedHomeInstallInputs -ControllerDirectory $entry -RuntimeDirectory $runtime -BootstrapDirectory $bootstrap -IndependentlyVerifiedPublicXml $publicXml -ControllerVersion $controllerVersion -RuntimeVersion $runtimeVersion -IndependentControllerManifestSha256 $controllerManifestPin -IndependentRuntimeManifestSha256 $runtimeManifestPin -IndependentBootstrapManifestSha256 $bootstrapManifestPin
~~~

Expected input directories:

- Controller: exact four Settings files, including the detached manifest signature and exact signed x64 PE.
- Runtime: exact signed Home manifest, signature and ZIP with the matching launcher and Home Agent. An Internet Cafe package is not a Home runtime.
- Bootstrap: exact signed Home base or open-cafe profile with its own verified closed file set. The independent signed shared-entry profile is not a replacement. The verifier checks the signed runtime's actual module pins against this bootstrap and requires maintenance stop acknowledgment and the owner-wide worker-lock capability in the agent. An older package without the lock is not eligible even if all its signatures are valid.

**ArtifactsVerifiedNotInstalled** means only artifact integrity, exact independent review pins and mutual compatibility passed. It does not authenticate the receiving local consent, prove the EXE implements the reviewed production route, return runnable/post-verification file leases, or authorize activation. The trusted controller must reverify after provisioning and enforce the independent route approval, durable witness, exact previous-worker exit and fresh same-owner sign-in evidence from the Home transaction. Nothing here supplies those callbacks or substitutes a stale heartbeat. Do not install an inert controller from the fixture.

Run the command below. It builds a disposable inert x64 PE but never launches it, packages the actual integrated launcher/agent and bootstrap sources, uses in-memory ephemeral signing, and rejects unsigned, altered, independently unapproved, and individually signed but incompatible tuples.

~~~powershell
powershell.exe -NoProfile -NonInteractive -File home-remote/managed/Test-CafeManagedHomeInstallPreflight.ps1
~~~


The separate Get-CafeManagedInstalledControllerEvidence reader checks the exact installed controller against the independently approved version, manifest digest, and pinned publisher for the current non-elevated owner. It rejects a substituted publisher, manifest, or executable. VerifiedInstalledBytes is point-in-time evidence only; it neither activates updates nor replaces the signed route and live owner/worker proofs.

### Clean first installation

The trusted local entry Install-CafeManagedHomeBaseline.ps1 defaults to verification, reads fixed controller/runtime/bootstrap subdirectories, and accepts manifest pins only from outside the downloaded package. Stage mode also calls Initialize-CafeManagedHomeBaseline and requires explicit consent, Home Mode and the three independently approved versioned inputs. It only creates a previously absent Managed directory for the current interactive user. It never starts the agent, registers a task, or changes pairing. The separate FirstLaunch option re-verifies the same inputs, requires eligible Home pairing and a retired legacy sign-in task, then starts at most one candidate in maintenance mode under the native session and worker gates. It still does not enroll updates. The production build remains gated on implementing and proving the final enrollment transaction.

The clean baseline builder prepares a new, inert store from the independently approved controller, runtime and bootstrap. It rechecks the staged bytes and refuses to replace an existing destination. It does not need a legacy BAT, pairing, launcher shutdown, or route snapshot. It deliberately leaves no active version or enrollment marker.

Before a clean install can enable auto-update, select and start the verified baseline through a trusted local installer, use the normal owner-only pairing flow, confirm the exact agent checks in, and only then enroll the signed-in user in automatic updates. A failed installation must not touch an existing Cafe store or pair. Test the first enrollment and then a real upgrade and rollback between two supported releases; the clean path avoids migrating a live old agent but does not remove update verification.

The private first-launch coordinator selects that exact verified release under the Windows activity lock, requires an exact check-in, and rejects a duplicate or ambiguous attempt. The coordinator revalidates the independently approved installed controller and signed bootstrap before launch and again before confirmation. An invalid check-in or substituted controller asks only the tracked candidate to exit and leaves the unconfirmed store for review. Successful check-in records a create-only, current-user DPAPI receipt bound to the exact install and process. Recheck it against a fresh maintenance poll before enrollment. The receipt alone grants no task or activation permission. The offline test uses real signed release bytes and simulated check-ins, not the paired Windows agent.

Get-CafeManagedHomeCleanEnrollmentEvidence is a read-only last check: it compares the independently approved installed version, local receipt, and exact live maintenance agent, and refuses a pending unpair. FreshExactMaintenanceCheckIn is evidence, not approval. Task creation and the enrollment marker still require a separate consented, recoverable transaction.
