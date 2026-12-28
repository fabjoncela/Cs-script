import copy
import json
import unittest
from cafe_core_manual_pilot_receipt_review import review_closed_receipt, read_receipt
from cafe_core_plan_sync_review import CORE, initial_plan_proposal
from test_cafe_core_plan_sync_review import ReadOnlyFixture, BASE, HEAD, V, SOURCE, PRIOR, RUN
from cafe_routine_releases import REPO, parse_plan


class ManualReceiptTests(unittest.TestCase):
    def setUp(self):
        self.api = ReadOnlyFixture()
        self.api.refs[CORE+V] = SOURCE
        self.env = dict(GITHUB_ACTIONS="true", GITHUB_REPOSITORY=REPO,
                         GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_REF="refs/heads/main",
                         GITHUB_ACTOR="fabjoncela", GITHUB_TRIGGERING_ACTOR="fabjoncela",
                         GITHUB_RUN_ATTEMPT="1", CORE_VERSION=V, CORE_SOURCE=SOURCE, CORE_BUILD_RUN=RUN)
        self.row = {"status": "CoreOwnerManualPilotReviewOnly", "schema": 1,
                    "proposal": initial_plan_proposal(ReadOnlyFixture(BASE, staged=False), V, BASE),
                    "candidate": {"tag": CORE+V, "source": SOURCE, "runId": int(RUN),
                        "artifactId": 5, "artifactSha256": "d"*64, "setupArtifactId": 6,
                        "setupArtifactSha256": "e"*64, "manifestSha256": "1"*64,
                        "runtimeSha256": "2"*64, "proofSha256": "3"*64,
                        "setupSha256": "4"*64, "setupProofSha256": "5"*64}}

    def check(self, row=None, env=None, verify=lambda *_: True):
        return review_closed_receipt(self.api, json.dumps(row or self.row), env or self.env, HEAD, verify)

    def test_exact_review_no_authority(self):
        result = self.check()
        self.assertEqual(result["status"], "ManualCorePilotReceiptReviewOnlyNeedsNativeProofAndAuthority")
        self.assertEqual(result["candidate"], self.row["candidate"])
        self.assertEqual(result["bound"]["prior"]["source"], PRIOR)
        with self.assertRaises(ValueError): parse_plan(json.dumps(result))

    def test_foreign_owner_ref_replay_and_coordinate(self):
        for key in ("GITHUB_ACTOR", "GITHUB_TRIGGERING_ACTOR", "GITHUB_REF", "GITHUB_RUN_ATTEMPT",
                    "GITHUB_EVENT_NAME", "CORE_VERSION", "CORE_SOURCE", "CORE_BUILD_RUN"):
            env = dict(self.env); env[key] = "foreign"
            with self.assertRaises(ValueError): self.check(env=env)

    def test_closed_fields_types_and_outer_digest(self):
        for key, value in (("artifactId", True), ("artifactId", 99), ("setupArtifactSha256", "0"*64),
                           ("proofSha256", "X"*64), ("source", PRIOR), ("runId", "123")):
            row = copy.deepcopy(self.row); row["candidate"][key] = value
            with self.assertRaises(ValueError): self.check(row=row)
        with self.assertRaises(ValueError): read_receipt('{"schema":1,"schema":1}')
        row = copy.deepcopy(self.row); row["candidate"]["path"] = "x"
        with self.assertRaises(ValueError): self.check(row=row)

    def test_stale_prior_or_plan_refused(self):
        self.api.tags[next(iter(self.api.tags))]["assets"][0]["digest"] = "sha256:"+"9"*64
        with self.assertRaises(ValueError): self.check()
        self.setUp()
        with self.assertRaises(ValueError): self.check(verify=lambda *_: False)
        self.api.artifacts[0]["expired"] = True
        with self.assertRaises(ValueError): self.check()


if __name__ == "__main__":
    unittest.main()
