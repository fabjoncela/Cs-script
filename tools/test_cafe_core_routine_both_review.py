"""Inert API + actual disposable first-parent Git tests for disarmed RoutineBoth."""
import copy
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile

from cafe_core_plan_sync_review import CORE, SETUP, initial_plan_proposal
from cafe_core_routine_both_review import PILOT, PROMOTER, PILOT_JOBS, review_routine_both, compare_review_snapshots
from cafe_routine_releases import PLAN, REPO
from test_cafe_core_plan_sync_review import ReadOnlyFixture, OLD, V, RUN

PILOT_ID=901
RECEIPT_ID=902
PROMOTION_ID=903


def archive(row, extra=False):
    output=io.BytesIO()
    with zipfile.ZipFile(output,"w") as z:
        z.writestr("routine-core-receipt.json", (row if isinstance(row,str) else json.dumps(row,separators=(",",":"))))
        if extra:z.writestr("extra","bad")
    return output.getvalue()


class RoutineApi(ReadOnlyFixture):
    def __init__(self, base, source, pr_head, head, blob):
        super().__init__(head)
        self.refs[CORE+V]=source
        self.run.update(head_sha=source)
        for item in self.artifacts:item["workflow_run"]["head_sha"]=source
        self.pr={"number":19,"state":"closed","merged":True,"merged_by":{"login":"fabjoncela"},
                 "merge_commit_sha":source,"base":{"repo":{"full_name":REPO},"ref":"main"},
                 "head":{"repo":{"full_name":REPO},"sha":pr_head}}
        self.pilot={"id":PILOT_ID,"display_title":f"Pilot Core {V} {source} {RUN}","event":"workflow_dispatch",
                    "head_branch":"main","head_sha":head,"status":"completed","conclusion":"success",
                    "run_attempt":1,"path":".github/workflows/"+PILOT,
                    "actor":{"login":"github-actions[bot]"},"triggering_actor":{"login":"github-actions[bot]"},
                    "repository":{"full_name":REPO},"head_repository":{"full_name":REPO}}
        self.pilots=[self.pilot]
        self.pilot_jobs=[{"name":n,"conclusion":"success","run_attempt":1} for n in PILOT_JOBS]
        self.receipt={"id":RECEIPT_ID,"name":"routine-core-pilot-receipt","expired":False,
                      "workflow_run":{"id":PILOT_ID,"head_sha":head}}
        self.set_blob(blob)
        self.promotions=[]
    def set_blob(self,blob):
        self.receipt.update(size_in_bytes=len(blob),digest="sha256:"+hashlib.sha256(blob).hexdigest())
    def get(self,path,missing=False):
        if path=="pulls/19":return copy.deepcopy(self.pr)
        if path==f"actions/runs/{PILOT_ID}":return copy.deepcopy(self.pilot)
        if path==f"actions/artifacts/{RECEIPT_ID}":return copy.deepcopy(self.receipt)
        if path==f"actions/runs/{PROMOTION_ID}":return copy.deepcopy(self.promotions[0])
        return super().get(path,missing)
    def pages(self,path,field,**query):
        if path==f"commits/{self.pr['merge_commit_sha']}/pulls":return [copy.deepcopy(self.pr)]
        if path==f"actions/workflows/{PILOT}/runs":return copy.deepcopy(self.pilots)
        if path==f"actions/workflows/{PROMOTER}/runs":return copy.deepcopy(self.promotions)
        if path==f"actions/runs/{PILOT_ID}/attempts/1/jobs":return copy.deepcopy(self.pilot_jobs)
        if path==f"actions/runs/{PILOT_ID}/artifacts":return [copy.deepcopy(self.receipt)]
        return super().pages(path,field,**query)


class RoutineBothTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix="cafe-routine-both-review-")
        self.addCleanup(self.temp.cleanup)
        self.repo=Path(self.temp.name)
        self.git("init")
        self.git("config","user.name","Fixture")
        self.git("config","user.email","fixture@example.invalid")
        self.plan=self.repo/PLAN
        self.plan.parent.mkdir()
        self.write_plan(OLD)
        self.git("add",PLAN);self.git("commit","-m","base")
        self.base=self.git("rev-parse","HEAD")
        self.proposal=initial_plan_proposal(ReadOnlyFixture(self.base, staged=False),V,self.base)
        self.branch=self.git("branch","--show-current")
        self.git("checkout","-b","review/fixture")
        self.write_plan(V)
        intent=self.repo/".github/cafe-core-routine-both-intent.json"
        intent.write_text(json.dumps(self.proposal,separators=(",",":"))+"\n")
        self.git("add",PLAN,str(intent));self.git("commit","-m","source intent")
        self.pr_head=self.git("rev-parse","HEAD")
        self.git("checkout",self.branch)
        self.git("merge","--no-ff","review/fixture","-m","owner-reviewed source intent")
        self.source=self.git("rev-parse","HEAD")
        (self.repo/"fixture.txt").write_text("docs only")
        self.git("add","fixture.txt");self.git("commit","-m","docs")
        self.head=self.git("rev-parse","HEAD")
        self.row={"tag":CORE+V,"source":self.source,"runId":int(RUN),"artifactId":5,
                  "artifactSha256":"d"*64,"setupArtifactId":6,"setupArtifactSha256":"e"*64,
                  **{n:"a"*64 for n in ("manifestSha256","runtimeSha256","proofSha256","setupSha256","setupProofSha256")}}
        self.blob=archive(self.row)
        self.api=RoutineApi(self.base,self.source,self.pr_head,self.head,self.blob)
    def write_plan(self,v):
        self.plan.write_text(json.dumps({"schema":1,"family":"Core","version":v})+"\n")
    def git(self,*args):
        return subprocess.check_output(["git","-C",str(self.repo),*args],text=True,stderr=subprocess.DEVNULL).strip()
    def review(self,**kw):
        args=dict(version=V,source=self.source,head=self.head,build_run=int(RUN),pilot_id=PILOT_ID,
                  owner_pr=19,proposal=self.proposal,receipt_archive=self.blob,
                  policy={"routineBuild":True,"routineBoth":True,"legacyAutoPromote":False})
        args.update(kw)
        return review_routine_both(self.api,self.repo,**args)
    def current(self):
        return {**self.api.pilot,"id":PROMOTION_ID,"display_title":f"Promote Cafe Core RoutineBoth {V}",
                "path":".github/workflows/"+PROMOTER,"status":"in_progress","conclusion":None}
    def test_exact_owner_source_prior_receipt_and_current_protected_reread(self):
        before=self.review()
        self.assertFalse(before["dispatchAuthorized"]);self.assertFalse(before["publicationAuthorized"])
        self.assertTrue(before["nativeProofRequired"])
        self.assertEqual(before["evidence"]["bound"]["prior"]["version"],OLD)
        canonical=json.dumps([self.row],sort_keys=True,separators=(",",":"))
        self.assertEqual(before["evidence"]["receipt"]["pairSha256"],hashlib.sha256(canonical.encode()).hexdigest())
        self.assertEqual(self.git("status","--porcelain"),"")
        self.api.promotions=[self.current()]
        with self.assertRaises(ValueError):self.review()
        after=self.review(current_promotion_run=PROMOTION_ID)
        self.assertTrue(compare_review_snapshots(before,after))
        changed=copy.deepcopy(after);changed["evidence"]["receipt"]["pairSha256"]="0"*64
        with self.assertRaises(ValueError):compare_review_snapshots(before,changed)
    def test_snapshot_must_remain_closed_and_typed(self):
        snapshot=self.review()
        for key,value in (("schema",True),("schema",2),("nativeProofRequired",False),
                          ("nativeProofRequired",1),("dispatchAuthorized",0),
                          ("unauthorized",False),("evidence",{})):
            modified={**snapshot,key:value}
            with self.assertRaises(ValueError):compare_review_snapshots(modified,modified)
        modified=copy.deepcopy(snapshot)
        modified["evidence"]["pilotRun"]=float(modified["evidence"]["pilotRun"])
        with self.assertRaises(ValueError):compare_review_snapshots(snapshot,modified)
    def test_merged_plan_bytes_must_equal_exact_pr_head(self):
        # A merge tree can contain a differently serialized but semantically
        # identical plan. The two original parents alone do not exclude it.
        self.git("reset","--hard",self.source)
        self.plan.write_text(json.dumps({"schema":1,"family":"Core","version":V},
                                        indent=2)+"\n")
        self.git("add",PLAN);self.git("commit","--amend","--no-edit")
        modified_source=self.git("rev-parse","HEAD")
        self.api.pr["merge_commit_sha"]=modified_source
        with self.assertRaisesRegex(ValueError,"Merged plan bytes differ"):
            self.review(source=modified_source,head=modified_source)
    def test_receipt_must_be_one_standalone_object(self):
        valid=json.dumps(self.row,separators=(",",":"))
        for raw in (valid+',{"tag":"other"}', '['+valid+']', 'null',
                    valid[:-1]+',"TAG":"other"}'):
            blob=archive(raw);self.api.set_blob(blob)
            with self.assertRaises(ValueError):self.review(receipt_archive=blob)
    def test_default_off_conflicting_policy_and_wrong_owner(self):
        for p in ({"routineBuild":False,"routineBoth":True,"legacyAutoPromote":False},
                  {"routineBuild":True,"routineBoth":False,"legacyAutoPromote":False},
                  {"routineBuild":True,"routineBoth":True,"legacyAutoPromote":True}):
            with self.assertRaises(ValueError):self.review(policy=p)
        self.api.pr["merged_by"]["login"]="other"
        with self.assertRaises(ValueError):self.review()
        self.api.pr["merged_by"]["login"]="fabjoncela";self.api.pr["head"]["sha"]=self.head
        with self.assertRaises(ValueError):self.review()
    def test_unresolved_draft_partial_and_duplicate_pilot_refused(self):
        self.api.tags["untagged-fixture"]={"tag_name":"untagged-fixture","draft":True,"name":"Cafe Internet Cafe core runtime"}
        with self.assertRaises(ValueError):self.review()
        self.api.tags.pop("untagged-fixture")
        removed=self.api.tags.pop(SETUP+OLD)
        with self.assertRaises(ValueError):self.review()
        self.api.tags[SETUP+OLD]=removed
        self.api.pilots.append(copy.deepcopy(self.api.pilot))
        with self.assertRaises(ValueError):self.review()
    def test_wrong_pilot_attempt_job_actor_and_receipt_bytes_refused(self):
        for key,value in (("run_attempt",2),("actor",{"login":"fabjoncela"}),("head_sha",self.base)):
            old=self.api.pilot[key];self.api.pilot[key]=value
            with self.assertRaises(ValueError):self.review()
            self.api.pilot[key]=old
        self.api.pilot_jobs[0]["conclusion"]="skipped"
        with self.assertRaises(ValueError):self.review()
        self.api.pilot_jobs[0]["conclusion"]="success"
        with self.assertRaises(ValueError):self.review(receipt_archive=self.blob+b"bad")
        altered={**self.row,"artifactId":9}
        blob=archive(altered);self.api.set_blob(blob)
        with self.assertRaises(ValueError):self.review(receipt_archive=blob)
        blob=archive(self.row,extra=True);self.api.set_blob(blob)
        with self.assertRaises(ValueError):self.review(receipt_archive=blob)
    def test_previous_manual_failed_or_competing_promotion_refused(self):
        for promotion in ({**self.current(),"display_title":f"Promote Cafe Core Both {V}"},
                          {**self.current(),"status":"completed","conclusion":"failure"},
                          {**self.current(),"run_attempt":2}):
            self.api.promotions=[promotion]
            with self.assertRaises(ValueError):self.review(current_promotion_run=PROMOTION_ID)
        self.api.promotions=[self.current(),self.current()]
        with self.assertRaises(ValueError):self.review(current_promotion_run=PROMOTION_ID)


if __name__=="__main__":unittest.main()
