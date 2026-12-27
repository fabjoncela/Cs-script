# Strict shared draft: Windows typed-object prototype (review only)

This source-only PowerShell 5.1 adapter follows the inert Python reference
and common generated vectors. It is never imported by CafeLauncher, any
installed component, Web Runner, or the backend; no UI integration or save
authority is introduced.

`tools/CafeStrictDraftReview.psm1` stages only a copy of a matching complete
canonical snapshot and typed request. It independently checks exact
profile/graphics/CFG identity, revision 1..2^53-1, current expected three
SHA-256 equality witnesses, closed field names and native integer,
boolean/range/enum semantics. It computes canonical JSON and UTF-8 hashes
locally in memory; these are equality checks, not real provenance or owner
consent. The caller-provided catalogue and snapshot are inert fixture data.

The adapter accepts **typed already-decoded plain data only**. It does not
claim to admit untrusted raw JSON: native ConvertFrom-Json can discard raw
duplicate keys or lexical distinctions. The test driver decodes only
controlled generated vectors. A future real native transport must implement
and independently review a strict duplicate/type/bounds parser before any
untrusted input or runtime use. No local file, network, account or device
work is performed by the adapter.

The narrower native prototype refuses a canonical backend website URL if
.NET's exact canonical URI representation differs from the supplied value,
and refuses CFG files with non-CRLF/LF line separators. Neither field is
silently rewritten; website URL remains uneditable. These boundaries are
deliberately unavailable rather than claiming full arbitrary URL/CFG parser
equivalence. Legacy Import-ProfileValues and ConvertTo-CafeGraphicsPreset
are unchanged. The existing verified CFG baseline is opaque except for one
typed decimal sensitivity token; no raw CFG or action payload accepted.

The common generator runs the exact reviewed Python reference tests and
adds accepted canonical golden bases. Native test command:

```powershell
python -B tools/test_strict_shared_draft_windows.py --backend-checkout C:\path\to\cafelauncher-backend
```

Local result: **79 actual PowerShell 5.1 typed draft cases matched** the
reference's exact structured results and bounded refusal reasons, including
all six profile defaults, exact revision/hash rejection, native numeric
type/bool/range/unknown/identity refusals, unchanged and changed patch
outputs, immutable caller objects, and opaque sensitivity edits/CRLF, explicit Python-compatible long-s/dotted/dotless-I sensitivity matching, duplicate Unicode command refusal, ordinal field/identity comparison rejecting ignorable soft-hyphen/NUL, and canonical URL quote-safe boundary cases.
Eleven raw transport vectors are intentionally excluded from the typed
prototype, while the unsafe oversized revision is supplied directly as
a typed native number and refused. This is not raw transport parity.
The browser adapter is separate; both use the same reference vector source. The native workflow also triggers when the shared generator, fixtures or reference tests change.

No operational shared adapter, real snapshot verification, browser Save,
native UI or release acceptance is claimed. Next: close native transport,
extend golden cases for URL/CFG boundaries and typed bind/import/history
operations, then integrate only after source review with the existing
proof, fresh authoritative base, independent editor authorization and
explicit save/execute separation.
