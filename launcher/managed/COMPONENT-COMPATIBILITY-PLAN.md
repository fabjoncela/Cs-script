# Component compatibility plan

Audit started at main 1779279e22535d45c63673c631f23ff1e0575f5f and includes the reviewed main advance to 3eade866ab59b7a196c36f450be2517b4e699702. See [context](../../context.md#maintainer-quick-index) for production evidence and [manual compatibility maintenance](HOME-MANUAL-DIAGNOSTIC-MAINTENANCE.md) for Dot's separately frozen Home .20 proof and rebind sequence. Keep that full-closure path for deliberate controller/binding changes.

## Why releases are coupled

| Boundary | Current coupling | Release consequence |
| --- | --- | --- |
| Cafe and Home Agent | The Home inventory is a closed pair of cafe.bat and HomeRemote.ps1. The producer and verifier bind the exact agent bytes to the launcher pin. Core has its own Cafe-only inventory and portable Cafe has its own release metadata. | A Cafe-only or Agent-only change still reissues the Home runtime archive if it ships to Managed Home. The unchanged sibling travels in that archive. Splitting it into executable slots would require a new reviewed package/selection protocol. |
| Home runtime and controller | The Home build produces an independently attested controller PE from the same tag even when only the runtime changes. At runtime the controller is already independent. For example, Home .18 ran on controller .17. Existing startup checks use fixed V1 markers and held release bytes. Background discovery checked only the trial marker, while the desktop route validated its own V1 entry later. | Use one eligibility check for the held Home pair before requesting tray yield and again before selection. A V1 runtime release needs no new controller image. |
| Controller and local enrollment | The boot binding, task, protected runtime selection, maintenance consent and some Starter/Center receipts authenticate exact controller and owner/pair identity. The native PE also embeds its startup and maintenance module closure. | Replacing the PE is a distinct trust transaction. Preserve exact digests, high-water state and prior bytes, and use the existing health-confirmed rebind and recovery path. |
| Home Starter | Starter has its own immutable release family and closed inventory for VerifiedHomeStarterHostV1. Its local enrollment, Off/revoke state, installed route and controller binding retain exact identities. Home currently services Starter maintenance through a separate branch of the idle cycle. | An ordinary receiver change can use its own reviewed build, independent trial and rollback if the installed controller already supports the Starter protocol. Legacy Starter requires its existing migration and owner authorization. |
| Control Center | The managed runtime workflow also builds a companion. Independent companion proof and exact digest-slot switching already exist. Bound Home controls have a closed action list and require the exact current owner, pair, controller and selected companion slot, as applicable to the receipt. First-enrollment and attended repair builds may intentionally require companion artifacts. | A standalone companion may switch independently. Restoring bound controls requires Dot's exact-slot binding and hosted acceptance. Retain all binding checks during a UI-only update. |

See the [runtime attestation reader](CafeManagedGitHubRuntimeAttestation.psm1), [Home controller](../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1), [Starter review](../../home-remote/managed/GITHUB-HOME-STARTER-UPDATE-REVIEW.md) and [Control Center boundaries](../control-center/README.md).

## Stable controller interface

Keep the native entry and its authenticated supervisor responsible for proof, route and ownership, idle and exclusive leases, bounded activation, health and recovery. Feature code belongs in the exact held runtime or separately verified optional component. Keep the current fixed native entry arguments, scoped local signals and in-process callbacks. Each named operation has the least authority its existing caller needs. A discovery signal carries no command, path or release selection. Pairing and local consent independently govern availability.

| Existing V1 contract | Required behavior |
| --- | --- |
| Home tray and trial | The agent declares CAFE_GITHUB_MANAGED_HOME_TRAY_V1 and CAFE_GITHUB_MANAGED_HOME_TRIAL_V1. It accepts the verified boot object through the fixed Agent entry. On a trial it completes a fresh authenticated no-dispatch poll. Confirmation still binds version, source, nonce, PID, time and owned route. |
| Home Desktop | The held cafe.bat digest and CRLF header with CAFE_MANAGED_LAUNCH_V1 and the existing PowerShell entry are required. The controller's existing dedicated STA and desktop lease own dispatch and managed Settings. |
| Optional Home tray features | Idle update, local pause and Settings handoff retain their individual V1 markers and existing gates. An absent optional marker disables its corresponding integration. |
| Starter receiver | VerifiedHomeStarterHostV1 retains its start-only semantics and uses its existing independent proof, exact receiver/task/receipt, local opt-in and trial. |
| Control Center | Keep the versioned local Home binding and fixed operations. Capabilities express supported actions after exact selected-slot/controller/pair validation. New UI can use the same actions without changing controller behavior. |

Release versions drive ordering within a family. Source and digests identify exact bytes and trust receipts. V1 defines the compatible operations. For a future breaking change, introduce a new explicitly reviewed contract, with a transition controller that supports the retained contract until rollback eligibility is established. Unknown capabilities grant no authority. Keep verification, pairing and idle gates ahead of selection and dispatch. No plugin loader, command broker, new service or backend endpoint is needed.

### Independent release evidence inventory (source review)

The existing [read-only release dashboard](../../tools/cafe_release_dashboard.py)
keeps the latest attempted Controller and standalone Control Center builds
separate from their last verified build metadata. A pending or failed new
Center candidate does not erase the preceding Center-family observation or
borrow proof from a Home runtime build. It reuses the existing exact workflow,
tag/source lineage, required fixture and candidate steps, attempt and artifact
checks for the historical candidate; older observations are bounded, and
expired artifacts remain explicitly expired. No matched artifact means Unknown.
This changes existing CLI and GitHub Actions Summary reporting only. Neither
candidate nor historical metadata is a compatibility matrix, proof-byte or
installed-device acceptance, or authority for an updater to select a release.
The existing [dashboard fixture](../../tools/test_cafe_release_dashboard.py)
checks the newest candidate, preserved previous build and Unknown on missing
or mismatched evidence. Package and runtime compatibility gates remain separate.

## Integration checkpoints

1. This review adds the Home runtime V1 gate to idle discovery, sign-in candidate selection and local rollback-trial arming. It reuses the existing checks on held payloads. An incompatible candidate leaves the active selection and high-water mark intact. Existing boot and fallback continue to support their historical rules.
2. For a Home feature build, dispatch the existing review workflow on the reviewed main Home tag with **home_runtime_only=true** and **publish_home=false**. The verified Home artifact and protected exact-promotion route are the same. The default build still supplies the controller and companion for Dot's enrollment and maintenance work. Keep current routine routing until the runtime-only path has a successful exact-artifact pilot.
3. In a disposable standard-user Windows account, freeze the installed controller, selected Center and Starter versions. Stage an exact attested Home candidate that adds one visible Cafe or Agent feature and keeps the V1 endpoints. Check that the candidate actually ran and that the controller digest, task and pairing survived unchanged. Exercise the official shortcut, tray and read-only Settings. Verify rejection before selection on bad proof or incompatible endpoints. Use existing approved fixtures for failed trial and retained runtime recovery. Record confirmation and rollback separately.
4. Exercise a standalone Center switch and rollback on the same test account. Check bound startup/update controls only after Dot's exact-slot integration has passed. Exercise supported old/new native Starter receiver combinations using its independent verified lifecycle, including failure and retained receiver. Keep legacy migration and Off/Remove on their separate local-consent routes.
5. Verify portable normal startup and authenticated redirect to both enrolled modes, Core setup/update with no Home enrollment, and the existing Web Runner compatibility check. Use the existing protected exact promotion only after review and the required pilot evidence. Keep the previous verified artifacts available.

The review fixture drives the existing sign-in transaction with real held V1 payloads and protected selection. It simulates proof and the paired service, exercises failed trial and fallback, rejects proof/digest/mode/lease mismatches before selection, and evaluates a changed Cafe payload with the same controller binding. That evidence does not replace a build-only GitHub proof or a packaged disposable Windows trial.
