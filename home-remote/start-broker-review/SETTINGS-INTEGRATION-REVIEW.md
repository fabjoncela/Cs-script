# Home Starter Settings bridge (feature branch only)

The compatible Configure branch now includes a fixed, fail-closed local
bridge. It does **not** change the currently published launcher package pin,
install a Starter, send a real request, or start a task/process on the PC.
The legacy button is shown only if the installed pinned closure and signed
policy verify, or if that closure can safely turn an existing Starter record
off. No approved artifacts means no enrollment offer.

Trusted Setup must provision the exact canonical UTF-8/LF paths in
`Get-HomeStarterSettingsClosurePins` under
`%LOCALAPPDATA%\CafeLauncher\HomeRemote\StartBroker\Settings`.
The closure is two fixed subdirectories `broker` and `managed`; the
Configure opener holds all ten independently pinned files before import and
keeps the leases through the action. The already-pinned Home package is a
separate release prerequisite. The feature cannot load a downloaded module
or take a verifier/publisher pin from Device.json or the browser.

The same independently approved Starter publisher must supply detached
`starter-settings.json` and `starter-settings.sig` beside the exact signed
Starter capability. The closed Settings policy uses schema 1, scope
`CafeHomeStarterSettings`, `ownerSid`, `pairTag`, canonical `origin`,
`version`, `agentSha256`, and `starterSha256`. Verify that origin is truly
private Serve and that this is the authorized owner's exact pairing before
approval; the suffix is not sufficient. Setup must keep `UsedRequests`
provisioned without replacing its receipts, stage the exact compatible agent,
and not enroll after a managed Home switch in this legacy-only design.

The live bridge verifies current non-elevated unlocked native owner/logon,
the exact signed policy, identity of the approved agent and Starter,
unchanged Device.json and its private origin, and fresh local Yes before
opening the DPAPI full token directly as SecureString. It holds the read-only
pair, Starter and agent handles across enrollment and protected consent
publication. Local Off commits first even when the signed network context
is stale; optional scoped revoke only follows verified private transport
and the exact still-current pairing. The Starter final local launch and
Settings use the same `starter-settings.lock`; a competing Off wins before
any new process creation, but cannot undo a process already created.

### Artifact and approval order

1. Freeze reviewed Settings and lifecycle module closures first. Their
   canonical digests are checked by the compatible HomeRemote source.
   Finalize and hash that compatible HomeRemote package next; the existing
   Cafe .15 package pin is deliberately unchanged.
2. Build the native Starter with that exact agent digest, independently
   approved publisher fingerprint, fixed Starter version, and the updated
   embedded entry with the Off fence. The publisher independently approves
   its **final** PE bytes with `starter-capability.json` and
   `starter-capability.sig`. The pinned public-only key is
   `starter-publisher.xml`. Do not substitute an unsigned fixture PE.
3. For the receiving ordinary Windows account, verify the user's SID and
   the SHA-256 of its still-current paired `Device.json` locally. Verify its
   exact private ProDesk Serve authority, with Funnel off. The same trusted
   publisher then approves the small owner-specific
   `starter-settings.json`/`starter-settings.sig` binding those three
   facts and the exact final Starter and HomeRemote package digests/version.
   No full bearer or DPAPI data belongs in signed manifests. A change of
   pairing, origin, owner or package needs a separately trusted new approval.
4. An independently authenticated installer can provision the signed
   Starter, both public approval pairs, exact both module closures, verified
   Home package and fixed `UsedRequests` directory, preserving any existing
   receipts or old state. A live pilot additionally needs the matching
   private backend endpoints. The existing legacy tray must load protected
   consent on a normal verified start before it can offer an armed Quit.
   No part of this branch launches the Starter, registers startup, or
   distributes the compatible package.

There is no circular digest: Settings module bytes contain neither the
final HomeRemote hash nor the final Starter hash. HomeRemote pins the module
closure, the Starter embeds HomeRemote's digest, and the detached native
capability and receiving-PC Settings approval are signed last. The signed
Settings policy is data, not a file whose digest is embedded in either
executable. The distribution pin for HomeRemote is separate.

The previously shipped `Home PC Remote Control` button is **not** a signed Starter
controller. `cafe.bat`'s `Open-CafeHomeRemoteSettings` verifies one
`HomeRemote.ps1` digest and invokes only its existing Configure/Disable
bootstrap. Configure currently reaches the legacy GUI; it does not verify a
separately signed Starter EXE and complete controller module closure.
`Read-HomeConfig` also unwraps the full paired bearer as a plaintext
`Token` string, so it cannot be reused as the Starter secret provider.
Do not import an unverified module from Downloads or AppData to add the button.

`Invoke-CafeHomeStarterSettingsChoice` supplies the tested order of
operations; the pinned native bridge supplies all nine callbacks.
They must not be supplied by a browser, remote payload, arbitrary command,
or mutable BAT.

1. **Enable:** Verify the signed Starter capability and exact agent build,
   current Home mode, ordinary interactive owner/logon, unopened pending
   unpair state, a fresh empty Starter lifecycle, and independently approved
   private Serve authority. Present a local explicit Yes/No prompt (default
   No). After Yes, acquire a verified local gate, recheck the same pairing/
   origin/build, and open only the matching existing DPAPI full secret into
   a temporary `SecureString`. Recheck before the enrollment POST, then
   hand just the returned scoped bearer to #185's
   `Initialize-CafeHomeStarterLocalOptIn` after rechecking again. Dispose both
   credentials. Current records pin the full `Device.json` SHA; a normal
   launcher-path/permission edit can therefore invalidate them. Fail closed on
   drift until the immutable pairing identity and safe cleanup/re-enrollment
   contract are deliberately reviewed, rather than silently repinning.
2. **Disable:** After an explicit local choice, set the exact durable
   `StarterOff` barrier via #185 even if network or Starter trust is now
   unavailable. Only then may the controller open the still-current
   DPAPI-bound scoped token and try its one revocation request; the full
   secret is never needed. An unknown response leaves the capability off
   locally. The trusted start gate must observe Off before any new local
   launch. It can prevent future claims, not undo a start already committed.
3. **Start separately:** `RecordsPreparedNotStarted` is not running or
   enabled on a live machine. An authenticated installer/controller would
   need to provision the exact signed native Starter and pinned dependency
   closure, independently approved trust inputs, isolated local runtime
   and the shared gate. Only then may it launch the already verified,
   fixed persistent host in the same ordinary interactive logon, with no
   remote arguments, no elevation and no scheduled repeat. The host owns its
   loop. This sequence does not assume, create, repair, or start a task;
   optional future logon startup is a separate local consent decision.

Do not save credentials or turn on a host after unknown enrollment,
partially written records, pairing state drift, or lost owner consent.
The published package and owner-approved trust/provisioning are not part of
this review; it is not a claim that the current PC can enable the feature.

Run `Test-CafeHomeStarterSettingsSequence.ps1` in Windows PowerShell 5.1.
It parses the actual BAT/Configure entry and legacy pairing accessor
without evaluating them, then tests the sequence with fixtures. It asserts
the local consent, pre/post network fence, credential disposal, and Off
ordering. No actual Home Settings dialog, signed Windows install, listener
launch, task or backend was exercised. Reassess the fixture when authenticated
Settings is intentionally added.

`Test-CafeHomeStarterSettingsNative.ps1` extracts the real Configure-side
opener, creates the exact closed layout in a disposable directory, proves
dependency write protection and tamper refusal, and verifies an inert
detached signed Settings policy, actual DPAPI credential conversion and the
common local Off fence. No installed Windows Settings dialog or active
Starter process, scheduler action, paired device, or backend is exercised.

### Remove Home Starter (review source; not released)

The independently reviewed **Open-CafeHomeStarterPilotSettings.ps1** host
now supports `-Choice Show` (default) to open its private Windows Settings
dialog with **Remove Home Starter** beside the phone Start Agent switch.
`-Choice Remove` enters the same local, default-No confirmation path. As
before, the provisioner must independently authenticate the exact host and
installed closure; `-IndependentlyReviewed` is not itself an authenticity
proof. The previously signed pilot HomeRemote, its pinned dependency bytes,
production BAT, normal agent and existing sign-in task are unchanged. The
older embedded Configure screen is not patched in place.

Removal checks the signed Settings owner, exact agent and current pairing
before offering consent, then calls the existing Disable Settings action
(the existing Off prompt remains default-No). Off is durable before the
scoped revocation attempt. It remains durable even if revocation is offline
or ambiguous. Under the common Settings fence, the removal path rechecks
the signed policy and native owner/logon, holds the existing pair and Off
record open read-only against modification, and tries the existing loop
and lifecycle locks. No process is killed and no task or shortcut is
registered, updated or removed. A live reader of a Starter file may defer
cleanup. Quit the tray normally only if necessary and retry after the
helper has exited; ordinary Start agent continues to work.

Fixed cleanup allowlist under `%LOCALAPPDATA%\CafeLauncher\HomeRemote\StartBroker`:

- `CafeHomeStartBroker.exe` (its exact signed Settings digest);
- `starter-consent.bin`, `starter-scoped.json`, `starter-lifecycle.bin`;
- the five digest-pinned files under `AgentLifecycle\broker` and
  `AgentLifecycle\managed`;
- only digest-named `UsedRequests\<64 lower-case hex>.used` receipts with
  the known consumed body (including an empty receipt after interruption).

No recursive removal. All existing candidates are validated before deletion,
and the native operation compares exact file bytes and deletes by the guarded
file handle, rejecting hard links, redirected paths, locked or changed files.
A retry skips an already-absent file and reports an incomplete operation
rather than inventing success if a file remains. Unknown files and directories
are retained. The old Settings closure, publisher and signed capability and
Settings proofs, `StarterOff`, the three fences, and the external provision
receipt remain as inert verification/retry evidence. This intentionally
prevents automatic re-enrollment and does not delete any HomeRemote agent
package (including the pilot package the sign-in task might use) or
`Device.json`. The same-login pilot creates no Starter-owned startup entry,
so none is removed. A separate trusted setup/re-enrollment review would be
required to enable again. A failed scoped revocation may leave a stale server
enrollment; the local helper is nevertheless disabled and cannot start the
agent, and the UI reports the uncertainty.

`Test-CafeHomeStarterRemoval.ps1` extracts the actual fixed file-cleanup
and native delete functions into generated temporary profiles. It injects
an interruption after every successful deletion, retries to convergence and
checks a second repeat is a no-op, with unchanged Cafe, pairing, agent and
task sentinels. It also tests missing Off, modified executable, busy file,
hard-linked candidate, junction ledger, and foreign-file preservation. It calls the unchanged pilot
agent lifecycle opener after removal and requires its normal no-Starter
startup status (`Absent`).
The existing disposable Windows workflow includes it; no installed pilot
or live endpoint is part of that fixture. A real native run and manual
ordinary Cafe/agent-start verification are required before release.

For non-Windows development only, run the same fixture with
`-PortableSequenceOnly` in PowerShell Core. This executes the actual file
inventory and removal sequence against disposable files with an inert
byte-comparison adapter, and compiles but does not invoke the native Windows
API. It does not certify Windows handle identity, sharing or reparse safety.
