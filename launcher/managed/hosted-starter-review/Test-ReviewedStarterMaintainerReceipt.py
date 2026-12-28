"""Offline receipt validation/metadata fixture, no GitHub contact or live setup."""
import importlib.util
import json
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

path = Path(__file__).with_name("Resolve-ReviewedStarterMaintainerReceipt.py")
spec = importlib.util.spec_from_file_location("receipt", path)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
r = dict(version="2026.12.24.19", source="a" * 40, homeVersion="2026.12.24.20", homeSource="b" * 40, runId=123, runAttempt=1, artifactId=456, **{name: "c" * 64 for name in m.HASHES})
starter_tag = "cafe-github-starter-v" + r["version"]
home_tag = "cafe-github-home-v" + r["homeVersion"]


def fail(call):
    try:
        call()
    except (ValueError, KeyError):
        return
    raise AssertionError("Unexpected acceptance")


assert m.decode(json.dumps(r)) == r
fail(lambda: m.decode(json.dumps(r)[:-1] + ',"source":"' + r["source"] + '"}'))
for edit in ({"runId": True}, {"artifactId": -1}, {"version": "2026.12.23.1"}, {"proofSha256": "wrong"}, {"source": "bad"}, {"extra": "no"}):
    fail(lambda: m.decode(json.dumps(r | edit)))


def trial(change=""):
    def git(*args):
        return r["source"] if starter_tag in args[1] else r["homeSource"]

    def gh(path):
        if change == "published":
            return SimpleNamespace(returncode=0, stdout="{}", stderr="")
        if change == "quota":
            return SimpleNamespace(returncode=1, stdout="", stderr="(HTTP 403)")
        return SimpleNamespace(returncode=1, stdout="", stderr="(HTTP 404)")

    def api(path):
        if path.endswith("/jobs?per_page=100"):
            jobs = [dict(name=name, conclusion=conclusion) for name, conclusion in (("fixtures", "success"), ("candidate", "success"), ("continue-routine", "skipped"), ("legacy-publish-refused", "skipped"))]
            if change == "legacyjobs":
                jobs = [dict(name="fixtures", conclusion="success"), dict(name="candidate", conclusion="success"), dict(name="publish", conclusion="skipped")]
            if change == "publishjob":
                jobs[2]["conclusion"] = "success"
            return dict(total_count=len(jobs), jobs=jobs)
        if path.endswith("/artifacts?per_page=100"):
            rows = [dict(name="cafe-github-starter-pilot-inputs", id=r["artifactId"], expired=False, digest="sha256:" + r["artifactSha256"])]
            if change == "duplicate":
                rows += rows.copy()
            if change == "digest":
                rows[0]["digest"] = "sha256:" + "f" * 64
            return dict(total_count=len(rows), artifacts=rows)
        return dict(head_sha=("f" * 40 if change == "source" else r["source"]), head_branch=starter_tag, event="workflow_dispatch", run_attempt=r["runAttempt"], status="completed", conclusion="success", path=m.WORKFLOW)

    with patch.object(m, "git", git), patch.object(m, "gh", gh), patch.object(m, "api", api), patch.object(m.subprocess, "check_call", return_value=0):
        return m.verify(r)


assert trial() == r
for case in ("published", "quota", "publishjob", "duplicate", "digest", "source", "legacyjobs"):
    fail(lambda: trial(case))
print("PASS: exact independently pinned build-only receipt shape, tag/run/attempt/jobs/artifact, strict 404 and mismatch refusal; offline fixtures only.")

# Exact historical .23.3 coordinates may use only its original three-job
# fixture/candidate/publish inventory. A nearby legacy run is not accepted.
legacy = r | dict(version="2026.12.23.3", source="a01fc4b92ea37dda5bf5324fbcc933d8219d64e5", runId=51301180534, runAttempt=1, artifactId=17648364868, artifactSha256="ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737")
legacy_tag = "cafe-github-starter-v2026.12.23.3"

def old_api(path):
    if path.endswith("/jobs?per_page=100"):
        return dict(total_count=3, jobs=[dict(name="fixtures", conclusion="success"), dict(name="candidate", conclusion="success"), dict(name="publish", conclusion="skipped")])
    if path.endswith("/artifacts?per_page=100"):
        return dict(total_count=1, artifacts=[dict(name="cafe-github-starter-pilot-inputs", id=legacy["artifactId"], expired=False, digest="sha256:" + legacy["artifactSha256"])])
    return dict(head_sha=legacy["source"], head_branch=legacy_tag, event="workflow_dispatch", run_attempt=1, status="completed", conclusion="success", path=m.WORKFLOW)

with patch.object(m, "git", lambda *a: legacy["source"] if legacy_tag in a[1] else legacy["homeSource"]), patch.object(m, "gh", lambda p: SimpleNamespace(returncode=1, stdout="", stderr="(HTTP 404)")), patch.object(m, "api", old_api), patch.object(m.subprocess, "check_call", return_value=0):
    assert m.verify(legacy) == legacy
    fail(lambda: m.verify(legacy | {"runId": 51301180535}))
print("PASS: exact historical .23.3 original three-job inventory admitted only for independent pinned baseline coordinates.")
