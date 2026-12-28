"""Inert exact-release state model fixtures; never contact GitHub or Windows."""
import io
import json
import stat
import unittest
import zipfile
from copy import deepcopy
from dataclasses import replace

from web_runner_retained_publisher_review import (
    ARTIFACT, CLOSED, COMMIT, EXE, GATE, MANIFEST, OLD_ID, OWNER, OWNER_ID, PUBLISHER_BOT, PUBLISHER_BOT_ID, PRIOR, PROOF,
    PUBLIC, REPO, SHA_LIST, SOURCE_REF, TARGET, WORKFLOW, SyntheticGitHub,
    SyntheticProtectedGate, ReviewRefusal, digest, pin, prior_row, simulate_review,
)

SOURCE = "b" * 40
RUN, ART = 100001, 100002


def good_gate(receipt_sha=None):
    receipt_sha = sample_inputs()[1] if receipt_sha is None else receipt_sha
    return SyntheticProtectedGate(enabled=True, configured=True, main_only=True,
                                  admins_may_bypass=False, required_reviewers=1,
                                  independent_reviewer=True, prevent_self_review=True,
                                  reviewer_login=OWNER, reviewer_id=OWNER_ID, approved_exact_receipt=True,
                                  approved_receipt_sha=receipt_sha, dispatch_actor=PUBLISHER_BOT, dispatch_actor_id=PUBLISHER_BOT_ID,
                                  triggering_actor=PUBLISHER_BOT, triggering_actor_id=PUBLISHER_BOT_ID, publication_attempt=1, publication_ref=SOURCE_REF,
                                  repo_immutable=True, exclusive_sequence=True, policy_age_seconds=5,
                                  publisher_source_reviewed=True, candidate_source_on_reviewed_main=True)


def sample_files():
    exe = b"MZ" + b"not an executable; inert fixture." * 400
    return {
        EXE: exe,
        SHA_LIST: (digest(exe) + "  " + EXE).encode("ascii"),
        MANIFEST: json.dumps({"version": "0.7.18", "sha256": digest(exe), "size": len(exe)},
                             separators=(",", ":")).encode("ascii"),
        PROOF: b"synthetic proof transcript fixture; not cryptographic authority",
    }


def sample_zip(files, *, extra=None, link=False):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_STORED) as z:
        for k, v in files.items():
            info = zipfile.ZipInfo(k, date_time=(2026, 12, 27, 0, 0, 0))
            info.create_system = 3
            info.external_attr = ((stat.S_IFLNK if link and k == PROOF else stat.S_IFREG) | 0o600) << 16
            z.writestr(info, v)
        if extra is not None:
            z.writestr(extra, b"inert")
    return buffer.getvalue()


def sample_inputs(files=None, *, extra=None, link=False):
    files = sample_files() if files is None else files
    archive = sample_zip(files, extra=extra, link=link)
    row = {
        "schema": 1, "version": "0.7.18", "source": SOURCE, "buildRunId": RUN, "artifactId": ART,
        "artifactSha256": digest(archive), "artifactBytes": len(archive),
        "files": {n: pin(v) for n, v in files.items()},
    }
    raw = json.dumps(row, sort_keys=True, separators=(",", ":")).encode("ascii")
    run = {"id": RUN, "repository": REPO, "headRepository": REPO, "source": SOURCE,
           "ref": SOURCE_REF, "workflow": WORKFLOW, "event": "workflow_dispatch",
           "actor": OWNER, "triggeringActor": OWNER, "attempt": 1, "status": "completed",
           "conclusion": "success", "candidateJob": "success", "closedProofStep": "success"}
    artifact = {"id": ART, "runId": RUN, "source": SOURCE, "name": ARTIFACT, "expired": False,
                "size": len(archive), "digest": "sha256:" + digest(archive)}
    transcript = tuple((n, digest(files[n]), digest(files[PROOF]), REPO, WORKFLOW, SOURCE_REF,
                        SOURCE, "https://token.actions.githubusercontent.com",
                        "https://slsa.dev/provenance/v1", "github-hosted") for n in PUBLIC)
    return [raw, digest(raw), archive, run, artifact, transcript]


class RetainedPublisherReview(unittest.TestCase):
    def execute(self, api=None, inputs=None):
        api = SyntheticGitHub(gate=good_gate()) if api is None else api
        result = simulate_review(api, *(sample_inputs() if inputs is None else inputs))
        self.assertIs(result["reviewOnly"], True)
        self.assertEqual(result["authority"], "None")
        self.assertIs(result["serverVersionChanged"], False)
        return api, result

    def assert_preflight_refusal(self, api, inputs=None):
        # In malformed-candidate tests simulate an exact approval of those
        # erroneous receipt bytes; independent candidate checks must still fail.
        if inputs is not None:
            api.gate.approved_receipt_sha = inputs[1]
        api, result = self.execute(api, inputs)
        self.assertEqual(api.writes, [])
        self.assertEqual(api.latest_id, OLD_ID)
        self.assertEqual(result["stage"], "preflight")

    def test_default_off_and_genuine_gate_matrix(self):
        self.assert_preflight_refusal(SyntheticGitHub())
        for change in (
            {"enabled": False}, {"configured": False}, {"name": "cafe-core-production"},
            {"main_only": False}, {"admins_may_bypass": True}, {"required_reviewers": 0},
            {"required_reviewers": True}, {"required_reviewers": 2}, {"independent_reviewer": False},
            {"prevent_self_review": False}, {"admins_may_bypass": None},
            {"reviewer_login": "other"}, {"reviewer_id": PUBLISHER_BOT_ID}, {"reviewer_id": "99296979"},
            {"approved_exact_receipt": False}, {"approved_receipt_sha": "7"*64},
            {"dispatch_actor": "other"}, {"dispatch_actor": OWNER}, {"dispatch_actor_id": OWNER_ID},
            {"triggering_actor": "other"}, {"triggering_actor": OWNER}, {"triggering_actor_id": OWNER_ID},
            {"triggering_actor_id": "41898282"}, {"publication_attempt": 2},
            {"publication_ref": "refs/tags/foreign"}, {"repo_immutable": False},
            {"exclusive_sequence": False}, {"policy_age_seconds": 61},
            {"policy_age_seconds": -1}, {"publisher_source_reviewed": False},
            {"candidate_source_on_reviewed_main": False},
        ):
            with self.subTest(change=change):
                self.assert_preflight_refusal(SyntheticGitHub(gate=replace(good_gate(), **change)))

    def test_exact_receipt_archive_and_proof(self):
        for index, replacement in (
            (1, "0" * 64), (2, b"tampered"), (3, {}), (4, {}), (5, ()),
        ):
            with self.subTest(index=index):
                x = sample_inputs()
                x[index] = replacement
                self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), x)
        for change in ({"attempt": 2}, {"attempt": True}, {"actor": "other"},
                       {"source": "c"*40}, {"ref": "refs/tags/foreign"},
                       {"conclusion": "failure"}, {"closedProofStep": "skipped"}):
            x = sample_inputs()
            x[3].update(change)
            self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), x)
        for change in ({"expired": True}, {"name": "other"}, {"source": "c"*40},
                       {"runId": 99}, {"id": 99}):
            x = sample_inputs()
            x[4].update(change)
            self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), x)
        x = sample_inputs()
        row = json.loads(x[0])
        row["artifactId"] = True
        x[0] = json.dumps(row).encode("ascii")
        x[1] = digest(x[0])
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), x)
        x = sample_inputs()
        x[0] = x[0][:-1] + b',"schema":1}'
        x[1] = digest(x[0])
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), x)

    def test_closed_archive_and_manifest(self):
        for kw in ({"extra": "../foreign"}, {"extra": "foreign"}, {"link": True}):
            self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), sample_inputs(**kw))
        for changed_name, changed_data in (
            (MANIFEST, b'{"version":"0.7.18","size":10000,"sha256":"wrong"}'),
            (SHA_LIST, b"foreign"), (EXE, b"tiny"),
        ):
            files = sample_files()
            files[changed_name] = changed_data
            self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate()), sample_inputs(files))

    def test_prior_latest_and_destination_absence(self):
        api = SyntheticGitHub(gate=good_gate(), unknown_destination=True)
        self.assert_preflight_refusal(api)
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate(), latest_override={"id": OLD_ID, "tag": "foreign"}))
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate(), release_inventory_complete=False))
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate(), inventory_extra=[{"tag": TARGET, "draft": True}]))
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate(), tag_source=SOURCE))
        self.assert_preflight_refusal(SyntheticGitHub(gate=good_gate(), target={"id": 91}))
        api = SyntheticGitHub(gate=good_gate())
        api.old["assets"][EXE]["sha256"] = "1" * 64
        self.assert_preflight_refusal(api)
        for field, value in (("immutable", 1), ("draft", 0), ("prerelease", 0), ("publishedAt", None)):
            api = SyntheticGitHub(gate=good_gate())
            api.old[field] = value
            self.assert_preflight_refusal(api)
        api, result = self.execute(SyntheticGitHub(gate=good_gate(), latest_id=float(OLD_ID)))
        self.assertEqual(api.writes, [])
        self.assertEqual(result["status"], "SyntheticLatestUnknown")
        api, result = self.execute(SyntheticGitHub(gate=good_gate(), latest_id=123))
        self.assertEqual(api.writes, [])
        self.assertEqual(result["status"], "SyntheticLatestUnknown")

    def test_only_numeric_id_same_exact_bytes_no_rebuild_or_extra_asset(self):
        api, result = self.execute()
        self.assertEqual(result["status"], "SyntheticLatestConfirmed")
        self.assertEqual([w[0] for w in api.writes],
                         ["create-tag", "create-draft"] + ["upload-" + n for n in PUBLIC] +
                         ["publish-nonlatest", "switch-latest"])
        self.assertEqual(api.writes[0], ("create-tag", TARGET, SOURCE))
        self.assertEqual(api.writes[1], ("create-draft", TARGET, SOURCE, False))
        self.assertEqual(api.writes[-2:], [("publish-nonlatest", 900001, False), ("switch-latest", 900001, True)])
        self.assertEqual(api.latest_id, 900001)
        self.assertEqual(api.old, prior_row())
        self.assertEqual(set(api.target["assets"]), set(PUBLIC))
        for w, name in zip(api.writes[2:5], PUBLIC):
            self.assertEqual(w, ("upload-" + name, 900001, name, digest(sample_files()[name])))
        with self.assertRaises(ReviewRefusal):
            self.execute(api)  # no replay or reuse

    def test_partial_and_ambiguous_never_retry_or_reuse_tag(self):
        ops = ["create-tag", "create-draft"] + ["upload-" + n for n in PUBLIC] + ["publish-nonlatest"]
        for op in ops:
            for when in ("before", "after"):
                api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={op: when}))
                with self.subTest(op=op, when=when):
                    self.assertEqual(api.latest_id, OLD_ID)
                    self.assertEqual(api.old, prior_row())
                    self.assertEqual([w[0] for w in api.writes].count(op), 1)
                    self.assertNotIn("switch-latest", [w[0] for w in api.writes])
                    self.assertNotEqual(result["status"], "SyntheticLatestConfirmed")
        api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"create-tag": "destination-unknown"}))
        self.assertEqual([w[0] for w in api.writes], ["create-tag"])
        self.assertEqual(api.latest_id, OLD_ID)
        for when in ("wrong-readback", "wrong-id", "wrong-id-type", "gate-drift"):
            api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"upload-"+MANIFEST: when}))
            self.assertEqual(api.latest_id, OLD_ID)
            self.assertNotIn("publish-nonlatest", [w[0] for w in api.writes])
            self.assertNotEqual(result["status"], "SyntheticLatestConfirmed")
        for fault in ("latest-readback-drift", "latest-id-type"):
            api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"upload-"+EXE: fault}))
            self.assertEqual(api.latest_id, OLD_ID)
            self.assertEqual(result["status"], "SyntheticLatestUnknown")
            self.assertNotIn("publish-nonlatest", [w[0] for w in api.writes])

    def test_immutable_nonlatest_readback_required_before_latest(self):
        for fault in ("mutable", "premature-latest", "gate-drift", "unknown-latest"):
            api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"publish-nonlatest": fault}))
            self.assertNotIn("switch-latest", [w[0] for w in api.writes])
            self.assertNotEqual(result["status"], "SyntheticLatestConfirmed")
        api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"switch-latest": "before"}))
        self.assertEqual(api.latest_id, OLD_ID)
        self.assertIs(api.target["immutable"], True)
        self.assertEqual(result["status"], "SyntheticNonLatestNeedsReview")
        api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"switch-latest": "after"}))
        self.assertEqual(api.latest_id, 900001)
        self.assertEqual([w[0] for w in api.writes].count("switch-latest"), 1)
        self.assertEqual(result["status"], "SyntheticLatestNeedsReview")
        api, result = self.execute(SyntheticGitHub(gate=good_gate(), fault={"switch-latest": "latest-readback-drift"}))
        self.assertEqual(result["status"], "SyntheticLatestUnknown")
        self.assertEqual([w[0] for w in api.writes].count("switch-latest"), 1)


if __name__ == "__main__":
    unittest.main()
