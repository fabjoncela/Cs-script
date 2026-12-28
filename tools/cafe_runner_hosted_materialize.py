"""Materialize ONLY the exact independently reviewed numeric .18 build into fresh scratch.
No release mutation, operation authority, operator-selected artifact or fallback.
"""
import importlib.util
import os
import re
from pathlib import Path
import subprocess
import sys

spec = importlib.util.spec_from_file_location("retained_review", Path(__file__).with_name("Get-CafeRunner018RetainedReview.py"))
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)
RECEIPT = "e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd"


def materialize(raw, candidate, receipt):
    files = review.archive_bytes(raw)
    approved = review.receipt_bytes()
    review.require(review.sha(approved) == RECEIPT, "receipt-pin")
    review.require(candidate.is_dir() and not any(candidate.iterdir()) and not receipt.exists(), "scratch-closure")
    for name, data in files.items():
        with (candidate / name).open("xb") as handle:
            handle.write(data)
    with receipt.open("xb") as handle:
        handle.write(approved)
    review.require(set(p.name for p in candidate.iterdir()) == set(review.PINS), "scratch-closure")


def get_authenticated(gh, endpoint):
    result = subprocess.run([str(gh), "api", "--hostname", "github.com", "--method", "GET", "-H",
                             "X-GitHub-Api-Version: 2022-11-28", f"repos/{review.REPO}/{endpoint}"],
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            timeout=30, check=False)
    review.require(result.returncode == 0 and len(result.stdout) <= 2 * 1024 * 1024, "provider-read")
    return review.unique_json(result.stdout)


# These are the complete compilation inputs in the original reviewed source.
BUILD_INPUTS = {
    "web-runner/Build-WebRunner.ps1": "a6f10b652438632ab48dd57c10560cc1997a859d",
    "web-runner/CafeLauncherWebRunner.cs": "4c29122fdb30efd6641268035759ae985c17251a",
    "web-runner/CafeLauncherWebRunner.manifest": "bfab38be79ebb289937c031332da6dba5dca3737",
}


def verify_lineage(get, publisher_source):
    review.require(type(publisher_source) is str and re.fullmatch(r"[a-f0-9]{40}", publisher_source), "publisher-source")
    relation = get(f"compare/{review.SOURCE}...{publisher_source}?per_page=1")
    review.require(type(relation) is dict and relation.get("status") in ("ahead", "identical") and
                   review.matches(relation.get("merge_base_commit"), {"sha": review.SOURCE}), "candidate-source-ancestry")
    # Compare exact current main tree blob identities, not a truncated changed
    # files list; publication cannot silently omit a later Runner source edit.
    for path, blob in BUILD_INPUTS.items():
        row = get(f"contents/{path}?ref={publisher_source}")
        review.require(review.matches(row, {"type": "file", "path": path, "sha": blob}), "candidate-build-input-changed")


def acquire(gh, root, scratch, publisher_source):
    review.verify_trust(gh, root)
    verify_lineage(lambda endpoint: get_authenticated(gh, endpoint), publisher_source)
    inventory = get_authenticated(gh, f"actions/runs/{review.RUN}/artifacts?per_page=100")
    review.require(review.matches(inventory, {"total_count": 1}) and type(inventory.get("artifacts")) is list and
                   len(inventory["artifacts"]) == 1 and review.matches(inventory["artifacts"][0], {"id": review.ARTIFACT,
                   "name": review.ARTIFACT_NAME, "size_in_bytes": review.ARCHIVE_BYTES, "digest": "sha256:" + review.ARCHIVE_SHA,
                   "expired": False}), "artifact-inventory")
    review.verify_provider(get_authenticated(gh, f"actions/runs/{review.RUN}"), get_authenticated(gh, f"actions/runs/{review.RUN}/jobs?filter=all&per_page=100"),
                           get_authenticated(gh, f"actions/artifacts/{review.ARTIFACT}"))
    archive = scratch / "numeric.zip"
    with archive.open("xb") as output:
        result = subprocess.run([str(gh), "api", "--hostname", "github.com", "--method", "GET",
                                 f"repos/{review.REPO}/actions/artifacts/{review.ARTIFACT}/zip"],
                                stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.DEVNULL,
                                timeout=60, check=False)
    review.require(result.returncode == 0, "numeric-download")
    with archive.open("rb") as stream:
        raw = stream.read(review.ARCHIVE_BYTES + 1)
    materialize(raw, scratch / "candidate", scratch / "receipt.json")
    review.verify_trust(gh, root)


def main():
    try:
        e = os.environ
        fixed = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_REPOSITORY": review.REPO,
                 "GITHUB_REF": "refs/heads/main", "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_ACTOR": "github-actions[bot]",
                 "GITHUB_ACTOR_ID": "41898282", "GITHUB_TRIGGERING_ACTOR": "github-actions[bot]", "GITHUB_RUN_ATTEMPT": "1",
                 "GITHUB_WORKFLOW_REF": review.REPO + "/.github/workflows/web-runner-retained-publish.yml@refs/heads/main",
                 "CAFE_RUNNER_PUBLISH_ENABLED": "true", "CAFE_RUNNER_APPROVED_RECEIPT_SHA256": RECEIPT,
                 "CAFE_RUNNER_DISPATCH_RECEIPT": RECEIPT}
        review.require(all(e.get(k) == v for k, v in fixed.items()) and len(sys.argv) == 2, "hosted-identity")
        scratch = Path(sys.argv[1])
        review.require(scratch.is_absolute() and scratch.parent == Path(e["RUNNER_TEMP"]) and
                       scratch.name.startswith("CafeRunner018Protected-") and scratch.is_dir(), "scratch-path")
        acquire(scratch / "trust" / "gh.exe", scratch / "trust" / "trusted-root.jsonl", scratch, e["GITHUB_SHA"])
    except (review.Refused, OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        print("Runner retained acquisition refused: " + (str(exc) if type(exc) is review.Refused else "input-or-provider"))
        return 1
    print("Exact numeric .18 retained artifact materialized; no publication authority.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
