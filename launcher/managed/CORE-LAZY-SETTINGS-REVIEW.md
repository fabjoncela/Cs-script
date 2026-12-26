# Managed Core lazy Settings review (source only)

The portable BAT and generated Home runtime are unchanged. Only the
attested Core package builder moves the hidden Settings control
construction off the initial dashboard path. The existing Settings tab
skeleton, device/profile startup state, original control order, defaults,
password masking, mode gates and action handlers remain. No new file or
resource is added to the generated payload.

On the first real TabControl Selecting event, create the exact original
33 controls off-tab, reading the current in-memory device settings and
profile list/selection rather than retaining startup copies. Track every
control immediately after allocation (including the label helper before
style). Attach the complete layout only after successful construction.
During initialization or cleanup, change notifications cannot save or
refresh partially constructed inputs. Original user-initiated handlers
remain active afterward. The existing fresh SettingsPanel read runs
synchronously on every selection, including the first, and any failure
cancels selection rather than exposing partial/stale status. No data or
authorization is cached by the transform.

A failed construction disposes only the exact attempt's controls in
reverse order and clears its script references; retry is permitted only
after complete cleanup. The original managed-update and Control Center
callback still refer to the same form/button. Regular Core mode keeps
Home/Starter and credential controls disabled according to the existing
guard. No new Home capability, save path, credential access, task or
network activity is introduced.

The separate runtime reconstruction fixture independently rebuilds and
reverses the exact template from raw source, checking unchanged original
bytes and family inventories. The native hidden WinForms fixture uses
synthetic profile/device data and mocked save/read/action operations; it
exercises current profile selection, exact order/masking, Core mode
guards, label/style/post-attachment failures, fresh status failure/retry,
notification suppression, and original action scope. No actual credentials
or live Windows profile state are read or written.

The existing dashboard-layout timing excludes this deferred construction
in future Core builds. A separate Later operation records first Settings
construction. This is source-only; actual end-to-end speed, first Settings
entry latency and fresh Backend status still require matched hosted
measurements. No sub-one-second startup claim, publication, or live
installation is made.
