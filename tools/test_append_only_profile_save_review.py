"""Actual append-only SQLite review fixtures; no API or real profile data."""
import argparse
import copy
import json
import multiprocessing
import os
import secrets
import sqlite3
import threading

from append_only_profile_save_review import (
    AppendOnlyReview, BackendContract, SYNTHETIC_OWNER, MAX_REVISION, SELECT_LATEST,
)
from strict_shared_draft_review import DraftRefusal, bundle_hashes, canonical_bytes
from test_shared_schema_v1_review import ROOT, backend_result, same


def main():
    if not __debug__:
        raise RuntimeError("Assertions must be enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("--backend-checkout", required=True)
    args = parser.parse_args()
    contract = BackendContract(args.backend_checkout)
    catalogue = json.loads((ROOT / "tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))
    for c in catalogue["cases"]:
        assert same(backend_result(c,contract.validation),c["expected"])
    cases = {c["id"]:c for c in catalogue["cases"]}
    snapshots = {name:{"revision":7,
                       "profile":copy.deepcopy(cases["profile-defaults-"+name]["expected"]["value"]),
                       "graphics":copy.deepcopy(cases["graphics-defaults-"+name]["expected"]["value"]),
                       "cfg":'// retained\r\n  Sensitivity 1.25 // opaque comment\r\nbind "r" "+reload"\r\n'}
                 for name in contract.validation.PROFILE_CFG_FILES}
    snapshots["ArliMode"]["revision"] = MAX_REVISION
    now = [100]
    ticks = []
    def clock():
        return ticks.pop(0) if ticks else now[0]
    store = AppendOnlyReview(contract,snapshots,clock)
    session = "synthetic-editor-session-" + secrets.token_hex(32)
    other_session = "synthetic-editor-session-" + secrets.token_hex(32)
    def grant(name="FabMode",ttl=10,holder=session):
        return store.issue_synthetic(SYNTHETIC_OWNER,name,holder,ttl)
    def request(name="FabMode",patch=None,number=1,snapshot=None):
        s = snapshots[name] if snapshot is None else snapshot
        return canonical_bytes({"requestId":f"{number:032x}","expectedRevision":s["revision"],
            "draft":{"contractVersion":1,"profileId":name,"baseRevision":s["revision"],
                     "baseHashes":bundle_hashes(s),"patch":patch or {}}}).decode("utf-8")
    def state():
        with store.connect(read_only=True) as db:
            return tuple(tuple(tuple(row) for row in db.execute(f"SELECT * FROM {table} ORDER BY 1,2"))
                         for table in ("profile_revisions","github_mirror_state","synthetic_editor_grants","synthetic_editor_receipts"))
    def snapshot(name="FabMode"):
        with store.connect(read_only=True) as db:
            return store._snapshot(db.execute(SELECT_LATEST,(name,)).fetchone())
    def generation():
        with store.connect(read_only=True) as db:
            return db.execute("SELECT generation FROM github_mirror_state WHERE singleton=1").fetchone()[0]
    def denied(token, text, why, holder=session):
        before=state()
        assert store.save_synthetic(token,holder,text)=={"reviewOnly":True,"status":"Refused","reason":why}
        assert state()==before
    try:
        for identity in (None, object(), "public-action-cookie","csrf"):
            try:
                store.issue_synthetic(identity,"FabMode",session,10)
            except DraftRefusal as error:
                assert str(error)=="grant-refused"
            else:
                raise AssertionError("Anonymous authority accepted")
        token=grant()
        draft=request(patch={"profile":{"LogitechDPI":1600},"cfg":{"Sensitivity":"2.5"}})
        with store.connect(read_only=True) as db:
            assert token not in repr(tuple(tuple(r) for r in db.execute("SELECT * FROM synthetic_editor_grants")))
            assert session not in repr(tuple(tuple(r) for r in db.execute("SELECT * FROM synthetic_editor_grants")))
            try:
                db.execute("DELETE FROM synthetic_editor_grants")
            except sqlite3.OperationalError:
                pass
            else:
                raise AssertionError("Receipt observation connection permitted mutation")
        denied(token,draft,"grant-refused",other_session)
        denied(token,request("ArliMode"),"grant-refused")
        denied("public-action-cookie",draft,"grant-refused")
        invalid=json.loads(draft);invalid["draft"]["baseHashes"]["cfg"]="0"*64
        denied(token,canonical_bytes(invalid).decode("utf-8"),"stale-base")
        invalid=json.loads(draft);invalid["expectedRevision"]=8
        denied(token,canonical_bytes(invalid).decode("utf-8"),"stale-base")
        for opaque in ({"profile":{"LaunchWebsiteUrl":"https://example.invalid/"}},
                       {"profile":{"VoicePushToTalkKey":"X"}},
                       {"profile":{"Credentials":"x"}},
                       {"cfg":{"raw":"exit"}},{"cfg":{"Sensitivity":"2;exit"}}):
            before=state()
            assert store.save_synthetic(token,session,request(patch=opaque))["status"]=="Refused"
            assert state()==before
        before=state()
        assert store.save_synthetic(token,session,'{"requestId":1,"requestId":2}')["reason"]=="duplicate-field"
        assert state()==before
        # Real append, mirror generation, grant consumption and receipt
        # are rolled back together at every injected boundary.
        for point in ("after-append","after-dirty","after-spent","after-receipt"):
            before=state()
            assert store.save_synthetic(token,session,draft,fault=point)["status"]=="Unknown"
            assert state()==before and store.receipt_only(token,session,draft)["status"]=="NotConfirmed"
        expired=grant(ttl=2)
        before=state()
        ticks.extend((100,102))  # elapsed after append, before commit
        denied(expired,draft,"grant-refused")
        assert not ticks and state()==before
        # Commit succeeds but the response is lost. A new connection, and
        # a genuine separate process when fork is available, look up receipt
        # without calling Save again.
        expected_gen=generation()+1
        assert store.save_synthetic(token,session,draft,fault="after-commit")["status"]=="Unknown"
        after=state()
        committed={"reviewOnly":True,"status":"SyntheticSaveCommitted","revision":8}
        assert store.receipt_only(token,session,draft)==committed and state()==after
        if "fork" in multiprocessing.get_all_start_methods():
            ctx=multiprocessing.get_context("fork")
            queue=ctx.Queue()
            def lookup():
                queue.put(store.receipt_only(token,session,draft))
            child=ctx.Process(target=lookup)
            child.start()
            child.join(8)
            if child.is_alive():
                child.terminate();child.join(3)
                raise AssertionError("Separate receipt process timed out")
            assert child.exitcode==0 and queue.get(timeout=2)==committed
            queue.close();queue.join_thread()
            assert state()==after
            print("PASS: separate process reopened exact synthetic DB and read lost-response receipt.")
        # Exact same request is idempotent; a different request or holder
        # cannot obtain a receipt or perform another append.
        assert store.save_synthetic(token,session,draft)==committed and state()==after
        denied(token,request(number=2),"grant-spent")
        assert store.receipt_only(token,other_session,draft)["status"]=="Refused"
        assert generation()==expected_gen
        saved=snapshot()
        assert saved["revision"]==8 and saved["profile"]["LogitechDPI"]==1600
        assert saved["cfg"]==snapshots["FabMode"]["cfg"].replace("1.25","2.5")
        assert saved["profile"]["LaunchWebsiteUrl"]==snapshots["FabMode"]["profile"]["LaunchWebsiteUrl"]
        assert saved["graphics"]==snapshots["FabMode"]["graphics"]
        # Separate independent connections compete with real SQLite write
        # locking. Both use the same pinned append SQL; one current revision
        # can win, including the ordinary backend sync writer shape.
        token2=grant()
        draft2=request(patch={"profile":{"LogitechDPI":800}},number=3,snapshot=saved)
        sync_profile=copy.deepcopy(saved["profile"]);sync_profile["LogitechDPI"]=400
        barrier=threading.Barrier(2);results=[]
        def editor():
            barrier.wait(5);results.append(store.save_synthetic(token2,session,draft2))
        def sync():
            barrier.wait(5);results.append(store.ordinary_sync_fixture("FabMode",8,sync_profile,saved["graphics"],saved["cfg"]))
        workers=[threading.Thread(target=editor),threading.Thread(target=sync)]
        for worker in workers: worker.start()
        for worker in workers: worker.join(8)
        assert all(not worker.is_alive() for worker in workers) and len(results)==2
        editor_result=next(r for r in results if isinstance(r,dict))
        sync_result=next(r for r in results if isinstance(r,str))
        assert (editor_result["status"],sync_result) in (("SyntheticSaveCommitted","Conflict"),("Refused","Committed"))
        if editor_result["status"]=="Refused":
            assert editor_result["reason"]=="stale-base"
        assert snapshot()["revision"]==9 and generation()==expected_gen+1
        # Same-profile concurrent editors use separate database connections;
        # no shared in-memory lock can mask an accidental duplicate append.
        latest=snapshot()
        t1,t2=grant(),grant()
        r1=request(patch={"profile":{"LogitechDPI":1200}},number=4,snapshot=latest)
        r2=request(patch={"profile":{"LogitechDPI":2400}},number=5,snapshot=latest)
        barrier=threading.Barrier(2);outcomes=[]
        def race(token_arg, request_arg):
            barrier.wait(5);outcomes.append(store.save_synthetic(token_arg,session,request_arg))
        workers=[threading.Thread(target=race,args=pair) for pair in ((t1,r1),(t2,r2))]
        for worker in workers: worker.start()
        for worker in workers: worker.join(8)
        assert all(not worker.is_alive() for worker in workers) and len(outcomes)==2
        assert sum(x["status"]=="SyntheticSaveCommitted" for x in outcomes)==1
        assert sum(x.get("reason")=="stale-base" for x in outcomes)==1
        assert snapshot()["revision"]==10 and generation()==expected_gen+2
        with store.connect(read_only=True) as db:
            assert [row[0] for row in db.execute("SELECT revision FROM profile_revisions WHERE profile_name='FabMode' ORDER BY revision")]==[7,8,9,10]
            initial=store._snapshot(db.execute("SELECT revision,created_utc,profile_json,graphics_json,cfg_text FROM profile_revisions WHERE profile_name='FabMode' AND revision=7").fetchone())
            assert initial==snapshots["FabMode"]
        # No-op consumes only grant/receipt; exhausted changed revision refuses.
        other=grant("ArliMode")
        denied(other,request("ArliMode",{"profile":{"LogitechDPI":1600}}),"revision-exhausted")
        before_gen=generation()
        assert store.save_synthetic(other,session,request("ArliMode"))["status"]=="SyntheticNoChange"
        assert generation()==before_gen
        for name, value in snapshots.items():
            if name!="FabMode": assert snapshot(name)==value
        now[0]+=11
        assert store.receipt_only(token,session,draft)["status"]=="Refused"
        # No recursive scratch removal. Foreign sentinel survives refusal.
        foreign=store.root/"foreign.fixture"
        with foreign.open("xb") as out: out.write(b"synthetic foreign sentinel")
        try:
            try:
                store.close()
            except ValueError:
                assert foreign.read_bytes()==b"synthetic foreign sentinel" and store.path.exists()
            else:
                raise AssertionError("Unknown disposable inventory was deleted")
        finally:
            if foreign.exists() and foreign.read_bytes()==b"synthetic foreign sentinel": foreign.unlink()
        print("PASS: actual pinned append-only SQLite schema/helpers, strict per-session/base synthetic grant, history/mirror/spent/receipt atomicity, lost response, independent writer race, no-op, opaque fields, cleanup sentinel; no real route or authority.")
    finally:
        store.close()


if __name__ == "__main__":
    main()
