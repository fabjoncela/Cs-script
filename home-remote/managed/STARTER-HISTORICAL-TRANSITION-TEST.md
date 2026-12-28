# Historical Starter to new dormant seed regression

The historical local-only helper and modern GitHub Starter are distinct. The
old Settings removal transaction must first be explicitly confirmed locally.
It records the exact `Disabled locally.` tombstone, removes only verified
owned helper/state/module files, and preserves its historic signed evidence,
foreign files, ordinary Home Agent, pairing, and sign-in task. While any old
owned residue remains after interrupted removal, new preparation must be
refused. Retry only the same separately approved local removal. The preserved
exact tombstone with no owned residue permits choosing a **new** independent
consent; the old consent is never carried forward or sent to an old pairing.

`Test-CafeManagedStarterHistoricalTransition.ps1` is a disposable Windows test
joining those two existing private file transactions. It uses the current owner
SID, a synthetic pairing/controller, and a unique temp root; it does not use
the installed Cafe directory, the real historic consent or any real scoped
credential. Default mode exercises the file-policy seam with inert inputs;
optional exact mode requires independently reviewed archived `.23.3` version,
source, manifest/ZIP/proof coordinates, and independently pinned GitHub CLI
and trusted root. Exact mode verifies genuine proof and native inventory first,
then stages those exact bytes and reopens the protected dormant proof. Neither
mode executes the Starter, creates a scheduled task, enrolls or calls the relay.

Regression checks:

1. Reject new preparation while historical runtime exists, before Off, after
   Off without cleanup, or after an interrupted native deletion.
2. Complete the actual native file deletion in the fixture, repeat it without
   overwriting anything, preserve the exact Off tombstone and old evidence,
   and permit a new consent separately. Denying it leaves no new root.
3. Fresh explicit fixture consent creates only the protected dormant seed and
   exact retained inputs. Repeating preparation cannot replace it. There is
   no active enrollment, scoped credential, update journal or heartbeat.
4. Confirm ordinary task, pairing and Home Agent fixture bytes unchanged.

Run the ordinary Starter Windows CI fixtures as well. They cover all historical
deletion interruption points and native link/path/identity checks, exact
protected modern scope retirement acknowledgment and no scoped credential
deletion or archival on uncertain acknowledgement, retry, nonce/private Serve
policy, and optional create-only task registration. The exact dormant transition
does not substitute for the real paired UI, owner consent, private Serve scope
registration, nonce trial, protected receiver heartbeat and one owner-approved
phone Start Agent roundtrip. Those remain required before production promotion.
