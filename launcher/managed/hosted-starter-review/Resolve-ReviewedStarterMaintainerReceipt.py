"""Reviewed-only receipt resolver for future disposable genuine Starter first-use.
Do not fetch or execute candidate bytes here. The controller independently
verifies the exact artifacts and the future Home setup host must verify its own
controller/runtime proof before passing a held Boot to the maintainer adapter.
"""
import json
import os
import re
import subprocess

REPO = "fabjoncela/Cs-script"
WORKFLOW = ".github/workflows/cafe-starter-github-release.yml"
HOSTED = f"{REPO}/.github/workflows/cafe-starter-reviewed-first-acceptance.yml@refs/heads/main"
STRINGS = {"version", "source", "homeVersion", "homeSource"}
INTS = {"runId", "runAttempt", "artifactId"}
HASHES = {"agentSha256", "artifactSha256", "controllerSha256", "launcherSha256", "manifestSha256", "packageSha256", "proofSha256"}


def require(value, label):
    if not value:
        raise ValueError(label)


def unique(pairs):
    result = {}
    for name, value in pairs:
        require(name not in result, "Duplicate reviewed receipt key")
        result[name] = value
    return result


def decode(raw):
    require(isinstance(raw, str) and len(raw) <= 4096, "Reviewed receipt bound")
    r = json.loads(raw, object_pairs_hook=unique)
    require(isinstance(r, dict) and set(r) == STRINGS | INTS | HASHES, "Unexpected reviewed receipt shape")
    for name in INTS:
        require(type(r[name]) is int and 0 < r[name] < 2**63, "Invalid reviewed run coordinates")
    for name in ("version", "homeVersion"):
        require(isinstance(r[name], str) and re.fullmatch(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}", r[name]), "Invalid version")
    require(tuple(map(int, r["version"].split("."))) > (2026, 12, 23, 1), "Legacy Starter candidate refused")
    for name in ("source", "homeSource"):
        require(isinstance(r[name], str) and re.fullmatch(r"[a-f0-9]{40}", r[name]), "Invalid source")
    for name in HASHES:
        require(isinstance(r[name], str) and re.fullmatch(r"[a-f0-9]{64}", r[name]), "Invalid digest")
    return r


def gh(path):
    return subprocess.run(["gh", "api", "--hostname", "github.com", path], capture_output=True, text=True, check=False, timeout=30)


def api(path):
    result = gh(path)
    require(result.returncode == 0, "Reviewed GitHub metadata unavailable")
    return json.loads(result.stdout, object_pairs_hook=unique)


def git(*args):
    return subprocess.check_output(["git", *args], text=True, timeout=15).strip()


def verify(r):
    starter_tag = "cafe-github-starter-v" + r["version"]
    home_tag = "cafe-github-home-v" + r["homeVersion"]
    for tag, source in ((starter_tag, r["source"]), (home_tag, r["homeSource"])):
        require(git("rev-parse", "refs/tags/" + tag + "^{}") == source, "Reviewed tag source mismatch")
        subprocess.check_call(["git", "merge-base", "--is-ancestor", source, "HEAD"], timeout=15)
    release = gh(f"repos/{REPO}/releases/tags/{starter_tag}")
    require(release.returncode != 0 and re.search(r"HTTP(?:/[^ ]+)?\s+404|\(HTTP 404\)", release.stdout + release.stderr), "Exact Starter review tag must still be unpublished")
    run = api(f"repos/{REPO}/actions/runs/{r['runId']}/attempts/{r['runAttempt']}")
    require(run["head_sha"] == r["source"] and run["head_branch"] == starter_tag and run["event"] == "workflow_dispatch" and run["run_attempt"] == r["runAttempt"] and run["status"] == "completed" and run["conclusion"] == "success" and run["path"].split("@", 1)[0] == WORKFLOW, "Unexpected exact build-only Starter run")
    jobs = api(f"repos/{REPO}/actions/runs/{r['runId']}/attempts/{r['runAttempt']}/jobs?per_page=100")
    require(jobs["total_count"] == len(jobs["jobs"]), "Incomplete build jobs")
    # This retained historical baseline predates the newer workflow job names.
    # Accept its old job inventory only for the independently documented exact
    # build-only baseline (not arbitrary legacy runs or unrecognized jobs).
    legacy = (r["version"], r["source"], r["runId"], r["runAttempt"], r["artifactId"], r["artifactSha256"]) == (
        "2026.12.23.3", "a01fc4b92ea37dda5bf5324fbcc933d8219d64e5", 51301180534, 1, 17648364868,
        "ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737")
    if legacy:
        expected_jobs = (("fixtures", "success"), ("candidate", "success"), ("publish", "skipped"))
    else:
        expected_jobs = (("fixtures", "success"), ("candidate", "success"), ("continue-routine", "skipped"), ("legacy-publish-refused", "skipped"))
    require(len(jobs["jobs"]) == len(expected_jobs), "Unexpected build-only job inventory")
    for name, conclusion in expected_jobs:
        found = [job for job in jobs["jobs"] if job["name"] == name]
        require(len(found) == 1 and found[0]["conclusion"] == conclusion, "Unexpected build-only job result")
    artifacts = api(f"repos/{REPO}/actions/runs/{r['runId']}/artifacts?per_page=100")
    require(artifacts["total_count"] == len(artifacts["artifacts"]), "Incomplete artifact listing")
    found = [a for a in artifacts["artifacts"] if a["name"] == "cafe-github-starter-pilot-inputs"]
    require(len(found) == 1 and found[0]["id"] == r["artifactId"] and found[0]["expired"] is False and found[0]["digest"] == "sha256:" + r["artifactSha256"], "Exact retained Starter artifact mismatch")
    return r


if __name__ == "__main__":
    require(os.environ.get("GITHUB_ACTIONS") == "true" and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted" and os.environ.get("GITHUB_REPOSITORY") == REPO and os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch" and os.environ.get("GITHUB_REF") == "refs/heads/main" and os.environ.get("GITHUB_WORKFLOW_REF") == HOSTED, "Reviewed disposable hosted workflow only")
    # Public release/build coordinates only. Never emit private configuration.
    print(json.dumps(verify(decode(os.environ["STARTER_REVIEWED_RECEIPT"])), separators=(",", ":"), sort_keys=True))
