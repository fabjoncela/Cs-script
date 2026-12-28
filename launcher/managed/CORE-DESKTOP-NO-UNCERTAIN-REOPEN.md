# Core desktop uncertain-launch recovery (source review)

This review narrows the current GitHub Core entry's existing recovery route. It
does not enable a new fallback, change Home mode, launch a portable BAT, or alter
any published entry/setup proof. Previously enrolled entries hold exact reviewed
module bytes; a new runtime BAT alone cannot activate this source change.

- A held verified candidate whose launch cannot be confirmed leaves the previous
  confirmed selection and the attempted high-water unchanged. Once the native
  Process.Start call has been attempted, a failed/unknown result cannot reopen
  the previous window in the same operation. The user can open Cafe again when
  ready; the same failed candidate is not offered again at that floor.
- The existing verified pre-dispatch recovery remains: a current-slot open
  failure before a child exists can open the exact protected previous slot,
  but it commits selection only after that held prior child succeeds. No new
  candidate is staged while recovering the prior slot.
- A candidate can reopen the already held prior window only when the exact
  host callback reports a known pre-Start preparation failure after the current
  payload has been verified, and the existing idle check still succeeds.
  Missing, malformed, thrown, nonzero/unknown dispatch evidence cannot authorize
  a second window. The process-start boundary is deliberately conservative.
- Existing successful close and explicitly accepted update/manual-recheck
  semantics remain intact; the change does not claim a new independent window
  readiness receipt. Prior Core entries and historical hosted proofs retain
  their old behavior and are not repinned in this review.

Native focused fixture coverage: DPAPI protected selection, uncertain trial no
reopen, attempted floor retained, next explicit launch, pre-dispatch fallback,
failed previous child never overwrites selection, real native child lock failure
classified as dispatched, and background offer/consent unchanged. A new exact
verified Core entry and independent setup/maintenance qualification are still
required before deployment. The separate Home previous-healthy receipt and
portable emergency scope are not implemented here.