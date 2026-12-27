"""Read-only contract checks; never contacts releases or executes promotion."""
import importlib.util
import io
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

spec=importlib.util.spec_from_file_location("promotion", Path(__file__).with_name("Publish-CafeCoreRepair6Companions.py"))
p=importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)


def archive(entries):
    b=io.BytesIO()
    with zipfile.ZipFile(b,"w") as z:
        for n,data in entries:
            z.writestr(n,data)
    return b.getvalue()


class TestPromotion(unittest.TestCase):
    def test_exact_scope_and_order(self):
        self.assertEqual([x[0] for x in p.OPS], ["Restore","Upgrade"])
        self.assertEqual([p.names(x[0])[0] for x in p.OPS], [
            "cafe-github-core-entry-restore-v2026.12.24.6-to-2026.12.24.8",
            "cafe-github-core-entry-repair-v2026.12.24.6-to-2026.12.24.8"])
        self.assertNotIn("2026.12.24.5", p.APPROVAL)

    def test_wrong_context_and_approval_fail_before_git(self):
        with patch.dict(os.environ,{},clear=True), patch.object(p.subprocess,"check_call") as git:
            with self.assertRaises(RuntimeError):
                p.check_context()
            git.assert_not_called()
        env={"GITHUB_ACTIONS":"true","GITHUB_EVENT_NAME":"workflow_dispatch",
             "GITHUB_REPOSITORY":p.REPO,"GITHUB_REF":"refs/heads/main","GH_TOKEN":"test",
             "GITHUB_WORKFLOW_REF":f"{p.REPO}/.github/workflows/cafe-core-repair6-promote.yml@refs/heads/main",
             "CAFE_CORE_REPAIR6_APPROVED":"unrelated-approval"}
        with patch.dict(os.environ,env,clear=True), patch.object(p.subprocess,"check_call") as git:
            with self.assertRaises(RuntimeError):
                p.check_context()
            git.assert_not_called()

    def test_exact_two_file_archive(self):
        expected={"repair.cmd":p.digest(b"abc"),p.PROOF:p.digest(b"123")}
        good=[("repair.cmd",b"abc"),(p.PROOF,b"123")]
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            p.extract_exact(archive(good),expected,root)
            self.assertEqual(set(x.name for x in root.iterdir()),set(expected))
            for invalid in (good+[("extra",b"bad")],good[:1],
                            [("repair.cmd",b"tamper"),good[1]],
                            [("../repair.cmd",b"abc"),good[1]],
                            [("repair.cmd",b"x"*(128*1024+1)),good[1]]):
                with self.assertRaises(RuntimeError):
                    p.extract_exact(archive(invalid),expected,root)

    def test_native_smoke_step_required(self):
        jobs=[{"name":"smoke","conclusion":"success","run_attempt":1,
               "steps":[{"name":"Real disposable standard-user repair No Yes and Restore","conclusion":"success"}]}]
        p.successful_step(jobs,"smoke","Real disposable standard-user repair No Yes and Restore")
        jobs[0]["steps"][0]["conclusion"]="failure"
        with self.assertRaises(RuntimeError):
            p.successful_step(jobs,"smoke","Real disposable standard-user repair No Yes and Restore")

    def test_expired_or_latest_policy_blocks(self):
        with patch.dict(os.environ,{"CAFE_REPO_IMMUTABILITY_CHECK_AT":"10"}), patch.object(p.time,"time",return_value=611), patch.object(p,"api") as api:
            with self.assertRaises(RuntimeError):
                p.check_policy()
            api.assert_not_called()
        with patch.dict(os.environ,{"CAFE_REPO_IMMUTABILITY_CHECK_AT":"10"}), patch.object(p.time,"time",return_value=12), patch.object(p,"api",return_value={"tag_name":"unexpected"}):
            with self.assertRaises(RuntimeError):
                p.check_policy()


if __name__ == "__main__":
    unittest.main()
