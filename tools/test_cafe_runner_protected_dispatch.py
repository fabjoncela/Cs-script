import copy
import hashlib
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

class RecoveryFixture(ApiFixture):
    def __init__(self):
        super().__init__()
        actor = {"id": 99296979,"login":"fabjoncela"}
        self.previous = {"id":d.PRIOR_RUN,"head_sha":d.PRIOR_SOURCE,"head_branch":"main","run_attempt":1,
                         "event":"workflow_dispatch","status":"completed","conclusion":"failure",
                         "workflow_id":472101498,"path":".github/workflows/web-runner-retained-dispatch.yml",
                         "created_at":"2026-12-28T23:52:27Z","updated_at":"2026-12-28T23:54:16Z",
                         "actor":actor,"triggering_actor":actor}
        self.own["total_count"]=2
        self.own["workflow_runs"].append(copy.deepcopy(self.previous))
        self.all_own=copy.deepcopy(self.own)
        self.log=b"synthetic fixture only: Runner dispatch refused: main-source-changed\n"
        self.jobs={"total_count":1,"jobs":[{"id":d.PRIOR_JOB,"run_id":d.PRIOR_RUN,"head_sha":d.PRIOR_SOURCE,
                    "head_branch":"main","run_attempt":1,"name":"dispatch","status":"completed","conclusion":"failure",
                    "started_at":"2026-12-28T23:54:10Z","completed_at":"2026-12-28T23:54:16Z",
                    "steps":[{"name":n,"number":i,"conclusion":c,"status":"completed"} for i,n,c in (
                        (1,"Set up job","success"),(2,"Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1","success"),
                        (3,"Dispatch only exact one-shot protected candidate","failure"),
                        (6,"Post Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1","success"),(7,"Complete job","success"))]}]}
        self.historical_blobs=dict(d.PRIOR_BLOBS);self.candidate_blobs=dict(d.CANDIDATE_BLOBS)
        self.compare={"status":"ahead","merge_base_commit":{"sha":d.CANDIDATE_SOURCE}}
        self.build={"id":52159625225,"head_sha":d.CANDIDATE_SOURCE,"head_branch":"main","run_attempt":1,
                    "event":"workflow_dispatch","status":"completed","conclusion":"success","actor":actor,"triggering_actor":actor}
        self.art={"id":17996340348,"name":"cafe-web-runner-0.7.18-review-not-for-install","expired":False,"size_in_bytes":35932,
                  "digest":"sha256:b5a4d858806f2ffd38298bd1dfec5ff53d68b097eca84b65eb530670bc160a56",
                  "workflow_run":{"id":52159625225,"head_sha":d.CANDIDATE_SOURCE,"head_branch":"main"}}
        self.arts={"total_count":1,"artifacts":[{"id":17996340348}]}
        self.latest={"id":498859513,"tag_name":"cafelauncher-web-runner-v0.7.17","immutable":True,"draft":False,"prerelease":False}
        self.releases=[copy.deepcopy(self.latest)]
        self.tag=None
        self.full_history={"total_count":0,"workflow_runs":[]}
    def prior_refusal_log(self):return self.log
    def request(self,path,data=None,*,public=False,missing=False):
        if data is not None:return super().request(path,data,public=public)
        if path==f"actions/runs/{d.PRIOR_RUN}":return self.previous
        if path==f"actions/runs/{d.PRIOR_RUN}/attempts/1/jobs?per_page=100":return self.jobs
        if path=="actions/workflows/web-runner-retained-dispatch.yml/runs?per_page=100":return self.all_own
        if path.startswith("contents/"):
            name,ref=path.removeprefix("contents/").split("?ref=",1)
            return {"type":"file","path":name,"sha":(self.historical_blobs if ref==d.PRIOR_SOURCE else self.candidate_blobs)[name]}
        if path.startswith("compare/"):return self.compare
        if path=="actions/runs/52159625225":return self.build
        if path=="actions/artifacts/17996340348":return self.art
        if path=="actions/runs/52159625225/artifacts?per_page=100":return self.arts
        if path=="git/ref/tags/"+d.TARGET_TAG:
            assert missing and not public;return self.tag
        if path=="releases?per_page=100&page=1":return self.releases
        if path=="releases/latest":return self.latest
        if path=="actions/workflows/"+d.WORKFLOW+"/runs?per_page=100":return self.full_history
        return super().request(path,data,public=public)


class ContinuationFixture(RecoveryFixture):
    def __init__(self):
        super().__init__()
        bot={"id":41898282,"login":"github-actions[bot]"}
        self.recovered=dict(self.previous,id=d.RECOVERY_RUN,head_sha=d.RECOVERY_SOURCE,conclusion="success",
                            created_at="2026-12-29T00:04:55Z",updated_at="2026-12-29T00:05:13Z")
        self.failed=dict(self.recovered,id=d.FAILED_PUBLISH_RUN,conclusion="failure",workflow_id=472101500,
                         path=".github/workflows/web-runner-retained-publish.yml",actor=bot,triggering_actor=bot,
                         created_at="2026-12-29T00:05:11Z",updated_at="2026-12-29T00:06:44Z")
        self.own["total_count"]=3;self.own["workflow_runs"].append(copy.deepcopy(self.recovered))
        self.all_own=copy.deepcopy(self.own)
        self.history={"total_count":1,"workflow_runs":[copy.deepcopy(self.failed)]}
        self.full_history=copy.deepcopy(self.history)
        self.recovery_jobs=copy.deepcopy(self.jobs);self.publish_jobs=copy.deepcopy(self.jobs)
        for j,run,job,name,state,start,end,step in (
            (self.recovery_jobs,d.RECOVERY_RUN,d.RECOVERY_JOB,"dispatch","success","2026-12-29T00:05:02Z","2026-12-29T00:05:12Z","Dispatch only exact one-shot protected candidate"),
            (self.publish_jobs,d.FAILED_PUBLISH_RUN,d.FAILED_PUBLISH_JOB,"publish","failure","2026-12-29T00:05:59Z","2026-12-29T00:06:44Z","Acquire and hold exact retained proof, independently verify and run protected transaction")):
            row=j["jobs"][0]
            row.update(id=job,run_id=run,head_sha=d.RECOVERY_SOURCE,name=name,conclusion=state,started_at=start,completed_at=end)
            row["steps"][2].update(name=step,conclusion=state)
        self.approval=[{"state":"approved","user":{"id":99296979,"login":"fabjoncela"},
                        "environments":[{"id":32446897166,"name":d.ENV}]}]
        self.recovery_blobs=dict(d.RECOVERY_BLOBS)
        self.recovery_compare={"status":"ahead","merge_base_commit":{"sha":d.RECOVERY_SOURCE}}
        self.recovery_log=b"Exact .18 protected workflow dispatch acknowledged"
        self.publish_log=b"Runner release inventory ambiguous. CafeRunnerNativePublisherReview.psm1:634"
        self.tag={"ref":"refs/tags/"+d.TARGET_TAG,"object":{"type":"commit","sha":d.CANDIDATE_SOURCE}}
        self.draft={"id":d.CONTINUATION_DRAFT,"tag_name":d.TARGET_TAG,"target_commitish":d.CANDIDATE_SOURCE,
                    "name":"CafeLauncher Web Runner v0.7.18","body":"Exact independently reviewed retained Web Runner release.",
                    "draft":True,"immutable":False,"prerelease":False,"published_at":None,"assets":[],"author":bot}
        self.releases.append(copy.deepcopy(self.draft))
    def fixed_history_log(self,job):
        return {d.RECOVERY_JOB:self.recovery_log,d.FAILED_PUBLISH_JOB:self.publish_log}[job]
    def request(self,path,data=None,*,public=False,missing=False):
        if data is not None:return super().request(path,data,public=public)
        if path==f"actions/runs/{d.RECOVERY_RUN}":return self.recovered
        if path==f"actions/runs/{d.FAILED_PUBLISH_RUN}":return self.failed
        if path==f"actions/runs/{d.RECOVERY_RUN}/attempts/1/jobs?per_page=100":return self.recovery_jobs
        if path==f"actions/runs/{d.FAILED_PUBLISH_RUN}/attempts/1/jobs?per_page=100":return self.publish_jobs
        if path==f"actions/runs/{d.FAILED_PUBLISH_RUN}/approvals":return self.approval
        if path.startswith("contents/") and path.endswith("?ref="+d.RECOVERY_SOURCE):
            name=path.removeprefix("contents/").split("?",1)[0]
            return {"type":"file","path":name,"sha":self.recovery_blobs[name]}
        if path.startswith("compare/"+d.RECOVERY_SOURCE+"..."):return self.recovery_compare
        if path=="git/ref/tags/"+d.TARGET_TAG:
            assert not missing and not public;return self.tag
        if path==f"releases/{d.CONTINUATION_DRAFT}":
            assert missing and not public;return self.draft
        return super().request(path,data,public=public,missing=missing)


class DraftReadRecoveryFixture(ContinuationFixture):
    def __init__(self):
        super().__init__()
        self.read_failed=dict(self.previous,id=d.DRAFT_READ_FAILED_RUN,head_sha=d.DRAFT_READ_FAILED_SOURCE,
                              created_at="2026-12-29T00:33:40Z",updated_at="2026-12-29T00:34:01Z")
        self.own["total_count"]=4
        self.own["workflow_runs"].append(copy.deepcopy(self.read_failed))
        self.all_own=copy.deepcopy(self.own)
        self.read_jobs=copy.deepcopy(self.jobs)
        self.read_jobs["jobs"][0].update(id=d.DRAFT_READ_FAILED_JOB,run_id=d.DRAFT_READ_FAILED_RUN,
            head_sha=d.DRAFT_READ_FAILED_SOURCE,started_at="2026-12-29T00:33:48Z",completed_at="2026-12-29T00:34:00Z")
        self.read_blobs=dict(d.DRAFT_READ_FAILED_BLOBS)
        self.read_compare={"status":"ahead","merge_base_commit":{"sha":d.DRAFT_READ_FAILED_SOURCE}}
        self.read_log=b"synthetic fixture only: Runner dispatch refused: provider-read"
        self.draft=d.DRAFT_VISIBILITY_UNAVAILABLE
        self.releases.pop()
    def fixed_history_log(self,job):
        if job==d.DRAFT_READ_FAILED_JOB:return self.read_log
        return super().fixed_history_log(job)
    def request(self,path,data=None,*,public=False,missing=False):
        if path==f"actions/runs/{d.DRAFT_READ_FAILED_RUN}":return self.read_failed
        if path==f"actions/runs/{d.DRAFT_READ_FAILED_RUN}/attempts/1/jobs?per_page=100":return self.read_jobs
        if path.startswith("compare/"+d.DRAFT_READ_FAILED_SOURCE+"..."):return self.read_compare
        if path.startswith("contents/") and path.endswith("?ref="+d.DRAFT_READ_FAILED_SOURCE):
            name=path.removeprefix("contents/").split("?ref=",1)[0]
            return {"type":"file","path":name,"sha":self.read_blobs[name]}
        return super().request(path,data,public=public,missing=missing)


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
    def test_explicit_single_reviewed_pre_post_refusal_only(self):
        api=RecoveryFixture();env=dict(self.e,CAFE_RUNNER_RECOVERY_FAILED_RUN=str(d.PRIOR_RUN))
        with patch.object(d,"PRIOR_LOG_BYTES",len(api.log)), patch.object(d,"PRIOR_LOG_SHA",hashlib.sha256(api.log).hexdigest()):
            d.dispatch(api,SOURCE,env)
        self.assertEqual(api.writes,[("actions/workflows/"+d.WORKFLOW+"/dispatches", {"ref":"main","inputs":{"expected_publisher_source":SOURCE,"receipt_sha256":d.RECEIPT}})])
        # No generic replay, no arbitrary previous run, no third history, no
        # canceled/uncertain/other category, no changed bytes or occupied target.
        edits=(lambda a,e:e.pop("CAFE_RUNNER_RECOVERY_FAILED_RUN"),
               lambda a,e:e.update(CAFE_RUNNER_RECOVERY_FAILED_RUN="123"),
               lambda a,e:a.own.update(total_count=3),
               lambda a,e:a.own["workflow_runs"][1].update(id=d.PRIOR_RUN+1),
               lambda a,e:a.all_own.update(total_count=3),
               lambda a,e:a.all_own["workflow_runs"][1].update(head_sha="0"*40),
               lambda a,e:a.previous.update(conclusion="cancelled"),
               lambda a,e:a.previous.update(run_attempt=2),
               lambda a,e:a.jobs["jobs"][0].update(id=d.PRIOR_JOB+1),
               lambda a,e:a.jobs["jobs"][0]["steps"][2].update(conclusion="success"),
               lambda a,e:a.historical_blobs.update({next(iter(a.historical_blobs)):"0"*40}),
               lambda a,e:setattr(a,"log",b"Runner dispatch refused: dispatch-response-uncertain"),
               lambda a,e:a.compare.update(status="diverged"),
               lambda a,e:a.candidate_blobs.update({next(iter(a.candidate_blobs)):"0"*40}),
               lambda a,e:a.art.update(expired=True),
               lambda a,e:a.arts.update(total_count=2),
               lambda a,e:setattr(a,"tag",{}),
               lambda a,e:a.releases.append({"id":7,"tag_name":d.TARGET_TAG,"draft":True}),
               lambda a,e:a.releases.clear(),
               lambda a,e:a.latest.update(immutable=False),
               lambda a,e:a.history.update(total_count=1,workflow_runs=[{}]),
               lambda a,e:a.full_history.update(total_count=1,workflow_runs=[{}]))
        for edit in edits:
            a=RecoveryFixture();e=dict(self.e,CAFE_RUNNER_RECOVERY_FAILED_RUN=str(d.PRIOR_RUN));log=a.log;edit(a,e)
            with patch.object(d,"PRIOR_LOG_BYTES",len(log)), patch.object(d,"PRIOR_LOG_SHA",hashlib.sha256(log).hexdigest()):
                with self.assertRaises(d.Refused):d.dispatch(a,SOURCE,e)
            self.assertEqual(a.writes,[])
        self.assertEqual(d.PRIOR_LOG_BYTES,16568)
        self.assertEqual(d.PRIOR_LOG_SHA,"969d7bcde7067c47b08971daf1b90787fc0eca9f6f8cd5f3145ee8201926c508")

    def test_fixed_historical_log_get_same_token_no_raw_output(self):
        token="synthetic-actions-token-for-unit-test-only"
        api=d.Api(token);raw=b"fixture bytes"
        with patch.object(d,"PRIOR_LOG_BYTES",len(raw)), patch.dict(os.environ,{"GITHUB_TOKEN":"alternate", "GH_ENTERPRISE_TOKEN":"alternate"}), patch.object(d.subprocess,"run",return_value=d.subprocess.CompletedProcess([],0,raw)) as call:
            self.assertEqual(api.prior_refusal_log(),raw)
            args,kwargs=call.call_args
            self.assertEqual(args[0],["gh","api","--hostname","github.com","--allow-escape-sequences",f"repos/{d.REPO}/actions/jobs/{d.PRIOR_JOB}/logs"])
            self.assertEqual(kwargs["env"]["GH_TOKEN"],token)
            self.assertEqual(kwargs["env"]["GH_HOST"],"github.com")
            self.assertNotIn("GITHUB_TOKEN",kwargs["env"])
            self.assertNotIn("GH_ENTERPRISE_TOKEN",kwargs["env"])
            self.assertEqual(kwargs["stdout"],d.subprocess.PIPE)
            self.assertEqual(kwargs["stderr"],d.subprocess.DEVNULL)
            self.assertEqual(kwargs["timeout"],20)
        for result in (d.subprocess.CompletedProcess([],1,raw),d.subprocess.CompletedProcess([],0,b"")):
            with patch.object(d,"PRIOR_LOG_BYTES",len(raw)), patch.object(d.subprocess,"run",return_value=result), self.assertRaises(d.Refused):api.prior_refusal_log()
        with patch.object(d.subprocess,"run",side_effect=d.subprocess.TimeoutExpired([],20)), self.assertRaises(d.Refused):api.prior_refusal_log()

    def test_recovery_uncertain_post_closes_even_known_prior_lane(self):
        api=RecoveryFixture();api.uncertain=True;env=dict(self.e,CAFE_RUNNER_RECOVERY_FAILED_RUN=str(d.PRIOR_RUN))
        with patch.object(d,"PRIOR_LOG_BYTES",len(api.log)),patch.object(d,"PRIOR_LOG_SHA",hashlib.sha256(api.log).hexdigest()):
            with self.assertRaises(d.Refused):d.dispatch(api,SOURCE,env)
            self.assertEqual(len(api.writes),1)
            api.own["total_count"]=3
            with self.assertRaises(d.Refused):d.dispatch(api,SOURCE,env)
            self.assertEqual(len(api.writes),1)

    def continuation_pins(self,a):
        return {name:value for name,value in (
            ("PRIOR_LOG_BYTES",len(a.log)),("PRIOR_LOG_SHA",hashlib.sha256(a.log).hexdigest()),
            ("RECOVERY_LOG_BYTES",len(a.recovery_log)),("RECOVERY_LOG_SHA",hashlib.sha256(a.recovery_log).hexdigest()),
            ("PUBLISH_LOG_BYTES",len(a.publish_log)),("PUBLISH_LOG_SHA",hashlib.sha256(a.publish_log).hexdigest()))}

    def test_exact_partial_publish_continuation_only(self):
        env=dict(self.e,CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN=str(d.FAILED_PUBLISH_RUN))
        expected=[("actions/workflows/"+d.WORKFLOW+"/dispatches",{"ref":"main","inputs":{
            "expected_publisher_source":SOURCE,"receipt_sha256":d.RECEIPT,"continuation_failed_publish_run":str(d.FAILED_PUBLISH_RUN)}})]
        for visible in (True,False):
            a=ContinuationFixture()
            if not visible:a.draft=None;a.releases.pop()
            with patch.multiple(d,**self.continuation_pins(a)):d.dispatch(a,SOURCE,env)
            self.assertEqual(a.writes,expected)
        edits=(
            lambda a,e:e.pop("CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN"),
            lambda a,e:e.update(CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN="123"),
            lambda a,e:e.update(CAFE_RUNNER_RECOVERY_FAILED_RUN=str(d.PRIOR_RUN)),
            lambda a,e:a.own.update(total_count=4),lambda a,e:a.all_own.update(total_count=4),
            lambda a,e:a.own["workflow_runs"][2].update(id=d.RECOVERY_RUN+1),
            lambda a,e:a.all_own["workflow_runs"][2].update(run_attempt=2),
            lambda a,e:a.recovered.update(conclusion="failure"),
            lambda a,e:a.failed.update(conclusion="success"),
            lambda a,e:a.recovery_jobs["jobs"][0].update(id=d.RECOVERY_JOB+1),
            lambda a,e:a.publish_jobs["jobs"][0]["steps"][2].update(conclusion="success"),
            lambda a,e:a.approval[0].update(state="rejected"),
            lambda a,e:a.approval[0]["user"].update(id=42),
            lambda a,e:a.recovery_compare.update(status="diverged"),
            lambda a,e:a.recovery_blobs.update({next(iter(a.recovery_blobs)):"0"*40}),
            lambda a,e:setattr(a,"recovery_log",b"ambiguous"),
            lambda a,e:setattr(a,"publish_log",b"other category"),
            lambda a,e:a.tag["object"].update(sha="0"*40),
            lambda a,e:a.draft.update(assets=[{}]),lambda a,e:a.draft.update(draft=False),
            lambda a,e:a.draft.update(id=d.CONTINUATION_DRAFT+1),lambda a,e:a.draft.pop("published_at"),
            lambda a,e:a.draft["author"].update(id=42),lambda a,e:a.releases[1].update(body="different"),
            lambda a,e:a.releases.append(dict(a.releases[1],id=d.CONTINUATION_DRAFT+1)),
            lambda a,e:setattr(a,"draft",None),
            lambda a,e:a.latest.update(immutable=False),
            lambda a,e:a.history.update(total_count=2),lambda a,e:a.full_history.update(total_count=2),
            lambda a,e:a.art.update(expired=True),
            lambda a,e:a.ref["object"].update(sha="0"*40))
        for edit in edits:
            a=ContinuationFixture();e=dict(env);pins=self.continuation_pins(a);edit(a,e)
            with patch.multiple(d,**pins), self.assertRaises(d.Refused):d.dispatch(a,SOURCE,e)
            self.assertEqual(a.writes,[])
        self.assertEqual(d.RECOVERY_RUN,52413777578);self.assertEqual(d.FAILED_PUBLISH_RUN,52413818344)
        self.assertEqual(d.CONTINUATION_DRAFT,501645908)
        self.assertEqual(d.PUBLISH_LOG_SHA,"07b5a1d0dd61c81de17e8cc406a53290703503d3a6489e8ed4fde1a5e6dcfec2")

    def test_exact_403_classification_for_auth_numeric_draft_get_only(self):
        api=d.Api("x"*32)
        target=f"releases/{d.CONTINUATION_DRAFT}"
        error=d.urllib.error.HTTPError("https://example.invalid",403,"closed",{},None)
        with patch.object(api.opener,"open",side_effect=error):
            self.assertIs(api.request(target,missing=True),d.DRAFT_VISIBILITY_UNAVAILABLE)
            for path,kwargs in ((target,{}),(target,{"public":True}),
                    (target,{"public":True,"missing":True}),(target,{"data":{}}),
                    ("git/ref/tags/"+d.TARGET_TAG,{"missing":True}),
                    ("releases/1",{"missing":True}),("releases/latest",{})):
                with self.subTest(path=path,kwargs=kwargs),self.assertRaises(d.Refused):
                    api.request(path,**kwargs)
        for status in (401,429,500):
            with patch.object(api.opener,"open",side_effect=d.urllib.error.HTTPError(
                    "https://example.invalid",status,"closed",{},None)),self.assertRaises(d.Refused):
                api.request(target,missing=True)

    def test_exact_draft_read_recovery(self):
        def pins(a):
            return dict(self.continuation_pins(a),DRAFT_READ_FAILED_LOG_BYTES=len(a.read_log),
                        DRAFT_READ_FAILED_LOG_SHA=hashlib.sha256(a.read_log).hexdigest())
        env=dict(self.e,CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN=str(d.FAILED_PUBLISH_RUN),
                 CAFE_RUNNER_DRAFT_READ_FAILED_RUN=str(d.DRAFT_READ_FAILED_RUN))
        a=DraftReadRecoveryFixture()
        with patch.multiple(d,**pins(a)):d.dispatch(a,SOURCE,env)
        self.assertEqual(len(a.writes),1)
        self.assertEqual(a.writes[0][0],"actions/workflows/"+d.WORKFLOW+"/dispatches")
        self.assertEqual(a.writes[0][1]["inputs"],{"expected_publisher_source":SOURCE,
            "receipt_sha256":d.RECEIPT,"continuation_failed_publish_run":str(d.FAILED_PUBLISH_RUN)})
        edits=(
            lambda a,e:e.pop("CAFE_RUNNER_DRAFT_READ_FAILED_RUN"),
            lambda a,e:e.update(CAFE_RUNNER_DRAFT_READ_FAILED_RUN="123"),
            lambda a,e:e.pop("CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN"),
            lambda a,e:a.own.update(total_count=5),lambda a,e:a.all_own.update(total_count=5),
            lambda a,e:a.own["workflow_runs"][3].update(id=d.DRAFT_READ_FAILED_RUN+1),
            lambda a,e:a.all_own["workflow_runs"][3].update(run_attempt=2),
            lambda a,e:a.read_failed.update(conclusion="success"),lambda a,e:a.read_compare.update(status="diverged"),
            lambda a,e:a.read_jobs["jobs"][0].update(id=d.DRAFT_READ_FAILED_JOB+1),
            lambda a,e:a.read_jobs["jobs"][0]["steps"][2].update(conclusion="success"),
            lambda a,e:a.read_blobs.update({next(iter(a.read_blobs)):"0"*40}),
            lambda a,e:setattr(a,"read_log",b"protected workflow dispatch acknowledged"),
            lambda a,e:setattr(a,"draft",{"id":d.CONTINUATION_DRAFT,"assets":[{}]}),
            lambda a,e:a.releases.append({"id":d.CONTINUATION_DRAFT,"tag_name":d.TARGET_TAG}),
            lambda a,e:a.history.update(total_count=2),lambda a,e:a.full_history.update(total_count=2),
            lambda a,e:a.env.update(can_admins_bypass=True))
        for edit in edits:
            a=DraftReadRecoveryFixture();e=dict(env);bound=pins(a);edit(a,e)
            with patch.multiple(d,**bound),self.assertRaises(d.Refused):d.dispatch(a,SOURCE,e)
            self.assertEqual(a.writes,[])
        a=DraftReadRecoveryFixture();a.uncertain=True
        with patch.multiple(d,**pins(a)):
            with self.assertRaises(d.Refused):d.dispatch(a,SOURCE,env)
            self.assertEqual(len(a.writes),1)
            a.own["total_count"]=5
            with self.assertRaises(d.Refused):d.dispatch(a,SOURCE,env)
            self.assertEqual(len(a.writes),1)

    def test_continuation_uncertain_post_never_replayed(self):
        a=ContinuationFixture();a.uncertain=True
        env=dict(self.e,CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN=str(d.FAILED_PUBLISH_RUN))
        with patch.multiple(d,**self.continuation_pins(a)):
            with self.assertRaises(d.Refused):d.dispatch(a,SOURCE,env)
            self.assertEqual(len(a.writes),1)
            a.own["total_count"]=4
            with self.assertRaises(d.Refused):d.dispatch(a,SOURCE,env)
        self.assertEqual(len(a.writes),1)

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
