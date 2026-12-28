"""Test-only authenticated Save semantics against exact pinned backend validation."""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import subprocess
import threading
import types

from disposable_profile_save_review import DisposableSaveReview, SYNTHETIC_OWNER, MAX_REVISION
from strict_shared_draft_review import DraftRefusal, bundle_hashes, canonical_bytes
from test_shared_schema_v1_review import BACKEND, VALIDATION_SHA256, ROOT, backend_result, same


def main():
    if not __debug__:
        raise RuntimeError("Assertions must be enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("--backend-checkout", required=True)
    args = parser.parse_args()
    raw = subprocess.check_output(["git", "--no-replace-objects", "-C", args.backend_checkout,
                                   "show", BACKEND+":validation.py"], timeout=10)
    assert hashlib.sha256(raw).hexdigest() == VALIDATION_SHA256
    v = types.ModuleType("review_validation")
    exec(compile(raw, "reviewed_validation.py", "exec"), v.__dict__)
    catalogue = json.loads((ROOT/"tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))
    for c in catalogue["cases"]:
        assert same(backend_result(c,v),c["expected"])
    cases = {c["id"]: c for c in catalogue["cases"]}
    snapshots = {name: {"revision": 7,
                        "profile": copy.deepcopy(cases["profile-defaults-"+name]["expected"]["value"]),
                        "graphics": copy.deepcopy(cases["graphics-defaults-"+name]["expected"]["value"]),
                        "cfg": '// opaque\r\n  Sensitivity 1.25  // retain\r\nbind "r" "+reload"\r\n'}
                 for name in v.PROFILE_CFG_FILES}
    snapshots["ArliMode"]["revision"] = MAX_REVISION
    time = [100]
    store = DisposableSaveReview(v, snapshots, lambda: time[0])
    def grant(name="FabMode", ttl=2):
        return store.issue_synthetic_grant(SYNTHETIC_OWNER, name, ttl)
    def req(name="FabMode", patch=None, number=1, snapshot=None):
        s=snapshot or snapshots[name]
        return {"requestId": f"{number:032x}", "expectedRevision":s["revision"],
                "draft":{"contractVersion":1,"profileId":name,"baseRevision":s["revision"],
                         "baseHashes":bundle_hashes(s),"patch":patch or {}}}
    def save(token, r, **opts):
        return store.save_synthetic(token, canonical_bytes(r).decode("utf-8"), **opts)
    def state():
        return tuple(tuple(store.db.execute("SELECT * FROM "+table+" ORDER BY 1,2"))
                     for table in ("profiles","history","grants","receipts"))
    def deny(token, r, reason):
        before=state()
        result=save(token,r)
        assert result == {"reviewOnly":True,"status":"Refused","reason":reason}, result
        assert state()==before
    try:
        for identity in (None, "anonymous-action-session", "csrf", object()):
            try:
                store.issue_synthetic_grant(identity,"FabMode",2)
            except DraftRefusal as exc:
                assert str(exc)=="grant-refused"
            else:
                raise AssertionError("Anonymous identity accepted")
        for ttl in (0,121,True):
            try:
                grant(ttl=ttl)
            except DraftRefusal:
                pass
            else:
                raise AssertionError("Invalid TTL accepted")
        a,b=grant(),grant()
        deny("anonymous-action-cookie",req(),"grant-refused")
        deny(a,req("ArliMode"),"grant-refused")
        bad=req();bad["expectedRevision"]=8;deny(a,bad,"stale-base")
        bad=req();bad["draft"]["baseHashes"]["cfg"]="0"*64;deny(a,bad,"stale-base")
        for patch in ({"profile":{"LaunchWebsiteUrl":"https://example.invalid/"}},
                      {"profile":{"CfgDownloadUrl":"https://example.invalid/"}},
                      {"profile":{"VoicePushToTalkKey":"X"}},
                      {"profile":{"Credentials":"x"}},
                      {"cfg":{"raw":"exit"}},
                      {"cfg":{"Sensitivity":"2;exit"}},
                      {"graphics":{"Settings":{"Width":1920}}}):
            before=state();assert save(a,req(patch=patch))["status"]=="Refused";assert state()==before
        before=state();assert store.save_synthetic(a,'{"requestId":1,"requestId":2}')["reason"]=="duplicate-field";assert state()==before
        r=req(patch={"profile":{"LogitechDPI":1600},"cfg":{"Sensitivity":"2.5"}})
        before=state()
        assert save(a,r,fixture_fail_after_update=True)["status"]=="Unknown"
        assert state()==before  # Atomic rollback of profile, history, dirty/grant/receipt.
        result=save(a,r)
        assert result=={"reviewOnly":True,"status":"SyntheticSaveCommitted","revision":8}
        after=state()
        assert save(a,r)==result and state()==after  # Same exact receipt; no second write.
        deny(a,req(number=2),"grant-spent")
        deny(b,r,"stale-base")
        row=store.db.execute("SELECT bundle,dirty FROM profiles WHERE name='FabMode'").fetchone()
        saved=json.loads(row[0]); assert row[1]==1
        assert saved["profile"]["LogitechDPI"]==1600
        assert saved["profile"]["LaunchWebsiteUrl"]==snapshots["FabMode"]["profile"]["LaunchWebsiteUrl"]
        assert saved["cfg"]==snapshots["FabMode"]["cfg"].replace("1.25","2.5")
        assert store.db.execute("SELECT COUNT(*) FROM history WHERE name='FabMode'").fetchone()[0]==2
        unspent=grant("ArliMode")
        deny(unspent,req("ArliMode",{"profile":{"LogitechDPI":1600}}),"revision-exhausted")
        no_change=save(unspent,req("ArliMode"))
        assert no_change["status"]=="SyntheticNoChange" and no_change["revision"]==MAX_REVISION
        expire=grant();time[0]+=2
        deny(expire,req(snapshot=saved),"grant-refused")
        deny(a,r,"grant-refused")
        t1,t2=grant(ttl=10),grant(ttl=10)
        barrier=threading.Barrier(2)
        results=[]
        def race(token, number):
            barrier.wait(timeout=5)
            results.append(save(token,req(patch={"profile":{"LogitechDPI":800}},number=number,snapshot=saved)))
        threads=[threading.Thread(target=race,args=(token,i)) for i,token in enumerate((t1,t2),9)]
        for t in threads:t.start()
        for t in threads:t.join(timeout=5)
        assert len(results)==2 and sum(x["status"]=="SyntheticSaveCommitted" for x in results)==1
        assert sum(x.get("reason")=="stale-base" for x in results)==1
        assert store.db.execute("SELECT COUNT(*) FROM history WHERE name='FabMode'").fetchone()[0]==3
        for name,s in snapshots.items():
            if name!="FabMode":
                raw,dirty=store.db.execute("SELECT bundle,dirty FROM profiles WHERE name=?",(name,)).fetchone()
                assert raw==canonical_bytes(s) and dirty==0
        print("PASS: disposable SQLite typed Save, synthetic per-profile TTL grant, exact conflict, rollback, receipt, concurrent compare-and-swap, opaque data preservation; no actual auth or mutation route.")
    finally:
        store.close()


if __name__=="__main__":
    main()
