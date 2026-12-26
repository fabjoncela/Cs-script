# FACEIT official button diagnostics (review-only)

The existing official website/Anti-Cheat selector, exact executable and website
origin guards, unique visible/enabled control rule, Invoke/LegacyIAccessible
selection, wait windows, and credential stdin are unchanged. The embedded
AHK is now deterministically packed from this exact canonical source to preserve
the existing portable transition size limit. The packaging-only commit's
decoded original SHA-256 is
`ddda9b507a6a0bc9523002790b502c2b25f87a42f5db4cda3182babdbc960aaf`.

When official sign-in is attempted, the diagnostic records a bounded fixed
classification: whether an expected executable/window selector/path/official
origin was seen, helper and target process token integrity categories, maximum
visible and enabled matching candidate counts observed (early ambiguity exit
means at least two, not the full tree), Invoke or Legacy pattern found,
attempts, elapsed milliseconds, and exception category plus numeric OS code.
The 'existing' route means the preceding Anti-Cheat status check did not
require an official button; no patently unknown button outcome is claimed.
All observations are optional; failure to read a token does not affect
selection. No UIA names, title/path/URL strings, account names, input or
credentials are emitted.

The exact closed grammar is accepted by the PowerShell caller. Logs include
desktop/web surface, website/anticheat purpose, helper SHA-256 and existing
helper exit code. Web logFc adds up to two diagnostic result steps. Other raw
helper output is never included, and the existing private credential stage
code is still parsed separately. The fixture exercises the actual diagnostic
parser and native AHK helper definitions using separate inert test data and a
disposable GUI; it never opens Chrome/FACEIT or invokes a real button.

To repack after source edits: `python tools/pack_faceit_helper.py`; verify
`python tools/pack_faceit_helper.py --check`. Use the native review workflow
for disposable UIA evidence; a source merge is not a deployment.
