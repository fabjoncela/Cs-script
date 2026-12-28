"""Freeze one exact complete protected Core row; no network or release action."""
import hashlib
import json
import os
import re
import sys

FIELDS = {"tag", "source", "runId", "artifactId", "artifactSha256", "manifestSha256",
          "runtimeSha256", "proofSha256", "setupArtifactId", "setupArtifactSha256",
          "setupSha256", "setupProofSha256"}
ID_FIELDS = {"runId", "artifactId", "setupArtifactId"}
HEX = re.compile(r"[a-f0-9]{64}")
VERSION = re.compile(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}")
SCOPE = {"GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": "workflow_dispatch",
         "GITHUB_REPOSITORY": "fabjoncela/Cs-script", "GITHUB_REF": "refs/heads/main",
         "GITHUB_WORKFLOW_REF": "fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main",
         "GITHUB_ACTOR": "fabjoncela", "GITHUB_TRIGGERING_ACTOR": "fabjoncela",
         "GITHUB_RUN_ATTEMPT": "1", "CAFE_CORE_PAIRED_PROMOTION_ENABLED": "true",
         "REQUESTED_CORE_PACKAGE": "Both"}


def freeze(raw, version):
    if not isinstance(raw, str) or len(raw.encode("utf-8")) > 65536 or not isinstance(version, str) or not VERSION.fullmatch(version):
        raise ValueError("Invalid protected Core request")

    def unique(pairs):
        result, seen = {}, set()
        for key, value in pairs:
            # Windows PowerShell's subsequent JSON reader is case-insensitive.
            if key.lower() in seen:
                raise ValueError("Ambiguous approval property")
            seen.add(key.lower())
            result[key] = value
        return result

    rows = json.loads(raw, object_pairs_hook=unique)
    if not isinstance(rows, list) or not rows or any(type(row) is not dict for row in rows):
        raise ValueError("Expected protected approval list")
    tag = "cafe-github-core-v" + version
    selected = [row for row in rows if row.get("tag") == tag]
    if len(selected) != 1 or set(selected[0]) != FIELDS:
        raise ValueError("No exact complete pair approval")
    row = selected[0]
    if type(row["source"]) is not str or not re.fullmatch(r"[a-f0-9]{40}", row["source"]):
        raise ValueError("Unexpected source")
    for key in ID_FIELDS:
        if type(row[key]) is not int or not 0 < row[key] < 2**63:
            raise ValueError("Unexpected artifact/run ID")
    for key in FIELDS - ID_FIELDS - {"tag", "source"}:
        if type(row[key]) is not str or not HEX.fullmatch(row[key]):
            raise ValueError("Unexpected artifact digest")
    if row["artifactId"] == row["setupArtifactId"] or row["artifactSha256"] == row["setupArtifactSha256"]:
        raise ValueError("Core pair archives are not distinct")
    return json.dumps([row], separators=(",", ":"), sort_keys=True)


def verify_and_write(env):
    if any(env.get(k) != v for k, v in SCOPE.items()) or env.get("ROUTINE_PILOT_RUN") or not env.get("GITHUB_OUTPUT"):
        raise ValueError("Explicit admitted protected Core pair required")
    row = freeze(env.get("APPROVED_CORE_PROMOTIONS"), env.get("REQUESTED_CORE_VERSION", ""))
    pinned = env.get("REQUESTED_PAIR_SHA256", "")
    if not HEX.fullmatch(pinned) or hashlib.sha256(row.encode("utf-8")).hexdigest() != pinned:
        raise ValueError("Exact pair approval changed or was not pinned before review")
    with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        output.write("receipt=" + row + "\n")


if __name__ == "__main__":
    try:
        verify_and_write(dict(os.environ))
    except (ValueError, OSError):
        print("Core pair approval refused; no publication authorized.", file=sys.stderr)
        sys.exit(1)
