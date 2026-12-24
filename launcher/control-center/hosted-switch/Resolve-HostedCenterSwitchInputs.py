"""Exact immutable build-coordinate review for a disposable two-companion Switch."""
import json
import re
import subprocess

REPO = "fabjoncela/Cs-script"
WORKFLOW = ".github/workflows/cafe-managed-github-release.yml"
ASSET = "cafe-control-center-review-not-installed"
OLD = dict(version="2026.12.24.17", source="e1b31205b7c4f3648d8d0b21d524a42f2368a692",
           run=51657264287, attempt=1, artifact=17796883122, size=16846,
           archive="92b35100458403be2f1e9c2cd111b7b364fe38d954190f0a91a5c35ca88f56cc",
           subject="c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103",
           proof="f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa")
NEW = dict(version="2026.12.24.19", source="a3323f66df81db23c45a3857ba7a2725e009bb72",
           run=51666517423, attempt=1, artifact=17801700544, size=29305,
           archive="f5ac972b430c398c91c34cdfa9f3b2cee36e57980a8fd446e3b7197c25771de3",
           subject="362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be",
           proof="0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", "--hostname", "github.com", path], text=True))


def check_coordinate(spec, lookup):
    tag = "cafe-github-home-v" + spec["version"]
    ref = lookup(f"repos/{REPO}/git/ref/tags/{tag}")
    require(ref["ref"] == "refs/tags/" + tag and ref["object"]["type"] == "commit"
            and ref["object"]["sha"] == spec["source"], "Exact remote tag moved")
    run = lookup(f"repos/{REPO}/actions/runs/{spec['run']}")
    require(run["id"] == spec["run"] and run["run_attempt"] == spec["attempt"]
            and run["repository"]["full_name"] == REPO and run["head_repository"]["full_name"] == REPO,
            "Unexpected exact build identity")
    require(run["head_sha"] == spec["source"] and run["head_branch"] == tag
            and run["path"].split("@", 1)[0] == WORKFLOW and run["event"] == "workflow_dispatch"
            and run["status"] == "completed" and run["conclusion"] == "success", "Exact reviewed build failed")
    jobs = lookup(f"repos/{REPO}/actions/runs/{spec['run']}/attempts/{spec['attempt']}/jobs?per_page=100")
    expected = {"fixtures": "success", "candidate": "success", "publish-home": "skipped"}
    if spec == NEW:
        expected["continue-routine"] = "skipped"
    require(jobs["total_count"] == len(jobs["jobs"]) == len(expected)
            and {j["name"] for j in jobs["jobs"]} == set(expected)
            and all(j["conclusion"] == expected[j["name"]] for j in jobs["jobs"]),
            "Build was not exact build-only")
    listed = lookup(f"repos/{REPO}/actions/runs/{spec['run']}/artifacts?per_page=100")
    require(listed["total_count"] == len(listed["artifacts"]), "Incomplete artifact inventory")
    found = [a for a in listed["artifacts"] if a["name"] == ASSET]
    require(len(found) == 1, "Missing or duplicate companion artifact")
    a = found[0]
    require(a["id"] == spec["artifact"] and a["size_in_bytes"] == spec["size"] and a["expired"] is False
            and a["digest"] == "sha256:" + spec["archive"], "Exact artifact archive mismatch")


def run_review():
    for spec in (OLD, NEW):
        subprocess.check_call(["git", "merge-base", "--is-ancestor", spec["source"], "HEAD"])
        check_coordinate(spec, api)
    response = subprocess.run(["gh", "api", "--include", "--hostname", "github.com",
                               f"repos/{REPO}/releases/tags/cafe-github-home-v{NEW['version']}"],
                              capture_output=True, text=True)
    require(response.returncode != 0 and re.search(r"HTTP(?:/[^ ]+)?\s+404|\(HTTP 404\)",
                                                    response.stdout + response.stderr),
            "New runtime must still be unpublished")
    print("PASS: exact old and new Home-family companion build-only artifact identities")


if __name__ == "__main__":
    run_review()