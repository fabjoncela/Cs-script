# Native browser profile editor fixture (review only)

This independent test executes the proposed browser panel source in an isolated headless Chrome/Chromium process and a disposable loopback fixture. It does not open a user's Chrome profile or public Cafe app, contact a live API, create Save authority, mutate profiles, deploy or publish. The exact prior source reviews stay unchanged: [#423](https://github.com/fabjoncela/Cs-script/pull/423), [#426](https://github.com/fabjoncela/Cs-script/pull/426), [#430](https://github.com/fabjoncela/Cs-script/pull/430).

The actual browser status-text assertion exposed three visible mojibake strings in #430. Separate stacked [#434](https://github.com/fabjoncela/Cs-script/pull/434), exact `d45b5e833355dbcb8e3aa6a13cb8c605f90ceefb`, fixes those three decorative separators/ellipsis using ASCII and adds exact inert status assertions; #430's original head remains unchanged. This browser fixture pins the corrected source and refuses the wrong checkout head rather than hiding incorrect glyphs.

## Isolation and exact evidence

- Check exact immutable editor `ce3486fc36c6e1643e014c066341cb45bdc75545`, read `22f1474e7b605a00032b941dc3badd3fff2ae3ad`, corrected panel `d45b5e833355dbcb8e3aa6a13cb8c605f90ceefb` Git objects, disabling replacement objects and stripping Git redirection environment for source extraction. Load committed source bytes from a fixed path map and require identical shared strict module bytes.
- Consume the existing actual pinned backend `444b087fff698a17124ffcbd60d43efef8a08e9b` disposable loopback GET fixtures, synthetic canonical six profiles with coherent revisions and 304/404 evidence. This test serves only a closed local map of fixture HTML/CSS/JS/JSON; no external API or arbitrary file access. The browser uses a newly created exact non-default profile directory, local-only debugger and proxy restricted to the temporary loopback host; unsupported/CONNECT requests are refused, no credential environment passed. The browser sandbox and non-default-profile debugger protection remain intact. The fixture itself does not authenticate a real deployment or establish a system-wide network firewall.
- Temporary browser process launched hidden with an isolated profile, only its own debugger/process closed, verified owned scratch removed after exit. No user tabs or signed-in browser state used. Normal operating-system folder variables required for Chrome's non-default profile detection are retained, not credentials. The fixture uses a bounded CDP response and separate local process, never the user's browser.

## Actual local evidence

Chrome `159.0.8154.113` passed all six exact profile/revision labels, actual native accessibility tree with labelled textbox, checkbox, Preview/Discard buttons and status; Tab from Pointer speed to Mouse DPI with visible focus outline; Enter activates preview/discard; raw invalid decimal lexical input clears preview; stale selection and current 304 refusal clear/retain correct state; actual 360px CSS viewport has no horizontal overflow and all controls within viewport; owned panel disposal retains original fixture content. No form, submit/navigation, Save or Apply exists. This checks representative **fixture-only** responsive CSS and semantic browser behavior, not actual production styles, full screen-reader/mobile hardware acceptance or final browser UI integration.

```
python -B <read>/tools/observe_public_bundle_read_fixture.py --backend-checkout <backend> | node tools/test_browser_profile_editor_native_review.mjs <editor> <read> <corrected-panel> <chrome-executable>
```

The dedicated hosted read-only source CI exercises the same fixture independently on a Chromium-capable runner. Retarget/re-pin only after the exact prerequisite source reviews are approved. Any real public read integration, actual app styles/keyboard/mobile screen-reader, Save authority and expected-revision transaction need separate review. No live profile or permission should be modified by this fixture.
