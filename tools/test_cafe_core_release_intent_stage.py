"""Disposable real Git and inert API tests; never stage a real release plan."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from cafe_core_release_intent_prepare import prepare_review_intent
from cafe_core_release_intent_stage import stage_review_intent, _canonical_review_sha
from cafe_routine_releases import PLAN, ROUTINE_BOTH_INTENT, parse_plan
from test_cafe_core_plan_sync_review import CORE, OLD, V
from test_cafe_core_release_intent_prepare import IntentFixture


class IntentStageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="cafe-plan-stage-fixture-")
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name)
        self.git("init")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "core.autocrlf", "false")
        self.plan = self.repo / PLAN
        self.plan.parent.mkdir()
        self.plan.write_bytes((json.dumps({"schema": 1, "family": "Core", "version": OLD})+"\n").encode())
        self.git("add", PLAN)
        self.git("commit", "-m", "base")
        self.base = self.git("rev-parse", "HEAD")
        (self.repo / "fixture.txt").write_text("intended source", encoding="utf-8")
        self.git("add", "fixture.txt")
        self.git("commit", "-m", "source")
        self.source = self.git("rev-parse", "HEAD")
        self.api = IntentFixture(self.base, self.source)
        self.coordinates = dict(version=V, base=self.base, source=self.source, pr_number=19)
        self.intent = prepare_review_intent(self.api, self.repo, **self.coordinates)
        self.digest = _canonical_review_sha(self.intent)
        self.before = self.plan.read_bytes()

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.repo), *args],
            stderr=subprocess.DEVNULL, text=True).strip()

    def stage(self, **kw):
        args = {**self.coordinates, "approved_intent_sha256": self.digest, "stage_exact_plan": True}
        args.update(kw)
        return stage_review_intent(self.api, self.repo, **args)

    def unchanged(self):
        self.assertEqual(self.plan.read_bytes(), self.before)
        self.assertEqual(self.git("status", "--porcelain=v1"), "")
        self.assertEqual(self.git("rev-parse", "HEAD"), self.source)

    def test_exact_once_local_stage_only(self):
        result = self.stage()
        self.assertEqual(result["status"], "CorePlanStagedLocallyReviewOnlyNotCommitted")
        self.assertEqual(result["source"], self.source)
        self.assertEqual(result["approvedIntentSha256"], self.digest)
        self.assertEqual(self.git("diff", "--cached", "--name-only"), PLAN)
        self.assertEqual(self.git("diff", "--name-only"), "")
        self.assertEqual(self.git("rev-parse", "HEAD"), self.source)
        self.assertEqual(self.git("show", ":" + PLAN), self.intent["planUtf8"].rstrip("\n"))
        self.assertEqual(parse_plan(self.plan.read_text()), ("Core", V))
        self.assertEqual(hashlib.sha256(self.plan.read_bytes()).hexdigest(), self.intent["planSha256"])
        with self.assertRaises(ValueError): self.stage()
        self.assertEqual(self.git("diff", "--cached", "--name-only"), PLAN)

    def test_routine_pair_plan_and_owner_intent_stage_atomically(self):
        result=self.stage(stage_routine_both_intent=True)
        self.assertEqual(result["status"],"CorePlanAndRoutineBothIntentStagedLocallyReviewOnlyNotCommitted")
        self.assertEqual(self.git("diff","--cached","--name-only").splitlines(),sorted([PLAN,ROUTINE_BOTH_INTENT]))
        raw=(self.repo/ROUTINE_BOTH_INTENT).read_bytes()
        self.assertEqual(json.loads(raw),self.intent["proposal"])
        self.assertEqual(result["routineIntentSha256"],hashlib.sha256(raw).hexdigest())
        self.assertEqual(self.git("diff","--name-only"),"")
        self.assertEqual(self.git("rev-parse","HEAD"),self.source)
        with self.assertRaises(ValueError):self.stage(stage_routine_both_intent=True)
    def test_routine_pair_replaces_only_exact_existing_prior_intent(self):
        previous=self.intent["proposal"]
        self.git("reset","--hard",self.base)
        dest=self.repo/ROUTINE_BOTH_INTENT
        dest.write_bytes((json.dumps(previous,sort_keys=True,separators=(",",":"))+"\n").encode("utf-8"))
        self.git("add",ROUTINE_BOTH_INTENT);self.git("commit","-m","prior retained intent")
        self.base=self.git("rev-parse","HEAD")
        (self.repo/"fixture.txt").write_text("new intended source")
        self.git("add","fixture.txt");self.git("commit","-m","new source")
        self.source=self.git("rev-parse","HEAD")
        self.api=IntentFixture(self.base,self.source)
        self.coordinates.update(base=self.base,source=self.source)
        self.intent=prepare_review_intent(self.api,self.repo,**self.coordinates)
        self.digest=_canonical_review_sha(self.intent)
        self.git("config","core.autocrlf","true")
        self.git("checkout-index","-f","--",PLAN,ROUTINE_BOTH_INTENT)
        result=self.stage(stage_routine_both_intent=True)
        self.assertEqual(result["routineIntentPath"],ROUTINE_BOTH_INTENT)
        self.assertEqual(json.loads(self.git("show",":"+ROUTINE_BOTH_INTENT)),self.intent["proposal"])
        self.assertEqual(self.git("diff","--name-only"),"")
    def test_routine_pair_intent_bad_destination_refused_before_plan_write(self):
        dest=self.repo/ROUTINE_BOTH_INTENT
        dest.write_text("foreign")
        with self.assertRaises(ValueError):self.stage(stage_routine_both_intent=True)
        self.assertEqual(dest.read_text(),"foreign")
        self.assertEqual(self.plan.read_bytes(),self.before)
        dest.unlink()
        self.unchanged()
    def test_windows_crlf_checkout_preserves_canonical_index(self):
        self.git("config", "core.autocrlf", "true")
        self.git("checkout-index", "-f", "--", PLAN)
        self.assertEqual(self.git("status", "--porcelain=v1"), "")
        result = self.stage()
        self.assertEqual(result["planSha256"], self.intent["planSha256"])
        self.assertEqual(self.git("show", ":" + PLAN), self.intent["planUtf8"].rstrip("\n"))
        self.assertEqual(self.git("diff", "--name-only"), "")

    def test_no_other_write_if_digest_unapproved_or_stale(self):
        for args in ({"approved_intent_sha256": "0"*64}, {"stage_exact_plan": False},
                     {"approved_intent_sha256": "not-a-digest"}):
            with self.assertRaises(ValueError): self.stage(**args)
            self.unchanged()
        self.api.pr["head"]["sha"] = self.base
        with self.assertRaises(ValueError): self.stage()
        self.unchanged()

    def test_dirty_plan_and_conflicting_release_refused(self):
        self.plan.write_bytes(b"concurrent local edit")
        with self.assertRaises(ValueError): self.stage()
        self.assertEqual(self.plan.read_bytes(), b"concurrent local edit")
        self.plan.write_bytes(self.before)
        self.api.refs[CORE + V] = self.source
        with self.assertRaises(ValueError): self.stage()
        self.unchanged()

    def test_preflight_rechecks_after_patch_without_mutation(self):
        from cafe_core_release_intent_stage import _apply
        called = []
        def after_check(repo, data, *, check):
            called.append(check)
            if not check:
                raise AssertionError("Must never apply")
            _apply(repo, data, check=True)
            self.api.pr["head"]["sha"] = self.base
        with patch("cafe_core_release_intent_stage._apply", side_effect=after_check):
            with self.assertRaises(ValueError): self.stage()
        self.assertEqual(called, [True])
        self.unchanged()

    def test_unexpected_apply_failure_never_replayed(self):
        from cafe_core_release_intent_stage import _apply
        called = []
        def refusal(repo, data, *, check):
            called.append(check)
            if check:
                return _apply(repo, data, check=True)
            raise subprocess.CalledProcessError(1, "git apply")
        with patch("cafe_core_release_intent_stage._apply", side_effect=refusal):
            with self.assertRaises(subprocess.CalledProcessError): self.stage()
        self.assertEqual(called, [True, False])
        self.unchanged()


if __name__ == "__main__":
    unittest.main()
