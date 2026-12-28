"""Exact post-publication disposable Runner acceptance evidence, never a release writer."""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import sys

import cafe_runner_hosted_materialize as materialize

review = materialize.review
TAG = "cafelauncher-web-runner-v0.7.18"
PUBLIC = (review.EXE, review.SHA_LIST, review.MANIFEST)


def positive(value):
    return type(value) is int and 0 < value < 2**63


def release_projection(row, release_id):
    review.require(positive(release_id) and review.matches(row, {
        "id": release_id, "tag_name": TAG, "target_commitish": review.SOURCE,
        "immutable": True, "draft": False, "prerelease": False,
    }) and type(row.get("published_at")) is str and
        re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", row["published_at"]) and
        type(row.get("assets")) is list and len(row["assets"]) == 3, "immutable-release")
    assets = {}
    ids = set()
    for name in PUBLIC:
        matches = [asset for asset in row["assets"] if type(asset) is dict and asset.get("name") == name]
        size, digest = review.PINS[name]
        review.require(len(matches) == 1 and positive(matches[0].get("id")) and matches[0]["id"] not in ids and
                       review.matches(matches[0], {"name": name, "state": "uploaded", "size": size,
                         "digest": "sha256:" + digest,
                         "browser_download_url": "https://github.com/" + review.REPO + "/releases/download/" + TAG + "/" + name}),
                       "immutable-asset")
        ids.add(matches[0]["id"])
        assets[name] = {"id": matches[0]["id"], "size": size, "sha256": digest}
    return assets, row["published_at"]


def published_receipt(get, release_id):
    by_id = release_projection(get(f"releases/{release_id}"), release_id)
    by_tag = release_projection(get("releases/tags/" + TAG), release_id)
    latest = release_projection(get("releases/latest"), release_id)
    review.require(by_id == by_tag == latest, "immutable-public-readback")
    tag = get("git/ref/tags/" + TAG)
    review.require(review.matches(tag, {"ref": "refs/tags/" + TAG}) and
                   review.matches(tag.get("object"), {"type": "commit", "sha": review.SOURCE}), "immutable-tag-source")
    return json.dumps({"schema": 1, "version": "0.7.18", "source": review.SOURCE,
                       "releaseId": release_id, "assets": by_id[0],
                       "proofSha256": review.PINS[review.PROOF][1]},
                      separators=(",", ":"), ensure_ascii=True).encode("ascii")


def main():
    e = os.environ
    try:
        fixed = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_REPOSITORY": review.REPO,
                 "GITHUB_REF": "refs/heads/main", "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_ACTOR": "fabjoncela",
                 "GITHUB_ACTOR_ID": "99296979", "GITHUB_TRIGGERING_ACTOR": "fabjoncela", "GITHUB_RUN_ATTEMPT": "1",
                 "GITHUB_WORKFLOW_REF": review.REPO + "/.github/workflows/web-runner-published-018-acceptance.yml@refs/heads/main"}
        review.require(all(e.get(key) == value for key, value in fixed.items()) and len(sys.argv) == 2, "hosted-identity")
        release = e.get("CAFE_RUNNER_ACCEPTANCE_RELEASE_ID", "")
        expected = e.get("CAFE_RUNNER_ACCEPTANCE_RECEIPT_SHA", "")
        review.require(re.fullmatch(r"[1-9][0-9]{0,18}", release) and
                       re.fullmatch(r"[a-f0-9]{64}", expected), "owner-exact-approval")
        scratch = Path(sys.argv[1])
        review.require(scratch.is_absolute() and scratch.parent == Path(e["RUNNER_TEMP"]) and
                       scratch.name.startswith("CafeRunner018Acceptance-") and scratch.is_dir(), "scratch-path")
        gh = scratch / "trust" / "gh.exe"
        root = scratch / "trust" / "trusted-root.jsonl"
        review.verify_trust(gh, root)
        # The owner-provided receipt SHA is compared to ACTUAL authenticated
        # immutable numeric, tag and Latest reads, not caller asset fields.
        receipt = published_receipt(lambda path: materialize.get_authenticated(gh, path), int(release))
        review.require(review.sha(receipt) == expected, "owner-approved-receipt-differs")
        materialize.acquire(gh, root, scratch, e["GITHUB_SHA"])
        with (scratch / "published-receipt.json").open("xb") as out:
            out.write(receipt)
        review.require(published_receipt(lambda path: materialize.get_authenticated(gh, path), int(release)) == receipt,
                       "immutable-public-readback-changed")
    except (review.Refused, OSError, ValueError, KeyError, TypeError) as exc:
        print("Runner published acceptance evidence refused: " + (str(exc) if type(exc) is review.Refused else "input-or-provider"))
        return 1
    print("Exact immutable published acceptance receipt and retained candidate materialized; no action yet.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
