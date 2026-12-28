"""Offline metadata and formatting fixtures; never network, publish or install."""
import copy
import unittest
from test_cafe_managed_fixture_gate import sharded_jobs
from unittest.mock import patch
from subprocess import CompletedProcess
from pathlib import Path

from update_component_versions import (
    BEGIN, END, CORE, SETUP, HOME, WEB, STARTER, CONTROLLER, STARTER_BUILD, CENTER, CENTER_BUILD,
    REPOSITORY, Row, GitHub, build_row, collect_rows, paginate, release_row, replace_block,
    version_key,
)

SHA = "1" * 40
DIGEST = "sha256:" + "2" * 64
REPO = {"id": 123, "full_name": REPOSITORY}


class FakeAPI:
    def __init__(self):
        self.data = {}
        self.calls = []

    def get(self, path):
        self.calls.append(path)
        if path not in self.data:
            raise AssertionError(f"Unexpected API request: {path}")
        return copy.deepcopy(self.data[path])

    def page(self, path, values, key=None):
        sep = "&" if "?" in path else "?"
        self.data[f"{path}{sep}per_page=100&page=1"] = (
            {"total_count": len(values), key: values} if key else values
        )


def release(policy, version, **overrides):
    data = {
        "tag_name": policy.prefix + version, "draft": False, "immutable": policy.immutable,
        "prerelease": not policy.web, "published_at": "2026-12-24T10:00:00Z",
        "assets": [{"name": n, "state": "uploaded", "size": 10, "digest": DIGEST} for n in policy.assets],
    }
    data.update(overrides)
    return data


def run(policy, version, run_id, **overrides):
    data = {
        "head_branch": policy.prefix + version, "head_sha": SHA, "path": ".github/workflows/" + policy.workflow,
        "event": "workflow_dispatch", "status": "completed", "conclusion": "success",
        "id": run_id, "run_attempt": 1, "repository": REPO, "head_repository": REPO,
    }
    data.update(overrides)
    return data


def set_run_list(api, policy, runs):
    api.page(f"actions/workflows/{policy.workflow}/runs?event=workflow_dispatch&status=success", runs, "workflow_runs")


def set_run_evidence(api, policy, r, *, wrong_tag=False, off_main=False, failed_step=False,
                     missing_artifact=False, wrong_binding=False, expired=False, annotated=False):
    tag, sha, run_id = r["head_branch"], r["head_sha"], r["id"]
    tag_sha = "3" * 40
    api.data[f"git/ref/tags/{tag}"] = {
        "ref": "refs/tags/" + tag,
        "object": {"type": "tag", "sha": tag_sha} if annotated else
        {"type": "commit", "sha": "4" * 40 if wrong_tag else sha},
    }
    if annotated:
        api.data[f"git/tags/{tag_sha}"] = {"sha": tag_sha, "object": {"type": "commit", "sha": sha}}
    api.data[f"compare/{sha}...main"] = {
        "status": "diverged" if off_main else "ahead", "behind_by": 1 if off_main else 0,
    }
    required = [{"name": n, "conclusion": "success"} for n in policy.required_steps]
    if failed_step:
        required[-1]["conclusion"] = "skipped"
    api.page(f"actions/runs/{run_id}/attempts/1/jobs", [
        {"name": "fixtures", "status": "completed", "conclusion": "success",
         "steps": [{"name": policy.fixture_step, "conclusion": "success"}]},
        {"name": "candidate", "status": "completed", "conclusion": "success", "steps": required},
    ] + ([{"name": "preflight", "status": "completed", "conclusion": "success",
           "steps": [{"name": policy.preflight_step, "conclusion": "success"}]}]
          if policy.preflight_step else []), "jobs")
    binding = {"id": run_id, "head_sha": sha, "head_branch": tag,
               "repository_id": REPO["id"], "head_repository_id": REPO["id"]}
    if wrong_binding:
        binding["head_repository_id"] = 999
    api.page(f"actions/runs/{run_id}/artifacts", [] if missing_artifact else [{
        "id": run_id + 100, "name": f"{policy.artifact}-{run_id}" if policy.run_scoped_artifact else policy.artifact, "size_in_bytes": 123,
        "digest": DIGEST, "expired": expired, "workflow_run": binding,
    }], "artifacts")


class Versions(unittest.TestCase):
    def test_exact_numeric_families_and_immutable_assets(self):
        good = release(CORE, "2026.12.24.10")
        malformed = release(CORE, "2026.12.24.11")
        malformed["assets"][0]["digest"] = ""
        duplicate = release(CORE, "2026.12.24.12")
        duplicate["assets"][1] = duplicate["assets"][0]
        selected = release_row([
            release(CORE, "2026.12.24.9"), release(CORE, "2026.12.31.99", draft=True),
            release(CORE, "2026.12.24.99", immutable=False), malformed, duplicate,
            release(CORE, "2026.02.30.123"), release(SETUP, "2026.12.24.99"),
            release(CORE, "2026.12.24.011"), release(CORE, "2026.12.24.10-evil"),
            good,
        ], CORE)
        self.assertEqual(selected.version, "2026.12.24.10")
        self.assertTrue(selected.url.endswith(good["tag_name"]))
        self.assertEqual(selected.status, "Published immutable release")
        self.assertIsNone(release_row([release(HOME, "2026.12.24.5", immutable=False)], HOME))
        self.assertIsNone(version_key("cafe-github-core-setup-v2026.12.24.5", CORE.prefix))
        self.assertEqual(release_row([release(WEB, "0.7.9"), release(WEB, "0.7.15"),
                                     release(WEB, "0.7.16", prerelease=True)], WEB).version, "0.7.15")

    def test_verified_build_rejects_bad_newer_evidence(self):
        api = FakeAPI()
        good = run(CONTROLLER, "2026.12.24.9", 9)
        cases = [
            (run(CONTROLLER, "2026.12.24.10", 10, head_sha="a" * 40), {"wrong_binding": True}),
            (run(CONTROLLER, "2026.12.24.11", 11, head_sha="b" * 40), {"missing_artifact": True}),
            (run(CONTROLLER, "2026.12.24.12", 12, head_sha="c" * 40), {"failed_step": True}),
            (run(CONTROLLER, "2026.12.24.13", 13, head_sha="d" * 40), {"off_main": True}),
            (run(CONTROLLER, "2026.12.24.14", 14, head_sha="e" * 40), {"wrong_tag": True}),
        ]
        for candidate, defects in cases:
            set_run_evidence(api, CONTROLLER, candidate, **defects)
        set_run_evidence(api, CONTROLLER, good, annotated=True)
        invalid = [
            run(CONTROLLER, "2026.12.24.15", 15, event="pull_request"),
            run(CONTROLLER, "2026.12.24.16", 16, head_repository={"id": 9, "full_name": "fork/Cs-script"}),
            run(CONTROLLER, "2026.12.24.17", 17, status="in_progress"),
            run(CONTROLLER, "2026.12.24.18", 18, path=".github/workflows/other.yml"),
            run(CONTROLLER, "2026.12.24.19", 19, conclusion="failure"),
            run(CONTROLLER, "2026.12.24.20", 20, head_branch="refs/heads/main"),
        ]
        set_run_list(api, CONTROLLER, [good] + [r for r, _ in cases] + invalid)
        selected = build_row(api, CONTROLLER)
        self.assertEqual(selected.version, "2026.12.24.9")
        self.assertEqual(selected.status, "Verified build-only")
        self.assertTrue(selected.url.endswith("/9"))
        self.assertFalse(any("download" in p or "zip" in p for p in api.calls))

    def test_controller_sharded_build_requires_exact_all_selected_jobs(self):
        api=FakeAPI(); good=run(CONTROLLER,"2026.12.28.6",600)
        set_run_list(api,CONTROLLER,[good]);set_run_evidence(api,CONTROLLER,good)
        path="actions/runs/600/attempts/1/jobs"
        api.page(path,sharded_jobs(False,candidate_steps=CONTROLLER.required_steps),"jobs")
        self.assertEqual(build_row(api,CONTROLLER).version,"2026.12.28.6")
        for defect in ("missing","failed","extra"):
            jobs=sharded_jobs(False,candidate_steps=CONTROLLER.required_steps)
            if defect=="missing":jobs=[j for j in jobs if j["name"]!="fixture-package"]
            elif defect=="failed":next(j for j in jobs if j["name"]=="fixture-package")["conclusion"]="failure"
            else:jobs.append({"name":"fixture-other","conclusion":"success"})
            api.page(path,jobs,"jobs")
            self.assertIsNone(build_row(api,CONTROLLER))
    def test_component_independence_and_starter_release_preferred(self):
        api = FakeAPI()
        api.page("releases", [release(CORE, "2026.12.22.5"), release(SETUP, "2026.12.22.4"),
                              release(HOME, "2026.12.24.9"), release(WEB, "0.7.15")])
        controller = run(CONTROLLER, "2026.12.24.10", 100)
        starter = run(STARTER_BUILD, "2026.12.23.3", 101)
        set_run_list(api, CONTROLLER, [controller])
        set_run_list(api, STARTER_BUILD, [starter])
        set_run_list(api, CENTER_BUILD, [])
        set_run_evidence(api, CONTROLLER, controller)
        set_run_evidence(api, STARTER_BUILD, starter, expired=True)
        rows = collect_rows(api)
        self.assertEqual([r.version for r in rows], [
            "2026.12.22.5", "2026.12.22.4", "2026.12.24.9", "2026.12.24.10", "2026.12.23.3", "—", "0.7.15"])
        self.assertEqual(rows[4].status, "Verified build-only; artifact expired")
        api.page("releases", [release(STARTER, "2026.12.23.4")])
        api.calls.clear()
        rows = collect_rows(api)
        self.assertEqual(rows[4].status, "Published immutable release")
        self.assertEqual(rows[4].version, "2026.12.23.4")
        self.assertFalse(any(STARTER_BUILD.workflow in p for p in api.calls))

    def test_control_center_exact_build_and_refusals(self):
        api = FakeAPI()
        good = run(CENTER_BUILD, "2026.12.24.20", 51668786514)
        set_run_list(api, CENTER_BUILD, [good])
        set_run_evidence(api, CENTER_BUILD, good)
        selected = build_row(api, CENTER_BUILD)
        self.assertEqual(selected.version, "2026.12.24.20")
        self.assertEqual(selected.status, "Verified build-only")
        self.assertTrue(selected.url.endswith("/51668786514"))
        jobs = f"actions/runs/{good['id']}/attempts/1/jobs?per_page=100&page=1"
        artifacts = f"actions/runs/{good['id']}/artifacts?per_page=100&page=1"
        for defect in ("missing-preflight", "proof-skipped", "missing-artifact", "wrong-digest",
                       "wrong-run-name", "wrong-source", "duplicate-artifact"):
            with self.subTest(defect=defect):
                set_run_evidence(api, CENTER_BUILD, good)
                if defect == "missing-preflight":
                    api.data[jobs]["jobs"].pop()
                elif defect == "proof-skipped":
                    api.data[jobs]["jobs"][1]["steps"][2]["conclusion"] = "skipped"
                elif defect == "missing-artifact":
                    api.data[artifacts]["artifacts"].clear()
                elif defect == "wrong-digest":
                    api.data[artifacts]["artifacts"][0]["digest"] = ""
                elif defect == "wrong-run-name":
                    api.data[artifacts]["artifacts"][0]["name"] += "0"
                elif defect == "wrong-source":
                    api.data[artifacts]["artifacts"][0]["workflow_run"]["head_sha"] = "9" * 40
                else:
                    api.data[artifacts]["artifacts"].append(api.data[artifacts]["artifacts"][0])
                self.assertIsNone(build_row(api, CENTER_BUILD))
        set_run_evidence(api, CENTER_BUILD, good, expired=True)
        self.assertEqual(build_row(api, CENTER_BUILD).status, "Verified build-only; artifact expired")

    def test_control_center_release_requires_complete_immutable_independent_pair(self):
        good = release(CENTER, "2026.12.24.20")
        invalid = [release(CENTER, "2026.12.24.21", immutable=False),
                   release(CENTER, "2026.12.24.22", prerelease=False),
                   release(CENTER, "2026.12.24.23", draft=True),
                   release(HOME, "2026.12.24.24"),
                   release(CENTER, "2026.12.24.25", assets=good["assets"][:1])]
        self.assertIsNone(release_row(invalid, CENTER))
        self.assertEqual(release_row(invalid + [good], CENTER).version, "2026.12.24.20")
        api = FakeAPI()
        api.page("releases", [good])
        set_run_list(api, CONTROLLER, [])
        set_run_list(api, STARTER_BUILD, [])
        rows = collect_rows(api)
        self.assertEqual(rows[5].status, "Published immutable release")
        self.assertFalse(any(CENTER_BUILD.workflow in p for p in api.calls))

    def test_no_metadata_is_not_a_claim_of_publication(self):
        api = FakeAPI()
        api.page("releases", [])
        set_run_list(api, CONTROLLER, [])
        set_run_list(api, STARTER_BUILD, [])
        set_run_list(api, CENTER_BUILD, [])
        self.assertTrue(all(r.version == "—" and not r.url for r in collect_rows(api)))

    def test_api_errors_fail_closed_except_deleted_tag(self):
        api = GitHub("trusted-gh")
        response = CompletedProcess([], 1, "", "gh: Not Found (HTTP 404)")
        with patch("update_component_versions.subprocess.run", return_value=response):
            self.assertIsNone(api.get("git/ref/tags/cafe-github-home-v2026.12.24.9"))
            with self.assertRaises(RuntimeError):
                api.get("releases")
        response = CompletedProcess([], 1, "", "rate limited (HTTP 403)")
        with patch("update_component_versions.subprocess.run", return_value=response):
            with self.assertRaises(RuntimeError):
                api.get("git/ref/tags/cafe-github-home-v2026.12.24.9")

    def test_pagination(self):
        api = FakeAPI()
        api.data["releases?per_page=100&page=1"] = [{"i": i} for i in range(100)]
        api.data["releases?per_page=100&page=2"] = [{"i": 100}]
        self.assertEqual(len(paginate(api, "releases")), 101)
        api.data["runs?per_page=100&page=1"] = {"total_count": 1001, "items": []}
        with self.assertRaises(ValueError):
            paginate(api, "runs", "items")

    def test_readme_preserves_portable_marker_and_line_endings(self):
        for nl in ("\n", "\r\n"):
            before = nl.join(["# README", "<!-- BEGIN GENERATED LAUNCHER RELEASE -->",
                              "> Portable launcher release: **2026.12.22.2**.",
                              "<!-- END GENERATED LAUNCHER RELEASE -->", "", BEGIN, "old", END, "", "# Other", ""])
            rows = [Row("Core", "2026.12.22.5", "Published immutable release", "https://example.invalid/")]
            updated = replace_block(before, rows)
            self.assertEqual(updated, replace_block(updated, rows))
            self.assertEqual(before.split(BEGIN)[0], updated.split(BEGIN)[0])
            self.assertEqual(before.split(END)[1], updated.split(END)[1])
            self.assertIn(nl + "| Core |", updated)
            with self.assertRaises(ValueError):
                replace_block(before + BEGIN, rows)
            with self.assertRaises(ValueError):
                replace_block(before.replace(END, "missing"), rows)

    def test_sync_workflow_is_main_only_and_docs_only(self):
        workflow = (Path(__file__).resolve().parent.parent / ".github/workflows/sync-component-versions.yml").read_text(encoding="utf-8")
        self.assertIn("workflow_run:", workflow)
        self.assertIn("github.event_name != 'pull_request'", workflow)
        self.assertIn("if: github.event_name == 'pull_request'", workflow)
        self.assertIn("persist-credentials: false", workflow)
        self.assertIn("github.event.workflow_run.conclusion == 'success'", workflow)
        self.assertIn("github.event.workflow_run.head_repository.full_name == 'fabjoncela/Cs-script'", workflow)
        self.assertIn("ref: main", workflow)
        self.assertIn("Cafe independent Control Center release review", workflow)
        self.assertIn("Review exact independent Control Center promotion", workflow)
        self.assertIn("cafe-github-control-center-v", workflow)
        self.assertIn("git add -- README.md", workflow)
        self.assertIn("[cafe-code-only]", workflow)
        self.assertNotIn("download-artifact", workflow)
        self.assertNotIn("github.event.workflow_run.head_sha", workflow)
        self.assertNotIn("Publish-CafeBatToDrive", workflow)
        self.assertNotIn("Auto-Bump-CafeRelease", workflow)


if __name__ == "__main__":
    unittest.main()