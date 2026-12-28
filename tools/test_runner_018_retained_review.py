"""Local negative-only tests for fixed Runner retained candidate readback."""
import importlib.util
import io
from pathlib import Path
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location(
    "runner018_review", Path(__file__).with_name("Get-CafeRunner018RetainedReview.py"))
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)


def rows():
    run = dict(id=review.RUN, head_sha=review.SOURCE, head_branch="main",
               event="workflow_dispatch", run_attempt=1, status="completed", conclusion="success",
               path=review.WORKFLOW, actor=dict(login=review.OWNER, id=review.OWNER_ID),
               triggering_actor=dict(login=review.OWNER, id=review.OWNER_ID),
               repository=dict(full_name=review.REPO), head_repository=dict(full_name=review.REPO))
    job = dict(total_count=1, jobs=[dict(id=review.JOB, run_id=review.RUN,
                head_sha=review.SOURCE, name="candidate", status="completed", conclusion="success",
                steps=[dict(name=n, status="completed", conclusion="success") for n in review.STEPS])])
    artifact = dict(id=review.ARTIFACT, name=review.ARTIFACT_NAME, size_in_bytes=review.ARCHIVE_BYTES,
                    digest="sha256:" + review.ARCHIVE_SHA, expired=False,
                    workflow_run=dict(id=review.RUN, head_sha=review.SOURCE))
    return run, job, artifact


class ReviewTests(unittest.TestCase):
    def test_exact_provider(self):
        review.verify_provider(*rows())

    def test_provider_refuses_actor_run_job_and_artifact_drift(self):
        for key, value in (("head_sha", "0" * 40), ("run_attempt", True),
                           ("triggering_actor", {"login": review.OWNER, "id": 1})):
            run, job, artifact = rows()
            run[key] = value
            with self.assertRaises(review.Refused):
                review.verify_provider(run, job, artifact)
        run, job, artifact = rows()
        job["jobs"][0]["steps"].append(job["jobs"][0]["steps"][0])
        with self.assertRaises(review.Refused):
            review.verify_provider(run, job, artifact)
        for key, value in (("id", str(review.ARTIFACT)), ("expired", True),
                           ("digest", "sha256:" + "0" * 64)):
            run, job, artifact = rows()
            artifact[key] = value
            with self.assertRaises(review.Refused):
                review.verify_provider(run, job, artifact)

    def test_strict_duplicate_key_and_exact_receipt(self):
        with self.assertRaises(review.Refused):
            review.unique_json(b'{"id":1,"ID":2}')
        self.assertEqual(review.sha(review.receipt_bytes()),
                         "e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd")
        self.assertNotIn("approved", review.unique_json(review.receipt_bytes()))

    def test_archive_refuses_non_exact_bytes_before_zip_parse(self):
        with self.assertRaises(review.Refused):
            review.archive_bytes(b"x" * review.ARCHIVE_BYTES)

    def test_archive_negative_structure_with_test_only_pins(self):
        # Only synthetic pins in this isolated test; never operational proof.
        out = io.BytesIO()
        with zipfile.ZipFile(out, "w") as archive:
            for name, (size, _) in review.PINS.items():
                archive.writestr(name, b"x" * size)
            archive.writestr("../foreign", b"x")
        raw = out.getvalue()
        with patch.object(review, "ARCHIVE_BYTES", len(raw)), patch.object(review, "ARCHIVE_SHA", review.sha(raw)):
            with self.assertRaisesRegex(review.Refused, "archive-inventory"):
                review.archive_bytes(raw)

    def test_proof_argv_exact_and_no_publish(self):
        args = review.proof_args(Path("gh.exe"), Path("root.jsonl"), Path(review.EXE), Path(review.PROOF))
        self.assertEqual(args[:3], ["gh.exe", "attestation", "verify"])
        self.assertIn(review.SOURCE, args)
        self.assertIn(review.REPO + "/" + review.WORKFLOW, args)
        self.assertIn("--deny-self-hosted-runners", args)
        self.assertNotIn("release", args)
        self.assertNotIn("publish", args)

    def test_untrusted_verifier_refuses(self):
        with self.assertRaises(review.Refused):
            review.verify_trust(Path("gh.exe"), Path("root.jsonl"))


if __name__ == "__main__":
    unittest.main()
