# Canonical portable source (stage 2)

The twelve exact CRLF `.part` files under `launcher/portable-source/` are the
only editable portable source. Their fixed ordered layout comes from the
stage-1 [review tool](PORTABLE-SOURCE-SPLIT-REVIEW.md). They are contiguous
source sections, not separately executed or imported PowerShell modules.
The generated delivery artifact `cafe.bat` stays tracked for the existing
public download, portable, Core, Home and Web Runner contracts. Never edit
it directly or run a source section as an entry point. No runtime dependency
on Python is introduced; Python 3 is a development and CI prerequisite.

The initial extraction preserves the exact previous 999,109-byte, 14,850-CRLF
BAT and SHA-256 `469560fd7e9a7f19e0e05d0138746043f3b5c580f23abda73d26b6691a065c71`.
No behavior, release marker, package transform, signing/attestation rules or
component selection changes. This is not a publication or installed update.

## Development

1. Edit the owning source part (section names describe approximate contents).
2. Keep CRLF, exact protected headers, top-level boundary lines and order.
3. `py -B tools/cafe_portable_source.py generate` validates the closed inventory,
   reconstructs the complete byte stream, and replaces the checkout's tracked
   artifact only if necessary. It has no arbitrary destination or deployment path.
4. `py -B tools/cafe_portable_source.py check` confirms byte parity, and
   `py -B shared-features/pack_sources.py --check` confirms embedded source parity.
5. Stage both changed parts and the generated BAT. `py -B tools/cafe_portable_source.py check --index`
   reads actual staged blobs, not only working files. `py -B shared-features/pack_sources.py --check-index` confirms staged embedded source parity. Commit only reviewable bytes.

For shared-feature changes, edit existing source under `shared-features/` then
run `py -B shared-features/pack_sources.py`. It updates compressed blobs in the
owning canonical sections, then regenerates the BAT. Unchanged decoded bytes
retain the same existing encoded payload; no wholesale recompression. If a
multi-file writer fails mid-operation, parity checks fail closed; inspect the
source and regenerate explicitly rather than assuming the BAT is valid.

The existing legacy GitHub device-flow C# helper is also packed (not a new
flow or feature). Its canonical `shared-features/GitHubDeviceFlowWorker.cs`
retains the exact original CRLF literal bytes with no terminal newline. The
factory still loads/compiles only when invoked; no startup import or network
request is added. Packed and canonical bytes must match in the working tree
and index. Native construction tests do not start sign-in. The extraction
reduced the raw BAT by 5,773 bytes; all portable and managed limits remain.

The pre-existing optional NVIDIA low-latency helper script is likewise packed
without changing its exact 8,953 CRLF bytes (no final newline), its invocation,
arguments, timing or driver behavior. The canonical
[helper](../shared-features/NvidiaLowLatencyHelper.ps1) is expanded only when
the old action executes. Existing packing checks enforce working/index bytes;
the native fixture expands and parses the script without invoking any driver
code. This extraction saves another 5,834 BAT bytes without changing the
999,139-byte cap.

For version changes, the unique authoritative `# CAFE_RELEASE` line belongs to
`01-bootstrap.part`. The existing automatic release workflow calculates its
next marker using the previous/event Git BAT identity and existing date rules;
it checks parity, calls the guarded exact old→new canonical marker writer,
regenerates the BAT, refreshes README/context, and stages all four paths. DryRun
performs no writes; rebasing a bot metadata commit must recheck canonical and
embedded source parity. The initial migration is code-only, not a version bump.
Core/Home release versions and the Web Runner version remain independent.

The existing hook now verifies working and staged bytes before generated
metadata; existing syntax CI checks both plus embedded source, Python fixtures
and the native Windows PowerShell AST witness. Changes to source parts/packer
trigger that CI even if somebody omitted regenerating the BAT. Managed builders
still read the exact generated BAT and perform their existing literal/AST
transforms. The stage-1 scratch split/join remains available for inspection,
not another mutable source. No runtime imports or C# migration are included.
