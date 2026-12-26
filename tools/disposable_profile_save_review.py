"""Inert disposable SQLite Save contract, never a server or authentication route."""
from __future__ import annotations

import hashlib
import re
import secrets
import sqlite3
import threading

from strict_shared_draft_review import (
    DraftRefusal, bundle_hashes, canonical_bytes, closed, refuse, stage_draft, strict_json,
)

MAX_REVISION = (1 << 53) - 1
MAX_TTL = 120
SYNTHETIC_OWNER = object()  # Test sentinel, NOT real owner authentication.


class DisposableSaveReview:
    """Synthetic only; no persistent path, app imports, network or actual credentials."""

    def __init__(self, validation, snapshots, clock):
        self.validation = validation
        self.clock = clock  # Fixture trusted monotonically increasing clock.
        self.lock = threading.Lock()
        self.db = sqlite3.connect(":memory:", isolation_level=None, check_same_thread=False)
        self.db.executescript("""
          CREATE TABLE profiles(name TEXT PRIMARY KEY, revision INTEGER NOT NULL,
                                bundle BLOB NOT NULL, dirty INTEGER NOT NULL DEFAULT 0);
          CREATE TABLE history(name TEXT NOT NULL, revision INTEGER NOT NULL,
                               bundle BLOB NOT NULL, PRIMARY KEY(name,revision));
          CREATE TABLE grants(digest TEXT PRIMARY KEY, profile TEXT NOT NULL,
                              expires INTEGER NOT NULL, spent INTEGER NOT NULL DEFAULT 0);
          CREATE TABLE receipts(grant_digest TEXT PRIMARY KEY, request_id TEXT NOT NULL,
                                request_digest TEXT NOT NULL, result BLOB NOT NULL);
        """)
        self._last_tick = -1
        for name, snapshot in snapshots.items():
            request = {"contractVersion": 1, "profileId": name,
                       "baseRevision": snapshot["revision"], "baseHashes": bundle_hashes(snapshot),
                       "patch": {}}
            review = stage_draft(validation, snapshot, request)
            if review["changed"]:
                refuse("invalid-snapshot")
            raw = canonical_bytes(snapshot)
            self.db.execute("INSERT INTO profiles(name,revision,bundle) VALUES(?,?,?)",
                            (name, snapshot["revision"], raw))
            self.db.execute("INSERT INTO history VALUES(?,?,?)", (name, snapshot["revision"], raw))

    def close(self):
        with self.lock:
            self.db.close()

    def _tick(self):
        tick = self.clock()
        if type(tick) is not int or tick < self._last_tick or not 0 <= tick <= MAX_REVISION-MAX_TTL:
            refuse("clock-unavailable")
        self._last_tick = tick
        return tick

    def issue_synthetic_grant(self, owner, name, ttl):
        """Fixture-only identity sentinel; never derive from action cookie or CSRF."""
        with self.lock:
            if owner is not SYNTHETIC_OWNER or type(name) is not str or name not in self.validation.PROFILE_CFG_FILES:
                refuse("grant-refused")
            if type(ttl) is not int or not 1 <= ttl <= MAX_TTL:
                refuse("grant-refused")
            if self.db.execute("SELECT 1 FROM profiles WHERE name=?", (name,)).fetchone() is None:
                refuse("grant-refused")
            token = "synthetic-editor-" + secrets.token_hex(32)
            digest = hashlib.sha256(token.encode("ascii")).hexdigest()
            self.db.execute("INSERT INTO grants(digest,profile,expires) VALUES(?,?,?)",
                            (digest, name, self._tick()+ttl))
            return token  # Synthetic fixture bearer only; never a real credential.

    def save_synthetic(self, token, request_json, *, fixture_fail_after_update=False):
        """Validate one exact request against authoritative fresh in-memory row."""
        try:
            if type(token) is not str or not re.fullmatch(r"synthetic-editor-[0-9a-f]{64}", token):
                refuse("grant-refused")
            req = strict_json(request_json)
            closed(req, {"requestId", "expectedRevision", "draft"}, "invalid-request")
            if type(req["requestId"]) is not str or not re.fullmatch(r"[0-9a-f]{32}", req["requestId"]):
                refuse("invalid-request")
            if type(req["expectedRevision"]) is not int or not 1 <= req["expectedRevision"] <= MAX_REVISION:
                refuse("invalid-request")
            draft = req["draft"]
            if type(draft) is not dict or type(draft.get("profileId")) is not str or type(draft.get("baseRevision")) is not int:
                refuse("invalid-request")
            if draft["baseRevision"] != req["expectedRevision"]:
                refuse("stale-base")
            digest = hashlib.sha256(token.encode("ascii")).hexdigest()
            request_digest = hashlib.sha256(canonical_bytes(req)).hexdigest()
            name = draft["profileId"]
            with self.lock:
                self.db.execute("BEGIN IMMEDIATE")
                try:
                    row = self.db.execute("SELECT profile,expires,spent FROM grants WHERE digest=?", (digest,)).fetchone()
                    if row is None or row[0] != name or self._tick() >= row[1]:
                        refuse("grant-refused")
                    if row[2] == 1:
                        previous = self.db.execute("SELECT request_id,request_digest,result FROM receipts WHERE grant_digest=?", (digest,)).fetchone()
                        if previous is None or previous[:2] != (req["requestId"], request_digest):
                            refuse("grant-spent")
                        result = strict_json(previous[2].decode("utf-8"))
                        self.db.execute("COMMIT")
                        return result
                    current = self.db.execute("SELECT revision,bundle FROM profiles WHERE name=?", (name,)).fetchone()
                    if current is None or current[0] != req["expectedRevision"]:
                        refuse("stale-base")
                    snapshot = strict_json(current[1].decode("utf-8"))
                    if snapshot["revision"] != current[0]:
                        refuse("invalid-snapshot")
                    staged = stage_draft(self.validation, snapshot, draft)
                    revision = current[0]
                    if staged["changed"]:
                        if revision == MAX_REVISION:
                            refuse("revision-exhausted")
                        updated = {"revision": revision + 1, **staged["draft"]}
                        raw = canonical_bytes(updated)
                        changed = self.db.execute(
                            "UPDATE profiles SET revision=?,bundle=?,dirty=1 WHERE name=? AND revision=? AND bundle=?",
                            (revision+1, raw, name, revision, current[1])).rowcount
                        if changed != 1:
                            refuse("stale-base")
                        if fixture_fail_after_update:
                            raise sqlite3.OperationalError("synthetic fault")
                        self.db.execute("INSERT INTO history VALUES(?,?,?)", (name, revision+1, raw))
                        revision += 1
                    result = {"reviewOnly": True, "status": "SyntheticSaveCommitted" if staged["changed"] else "SyntheticNoChange", "revision": revision}
                    if self._tick() >= row[1]:
                        refuse("grant-refused")
                    if self.db.execute("UPDATE grants SET spent=1 WHERE digest=? AND spent=0", (digest,)).rowcount != 1:
                        refuse("grant-spent")
                    self.db.execute("INSERT INTO receipts VALUES(?,?,?,?)",
                                    (digest, req["requestId"], request_digest, canonical_bytes(result)))
                    self.db.execute("COMMIT")
                    return result
                except BaseException:
                    self.db.execute("ROLLBACK")
                    raise
        except DraftRefusal as exc:
            return {"reviewOnly": True, "status": "Refused", "reason": str(exc)}
        except sqlite3.Error:
            return {"reviewOnly": True, "status": "Unknown", "reason": "synthetic-transaction-failed"}
