import copy
import unittest
from unittest.mock import patch
from cafe_core_published_291_acceptance import (
    WORKFLOW, PAIRS, REPO, RECEIPT, SOURCE, VERSION, PRIOR_SOURCE, PRIOR_VERSION,
    require_owner, verify_published,
)
from cafe_core_independent_pilot import MANAGED_SPLASH_JOB_STEPS, MANAGED_SPLASH_SKIPPED_JOBS

INFO = {"version": VERSION, "source": SOURCE, "build_run": str(RECEIPT["runId"]),
        "prior_version": PRIOR_VERSION, "prior_source": PRIOR_SOURCE,
        "artifact_id": str(RECEIPT["artifactId"]), "artifact_sha": RECEIPT["artifactSha256"],
        "setup_artifact_id": str(RECEIPT["setupArtifactId"]), "setup_artifact_sha": RECEIPT["setupArtifactSha256"]}
OWNER = dict(zip(("GITHUB_ACTIONS","GITHUB_REPOSITORY","GITHUB_EVENT_NAME","GITHUB_REF",
                 "GITHUB_WORKFLOW_REF","GITHUB_ACTOR","GITHUB_TRIGGERING_ACTOR","GITHUB_RUN_ATTEMPT"),
                ("true",REPO,"workflow_dispatch","refs/heads/main",WORKFLOW,"fabjoncela","fabjoncela","1")))


class Fake:
    def __init__(self):
        self.rows = {"actions/runs/"+INFO["build_run"]: {"run_attempt":1,
                     "actor":{"login":"fabjoncela"}, "triggering_actor":{"login":"fabjoncela"}}}
        self.jobs = [{"name":name,"run_attempt":1,"status":"completed","conclusion":"success",
                      "steps":[{"name":step,"conclusion":"success"} for step in steps]}
                     for name,steps in MANAGED_SPLASH_JOB_STEPS.items()]
        self.jobs += [{"name":name,"run_attempt":1,"status":"completed","conclusion":"skipped","steps":[]}
                      for name in MANAGED_SPLASH_SKIPPED_JOBS]
        for tag,(release_id,source,_,numeric,digests) in PAIRS.items():
            self.rows["git/ref/tags/"+tag] = {"ref":"refs/tags/"+tag,"object":{"type":"commit","sha":source}}
            release={"id":release_id,"tag_name":tag,"immutable":True,"draft":False,
                     "prerelease":True,"published_at":"fixture","assets":[
                         {"id":asset_id,"name":name,"size":size,
                          "digest":"sha256:"+digests[name],"state":"uploaded"} for name,(asset_id,size) in numeric.items()]}
            self.rows["releases/tags/"+tag] = copy.deepcopy(release)
            self.rows["releases/"+str(release_id)] = copy.deepcopy(release)

    def get(self, endpoint):
        return self.rows[endpoint]

    def pages(self, endpoint, field):
        assert endpoint=="actions/runs/"+INFO["build_run"]+"/jobs" and field=="jobs"
        return self.jobs


class PublishedCore291Tests(unittest.TestCase):
    def test_owner_gate(self):
        require_owner(OWNER)
        for key in OWNER:
            with self.subTest(key=key), self.assertRaises(ValueError):
                require_owner({**OWNER,key:"unknown"})

    @patch("cafe_core_published_291_acceptance.prepare",return_value=INFO)
    def test_exact_published_pair_and_original_run(self, prepare):
        f=Fake()
        batches=verify_published(f)
        prepare.assert_called_once_with(f,VERSION,SOURCE,INFO["build_run"])
        self.assertEqual({b["folder"] for b in batches},{"runtime-public","setup-public","next-runtime-public","next-setup-public"})
        self.assertEqual(sum(len(b["assets"]) for b in batches),10)
        self.assertEqual({b["tag"] for b in batches},set(PAIRS))
        self.assertEqual({k["name"] for b in batches if b["folder"]=="next-runtime-public" for k in b["assets"]},
                         {"cafe-core-runtime.manifest.json","cafe-core-runtime.zip","runtime-proof.jsonl"})

    def test_original_archive_selection_not_replaced(self):
        for key in INFO:
            with self.subTest(key=key), patch("cafe_core_published_291_acceptance.prepare",return_value={**INFO,key:"changed"}):
                with self.assertRaises(ValueError):
                    verify_published(Fake())

    @patch("cafe_core_published_291_acceptance.prepare",return_value=INFO)
    def test_original_run_and_exact_jobs_fail_closed(self,_):
        for key,val in (("run_attempt",True),("run_attempt",2),("actor",{}),("triggering_actor",{"login":"other"})):
            f=Fake();f.rows["actions/runs/"+INFO["build_run"]][key]=val
            with self.assertRaises(ValueError):verify_published(f)
        for change in (lambda jobs:jobs.pop(), lambda jobs:jobs[0].update(conclusion="failure"),
                       lambda jobs:jobs[0]["steps"].clear(),lambda jobs:jobs[-1].update(conclusion="success")):
            f=Fake();change(f.jobs)
            with self.assertRaises(ValueError):verify_published(f)

    @patch("cafe_core_published_291_acceptance.prepare",return_value=INFO)
    def test_each_tag_and_numeric_asset_identity_fail_closed(self,_):
        for tag,(release_id,_,_,_,_) in PAIRS.items():
            f=Fake();f.rows["git/ref/tags/"+tag]["object"]["sha"]="0"*40
            with self.assertRaises(ValueError):verify_published(f)
            f=Fake();f.rows["git/ref/tags/"+tag]["object"]["type"]="tag"
            with self.assertRaises(ValueError):verify_published(f)
            for endpoint in ("releases/tags/"+tag,"releases/"+str(release_id)):
                for change in (lambda r:r.update(id=1),lambda r:r.update(draft=True),
                               lambda r:r.update(immutable=False),lambda r:r.update(prerelease=False),
                               lambda r:r["assets"].pop(),lambda r:r["assets"].append(r["assets"][0]),
                               lambda r:r["assets"][0].update(state="new"),lambda r:r["assets"][0].update(id=True),
                               lambda r:r["assets"][0].update(id=1),lambda r:r["assets"][0].update(size=2),
                               lambda r:r["assets"][0].update(digest="sha256:"+"0"*64)):
                    with self.subTest(endpoint=endpoint,mutation=change):
                        f=Fake();change(f.rows[endpoint])
                        with self.assertRaises(ValueError):verify_published(f)


if __name__ == "__main__":
    unittest.main()
