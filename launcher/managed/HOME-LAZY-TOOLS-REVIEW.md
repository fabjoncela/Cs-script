# Home lazy Tools & Apps review only

This optional candidate stacks on the selected-profile dashboard redesign at
`70369ca5fb77dc368500181b2c21c9a78c749dd0`. It reuses the existing exact Core
Tools construction template for the attested Home runtime, with distinct Home
markers. The regular Core output, portable BAT, Web Runner, selected profile,
startup read worker, and Home Settings/Starter consent paths are unchanged.

The native hidden form fixture selects Settings without constructing Tools,
then tests initial Tools selection, original control order, callbacks, manual
DPI, unparented control ownership, partial-construction cleanup/retry, repeat
selection and disposal. The independently reconstructed package comparison
continues to reject unexpected family markers or any unrelated source changes.

Optional timing uses exact generated Home payloads from a before/after source
tree, with five alternating warmed same-process hidden construction pairs on
native Windows PowerShell 5.1. No full launcher is invoked, no window is shown,
and no real action executes. Observations (milliseconds):

| Stage | Samples | Median |
| --- | --- | --- |
| Eager Tools construction | 38.55, 11.44, 11.64, 11.07, 11.81 | 11.64 |
| Lazy state/handler registration | 0.43, 0.40, 0.42, 0.37, 0.46 | 0.42 |
| First lazy Tools selection | 12.39, 11.40, 11.94, 11.10, 11.72 | 11.72 |

This suggests approximately 11 ms removed from the warmed hidden Tools
construction stage, with essentially the same work shifted to first use. It
is not a measured full-window startup improvement, nor evidence of a sub-one
second launcher. Keep the candidate review-only unless a future independently
measured runtime warrants the extra transformation. No artifact was published
or installed on the paired PC.
