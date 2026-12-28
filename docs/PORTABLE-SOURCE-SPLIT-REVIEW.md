# Portable source split, stage 1: byte-preserving review

This is a source maintainability checkpoint, not a runtime redesign or a release.
Cafe still runs from the checked-in `cafe.bat`; the packaging, verification,
release and update workflows still consume that exact artifact. No C# migration
is included. Do not run the generated review BAT or treat it as a trusted build.

## Existing constraints and measured baseline

At source `93b6b15061d664af66ed6cd770f7c46a59d82e0b`, the tracked BAT is
999,109 bytes, 14,850 CRLF lines, trailing CRLF, no BOM, SHA-256
`469560fd7e9a7f19e0e05d0138746043f3b5c580f23abda73d26b6691a065c71`.
`.gitattributes` protects `*.bat -text`. The existing shared-feature packing
budget is 999,139 bytes (30 bytes headroom at this checkpoint). The historical
portable transition must additionally fit its actual seed/target under the
1,000,000-byte legacy package limit. Core/Home packaging and independent
proofs remain separate from those limits. A shorter visual source layout is
not a smaller delivered BAT.

The first BAT/PowerShell marker and required managed header/release markers
must keep exact positions and values. The managed builders and transition
rewrite literal text and AST extents; other tests extract individual functions.
Existing `shared-features/pack_sources.py --check` validates five compressed
feature source blocks. Home bytes and the FACEIT helper have independent exact
line-ending/hash constraints. Keep the original bytes and order even if the
PowerShell parser would consider a reformatted script equivalent.

## Stage-1 bounded sections

`tools/cafe_portable_source_review.py` defines one fixed ordered layout: BAT
prefix; Bootstrap; timing/logging; apps/hardware; Steam/CFG/Home safety;
updates/app launch; graphics/capture/history; FACEIT; profile storage/sync;
profile editor/Logitech; actions; dashboard/startup. These are contiguous raw
byte slices with deliberate coarse top-level function anchors, not isolated
PowerShell modules or independent import units. They keep every comment,
blank line, embedded blob and exact call order. Stage 1 does not duplicate
nearly a megabyte of writable source in Git.

Run from the repository root (Python 3; Windows PowerShell 5.1 for AST witness):

```powershell
py -B tools/cafe_portable_source_review.py check
py -B -m unittest discover -s tools -p test_cafe_portable_source_review.py
powershell.exe -NoProfile -File .\tools\Test-CafePortableSourceReview.ps1
py -B shared-features/pack_sources.py --check
```

`check` exports, validates and writes a regenerated review BAT to a dedicated
temporary directory, compares it byte-for-byte and cleans the temporary output.
To inspect the source ranges, run `py -B tools/cafe_portable_source_review.py split`.
It prints a uniquely created OS temp directory containing 12 `.part` files and
one manifest. `py -B tools/cafe_portable_source_review.py join <bundle-directory>`
reads just that closed bundle and writes a fresh `cafe.review.bat` in a different
OS temp directory. It cannot overwrite the checked-in BAT or an installed path.
The manifest records ordered exact names, byte lengths and SHA-256 digests of
each part and the complete original. Extra, missing, re-ordered, modified,
redirected bundle root or file entry, oversized, NUL-containing, noncanonical
CRLF or incorrectly segmented input fails
closed. The separately run native parser witness proves all ten function
boundaries are distinct top-level definitions and the exact literal lines match
their AST extents, including refusal of a fake here-string literal. The review
tool checks the bundle root and individual entries for redirection, not an
arbitrary caller-selected ancestor chain; all writes are to new OS temp paths.
Hashes are accidental-drift
checks, not authenticity; an externally changed bundle must not authorize any
execution, installation or update. The split/join command has no publish route.

## Required later gates (not done here)

Before any source-of-truth switch, avoid two writable copies of the launcher.
A future separately reviewed source generator must coordinate the portable
release marker, `Auto-Bump-CafeRelease.ps1`, generated README/context metadata,
`pack_sources.py`, existing managed transforms, hook assumptions, and all
release/test path filters. The current bot changes the BAT and README/context
in place; it does not update hypothetical module files. Preserve exact raw
CRLF, marker uniqueness, embedded resources, managed rewrite AST anchors and
size budgets. Move one verified source section at a time only after native
WinPS fixtures and actual generated package/transition checks qualify that
exact source. No current workflow change, packaging authority, runtime import,
C# conversion, or production publication is implied by this stage.
