"""Strict read-only identity gate for disposable Core/Control Center acceptance."""
import json
import os
import re
import subprocess

REPO = "fabjoncela/Cs-script"
BASE_SOURCE = "d0f715540e22993ba20dcfc0cc760745d97ca7f1"
BASE_TAGS = {
    "cafe-github-core-v2026.12.24.6": {
        "cafe-core-runtime.manifest.json": "bfba5e496fa6f76fc245fce69835d5ed104a4bb1903fcd2ea89a276e431f01df",
        "cafe-core-runtime.zip": "baeaa8d74891d2db39c4d4534bff63fe975e31e08a98eca69c1cf3c40e638523",
        "runtime-proof.jsonl": "f561b0a4d6584e127fc84833db5bc80e4419653fdb82e2701f15b293d37fa0a5",
    },
    "cafe-github-core-setup-v2026.12.24.6": {
        "cafe-core-setup.zip": "ccfe4d73a7d5e330e7646c714d919c6bbdec6a26a2db1cc26567bbeccc63f09b",
        "core-setup-proof.jsonl": "56b9736e52432c8cc2c4659a10af8564659df532477243e5c3a6c665a18f19c8",
    },
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def decode_receipt(text):
    def pairs(items):
        obj = {}
        for key, value in items:
            require(key not in obj, "Duplicate receipt field")
            obj[key] = value
        return obj
    result = json.loads(text, object_pairs_hook=pairs)
    ints = {"runId", "runAttempt", "artifactId"}
    hashes = {"artifactSha256", "companionSha256", "proofSha256"}
    require(isinstance(result, dict) and set(result) == ints | hashes | {"source", "version"}, "Unexpected receipt shape")
    require(isinstance(result["source"], str) and re.fullmatch(r"[a-f0-9]{40}", result["source"]) and result["source"] != BASE_SOURCE, "Invalid companion source")
    version = result["version"]
    require(isinstance(version, str) and re.fullmatch(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}", version), "Invalid version")
    require(tuple(map(int, version.split("."))) > (2026, 12, 24, 18), "Expected newer Home-family companion")
    for key in ints:
        require(type(result[key]) is int and 0 < result[key] < 2**63, "Invalid numeric receipt field")
    for key in hashes:
        require(isinstance(result[key], str) and re.fullmatch(r"[a-f0-9]{64}", result[key]), "Invalid SHA-256 receipt field")
    return result


def output(*command):
    return subprocess.check_output(command, text=True).strip()


def api(path):
    return json.loads(output("gh", "api", "--hostname", "github.com", path))


def resolve(receipt):
    tag = "cafe-github-home-v" + receipt["version"]
    for source in (BASE_SOURCE, receipt["source"]):
        subprocess.check_call(["git", "merge-base", "--is-ancestor", source, "HEAD"])
    for base_tag, assets in BASE_TAGS.items():
        require(output("git", "rev-parse", "refs/tags/" + base_tag + "^{}") == BASE_SOURCE, "Wrong Core source")
        release = api(f"repos/{REPO}/releases/tags/{base_tag}")
        require(release["tag_name"] == base_tag and release["immutable"] is True and release["prerelease"] is True and release["draft"] is False and release["published_at"], "Core release is not immutable and public")
        require(len(release["assets"]) == len(assets) and {a["name"] for a in release["assets"]} == set(assets), "Wrong Core asset inventory")
        for asset in release["assets"]:
            require(asset["state"] == "uploaded" and asset["digest"] == "sha256:" + assets[asset["name"]], "Wrong public Core asset digest")
    require(output("git", "rev-parse", "refs/tags/" + tag + "^{}") == receipt["source"], "Wrong companion tag source")
    response = subprocess.run(["gh", "api", "--include", "--hostname", "github.com", f"repos/{REPO}/releases/tags/{tag}"], capture_output=True, text=True)
    require(response.returncode != 0 and re.search(r"HTTP(?:/[^ ]+)?\s+404|\(HTTP 404\)", response.stdout + response.stderr), "Companion candidate runtime must remain unpublished")
    run = api(f"repos/{REPO}/actions/runs/{receipt['runId']}")
    require(run["id"] == receipt["runId"] and run["run_attempt"] == receipt["runAttempt"] and run["repository"]["full_name"] == REPO and run["head_repository"]["full_name"] == REPO, "Wrong build run identity")
    require(run["head_sha"] == receipt["source"] and run["head_branch"] == tag and run["event"] == "workflow_dispatch" and run["status"] == "completed" and run["conclusion"] == "success" and run["path"].split("@", 1)[0] == ".github/workflows/cafe-managed-github-release.yml", "Build-only run not verified")
    jobs = api(f"repos/{REPO}/actions/runs/{receipt['runId']}/attempts/{receipt['runAttempt']}/jobs?per_page=100")
    require(jobs["total_count"] == len(jobs["jobs"]), "Incomplete build job inventory")
    for name, conclusion in (("fixtures", "success"), ("candidate", "success"), ("publish-home", "skipped"), ("continue-routine", "skipped")):
        matches = [j for j in jobs["jobs"] if j["name"] == name]
        require(len(matches) == 1 and matches[0]["conclusion"] == conclusion, "Wrong exact build job result")
    listed = api(f"repos/{REPO}/actions/runs/{receipt['runId']}/artifacts?per_page=100")
    require(listed["total_count"] == len(listed["artifacts"]), "Incomplete artifact inventory")
    matches = [a for a in listed["artifacts"] if a["name"] == "cafe-control-center-review-not-installed"]
    require(len(matches) == 1, "Missing or duplicate companion artifact")
    artifact = matches[0]
    require(artifact["id"] == receipt["artifactId"] and artifact["expired"] is False and artifact["digest"] == "sha256:" + receipt["artifactSha256"], "Artifact receipt mismatch")
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        for key, value in {"first_source": BASE_SOURCE, "companion_source": receipt["source"], "companion_version": receipt["version"], "companion_run": receipt["runId"], "companion_artifact": receipt["artifactId"]}.items():
            print(f"{key}={value}", file=stream)


if __name__ == "__main__":
    resolve(decode_receipt(os.environ["CANDIDATE"]))
    print("PASS: exact immutable Core baseline and unpublished companion build artifact identity")
