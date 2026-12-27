"""Exercise test-only private owner witness, exact bound grant and append receipt."""
from __future__ import annotations
import argparse
import copy
import json
import secrets
import threading

from append_only_profile_save_review import AppendOnlyReview, BackendContract, SELECT_LATEST
from private_owner_grant_review import (
    DisposableOwnerExchange, FixtureMonotonicClock, SyntheticPrivateTransport,
    SYNTHETIC_AUTHENTICATED_OWNER, _mac,
)
from strict_shared_draft_review import DraftRefusal, bundle_hashes, canonical_bytes
from test_shared_schema_v1_review import ROOT, backend_result, same


def main():
    if not __debug__:
        raise RuntimeError("Assertions must be enabled")
    parser=argparse.ArgumentParser()
    parser.add_argument("--backend-checkout",required=True)
    args=parser.parse_args()
    contract=BackendContract(args.backend_checkout)
    cat=json.loads((ROOT/"tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))
    for case in cat["cases"]:
        assert same(backend_result(case,contract.validation),case["expected"])
    cases={case["id"]:case for case in cat["cases"]}
    snapshots={name:{"revision":7,
                    "profile":copy.deepcopy(cases["profile-defaults-"+name]["expected"]["value"]),
                    "graphics":copy.deepcopy(cases["graphics-defaults-"+name]["expected"]["value"]),
                    "cfg":'// opaque\r\nsensitivity "1.2"\r\nbind "r" "+reload"\r\n'}
               for name in contract.validation.PROFILE_CFG_FILES}
    t=[100]
    ticks=[]
    clock=FixtureMonotonicClock(lambda:ticks.pop(0) if ticks else t[0])
    key=secrets.token_bytes(32)
    store=AppendOnlyReview(contract,snapshots,clock)
    owner=SyntheticPrivateTransport(key,clock)
    bridge=DisposableOwnerExchange(store,key)
    session="synthetic-editor-session-"+secrets.token_hex(32)
    other="synthetic-editor-session-"+secrets.token_hex(32)
    def state():
        with store.connect(read_only=True) as db:
            return tuple(tuple(tuple(r) for r in db.execute("SELECT * FROM "+name+" ORDER BY 1,2"))
                         for name in ("profile_revisions","github_mirror_state","synthetic_editor_grants",
                                      "synthetic_editor_receipts","synthetic_private_witness_spent"))
    def witness(name="FabMode",base=None,recipient=session):
        base=base or snapshots[name]
        return owner.witness(SYNTHETIC_AUTHENTICATED_OWNER,name,base["revision"],bundle_hashes(base),recipient)
    def deny(text,sig,reason,recipient=session):
        before=state()
        result=bridge.exchange(text,sig,recipient)
        assert result=={"reviewOnly":True,"status":"Refused","reason":reason},result
        assert state()==before
    def signed(body):
        raw=canonical_bytes(body)
        return raw.decode(),_mac(key,raw)  # Test-only malformed authenticated transport cases.
    def request(name,base,patch,number):
        return canonical_bytes({"requestId":f"{number:032x}","expectedRevision":base["revision"],
            "draft":{"contractVersion":1,"profileId":name,"baseRevision":base["revision"],
                     "baseHashes":bundle_hashes(base),"patch":patch}}).decode()
    try:
        for anonymous in ("public-action-session","csrf",None,True,object()):
            try:
                owner.witness(anonymous,"FabMode",7,bundle_hashes(snapshots["FabMode"]),session)
            except DraftRefusal as exc:
                assert str(exc)=="owner-refused"
            else:
                raise AssertionError("Anonymous caller issued owner witness")
        text,sig=witness()
        deny(text,sig,"grant-refused",other)
        deny(text,sig,"grant-refused","public-action-cookie")
        deny(text,"0"*64,"owner-refused")
        deny(text.replace("FabMode","ArliMode"),sig,"owner-refused")
        original=json.loads(text)
        for field,val,reason in (("subject","DifferentSyntheticOwner","owner-refused"),
                                 ("purpose","ActionSession","owner-refused"),
                                 ("profileId","Unknown","invalid-witness"),
                                 ("profileId","ArliMode","stale-base"),
                                 ("revision",6,"stale-base"),
                                 ("expires",999,"invalid-witness"),
                                 ("baseHashes",{"profile":"0"*64,"graphics":"1"*64,"cfg":"2"*64},"stale-base")):
            b=copy.deepcopy(original);b[field]=val
            deny(*signed(b),reason)
        b=copy.deepcopy(original);b["owner"]=True;deny(*signed(b),"invalid-witness")
        duplicate=text[:-1]+',"version":1}'
        deny(duplicate,_mac(key,duplicate.encode()),"duplicate-field")
        noncanonical=" "+text
        deny(noncanonical,_mac(key,noncanonical.encode()),"invalid-witness")
        before=state()
        assert bridge.exchange(text,sig,session,fixture_fault=True)=={"reviewOnly":True,"status":"Unknown"}
        assert state()==before
        issued=bridge.exchange(text,sig,session)
        assert issued["status"]=="SyntheticGrantIssued"
        bearer=issued["bearer"]
        deny(text,sig,"witness-spent")
        stored=repr(state())
        for secret in (bearer,session,sig,key.hex(),original["nonce"]):
            assert secret not in stored
        draft=request("FabMode",snapshots["FabMode"],{"profile":{"LogitechDPI":1600}},1)
        before=state()
        assert store.save_synthetic(bearer,other,draft)["reason"]=="grant-refused" and state()==before
        wrong_profile=request("ArliMode",snapshots["ArliMode"],{"profile":{"LogitechDPI":1600}},2)
        assert store.save_synthetic(bearer,session,wrong_profile)["reason"]=="grant-refused" and state()==before
        assert store.save_synthetic(bearer,session,draft,fault="after-commit")["status"]=="Unknown"
        committed={"reviewOnly":True,"status":"SyntheticSaveCommitted","revision":8}
        after=state()
        assert store.receipt_only(bearer,session,draft)==committed and state()==after
        assert store.save_synthetic(bearer,session,draft)==committed and state()==after
        old=witness()
        deny(*old,"stale-base")
        # Fresh exact base and one authenticated witness, two independent exchange callers.
        with store.connect(read_only=True) as db:
            base=store._snapshot(db.execute(SELECT_LATEST,("FabMode",)).fetchone())
        fresh=witness(base=base);barrier=threading.Barrier(2);results=[]
        def exchange():
            barrier.wait(5);results.append(bridge.exchange(*fresh,session))
        workers=[threading.Thread(target=exchange) for _ in range(2)]
        for worker in workers:worker.start()
        for worker in workers:worker.join(8)
        assert len(results)==2 and all(not worker.is_alive() for worker in workers)
        assert sum(x["status"]=="SyntheticGrantIssued" for x in results)==1
        assert sum(x.get("reason")=="witness-spent" for x in results)==1
        # Expired private witness and bound grant cannot be revived by clock rollback.
        expiring=witness("ArliMode")
        # Private witness expires after insert, before commit: both grant and
        # witness consumption must roll back atomically.
        before=state()
        ticks.extend([100,100,130])
        deny(*expiring,"grant-refused")
        assert not ticks and state()==before
        t[0]=131
        deny(*expiring,"grant-refused")
        t[0]=101
        deny(*expiring,"clock-unavailable")
        assert store.receipt_only(bearer,session,draft)["reason"]=="clock-unavailable"
        t[0]=132
        deny(*expiring,"grant-refused")
        for name,snapshot in snapshots.items():
            if name!="FabMode":
                with store.connect(read_only=True) as db:
                    assert store._snapshot(db.execute(SELECT_LATEST,(name,)).fetchone())==snapshot
        print("PASS: synthetic authenticated owner witness, exact session/profile/base, invalid MAC/identity/expiry/rollback/refusal, atomic consume+grant, competing witness exchange, append+lost response receipt, no anonymous write or actual auth.")
    finally:
        store.close()

if __name__=="__main__":
    main()
