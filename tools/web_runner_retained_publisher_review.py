"""Disarmed, in-memory model of a future exact Web Runner promotion.

No network, filesystem extraction, argv, credentials, GitHub transport or
production authority. Only a locally constructed SyntheticGitHub can mutate.
A real publisher must independently authenticate all evidence and reimplement
the held-file/numeric-ID adapter under a genuinely configured protected gate.
"""
from __future__ import annotations

import hashlib
import io
import json
import re
import stat
import zipfile
from copy import deepcopy
from dataclasses import dataclass, field

REPO = "fabjoncela/Cs-script"
OWNER = "fabjoncela"
OWNER_ID = 99296979
PUBLISHER_BOT = "github-actions[bot]"
PUBLISHER_BOT_ID = 41898282
GATE = "cafe-web-runner-production"
SOURCE_REF = "refs/heads/main"
WORKFLOW = ".github/workflows/web-runner-build-only-review.yml"
TARGET = "cafelauncher-web-runner-v0.7.18"
PRIOR = "cafelauncher-web-runner-v0.7.17"
ARTIFACT = "cafe-web-runner-0.7.18-review-not-for-install"
EXE = "CafeLauncherWebRunner.exe"
SHA_LIST = EXE + ".sha256"
MANIFEST = "CafeLauncherWebRunner.release.json"
PROOF = "runner-proof.jsonl"
PUBLIC = (EXE, SHA_LIST, MANIFEST)
CLOSED = PUBLIC + (PROOF,)
LIMITS = {EXE: (10000, 4 * 1024**2), SHA_LIST: (1, 1024), MANIFEST: (1, 1024), PROOF: (1, 4 * 1024**2)}
OLD_ID = 498859513
OLD_PINS = {
    EXE: (948624211, 73216, "ff826c1f3b2fe65e3f4e62078d46e2226115a787f5155c585c745e15ec06bc6c"),
    SHA_LIST: (948624204, 91, "45ba4c45c0121d4e7c93d964a701cf69b32c2c304f7f5357c5b463a35d93031d"),
    MANIFEST: (948624203, 109, "8eb87922306a64f4fda03514142a5376e2a3687734a687f11d4578f87111730b"),
}
SHA = re.compile(r"[a-f0-9]{64}\Z")
COMMIT = re.compile(r"[a-f0-9]{40}\Z")
MAX_ARCHIVE = 10 * 1024**2


class ReviewRefusal(Exception):
    """Fixed stage refusal, never an HTTP error body or secret."""


class AmbiguousWrite(ReviewRefusal):
    """Simulated uncertain response; never retried."""


def need(ok, reason):
    if not ok:
        raise ReviewRefusal(reason)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def pin(data):
    return {"sha256": digest(data), "size": len(data)}


def exact_keys(value, keys):
    return type(value) is dict and set(value) == set(keys)


def same(actual, expected):
    """JSON/fixture equality must not equate bools with integer 0/1."""
    if type(actual) is not type(expected):
        return False
    if type(expected) is dict:
        return (all(type(k) is str for k in actual) and actual.keys() == expected.keys() and
                all(same(actual[k], v) for k, v in expected.items()))
    if type(expected) in (list, tuple):
        return len(actual) == len(expected) and all(same(a, b) for a, b in zip(actual, expected))
    return actual == expected


def is_positive_id(value):
    return type(value) is int and 0 < value < 2**63


def strict_json(raw):
    def object_pairs(rows):
        result = {}
        for name, value in rows:
            need(name not in result, "duplicate-json-key")
            result[name] = value
        return result

    try:
        return json.loads(raw.decode("utf-8"), object_pairs_hook=object_pairs,
                          parse_constant=lambda _: (_ for _ in ()).throw(ReviewRefusal("nonfinite-json")))
    except (UnicodeError, ValueError, RecursionError):
        raise ReviewRefusal("invalid-json") from None


def approved_candidate(raw_receipt, expected_receipt_sha, archive, run, artifact, synthetic_proof):
    # These are synthetic inputs only. The real independent approval and proof
    # verifier must NOT be replaced by caller-controlled JSON or booleans.
    need(type(raw_receipt) is bytes and 0 < len(raw_receipt) <= 16384 and
         type(expected_receipt_sha) is str and SHA.fullmatch(expected_receipt_sha) and
         digest(raw_receipt) == expected_receipt_sha, "receipt-differs")
    receipt = strict_json(raw_receipt)
    need(exact_keys(receipt, ("schema", "version", "source", "buildRunId", "artifactId",
                              "artifactSha256", "artifactBytes", "files")) and
         type(receipt["schema"]) is int and receipt["schema"] == 1 and receipt["version"] == "0.7.18" and
         type(receipt["source"]) is str and COMMIT.fullmatch(receipt["source"]) and
         is_positive_id(receipt["buildRunId"]) and is_positive_id(receipt["artifactId"]) and
         type(receipt["artifactBytes"]) is int and 0 < receipt["artifactBytes"] <= MAX_ARCHIVE and
         type(receipt["artifactSha256"]) is str and SHA.fullmatch(receipt["artifactSha256"]) and
         exact_keys(receipt["files"], CLOSED), "receipt-shape")
    source = receipt["source"]
    need(same(run, {
        "id": receipt["buildRunId"], "repository": REPO, "headRepository": REPO,
        "source": source, "ref": SOURCE_REF, "workflow": WORKFLOW,
        "event": "workflow_dispatch", "actor": OWNER, "triggeringActor": OWNER,
        "attempt": 1, "status": "completed", "conclusion": "success",
        "candidateJob": "success", "closedProofStep": "success",
    }) and type(run["attempt"]) is int and type(run["id"]) is int, "build-run-differs")
    need(same(artifact, {
        "id": receipt["artifactId"], "runId": receipt["buildRunId"], "source": source,
        "name": ARTIFACT, "expired": False, "size": receipt["artifactBytes"],
        "digest": "sha256:" + receipt["artifactSha256"],
    }) and artifact["expired"] is False and type(artifact["id"]) is int and
        type(artifact["runId"]) is int and type(artifact["size"]) is int, "retained-artifact-differs")
    need(type(archive) is bytes and len(archive) == receipt["artifactBytes"] and
         digest(archive) == receipt["artifactSha256"], "archive-differs")
    files = {}
    try:
        with zipfile.ZipFile(io.BytesIO(archive), "r") as z:
            rows = z.infolist()
            need(len(rows) == len(CLOSED) and {r.filename for r in rows} == set(CLOSED), "archive-inventory")
            for entry in rows:
                expected = receipt["files"][entry.filename]
                lo, hi = LIMITS[entry.filename]
                mode = (entry.external_attr >> 16) & 0o170000
                need(not entry.is_dir() and entry.orig_filename == entry.filename and
                     mode in (0, stat.S_IFREG) and not entry.external_attr & 0x400 and
                     entry.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED) and not entry.flag_bits & 1 and lo <= entry.file_size <= hi and
                     exact_keys(expected, ("sha256", "size")) and type(expected["size"]) is int and
                     expected["size"] == entry.file_size and type(expected["sha256"]) is str and
                     SHA.fullmatch(expected["sha256"]), "archive-entry-shape")
                data = z.read(entry)
                need(same(pin(data), expected), "archive-entry-differs")
                files[entry.filename] = data
    except (OSError, RuntimeError, zipfile.BadZipFile, NotImplementedError, ValueError):
        raise ReviewRefusal("archive-unreadable") from None
    exe = files[EXE]
    expected_manifest = {"version": "0.7.18", "size": len(exe), "sha256": digest(exe)}
    manifest = strict_json(files[MANIFEST])
    need(same(manifest, expected_manifest) and type(manifest["size"]) is int and
         files[SHA_LIST] == (digest(exe) + "  " + EXE).encode("ascii"), "release-metadata-differs")
    # Fixture-only transcript compares exact subject/version/source/workflow
    # closure. Production must run a separately trusted cryptographic
    # verifier against held bytes; no success transcript is authority.
    expected_proof = tuple((n, digest(files[n]), digest(files[PROOF]), REPO, WORKFLOW, SOURCE_REF,
                            source, "https://token.actions.githubusercontent.com",
                            "https://slsa.dev/provenance/v1", "github-hosted")
                           for n in PUBLIC)
    need(type(synthetic_proof) is tuple and same(synthetic_proof, expected_proof), "synthetic-proof-differs")
    return receipt, files


@dataclass
class SyntheticProtectedGate:
    # Never read environment variables. The default state refuses everything.
    enabled: bool = False
    configured: bool = False
    name: str = GATE
    main_only: bool = False
    admins_may_bypass: bool = True
    required_reviewers: int = 0
    independent_reviewer: bool = False
    prevent_self_review: bool = False
    reviewer_login: str = ""
    reviewer_id: int = 0
    approved_exact_receipt: bool = False
    approved_receipt_sha: str = ""
    dispatch_actor: str = ""
    dispatch_actor_id: int = 0
    triggering_actor: str = ""
    triggering_actor_id: int = 0
    publication_attempt: int = 0
    publication_ref: str = ""
    repo_immutable: bool = False
    exclusive_sequence: bool = False
    policy_age_seconds: int = 999
    publisher_source_reviewed: bool = False
    candidate_source_on_reviewed_main: bool = False

    def validate(self, expected_receipt_sha):
        need(self.enabled is True and self.configured is True and self.name == GATE and
             self.main_only is True and self.admins_may_bypass is False and
             type(self.required_reviewers) is int and self.required_reviewers == 1 and
             self.independent_reviewer is True and self.prevent_self_review is True and
             self.reviewer_login == OWNER and type(self.reviewer_id) is int and self.reviewer_id == OWNER_ID and
             self.approved_exact_receipt is True and
             type(expected_receipt_sha) is str and SHA.fullmatch(expected_receipt_sha) and
             self.approved_receipt_sha == expected_receipt_sha and
             self.dispatch_actor == PUBLISHER_BOT and type(self.dispatch_actor_id) is int and self.dispatch_actor_id == PUBLISHER_BOT_ID and
             self.triggering_actor == PUBLISHER_BOT and type(self.triggering_actor_id) is int and self.triggering_actor_id == PUBLISHER_BOT_ID and
             type(self.publication_attempt) is int and self.publication_attempt == 1 and
             self.publication_ref == SOURCE_REF and self.repo_immutable is True and self.exclusive_sequence is True and
             type(self.policy_age_seconds) is int and 0 <= self.policy_age_seconds <= 60 and
             self.publisher_source_reviewed is True and self.candidate_source_on_reviewed_main is True,
             "protected-gate-unavailable")


def asset_row(name, asset_id, data):
    return {"id": asset_id, "name": name, "state": "uploaded", **pin(data)}


def prior_row():
    return {"id": OLD_ID, "tag": PRIOR, "draft": False, "prerelease": False,
            "immutable": True, "publishedAt": "2026-12-26T21:06:12Z", "assets": {n: {"id": i, "name": n, "state": "uploaded",
                                                "size": size, "sha256": sha}
                                          for n, (i, size, sha) in OLD_PINS.items()}}


@dataclass
class SyntheticGitHub:
    """Only an in-memory fixture. Not an injectable HTTP/CLI adapter."""
    gate: SyntheticProtectedGate = field(default_factory=SyntheticProtectedGate)
    old: dict = field(default_factory=prior_row)
    latest_id: int = OLD_ID
    tag_source: str | None = None
    target: dict | None = None
    raw_assets: dict = field(default_factory=dict)
    writes: list = field(default_factory=list)
    # Each fault is a one-shot test observation, not a retry toggle.
    fault: dict = field(default_factory=dict)
    unknown_destination: bool = False
    release_inventory_complete: bool = True
    inventory_extra: list = field(default_factory=list)
    unknown_latest: bool = False
    latest_override: dict | None = None

    def latest_readback(self):
        if self.unknown_latest:
            return None
        if self.latest_override is not None:
            return deepcopy(self.latest_override)
        return deepcopy(self.old if self.latest_id == OLD_ID else self.target)

    def require_prior(self, expected_receipt_sha):
        self.gate.validate(expected_receipt_sha)
        need(not self.unknown_latest and same(self.latest_id, OLD_ID) and same(self.old, prior_row()) and
             same(self.latest_readback(), prior_row()),
             "prior-latest-differs")

    def require_destination_absent(self, owned_tag=None):
        # Synthetic conjunction of authenticated exact 404 checks AND a
        # complete paginated release listing (including private drafts).
        need(not self.unknown_destination and self.release_inventory_complete is True and
             type(self.inventory_extra) is list and all(type(r) is dict and
             type(r.get("tag")) is str and r["tag"] and r["tag"] != TARGET
             for r in self.inventory_extra) and self.target is None and
             self.tag_source == owned_tag, "destination-not-proven-absent")

    def before(self, op):
        if self.fault.get(op) == "before":
            raise AmbiguousWrite("uncertain-" + op)

    def after(self, op):
        if self.fault.get(op) == "after":
            raise AmbiguousWrite("uncertain-" + op)
        if self.fault.get(op) == "prior-drift":
            self.latest_id = 123
        if self.fault.get(op) == "gate-drift":
            self.gate.repo_immutable = False
        if self.fault.get(op) == "unknown-latest":
            self.unknown_latest = True
        if self.fault.get(op) == "latest-readback-drift":
            self.latest_override = {"id": self.latest_id, "tag": "foreign"}
        if self.fault.get(op) == "destination-unknown":
            self.unknown_destination = True
        if self.fault.get(op) == "latest-id-type":
            self.latest_id = float(self.latest_id)

    def create_exact_tag(self, source):
        op = "create-tag"
        self.writes.append((op, TARGET, source))
        self.before(op)
        need(self.tag_source is None, "target-tag-exists")
        self.tag_source = source
        self.after(op)

    def create_draft(self, source):
        op = "create-draft"
        self.writes.append((op, TARGET, source, False))  # latest false
        self.before(op)
        need(self.target is None and self.tag_source == source, "destination-differs")
        self.target = {"id": 900001, "tag": TARGET, "source": source, "draft": True,
                       "prerelease": False, "immutable": False, "publishedAt": None, "assets": {}}
        self.after(op)
        return self.target["id"]

    def upload_numeric(self, release_id, name, data):
        op = "upload-" + name
        self.writes.append((op, release_id, name, digest(data)))
        self.before(op)
        need(is_positive_id(release_id) and self.target is not None and
             same(self.target["id"], release_id) and self.target["draft"] is True and
             name in PUBLIC and name not in self.target["assets"], "numeric-upload-differs")
        row = asset_row(name, 910001 + PUBLIC.index(name), data)
        self.target["assets"][name] = row
        self.raw_assets[row["id"]] = data
        if self.fault.get(op) == "wrong-readback":
            self.raw_assets[row["id"]] = data + b"x"
        if self.fault.get(op) == "wrong-id":
            self.target["id"] = 123
        if self.fault.get(op) == "wrong-id-type":
            self.target["id"] = float(self.target["id"])
        self.after(op)
        return row["id"]

    def publish_nonlatest(self, release_id):
        op = "publish-nonlatest"
        self.writes.append((op, release_id, False))
        self.before(op)
        need(is_positive_id(release_id) and self.target is not None and same(self.target["id"], release_id) and self.target["draft"] is True,
             "numeric-publication-differs")
        self.target["draft"] = False
        self.target["publishedAt"] = "2026-12-27T18:00:00Z"
        self.target["immutable"] = self.fault.get(op) != "mutable"
        if self.fault.get(op) == "premature-latest":
            self.latest_id = release_id
        self.after(op)

    def switch_latest(self, release_id):
        op = "switch-latest"
        self.writes.append((op, release_id, True))
        self.before(op)
        need(is_positive_id(release_id) and self.target is not None and same(self.target["id"], release_id) and
             self.target["draft"] is False and self.target["immutable"] is True,
             "numeric-latest-differs")
        self.latest_id = release_id
        self.after(op)


def exact_target(api, release_id, source, uploaded, files, *, draft):
    need(is_positive_id(release_id) and api.tag_source == source and type(api.target) is dict and
         exact_keys(api.target, ("id", "tag", "source", "draft", "prerelease", "immutable", "publishedAt", "assets")) and
         same(api.target["id"], release_id) and api.target["tag"] == TARGET and
         api.target["source"] == source and api.target["draft"] is draft and
         api.target["prerelease"] is False and api.target["immutable"] is (not draft) and
         same(api.target["publishedAt"], None if draft else "2026-12-27T18:00:00Z") and
         exact_keys(api.target["assets"], uploaded), "numeric-target-readback-differs")
    ids = set()
    for name, asset_id in uploaded.items():
        need(is_positive_id(asset_id) and asset_id not in ids and
             same(api.target["assets"][name], asset_row(name, asset_id, files[name])) and
             api.raw_assets.get(asset_id) == files[name], "numeric-asset-readback-differs")
        ids.add(asset_id)


def simulate_review(api, raw_receipt, expected_receipt_sha, archive, run, artifact, synthetic_proof):
    """Pure fixture outcome, never a publish instruction or real capability."""
    # Refuse subclass/custom adapters; this is intentionally not a transport interface.
    if type(api) is not SyntheticGitHub or type(api.gate) is not SyntheticProtectedGate:
        raise TypeError("Synthetic fixture required")
    need(not api.writes, "fixture-not-fresh")
    stage = "preflight"
    release_id = None
    uploaded = {}
    try:
        api.require_prior(expected_receipt_sha)
        receipt, files = approved_candidate(raw_receipt, expected_receipt_sha, archive, run, artifact, synthetic_proof)
        source = receipt["source"]
        api.require_destination_absent()
        stage = "create-tag"
        api.require_prior(expected_receipt_sha)
        api.create_exact_tag(source)
        api.require_destination_absent(source)
        stage = "create-draft"
        api.require_prior(expected_receipt_sha)
        api.require_destination_absent(source)
        release_id = api.create_draft(source)
        need(is_positive_id(release_id), "numeric-draft-id-differs")
        exact_target(api, release_id, source, uploaded, files, draft=True)
        for name in PUBLIC:
            stage = "upload-" + name
            api.require_prior(expected_receipt_sha)
            exact_target(api, release_id, source, uploaded, files, draft=True)
            uploaded[name] = api.upload_numeric(release_id, name, files[name])
            exact_target(api, release_id, source, uploaded, files, draft=True)
        stage = "publish-nonlatest"
        api.require_prior(expected_receipt_sha)
        exact_target(api, release_id, source, uploaded, files, draft=True)
        api.publish_nonlatest(release_id)
        api.require_prior(expected_receipt_sha)
        exact_target(api, release_id, source, uploaded, files, draft=False)
        stage = "switch-latest"
        api.require_prior(expected_receipt_sha)
        exact_target(api, release_id, source, uploaded, files, draft=False)
        api.switch_latest(release_id)
        stage = "final-readback"
        api.gate.validate(expected_receipt_sha)
        need(not api.unknown_latest and same(api.latest_id, release_id) and same(api.old, prior_row()) and
             same(api.latest_readback(), api.target),
             "latest-readback-differs")
        exact_target(api, release_id, source, uploaded, files, draft=False)
        status = "SyntheticLatestConfirmed"
    except ReviewRefusal:
        # Do not retry, delete, overwrite, switch back or repair. State is
        # observed only in the in-memory model; real uncertain writes need a
        # separately authorized fresh read-only investigation.
        actual_latest = api.latest_readback()
        expected_latest = prior_row() if api.latest_id == OLD_ID else api.target
        # Do not let a hidden numeric selector overrule contradictory or
        # unavailable Latest readback. No "prior latest" claim on drift.
        if (api.unknown_latest or not is_positive_id(api.latest_id) or
                not any(same(api.latest_id, x) for x in (OLD_ID, release_id)) or
                not same(actual_latest, expected_latest)):
            status = "SyntheticLatestUnknown"
        elif api.latest_id == release_id and release_id is not None:
            status = "SyntheticLatestNeedsReview"
        elif not same(api.old, prior_row()):
            status = "SyntheticPriorNeedsReview"
        elif api.target is not None and api.target.get("draft") is False:
            status = "SyntheticNonLatestNeedsReview"
        elif api.writes:
            status = "SyntheticPartialPriorLatest"
        else:
            status = "SyntheticBlockedNoWrites"
    return {"reviewOnly": True, "authority": "None", "status": status, "stage": stage,
            "serverVersionChanged": False}
