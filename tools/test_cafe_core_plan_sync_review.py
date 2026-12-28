import copy
import json
import pathlib
import subprocess
import tempfile
import unittest

from cafe_core_plan_sync_review import (BUILD, CORE, SETUP, REQUIRED_STEPS,
    initial_plan_proposal, bound_build_review, verify_reviewed_plan_source)
from cafe_routine_releases import PLAN, REPO, parse_plan
from test_cafe_managed_fixture_gate import sharded_jobs

V = "2027.01.02.2"
OLD = "2027.01.02.1"
SOURCE = "a" * 40
PRIOR = "b" * 40
HEAD = "c" * 40
BASE = "9" * 40
RUN = "123"


class ReadOnlyFixture:
    def __init__(self, head=HEAD, *, staged=True):
        self.head = head
        self.expected_head = head
        self.refs = {CORE + OLD: PRIOR, SETUP + OLD: PRIOR}
        self.ref_rows={}
        self.annotations={}
        self.tags = {CORE + OLD: self.release(CORE + OLD, 1, ["cafe-core-runtime.manifest.json", "cafe-core-runtime.zip", "runtime-proof.jsonl"]),
                    SETUP + OLD: self.release(SETUP + OLD, 2, ["cafe-core-setup.zip", "core-setup-proof.jsonl"])}
        self.run = {"id": int(RUN), "head_branch": CORE + V, "head_sha": SOURCE, "event": "workflow_dispatch", "status": "completed", "conclusion": "success", "run_attempt": 1, "path": ".github/workflows/" + BUILD, "repository": {"full_name": REPO}, "head_repository": {"full_name": REPO}}
        self.runs = [self.run] if staged else []
        self.jobs = [{"name": n, "conclusion": "success", "run_attempt": 1, "steps": [{"name": s, "conclusion": "success"} for s in steps]} for n, steps in REQUIRED_STEPS.items()] + [{"name": "publish-home", "conclusion": "skipped"}]
        self.artifacts = [{"id": i, "name": n, "expired": False, "digest": "sha256:" + (d * 64), "workflow_run": {"id": int(RUN), "head_sha": SOURCE}} for i, n, d in [(5,"cafe-github-runtime-review-not-for-install","d"), (6,"cafe-github-core-setup-not-activated","e")]]
        self.checks = 0

    def release(self, tag, i, names):
        return {"tag_name": tag, "id": i, "immutable": True, "draft": False, "prerelease": True, "published_at": "today", "assets": [{"name": n, "digest": "sha256:" + ("f" * 64), "size": 123, "state": "uploaded"} for n in names]}

    def get(self, path, missing=False):
        if path.startswith("git/ref/tags/"):
            tag = path.removeprefix("git/ref/tags/")
            if tag in self.ref_rows:return copy.deepcopy(self.ref_rows[tag])
            if tag in self.refs: return {"ref": "refs/tags/" + tag, "object": {"type": "commit", "sha": self.refs[tag]}}
            if missing: return None
            raise ValueError("Missing tag")
        if path.startswith("git/tags/"):return copy.deepcopy(self.annotations[path.removeprefix("git/tags/")])
        if path.startswith("releases/tags/"):
            return copy.deepcopy(self.tags[path.removeprefix("releases/tags/")])
        if path == "actions/runs/" + RUN: return self.run
        raise AssertionError("Unexpected read")

    def pages(self, path, field, **query):
        if path == "releases": return copy.deepcopy(list(self.tags.values()))
        if path.endswith("/jobs"): return self.jobs
        if path.endswith("/artifacts"): return self.artifacts
        if path.endswith("/runs"):
            return [r for r in self.runs if all(r.get(k) == query[q]
                    for q,k in (("head_sha","head_sha"),("branch","head_branch"),("event","event")) if q in query)]
        raise AssertionError("Unexpected inventory read")

    def annotate_prior(self,tag=CORE+OLD,annotation="7"*40,source=PRIOR):
        self.ref_rows[tag]={"ref":"refs/tags/"+tag,"object":{"type":"tag","sha":annotation}}
        self.annotations[annotation]={"sha":annotation,"tag":tag,"object":{"type":"commit","sha":source}}
    def assert_plan_current(self):
        self.checks += 1
        if self.head != self.expected_head: raise ValueError("Main moved")

    def post(self, *a, **k):
        raise AssertionError("Read-only review must never write or dispatch")

    def bound(self, verify=lambda *_: True, proposal=None):
        proposal = proposal or initial_plan_proposal(ReadOnlyFixture(BASE, staged=False), V, BASE)
        self.refs[CORE + V] = SOURCE
        return bound_build_review(self, V, SOURCE, RUN, HEAD, proposal, verify)


class CorePlanSyncReviewTests(unittest.TestCase):
    def test_prebuild_proposal_not_authority(self):
        f = ReadOnlyFixture(staged=False)
        p = initial_plan_proposal(f, V, HEAD)
        self.assertEqual(p["plan"], {"schema": 1, "family": "Core", "version": V})
        self.assertEqual(p["prior"]["source"], PRIOR)
        self.assertEqual(p["status"], "CorePlanProposalReviewOnly")
        with self.assertRaises(ValueError): parse_plan(json.dumps(p))
        self.assertEqual(f.checks, 2)
        with self.assertRaises(ValueError): initial_plan_proposal(f, V, BASE)
        f.refs[CORE + V] = SOURCE
        with self.assertRaises(ValueError): initial_plan_proposal(f, V, HEAD)

    def test_prior_pair_missing_partial_stale_or_conflicting(self):
        for change in (lambda f: f.tags.clear(), lambda f: f.tags.pop(SETUP + OLD),
                       lambda f: f.refs.update({SETUP + OLD: SOURCE}),
                       lambda f: f.tags[CORE + OLD].update(immutable=False),
                       lambda f: f.tags[CORE + OLD]["assets"].pop(),
                       lambda f: f.tags.update({CORE + V: f.release(CORE + V, 3, [])}),
                       lambda f: setattr(f, 'head', SOURCE)):
            f = ReadOnlyFixture(staged=False); change(f)
            with self.assertRaises(ValueError): initial_plan_proposal(f, V, HEAD)
        with self.assertRaises(ValueError): initial_plan_proposal(ReadOnlyFixture(), "2027.02.31.1", HEAD)

    def test_exact_annotated_immutable_prior_pinned_in_proposal_and_build(self):
        base=ReadOnlyFixture(BASE, staged=False);base.annotate_prior()
        proposal=initial_plan_proposal(base,V,BASE)
        self.assertEqual(proposal["prior"]["releases"][CORE+OLD]["tagRef"],{
            "ref":"refs/tags/"+CORE+OLD,"type":"tag","objectSha":"7"*40,"source":PRIOR})
        self.assertEqual(proposal["prior"]["releases"][SETUP+OLD]["tagRef"],{
            "ref":"refs/tags/"+SETUP+OLD,"type":"commit","objectSha":PRIOR,"source":PRIOR})
        f=ReadOnlyFixture();f.annotate_prior()
        self.assertEqual(f.bound(proposal=proposal)["prior"],proposal["prior"])
        # Even another annotation object peeling to the same commit is a
        # different exact intent, and is refused rather than silently adopted.
        f.annotate_prior(annotation="8"*40)
        with self.assertRaises(ValueError):f.bound(proposal=proposal)
    def test_annotated_prior_shape_and_immutable_pair_refusal(self):
        for mutate in (
            lambda f:f.ref_rows[CORE+OLD].update(ref="refs/tags/foreign"),
            lambda f:f.annotations["7"*40].update(sha="8"*40),
            lambda f:f.annotations["7"*40].update(tag="foreign"),
            lambda f:f.annotations["7"*40]["object"].update(type="tag"),
            lambda f:f.annotations["7"*40]["object"].update(type="tree"),
            lambda f:f.annotations["7"*40]["object"].update(sha=SOURCE),
            lambda f:f.tags.pop(SETUP+OLD),
            lambda f:f.tags[CORE+OLD].update(draft=True),
            lambda f:f.tags[CORE+OLD].update(immutable=False),
            lambda f:f.tags[CORE+OLD]["assets"].pop(),
        ):
            f=ReadOnlyFixture(staged=False);f.annotate_prior();mutate(f)
            with self.assertRaises(ValueError):initial_plan_proposal(f,V,HEAD)
    def test_bound_exact_build_and_not_publisher_receipt(self):
        f = ReadOnlyFixture(); calls = []
        p = f.bound(lambda *a: calls.append(a) or True)
        self.assertEqual(calls, [(SOURCE, V, HEAD, BASE)] * 2)
        self.assertEqual(p["status"], "CorePlanBuildReviewOnlyNeedsIndependentProofAndPilot")
        self.assertEqual(p["artifacts"], {"runtime": {"id": 5, "sha256": "d"*64}, "setup": {"id": 6, "sha256": "e"*64}})
        self.assertEqual(p["prior"]["releases"][CORE+OLD]["assets"]["runtime-proof.jsonl"]["sha256"], "f"*64)
        with self.assertRaises(ValueError): parse_plan(json.dumps(p))

    def test_bound_new_exact_sharded_build_and_refusals(self):
        api=ReadOnlyFixture()
        api.jobs=sharded_jobs(True,candidate_steps=REQUIRED_STEPS["candidate"])
        self.assertEqual(api.bound()["status"],"CorePlanBuildReviewOnlyNeedsIndependentProofAndPilot")
        for defect in ("missing","failed","extra"):
            api=ReadOnlyFixture();api.jobs=sharded_jobs(True,candidate_steps=REQUIRED_STEPS["candidate"])
            if defect=="missing":api.jobs=[j for j in api.jobs if j["name"]!="fixture-package"]
            elif defect=="failed":next(j for j in api.jobs if j["name"]=="fixture-package")["conclusion"]="failure"
            else:api.jobs.append({"name":"fixture-other","conclusion":"success"})
            with self.assertRaises(ValueError):api.bound()
    def test_bound_stale_build_missing_proof_and_ambiguous_runs(self):
        for change in (lambda f: f.run.update(run_attempt=2),
                       lambda f: f.run.update(head_sha=PRIOR),
                       lambda f: f.refs.update({SETUP+V:SOURCE}),
                       lambda f: f.runs.append(copy.deepcopy(f.run)),
                       lambda f: f.artifacts[0].update(expired=True),
                       lambda f: f.artifacts.pop(),
                       lambda f: f.artifacts.append(copy.deepcopy(f.artifacts[0])),
                       lambda f: f.jobs[1]["steps"].pop(),
                       lambda f: f.jobs[1]["steps"][0].update(conclusion="skipped"),
                       lambda f: f.jobs[-1].update(conclusion="success"),
                       lambda f: f.tags[SETUP+OLD]["assets"].pop()):
            f = ReadOnlyFixture(); change(f)
            with self.assertRaises(ValueError): f.bound()
        with self.assertRaises(ValueError): ReadOnlyFixture().bound(lambda *_: False)
        proposal=initial_plan_proposal(ReadOnlyFixture(BASE, staged=False),V,BASE)
        proposal["prior"]["releases"][CORE+OLD]["assets"]["runtime-proof.jsonl"]["sha256"]="0"*64
        with self.assertRaises(ValueError): ReadOnlyFixture().bound(proposal=proposal)
        calls = []
        with self.assertRaises(ValueError): ReadOnlyFixture().bound(lambda *_: not calls.append(1) and len(calls) == 1)

    def test_deleted_tag_history_and_wrong_source_bound_review_refused(self):
        # Pre-build intent must not propose recreating a deleted version even
        # with a different old commit; bound review must inventory all same-tag
        # runs, including those the old head_sha filter silently hid.
        f=ReadOnlyFixture();f.run["head_sha"]=PRIOR
        with self.assertRaisesRegex(ValueError,"prior tagged dispatch history"):
            initial_plan_proposal(f,V,HEAD)
        f=ReadOnlyFixture()
        f.runs.append(dict(f.run,id=int(RUN)+1,head_sha=PRIOR))
        with self.assertRaisesRegex(ValueError,"Missing or ambiguous retained Core build"):
            f.bound()

    def test_bound_inventory_changed_during_review(self):
        f=ReadOnlyFixture();read=f.pages;calls=0
        def pages(path,field,**query):
            nonlocal calls
            if path.endswith("/runs"):
                calls+=1
                if calls==2:
                    f.runs.append(dict(f.run,id=int(RUN)+1,head_sha=PRIOR))
            return copy.deepcopy(read(path,field,**query))
        f.pages=pages
        with self.assertRaisesRegex(ValueError,"Exact retained build or target Setup tag changed"):
            f.bound()
        self.assertEqual(calls,2)

    def test_real_first_parent_source_and_docs_only_later_commit(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            def git(*args):
                return subprocess.check_output(["git", "-C", d, *args], text=True, stderr=subprocess.DEVNULL).strip()
            git("init"); git("config", "user.name", "Fixture"); git("config", "user.email", "fixture@example.invalid")
            plan = root / PLAN; plan.parent.mkdir()
            def commit(version):
                plan.write_text(json.dumps({"schema": 1, "family": "Core", "version": version}))
                git("add", PLAN); git("commit", "-m", "reviewed plan")
                return git("rev-parse", "HEAD")
            old = commit(OLD); source = commit(V)
            (root/"README.md").write_text("docs only")
            git("add", "README.md"); git("commit", "-m", "docs only")
            head = git("rev-parse", "HEAD")
            self.assertTrue(verify_reviewed_plan_source(root, source, V, head, old))
            for wrong_source, wrong_version, wrong_head in [(old,V,head),(head,V,head),(source,OLD,head),(source,V,source)]:
                with self.assertRaises(ValueError): verify_reviewed_plan_source(root, wrong_source, wrong_version, wrong_head, old)
            new_head = commit("2027.01.02.3")
            with self.assertRaises(ValueError): verify_reviewed_plan_source(root, source, V, new_head, old)


if __name__ == "__main__":
    unittest.main()
