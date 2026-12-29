import contextlib
import copy
import hashlib
import io
import os
from pathlib import Path
import unittest
from unittest.mock import patch
import cafe_runner_draft_visibility_preflight as p
import cafe_runner_protected_dispatch as d
from test_cafe_runner_protected_dispatch import DraftReadRecoveryFixture, SOURCE, RUN


class PreflightTests(unittest.TestCase):
    def fixture(self):
        a=DraftReadRecoveryFixture()
        for h in (a.own,a.all_own):
            h["workflow_runs"]=[r for r in h["workflow_runs"] if r["id"]!=RUN]
            h["total_count"]=3
        pins={}
        for prefix,raw in (("PRIOR",a.log),("RECOVERY",a.recovery_log),("PUBLISH",a.publish_log),
                           ("DRAFT_READ_FAILED",a.read_log)):
            pins[prefix+"_LOG_BYTES"]=len(raw)
            pins[prefix+"_LOG_SHA"]=hashlib.sha256(raw).hexdigest()
        return a,pins

    def test_real_guard_call_and_closed_visibility(self):
        a,pins=self.fixture()
        with patch.object(d,"Api",return_value=a),patch.multiple(d,**pins):
            api=p.ReadOnlyApi("synthetic-test-token",SOURCE)
            p.preflight(api,SOURCE)
            self.assertEqual(api.inventory,"no-visible-target")
            self.assertEqual(api.draft,"visibility-unavailable-403")
            self.assertEqual(a.writes,[])
            for path,data in ((p.CHILD+"/dispatches",{"ref":"main"}),(p.DRAFT,{}),
                              ("actions/runs/1",None),("releases/latest?page=1",None)):
                with self.assertRaises(d.Refused):api.request(path,data)
            with self.assertRaises(d.Refused):api.fixed_history_log(1)
            self.assertEqual(a.writes,[])

    def test_unexpected_history_proof_and_draft_refuse(self):
        edits=(lambda a:a.own.update(total_count=4),
               lambda a:a.all_own["workflow_runs"][2].update(run_attempt=2),
               lambda a:a.read_jobs["jobs"][0].update(id=d.DRAFT_READ_FAILED_JOB+1),
               lambda a:setattr(a,"read_log",b"wrong"),
               lambda a:a.releases.append({"id":d.CONTINUATION_DRAFT}),
               lambda a:setattr(a,"draft",{"id":d.CONTINUATION_DRAFT,"assets":[{}]}),
               lambda a:a.full_history.update(total_count=2),
               lambda a:a.env.update(can_admins_bypass=True))
        for edit in edits:
            a,pins=self.fixture();edit(a)
            with patch.object(d,"Api",return_value=a),patch.multiple(d,**pins):
                api=p.ReadOnlyApi("synthetic-test-token",SOURCE)
                with self.assertRaises(d.Refused):p.preflight(api,SOURCE)
                self.assertEqual(a.writes,[])

    def test_real_identity_and_no_calls_on_refusal(self):
        e={"GITHUB_ACTIONS":"true","RUNNER_ENVIRONMENT":"github-hosted","GITHUB_REPOSITORY":d.REPO,
           "GITHUB_REF":"refs/heads/main","GITHUB_EVENT_NAME":"workflow_dispatch","GITHUB_ACTOR":"fabjoncela",
           "GITHUB_ACTOR_ID":"99296979","GITHUB_TRIGGERING_ACTOR":"fabjoncela","GITHUB_RUN_ATTEMPT":"1",
           "GITHUB_WORKFLOW_REF":d.REPO+"/"+p.WORKFLOW+"@refs/heads/main","GITHUB_SHA":SOURCE,
           "CAFE_RUNNER_PREFLIGHT_SOURCE":SOURCE,"CAFE_RUNNER_PREFLIGHT_CONFIRM":p.CONFIRM,"GITHUB_RUN_ID":str(RUN)}
        self.assertTrue(p.identity(e))
        for k in e:
            bad=dict(e,**{k:"wrong"})
            with patch.dict(os.environ,bad,clear=True),patch.object(p,"ReadOnlyApi") as adapter,contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(p.main(),1)
                adapter.assert_not_called()

    def test_workflow_fenced_same_token_no_authority(self):
        w=(Path(__file__).resolve().parent.parent/p.WORKFLOW).read_text()
        for term in ("contents: read\n      actions: write","github.actor_id == '99296979'","github.run_attempt == 1",
                     "inputs.expected_source == github.sha",p.CONFIRM,"persist-credentials: false",
                     "python3 -B tools/cafe_runner_draft_visibility_preflight.py"):
            self.assertIn(term,w)
        for term in ("contents: write","secrets.","vars.","environment:", "pull_request:", "push:"):
            self.assertNotIn(term,w)


if __name__=="__main__":unittest.main()
