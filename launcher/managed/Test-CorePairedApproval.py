"""Disposable pure fixtures for the exact paired approval and workflow boundary."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("paired_approval", HERE / "Read-CorePairedApproval.py")
PAIR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PAIR)
VERSION = "2026.12.22.4"
ROW = {"tag": "cafe-github-core-v" + VERSION, "source": "1" * 40,
       "runId": 1, "artifactId": 2, "setupArtifactId": 3,
       **{k: ("a" if k != "setupArtifactSha256" else "b") * 64
          for k in PAIR.FIELDS - PAIR.ID_FIELDS - {"tag", "source"}}}


class PairedApprovalTests(unittest.TestCase):
    def test_freeze_exact_selected_row_and_reject_incomplete_or_duplicate(self):
        self.assertEqual(json.loads(PAIR.freeze(json.dumps([ROW, {"tag": "old"}]), VERSION)), [ROW])
        for row in ({**ROW, "setupArtifactId": 2}, {**ROW, "artifactId": "2"},
                    {**ROW, "runId": True}, {**ROW, "setupArtifactSha256": ROW["artifactSha256"]},
                    {**ROW, "extra": 1}, {**ROW, "source": "g" * 40},
                    {k: v for k, v in ROW.items() if k != "setupProofSha256"}):
            with self.assertRaises(ValueError):
                PAIR.freeze(json.dumps([row]), VERSION)
        for raw in (json.dumps([ROW, ROW]), json.dumps(ROW),
                    json.dumps([ROW]).replace('"runId": 1', '"runId": 1,"runId":2'),
                    json.dumps([ROW]).replace('"runId": 1', '"runId": 1,"RunID":2')):
            with self.assertRaises(ValueError):
                PAIR.freeze(raw, VERSION)
        with self.assertRaises(ValueError):
            PAIR.freeze(json.dumps([ROW]), "2026.12.22.5")

    def test_owner_scope_and_output(self):
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "output"
            env = {**PAIR.SCOPE, "GITHUB_OUTPUT": str(out), "REQUESTED_CORE_VERSION": VERSION,
                   "APPROVED_CORE_PROMOTIONS": json.dumps([ROW]),
                   "REQUESTED_PAIR_SHA256": hashlib.sha256(PAIR.freeze(json.dumps([ROW]), VERSION).encode()).hexdigest()}
            for key in PAIR.SCOPE:
                with self.assertRaises(ValueError):
                    PAIR.verify_and_write({**env, key: "wrong"})
            with self.assertRaises(ValueError):
                PAIR.verify_and_write({**env, "ROUTINE_PILOT_RUN": "123"})
            for wrong in ("", "0" * 64, "A" * 64):
                with self.assertRaises(ValueError):
                    PAIR.verify_and_write({**env, "REQUESTED_PAIR_SHA256": wrong})
            with self.assertRaises(ValueError):
                PAIR.verify_and_write({**env, "APPROVED_CORE_PROMOTIONS": json.dumps([{**ROW, "runId": 4}])})
            self.assertFalse(out.exists())
            PAIR.verify_and_write(env)
            self.assertEqual(json.loads(out.read_text().split("=", 1)[1]), [ROW])

    def test_workflow_protected_order_and_separate_credentials(self):
        text = (HERE.parents[1] / ".github/workflows/cafe-core-github-promote.yml").read_text()
        pair = text.split("  publish-pair:\n", 1)[1].split("  routine-both-admission:\n", 1)[0]
        self.assertIn("needs: paired-admission", pair)
        self.assertIn("environment: cafe-core-production", pair)
        self.assertIn("group: cafe-core-production", pair)
        self.assertLess(pair.index("Read-CorePairedApproval.py"), pair.index("Read-CoreProtectedReleaseLock.py"))
        self.assertLess(pair.index("Read-CoreProtectedReleaseLock.py"), pair.index("Invoke-CafeCorePairedPromotion.ps1"))
        self.assertEqual(pair.count("secrets.CAFE_CORE_IMMUTABILITY_READ_TOKEN"), 1)
        self.assertEqual(pair.count("github.token"), 1)
        self.assertNotIn("CAFE_IMMUTABILITY_READ_TOKEN", pair)
        self.assertIn("inputs.paired_receipt_sha256", pair)
        self.assertIn("steps.pair-approval.outputs.receipt", pair)
        self.assertIn("steps.pair-lock.outputs.iso", pair)
        legacy=text.split("  paired-admission:\n",1)[0]
        self.assertEqual(legacy.count("(inputs.package == 'Runtime' || inputs.package == 'Setup')"),2)
        self.assertIn("inputs.package == 'Both'",pair)
        self.assertIn("inputs.package == 'Runtime'",text.split("  continue-routine:\n",1)[1])

    def test_distinct_routine_protected_order_and_separate_credentials(self):
        text=(HERE.parents[1]/".github/workflows/cafe-core-github-promote.yml").read_text()
        admission=text.split("  routine-both-admission:\n",1)[1].split("  publish-routine-pair:\n",1)[0]
        protected=text.split("  publish-routine-pair:\n",1)[1].split("  continue-routine:\n",1)[0]
        self.assertIn("inputs.package == 'RoutineBoth'",admission)
        self.assertIn("inputs.package == 'RoutineBoth'",protected)
        self.assertIn("contents: read",admission)
        self.assertIn("actions: read",admission)
        self.assertNotIn("contents: write",admission)
        self.assertNotIn("environment:",admission)
        self.assertNotIn("secrets.",admission)
        self.assertIn("needs: routine-both-admission",protected)
        self.assertIn("environment: cafe-core-production",protected)
        self.assertIn("group: cafe-core-production",protected)
        self.assertLess(protected.index("cafe_core_routine_both_bridge.py"),protected.index("Read-CoreProtectedReleaseLock.py"))
        self.assertLess(protected.index("Read-CoreProtectedReleaseLock.py"),protected.index("Invoke-CafeCoreRoutineBothPromotion.ps1"))
        self.assertEqual(protected.count("secrets.CAFE_CORE_IMMUTABILITY_READ_TOKEN"),1)
        self.assertEqual(protected.count("github.token"),2)
        self.assertNotIn("CAFE_IMMUTABILITY_READ_TOKEN",protected)
        self.assertNotIn("vars.CAFE_CORE_APPROVED_PROMOTIONS",protected)
        for content in (admission,protected):
            for name in ("inputs.paired_receipt_sha256","inputs.routine_snapshot_sha256","inputs.routine_pilot_run",
                         "inputs.routine_source","inputs.routine_build_run","vars.CAFE_CORE_ROUTINE_BOTH_ENABLED"):
                self.assertIn(name,content)
        self.assertIn("steps.routine-approval.outputs.receipt",protected)
        self.assertIn("steps.routine-approval.outputs.snapshot_sha256",protected)
        self.assertIn("steps.routine-lock.outputs.iso",protected)


if __name__ == "__main__":
    unittest.main()
