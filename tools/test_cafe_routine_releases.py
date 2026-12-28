import copy
import json
import unittest

from cafe_routine_releases import parse_plan, route, REPO, FAMILIES, GitHub, wait_for_continuation
from cafe_core_routine_pilot import prepare, prepare_manual, MANUAL_RECEIPT, MANUAL_PRIOR_SOURCE, MANUAL_PRIOR_PINS, MANUAL_PRIOR_OBJECTS, MANUAL_TAG_OBJECT, verify_build_tag, MANUAL_284_RECEIPT, MANUAL_284_PRIOR_SOURCE, MANUAL_284_PRIOR_PINS, MANUAL_284_PRIOR_OBJECTS
from unittest.mock import patch

SOURCE = "a" * 40
VERSION = "2026.12.24.99"
DIGEST = "sha256:" + "b" * 64
RUN_ID = 123


def tag(family):
    return "cafe-github-" + FAMILIES[family][0] + "-v" + VERSION


class Fixture:
    def __init__(self, family="Core", staged=True):
        self.family = family
        self.tag = tag(family)
        self.workflow = FAMILIES[family][1]
        self.refs = {self.tag: SOURCE}
        self.releases = []
        self.runs = []
        self.promotion_runs = []
        self.pilot_runs = []
        self.posts = []
        self.checks = 0
        self.stale = False
        self.starter_available = True
        self.jobs = [
            {"name":"fixtures", "conclusion":"success"},
            {"name":"candidate", "conclusion":"success"},
            {"name":"publish-home", "conclusion":"skipped"},
        ]
        self.artifacts = [
            {"name": name, "expired": False, "digest": DIGEST}
            for name in ("cafe-github-runtime-review-not-for-install","cafe-github-core-setup-not-activated",
                         "cafe-github-home-controller-not-activated","cafe-github-starter-pilot-inputs")
        ]
        if staged:
            self.runs.append({"id": RUN_ID, "head_sha": SOURCE, "head_branch": self.tag,
                              "event": "workflow_dispatch", "path": ".github/workflows/" + self.workflow,
                              "status": "completed", "conclusion": "success", "display_title": "Build",
                              "repository": {"full_name": REPO}, "head_repository": {"full_name": REPO}})

    def get(self, path, missing=False):
        if path == "actions/runs/" + str(RUN_ID):
            return self.runs[0]
        if path == "actions/workflows/cafe-starter-github-promote.yml":
            if not self.starter_available:
                return None
            return {"path":".github/workflows/cafe-starter-github-promote.yml","state":"active"}
        key = path.removeprefix("git/ref/tags/")
        if key not in self.refs:
            if missing:
                return None
            raise ValueError("Missing ref")
        return {"ref": "refs/tags/" + key, "object": {"type":"commit", "sha":self.refs[key]}}

    def post(self, path, body):
        self.posts.append((path, body))
        if path == "git/refs":
            self.refs[body["ref"].removeprefix("refs/tags/")] = body["sha"]

    def pages(self, endpoint, field, **query):
        if endpoint == "releases":
            return self.releases
        if endpoint.endswith("/jobs"):
            return self.jobs
        if endpoint.endswith("/artifacts"):
            return self.artifacts
        if endpoint == "actions/workflows/" + self.workflow + "/runs":
            # Model the real GitHub filters, including the old failure mode:
            # a source-filtered inventory hides prior dispatches at old SHAs.
            return [r for r in self.runs if all(r.get(k) == query[q]
                    for q,k in (("head_sha","head_sha"),("branch","head_branch"),("event","event"))
                    if q in query)]
        if "cafe-core-routine-pilot.yml" in endpoint:
            return self.pilot_runs
        return self.promotion_runs

    def assert_plan_current(self):
        self.checks += 1
        if self.stale:
            raise ValueError("Main moved")

    def publish(self, key):
        self.refs[key] = SOURCE
        names = (["cafe-core-setup.zip","core-setup-proof.jsonl"] if key.startswith("cafe-github-core-setup-v")
                 else [f"cafe-{key.split('-')[2]}-runtime.manifest.json", f"cafe-{key.split('-')[2]}-runtime.zip", "runtime-proof.jsonl"])
        self.releases.append({"tag_name": key, "draft":False,"prerelease":True,"immutable":True,
                              "published_at":"today", "assets": [{"name":name,"state":"uploaded","size":50,"digest":DIGEST} for name in names]})

    def go(self, ready="", auto_core_publish=False):
        return route(self,self.family,VERSION,SOURCE,ready,auto_core_publish=auto_core_publish)

    @property
    def ready(self):
        return f"{self.family}|{VERSION}|{SOURCE}|{RUN_ID}"


class TestRoutineRelease(unittest.TestCase):
    def test_exact_continuation_waits_and_rejects_wrong_run(self):
        f=Fixture()
        f.runs[0]["status"]="in_progress"
        passed=[]
        def sleep(seconds):
            passed.append(seconds)
            f.runs[0]["status"]="completed"
        self.assertTrue(wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:True,sleep=sleep))
        self.assertEqual(passed,[5])
        for key,value in (("head_sha","c"*40),("event","pull_request"),("head_branch","another-tag")):
            old=f.runs[0][key];f.runs[0][key]=value
            with self.assertRaises(ValueError):wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:True)
            f.runs[0][key]=old
        f.runs[0]["conclusion"]="failure"
        with self.assertRaises(ValueError):wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:True)
        self.assertFalse(f.posts)

    def test_status_only_review_never_routes_or_continues(self):
        f=Fixture(family="Home")
        f.runs[0]["display_title"]="Center status-only review " + f.tag
        with self.assertRaises(ValueError):
            wait_for_continuation(f,"Home",VERSION,SOURCE,str(RUN_ID),lambda sha:True)
        with self.assertRaisesRegex(ValueError,"Conflicting tagged workflow run"):
            f.go()
        self.assertFalse(f.posts)

    def test_main_pilot_and_promotion_continuation_bound_to_current_plan(self):
        f=Fixture()
        run=f.runs[0]
        run.update(head_branch="main",head_sha="c"*40,path=".github/workflows/cafe-core-routine-pilot.yml",
                   display_title=f"Pilot Core {VERSION} {SOURCE} 999")
        self.assertTrue(wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:sha=="c"*40))
        with self.assertRaises(ValueError):wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:False)
        with self.assertRaises(ValueError):wait_for_continuation(f,"Core","2026.12.24.98",SOURCE,str(RUN_ID),lambda sha:True)
        run.update(path=".github/workflows/cafe-core-github-promote.yml",display_title=f"Promote Cafe Core Runtime {VERSION}")
        self.assertTrue(wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:True))
        run["display_title"]=f"Promote Cafe Core Setup {VERSION}"
        with self.assertRaises(ValueError):wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:True)
        self.assertFalse(f.posts)

    def test_continuation_wait_timeout_no_write(self):
        f=Fixture()
        f.runs[0]["status"]="in_progress"
        t=[0]
        def sleep(seconds):t[0]+=seconds
        self.assertFalse(wait_for_continuation(f,"Core",VERSION,SOURCE,str(RUN_ID),lambda sha:True,
                                              timeout=10,sleep=sleep,clock=lambda:t[0]))
        self.assertFalse(f.posts)

    def test_strict_plan(self):
        self.assertEqual(parse_plan('{"schema":1,"family":"None","version":""}'),("None",""))
        self.assertEqual(parse_plan(json.dumps(dict(schema=1,family="Home",version=VERSION))),("Home",VERSION))
        for bad in (
            '{"schema":true,"family":"None","version":""}',
            '{"schema":1,"family":"WebRunner","version":"2026.12.24.2"}',
            '{"schema":1,"family":"Core","version":"2026.99.24.2"}',
            '{"schema":1,"family":"Core","version":"2026.12.24.0"}',
            '{"schema":1,"family":"Core","version":"2026.12.24.2","extra":true}',
            '{"schema":1,"family":"Core","family":"Home","version":"2026.12.24.2"}',
        ):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                parse_plan(bad)

    def test_search_truncation_is_not_absent_prior_run(self):
        api=GitHub("unused",SOURCE)
        api.get=lambda endpoint: {"total_count":1001,"workflow_runs":[]}
        with self.assertRaises(ValueError):
            api.pages("actions/workflows/cafe-core-github-promote.yml/runs","workflow_runs",branch="main")

    def test_incomplete_and_duplicate_workflow_run_inventory_refused(self):
        api=GitHub("unused",SOURCE)
        for response in ({"workflow_runs": []}, {"total_count": True,"workflow_runs": []},
                         {"total_count": 1,"workflow_runs": []},
                         {"total_count": 2,"workflow_runs": [{"id": 1},{"id": 1}]},
                         {"total_count": 1,"workflow_runs": [{"id": "1"}]}):
            api.get=lambda endpoint: response
            with self.assertRaises(ValueError):
                api.pages("actions/workflows/cafe-managed-github-release.yml/runs","workflow_runs",branch=tag("Core"))
        first={"total_count":101,"workflow_runs":[{"id":i} for i in range(1,101)]}
        last={"total_count":101,"workflow_runs":[{"id":101}]}
        api.get=lambda endpoint: first if endpoint.endswith("page=1") else last
        self.assertEqual(len(api.pages("actions/workflows/cafe-managed-github-release.yml/runs","workflow_runs",branch=tag("Core"))),101)
        last["total_count"]=102
        with self.assertRaises(ValueError):
            api.pages("actions/workflows/cafe-managed-github-release.yml/runs","workflow_runs",branch=tag("Core"))

    def test_default_noop_and_control_center_reserved(self):
        f=Fixture()
        self.assertEqual(route(f,"None","",SOURCE,""),"NoRoutineReleaseRequested")
        self.assertEqual(route(f,"ControlCenter",VERSION,SOURCE,""),"ControlCenterNoReviewedProductionWorkflow")
        self.assertFalse(f.posts)

    def test_build_only_each_family(self):
        for family in FAMILIES:
            with self.subTest(family=family):
                f=Fixture(family,False)
                f.refs={}
                self.assertEqual(f.go(f.ready),"BuildOnlyDispatched")
                self.assertEqual(f.posts,[("git/refs",{"ref":"refs/tags/"+f.tag,"sha":SOURCE}),
                    ("actions/workflows/"+f.workflow+"/dispatches",
                     {"ref":f.tag,"inputs":{FAMILIES[family][2]:"false"}})])
                self.assertEqual(f.checks,2)

    def test_stale_and_tag_reuse_never_write(self):
        f=Fixture(staged=False);f.refs={};f.stale=True
        with self.assertRaises(ValueError):f.go()
        self.assertFalse(f.posts)
        f=Fixture(staged=False);f.refs[f.tag]="c"*40
        with self.assertRaises(ValueError):f.go()
        self.assertFalse(f.posts)

    def test_no_retry_pending_failed_and_duplicate(self):
        f=Fixture();f.runs[0]["status"]="in_progress"
        self.assertEqual(f.go(),"BuildOnlyPending")
        f.runs[0].update(status="completed",conclusion="failure")
        with self.assertRaises(ValueError):f.go()
        f.runs[0]["conclusion"]="success";f.runs.append(copy.deepcopy(f.runs[0]))
        with self.assertRaises(ValueError):f.go()
        self.assertFalse(f.posts)

    def test_tagged_prior_wrong_source_visible_and_no_recreation(self):
        for family in FAMILIES:
            with self.subTest(family=family):
                f=Fixture(family)
                f.runs[0]["head_sha"]="c"*40
                with self.assertRaisesRegex(ValueError,"Conflicting tagged workflow run"):
                    f.go()
                self.assertFalse(f.posts)
                # A correct later dispatch does not erase the conflicting one.
                f.runs.append(dict(f.runs[0],id=RUN_ID+1,head_sha=SOURCE))
                with self.assertRaisesRegex(ValueError,"Conflicting tagged workflow run"):
                    f.go()
                self.assertFalse(f.posts)
                # A deleted tag must never be recreated after any old run,
                # including a run for the same source whose tag was removed.
                f.refs.clear()
                with self.assertRaisesRegex(ValueError,"Existing tagged workflow run"):
                    f.go()
                self.assertFalse(f.posts)
                f.runs.pop(0)
                with self.assertRaisesRegex(ValueError,"Existing tagged workflow run"):
                    f.go()
                self.assertFalse(f.posts)

    def test_unrelated_tag_history_does_not_block_new_exact_tag(self):
        f=Fixture()
        f.runs[0]["head_branch"]="another-tag"
        self.assertEqual(f.go(),"BuildOnlyDispatched")
        self.assertEqual(f.posts,[("actions/workflows/"+f.workflow+"/dispatches",
                                   {"ref":f.tag,"inputs":{FAMILIES[f.family][2]:"false"}})])

    def test_malformed_tag_inventory_is_not_absence(self):
        f=Fixture()
        f.runs[0]["head_branch"]="another-tag"
        original=f.pages
        f.pages=lambda endpoint,field,**query: f.runs if endpoint == "actions/workflows/"+f.workflow+"/runs" else original(endpoint,field,**query)
        with self.assertRaisesRegex(ValueError,"Conflicting tagged workflow run"):
            f.go()
        self.assertFalse(f.posts)

    def test_build_evidence_and_expired_artifact_fail_closed(self):
        for mutate in (
            lambda f:f.jobs[0].update(conclusion="failure"),
            lambda f:f.jobs[2].update(conclusion="success"),
            lambda f:f.artifacts[0].update(expired=True),
            lambda f:f.artifacts[0].update(digest="missing"),
            lambda f:f.runs[0]["head_repository"].update(full_name="other/repo"),
        ):
            f=Fixture(); mutate(f)
            with self.assertRaises(ValueError):f.go(f.ready)
            self.assertFalse(f.posts)

    def test_pilot_pointer_exact_and_controller_no_publish(self):
        for family in ("Home","Starter","Controller"):
            f=Fixture(family)
            expected="ControllerBuildOnlyAwaitingLocalPilot" if family=="Controller" else "AwaitingExactProtectedPilotReceipt"
            self.assertEqual(f.go(),expected)
            self.assertEqual(f.go(f.ready+"0"),expected)
            if family=="Controller": self.assertEqual(f.go(f.ready),expected)
            self.assertFalse(f.posts)

    def test_core_automatic_pilot_without_manual_pointer(self):
        f=Fixture("Core")
        self.assertEqual(f.go(),"RoutineCorePilotDispatched")
        self.assertEqual(f.posts[-1],("actions/workflows/cafe-core-routine-pilot.yml/dispatches",
            {"ref":"main","inputs":{"version":VERSION,"source":SOURCE,"build_run":str(RUN_ID)}}))
        run={"id":456,"display_title":f"Pilot Core {VERSION} {SOURCE} {RUN_ID}",
             "event":"workflow_dispatch","repository":{"full_name":REPO},"head_repository":{"full_name":REPO},
             "head_branch":"main","path":".github/workflows/cafe-core-routine-pilot.yml","status":"in_progress","conclusion":None}
        f.pilot_runs.append(run)
        self.assertEqual(f.go(),"RoutineCorePilotPending")
        run.update(status="completed",conclusion="failure")
        with self.assertRaises(ValueError):f.go()
        run.update(conclusion="success")
        count=len(f.posts)
        self.assertEqual(f.go(),"RoutineCorePilotVerifiedAwaitingOwnerPolicy")
        self.assertEqual(len(f.posts),count)
        self.assertEqual(f.go(auto_core_publish=True),"ProtectedPromotionDispatched")
        self.assertEqual(f.posts[-1][1]["inputs"],{"version":VERSION,"package":"Runtime","routine_pilot_run":"456"})
        f.publish(f.tag)
        count=len(f.posts)
        self.assertEqual(f.go(),"RoutineCorePilotVerifiedAwaitingOwnerPolicy")
        self.assertEqual(len(f.posts),count)
        self.assertEqual(f.go(auto_core_publish=True),"ProtectedPromotionDispatched")
        self.assertEqual(f.posts[-1][1]["inputs"]["package"],"Setup")

    def test_prepare_actual_candidate_and_prior_pair(self):
        f=Fixture()
        old="2026.12.24.98";old_source="c"*40
        for stem in ("core","core-setup"):
            t=f"cafe-github-{stem}-v{old}"
            f.publish(t);f.refs[t]=old_source
        for index,a in enumerate(f.artifacts):
            a.update(id=index+1,workflow_run={"id":RUN_ID,"head_sha":SOURCE})
        info=prepare(f,VERSION,SOURCE,str(RUN_ID))
        self.assertEqual(info["prior_version"],old)
        self.assertEqual(info["prior_source"],old_source)
        self.assertEqual(info["artifact_id"],"1")
        self.assertEqual(info["setup_artifact_id"],"2")
        f.refs["cafe-github-core-setup-v"+old]=SOURCE
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID))
        f.refs["cafe-github-core-setup-v"+old]=old_source
        f.artifacts[0]["workflow_run"]["head_sha"]=old_source
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID))
        self.assertFalse(f.posts)

    def test_routine_prior_one_hop_annotation_only_after_immutable_pair(self):
        f=Fixture()
        old="2026.12.24.97";old_source="c"*40
        runtime="cafe-github-core-v"+old;setup="cafe-github-core-setup-v"+old
        for tag_name in (runtime,setup):
            f.publish(tag_name);f.refs[tag_name]=old_source
        for index,a in enumerate(f.artifacts):
            a.update(id=index+1,workflow_run={"id":RUN_ID,"head_sha":SOURCE})
        original=f.get
        annotation={"sha":"7"*40,"tag":runtime,"object":{"type":"commit","sha":old_source}}
        def get(path,missing=False):
            if path=="git/ref/tags/"+runtime:return {"ref":"refs/tags/"+runtime,"object":{"type":"tag","sha":"7"*40}}
            if path=="git/tags/"+"7"*40:return copy.deepcopy(annotation)
            return original(path,missing)
        f.get=get
        self.assertEqual(prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)["prior_source"],old_source)
        # The historical manual/independent paths retain their old default.
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID))
        annotation["object"]["type"]="tag"
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)
        annotation["object"]["type"]="commit"
        f.releases[0]["draft"]=True
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)
        f.releases[0]["draft"]=False
        # A higher partial pair may not be skipped for an older complete
        # annotated prior, whether that partial member is public or draft.
        higher="cafe-github-core-v2026.12.24.98"
        higher_setup="cafe-github-core-setup-v2026.12.24.98"
        f.publish(higher)
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)
        f.releases[-1].update(draft=True,immutable=False,assets=[])
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)
        f.publish(higher_setup)
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)
        f.releases=f.releases[:-2]
        f.refs.pop(higher);f.refs.pop(higher_setup)
        def candidate_annotated(path,missing=False):
            if path=="git/ref/tags/"+f.tag:return {"ref":"refs/tags/"+f.tag,"object":{"type":"tag","sha":"9"*40}}
            return get(path,missing)
        f.get=candidate_annotated
        with self.assertRaises(ValueError):prepare(f,VERSION,SOURCE,str(RUN_ID),allow_prior_annotation=True)
        self.assertFalse(f.posts)
    def test_core_runtime_then_setup_and_no_republish(self):
        f=Fixture()
        self.assertEqual(f.go(f.ready),"ProtectedPromotionDispatched")
        self.assertEqual(f.posts[-1],("actions/workflows/cafe-core-github-promote.yml/dispatches",
                                     {"ref":"main","inputs":{"version":VERSION,"package":"Runtime"}}))
        f.publish(f.tag)
        self.assertEqual(f.go(f.ready),"ProtectedPromotionDispatched")
        self.assertEqual(f.posts[-1][1]["inputs"]["package"],"Setup")
        f.publish("cafe-github-core-setup-v"+VERSION)
        self.assertEqual(f.go(f.ready),"ExistingImmutableReleaseNotRepublished")
        self.assertEqual(len(f.posts),2)

    def test_separate_home_and_starter_publish(self):
        for family,wf,ref,inputs in (
            ("Home","cafe-home-github-promote.yml","main",{"version":VERSION}),
            ("Starter","cafe-starter-github-promote.yml","main",{"version":VERSION}),
        ):
            f=Fixture(family)
            self.assertEqual(f.go(f.ready),"ProtectedPromotionDispatched")
            self.assertEqual(f.posts,[("actions/workflows/"+wf+"/dispatches",{"ref":ref,"inputs":inputs})])

    def test_missing_new_starter_promoter_never_uses_legacy_publish(self):
        f=Fixture("Starter");f.starter_available=False
        self.assertEqual(f.go(f.ready),"StarterProtectedPromoterUnavailable")
        self.assertFalse(f.posts)

    def test_partial_draft_downgrade_and_existing_promotion(self):
        f=Fixture();f.publish(f.tag);f.releases[0]["draft"]=True
        with self.assertRaises(ValueError):f.go(f.ready)
        f=Fixture();f.publish("cafe-github-core-v2026.12.25.1")
        with self.assertRaises(ValueError):f.go(f.ready)
        f=Fixture();f.promotion_runs=[{"display_title":"Promote Cafe Core Runtime "+VERSION,"status":"in_progress"}]
        self.assertEqual(f.go(f.ready),"ProtectedPromotionPending")
        f.promotion_runs[0]["status"]="completed"
        with self.assertRaises(ValueError):f.go(f.ready)
        self.assertFalse(f.posts)


class TestExactManualCoreReview(unittest.TestCase):
    def test_manual_exact_one_hop_annotation_does_not_widen_routine(self):
        tag, source="cafe-github-core-v2026.12.27.3", MANUAL_PRIOR_SOURCE
        ref={"ref":"refs/tags/"+tag,"object":{"type":"tag","sha":MANUAL_TAG_OBJECT}}
        annotation={"sha":MANUAL_TAG_OBJECT,"tag":tag,"object":{"type":"commit","sha":source}}
        class API:
            def __init__(self):
                self.ref=copy.deepcopy(ref)
                self.annotation=copy.deepcopy(annotation)
            def get(self,path):
                if path=="git/ref/tags/"+tag:return self.ref
                if path=="git/tags/"+MANUAL_TAG_OBJECT:return self.annotation
                raise AssertionError("Unexpected lookup")
        api=API()
        verify_build_tag(api,tag,source,MANUAL_TAG_OBJECT)
        with self.assertRaises(ValueError):verify_build_tag(api,tag,source)
        for section, key, value in [
            ("ref","ref","refs/tags/unknown"),("ref.object","type","commit"),("ref.object","sha","0"*40),
            ("annotation","sha","0"*40),("annotation","tag","unknown"),("annotation.object","type","tag"),
            ("annotation.object","sha","0"*40),
        ]:
            api=API()
            obj=getattr(api,section.split(".")[0])
            if "." in section:obj=obj["object"]
            obj[key]=value
            with self.assertRaises(ValueError):verify_build_tag(api,tag,source,MANUAL_TAG_OBJECT)
        api=API()
        api.ref["object"]={"type":"commit","sha":source}
        verify_build_tag(api,tag,source)
        with self.assertRaises(ValueError):verify_build_tag(api,tag,source,MANUAL_TAG_OBJECT)

    def test_manual_supersedes_failed_unpaired_draft_not_public_prior(self):
        r=MANUAL_RECEIPT
        tag, source=r["tag"], r["source"]
        old_draft="cafe-github-core-v2026.12.27.1"
        env={"GITHUB_ACTOR":"fabjoncela","GITHUB_TRIGGERING_ACTOR":"fabjoncela","GITHUB_RUN_ATTEMPT":"1","CORE_VERSION":"2026.12.28.2","CORE_SOURCE":source,"CORE_BUILD_RUN":str(r["runId"])}
        class ReadOnly:
            def __init__(self):
                self.releases={tag:{"tag_name":tag,"draft":False,"prerelease":True,"immutable":True,"published_at":"today","assets":[{"name":name,"digest":"sha256:"+digest,"state":"uploaded","size":1} for name,digest in pins.items()]} for tag,pins in MANUAL_PRIOR_PINS.items()}
                self.releases[old_draft]={"tag_name":old_draft,"draft":True,"prerelease":True,"immutable":False,"assets":[]}
                self.run={"id":r["runId"],"run_attempt":1,"actor":{"login":"fabjoncela"},"triggering_actor":{"login":"fabjoncela"},"head_sha":source,"head_branch":tag,"event":"workflow_dispatch","status":"completed","conclusion":"success","path":".github/workflows/cafe-managed-github-release.yml","repository":{"full_name":REPO},"head_repository":{"full_name":REPO}}
            def get(self,path):
                if path=="git/ref/tags/"+tag:
                    return {"ref":"refs/tags/"+tag,"object":{"type":"commit","sha":source}}
                if path=="git/tags/"+MANUAL_TAG_OBJECT:
                    return {"sha":MANUAL_TAG_OBJECT,"tag":"cafe-github-core-v2026.12.27.3","object":{"type":"commit","sha":MANUAL_PRIOR_SOURCE}}
                if path.startswith("git/ref/tags/"):
                    t=path.removeprefix("git/ref/tags/")
                    if t not in MANUAL_PRIOR_PINS:raise AssertionError("Unexpected prior tag")
                    kind,obj=MANUAL_PRIOR_OBJECTS[t]
                    return {"ref":"refs/tags/"+t,"object":{"type":kind,"sha":obj}}
                if path=="actions/runs/"+env["CORE_BUILD_RUN"]:return self.run
                return self.releases[path.removeprefix("releases/tags/")]
            def pages(self,path,field):
                if path=="releases":return list(self.releases.values())
                if path=="actions/runs/"+env["CORE_BUILD_RUN"]+"/jobs":
                    return [{"name":n,"conclusion":"success"} for n in ("fixtures","candidate")]+[{"name":"publish-home","conclusion":"skipped"}]
                if path=="actions/runs/"+env["CORE_BUILD_RUN"]+"/artifacts":
                    return [{"name":n,"expired":False,"id":r[i],"digest":"sha256:"+r[h],"workflow_run":{"id":r["runId"],"head_sha":source}} for n,i,h in (("cafe-github-runtime-review-not-for-install","artifactId","artifactSha256"),("cafe-github-core-setup-not-activated","setupArtifactId","setupArtifactSha256"))]
                raise AssertionError("Unexpected operation")
        api=ReadOnly()
        result=prepare_manual(api,env)
        self.assertEqual(result["prior_version"],"2026.12.27.3")
        self.assertEqual(result["prior_source"],MANUAL_PRIOR_SOURCE)
        self.assertEqual(json.loads(result["expected_receipt"]),r)
        self.assertEqual(api.releases[old_draft]["assets"],[])
        # Current candidate never admits an annotated build ref; nor may
        # an immutable prior silently switch object kind with the same commit.
        original_get=api.get
        def wrong_candidate(path):
            if path=="git/ref/tags/"+tag:
                return {"ref":"refs/tags/"+tag,"object":{"type":"tag","sha":MANUAL_TAG_OBJECT}}
            return original_get(path)
        with patch.object(api,"get",side_effect=wrong_candidate),self.assertRaises(ValueError):
            prepare_manual(api,env)
        def wrong_prior(path):
            if path=="git/ref/tags/cafe-github-core-v2026.12.27.3":
                return {"ref":"refs/tags/cafe-github-core-v2026.12.27.3","object":{"type":"commit","sha":MANUAL_PRIOR_SOURCE}}
            return original_get(path)
        with patch.object(api,"get",side_effect=wrong_prior),self.assertRaises(ValueError):
            prepare_manual(api,env)
        # A newer partial release (even an empty draft) blocks selection.
        partial="cafe-github-core-v2026.12.28.1"
        api.releases[partial]={"tag_name":partial,"draft":True,"prerelease":True,"immutable":False,"assets":[]}
        with self.assertRaises(ValueError):prepare_manual(api,env)
        del api.releases[partial]
        # A candidate destination draft is never admitted.
        api.releases[tag]={"tag_name":tag,"draft":True}
        with self.assertRaises(ValueError):prepare_manual(api,env)

    def test_manual_review_closed_owner_and_exact_inventory(self):
        r=MANUAL_RECEIPT
        env={"GITHUB_ACTOR":"fabjoncela","GITHUB_TRIGGERING_ACTOR":"fabjoncela","GITHUB_RUN_ATTEMPT":"1","CORE_VERSION":"2026.12.28.2","CORE_SOURCE":r["source"],"CORE_BUILD_RUN":str(r["runId"])}
        expected={"version":env["CORE_VERSION"],"source":r["source"],"build_run":str(r["runId"]),"prior_version":"2026.12.27.3","prior_source":MANUAL_PRIOR_SOURCE,"artifact_id":str(r["artifactId"]),"artifact_sha":r["artifactSha256"],"setup_artifact_id":str(r["setupArtifactId"]),"setup_artifact_sha":r["setupArtifactSha256"]}
        class ReadOnly:
            def __init__(self):
                self.run={"run_attempt":1,"actor":{"login":"fabjoncela"},"triggering_actor":{"login":"fabjoncela"}}
                self.releases={tag:{"tag_name":tag,"draft":False,"prerelease":True,"immutable":True,"published_at":"today","assets":[{"name":name,"digest":"sha256:"+digest,"state":"uploaded","size":1} for name,digest in pins.items()]} for tag,pins in MANUAL_PRIOR_PINS.items()}
            def get(self,path):
                if path=="actions/runs/"+env["CORE_BUILD_RUN"]:return self.run
                if path=="git/tags/"+MANUAL_TAG_OBJECT:
                    return {"sha":MANUAL_TAG_OBJECT,"tag":"cafe-github-core-v2026.12.27.3","object":{"type":"commit","sha":MANUAL_PRIOR_SOURCE}}
                if path.startswith("git/ref/tags/"):
                    t=path.removeprefix("git/ref/tags/")
                    kind,obj=MANUAL_PRIOR_OBJECTS[t]
                    return {"ref":"refs/tags/"+t,"object":{"type":kind,"sha":obj}}
                return self.releases[path.removeprefix("releases/tags/")]
            def pages(self,path,field):
                if path!="releases": raise AssertionError("Unexpected operation")
                return list(self.releases.values())
        api=ReadOnly()
        with patch("cafe_core_routine_pilot.prepare",return_value=expected) as common:
            info=prepare_manual(api,env)
            self.assertEqual(info["manual_review"],"true")
            self.assertEqual(json.loads(info["expected_receipt"]),r)
            self.assertEqual(json.loads(info["expected_prior"]),MANUAL_PRIOR_PINS)
            for field in env:
                with self.assertRaises(ValueError):prepare_manual(api,{**env,field:"wrong"})
            self.assertEqual(common.call_count,1)
        for field in expected:
            with patch("cafe_core_routine_pilot.prepare",return_value={**expected,field:"wrong"}),self.assertRaises(ValueError):prepare_manual(api,env)
        with patch("cafe_core_routine_pilot.prepare",return_value=expected):
            api.run["run_attempt"]=2
            with self.assertRaises(ValueError):prepare_manual(api,env)
            api.run["run_attempt"]=1
            api.run["triggering_actor"]["login"]="other"
            with self.assertRaises(ValueError):prepare_manual(api,env)
            api.run["triggering_actor"]["login"]="fabjoncela"
            first=next(iter(api.releases.values())); first["assets"][0]["digest"]="sha256:"+"f"*64
            with self.assertRaises(ValueError):prepare_manual(api,env)
            first["assets"][0]["digest"]="sha256:"+MANUAL_PRIOR_PINS[first["tag_name"]][first["assets"][0]["name"]]
            api.releases[r["tag"]]={"tag_name":r["tag"],"draft":True}
            with self.assertRaises(ValueError):prepare_manual(api,env)

    def test_manual_284_review_closed_owner_and_exact_inventory(self):
        r=MANUAL_284_RECEIPT
        env={"GITHUB_ACTOR":"fabjoncela","GITHUB_TRIGGERING_ACTOR":"fabjoncela","GITHUB_RUN_ATTEMPT":"1","CORE_VERSION":"2026.12.28.4","CORE_SOURCE":r["source"],"CORE_BUILD_RUN":str(r["runId"])}
        expected={"version":env["CORE_VERSION"],"source":r["source"],"build_run":str(r["runId"]),"prior_version":"2026.12.28.2","prior_source":MANUAL_284_PRIOR_SOURCE,"artifact_id":str(r["artifactId"]),"artifact_sha":r["artifactSha256"],"setup_artifact_id":str(r["setupArtifactId"]),"setup_artifact_sha":r["setupArtifactSha256"]}
        class ReadOnly:
            def __init__(self):
                self.run={"run_attempt":1,"actor":{"login":"fabjoncela"},"triggering_actor":{"login":"fabjoncela"}}
                self.releases={tag:{"tag_name":tag,"draft":False,"prerelease":True,"immutable":True,"published_at":"today","assets":[{"name":name,"digest":"sha256:"+digest,"state":"uploaded","size":1} for name,digest in pins.items()]} for tag,pins in MANUAL_284_PRIOR_PINS.items()}
            def get(self,path):
                if path=="actions/runs/"+env["CORE_BUILD_RUN"]:return self.run
                if path.startswith("git/ref/tags/"):
                    t=path.removeprefix("git/ref/tags/")
                    kind,obj=MANUAL_284_PRIOR_OBJECTS[t]
                    return {"ref":"refs/tags/"+t,"object":{"type":kind,"sha":obj}}
                return self.releases[path.removeprefix("releases/tags/")]
            def pages(self,path,field):
                if path!="releases": raise AssertionError("Unexpected operation")
                return list(self.releases.values())
        api=ReadOnly()
        with patch("cafe_core_routine_pilot.prepare",return_value=expected) as common:
            info=prepare_manual(api,env)
            self.assertEqual(info["manual_review"],"true")
            self.assertEqual(json.loads(info["expected_receipt"]),r)
            self.assertEqual(json.loads(info["expected_prior"]),MANUAL_284_PRIOR_PINS)
            for field in env:
                with self.assertRaises(ValueError):prepare_manual(api,{**env,field:"wrong"})
            self.assertEqual(common.call_count,1)
        for field in expected:
            with patch("cafe_core_routine_pilot.prepare",return_value={**expected,field:"wrong"}),self.assertRaises(ValueError):prepare_manual(api,env)
        with patch("cafe_core_routine_pilot.prepare",return_value=expected):
            api.run["run_attempt"]=2
            with self.assertRaises(ValueError):prepare_manual(api,env)
            api.run["run_attempt"]=1
            api.run["triggering_actor"]["login"]="other"
            with self.assertRaises(ValueError):prepare_manual(api,env)
            api.run["triggering_actor"]["login"]="fabjoncela"
            first=next(iter(api.releases.values())); first["assets"][0]["digest"]="sha256:"+"f"*64
            with self.assertRaises(ValueError):prepare_manual(api,env)
            first["assets"][0]["digest"]="sha256:"+MANUAL_284_PRIOR_PINS[first["tag_name"]][first["assets"][0]["name"]]
            api.releases[r["tag"]]={"tag_name":r["tag"],"draft":True}
            with self.assertRaises(ValueError):prepare_manual(api,env)

if __name__ == "__main__":
    unittest.main()
