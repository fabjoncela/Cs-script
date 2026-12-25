"""Read-only fresh immutable-release receipt after the Core reviewer gate.

The publisher remains in cafe-core-production. A fixed, secret-isolated
child workflow in cafe-home-production provides only a bounded verdict.
No credential crosses between environments.
"""
import datetime as dt
import hashlib
import io
import json
import os
import re
import secrets
import subprocess
import sys
import time
import zipfile
from pathlib import Path

REPO = "fabjoncela/Cs-script"
WORKFLOW = "cafe-core-post-approval-lock.yml"
CHILD = ".github/workflows/" + WORKFLOW
PARENTS = {
    ".github/workflows/cafe-core-github-promote.yml",
    ".github/workflows/cafe-core-repair6-promote.yml",
}
ARTIFACT = "core-post-approval-lock"
LEAF = "lock-receipt.json"


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def gh(*args, env=None):
    return subprocess.run(["gh", *args], check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, env=env, timeout=30).stdout


def api(path, env=None):
    return json.loads(gh("api", "--hostname", "github.com", "repos/" + REPO + "/" + path, env=env))


def pin(run_id, attempt, sha, nonce):
    require(re.fullmatch(r"[1-9][0-9]{0,19}", run_id), "Invalid parent run")
    require(re.fullmatch(r"[1-9][0-9]{0,8}", attempt), "Invalid parent attempt")
    require(re.fullmatch(r"[a-f0-9]{40}", sha), "Invalid parent SHA")
    require(re.fullmatch(r"[a-f0-9]{32}", nonce), "Invalid request nonce")
    return {"parentRunId": int(run_id), "parentAttempt": int(attempt),
            "sourceSha": sha, "nonce": nonce}


def validate_parent(p, run, jobs, approvals):
    require(run["id"] == p["parentRunId"] and run["run_attempt"] == p["parentAttempt"]
            and run["head_sha"] == p["sourceSha"] and run["head_branch"] == "main"
            and run["path"] in PARENTS and run["event"] == "workflow_dispatch"
            and run["repository"]["full_name"] == REPO
            and run["head_repository"]["full_name"] == REPO and run["status"] == "in_progress",
            "Unexpected parent promotion run")
    promote = [j for j in jobs if j["name"] == "promote"]
    require(len(promote) == 1 and promote[0]["status"] == "in_progress"
            and promote[0]["run_attempt"] == p["parentAttempt"],
            "Protected promotion job has not started")
    require(any(a.get("state") == "approved" and
                any(e.get("name") == "cafe-core-production" for e in a.get("environments", []))
                for a in approvals), "Required Core reviewer approval missing")


def check_parent(p):
    rid, attempt = p["parentRunId"], p["parentAttempt"]
    validate_parent(p, api(f"actions/runs/{rid}"),
                    api(f"actions/runs/{rid}/attempts/{attempt}/jobs")["jobs"],
                    api(f"actions/runs/{rid}/approvals"))


def title(p):
    return f"Core lock {p['parentRunId']} {p['parentAttempt']} {p['nonce']}"


def verify_child(run, p):
    require(run["path"] == CHILD and run["event"] == "workflow_dispatch"
            and run["head_branch"] == "main" and run["head_sha"] == p["sourceSha"]
            and run["display_title"] == title(p) and run["run_attempt"] == 1
            and run["actor"]["login"] == "github-actions[bot]"
            and run["repository"]["full_name"] == REPO
            and run["head_repository"]["full_name"] == REPO,
            "Unexpected lock-reader workflow run")


def verify_receipt(receipt, p, child_id, now):
    expected = dict(p, schema=1, childRunId=child_id, childAttempt=1, enabled=True)
    check = dict(receipt)
    epoch = check.pop("checkedAt", None)
    require(check == expected and type(epoch) is int and receipt.get("enabled") is True
            and 0 <= now - epoch <= 600, "Fresh lock receipt mismatched or expired")
    return epoch


def child(args):
    p = pin(*args)
    require(os.environ["GITHUB_REPOSITORY"] == REPO and os.environ["GITHUB_REF"] == "refs/heads/main"
            and os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch"
            and os.environ["GITHUB_ACTOR"] == "github-actions[bot]"
            and os.environ["GITHUB_SHA"] == p["sourceSha"]
            and os.environ["GITHUB_RUN_ATTEMPT"] == "1"
            and os.environ["GITHUB_WORKFLOW_REF"] == f"{REPO}/{CHILD}@refs/heads/main",
            "Read-only workflow context mismatch")
    check_parent(p)
    token = os.environ.get("CAFE_IMMUTABILITY_READ_TOKEN")
    require(bool(token), "No existing immutable policy read credential")
    isolated = dict(os.environ, GH_TOKEN=token)
    require(api("immutable-releases", isolated).get("enabled") is True,
            "Repository does not have immutable releases enabled")
    receipt = dict(p, schema=1, childRunId=int(os.environ["GITHUB_RUN_ID"]),
                   childAttempt=1, enabled=True, checkedAt=int(time.time()))
    Path(os.environ["RUNNER_TEMP"], LEAF).write_text(json.dumps(receipt, separators=(",", ":")),
                                                       encoding="utf-8")


def read_archive(archive, digest):
    require(len(archive) <= 65536 and digest ==
            "sha256:" + hashlib.sha256(archive).hexdigest(), "Lock receipt archive digest mismatch")
    with zipfile.ZipFile(io.BytesIO(archive)) as z:
        files = z.infolist()
        require(len(files) == 1 and files[0].filename == LEAF and files[0].file_size <= 4096,
                "Unexpected lock receipt archive inventory")
        return json.loads(z.read(files[0]))


def parent():
    p = pin(os.environ["GITHUB_RUN_ID"], os.environ["GITHUB_RUN_ATTEMPT"],
            os.environ["GITHUB_SHA"], secrets.token_hex(16))
    require(os.environ["GITHUB_REPOSITORY"] == REPO and os.environ["GITHUB_REF"] == "refs/heads/main"
            and os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch"
            and os.environ["GITHUB_WORKFLOW_REF"] in
            {f"{REPO}/{path}@refs/heads/main" for path in PARENTS}, "Promotion context mismatch")
    check_parent(p)
    # No credential other than the protected publisher's ordinary GitHub token
    # is used here. The child only reads the dedicated Home policy credential.
    gh("workflow", "run", WORKFLOW, "--repo", REPO, "--ref", "main",
       "-f", f"parent_run_id={p['parentRunId']}", "-f", f"parent_attempt={p['parentAttempt']}",
       "-f", f"parent_sha={p['sourceSha']}", "-f", f"nonce={p['nonce']}")
    deadline = time.monotonic() + 180
    found = None
    while time.monotonic() < deadline:
        runs = api(f"actions/workflows/{WORKFLOW}/runs?event=workflow_dispatch&branch=main&per_page=30")["workflow_runs"]
        matches = [r for r in runs if r["display_title"] == title(p)]
        require(len(matches) <= 1, "Duplicate lock-reader workflow run")
        if matches:
            found = matches[0]
            verify_child(found, p)
            if found["status"] == "completed":
                require(found["conclusion"] == "success", "Lock-reader failed")
                break
        time.sleep(3)
    require(found is not None and found["status"] == "completed", "Lock-reader timed out")
    rid = found["id"]
    listed = api(f"actions/runs/{rid}/artifacts?name={ARTIFACT}")
    require(listed["total_count"] == 1 and len(listed["artifacts"]) == 1, "Unexpected lock receipt count")
    artifact = listed["artifacts"][0]
    require(artifact["name"] == ARTIFACT and artifact["expired"] is False
            and artifact["workflow_run"]["id"] == rid
            and artifact["workflow_run"]["head_sha"] == p["sourceSha"],
            "Unexpected lock receipt provenance")
    raw = gh("api", "--hostname", "github.com", f"repos/{REPO}/actions/artifacts/{artifact['id']}/zip")
    timestamp = verify_receipt(read_archive(raw, artifact["digest"]), p, rid, time.time())
    check_parent(p)
    iso = dt.datetime.fromtimestamp(timestamp, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.0000000+00:00")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        out.write(f"checked-at={iso}\nchecked-at-unix={timestamp}\n")
    print("Fresh post-approval immutable-release policy receipt verified")


if __name__ == "__main__":
    if sys.argv[1:] == ["parent"]:
        parent()
    elif len(sys.argv) == 6 and sys.argv[1] == "child":
        child(sys.argv[2:])
    else:
        raise SystemExit("Fixed invocation required")
