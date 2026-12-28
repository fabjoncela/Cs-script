"""Pin the full pre-shard native test inventory and fail-closed gate semantics."""
import hashlib
from pathlib import Path
import re
import unittest
import cafe_managed_fixture_gate as gate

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
        self.assertEqual(len(normal),54)
        self.assertEqual(digest(normal),"7dedba63338a0e732dded2aa475b484c3721570992f1a7b73148c1d9e704efa9")
        self.assertEqual(len(body(extra)),13)
        self.assertEqual(digest(body(extra)),"dfb6744b9317df524413129c73f9b303c50294cc656838f7fb43f84182359d39")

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


if __name__ == "__main__":
    unittest.main()
