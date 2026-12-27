#!/usr/bin/env python3
"""Golden review-only typed draft tests; exact pinned backend byte implementation."""
from __future__ import annotations
import argparse
import copy
import hashlib
import json
import subprocess
import types

from test_shared_schema_v1_review import BACKEND, VALIDATION_SHA256, ROOT, backend_result, same
from strict_shared_draft_review import DraftRefusal, bundle_hashes, stage_draft, strict_json


def main():
    if not __debug__:
        raise RuntimeError("Test assertions must be enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("--backend-checkout", required=True)
    args = parser.parse_args()
    raw = subprocess.check_output(
        ["git", "--no-replace-objects", "-C", args.backend_checkout, "show", BACKEND + ":validation.py"],
        timeout=10,
    )
    if hashlib.sha256(raw).hexdigest() != VALIDATION_SHA256:
        raise RuntimeError("Exact reviewed backend bytes changed")
    v = types.ModuleType("review_validation")
    exec(compile(raw, "reviewed_validation.py", "exec"), v.__dict__)
    catalogue = json.loads((ROOT / "tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))
    for c in catalogue["cases"]:
        if not same(backend_result(c, v), c["expected"]):
            raise AssertionError("Canonical backend golden mismatch: " + c["id"])

    def base(name):
        fixtures = {c["id"]: c for c in catalogue["cases"]}
        return {
            "revision": 7,
            "profile": copy.deepcopy(fixtures["profile-defaults-" + name]["expected"]["value"]),
            "graphics": copy.deepcopy(fixtures["graphics-defaults-" + name]["expected"]["value"]),
            "cfg": '// untouched\r\n  Sensitivity 1.25  // retain\r\nbind "r" "+reload"\r\n',
        }

    passed = 0

    def request(snapshot, patch):
        return {
            "contractVersion": 1, "profileId": snapshot["profile"]["ProfileName"],
            "baseRevision": snapshot["revision"], "baseHashes": bundle_hashes(snapshot),
            "patch": patch,
        }

    def accept(snapshot, patch, expected=None, changed=True):
        nonlocal passed
        original = copy.deepcopy(snapshot)
        req = request(snapshot, patch)
        saved = copy.deepcopy(req)
        result = stage_draft(v, snapshot, req)
        if result["reviewOnly"] is not True or result["status"] != "DraftStaged" or result["changed"] is not changed:
            raise AssertionError(result)
        if not same(snapshot, original) or not same(req, saved):
            raise AssertionError("Input modified")
        if expected is not None and not same(result["draft"], expected):
            raise AssertionError(("Wrong exact normalized draft", result["draft"], expected))
        passed += 1
        return result["draft"]

    def deny(snapshot, req, reason):
        nonlocal passed
        old, saved = copy.deepcopy(snapshot), copy.deepcopy(req)
        try:
            stage_draft(v, snapshot, req)
        except DraftRefusal as e:
            if str(e) != reason:
                raise AssertionError((reason, str(e))) from e
        else:
            raise AssertionError("Expected refusal: " + reason)
        if not same(snapshot, old) or not same(req, saved):
            raise AssertionError("Refused input modified")
        passed += 1

    for name in v.PROFILE_CFG_FILES:
        snapshot = base(name)
        expected = {k: snapshot[k] for k in ("profile", "graphics", "cfg")}
        accept(snapshot, {}, expected, changed=False)
    s = base("FabMode")
    d = accept(s, {"profile": {"LogitechDPI": 1600, "LaunchApps": False}})
    assert d["profile"]["LogitechDPI"] == 1600 and not d["profile"]["LaunchApps"]
    assert d["profile"]["Hue"] == -1 and d["cfg"] == s["cfg"]
    assert s["profile"]["LogitechDPI"] == 800
    d = accept(s, {"profile": {"Hue": 359}, "graphics": {"Settings": {"HDRDetail": -1, "MSAASamples": 16}}})
    assert d["profile"]["Hue"] == 359 and d["graphics"]["Settings"]["MSAASamples"] == 16
    d = accept(s, {"graphics": {"RefreshPolicy": "Exact", "Settings": {"Width": 1920, "Height": 1080, "RefreshHz": 360}}})
    assert d["graphics"]["RefreshPolicy"] == "Exact" and d["graphics"]["Settings"]["Height"] == 1080
    # A saved CS2 refresh and the profile's Windows refresh are separate fields.
    # Highest preserves a saved Hz hint; it does not mean the saved number is
    # the monitor's measured highest refresh. These drafts never apply hardware.
    prov = base("Provmode")
    # Synthetic complete base with a different display refresh from CS2.
    prov["profile"]["RefreshHz"] = 360
    expected = {k: copy.deepcopy(prov[k]) for k in ("profile", "graphics", "cfg")}
    expected["graphics"]["RefreshPolicy"] = "Exact"
    expected["graphics"]["Settings"]["RefreshHz"] = 300
    d = accept(prov, {"graphics": {"RefreshPolicy": "Exact", "Settings": {"RefreshHz": 300}}}, expected)
    assert d["profile"]["RefreshHz"] == 360 and d["graphics"]["Settings"]["RefreshHz"] == 300
    exact = {"revision": prov["revision"], **copy.deepcopy(d)}
    expected_highest = copy.deepcopy(d)
    expected_highest["graphics"]["RefreshPolicy"] = "Highest"
    accept(exact, {"graphics": {"RefreshPolicy": "Highest"}}, expected_highest)
    highest = {"revision": prov["revision"], **copy.deepcopy(expected_highest)}
    accept(highest, {"graphics": {"RefreshPolicy": "Exact"}}, d)
    deny(highest, request(highest, {"graphics": {"Settings": {"RefreshHz": 601}}}), "invalid-draft")
    # Equal revision does not imply equal graphics content: retain the original
    # base hash and reject a policy/Hertz change before staging anything else.
    deny(highest, request(exact, {"profile": {"LogitechDPI": 1600}}), "stale-base")
    altered_refresh = copy.deepcopy(exact)
    altered_refresh["graphics"]["Settings"]["RefreshHz"] = 360
    deny(altered_refresh, request(exact, {"profile": {"LogitechDPI": 1600}}), "stale-base")
    d = accept(s, {"cfg": {"Sensitivity": "2.5"}})
    assert d["cfg"] == s["cfg"].replace("Sensitivity 1.25", "Sensitivity 2.5")
    accept(s, {"cfg": {"Sensitivity": "1.25"}}, changed=False)
    s2 = base("FabMode")
    s2["cfg"] = s2["cfg"].replace("1.25", '"1.25"')
    d = accept(s2, {"cfg": {"Sensitivity": "2.5"}})
    assert d["cfg"] == s2["cfg"].replace('"1.25"', '"2.5"')

    for patch, reason in [
        ({"profile": {"ProfileName": "OliMode"}}, "unsupported-patch"),
        ({"profile": {"SchemaVersion": 2}}, "unsupported-patch"),
        ({"profile": {"CfgDownloadUrl": "/v1/cfg/oli.cfg"}}, "unsupported-patch"),
        ({"profile": {"VoicePushToTalkKey": "V"}}, "unsupported-patch"),
        ({"profile": {"LogitechDPI": "800"}}, "invalid-draft"),
        ({"profile": {"LogitechDPI": 800.0}}, "invalid-draft"),
        ({"profile": {"LogitechDPI": True}}, "invalid-draft"),
        ({"profile": {"PointerSpeed": 21}}, "invalid-draft"),
        ({"profile": {"LaunchApps": 1}}, "invalid-draft"),
        ({"profile": {"LaunchWebsiteUrl": "https://u:p@example.com/"}}, "unsupported-patch"),
        ({"profile": {"LaunchWebsiteUrl": "https://example.com/"}}, "unsupported-patch"),
        ({"graphics": {"DisplayPolicy": "Other"}}, "unsupported-patch"),
        ({"graphics": {"Settings": {"Width": 1280}}}, "invalid-draft"),
        ({"graphics": {"RefreshPolicy": "Exact"}}, "invalid-draft"),
        ({"graphics": {"Settings": {"MSAASamples": "2"}}}, "invalid-draft"),
        ({"graphics": {"Settings": {"FutureField": 1}}}, "unsupported-patch"),
        ({"cfg": {"Sensitivity": "0"}}, "invalid-draft"),
        ({"cfg": {"Sensitivity": "1.2\nexec other.cfg"}}, "invalid-draft"),
        ({"cfg": {"Sensitivity": 1.2}}, "invalid-draft"),
        ({"cfg": {"raw": 'sensitivity "1"'}}, "unsupported-patch"),
        ({"cfg": 'sensitivity "1"'}, "unsupported-patch"),
        ({"token": "not-a-real-token"}, "unsupported-patch"),
        ({"apply": True}, "unsupported-patch"),
    ]:
        deny(s, request(s, patch), reason)

    req = request(s, {})
    req["baseRevision"] = 6
    deny(s, req, "stale-base")
    req = request(s, {})
    req["baseHashes"]["cfg"] = "0" * 64
    deny(s, req, "stale-base")
    req = request(s, {})
    req["baseHashes"]["cfg"] = "wrong"
    deny(s, req, "invalid-request")
    req = request(s, {})
    req["contractVersion"] = True
    deny(s, req, "unsupported-contract")
    req = request(s, {})
    req["profileId"] = "OliMode"
    deny(s, req, "invalid-draft")
    req = request(s, {})
    req["profileId"] = "Unknown"
    deny(s, req, "invalid-profile")
    req = request(s, {})
    req["command"] = "not executable"
    deny(s, req, "invalid-request")
    altered = base("FabMode")
    altered["profile"]["Hue"] = "359"
    deny(altered, request(altered, {}), "invalid-draft")
    oversized = base("FabMode")
    oversized["revision"] = 1 << 53
    deny(oversized, request(oversized, {}), "invalid-snapshot")
    historical = base("FabMode")
    del historical["graphics"]["Settings"]["Width"]
    del historical["graphics"]["Settings"]["Height"]
    deny(historical, request(historical, {}), "invalid-snapshot")
    for raw, reason in [
        ('{"patch":{"profile":{"Hue":1,"Hue":2}}}', "duplicate-field"),
        ('{"x":NaN}', "invalid-json"),
        ('{"x":Infinity}', "invalid-json"),
        ('{"x":1e9999}', "invalid-json"),
        ('{"x":-1e9999}', "invalid-json"),
        ('{"x":9007199254740992}', "invalid-json"),
        ('{"x":-9007199254740992}', "invalid-json"),
        ('{"x":' + "9" * 5000 + '}', "invalid-json"),
        (r'{"x":"\ud800"}', "invalid-json"),
        ('{"x":' + "[" * 65 + "0" + "]" * 65 + '}', "invalid-json"),
        ('{"x":', "invalid-json"),
    ]:
        try:
            strict_json(raw)
        except DraftRefusal as e:
            assert str(e) == reason
        else:
            raise AssertionError("Unexpected accepted malformed JSON")
        passed += 1
    assert type(strict_json('{"x":2.0}')["x"]) is float
    print(f"PASS: all {len(catalogue['cases'])} existing backend golden cases; {passed} exact typed draft scenarios.")
    print("Inert Python reference only; Windows/browser strict adapters and authorized Save remain unimplemented.")


if __name__ == "__main__":
    main()
