"""Standalone offline source intent fixtures. Git writes only in disposable repositories."""
import contextlib
import copy
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from cafe_core_release_intent_prepare import ReadOnlyReview, main, prepare_review_intent
from cafe_routine_releases import PLAN, REPO, parse_plan
from test_cafe_core_plan_sync_review import CORE, SETUP, OLD, V, ReadOnlyFixture


class IntentFixture(ReadOnlyFixture):
    def __init__(self, base, source):
        super().__init__(base, staged=False)
        self.pr = {
            "number": 19, "state": "open", "merged": False,
            "base": {"repo": {"full_name": REPO}, "ref": "main", "sha": base},
            "head": {"repo": {"full_name": REPO}, "ref": "review/fixture", "sha": source},
        }
        self.pr_reads = 0

    def get(self, path, missing=False):
        if path == "pulls/19":
            self.pr_reads += 1
            return copy.deepcopy(self.pr)
        return super().get(path, missing)


class IntentTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="cafe-intent-fixture-")
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name)
        self.git("init")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.plan = self.repo / PLAN
        self.plan.parent.mkdir()
        self.plan.write_text(json.dumps({"schema": 1, "family": "Core", "version": OLD}), encoding="utf-8")
        self.git("add", PLAN)
        self.git("commit", "-m", "base")
        self.base = self.git("rev-parse", "HEAD")
        (self.repo / "fixture.txt").write_text("intended source", encoding="utf-8")
        self.git("add", "fixture.txt")
        self.git("commit", "-m", "source")
        self.source = self.git("rev-parse", "HEAD")
        self.api = IntentFixture(self.base, self.source)

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.repo), *args],
            stderr=subprocess.DEVNULL, text=True).strip()

    def prepare(self, **kw):
        args = {"version": V, "base": self.base, "source": self.source, "pr_number": 19}
        args.update(kw)
        return prepare_review_intent(self.api, self.repo, **args)

    def test_canonical_output_reuses_proposal_never_writes_plan_or_authority(self):
        before = self.plan.read_bytes()
        status_before = self.git("status", "--porcelain=v1")
        result = self.prepare()
        self.assertEqual(self.prepare(), result)
        self.assertEqual(result["status"], "CoreSourceIntentReviewOnlyNeedsSeparatePlanApproval")
        self.assertEqual(result["sourceTree"], self.git("rev-parse", "HEAD^{tree}"))
        self.assertEqual(result["planUtf8"], '{"schema":1,"family":"Core","version":"' + V + '"}\n')
        self.assertEqual(result["planSha256"], hashlib.sha256(result["planUtf8"].encode()).hexdigest())
        self.assertEqual(result["proposal"]["plan"], {"schema": 1, "family": "Core", "version": V})
        self.assertEqual(result["proposal"]["prior"]["version"], OLD)
        self.assertEqual(parse_plan(result["planUtf8"]), ("Core", V))
        with self.assertRaises(ValueError): parse_plan(json.dumps(result))
        self.assertEqual(self.plan.read_bytes(), before)
        self.assertEqual(self.git("status", "--porcelain=v1"), status_before)
        self.assertEqual(self.git("rev-parse", "HEAD"), self.source)
        with self.assertRaises(AttributeError): ReadOnlyReview(self.api).post("git/refs", {})

    def test_missing_stale_wrong_or_conflicting_remote_evidence(self):
        for change in (
            lambda f: setattr(f, "head", self.source),
            lambda f: f.pr.update(state="closed"),
            lambda f: f.pr.update(merged=True),
            lambda f: f.pr["head"].update(sha=self.base),
            lambda f: f.pr["base"].update(sha=self.source),
            lambda f: f.pr["head"].update(ref="main"),
            lambda f: f.pr["head"]["repo"].update(full_name="foreign/repo"),
            lambda f: f.pr["base"].update(ref="other"),
            lambda f: f.refs.update({CORE + V: self.source}),
            lambda f: f.tags.pop(SETUP + OLD),
            lambda f: f.tags[CORE + OLD].update(immutable=False),
        ):
            self.api = IntentFixture(self.base, self.source)
            change(self.api)
            with self.assertRaises(ValueError): self.prepare()
        self.api = IntentFixture(self.base, self.source)
        for args in ({"version": OLD}, {"version": "2027.02.31.1"}, {"base": self.source},
                     {"source": self.base}, {"pr_number": True}, {"pr_number": 0}):
            with self.assertRaises(ValueError): self.prepare(**args)

    def test_dirty_or_already_changed_plan_or_checkout_refusal(self):
        (self.repo / "untracked.txt").write_text("untracked", encoding="utf-8")
        with self.assertRaises(ValueError): self.prepare()
        (self.repo / "untracked.txt").unlink()
        self.plan.write_text(json.dumps({"schema": 1, "family": "Core", "version": V}), encoding="utf-8")
        self.git("add", PLAN)
        self.git("commit", "-m", "unexpected plan change")
        changed = self.git("rev-parse", "HEAD")
        self.api.pr["head"]["sha"] = changed
        with self.assertRaises(ValueError): self.prepare(source=changed)
        with self.assertRaises(ValueError): self.prepare()

    def test_concurrent_prior_or_pr_change_refused(self):
        get = self.api.get
        def changing_pr(path, missing=False):
            row = get(path, missing)
            if path == "pulls/19" and self.api.pr_reads == 1:
                self.api.pr["head"]["sha"] = self.base
            return row
        self.api.get = changing_pr
        with self.assertRaises(ValueError): self.prepare()
        self.api = IntentFixture(self.base, self.source)
        pages = self.api.pages
        def changing_prior(path, field, **query):
            row = pages(path, field, **query)
            if path == "releases":
                self.api.tags[CORE + OLD]["id"] += 1
            return row
        self.api.pages = changing_prior
        with self.assertRaises(ValueError): self.prepare()

    def test_cli_stdout_only_and_fixed_redacted_failure(self):
        args = ["--repo", str(self.repo), "--version", V, "--base", self.base,
                "--source", self.source, "--pr-number", "19"]
        with patch.dict(os.environ, {"GH_TOKEN": "fixture-not-real"}), patch(
                "cafe_core_release_intent_prepare.GitHub", return_value=self.api):
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                self.assertEqual(main(args), 0)
            self.assertEqual(json.loads(out.getvalue())["source"], self.source)
            self.assertEqual(err.getvalue(), "")
            self.api.pr["state"] = "closed"
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                self.assertEqual(main(args), 1)
            self.assertEqual(out.getvalue(), "")
            self.assertNotIn("fixture-not-real", err.getvalue())
            self.assertEqual(self.git("status", "--porcelain=v1"), "")


if __name__ == "__main__":
    unittest.main()
