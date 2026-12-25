"""Non-deploying fixture for the post-review lock receipt contract."""
import copy
import hashlib
import io
import json
import unittest
import zipfile

from CorePostApprovalLock import (ARTIFACT, CHILD, LEAF, REPO, PARENTS,
                                  pin, read_archive, title, validate_parent,
                                  verify_child, verify_receipt)

P = pin("125", "2", "a" * 40, "b" * 32)
RUN = dict(id=125, run_attempt=2, head_sha="a" * 40, head_branch="main",
           path=sorted(PARENTS)[0], event="workflow_dispatch", status="in_progress",
           repository={"full_name": REPO}, head_repository={"full_name": REPO})
JOBS = [dict(name="promote", status="in_progress", run_attempt=2)]
APPROVALS = [dict(state="approved", environments=[dict(name="cafe-core-production")])]
CHILD_RUN = dict(RUN, id=126, run_attempt=1, path=CHILD, display_title=title(P),
                 actor={"login": "github-actions[bot]"})
RECEIPT = dict(P, schema=1, childRunId=126, childAttempt=1, enabled=True, checkedAt=1000)


class Fixture(unittest.TestCase):
    def test_pins(self):
        for bad in [("00", "2", "a"*40, "b"*32), ("1", "0", "a"*40, "b"*32),
                    ("1", "2", "a"*39, "b"*32), ("1", "2", "a"*40, "b"*31)]:
            with self.assertRaises(RuntimeError):
                pin(*bad)

    def test_parent_requires_review_active_exact(self):
        validate_parent(P, RUN, JOBS, APPROVALS)
        for patch in [dict(head_sha="f"*40), dict(status="completed"), dict(path=CHILD),
                      dict(run_attempt=1), dict(head_branch="review/foo")]:
            with self.assertRaises(RuntimeError):
                validate_parent(P, dict(RUN, **patch), JOBS, APPROVALS)
        with self.assertRaises(RuntimeError):
            validate_parent(P, RUN, [dict(JOBS[0], status="waiting")], APPROVALS)
        with self.assertRaises(RuntimeError):
            validate_parent(P, RUN, JOBS, [])
        with self.assertRaises(RuntimeError):
            validate_parent(P, RUN, JOBS, [dict(APPROVALS[0], state="rejected")])

    def test_child_exact_main_bot_nonce(self):
        verify_child(CHILD_RUN, P)
        for patch in [dict(actor={"login":"person"}), dict(head_sha="f"*40),
                      dict(display_title="Core lock unrelated"), dict(run_attempt=2),
                      dict(path=sorted(PARENTS)[0])]:
            with self.assertRaises(RuntimeError):
                verify_child(dict(CHILD_RUN, **patch), P)

    def test_receipt_exact_fresh(self):
        self.assertEqual(verify_receipt(RECEIPT, P, 126, 1600), 1000)
        for patch in [dict(nonce="f"*32), dict(parentAttempt=1), dict(childAttempt=2),
                      dict(childRunId=999), dict(enabled=False), dict(unexpected=True),
                      dict(checkedAt=1601), dict(checkedAt=999), dict(checkedAt="1000")]:
            with self.assertRaises(RuntimeError):
                verify_receipt(dict(RECEIPT, **patch), P, 126, 1600)

    def test_receipt_archive(self):
        def archive(names):
            b = io.BytesIO()
            with zipfile.ZipFile(b, "w") as z:
                for n in names:
                    z.writestr(n, json.dumps(RECEIPT))
            raw = b.getvalue()
            return raw, "sha256:" + hashlib.sha256(raw).hexdigest()
        raw, digest = archive([LEAF])
        self.assertEqual(read_archive(raw, digest), RECEIPT)
        with self.assertRaises(RuntimeError):
            read_archive(raw, "sha256:"+"0"*64)
        for names in [["../"+LEAF], [LEAF,"extra.txt"]]:
            with self.assertRaises(RuntimeError):
                read_archive(*archive(names))


if __name__ == "__main__":
    unittest.main()
