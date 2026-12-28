import copy
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import cafe_runner_protected_dispatch as d
import cafe_runner_hosted_materialize as m

SOURCE = "a" * 40
RUN = 123456789

class ApiFixture:
    def __init__(self):
        self.writes = []
        self.env = {"id": 32446897166, "name": d.ENV, "can_admins_bypass": False,
                    "deployment_branch_policy": {"protected_branches": False, "custom_branch_policies": True},
                    "protection_rules": [{"id": 78576107, "type": "required_reviewers", "prevent_self_review": True,
                                          "reviewers": [{"type": "User", "reviewer": {"login": "fabjoncela", "id": 99296979}}]},
                                         {"id": 78576119, "type": "branch_policy"}]}
        self.branch = {"total_count": 1, "branch_policies": [{"id": 73065286, "name": "main", "type": "branch"}]}
        self.ref = {"ref": "refs/heads/main", "object": {"type": "commit", "sha": SOURCE}}
        actor = {"id": 99296979,"login": "fabjoncela"}
        self.own = {"total_count": 1,"workflow_runs": [{"id": RUN,"head_sha": SOURCE,"head_branch": "main","run_attempt": 1,
                   "event": "workflow_dispatch","status": "in_progress","actor": actor,"triggering_actor": actor}]}
        self.history = {"total_count": 0,"workflow_runs": []}
        self.uncertain = False
    def request(self, path, data=None, *, public=False):
        if data is not None:
            self.writes.append((path,data))
            if self.uncertain:
                raise d.Refused("dispatch-response-uncertain")
            return None
        if path == "environments/" + d.ENV:
            assert public
            return self.env
        if "deployment-branch-policies" in path:
            assert public
            return self.branch
        if path == "git/ref/heads/main":
            return self.ref
        if "web-runner-retained-dispatch.yml/runs" in path:
            return self.own
        if d.WORKFLOW + "/runs" in path:
            return self.history
        raise AssertionError(path)

class DispatchTests(unittest.TestCase):
    def setUp(self):
        self.e = {"GITHUB_ACTIONS":"true","RUNNER_ENVIRONMENT":"github-hosted","GITHUB_REPOSITORY":d.REPO,
                  "GITHUB_REF":"refs/heads/main","GITHUB_EVENT_NAME":"workflow_dispatch","GITHUB_ACTOR":"fabjoncela",
                  "GITHUB_ACTOR_ID":"99296979","GITHUB_TRIGGERING_ACTOR":"fabjoncela","GITHUB_RUN_ATTEMPT":"1",
                  "GITHUB_WORKFLOW_REF":d.REPO+"/.github/workflows/web-runner-retained-dispatch.yml@refs/heads/main",
                  "CAFE_RUNNER_DISPATCH_ENABLED":"true","CAFE_RUNNER_DISPATCH_RECEIPT":d.RECEIPT,"GITHUB_RUN_ID":str(RUN)}
    def test_exact_one_dispatch_only(self):
        api = ApiFixture()
        d.dispatch(api,SOURCE,self.e)
        self.assertEqual(api.writes,[("actions/workflows/"+d.WORKFLOW+"/dispatches", {"ref":"main","inputs":{"expected_publisher_source":SOURCE,"receipt_sha256":d.RECEIPT}})])
    def test_fail_closed(self):
        edits = [lambda a,e: e.update(CAFE_RUNNER_DISPATCH_ENABLED="false"),lambda a,e: e.update(GITHUB_ACTOR="github-actions[bot]"),
                 lambda a,e: a.env.update(can_admins_bypass=True),lambda a,e: a.env.pop("can_admins_bypass"),
                 lambda a,e: a.env.update(can_admins_bypass=0),lambda a,e: a.env["protection_rules"][0].update(prevent_self_review=False),
                 lambda a,e: a.branch["branch_policies"][0].update(name="*"),lambda a,e: a.ref["object"].update(sha="b"*40),
                 lambda a,e: a.history.update(total_count=1,workflow_runs=[{}]),lambda a,e: a.own.update(total_count=2),
                 lambda a,e: a.own["workflow_runs"][0].update(status="completed"),lambda a,e: e.update(GITHUB_RUN_ID="0"),
                 lambda a,e: e.update(CAFE_RUNNER_DISPATCH_RECEIPT="0"*64)]
        for edit in edits:
            api,e=ApiFixture(),copy.deepcopy(self.e)
            edit(api,e)
            with self.assertRaises(d.Refused): d.dispatch(api,SOURCE,e)
            self.assertEqual(api.writes,[])
    def test_uncertain_no_retry(self):
        api=ApiFixture();api.uncertain=True
        with self.assertRaises(d.Refused): d.dispatch(api,SOURCE,self.e)
        self.assertEqual(len(api.writes),1)
        api.own["total_count"]=2
        with self.assertRaises(d.Refused): d.dispatch(api,SOURCE,self.e)
        self.assertEqual(len(api.writes),1)
    def test_bounded_empty_own_run_visibility(self):
        api=ApiFixture(); original=api.request; reads=[]
        def delayed(path,data=None,*,public=False):
            if "web-runner-retained-dispatch.yml/runs" in path:
                reads.append(path)
                if len(reads)==1:return {"total_count":0,"workflow_runs":[]}
            return original(path,data,public=public)
        api.request=delayed
        with patch.object(d.time,"sleep") as sleep:
            d.dispatch(api,SOURCE,self.e)
            sleep.assert_called_once_with(2)
        self.assertEqual(len(reads),2);self.assertEqual(len(api.writes),1)
        api=ApiFixture();api.own={"total_count":0,"workflow_runs":[]}
        with patch.object(d.time,"sleep") as sleep:
            with self.assertRaises(d.Refused):d.dispatch(api,SOURCE,self.e)
            self.assertEqual(sleep.call_count,3)
        self.assertEqual(api.writes,[])
    def test_exact_candidate_ancestry_and_compilation_inputs(self):
        def getter(path):
            if path.startswith("compare/"):
                return {"status":"ahead","merge_base_commit":{"sha":m.review.SOURCE}}
            name=path.removeprefix("contents/").split("?",1)[0]
            return {"type":"file","path":name,"sha":m.BUILD_INPUTS[name]}
        m.verify_lineage(getter,SOURCE)
        for wrong in ("behind","diverged",None):
            def wrong_compare(path):
                return {"status":wrong,"merge_base_commit":{"sha":m.review.SOURCE}}
            with self.assertRaises(m.review.Refused):m.verify_lineage(wrong_compare,SOURCE)
        def wrong_base(path):return {"status":"ahead","merge_base_commit":{"sha":"0"*40}}
        with self.assertRaises(m.review.Refused):m.verify_lineage(wrong_base,SOURCE)
        def changed_blob(path):
            value=getter(path)
            if path.startswith("contents/"):value["sha"]="0"*40
            return value
        with self.assertRaises(m.review.Refused):m.verify_lineage(changed_blob,SOURCE)
    def test_invalid_archive_never_creates_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            scratch=Path(tmp);candidate=scratch/"candidate";candidate.mkdir();receipt=scratch/"receipt.json"
            with self.assertRaises(m.review.Refused):m.materialize(b"not-the-original",candidate,receipt)
            self.assertFalse(receipt.exists());self.assertEqual(list(candidate.iterdir()),[])
    def test_receipt_is_exact_reviewed_bytes(self):
        self.assertEqual(m.review.sha(m.review.receipt_bytes()),d.RECEIPT)

if __name__ == "__main__":
    unittest.main()
