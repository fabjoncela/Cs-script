import json
import unittest
from unittest.mock import patch
from cafe_core_independent_pilot import BASE_PINS, BASE_SOURCE, BASE_VERSION, COMPARISON_BASELINE, COMPARISON_VERSION, COMPARISON_SOURCE, decode_receipt, prepare_review

SOURCE="2073358624a6a95c0b1f8de0da93d0ad3519f7ec"
VERSION="2026.12.25.1"
RUN="51786161828"
R={"tag":"cafe-github-core-v"+VERSION,"source":SOURCE,"runId":int(RUN),"runAttempt":1,
   "artifactId":20,"artifactSha256":"a"*64,"setupArtifactId":21,"setupArtifactSha256":"b"*64,
   "manifestSha256":"c"*64,"runtimeSha256":"d"*64,"proofSha256":"e"*64,"setupSha256":"f"*64,"setupProofSha256":"1"*64}
INFO={"prior_version":BASE_VERSION,"prior_source":BASE_SOURCE,"artifact_id":"20","artifact_sha":"a"*64,"setup_artifact_id":"21","setup_artifact_sha":"b"*64}

class Fake:
    def __init__(self):
        self.rows={"actions/runs/"+RUN:{"run_attempt":1,"actor":{"login":"fabjoncela"}},
                   **{"releases/tags/"+tag:{"immutable":True,"assets":[{"name":name,"digest":"sha256:"+sha} for name,sha in pins.items()]} for tag,pins in BASE_PINS.items()}}
    def get(self,endpoint,missing=False):
        return self.rows.get(endpoint) if missing else self.rows[endpoint]

class ReviewTests(unittest.TestCase):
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
