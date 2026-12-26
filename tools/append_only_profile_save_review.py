"""Source-only append-only typed Save fixture; no HTTP, live DB or auth authority."""
from __future__ import annotations

import ast
import hashlib
import json
import os
import pathlib
import re
import secrets
import sqlite3
import stat
import subprocess
import tempfile
import types
from contextlib import contextmanager

from strict_shared_draft_review import (
    DraftRefusal, bundle_hashes, canonical_bytes, closed, refuse, stage_draft, strict_json,
)

BACKEND = "05b73517bea0fbd7af519ac177c267e795cd7341"
SERVER_SHA256 = "3aeb7960c6823a795dd49e24a6627bdb3f2ad42f80f02cb9f57be85e9d15a9df"
VALIDATION_SHA256 = "c89bb1ee7e1c09be268f800a6d0e6c8795c95a08c30d4aa1fff3b0b4a4c04c3c"
MAX_REVISION = (1 << 53) - 1
MAX_TTL = 120
SYNTHETIC_OWNER = object()  # Fixture marker only, not owner authentication.
SELECT_LATEST = ("SELECT revision, created_utc, profile_json, graphics_json, cfg_text "
                 "FROM profile_revisions WHERE profile_name = ? ORDER BY revision DESC LIMIT 1")
APPEND = ("INSERT INTO profile_revisions "
          "(profile_name, revision, created_utc, profile_json, graphics_json, cfg_text) "
          "VALUES (?, ?, ?, ?, ?, ?)")
MIRROR_INIT = ("INSERT OR IGNORE INTO github_mirror_state "
               "(singleton, generation, mirrored_generation, last_attempt_utc, last_success_utc, last_error) "
               "VALUES (1, 1, 0, NULL, NULL, NULL)")


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class BackendContract:
    """Extract exact trusted Git source statements/functions, never import server."""
    def __init__(self, checkout):
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        def blob(leaf, expected):
            raw = subprocess.check_output(
                ["git", "--no-replace-objects", "-C", str(checkout), "show", BACKEND + ":" + leaf],
                env=env, timeout=10,
            )
            if digest(raw) != expected:
                raise ValueError("Pinned backend source differs")
            return raw
        validation = blob("validation.py", VALIDATION_SHA256)
        self.validation = types.ModuleType("synthetic_review_validation")
        exec(compile(validation, "pinned_review_validation.py", "exec"), self.validation.__dict__)
        server = ast.parse(blob("server.py", SERVER_SHA256))
        functions = {node.name: node for node in server.body if isinstance(node, ast.FunctionDef)}
        initializes = [node.args[0].value for node in ast.walk(functions["_initialize"])
                       if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                       and node.func.attr == "executescript" and len(node.args) == 1
                       and isinstance(node.args[0], ast.Constant) and isinstance(node.args[0].value, str)]
        if len(initializes) != 1:
            raise ValueError("Pinned schema extraction changed")
        schema = initializes[0]
        prefixes = ("CREATE TABLE IF NOT EXISTS profile_revisions (",
                    "CREATE INDEX IF NOT EXISTS ix_profile_revisions_created",
                    "CREATE TABLE IF NOT EXISTS github_mirror_state (")
        statements = [s.strip() for s in schema.split(";") if s.strip()]
        selected = [[s for s in statements if s.startswith(prefix)] for prefix in prefixes]
        if any(len(s) != 1 for s in selected):
            raise ValueError("Pinned schema inventory changed")
        self.schema = ";\n".join(s[0] for s in selected) + ";"
        sync = [n for n in ast.walk(server) if isinstance(n, ast.FunctionDef) and n.name == "_put_profile_sync"]
        if len(sync) != 1:
            raise ValueError("Pinned sync source missing")
        literals = {n.value for n in ast.walk(sync[0]) if isinstance(n, ast.Constant) and isinstance(n.value, str)}
        initial_literals = {n.value for n in ast.walk(functions["_initialize"])
                            if isinstance(n, ast.Constant) and isinstance(n.value, str)}
        if not {SELECT_LATEST, APPEND}.issubset(literals) or MIRROR_INIT not in initial_literals:
            raise ValueError("Pinned append-only SQL changed")
        space = {"sqlite3": sqlite3, "json": json}
        module = ast.Module(body=[functions["_json_bytes"], functions["_mark_github_mirror_dirty"]], type_ignores=[])
        exec(compile(module, "pinned_backend_pure_helpers.py", "exec"), space)
        self.json_bytes = space["_json_bytes"]
        self.mark_dirty = space["_mark_github_mirror_dirty"]


def _regular(path, directory=False):
    entry = path.lstat()
    return (not stat.S_ISLNK(entry.st_mode)
            and not (getattr(entry, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0))
            and (stat.S_ISDIR(entry.st_mode) if directory else stat.S_ISREG(entry.st_mode)))


def _identity(path):
    entry = path.lstat()
    return entry.st_dev, entry.st_ino


class AppendOnlyReview:
    """Own unique disposable file-backed SQLite only; no caller DB path."""
    def __init__(self, contract, snapshots, clock):
        self.contract = contract
        self.clock = clock
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="CafeAppendSaveFixture-")).resolve()
        self.root_identity = _identity(self.root)
        self.path = self.root / "fixture.sqlite"
        fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        try:
            entry = os.fstat(fd)
            self.file_identity = entry.st_dev, entry.st_ino
        finally:
            os.close(fd)
        with self.connect() as db:
            db.execute("PRAGMA journal_mode=WAL")
            db.executescript(contract.schema)
            db.execute(MIRROR_INIT)
            db.executescript("""
              CREATE TABLE synthetic_editor_grants (
                digest TEXT PRIMARY KEY, session_hash TEXT NOT NULL, profile_name TEXT NOT NULL,
                revision INTEGER NOT NULL, base_hashes TEXT NOT NULL,
                issued INTEGER NOT NULL, expires INTEGER NOT NULL, spent INTEGER NOT NULL DEFAULT 0);
              CREATE TABLE synthetic_editor_receipts (
                grant_digest TEXT PRIMARY KEY, request_id TEXT NOT NULL,
                request_digest TEXT NOT NULL, result BLOB NOT NULL);
            """)
            for name, snapshot in snapshots.items():
                probe = {"contractVersion":1, "profileId":name, "baseRevision":snapshot["revision"],
                         "baseHashes":bundle_hashes(snapshot), "patch":{}}
                if stage_draft(contract.validation, snapshot, probe)["changed"]:
                    refuse("invalid-snapshot")
                db.execute(APPEND, (name, snapshot["revision"], "2026-12-26T00:00:00Z",
                                    self._json(snapshot["profile"]), self._json(snapshot["graphics"]), snapshot["cfg"]))

    def _json(self, value):
        raw = self.contract.json_bytes(value)
        if raw != canonical_bytes(value):
            refuse("invalid-snapshot")
        return raw.decode("utf-8")

    @contextmanager
    def connect(self, read_only=False):
        if (not _regular(self.root, True) or not _regular(self.path)
                or _identity(self.root) != self.root_identity or _identity(self.path) != self.file_identity):
            raise ValueError("Disposable database object changed")
        # A writable SQLite-owned handle can clean its own WAL sidecars on
        # last close. Read-only observations still reject any SQL mutation;
        # never manually delete WAL/SHM files or use caller DB paths.
        db = sqlite3.connect(self.path.as_uri() + "?mode=rw", uri=True, isolation_level=None, timeout=5)
        db.row_factory = sqlite3.Row
        try:
            if read_only:
                db.execute("PRAGMA query_only=ON")
            yield db
        finally:
            db.close()

    def close(self):
        # No recursive cleanup or deletion of unrecognized entries. All
        # independent connections must be closed; SQLite removes its sidecars.
        if (not _regular(self.root, True) or not _regular(self.path)
                or _identity(self.root) != self.root_identity or _identity(self.path) != self.file_identity):
            raise ValueError("Unexpected disposable database retained")
        if set(self.root.iterdir()) != {self.path}:
            raise ValueError("Unexpected disposable inventory retained")
        self.path.unlink()
        self.root.rmdir()

    def _now(self):
        now = self.clock()
        if type(now) is not int or not 0 <= now <= MAX_REVISION - MAX_TTL:
            refuse("clock-unavailable")
        return now

    @staticmethod
    def _session(session):
        if type(session) is not str or not re.fullmatch(r"synthetic-editor-session-[a-f0-9]{64}", session):
            refuse("grant-refused")
        return digest(session.encode("ascii"))

    @staticmethod
    def _token(token):
        if type(token) is not str or not re.fullmatch(r"synthetic-editor-[a-f0-9]{64}", token):
            refuse("grant-refused")
        return digest(token.encode("ascii"))

    @staticmethod
    def _snapshot(row):
        if row is None:
            refuse("stale-base")
        profile = strict_json(row["profile_json"])
        graphics = strict_json(row["graphics_json"])
        if (canonical_bytes(profile).decode("utf-8") != row["profile_json"]
                or canonical_bytes(graphics).decode("utf-8") != row["graphics_json"]):
            refuse("invalid-snapshot")
        return {"revision":row["revision"], "profile":profile, "graphics":graphics, "cfg":row["cfg_text"]}

    def issue_synthetic(self, owner, name, session, ttl):
        if owner is not SYNTHETIC_OWNER or type(name) is not str or name not in self.contract.validation.PROFILE_CFG_FILES:
            refuse("grant-refused")
        if type(ttl) is not int or not 1 <= ttl <= MAX_TTL:
            refuse("grant-refused")
        session_hash = self._session(session)
        token = "synthetic-editor-" + secrets.token_hex(32)
        with self.connect() as db:
            db.execute("BEGIN IMMEDIATE")
            try:
                now = self._now()
                snapshot = self._snapshot(db.execute(SELECT_LATEST, (name,)).fetchone())
                base = bundle_hashes(snapshot)
                if stage_draft(self.contract.validation, snapshot, {"contractVersion":1,"profileId":name,
                    "baseRevision":snapshot["revision"],"baseHashes":base,"patch":{}})["changed"]:
                    refuse("invalid-snapshot")
                db.execute("INSERT INTO synthetic_editor_grants(digest,session_hash,profile_name,revision,base_hashes,issued,expires)"
                           " VALUES(?,?,?,?,?,?,?)", (self._token(token), session_hash, name, snapshot["revision"],
                            canonical_bytes(base).decode("utf-8"), now, now + ttl))
                db.execute("COMMIT")
            except BaseException:
                if db.in_transaction:
                    db.execute("ROLLBACK")
                raise
        return token

    def _request(self, text):
        req = strict_json(text)
        closed(req, {"requestId","expectedRevision","draft"}, "invalid-request")
        if (type(req["requestId"]) is not str or not re.fullmatch(r"[a-f0-9]{32}", req["requestId"])
                or type(req["expectedRevision"]) is not int or not 1 <= req["expectedRevision"] <= MAX_REVISION):
            refuse("invalid-request")
        draft = req["draft"]
        if type(draft) is not dict or type(draft.get("profileId")) is not str or type(draft.get("baseRevision")) is not int:
            refuse("invalid-request")
        if req["expectedRevision"] != draft["baseRevision"]:
            refuse("stale-base")
        return req, digest(canonical_bytes(req))

    def _grant(self, db, token, session, req):
        key = self._token(token)
        row = db.execute("SELECT * FROM synthetic_editor_grants WHERE digest=?", (key,)).fetchone()
        tick = self._now()
        if (row is None or row["session_hash"] != self._session(session)
                or row["profile_name"] != req["draft"]["profileId"]
                or not row["issued"] <= tick < row["expires"]):
            refuse("grant-refused")
        return key, row, tick

    @staticmethod
    def _receipt(db, key, req, request_digest):
        receipt = db.execute("SELECT request_id,request_digest,result FROM synthetic_editor_receipts WHERE grant_digest=?",
                             (key,)).fetchone()
        if receipt is None or receipt["request_id"] != req["requestId"] or receipt["request_digest"] != request_digest:
            refuse("grant-spent")
        return strict_json(receipt["result"].decode("utf-8"))

    def receipt_only(self, token, session, request_text):
        """Separate read-only lookup; no re-application after uncertain response."""
        try:
            req, request_digest = self._request(request_text)
            with self.connect(read_only=True) as db:
                key, row, _ = self._grant(db, token, session, req)
                if row["spent"] != 1:
                    return {"reviewOnly":True,"status":"NotConfirmed"}
                return self._receipt(db,key,req,request_digest)
        except DraftRefusal as exc:
            return {"reviewOnly":True,"status":"Refused","reason":str(exc)}
        except sqlite3.Error:
            return {"reviewOnly":True,"status":"Unknown"}

    def save_synthetic(self, token, session, request_text, *, fault=None):
        """Run a genuine append transaction using separate SQLite connection."""
        try:
            req, request_digest = self._request(request_text)
            with self.connect() as db:
                db.execute("BEGIN IMMEDIATE")
                try:
                    key, grant, tick = self._grant(db,token,session,req)
                    if grant["spent"] == 1:
                        receipt = self._receipt(db,key,req,request_digest)
                        db.execute("COMMIT")
                        return receipt
                    if (grant["revision"] != req["expectedRevision"]
                            or grant["base_hashes"] != canonical_bytes(req["draft"].get("baseHashes")).decode("utf-8")):
                        refuse("stale-base")
                    name = grant["profile_name"]
                    current = self._snapshot(db.execute(SELECT_LATEST,(name,)).fetchone())
                    if current["revision"] != req["expectedRevision"]:
                        refuse("stale-base")
                    staged = stage_draft(self.contract.validation,current,req["draft"])
                    revision = current["revision"]
                    if staged["changed"]:
                        if revision == MAX_REVISION:
                            refuse("revision-exhausted")
                        revision += 1
                        updated = staged["draft"]
                        db.execute(APPEND, (name,revision,"2026-12-26T00:00:01Z",
                                    self._json(updated["profile"]),self._json(updated["graphics"]),updated["cfg"]))
                        if fault == "after-append":
                            raise sqlite3.OperationalError("synthetic append fault")
                        self.contract.mark_dirty(db)
                        if fault == "after-dirty":
                            raise sqlite3.OperationalError("synthetic mirror fault")
                    result = {"reviewOnly":True,"status":"SyntheticSaveCommitted" if staged["changed"] else "SyntheticNoChange",
                              "revision":revision}
                    now = self._now()
                    if not tick <= now < grant["expires"]:
                        refuse("grant-refused")
                    if db.execute("UPDATE synthetic_editor_grants SET spent=1 WHERE digest=? AND spent=0",(key,)).rowcount != 1:
                        refuse("grant-spent")
                    if fault == "after-spent":
                        raise sqlite3.OperationalError("synthetic spent fault")
                    db.execute("INSERT INTO synthetic_editor_receipts VALUES(?,?,?,?)",
                               (key,req["requestId"],request_digest,canonical_bytes(result)))
                    if fault == "after-receipt":
                        raise sqlite3.OperationalError("synthetic receipt fault")
                    db.execute("COMMIT")
                    if fault == "after-commit":
                        return {"reviewOnly":True,"status":"Unknown"}  # response lost, no retry
                    return result
                except BaseException:
                    if db.in_transaction:
                        db.execute("ROLLBACK")
                    raise
        except DraftRefusal as exc:
            return {"reviewOnly":True,"status":"Refused","reason":str(exc)}
        except sqlite3.Error:
            return {"reviewOnly":True,"status":"Unknown"}

    def ordinary_sync_fixture(self, name, expected, profile, graphics, cfg):
        """Synthetic competing append-only writer using exact existing SQL."""
        validation = self.contract.validation
        profile = validation.normalize_profile(name, profile)
        graphics = validation.normalize_graphics(name, graphics, profile)
        cfg = validation.validate_cfg(cfg)
        with self.connect() as db:
            db.execute("BEGIN IMMEDIATE")
            try:
                current = self._snapshot(db.execute(SELECT_LATEST,(name,)).fetchone())
                if current["revision"] != expected:
                    db.execute("ROLLBACK")
                    return "Conflict"
                if (canonical_bytes(profile) == canonical_bytes(current["profile"])
                        and canonical_bytes(graphics) == canonical_bytes(current["graphics"]) and cfg == current["cfg"]):
                    db.execute("COMMIT")
                    return "NoChange"
                db.execute(APPEND,(name,expected+1,"2026-12-26T00:00:02Z",self._json(profile),self._json(graphics),cfg))
                self.contract.mark_dirty(db)
                db.execute("COMMIT")
                return "Committed"
            except BaseException:
                if db.in_transaction:
                    db.execute("ROLLBACK")
                raise
