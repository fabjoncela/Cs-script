#!/usr/bin/env python3
"""Export exact source-only typed draft reference cases as raw JSON transport vectors."""
from __future__ import annotations
import contextlib
import copy
import hashlib
import io
import json
import subprocess
import sys
import types

import test_strict_shared_draft_review as reference_tests
from test_shared_schema_v1_review import BACKEND, ROOT, VALIDATION_SHA256
from strict_shared_draft_review import DraftRefusal, bundle_hashes, stage_draft, strict_json

cases, transport = [], []

def encode(value):
    return json.dumps(value, ensure_ascii=True, allow_nan=False, separators=(",", ":"))

def record_stage(validation, snapshot, request):
    vector = {"id": f"draft-{len(cases)+1:03}", "snapshotJson": encode(snapshot), "requestJson": encode(request)}
    # Browser adapters necessarily consume raw transport. Derive exact result
    # after strict parsing rather than bypassing it via Python typed objects.
    # For example, an unsafe integer is refused at transport, before staging.
    try:
        result = stage_draft(validation, strict_json(vector["snapshotJson"]), strict_json(vector["requestJson"]))
    except DraftRefusal as exc:
        vector["expected"] = {"status": "reject", "reason": str(exc)}
    else:
        vector["expected"] = {"status": "accept", "value": copy.deepcopy(result)}
    cases.append(vector)
    return stage_draft(validation, snapshot, request)


def record_transport(text):
    try:
        return strict_json(text)
    except DraftRefusal as exc:
        transport.append({"id": f"transport-{len(transport)+1:03}", "text": text,
                          "expected": {"status": "reject", "reason": str(exc)}})
        raise

def main():
    # Run the exact reviewed reference test corpus, recording its actual inputs
    # and results. No new authored backend semantics or mutable service read.
    reference_tests.stage_draft = record_stage
    reference_tests.strict_json = record_transport
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            reference_tests.main()
    finally:
        reference_tests.stage_draft = stage_draft
        reference_tests.strict_json = strict_json
    fixture = json.loads((ROOT / "tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))
    assert fixture["backendSource"] == BACKEND and fixture["contractVersion"] == 1
    # Reuse accepted canonical golden output as a full-base no-op witness.
    checkout = sys.argv[sys.argv.index("--backend-checkout") + 1]
    source = subprocess.check_output(["git", "--no-replace-objects", "-C", checkout,
                                      "show", BACKEND + ":validation.py"], timeout=10)
    if hashlib.sha256(source).hexdigest() != VALIDATION_SHA256:
        raise RuntimeError("Exact backend source differs")
    v = types.ModuleType("review_validation")
    exec(compile(source, "reviewed_validation.py", "exec"), v.__dict__)
    lookup = {c["id"]:c for c in fixture["cases"]}
    for case in fixture["cases"]:
        if case["expected"]["status"] != "accept":
            continue
        name = case.get("profile", "FabMode")
        snapshot = {"revision": 7,
                    "profile": copy.deepcopy(lookup["profile-defaults-"+name]["expected"]["value"]),
                    "graphics": copy.deepcopy(lookup["graphics-defaults-"+name]["expected"]["value"]),
                    "cfg": 'sensitivity "1.25"\n'}
        snapshot[case["kind"]] = copy.deepcopy(case["expected"]["value"])
        request = {"contractVersion":1, "profileId":name, "baseRevision":7,
                   "baseHashes":bundle_hashes(snapshot), "patch":{}}
        try:
            result = stage_draft(v, snapshot, request)
        except DraftRefusal:
            continue  # not a canonical complete snapshot for this typed draft contract
        cases.append({"id":"canonical-"+case["id"], "snapshotJson":encode(snapshot),
                      "requestJson":encode(request), "expected":{"status":"accept", "value":result}})
    # Cross-language boundary witnesses: Python IGNORECASE also recognizes
    # long-s/dotted/dotless I. Its quote-safe URL sets are not WHATWG's href.
    # These vectors use actual reference outcomes, not adapter expectations.
    for cfg in (
        'sensitivity "1"\n\u017fensitivity "2"\n',
        'sensitivity "1"\nsens\u0131tivity "2"\n',
        'sensitivity "1"\nsens\u0130tivity "2"\n',
        '  \u017fens\u0131tivity "1.25"  // retain\r\n',
        '// before\u2028sensitivity "1.25"\n',
        '// before\rsensitivity "1.25"\n',
    ):
        snapshot={"revision":7,"profile":copy.deepcopy(lookup["profile-defaults-FabMode"]["expected"]["value"]),
                  "graphics":copy.deepcopy(lookup["graphics-defaults-FabMode"]["expected"]["value"]),"cfg":cfg}
        request={"contractVersion":1,"profileId":"FabMode","baseRevision":7,"baseHashes":bundle_hashes(snapshot),
                 "patch":{"cfg":{"Sensitivity":"2.5"}}}
        try:
            record_stage(v,snapshot,request)
        except DraftRefusal:
            pass
    for url in ("https://example.com/?q=^","https://example.com/?q=`","https://example.com/?q={",
                "https://example.com/?q=|","https://example.com/#a|b","https://example.com/?",
                "https://example.com/?q=%5E","https://example.com/#a%7Cb"):
        snapshot={"revision":7,"profile":copy.deepcopy(lookup["profile-defaults-FabMode"]["expected"]["value"]),
                  "graphics":copy.deepcopy(lookup["graphics-defaults-FabMode"]["expected"]["value"]),
                  "cfg":'sensitivity "1.25"\n'}
        snapshot["profile"]["LaunchWebsiteUrl"]=url
        request={"contractVersion":1,"profileId":"FabMode","baseRevision":7,"baseHashes":bundle_hashes(snapshot),"patch":{}}
        try:
            record_stage(v,snapshot,request)
        except DraftRefusal:
            pass
    # Ordinal identity/field-name witnesses: culture-sensitive native string
    # comparisons can ignore these characters, but Python contract does not.
    for kind, value in (("profileId","Fab\u00adMode"),("ProfileName","Fab\u0000Mode"),
                        ("CfgDownloadUrl","/v1/cfg/fa\u00adb.cfg"),("RefreshPolicy","Highe\u00adst"),
                        ("patchField","Logi\u00adtechDPI")):
        snapshot={"revision":7,"profile":copy.deepcopy(lookup["profile-defaults-FabMode"]["expected"]["value"]),
                  "graphics":copy.deepcopy(lookup["graphics-defaults-FabMode"]["expected"]["value"]),
                  "cfg":'sensitivity "1.25"\n'}
        request={"contractVersion":1,"profileId":"FabMode","baseRevision":7,"baseHashes":bundle_hashes(snapshot),"patch":{}}
        if kind=="profileId":
            request["profileId"]=value
        elif kind=="patchField":
            request["patch"]={"profile":{value:1600}}
        else:
            snapshot["graphics" if kind=="RefreshPolicy" else "profile"][kind]=value
            request["baseHashes"]=bundle_hashes(snapshot)
        try:
            record_stage(v,snapshot,request)
        except DraftRefusal:
            pass
    print(encode({"contractVersion":1,"backendSource":BACKEND,"catalogue":fixture["catalogue"],
                  "cases":cases,"transportCases":transport}))

if __name__ == "__main__":
    main()
