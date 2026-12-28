"""Negative identity fixtures; no network calls."""
import copy
from importlib import import_module

m = import_module("Resolve-HostedCenterSwitchInputs")


def fixture(spec):
    tag = "cafe-github-home-v" + spec["version"]
    jobs = [{"name": "fixtures", "conclusion": "success"}, {"name": "candidate", "conclusion": "success"},
            {"name": "publish-home", "conclusion": "skipped"}]
    if spec == m.NEW:
        jobs.append({"name": "continue-routine", "conclusion": "skipped"})
    return {
        "tag": {"ref": "refs/tags/" + tag, "object": {"type": "commit", "sha": spec["source"]}},
        "run": {"id": spec["run"], "run_attempt": 1, "repository": {"full_name": m.REPO},
                "head_repository": {"full_name": m.REPO}, "head_sha": spec["source"], "head_branch": tag,
                "path": m.WORKFLOW, "event": "workflow_dispatch", "status": "completed", "conclusion": "success"},
        "jobs": {"total_count": len(jobs), "jobs": jobs},
        "artifacts": {"total_count": 1, "artifacts": [{"name": m.ASSET, "id": spec["artifact"],
            "size_in_bytes": spec["size"], "expired": False, "digest": "sha256:" + spec["archive"]}]},
    }


def check(spec, data):
    def lookup(path):
        return (data["tag"] if "/git/ref/tags/" in path else data["artifacts"] if "artifacts?" in path
                else data["jobs"] if "jobs?" in path else data["run"])
    m.check_coordinate(spec, lookup)


for spec in (m.OLD, m.NEW):
    good = fixture(spec)
    check(spec, good)
    variants = []
    bad = copy.deepcopy(good)
    bad["tag"]["object"]["sha"] = "b"*40
    variants.append(bad)
    for key, value in (("head_sha", "a"*40), ("run_attempt", 2), ("head_branch", "main"), ("conclusion", "failure")):
        bad = copy.deepcopy(good)
        bad["run"][key] = value
        variants.append(bad)
    for key, value in (("id", 1), ("expired", True), ("digest", "sha256:"+"0"*64), ("size_in_bytes", 1)):
        bad = copy.deepcopy(good)
        bad["artifacts"]["artifacts"][0][key] = value
        variants.append(bad)
    bad = copy.deepcopy(good)
    bad["artifacts"]["artifacts"].append(copy.deepcopy(bad["artifacts"]["artifacts"][0]))
    bad["artifacts"]["total_count"] = 2
    variants.append(bad)
    bad = copy.deepcopy(good)
    bad["jobs"]["jobs"][2]["conclusion"] = "success"
    variants.append(bad)
    for bad in variants:
        try:
            check(spec, bad)
        except ValueError:
            continue
        raise AssertionError("wrong receipt accepted")
print("PASS: fixed two-version build and digest identity negative fixtures")