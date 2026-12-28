#!/usr/bin/env python3
"""Review-only fixture runner, exact reviewed backend and actual pure local parsers."""
from __future__ import annotations
import argparse
import hashlib
import json
import pathlib
import subprocess
import types

ROOT = pathlib.Path(__file__).resolve().parents[1]
BACKEND = "5141f649bdf00789d9bf5d8ea76e31d2e6d6fd96"
VALIDATION_SHA256 = "c89bb1ee7e1c09be268f800a6d0e6c8795c95a08c30d4aa1fff3b0b4a4c04c3c"


def same(a, b):
    # Python's bool == int and int == float would hide schema type drift.
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    return a == b


def backend_result(case, validation):
    try:
        if case["kind"] == "profile":
            value = validation.normalize_profile(case["profile"], case["input"])
        elif case["kind"] == "graphics":
            value = validation.normalize_graphics(
                case["profile"], case["input"], {"ScalingMode": case["profileScaling"]}
            )
        elif case["kind"] == "cfg":
            value = validation.validate_cfg(case["input"])
        else:
            raise RuntimeError("Unknown fixture kind")
    except ValueError:
        return {"status": "reject"}
    return {"status": "accept", "value": value}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--backend-checkout", required=True, type=pathlib.Path)
    args = parser.parse_args()
    fixture = json.loads((ROOT / "tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))
    if fixture["contractVersion"] != 1 or fixture["backendSource"] != BACKEND:
        raise RuntimeError("Unexpected fixture contract or backend source")
    # Canonical Git bytes, not checkout filters, replacement refs or a mutable file.
    validation_bytes = subprocess.check_output(
        ["git", "--no-replace-objects", "-C", str(args.backend_checkout),
         "show", BACKEND + ":validation.py"], timeout=10
    )
    if hashlib.sha256(validation_bytes).hexdigest() != VALIDATION_SHA256:
        raise RuntimeError("Exact reviewed backend validation bytes changed")
    validation = types.ModuleType("reviewed_backend_validation")
    exec(compile(validation_bytes, "reviewed_validation.py", "exec"), validation.__dict__)
    catalogue = {
        "profileFields": sorted(validation.PROFILE_FIELDS),
        "profileCfgFiles": validation.PROFILE_CFG_FILES,
        "profileDefaults": validation.PROFILE_DEFAULTS,
        "profileNumericRules": validation.PROFILE_NUMERIC_RULES,
        "profileBooleanFields": list(validation.PROFILE_BOOL_FIELDS),
        "graphicsRules": validation.GRAPHICS_RULES,
        "requiredGraphicsSettings": sorted(validation.GRAPHICS_REQUIRED_SETTINGS),
        "viewerSchema": validation.viewer_schema(),
    }
    # JSON projection normalizes backend tuples to language-neutral arrays.
    if not same(json.loads(json.dumps(catalogue)), fixture["catalogue"]):
        raise RuntimeError("Review-only catalogue differs from the exact backend schema")
    cases = fixture["cases"]
    ids = [c["id"] for c in cases]
    if len(ids) != len(set(ids)):
        raise RuntimeError("Duplicate fixture IDs")
    out = subprocess.check_output(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-File",
         str(ROOT / "tools/Observe-SharedSchemaV1Legacy.ps1")], timeout=60
    )
    observations = json.loads(out.decode("utf-8-sig"))
    observed = {row["id"]: row["observed"] for row in observations}
    expected_local_ids = {c["id"] for c in cases if c["kind"] != "profile"}
    if len(observations) != len(observed) or observed.keys() != expected_local_ids:
        raise RuntimeError("Incomplete or duplicate local observation inventory")
    discrepancies = []
    failures = []
    for c in cases:
        actual = backend_result(c, validation)
        if not same(actual, c["expected"]):
            failures.append(c["id"] + ": strict backend expected " + repr(c["expected"]) + ", got " + repr(actual))
        if c["kind"] == "profile":
            continue
        if c["kind"] == "cfg":
            target = c["windowsSensitivityObservation"]
        else:
            target = c.get("legacyWindows", c["expected"])
        if not same(observed[c["id"]], target):
            failures.append(c["id"] + ": actual legacy Windows observation changed; expected " + repr(target) + ", got " + repr(observed[c["id"]]))
        if "legacyWindows" in c:
            discrepancies.append(c["id"])
    if failures:
        raise SystemExit("\n".join(failures))
    print(f"PASS: {len(cases)} strict backend cases; {len(observed)} actual legacy Windows observations.")
    print("Documented divergent cases (not strict parity): " + ", ".join(discrepancies))
    print("Profile Windows strict-save and browser adapter parity remain unimplemented. No runtime or write authority.")


if __name__ == "__main__":
    main()
