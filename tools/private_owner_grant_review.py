"""Test-only private owner witness exchange. No actual owner auth, HTTP or live data."""
from __future__ import annotations

import hashlib
import hmac
import re
import secrets
import sqlite3
import threading

from append_only_profile_save_review import AppendOnlyReview, SELECT_LATEST, MAX_REVISION
from strict_shared_draft_review import (
    DraftRefusal, bundle_hashes, canonical_bytes, closed, refuse, stage_draft, strict_json,
)

WITNESS_TTL = 30
DOMAIN = b"CafeSyntheticPrivateEditorWitness-v1\0"
OWNER = "SyntheticFixtureOwner"
PURPOSE = "SyntheticTypedProfileSave"
SYNTHETIC_AUTHENTICATED_OWNER = object()  # Test-only transport identity, not user auth.
WITNESS_KEYS = {"version", "purpose", "subject", "profileId", "revision", "baseHashes",
                "sessionHash", "nonce", "issued", "expires"}


class FixtureMonotonicClock:
    """Reject rollback in this process; no cross-restart trusted production time."""

    def __init__(self, source):
        self.source = source
        self.high = -1
        self.lock = threading.Lock()

    def __call__(self):
        with self.lock:
            now = self.source()
            if type(now) is not int or not self.high <= now <= MAX_REVISION-WITNESS_TTL or now < 0:
                refuse("clock-unavailable")
            self.high = now
            return now


def _mac(key, raw):
    return hmac.new(key, DOMAIN + raw, hashlib.sha256).hexdigest()


def _exact_hashes(value):
    return (type(value) is dict and set(value) == {"profile", "graphics", "cfg"}
            and all(type(x) is str and re.fullmatch(r"[0-9a-f]{64}", x) for x in value.values()))


class SyntheticPrivateTransport:
    """Fixture stand-in for independently established private owner identity.

    Shared MAC key exists only in this disposable test process. It does not
    model configured Tailscale or production proxy authentication.
    """

    def __init__(self, key, clock):
        if type(key) is not bytes or len(key) != 32:
            raise ValueError("Synthetic fixture key required")
        self._key = key
        self._clock = clock

    def witness(self, authenticated_identity, profile, revision, hashes, session):
        if authenticated_identity is not SYNTHETIC_AUTHENTICATED_OWNER:
            refuse("owner-refused")
        if (type(profile) is not str or not re.fullmatch(r"[A-Za-z]{1,32}", profile)
                or type(revision) is not int or not 1 <= revision <= MAX_REVISION
                or not _exact_hashes(hashes)):
            refuse("invalid-witness")
        session_hash = AppendOnlyReview._session(session)
        now = self._clock()
        body = {"version":1, "purpose":PURPOSE, "subject":OWNER, "profileId":profile,
                "revision":revision, "baseHashes":hashes, "sessionHash":session_hash,
                "nonce":secrets.token_hex(32), "issued":now, "expires":now+WITNESS_TTL}
        raw = canonical_bytes(body)
        return raw.decode("utf-8"), _mac(self._key, raw)


class DisposableOwnerExchange:
    """Explicit synthetic private assertion -> single scoped editor grant.

    Existing append-only fixture's independent transaction and receipt path is
    reused unchanged. No anonymous owner endpoint or callable production route.
    """

    def __init__(self, store, key):
        if type(store) is not AppendOnlyReview or type(key) is not bytes or len(key) != 32:
            raise ValueError("Disposable fixture only")
        self._store = store
        self._key = key
        with store.connect() as db:
            db.execute("""CREATE TABLE synthetic_private_witness_spent(
                nonce_digest TEXT PRIMARY KEY, witness_digest TEXT NOT NULL, grant_digest TEXT NOT NULL)""")

    def _verified(self, text, signature, session):
        if type(text) is not str or type(signature) is not str or not re.fullmatch(r"[0-9a-f]{64}", signature):
            refuse("invalid-witness")
        try:
            raw = text.encode("utf-8")
        except UnicodeError:
            refuse("invalid-witness")
        if not 1 <= len(raw) <= 4096 or not hmac.compare_digest(_mac(self._key, raw), signature):
            refuse("owner-refused")
        body = strict_json(text)
        closed(body, WITNESS_KEYS, "invalid-witness")
        if canonical_bytes(body) != raw:
            refuse("invalid-witness")
        if (type(body["version"]) is not int or body["version"] != 1
                or body["purpose"] != PURPOSE or body["subject"] != OWNER):
            refuse("owner-refused")
        if (type(body["profileId"]) is not str or body["profileId"] not in self._store.contract.validation.PROFILE_CFG_FILES
                or not _exact_hashes(body["baseHashes"])
                or type(body["revision"]) is not int or not 1 <= body["revision"] <= MAX_REVISION
                or type(body["nonce"]) is not str or not re.fullmatch(r"[0-9a-f]{64}", body["nonce"])
                or type(body["issued"]) is not int or type(body["expires"]) is not int
                or not 0 <= body["issued"] < body["expires"] <= MAX_REVISION
                or body["expires"]-body["issued"] != WITNESS_TTL):
            refuse("invalid-witness")
        if body["sessionHash"] != AppendOnlyReview._session(session):
            refuse("grant-refused")
        return body, hashlib.sha256(raw).hexdigest()

    def exchange(self, text, signature, session, *, fixture_fault=False):
        # No identity claims accepted from anonymous cookies or client booleans.
        try:
            body, witness_digest = self._verified(text, signature, session)
            now = self._store._now()
            if not body["issued"] <= now < body["expires"]:
                refuse("grant-refused")
            bearer = "synthetic-editor-" + secrets.token_hex(32)
            grant_digest = AppendOnlyReview._token(bearer)
            nonce_digest = hashlib.sha256(body["nonce"].encode("ascii")).hexdigest()
            with self._store.connect() as db:
                db.execute("BEGIN IMMEDIATE")
                try:
                    if db.execute("SELECT 1 FROM synthetic_private_witness_spent WHERE nonce_digest=?", (nonce_digest,)).fetchone():
                        refuse("witness-spent")
                    tick = self._store._now()
                    if not body["issued"] <= tick < body["expires"]:
                        refuse("grant-refused")
                    name = body["profileId"]
                    snapshot=self._store._snapshot(db.execute(SELECT_LATEST,(name,)).fetchone())
                    hashes=bundle_hashes(snapshot)
                    if snapshot["revision"] != body["revision"] or hashes != body["baseHashes"]:
                        refuse("stale-base")
                    request={"contractVersion":1,"profileId":name,"baseRevision":snapshot["revision"],
                             "baseHashes":hashes,"patch":{}}
                    if stage_draft(self._store.contract.validation,snapshot,request)["changed"]:
                        refuse("invalid-snapshot")
                    db.execute("INSERT INTO synthetic_editor_grants(digest,session_hash,profile_name,revision,base_hashes,issued,expires) VALUES(?,?,?,?,?,?,?)",
                               (grant_digest,body["sessionHash"],name,body["revision"],canonical_bytes(hashes).decode("utf-8"),tick,body["expires"]))
                    if fixture_fault:
                        raise sqlite3.OperationalError("synthetic handoff fault")
                    db.execute("INSERT INTO synthetic_private_witness_spent VALUES(?,?,?)",
                               (nonce_digest,witness_digest,grant_digest))
                    end = self._store._now()
                    if not tick <= end < body["expires"]:
                        refuse("grant-refused")
                    db.execute("COMMIT")
                except BaseException:
                    if db.in_transaction:
                        db.execute("ROLLBACK")
                    raise
            # Synthetic bearer returned only to its exact test session; no URL,
            # public action token, logs, actual secret or separate auth route.
            return {"reviewOnly":True,"status":"SyntheticGrantIssued","bearer":bearer}
        except DraftRefusal as exc:
            return {"reviewOnly":True,"status":"Refused","reason":str(exc)}
        except sqlite3.Error:
            return {"reviewOnly":True,"status":"Unknown"}
