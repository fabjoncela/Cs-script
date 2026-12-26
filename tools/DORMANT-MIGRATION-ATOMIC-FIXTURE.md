# Disarmed synthetic atomic migration integration fixture

This disposable test integrates the synthetic six-item planning and CurrentUser
DPAPI serialization fixtures. It has no production imports or entry point, no
real paths/receipts/controller/owner proof, no consent or native admission, and
no tasks, registration, activation or networking. The only files it writes are
fabricated fixture bytes in a uniquely named verified temp directory.

The protected journal and distinct protected marker are persisted first. The
expected marker ciphertext digest is separately held in the test driver. Before
every step the fixture reopens the two protected envelopes, verifies the marker
digest and journal binding, reconstructs the closed six-item plan and observes
all six exact digests. One synthetic target is replaced from a flushed private
same-directory file using Windows File.Replace, then read back. Only a forward
known prefix or reverse restoration can proceed. Unknown state returns no
additional writes; there is no automatic retry or speculative repair.

Fixtures cover missing journal/marker before any writes, interruption immediately
before and after each forward and reverse replacement, reconstruction without an
in-memory progress cursor, restoration of all exact old bytes, resume of known
forward bytes, actual damaged persisted envelopes, wrong pair/anchor, unknown
bytes and non-prefix state, actual sharing-conflict failure and no forced close.
The protected journal/marker stay unchanged during success and refusal.
Scratch root and temporary files are exclusively created, with ownership recorded only after successful creation. Existing-root and temporary-leaf collision sentinels remain untouched. Cleanup validates closed owned regular inventory and exact known bytes before deleting individual leaves, never recursively; a foreign entry or unknown bytes preserve the directory for review.

These are simulated interruption boundaries, not a real process kill or physical
power-loss/disk-durability test. The separate anchor is in memory, not a genuine
crash-durable independently protected native anchor; same-account replay of all
protected artifacts is not prevented here. The distinct marker is synthetic;
the separate original old-reader fixture tests exact old .26.6 controller
refusal of a distinct future marker and an incompatible six-item journal.

Real implementation remains disarmed: preserve the current empty-only
controller-replacement guard until the independently admitted native route can
hold exact old/new controller proof, existing paired owner and route, both
authenticated old dormant receipts and genuine migration-only consent, durable
anchor and transaction bytes, all activity fences, atomic recovery, exact old
reader refusal and actual retained Agent plus dormant health. Unknown/active/
scoped/Off state must stop. Do not enroll, start or modify Starter automatically.

Native Windows PowerShell 5.1:
    powershell.exe -NoProfile -NonInteractive -File tools/Test-CafeDormantMigrationAtomicFixture.ps1
