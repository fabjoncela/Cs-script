"""Offline real disposable Git + inert transport/router/protected admission fixtures."""
import copy
import hashlib
import io
import json
from pathlib import Path
import unittest
import urllib.error
from email.message import Message

import test_cafe_core_routine_both_review as prior
from cafe_core_routine_both_bridge import (APPROVED_ENV, INTENT, MARKER_PREFIX, RoutineBothBridge, digest,
                                protect_and_write, download_receipt_archive, ArtifactRedirectBoundary)
from cafe_routine_releases import route
from test_cafe_routine_releases import Fixture, VERSION, SOURCE, RUN_ID


class ProductionBridgeTests(prior.RoutineBothTests):
    def bridge(self):
        return RoutineBothBridge(self.api,self.repo,self.head,lambda _coords:self.blob)

    def test_owner_intent_and_exact_dispatch_once(self):
        bridge=self.bridge()
        self.assertEqual(bridge.owner_intent(prior.V,self.source),(19,self.proposal))
        snap=bridge.snapshot(prior.V,self.source,int(prior.RUN),prior.PILOT_ID)
        posts=[]
        def post(path,body):
            posts.append((path,body))
            if path=="git/refs":self.api.refs[body["ref"].removeprefix("refs/tags/")]=body["sha"]
        self.api.post=post
        self.assertEqual(bridge.dispatch(prior.V,self.source,int(prior.RUN),prior.PILOT_ID),
                         "RoutineBothProtectedPromotionDispatched")
        self.assertEqual(posts[0],("git/refs",{"ref":"refs/tags/"+MARKER_PREFIX+prior.V,"sha":self.source}))
        inputs=posts[1][1]["inputs"]
        self.assertEqual(inputs,{"version":prior.V,"package":"RoutineBoth",
           "paired_receipt_sha256":snap["evidence"]["receipt"]["pairSha256"],
           "routine_pilot_run":str(prior.PILOT_ID),"routine_source":self.source,
           "routine_build_run":str(prior.RUN),"routine_snapshot_sha256":digest(snap)})
        self.api.promotions=[self.current()]
        self.assertEqual(bridge.dispatch(prior.V,self.source,int(prior.RUN),prior.PILOT_ID),
                         "RoutineBothProtectedPromotionPending")
        self.api.promotions[0].update(status="completed",conclusion="failure")
        with self.assertRaises(ValueError):bridge.dispatch(prior.V,self.source,int(prior.RUN),prior.PILOT_ID)
        self.assertEqual(len(posts),2)

    def test_protected_exact_reread_stale_or_unauthorized_refused(self):
        bridge=self.bridge()
        snap=bridge.snapshot(prior.V,self.source,int(prior.RUN),prior.PILOT_ID)
        self.api.promotions=[self.current()]
        self.api.refs[MARKER_PREFIX+prior.V]=self.source
        out=Path(self.temp.name)/"fixture-output"
        env={**APPROVED_ENV,"GH_TOKEN":"fixture-not-token","GITHUB_OUTPUT":str(out),
            "GITHUB_SHA":self.head,"GITHUB_RUN_ID":str(prior.PROMOTION_ID),
            "REQUESTED_CORE_VERSION":prior.V,"ROUTINE_SOURCE":self.source,
            "ROUTINE_BUILD_RUN":str(prior.RUN),"ROUTINE_PILOT_RUN":str(prior.PILOT_ID),
            "REQUESTED_PAIR_SHA256":snap["evidence"]["receipt"]["pairSha256"],
            "ROUTINE_SNAPSHOT_SHA256":digest(snap)}
        protect_and_write(env,self.repo,self.api,lambda _:self.blob)
        got=out.read_text().splitlines()
        self.assertEqual(got,["receipt="+snap["evidence"]["receipt"]["canonicalPairRow"],
                              "snapshot_sha256="+digest(snap)])
        # An independent protected re-read must produce exactly the same bytes.
        protect_and_write(env,self.repo,self.api,lambda _:self.blob)
        self.assertEqual(out.read_text().splitlines(),got+got)
        for k,v in (("GITHUB_ACTOR","fabjoncela"),("GITHUB_TRIGGERING_ACTOR","fabjoncela"),
                    ("GITHUB_RUN_ATTEMPT","2"),("CAFE_CORE_ROUTINE_BOTH_ENABLED","false"),
                    ("CAFE_CORE_PAIRED_PROMOTION_ENABLED","false"),
                    ("CAFE_CORE_ROUTINE_PROMOTION_ENABLED","true"),("REQUESTED_CORE_PACKAGE","Both"),
                    ("REQUESTED_PAIR_SHA256","0"*64),("ROUTINE_SNAPSHOT_SHA256","0"*64)):
            with self.subTest(k=k),self.assertRaises(ValueError):
                protect_and_write({**env,k:v},self.repo,self.api,lambda _:self.blob)
        self.api.refs.pop(MARKER_PREFIX+prior.V)
        with self.assertRaises(ValueError):protect_and_write(env,self.repo,self.api,lambda _:self.blob)
        self.api.refs[MARKER_PREFIX+prior.V]=self.source
        self.api.pilot_jobs[0]["conclusion"]="failure"
        with self.assertRaises(ValueError):protect_and_write(env,self.repo,self.api,lambda _:self.blob)
        self.assertEqual(out.read_text().splitlines(),got+got)

    def test_lost_dispatch_ack_is_not_replayed_or_adopted(self):
        bridge=self.bridge()
        posts=[]
        def post(path,body):
            posts.append((path,body))
            if path=="git/refs":
                self.api.refs[body["ref"].removeprefix("refs/tags/")]=body["sha"]
            else:
                raise OSError("synthetic uncertain dispatch acknowledgment")
        self.api.post=post
        with self.assertRaises(OSError):bridge.dispatch(prior.V,self.source,int(prior.RUN),prior.PILOT_ID)
        with self.assertRaisesRegex(ValueError,"no replay"):bridge.dispatch(prior.V,self.source,int(prior.RUN),prior.PILOT_ID)
        self.assertEqual(len(posts),2)
        self.api.refs[MARKER_PREFIX+prior.V]="0"*40
        with self.assertRaises(ValueError):bridge.resume_marker(prior.V,self.source)
        self.assertEqual(len(posts),2)
    def test_missing_or_changed_owner_intent_refused(self):
        bridge=self.bridge()
        (self.repo/INTENT).unlink();self.git("add",INTENT);self.git("commit","-m","remove intent")
        head=self.git("rev-parse","HEAD")
        self.api.expected_head=head
        changed=RoutineBothBridge(self.api,self.repo,head,lambda _:self.blob)
        with self.assertRaises(ValueError):changed.owner_intent(prior.V,self.source)
        self.git("reset","--hard",self.source)
        p=self.repo/INTENT
        p.write_text(json.dumps(self.proposal,indent=2)+"\n")  # semantic equality, not exact bytes
        self.git("add",INTENT);self.git("commit","--amend","--no-edit")
        source=self.git("rev-parse","HEAD")
        self.api.expected_head=source;self.api.pr["merge_commit_sha"]=source
        with self.assertRaises(ValueError):RoutineBothBridge(self.api,self.repo,source).owner_intent(prior.V,source)


class RouterIsolationTests(unittest.TestCase):
    def test_default_off_and_real_pair_lane_no_legacy_fallback(self):
        f=Fixture()
        calls=[]
        class Bridge:
            def owner_intent(self,v,s):calls.append(("intent",v,s))
            def resume_marker(self,v,s):return None
            def dispatch(self,v,s,b,p):
                calls.append(("pair",v,s,b,p));return "FixturePairDispatched"
        b=Bridge()
        self.assertEqual(route(f,"Core",VERSION,SOURCE,"",routine_both=b),"RoutineCorePilotDispatched")
        f.pilot_runs=[{"id":321,"display_title":f"Pilot Core {VERSION} {SOURCE} {RUN_ID}",
            "event":"workflow_dispatch","repository":{"full_name":"fabjoncela/Cs-script"},
            "head_repository":{"full_name":"fabjoncela/Cs-script"},"head_branch":"main",
            "path":".github/workflows/cafe-core-routine-pilot.yml","status":"completed","conclusion":"success"}]
        self.assertEqual(route(f,"Core",VERSION,SOURCE,"",routine_both=b),"FixturePairDispatched")
        self.assertEqual(calls[-1],("pair",VERSION,SOURCE,RUN_ID,321))
        self.assertEqual(len(f.posts),1) # pilot, NEVER legacy single promotion
        for ready,legacy in ((f.ready,False),("",True)):
            with self.assertRaises(ValueError):route(f,"Core",VERSION,SOURCE,ready,auto_core_publish=legacy,routine_both=b)
        f.publish(f.tag)
        with self.assertRaises(ValueError):route(f,"Core",VERSION,SOURCE,"",routine_both=b)
        self.assertEqual(len(f.posts),1)
        f.publish(f"cafe-github-core-setup-v{VERSION}")
        self.assertEqual(route(f,"Core",VERSION,SOURCE,"",routine_both=b),"ExistingImmutableReleaseNotRepublished")

    def test_missing_owner_intent_refuses_before_any_tag(self):
        f=Fixture(staged=False);f.refs={}
        class NoIntent:
            def owner_intent(self,*args):raise ValueError("No owner intent")
        with self.assertRaises(ValueError):route(f,"Core",VERSION,SOURCE,"",routine_both=NoIntent())
        self.assertFalse(f.posts);self.assertFalse(f.refs)


class TransportTests(unittest.TestCase):
    def test_redirect_handler_never_follows_and_retains_expected_boundary(self):
        handler=ArtifactRedirectBoundary()
        self.assertIsNone(handler.redirect_request(None,None,302,"redirect",{},"https://storage.invalid/receipt"))
    def test_one_exact_api_get_and_no_secret_storage_get(self):
        blob=b"fixture-archive"
        class Reply(io.BytesIO):
            status=200
        class Opener:
            def __init__(self,location):self.requests=[];self.location=location
            def open(self,req,timeout):
                self.requests.append(req)
                if len(self.requests)==1:
                    headers=Message();headers["Location"]=self.location
                    raise urllib.error.HTTPError(req.full_url,302,"redirect",headers,io.BytesIO())
                return Reply(blob)
        coords=(55,len(blob),hashlib.sha256(blob).hexdigest())
        op=Opener("https://signed.example.invalid/exact-artifact?fixture=1")
        self.assertEqual(download_receipt_archive("fixture-token",coords,op),blob)
        self.assertEqual(op.requests[0].full_url,"https://api.github.com/repos/fabjoncela/Cs-script/actions/artifacts/55/zip")
        self.assertEqual(op.requests[0].get_header("Authorization"),"Bearer fixture-token")
        self.assertIsNone(op.requests[1].get_header("Authorization"))
        for bad in ("http://storage.invalid/a","https://user@storage.invalid/a","https://storage.invalid:44/a", "https://storage.invalid/a#x"):
            op=Opener(bad)
            with self.assertRaises(ValueError):download_receipt_archive("fixture-token",coords,op)
            self.assertEqual(len(op.requests),1)
        with self.assertRaises(ValueError):
            download_receipt_archive("fixture-token",(55,len(blob),"0"*64),Opener("https://storage.invalid/a"))


if __name__=="__main__":unittest.main()
