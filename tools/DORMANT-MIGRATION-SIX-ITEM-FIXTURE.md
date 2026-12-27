# Synthetic six-item migration transaction planning fixture

This is not an installer, migration companion, controller resource, production
entry point or receipt parser. It never reads a real Home installation, has no
authority/consent, and cannot run a migration. The six inert labels model only
the proposed controller image, Boot, sign-in recovery, selected Home slot,
dormant pending and accepted receipts. All bytes are fabricated test strings.

The planning prototype accepts a closed six-item journal and a separate synthetic
marker bound to its deterministic inventory digest. The observed state must be a
prefix of exact new digests followed by old digests. Any unknown byte, missing
or additional target, reordered/malformed journal, mismatched marker, or hole in
the prefix is refused; no steps are produced. Commit plans write forward and
restore plans reverse the observed prefix. The fixture writes only its own
uniquely named temporary files and re-observes after every boundary. The marker
digest is **not** authentication, and no real DPAPI record or proof is generated.

The old-controller refusal fixture remains separate. A distinct future protected
transaction marker/journal is required so neither old four-item reader can
silently restore the four Home files while leaving dormant receipts stranded.

Before a real implementation, an independently admitted native companion must
hold exact old/new controller proof and bytes, validate owner/pair and genuine
legacy retirement evidence, require fresh server Absent and idle/route/fence
checks, authenticate both old DPAPI-bound dormant receipts, prove no active,
scoped, Off or unknown state, and obtain genuine explicit migration-only consent.
The authenticated journal/marker must persist before any target replacement;
each replacement must be atomic and re-observed. If an observer cannot classify
every exact old/new file, stop and preserve evidence. Confirm only after native
new-controller/dormant proof and a fresh normal Home check-in; restore all six
exact old byte streams if the trial fails. No automatic enrollment, receiver,
task, remote Start, permission or registration changes. Existing independent
controller and Installer authority cannot automatically authorize this new scope.

Run only the synthetic fixture with Windows PowerShell 5.1:
    powershell.exe -NoProfile -NonInteractive -File tools/Test-CafeDormantMigrationSixItemFixture.ps1

This does not prove real atomic writes, crash durability, protected recovery,
native old-reader compatibility (covered by the separate old-reader fixture),
or actual paired acceptance. All those gates remain open.
