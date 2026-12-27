# Desktop recovery order: disarmed policy review

Desired order is the current verified managed Cafe, then the exact last
known-working independently verified retained managed desktop, then only
an explicit offer of a separately verified portable emergency payload.
No silent old BAT execution. This prototype is pure synthetic decision logic:
it never reads files, launches, updates selection, requests consent, accesses
pairs/tasks or authorizes any action. Both output authority booleans are false.

Existing behavior:
- Core's candidate-update transaction retains the confirmed prior slot until
  the new candidate is confirmed and can reopen that held verified prior UI
  after a failed trial. This is not a general post-confirmation recovery path.
- Home's runtime selection records protected Active/Source/High/Pending.
  A failed unconfirmed boot trial retains Active, but after confirmation no
  separately protected previous healthy desktop identity exists in that state.
  A directory or historic public release is not an exact healthy proof.
- The desktop controller's error after a verified payload window exits does
  not establish pre-dispatch failure. Accepted update closure, user quit,
  unknown or already-dispatched side effects/jobs must never reopen through
  recovery. In particular do not treat a delayed ErrorRecord as a safe retry.
- Existing portable transition verification applies to the first-enrollment
  route; it is not a post-enrollment emergency portable authority. No
  independently admitted, same-mode portable emergency payload is evidenced.
  An old portable or redirect BAT, arbitrary local backup, or GitHub Latest
  version must not be substituted.

A future native producer would require independently verified held current
proof and protected selection, actual same owner/mode/pair and unchanged
route, no pending handoff/update, no CS2/job/locked desktop and no possible
side effects, a **known pre-dispatch** failure witness, protected last healthy
prior exact version/source/payload proof and separately verified compatibility
with the retained Home controller/Agent (or Core no-Agent scope). The prior
must be strictly older than current but no lower than policy minimum; high-water
must remain unchanged. Missing or malformed healthy history means repair,
except a positively established absence may allow a separately verified
emergency offer. A prior proof mismatch or unknown failure always stops.
Portable needs a dedicated independently verified emergency scope, same family,
minimum version and explicit proof it cannot change Home pairing/agent/startup.
A portable offer is not local approval. Actual authorization and consent,
independent native host admission and proof revalidation immediately before any
dispatch are required separately; no automatic fallback after a user action.

Run the typed, no-I/O synthetic policy fixture:
    powershell.exe -NoProfile -NonInteractive -File tools/Test-CafeDesktopRecoveryPolicyFixture.ps1

This does not implement or enable recovery; safe real producer, durable healthy
history and portable proof are still required.
