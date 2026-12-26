"""Disarmed manual-pilot receipt review. No workflow, install, or publication."""
import json
import re

from cafe_core_plan_sync_review import CORE, SETUP, bound_build_review
from cafe_routine_releases import SHA, REPO

HEX = re.compile(r"[a-f0-9]{64}")
FIXED_KEYS = {"status", "schema", "proposal", "candidate"}
CANDIDATE_KEYS = {
    "tag", "source", "runId", "artifactId", "artifactSha256",
    "manifestSha256", "runtimeSha256", "proofSha256",
    "setupArtifactId", "setupArtifactSha256", "setupSha256", "setupProofSha256",
}
INNER_KEYS = {"manifestSha256", "runtimeSha256", "proofSha256", "setupSha256", "setupProofSha256"}


def read_receipt(raw):
    """Reject duplicate keys, extra properties, coercions and oversized input."""
    if not isinstance(raw, str) or len(raw.encode("utf-8")) > 16384:
        raise ValueError("Invalid closed manual review receipt")
    def unique(items):
        output = {}
        for key, value in items:
            if key in output:
                raise ValueError("Duplicate manual review key")
            output[key] = value
        return output
    row = json.loads(raw, object_pairs_hook=unique)
    if not isinstance(row, dict) or set(row) != FIXED_KEYS or row["status"] != "CoreOwnerManualPilotReviewOnly" or type(row["schema"]) is not int or row["schema"] != 1:
        raise ValueError("Unexpected closed manual pilot receipt")
    c = row["candidate"]
    if not isinstance(c, dict) or set(c) != CANDIDATE_KEYS:
        raise ValueError("Unexpected candidate receipt shape")
    if not isinstance(c["tag"], str) or not isinstance(c["source"], str) or not SHA.fullmatch(c["source"]):
        raise ValueError("Invalid fixed candidate identity")
    for key in ("runId", "artifactId", "setupArtifactId"):
        if type(c[key]) is not int or not 0 < c[key] < 2**63:
            raise ValueError("Invalid exact archive identity")
    for key in INNER_KEYS | {"artifactSha256", "setupArtifactSha256"}:
        if not isinstance(c[key], str) or not HEX.fullmatch(c[key]):
            raise ValueError("Invalid reviewed artifact hash")
    return row


def review_closed_receipt(api, raw, env, head, verify_plan):
    """Compare one independently source-reviewed row with fresh exact evidence.

    The row is a review proposal only. A future reviewed integration must read
    it from one fixed committed path, bind the exact reviewed workflow SHA,
    independently verify inner proofs and bytes, and forward it to both native
    supervised pilot processes. This module deliberately does none of those.
    """
    if (env.get("GITHUB_ACTIONS") != "true" or env.get("GITHUB_REPOSITORY") != REPO
        or env.get("GITHUB_EVENT_NAME") != "workflow_dispatch" or env.get("GITHUB_REF") != "refs/heads/main"
        or env.get("GITHUB_ACTOR") != "fabjoncela" or env.get("GITHUB_TRIGGERING_ACTOR") != "fabjoncela"
        or env.get("GITHUB_RUN_ATTEMPT") != "1"):
        raise ValueError("Only genuine first owner manual review selection")
    row = read_receipt(raw)
    c = row["candidate"]
    version = env.get("CORE_VERSION", "")
    source = env.get("CORE_SOURCE", "")
    run = env.get("CORE_BUILD_RUN", "")
    if (c["tag"], c["source"], str(c["runId"])) != (CORE + version, source, run):
        raise ValueError("Owner dispatch differs from reviewed candidate")
    bound = bound_build_review(api, version, source, run, head, row["proposal"], verify_plan)
    if bound["artifacts"] != {
        "runtime": {"id": c["artifactId"], "sha256": c["artifactSha256"]},
        "setup": {"id": c["setupArtifactId"], "sha256": c["setupArtifactSha256"]},
    }:
        raise ValueError("Reviewed outer archives changed")
    prior = bound["prior"]
    # Existing Windows prior verification compares each downloaded asset hash
    # to exactly these immutable API pins; keep IDs/sizes in bound review too.
    prior_pins = {tag: {name: asset["sha256"] for name, asset in entry["assets"].items()}
                  for tag, entry in prior["releases"].items()}
    if set(prior_pins) != {CORE + prior["version"], SETUP + prior["version"]}:
        raise ValueError("Invalid prior release pair")
    return {"status": "ManualCorePilotReceiptReviewOnlyNeedsNativeProofAndAuthority",
            "schema": 1, "candidate": c, "priorPins": prior_pins, "bound": bound}
