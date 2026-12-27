# Native browser CS2 graphics editor review (source only)

This is a separate actual isolated Chromium fixture for the inert CS2 panel [#438](https://github.com/fabjoncela/Cs-script/pull/438) exact `bcf69637e029a2784d9fbb9d9d4ae18bff74502c`, and graphics-history review [#437](https://github.com/fabjoncela/Cs-script/pull/437) exact `c3b950e1b182197ba0c990d30d361de5456f0d81`. It does not import the panel into the real public app, contact a live API, change a profile or CS2 config, create edit/Save authority, perform Apply, or deploy any component. Original source heads remain intact.

## Isolation / exact inputs

- Read exact Git committed modules with replacement objects disabled and Git redirection environment stripped; require identical strict module bytes. Serve the known panel/editor/current read/history source only in a fixed loopback fixture map. The input is the actual disposable current/history GET evidence from pinned backend `87ba72bc17bf553a5f7708685bb30fefd53815d4` on synthetic temporary SQLite, never live profile data.
- Reuse the native browser fixture isolation pattern from #435: newly created explicit non-default Chromium profile, hidden process, restricted local fixture server and rejecting local proxy, local-only debugger, no inherited service credentials, original user browser tabs untouched. No external production transport or API write. Do not bypass Chrome's profile/debugger or sandbox restrictions. Close only the owned browser process and delete only verified owned scratch after exit. This is a local test boundary, not a system-wide firewall claim.

## Actual local Chromium `159.0.8154.113` acceptance

- All six synthetic current profile labels and separate graphics-head/history labels matched real backend fixture revisions, including graphics head older than profile revision. 21 typed current controls. Native accessibility tree has labelled CS2 resolution textbox, refresh-policy combobox, named preview/discard/history buttons and status regions.
- Actual CDP Tab moves Width to Height with visible focus; Enter activates current typed preview and Discard. New sensitivity and paired width/height are staged, not saved/applied. Current Highest with absent saved Hz refuses Exact until a valid numeric value is supplied; exact 300 typed preview accepted without hardware claims.
- Historical buttons preserve current form edits. Actual AX tree marks an unsupported partial restore button disabled and visible reason; direct invocation is refused. Keyboard exact historical preview shows selected history revision vs current base and does not overwrite form values. Old history response/empty history cannot change newer current selection; current profile stays available when history is unavailable.
- Actual 360px viewport, using representative fixture CSS only, has no horizontal overflow and all controls inside viewport. No submit/form/navigation, Save or Apply route; own panel disposal leaves existing content. This checks native browser semantics/layout in the fixture, not production styling, complete mobile hardware / screen-reader or authorized real editor acceptance.

```
python -B <history-checkout>/tools/observe_cs2_graphics_history_read_fixture.py --backend-checkout <exact-87ba72b-backend> | node tools/test_browser_cs2_graphics_native_review.mjs <history-checkout> <panel-checkout> <chrome-executable>
```

The read-only hosted job runs the exact same native fixture. Re-pin/review if either source changes. Actual public browser integration still needs fresh same-origin read transport and separate Save authorization/atomic expected-revision behavior. Verified local Windows graphics Apply is a different action. No raw CFG/opaque identity, URL, voice or arbitrary command editing, no Home authority/updater changes.
