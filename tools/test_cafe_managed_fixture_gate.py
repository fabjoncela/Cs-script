"""Pin the full pre-shard native test inventory and fail-closed gate semantics."""
import hashlib
from pathlib import Path
import re
import unittest
import cafe_managed_fixture_gate as gate
import cafe_managed_fixture_evidence as evidence

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/cafe-managed-github-release.yml"
NORMAL = ("fixture-center-starter", "fixture-package", "fixture-home-lifecycle")
CORE = "fixture-core-extra"
CORE_SELECTOR = "github.event_name == 'pull_request' || startsWith(github.ref, 'refs/tags/cafe-github-core-v')"


def job(text, name):
    match = re.search(r"^  " + re.escape(name) + r":\n(.*?)(?=^  [a-z][a-z0-9-]*:\n|\Z)", text, re.M | re.S)
    if not match:
        raise AssertionError("Missing job: " + name)
    return match.group(1)


def body(job_text):
    lines = job_text.split("          $ErrorActionPreference='Stop'\n", 1)[1].splitlines()
    return [line.strip() for line in lines if line.startswith("          ")]


def digest(lines):
    return hashlib.sha256(("\n".join(lines)+"\n").encode()).hexdigest()



def sharded_jobs(core=True, center=False, candidate_steps=()):
    def row(name, outcome="success", steps=()):
        return {"name":name,"conclusion":outcome,"status":"completed","run_attempt":1,
                "steps":[{"name":s,"conclusion":"success"} for s in steps]}
    jobs=[row("fixtures",steps=evidence.AGGREGATE)]
    jobs.extend(row(n,"skipped" if n=="fixture-core-extra" and not core else "success",() if n=="fixture-core-extra" and not core else (step,)) for n,step in evidence.SHARDS.items())
    jobs.extend((row("candidate","skipped" if center else "success",candidate_steps),row("center-status-only-candidate","success" if center else "skipped"),row("continue-routine","skipped"),row("publish-home","skipped")))
    return jobs

class GateTests(unittest.TestCase):
    def test_exact_selected_success_and_none_other(self):
        for required, result in (("false", "skipped"), ("true", "success")):
            good = {key: "success" for key in gate.REQUIRED}
            good.update(CORE_EXTRA_REQUIRED=required, CORE_EXTRA_RESULT=result)
            self.assertTrue(gate.accepted(good))
            for key in (*gate.REQUIRED,"CORE_EXTRA_RESULT","CORE_EXTRA_REQUIRED"):
                for wrong in (None,"", "failure", "cancelled", "skipped", "success", "false", "true"):
                    if wrong == good[key]:
                        continue
                    bad = dict(good)
                    if wrong is None:
                        bad.pop(key)
                    else:
                        bad[key] = wrong
                    self.assertFalse(gate.accepted(bad), (key, wrong, required))

    def test_every_preexisting_command_exact(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        normal = []
        for name in NORMAL:
            row = job(text, name)
            self.assertIn("runs-on: windows-2025", row)
            self.assertIn("shell: powershell", row)
            self.assertNotIn("    if:", row)
            self.assertNotIn("continue-on-error", row)
            normal.extend(body(row))
        extra = job(text, CORE)
        self.assertIn("if: " + CORE_SELECTOR, extra)
        self.assertIn("runs-on: windows-2025", extra)
        self.assertNotIn("continue-on-error", extra)
        # Exact flattened command and guard inventories from the prior single
        # job at reviewed main57fb36f. Changing any fixture intentionally needs
        # this independent inventory review rather than silent removal.
        # The reviewed native Center child regression is the sole addition;
        # require it exactly once at the beginning of the package shard and
        # preserve every previous command in its original order.
        added = "& ./launcher/control-center/Test-CafeCenterDurableStatusLaunchRouteReview.ps1"
        self.assertEqual(len(normal),55)
        self.assertEqual(normal.count(added),1)
        self.assertEqual(body(job(text, "fixture-package"))[0],added)
        self.assertEqual(normal[26],added)
        self.assertEqual(digest(normal[:26]+normal[27:]),"7dedba63338a0e732dded2aa475b484c3721570992f1a7b73148c1d9e704efa9")
        self.assertEqual(digest(normal),"e7d1adac49b54edfef040f0281bb09634ee96d81ed36ffb66775ca6ab635fdbb")
        self.assertEqual(len(body(extra)),13)
        self.assertEqual(digest(body(extra)),"dfb6744b9317df524413129c73f9b303c50294cc656838f7fb43f84182359d39")

    def test_historical_and_new_exact_provenance(self):
        historical=[{"name":"fixtures","conclusion":"success","status":"completed","run_attempt":1,"steps":[{"name":evidence.LEGACY_BASE,"conclusion":"success"},{"name":evidence.LEGACY_CORE,"conclusion":"success"}]}]
        self.assertTrue(evidence.verified_managed_fixtures(historical,1,True,historical_attempt=True))
        for core in (True,False):
            self.assertTrue(evidence.verified_managed_fixtures(sharded_jobs(core),1,core))
            for name in (*evidence.SHARDS,"fixtures"):
                missing=[j for j in sharded_jobs(core) if j["name"]!=name]
                self.assertFalse(evidence.verified_managed_fixtures(missing,1,core))
                jobs=sharded_jobs(core);next(j for j in jobs if j["name"]==name)["run_attempt"]=2
                self.assertFalse(evidence.verified_managed_fixtures(jobs,1,core))
                jobs=sharded_jobs(core);next(j for j in jobs if j["name"]==name)["conclusion"]="failure"
                self.assertFalse(evidence.verified_managed_fixtures(jobs,1,core))
            jobs=sharded_jobs(core)+[{"name":"fixture-extra"}]
            self.assertFalse(evidence.verified_managed_fixtures(jobs,1,core))
            jobs=sharded_jobs(core);jobs[0]["steps"][0]["conclusion"]="skipped"
            self.assertFalse(evidence.verified_managed_fixtures(jobs,1,core))
        self.assertFalse(evidence.verified_managed_fixtures(historical+[{"name":"fixture-package","conclusion":"failure"}],1,True))
    def test_historical_aggregate_and_candidate_dependency_closed(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        row = job(text,"fixtures")
        self.assertIn("name: fixtures",row)
        self.assertIn("needs: ["+", ".join((*NORMAL,CORE))+"]",row)
        self.assertIn("if: ${{ always() }}",row)
        self.assertIn("CORE_EXTRA_REQUIRED: ${{ "+CORE_SELECTOR+" }}",row)
        for key, shard in zip((*gate.REQUIRED,"CORE_EXTRA_RESULT"),(*NORMAL,CORE)):
            self.assertIn(key+": ${{ needs."+shard+".result }}",row)
        self.assertIn("run: python3 -B tools/cafe_managed_fixture_gate.py",row)
        self.assertNotIn("continue-on-error",row)
        self.assertNotIn("contents: write",row)
        for name in ("candidate","center-status-only-candidate"):
            self.assertIn("needs: fixtures",job(text,name))

    def test_intentional_core_skip_does_not_suppress_reviewed_direct_dependency(self):
        # Actual Home29.1 run 52410265261 had a green strict aggregate and
        # intentionally skipped Core-only shard, but Actions' implicit
        # success() skipped the candidate transitively. Pin an explicit status
        # function and successful direct dependency in every affected lane,
        # with all pre-existing repo/event/ref/owner/flag guards unchanged.
        text = WORKFLOW.read_text(encoding="utf-8")
        lanes = {
            "center-status-only-candidate": ("fixtures", "github.event_name == 'workflow_dispatch' && inputs.center_status_only && github.repository == 'fabjoncela/Cs-script'"),
            "candidate": ("fixtures", "github.event_name == 'workflow_dispatch' && !inputs.center_status_only && github.repository == 'fabjoncela/Cs-script' && (startsWith(github.ref, 'refs/tags/cafe-github-core-v') || startsWith(github.ref, 'refs/tags/cafe-github-home-v'))"),
            "continue-routine": ("candidate", "github.repository == 'fabjoncela/Cs-script' && github.event_name == 'workflow_dispatch' && github.actor == 'github-actions[bot]' && !inputs.center_status_only && !inputs.publish_home && vars.CAFE_ROUTINE_RELEASES_ENABLED == 'true' && (startsWith(github.ref, 'refs/tags/cafe-github-core-v') || startsWith(github.ref, 'refs/tags/cafe-github-home-v'))"),
            "publish-home": ("candidate", "github.event_name == 'workflow_dispatch' && !inputs.center_status_only && inputs.publish_home && github.repository == 'fabjoncela/Cs-script' && startsWith(github.ref, 'refs/tags/cafe-github-home-v')"),
        }
        for name, (parent, condition) in lanes.items():
            row = job(text, name)
            self.assertIn("needs: " + parent + "\n", row)
            self.assertEqual(re.findall(r"^    if: (.+)$", row, re.M),
                             ["${{ !cancelled() && needs." + parent + ".result == 'success' && " + condition + " }}"])
            self.assertNotIn("continue-on-error", row)
        self.assertIn("environment: cafe-home-production", job(text, "publish-home"))
        # Model the pinned explicit predicate (not a local runner simulation).
        # The aggregate remains the only source of authority and rejects any
        # unexpected skip/failure/missing shard. Direct predecessor failure,
        # cancellation or absence and an overall cancelled workflow all deny.
        for core_required, extra in ((True, "success"), (False, "skipped")):
            good = {k: "success" for k in gate.REQUIRED}
            good.update(CORE_EXTRA_REQUIRED=str(core_required).lower(), CORE_EXTRA_RESULT=extra)
            self.assertTrue(gate.accepted(good))
            for parent, cancelled, lane in (("success", False, True),
                    ("failure", False, True), ("cancelled", False, True),
                    ("skipped", False, True), (None, False, True),
                    ("success", True, True), ("success", False, False)):
                eligible = not cancelled and parent == "success" and lane and gate.accepted(good)
                self.assertEqual(eligible, (parent, cancelled, lane) == ("success", False, True))
        for core in (True, False):
            for center in (True, False):
                rows = sharded_jobs(core=core, center=center)
                self.assertTrue(evidence.verified_managed_fixtures(rows, 1, core))
                self.assertTrue(evidence.exact_job(rows, "center-status-only-candidate" if center else "candidate", 1))
                self.assertTrue(evidence.exact_job(rows, "candidate" if center else "center-status-only-candidate", 1, "skipped"))
                # Historical Home run with candidate skipped cannot supply
                # successful candidate evidence, despite green fixture proof.
                target = next(j for j in rows if j["name"] == ("center-status-only-candidate" if center else "candidate"))
                target["conclusion"] = "skipped"
                self.assertFalse(evidence.exact_job(rows, target["name"], 1))


if __name__ == "__main__":
    unittest.main()
