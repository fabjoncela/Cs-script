# Native pair validation review (inert, no rollout)

Scope: one deterministic *post-proof, post-inventory* stage in existing
`Assert-CafeManagedPair` in `home-remote/managed/CafeManagedCore.psm1`.
This is a review-only prototype and does not modify that module, host,
resource inventory, manifest parser, archive reader, release package, portable
launcher, or actual startup route. The new DLL is not a release artifact, is
not deployed or loaded by Cafe, and never authorizes any payload or command.

The old stage validates every declared payload's exact byte size and SHA-256,
strict UTF-8, launcher CRLF, first 32 header lines, exactly one release marker,
Core marker or Home's exact single Agent pin. The native candidate retains
these checks and refusal categories for canonical input, but scans CRLF in native code and reads
only the first 32 lines instead of splitting the full >1 MB launcher before
selecting 32 lines. Complete release/pin regex scans still occur; an otherwise
good header cannot hide a duplicate later. Core's adapter passes no Agent;
Home requires exact declared Agent bytes. Only already validated typed metadata
and in-memory payload bytes are inputs; no path, IO, cache, tag, owner, or
proof authority is introduced. One documented compatibility difference: Windows PowerShell's culture-based
case-sensitive header comparisons can consider an embedded soft hyphen
equivalent to an ASCII spelling; the native candidate uses strict ordinal
matching and rejects these four tested noncanonical header/marker forms.
This is intentionally fail-closed review behavior, not full legacy parity or
approval to replace the existing validator. The candidate is not a substitute for manifest
or ZIP validation, independent verifier/root, Authenticode, GitHub attestation,
held-file lease, materialized byte comparisons, current authority or launch
fencing. All those production requirements remain unchanged.

## Read-only stage measurement

Native Windows PowerShell 5.1 on one Windows machine, exact independently
verified archived Core 26.6 and Home 26.8 **review copies**, never the installed
directory or real window. The benchmark uses the exact legacy function from
main `c3d6f4f5bf8550803b0b77bf0306ce65b1783160`. Inputs were bounded and
checked again against independently recorded manifest and ZIP hashes:

| Family | Manifest SHA-256 | ZIP SHA-256 |
|---|---|---|
| Core 26.6 | `9349a3407045a7756a28b2bebba1ce01cf5ed83a2975282cfa5543ff0abe7a05` | `c4c8516eefb362463ace817ef7c51694bbc5c69502d893751d115bd5a87e3fbe` |
| Home 26.8 | `33b0f48ccb2ca16e6c0111047e07d4e9b832044611dc9f9cd6ae4f59fd2a17db` | `9559078fffad16941d15f058bc0910851f6bee93dbdac5ed30dd2c412d0a7866` |

3 fresh PowerShell process calls per method, alternating order. Native cold
includes precompiled DLL byte load and first invocation, never runtime C#
compilation. Both methods share process/module initialization and artifact
reading before timing. 20 alternating in-process warm calls for each method.
All actual payloads passed both exact validators. No device operation occurred.

| Pair stage, ms | Baseline cold median | Native cold median | Baseline warm median | Native warm median |
|---|---:|---:|---:|---:|
| Core 26.6 | 63.505 | 23.778 | 35.057 | 2.351 |
| Home 26.8 | 70.093 | 22.455 | 43.529 | 3.246 |

Cold baseline observations Core 67.850/62.591/63.505, Home
70.093/66.965/78.362. Native cold Core 32.133/23.778/21.481, Home
22.355/22.455/22.526. Warm ranges Core baseline 25.612–39.893, native
1.704–8.732; Home baseline 30.184–52.326, native 2.671–12.284 ms.
About 33–48 ms removed from this stage on this host; **not** a startup
first-paint, installed-PC, or <1-second result. This does not justify rebuilding
or updating the controller on its own. The mandatory verifier hash,
Authenticode, two genuine parallel attestation processes and UI initialization
remain larger measured costs. Do not add stage numbers from different hosts.

## Qualification

`tools/Test-CafeManagedPairNativeReview.ps1` compiles the inert review DLL
once, checks 19 matching synthetic native/legacy differential inputs (valid Core/Home,
case-sensitive headers, duplicate/wrong/late release marker, bare CR/LF,
missing Core marker, duplicate/wrong Agent pin, tampered declared hash/length,
invalid UTF-8 and legacy accepted unusual characters), plus four explicit
legacy-accepted/native-rejected soft-hyphen divergences, and can repeat the
archive-only stage measurement using independent exact manifest/ZIP pins. The
PR-only hosted job exercises only synthetic differential data. No payload is
executed; local native tests and both real archived byte measurements passed.

Before any production wiring, independently review the full semantic domain
and exact same source/attestation path; package any helper as a prebuilt,
independently admitted resource with pinned identity, scope and rollback.
Compare entire verified click-to-first-usable-paint and fresh readiness on
matched ordinary disposable hosts, preserving separate Core/Home/Starter
release owners. Do not claim or enable a verified result from this helper
alone. Keep this review unmerged/publish-free pending that decision.
