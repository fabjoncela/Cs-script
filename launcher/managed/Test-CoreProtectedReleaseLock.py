import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("lock", HERE / "Read-CoreProtectedReleaseLock.py")
lock = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lock)


class TestProtectedLock(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.output = Path(self.temp.name) / "output"
        self.env = dict(lock.SCOPE, GITHUB_WORKFLOW_REF="fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main",
                        GH_TOKEN="mock-only", GITHUB_OUTPUT=str(self.output))

    def test_exact_get_and_compatible_timestamp(self):
        with patch.object(lock.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "true\n", "")) as call:
            lock.verify_and_write(self.env)
            args, kwargs = call.call_args
            self.assertEqual(args[0], ["gh", "api", "--hostname", "github.com", "--method", "GET",
                                      "repos/fabjoncela/Cs-script/immutable-releases", "--jq", ".enabled"])
            self.assertEqual(kwargs["timeout"], 30)
        self.assertRegex(self.output.read_text(), r"iso=\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{7}\+00:00\nepoch=\d+\n")

    def test_no_secret_or_wrong_scope_refuses_before_api(self):
        for key in ("GH_TOKEN", "GITHUB_REF", "GITHUB_WORKFLOW_REF", "GITHUB_REPOSITORY", "GITHUB_OUTPUT"):
            with self.subTest(key=key), patch.object(lock.subprocess, "run") as call:
                bad = dict(self.env)
                del bad[key]
                with self.assertRaises(RuntimeError):
                    lock.verify_and_write(bad)
                call.assert_not_called()
                self.assertFalse(self.output.exists())

    def test_false_error_or_malformed_proof_never_mints_timestamp(self):
        for code, out in ((0, "false"), (1, "true"), (0, "true\nfalse")):
            with patch.object(lock.subprocess, "run", return_value=subprocess.CompletedProcess([], code, out, "hidden")):
                with self.assertRaises(RuntimeError):
                    lock.verify_and_write(self.env)
                self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
