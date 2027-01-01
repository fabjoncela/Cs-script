"""Offline fixtures: no network, release write, credential or local paired-device read."""
import copy
import json
import unittest
from unittest.mock import patch
from subprocess import CompletedProcess
from datetime import datetime, timezone

import cafe_release_dashboard as d
from test_component_versions import FakeAPI, run, release, set_run_evidence, SHA, REPO, DIGEST
from test_cafe_managed_fixture_gate import sharded_jobs

HOME = next(c for c in d.COMPONENTS if c.key == "home")
CONTROLLER = next(c for c in d.COMPONENTS if c.key == "controller")
CENTER = next(c for c in d.COMPONENTS if c.key == "center")
CORE = next(c for c in d.COMPONENTS if c.key == "core")


def exact(api, component=HOME, version="2026.12.29.1", run_id=100, **overrides):
    row = run(component.build, version, run_id, updated_at="2026-12-29T00:00:00Z", **overrides)
    set_run_evidence(api, component.build, row)
    api.data[f"compare/{SHA}...main"]["merge_base_commit"] = {"sha": SHA}
    api.page(f"actions/runs/{run_id}/attempts/1/jobs", sharded_jobs(component.key == "core", candidate_steps=component.build.required_steps), "jobs")
    return row


class DashboardTests(unittest.TestCase):
    def test_green_aggregate_skipped_candidate_is_not_a_build(self):
        api = FakeAPI(); row = exact(api)
        jobs = api.data["actions/runs/100/attempts/1/jobs?per_page=100&page=1"]["jobs"]
        next(j for j in jobs if j["name"] == "candidate")["conclusion"] = "skipped"
        out = d.candidate(api, HOME, [row])
        self.assertEqual(out["state"], "CandidateSkipped")
        self.assertNotIn("artifact_id", out)

    def test_candidate_requires_full_exact_gate_artifact_and_source(self):
        for defect, state in ((None, "VerifiedBuildMetadata"), ("shard", "FixtureEvidenceNotVerified"),
                ("attempt", "CandidateStepsNotVerified"), ("artifact", "ArtifactEvidenceNotVerified"),
                ("tag", "TagSourceMismatch"), ("lineage", "ReviewLineageNotVerified")):
            api = FakeAPI(); row = exact(api)
            jobs = api.data["actions/runs/100/attempts/1/jobs?per_page=100&page=1"]["jobs"]
            if defect == "shard": jobs[1]["conclusion"] = "failure"
            if defect == "attempt": next(j for j in jobs if j["name"] == "candidate")["run_attempt"] = 2
            if defect == "artifact": api.data["actions/runs/100/artifacts?per_page=100&page=1"]["artifacts"][0]["digest"] = "bad"
            if defect == "tag": api.data[f"git/ref/tags/{row['head_branch']}"]["object"]["sha"] = "a" * 40
            if defect == "lineage": api.data[f"compare/{SHA}...main"]["merge_base_commit"]["sha"] = "a" * 40
            out = d.candidate(api, HOME, [row]); self.assertEqual(out["state"], state)
            self.assertEqual("artifact_id" in out, defect is None)

    def test_routine_or_center_status_only_not_misclassified_and_latest_kept(self):
        api = FakeAPI(); old = exact(api, version="2026.12.28.5", run_id=99)
        fresh = exact(api, status="in_progress", conclusion=None)
        other = dict(fresh, id=101, display_title="Center status-only review cafe-github-home-v2026.12.29.1")
        fork = dict(fresh, id=102, head_repository={"full_name": "fork/project", "id": 999})
        out = d.candidate(api, HOME, [old, fresh, other, fork])
        self.assertEqual((out["version"], out["run_id"], out["state"]), ("2026.12.29.1", 100, "InProgress"))
        self.assertNotIn("artifact_id", out)

    def test_previous_controller_does_not_make_current_runtime_build_controller(self):
        api = FakeAPI(); old = exact(api, CONTROLLER, "2026.12.27.4", 90)
        new = exact(api, HOME, "2026.12.29.1", 101)
        current = d.candidate(api, CONTROLLER, [new, old])
        self.assertEqual(current["state"], "CandidateStepsNotVerified")
        previous = d.previous_independent_build(api, CONTROLLER, [new, old], current)
        self.assertEqual((previous["version"], previous["state"]), ("2026.12.27.4", "VerifiedBuildMetadata"))

    def test_independent_center_history_keeps_candidate_and_old_proof_separate(self):
        api = FakeAPI()
        old = run(CENTER.build, "2026.12.28.3", 90, updated_at="2026-12-29T00:00:00Z")
        set_run_evidence(api, CENTER.build, old)
        api.data[f"compare/{SHA}...main"]["merge_base_commit"] = {"sha": SHA}
        key = "actions/runs/90/attempts/1/jobs?per_page=100&page=1"
        for job in api.data[key]["jobs"]:
            job["run_attempt"] = 1
        new = run(CENTER.build, "2026.12.29.1", 101, updated_at="2026-12-29T00:00:00Z",
                  status="in_progress", conclusion=None)
        home = exact(api, HOME, "2026.12.29.5", 102)
        current = d.candidate(api, CENTER, [new, old, home])
        self.assertEqual((current["version"], current["state"]), ("2026.12.29.1", "InProgress"))
        previous = d.previous_independent_build(api, CENTER, [new, old, home], current)
        self.assertEqual((previous["version"], previous["state"]), ("2026.12.28.3", "VerifiedBuildMetadata"))
        self.assertNotIn("artifact_id", current)
        api.page("releases", [])
        with patch.object(d, "recent_runs", side_effect=lambda _, workflow: [new, old] if workflow == CENTER.build.workflow else []), \
             patch.object(d, "runner_candidate", return_value=d.unknown()):
            report = d.collect(api, datetime(2026, 12, 29, tzinfo=timezone.utc))
        row = next(r for r in report["components"] if r["component"] == "center")
        self.assertEqual(row["candidate"], current)
        self.assertEqual(row["last_verified_build"], previous)
        self.assertEqual(row["installed"]["state"], "Unknown")
        self.assertEqual(row["published"]["state"], "Unknown")
        line = next(l for l in d.markdown(report).splitlines() if l.startswith("| Control Center |"))
        self.assertIn("last verified: [2026.12.28.3 Verified Build Metadata]", line)
        self.assertEqual(d.previous_independent_build(api, CENTER, [new, home], current)["state"], "Unknown")
        next(j for j in api.data[key]["jobs"] if j["name"] == "candidate")["run_attempt"] = 2
        self.assertEqual(d.previous_independent_build(api, CENTER, [new, old, home], current)["state"], "Unknown")

    def test_promotion_waiting_requires_exact_environment_and_actual_owner(self):
        base = run(HOME.build, "2026.12.29.1", 100, head_branch="main", path=".github/workflows/" + HOME.promotion,
                   display_title="Promote Cafe Home 2026.12.29.1", status="waiting", conclusion=None)
        api = FakeAPI()
        pending = {"environment": {"name": HOME.environment}, "reviewers": [{"type": "User", "reviewer": {"login": "fabjoncela", "id": 99296979}}]}
        api.page("actions/runs/100/attempts/1/jobs", [{"name": "promote", "run_attempt": 1, "status": "waiting", "conclusion": None}], "jobs")
        for rows, ready in (([pending], True), ([], False), ([dict(pending, reviewers=[])], False),
                ([dict(pending, environment={"name": "wrong"})], False)):
            api.data["actions/runs/100/pending_deployments"] = rows
            out = d.promotion(api, HOME, [base])
            self.assertEqual(out.get("review_url") is not None, ready)
            self.assertEqual("AwaitingProtectedReview" == out["state"], ready)
            self.assertNotIn("reviewers", out); self.assertNotIn("source", out)
        succeeded = dict(base, status="completed", conclusion="success")
        api.page("actions/runs/100/attempts/1/jobs", [{"name": "promote", "run_attempt": 1, "status": "completed", "conclusion": "success"}], "jobs")
        self.assertEqual(d.promotion(api, HOME, [succeeded])["state"], "PromotionRunSucceeded")
        api.page("actions/runs/100/attempts/1/jobs", [{"name": "promote", "run_attempt": 1, "status": "completed", "conclusion": "skipped"}], "jobs")
        self.assertEqual(d.promotion(api, HOME, [succeeded])["state"], "PromotionJobSkipped")
        api.page("actions/runs/100/attempts/1/jobs", [{"name": "promote", "run_attempt": 2, "status": "completed", "conclusion": "success"}], "jobs")
        self.assertEqual(d.promotion(api, HOME, [succeeded])["state"], "UnknownPromotionJobEvidence")
        self.assertEqual(d.promotion(api, HOME, [dict(base, display_title="evil|prompt")])["state"], "Unknown")

    def test_runner_dispatch_failure_separate_from_no_child_or_review(self):
        runner = next(c for c in d.COMPONENTS if c.key == "runner")
        actual_owner = {"login": "fabjoncela", "id": 99296979}
        run_row = run(HOME.build, "2026.12.29.1", 190, head_branch="main",
                      path=".github/workflows/" + d.RUNNER_DISPATCH,
                      display_title=d.RUNNER_DISPATCH_TITLE, status="completed", conclusion="failure",
                      actor=actual_owner, triggering_actor=actual_owner)
        api = FakeAPI()
        job = {"name": "dispatch", "run_attempt": 1, "status": "completed", "conclusion": "failure",
               "steps": [{"name": d.RUNNER_DISPATCH_STEP, "status": "completed", "conclusion": "failure"}]}
        api.page("actions/runs/190/attempts/1/jobs", [job], "jobs")
        dispatcher = d.runner_dispatcher(api, [run_row])
        self.assertEqual(dispatcher["state"], "DispatcherStepFailed")
        self.assertTrue(dispatcher["url"].endswith("/190"))
        self.assertEqual(d.promotion(api, runner, [])["state"], "Unknown")
        self.assertNotIn("review_url", dispatcher)
        self.assertNotIn("steps", dispatcher)
        self.assertEqual(d.runner_dispatcher(api, [dict(run_row, actor={"login": "stranger"})])["state"], "Unknown")
        self.assertEqual(d.runner_dispatcher(api, [dict(run_row, run_attempt=2)])["state"], "Unknown")
        api.page("actions/runs/190/attempts/1/jobs", [dict(job, run_attempt=2)], "jobs")
        self.assertEqual(d.runner_dispatcher(api, [run_row])["state"], "DispatcherFailed")

    def test_published_metadata_never_claims_install_and_rejects_bad_source(self):
        api = FakeAPI(); item = release(d.versions.HOME, "2026.12.28.5", id=123)
        tag = item["tag_name"]; api.data[f"git/ref/tags/{tag}"] = {"ref": "refs/tags/" + tag, "object": {"type": "commit", "sha": SHA}}
        out = d.published(api, [item], d.versions.HOME)
        self.assertEqual(out["state"], "PublishedImmutableMetadata")
        self.assertEqual(out["source"], SHA)
        self.assertEqual(d.published(api, [dict(item, draft=True)], d.versions.HOME)["state"], "Unknown")
        api.data[f"git/ref/tags/{tag}"] = None
        self.assertEqual(d.published(api, [item], d.versions.HOME)["state"], "Unknown")

    def test_bounded_readonly_metadata_and_json_projection(self):
        api = FakeAPI()
        workflows = {c.build.workflow for c in d.COMPONENTS if c.build} | {c.promotion for c in d.COMPONENTS if c.promotion} | {d.RUNNER_DISPATCH}
        for wf in workflows:
            api.data[f"actions/workflows/{wf}/runs?event=workflow_dispatch&per_page={d.RECENT}&page=1"] = {"workflow_runs": []}
        api.page("releases", [])
        with patch.object(d, "runner_candidate", return_value=d.unknown()):
            report = d.collect(api, datetime(2026, 12, 29, tzinfo=timezone.utc))
        self.assertEqual(report["checked_at"], "2026-12-29T00:00:00Z")
        self.assertEqual(len(report["components"]), 7)
        self.assertTrue(all(row["installed"]["state"] == "Unknown" for row in report["components"]))
        self.assertIn("| Component | Candidate | Promotion | Published | Installed |", d.markdown(report))
        self.assertTrue(json.loads(json.dumps(report))["schema"] == 1)
        self.assertTrue(all("download" not in path and "secrets" not in path for path in api.calls))

    def test_hosted_summary_is_independent_readonly_and_manual_only_skips_sync(self):
        from pathlib import Path
        workflow = (Path(__file__).resolve().parents[1] / ".github/workflows/sync-component-versions.yml").read_text()
        dispatch, jobs = workflow.split("\njobs:\n", 1)
        self.assertIn("dashboard_only:\n", dispatch)
        self.assertIn("type: boolean\n        default: false", dispatch)
        sync, summary = jobs.split("\n  dashboard-summary:\n", 1)
        self.assertIn("(github.event_name != 'workflow_dispatch' || !inputs.dashboard_only)", sync)
        self.assertNotIn("dashboard_only", summary)
        sync_guard = sync.split("  sync:\n", 1)[1].split("    if: >-\n", 1)[1].split("    runs-on:", 1)[0]
        summary_guard = summary.split("    if: >-\n", 1)[1].split("    runs-on:", 1)[0]
        self.assertEqual(sync_guard.replace("      (github.event_name != 'workflow_dispatch' || !inputs.dashboard_only) &&\n", ""), summary_guard)
        self.assertIn("permissions:\n      contents: read\n      actions: read", summary)
        self.assertIn("ref: main\n          fetch-depth: 1\n          persist-credentials: false", summary)
        self.assertIn('run: python3 -B tools/cafe_release_dashboard.py >> "$GITHUB_STEP_SUMMARY"', summary)
        for forbidden in ("contents: write", "needs:", "environment:", "git push", "secrets.", "gh release"):
            self.assertNotIn(forbidden, summary)

    def test_actual_command_is_fixed_get_and_errors_do_not_expose_secret(self):
        return_value = CompletedProcess([], 1, "", "token=SHOULD_NOT_LEAK")
        with patch.object(d.subprocess, "run", return_value=return_value) as mock:
            with self.assertRaisesRegex(RuntimeError, "^GitHub metadata unavailable$"):
                d.ReadOnlyGitHub().get("releases?per_page=100&page=1")
            command = mock.call_args.args[0]
            self.assertEqual(command[:6], ["gh", "api", "--hostname", "github.com", "--method", "GET"])
            self.assertEqual(command[6], "repos/fabjoncela/Cs-script/releases?per_page=100&page=1")
            self.assertEqual(mock.call_args.kwargs["timeout"], 20)
        with self.assertRaises(ValueError):
            d.ReadOnlyGitHub().get("../other")


if __name__ == "__main__":
    unittest.main()
