import json
import unittest
from unittest.mock import patch
from cafe_core_independent_pilot import BASE_PINS, BASE_SOURCE, BASE_VERSION, COMPARISON_BASELINE, COMPARISON_VERSION, COMPARISON_SOURCE, POST370_VERSION, POST370_SOURCE, POST370_BASE_PINS, COMPILE_LAYOUT_VERSION, COMPILE_LAYOUT_SOURCE, LAZY_TOOLS_VERSION, LAZY_TOOLS_SOURCE, LAZY_SETTINGS_VERSION, LAZY_SETTINGS_SOURCE, decode_receipt, prepare_review

SOURCE="2073358624a6a95c0b1f8de0da93d0ad3519f7ec"
VERSION="2026.12.25.1"
RUN="51786161828"
R={"tag":"cafe-github-core-v"+VERSION,"source":SOURCE,"runId":int(RUN),"runAttempt":1,
   "artifactId":20,"artifactSha256":"a"*64,"setupArtifactId":21,"setupArtifactSha256":"b"*64,
   "manifestSha256":"c"*64,"runtimeSha256":"d"*64,"proofSha256":"e"*64,"setupSha256":"f"*64,"setupProofSha256":"1"*64}
INFO={"prior_version":BASE_VERSION,"prior_source":BASE_SOURCE,"artifact_id":"20","artifact_sha":"a"*64,"setup_artifact_id":"21","setup_artifact_sha":"b"*64}

class Fake:
    def __init__(self,post370=False):
        self.rows={"actions/runs/"+RUN:{"run_attempt":1,"actor":{"login":"fabjoncela"}},
                   **{"releases/tags/"+tag:{"immutable":True,"assets":[{"name":name,"digest":"sha256:"+sha} for name,sha in pins.items()]} for tag,pins in (POST370_BASE_PINS if post370 else BASE_PINS).items()}}
        self.release_list=[]
        self.extra_jobs=[]
    def pages(self, endpoint, field):
        if endpoint.endswith("/jobs"):
            return [{"name":"fixtures","conclusion":"success","run_attempt":1},{"name":"candidate","conclusion":"success","run_attempt":1}]+self.extra_jobs
        if endpoint!="releases": raise ValueError("Unexpected fixture endpoint")
        return self.release_list
    def get(self,endpoint,missing=False):
        return self.rows.get(endpoint) if missing else self.rows[endpoint]

class ReviewTests(unittest.TestCase):
    def test_splash_lane_refuses_unverified_receipt_and_conflicting_modes(self):
        from cafe_core_independent_pilot import SPLASH_VERSION, SPLASH_BASE_VERSION, SPLASH_BASE_SOURCE, SPLASH_BASE_PINS
        self.assertEqual(SPLASH_BASE_VERSION,"2026.12.28.2")
        self.assertEqual(SPLASH_BASE_SOURCE,"b32b7c1bc2d9e2c480c648de003afd355829b31d")
        self.assertEqual(sum(map(len,SPLASH_BASE_PINS.values())),5)
        candidate={**R,"tag":"cafe-github-core-v"+SPLASH_VERSION}
        with patch("cafe_core_independent_pilot.prepare",side_effect=AssertionError("No unreviewed candidate API work")):
            for diagnostic,comparison,functional,post370 in ((True,False,False,False),(False,False,False,False),(True,True,False,False),(True,False,True,False),(True,False,False,True)):
                with self.assertRaises(ValueError):
                    prepare_review(Fake(),SPLASH_VERSION,SOURCE,RUN,candidate,diagnostic,comparison,functional,post370,True)
    def test_inline_splash_lane_has_distinct_exact_build(self):
        from cafe_core_independent_pilot import INLINE_SPLASH_VERSION, INLINE_SPLASH_RECEIPT, INLINE_SPLASH_SOURCE, SPLASH_RECEIPT, SPLASH_BASE_VERSION, SPLASH_BASE_SOURCE, SPLASH_BASE_PINS
        self.assertEqual(INLINE_SPLASH_VERSION,"2026.12.28.4")
        self.assertEqual(INLINE_SPLASH_SOURCE,"b06dada5f4ddfb99d2c0775122f2371801d10ba8")
        receipt=INLINE_SPLASH_RECEIPT
        self.assertEqual(decode_receipt(json.dumps(receipt)),receipt)
        run=str(receipt["runId"])
        self.assertEqual(run,"52369275326")
        info={**INFO,"prior_version":SPLASH_BASE_VERSION,"prior_source":SPLASH_BASE_SOURCE,
              "artifact_id":str(receipt["artifactId"]),"artifact_sha":receipt["artifactSha256"],
              "setup_artifact_id":str(receipt["setupArtifactId"]),"setup_artifact_sha":receipt["setupArtifactSha256"]}
        f=Fake()
        f.rows={"actions/runs/"+run:{"run_attempt":1,"actor":{"login":"fabjoncela"},"triggering_actor":{"login":"fabjoncela"}},
                **{"releases/tags/"+tag:{"immutable":True,"assets":[{"name":name,"digest":"sha256:"+digest} for name,digest in pins.items()]} for tag,pins in SPLASH_BASE_PINS.items()}}
        f.extra_jobs=[{"name":name,"conclusion":"skipped","run_attempt":1} for name in ("publish-home","continue-routine")]
        # Mocked API is a closed gate fixture only, not actual admission.
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(prepare_review(f,INLINE_SPLASH_VERSION,INLINE_SPLASH_SOURCE,run,receipt,True,False,False,False,True),info)
            for bad in (SPLASH_RECEIPT,{**receipt,"runtimeSha256":"0"*64},{**receipt,"runAttempt":2}):
                with self.assertRaises(ValueError):
                    prepare_review(f,INLINE_SPLASH_VERSION,INLINE_SPLASH_SOURCE,run,bad,True,False,False,False,True)
            with self.assertRaises(ValueError):
                prepare_review(f,"2026.12.28.3",receipt["source"],run,receipt,True,False,False,False,True)
            f.rows["actions/runs/"+run]["triggering_actor"]["login"]="github-actions[bot]"
            with self.assertRaises(ValueError):
                prepare_review(f,INLINE_SPLASH_VERSION,INLINE_SPLASH_SOURCE,run,receipt,True,False,False,False,True)
    def test_splash_exact_build_only_receipt_and_prior_proof(self):
        from cafe_core_independent_pilot import SPLASH_VERSION, SPLASH_SOURCE, SPLASH_BASE_VERSION, SPLASH_BASE_SOURCE, SPLASH_BASE_PINS, SPLASH_RECEIPT
        self.assertIsNotNone(SPLASH_RECEIPT)
        self.assertEqual(decode_receipt(json.dumps(SPLASH_RECEIPT)),SPLASH_RECEIPT)
        receipt=SPLASH_RECEIPT
        run=str(receipt["runId"])
        info={**INFO,"prior_version":SPLASH_BASE_VERSION,"prior_source":SPLASH_BASE_SOURCE,
              "artifact_id":str(receipt["artifactId"]),"artifact_sha":receipt["artifactSha256"],
              "setup_artifact_id":str(receipt["setupArtifactId"]),"setup_artifact_sha":receipt["setupArtifactSha256"]}
        def fresh():
            f=Fake()
            f.rows={"actions/runs/"+run:{"run_attempt":1,"actor":{"login":"fabjoncela"},"triggering_actor":{"login":"fabjoncela"}},
                    **{"releases/tags/"+tag:{"immutable":True,"assets":[{"name":name,"digest":"sha256:"+digest} for name,digest in pins.items()]} for tag,pins in SPLASH_BASE_PINS.items()}}
            f.extra_jobs=[{"name":name,"conclusion":"skipped","run_attempt":1} for name in ("publish-home","continue-routine")]
            return f
        # Mocked API data validates the closed gate only; no actual admission.
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(prepare_review(fresh(),SPLASH_VERSION,SPLASH_SOURCE,run,receipt,True,False,False,False,True),info)
            f=fresh();f.rows["actions/runs/"+run]["triggering_actor"]["login"]="github-actions[bot]"
            with self.assertRaises(ValueError):
                prepare_review(f,SPLASH_VERSION,SPLASH_SOURCE,run,receipt,True,False,False,False,True)
            f=fresh();f.extra_jobs[0]["conclusion"]="success"
            with self.assertRaises(ValueError):
                prepare_review(f,SPLASH_VERSION,SPLASH_SOURCE,run,receipt,True,False,False,False,True)
            f=fresh();f.release_list=[{"tag_name":receipt["tag"],"draft":True}]
            with self.assertRaises(ValueError):
                prepare_review(f,SPLASH_VERSION,SPLASH_SOURCE,run,receipt,True,False,False,False,True)
            for key in ("manifestSha256","setupSha256","proofSha256","runtimeSha256","setupProofSha256"):
                with self.assertRaises(ValueError):
                    prepare_review(fresh(),SPLASH_VERSION,SPLASH_SOURCE,run,{**receipt,key:"0"*64},True,False,False,False,True)
    def test_exact_managed_splash_lane_requires_new_receipt_baseline_and_nine_jobs(self):
        from cafe_core_independent_pilot import (MANAGED_SPLASH_VERSION as version,MANAGED_SPLASH_SOURCE as source,MANAGED_SPLASH_RECEIPT as receipt,MANAGED_SPLASH_BASE_VERSION,MANAGED_SPLASH_BASE_SOURCE,MANAGED_SPLASH_BASE_PINS,MANAGED_SPLASH_BASE_IDS,MANAGED_SPLASH_JOB_STEPS,MANAGED_SPLASH_SKIPPED_JOBS)
        self.assertEqual(version,"2026.12.29.1")
        self.assertEqual(MANAGED_SPLASH_BASE_VERSION,"2026.12.28.4")
        self.assertEqual(decode_receipt(json.dumps(receipt)),receipt)
        run=str(receipt["runId"])
        info={**INFO,"prior_version":MANAGED_SPLASH_BASE_VERSION,"prior_source":MANAGED_SPLASH_BASE_SOURCE,"artifact_id":str(receipt["artifactId"]),"artifact_sha":receipt["artifactSha256"],"setup_artifact_id":str(receipt["setupArtifactId"]),"setup_artifact_sha":receipt["setupArtifactSha256"]}
        class ManagedFake(Fake):
            def __init__(self):
                super().__init__()
                self.rows={"actions/runs/"+run:{"run_attempt":1,"actor":{"login":"fabjoncela"},"triggering_actor":{"login":"fabjoncela"}},
                           **{"releases/tags/"+tag:{"id":MANAGED_SPLASH_BASE_IDS[tag],"tag_name":tag,"immutable":True,"draft":False,"prerelease":True,"published_at":"fixture", "assets":[{"name":name,"digest":"sha256:"+digest} for name,digest in pins.items()]} for tag,pins in MANAGED_SPLASH_BASE_PINS.items()}}
                self.jobs=[{"name":name,"conclusion":"success","status":"completed","run_attempt":1,"steps":[{"name":step,"conclusion":"success"} for step in steps]} for name,steps in MANAGED_SPLASH_JOB_STEPS.items()]+[{"name":name,"conclusion":"skipped","status":"completed","run_attempt":1,"steps":[]} for name in MANAGED_SPLASH_SKIPPED_JOBS]
            def pages(self,endpoint,field):
                if endpoint.endswith("/jobs"): return self.jobs
                return super().pages(endpoint,field)
        def invoke(f,r=receipt):return prepare_review(f,version,source,run,r,True,False,False,False,True)
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(invoke(ManagedFake()),info)
            for key in ("artifactSha256","manifestSha256","runtimeSha256","proofSha256","setupArtifactSha256","setupSha256","setupProofSha256"):
                with self.assertRaises(ValueError):invoke(ManagedFake(),{**receipt,key:"0"*64})
            for field,value in (("runId",1),("runAttempt",2),("source","0"*40)):
                with self.assertRaises(ValueError):invoke(ManagedFake(),{**receipt,field:value})
            for mutation in (lambda j:j.pop(),lambda j:j.append(j[0]),lambda j:j[0].update(run_attempt=2),lambda j:j[0].update(status="waiting"),lambda j:j[0].update(conclusion="failure"),lambda j:j[0]["steps"].clear(),lambda j:j[-1].update(conclusion="success")):
                f=ManagedFake();mutation(f.jobs)
                with self.assertRaises(ValueError):invoke(f)
            f=ManagedFake();f.rows["actions/runs/"+run]["triggering_actor"]["login"]="github-actions[bot]"
            with self.assertRaises(ValueError):invoke(f)
            f=ManagedFake();f.release_list=[{"tag_name":receipt["tag"],"draft":True}]
            with self.assertRaises(ValueError):invoke(f)
            tag="cafe-github-core-v"+MANAGED_SPLASH_BASE_VERSION
            for field,value in (("id",1),("immutable",False),("draft",True),("prerelease",False),("tag_name","other")):
                f=ManagedFake();f.rows["releases/tags/"+tag][field]=value
                with self.assertRaises(ValueError):invoke(f)
            f=ManagedFake();f.rows["releases/tags/"+tag]["assets"][0]["digest"]="sha256:"+"0"*64
            with self.assertRaises(ValueError):invoke(f)
            for modes in ((False,False,False,False),(True,True,False,False),(True,False,True,False),(True,False,False,True)):
                with self.assertRaises(ValueError):prepare_review(ManagedFake(),version,source,run,receipt,*modes,True)
    def test_receipt_exact(self):
        self.assertEqual(decode_receipt(json.dumps(R)),R)
        for raw in (json.dumps({**R,"extra":True}),json.dumps({**R,"runAttempt":True}),json.dumps({**R,"proofSha256":"bad"}),json.dumps(R)[:-1]+',"source":"'+SOURCE+'"}'):
            with self.assertRaises(ValueError): decode_receipt(raw)
    def test_diagnostic_exact_separate_candidate(self):
        version="2026.12.25.2"; source="f895bb77a3779f3283b8db49dcd044bd4a76672d"
        r={**R,"tag":"cafe-github-core-v"+version,"source":source}
        with patch("cafe_core_independent_pilot.prepare",return_value=INFO):
            self.assertEqual(prepare_review(Fake(),version,source,RUN,r,True),INFO)
            with self.assertRaises(ValueError): prepare_review(Fake(),version,source,RUN,r,False)
            with self.assertRaises(ValueError): prepare_review(Fake(),VERSION,SOURCE,RUN,R,True)
    def test_same_host_comparison_is_exact_and_separate(self):
        candidate={**R,"tag":"cafe-github-core-v"+COMPARISON_VERSION,"source":COMPARISON_SOURCE}
        with patch("cafe_core_independent_pilot.prepare",return_value=INFO):
            self.assertEqual(prepare_review(Fake(),COMPARISON_VERSION,COMPARISON_SOURCE,RUN,candidate,True,True),INFO)
            for flags in ((True,False),(False,True)):
                with self.assertRaises(ValueError):
                    prepare_review(Fake(),COMPARISON_VERSION,COMPARISON_SOURCE,RUN,candidate,*flags)
            with self.assertRaises(ValueError):
                prepare_review(Fake(),"2026.12.25.2",COMPARISON_BASELINE["source"],RUN,{**R,"tag":COMPARISON_BASELINE["tag"],"source":COMPARISON_BASELINE["source"]},True,True)
        self.assertEqual(decode_receipt(json.dumps(COMPARISON_BASELINE)),COMPARISON_BASELINE)
        self.assertEqual(COMPARISON_BASELINE["runId"],51791598700)
        self.assertEqual(COMPARISON_BASELINE["artifactId"],17850413052)
        self.assertEqual(COMPARISON_BASELINE["setupArtifactId"],17851445312)
    def test_combined_functional_requires_exact_separate_pair(self):
        candidate={**R,"tag":"cafe-github-core-v"+COMPARISON_VERSION,"source":COMPARISON_SOURCE}
        with patch("cafe_core_independent_pilot.prepare",return_value=INFO):
            self.assertEqual(prepare_review(Fake(),COMPARISON_VERSION,COMPARISON_SOURCE,RUN,candidate,False,False,True),INFO)
            for flags in ((True,False,True),(True,True,True),(False,False,False)):
                with self.assertRaises(ValueError):
                    prepare_review(Fake(),COMPARISON_VERSION,COMPARISON_SOURCE,RUN,candidate,*flags)
            with self.assertRaises(ValueError): prepare_review(Fake(),VERSION,SOURCE,RUN,R,False,False,True)
    def test_post370_requires_exact_published_baseline_and_unpublished_candidate(self):
        candidate={**R,"tag":"cafe-github-core-v"+POST370_VERSION,"source":POST370_SOURCE}
        info={**INFO,"prior_version":COMPARISON_VERSION,"prior_source":COMPARISON_SOURCE}
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(prepare_review(Fake(post370=True),POST370_VERSION,POST370_SOURCE,RUN,candidate,True,False,False,True),info)
            for flags in ((False,False,False,True),(True,True,False,True),(True,False,True,True),(True,False,False,False)):
                with self.assertRaises(ValueError):
                    prepare_review(Fake(post370=True),POST370_VERSION,POST370_SOURCE,RUN,candidate,*flags)
            with self.assertRaises(ValueError):
                prepare_review(Fake(post370=True),POST370_VERSION,"0"*40,RUN,candidate,True,False,False,True)
            for tag in (candidate["tag"],"cafe-github-core-setup-v"+POST370_VERSION):
                f=Fake(post370=True);f.release_list=[{"tag_name":tag,"draft":True}]
                with self.assertRaises(ValueError):
                    prepare_review(f,POST370_VERSION,POST370_SOURCE,RUN,candidate,True,False,False,True)
            f=Fake(post370=True);f.rows["releases/tags/cafe-github-core-v"+COMPARISON_VERSION]["assets"][0]["digest"]="sha256:"+"0"*64
            with self.assertRaises(ValueError):
                prepare_review(f,POST370_VERSION,POST370_SOURCE,RUN,candidate,True,False,False,True)
            f=Fake(post370=True);f.rows["releases/tags/cafe-github-core-setup-v"+COMPARISON_VERSION]["immutable"]=False
            with self.assertRaises(ValueError):
                prepare_review(f,POST370_VERSION,POST370_SOURCE,RUN,candidate,True,False,False,True)
        with patch("cafe_core_independent_pilot.prepare",return_value=INFO):
            with self.assertRaises(ValueError):
                prepare_review(Fake(post370=True),POST370_VERSION,POST370_SOURCE,RUN,candidate,True,False,False,True)

    def test_compile_layout_exact_build_only_and_separate(self):
        version,source=COMPILE_LAYOUT_VERSION,COMPILE_LAYOUT_SOURCE
        candidate={**R,"tag":"cafe-github-core-v"+version,"source":source}
        info={**INFO,"prior_version":COMPARISON_VERSION,"prior_source":COMPARISON_SOURCE}
        def fresh():
            f=Fake(post370=True)
            f.extra_jobs=[{"name":name,"conclusion":"skipped","run_attempt":1} for name in ("publish-home","continue-routine")]
            return f
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(prepare_review(fresh(),version,source,RUN,candidate,True),info)
            for flags in ((False,False,False,False),(True,True,False,False),(True,False,True,False),(True,False,False,True)):
                with self.assertRaises(ValueError): prepare_review(fresh(),version,source,RUN,candidate,*flags)
            with self.assertRaises(ValueError): prepare_review(fresh(),version,"0"*40,RUN,candidate,True)
            for name in ("publish-home","continue-routine"):
                f=fresh(); next(j for j in f.extra_jobs if j["name"]==name)["conclusion"]="success"
                with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True)
            f=fresh();f.extra_jobs=[]
            with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True)
            f=fresh();f.release_list=[{"tag_name":candidate["tag"],"draft":True}]
            with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True)
    def test_lazy_tools_exact_ab_build_only(self):
        version,source=LAZY_TOOLS_VERSION,LAZY_TOOLS_SOURCE
        candidate={**R,"tag":"cafe-github-core-v"+version,"source":source}
        info={**INFO,"prior_version":COMPARISON_VERSION,"prior_source":COMPARISON_SOURCE}
        def fresh():
            f=Fake(post370=True)
            f.extra_jobs=[{"name":name,"conclusion":"skipped","run_attempt":1} for name in ("publish-home","continue-routine")]
            return f
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(prepare_review(fresh(),version,source,RUN,candidate,True,False,False,True),info)
            for flags in ((True,False,False,False),(False,False,False,True),(True,True,False,True),(True,False,True,True)):
                with self.assertRaises(ValueError): prepare_review(fresh(),version,source,RUN,candidate,*flags)
            with self.assertRaises(ValueError): prepare_review(fresh(),version,"0"*40,RUN,candidate,True,False,False,True)
            for name in ("publish-home","continue-routine"):
                f=fresh();next(j for j in f.extra_jobs if j["name"]==name)["conclusion"]="success"
                with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True,False,False,True)
            f=fresh();f.release_list=[{"tag_name":"cafe-github-core-setup-v"+version,"draft":True}]
            with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True,False,False,True)
            f=fresh();f.rows["releases/tags/cafe-github-core-v"+COMPARISON_VERSION]["immutable"]=False
            with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True,False,False,True)
    def test_lazy_settings_exact_ab_build_only(self):
        version,source=LAZY_SETTINGS_VERSION,LAZY_SETTINGS_SOURCE
        candidate={**R,"tag":"cafe-github-core-v"+version,"source":source}
        info={**INFO,"prior_version":COMPARISON_VERSION,"prior_source":COMPARISON_SOURCE}
        def fresh():
            f=Fake(post370=True)
            f.extra_jobs=[{"name":name,"conclusion":"skipped","run_attempt":1} for name in ("publish-home","continue-routine")]
            return f
        with patch("cafe_core_independent_pilot.prepare",return_value=info):
            self.assertEqual(prepare_review(fresh(),version,source,RUN,candidate,True,False,False,True),info)
            for flags in ((True,False,False,False),(False,False,False,True),(True,True,False,True),(True,False,True,True)):
                with self.assertRaises(ValueError): prepare_review(fresh(),version,source,RUN,candidate,*flags)
            with self.assertRaises(ValueError): prepare_review(fresh(),version,"0"*40,RUN,candidate,True,False,False,True)
            for name in ("publish-home","continue-routine"):
                f=fresh();next(j for j in f.extra_jobs if j["name"]==name)["conclusion"]="success"
                with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True,False,False,True)
            f=fresh();f.release_list=[{"tag_name":"cafe-github-core-setup-v"+version,"draft":True}]
            with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True,False,False,True)
            f=fresh();f.rows["releases/tags/cafe-github-core-v"+COMPARISON_VERSION]["immutable"]=False
            with self.assertRaises(ValueError): prepare_review(f,version,source,RUN,candidate,True,False,False,True)
    def test_independent_baseline_and_candidate(self):
        with patch("cafe_core_independent_pilot.prepare",return_value=INFO):
            self.assertEqual(prepare_review(Fake(),VERSION,SOURCE,RUN,R),INFO)
            for wrong in ({**R,"runAttempt":2},{**R,"setupArtifactSha256":"4"*64},{**R,"source":"0"*40}):
                with self.assertRaises(ValueError): prepare_review(Fake(),VERSION,SOURCE,RUN,wrong)
            f=Fake();f.rows["releases/tags/"+R["tag"]]={}
            with self.assertRaises(ValueError): prepare_review(f,VERSION,SOURCE,RUN,R)
            f=Fake();next(v for k,v in f.rows.items() if k.startswith("releases/tags/"))["immutable"]=False
            with self.assertRaises(ValueError): prepare_review(f,VERSION,SOURCE,RUN,R)
            f=Fake();f.rows["actions/runs/"+RUN]["actor"]["login"]="github-actions[bot]"
            with self.assertRaises(ValueError): prepare_review(f,VERSION,SOURCE,RUN,R)

if __name__=="__main__": unittest.main()
