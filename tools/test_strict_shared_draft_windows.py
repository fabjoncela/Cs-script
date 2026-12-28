#!/usr/bin/env python3
"""Compare native Windows PowerShell 5.1 typed draft projection to reference."""
from __future__ import annotations
import argparse
import json
import subprocess
import sys

from test_shared_schema_v1_review import BACKEND, ROOT, same


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--backend-checkout", required=True)
    args = parser.parse_args()
    vector_bytes = subprocess.check_output(
        [sys.executable, "-B", str(ROOT / "tools/shared_draft_vectors.py"),
         "--backend-checkout", args.backend_checkout], timeout=30
    )
    vectors = json.loads(vector_bytes)
    if vectors["contractVersion"] != 1 or vectors["backendSource"] != BACKEND:
        raise RuntimeError("Unexpected reviewed corpus")
    # Raw JSON parsing is not part of the native typed-object prototype.
    # The one oversized revision is nevertheless tested as a direct typed
    # object and must be refused by the native stage, not silently rounded.
    cases = []
    omitted = []
    for case in vectors["cases"]:
        reason = case["expected"].get("reason")
        if reason in ("invalid-json", "duplicate-field"):
            omitted.append(case["id"])
            snapshot = json.loads(case["snapshotJson"])
            if type(snapshot["revision"]) is int and snapshot["revision"] > (1 << 53) - 1:
                adjusted = dict(case)
                adjusted["expected"] = {"status": "reject", "reason": "invalid-snapshot"}
                cases.append(adjusted)
            continue
        cases.append(case)
    if len(omitted) != 1:
        raise RuntimeError("Unexpected transport-only case inventory; review before extending")
    vectors["cases"] = cases
    ids = [c["id"] for c in cases]
    if len(ids) != len(set(ids)):
        raise RuntimeError("Duplicate native fixture IDs")
    output = subprocess.check_output(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-File",
         str(ROOT / "tools/Observe-StrictSharedDraftWindows.ps1")],
        input=json.dumps(vectors, ensure_ascii=True).encode("ascii"), timeout=60
    )
    rows = json.loads(output.decode("utf-8-sig"))
    observed = {row["id"]: row["observed"] for row in rows}
    if len(rows) != len(observed) or set(observed) != set(ids):
        raise RuntimeError("Incomplete or duplicate native result inventory")
    failures = []
    for case in cases:
        if not same(case["expected"], observed[case["id"]]):
            failures.append(case["id"] + ": expected " + repr(case["expected"]) + ", got " + repr(observed[case["id"]]))
    if failures:
        raise SystemExit("\n".join(failures))
    print(f"PASS: {len(cases)} strict native typed draft observations, exact reference values/refusals.")
    print(f"Raw transport vectors excluded: {len(vectors['transportCases'])}; oversized revision tested directly.")
    print("Inert native typed-object prototype; no raw JSON admission, UI, Save, device or release authority.")


if __name__ == "__main__":
    main()
