"""Fixed Runner 0.7.18 retained candidate evidence; no publisher/authority.

Only the exact original reviewed artifact is admitted. An existing authorized
GitHub CLI can retrieve its numeric ZIP (GET only) and verify all three proof
subjects. Outputs are review evidence, never a protected owner approval.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path
import stat
import subprocess
import tempfile
import urllib.request
import zipfile

REPO = "fabjoncela/Cs-script"
OWNER = "fabjoncela"
OWNER_ID = 99296979
SOURCE = "2df77962b8e6b7b1b349ca9014953e39a7f3c773"
WORKFLOW = ".github/workflows/web-runner-build-only-review.yml"
RUN = 52159625225
JOB = 161289273223
ARTIFACT = 17996340348
ARTIFACT_NAME = "cafe-web-runner-0.7.18-review-not-for-install"
ARCHIVE_BYTES = 35932
ARCHIVE_SHA = "b5a4d858806f2ffd38298bd1dfec5ff53d68b097eca84b65eb530670bc160a56"
# Independently verified local trust inputs, not credentials or release authority.
GH_SHA = "0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab"
ROOT_SHA = "5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940"
EXE = "CafeLauncherWebRunner.exe"
SHA_LIST = EXE + ".sha256"
MANIFEST = "CafeLauncherWebRunner.release.json"
PROOF = "runner-proof.jsonl"
PINS = {
    EXE: (74240, "3d20915a60553d23e3f6256d09ed367d3f69c4d7c420c19db3ea78020db6cdd7"),
    SHA_LIST: (91, "245ba79e875db54d6e4ed170dd1ecb0432629c60279bf530a25f87afb18bf373"),
    MANIFEST: (109, "fe2fea59d60ed53b389ae814a6a5570b9ee213a9e62a1b97adfbdc55fc2681c6"),
    PROOF: (11610, "9d1354fd200f5232403dd4c654761d72333b3c82ff707e306425d2452b73fa0a"),
}
API = "https://api.github.com/repos/" + REPO + "/"
HEADERS = {"Accept": "application/vnd.github+json", "User-Agent": "CafeRunnerRetainedReview",
           "X-GitHub-Api-Version": "2022-11-28"}
STEPS = (
    "Require exact reviewed source and closed candidate version",
    "Native isolated Runner source fixtures",
    "Actual retained baseline update on a disposable hosted Windows account",
    "Build exact candidate and closed release metadata without publishing",
    "Attest exact candidate binary and release metadata",
    "Verify all exact proof subjects and close review artifact inventory",
    "Run actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9",
)


class Refused(Exception):
    """Closed diagnostic: no response body, secret or untrusted path."""


def require(ok, stage):
    if not ok:
        raise Refused(stage)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def matches(row, fields):
    return type(row) is dict and all(k in row and type(row[k]) is type(v) and row[k] == v
                                     for k, v in fields.items())


def unique_json(data):
    def pairs(rows):
        out = {}
        folded = set()
        for key, value in rows:
            require(key.casefold() not in folded, "duplicate-json-key")
            folded.add(key.casefold())
            out[key] = value
        return out
    try:
        return json.loads(data.decode("utf-8"), object_pairs_hook=pairs,
                          parse_constant=lambda _: (_ for _ in ()).throw(Refused("invalid-json")))
    except (ValueError, UnicodeError, RecursionError):
        raise Refused("invalid-json") from None


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise Refused("provider-redirect")


def get(path):
    try:
        opener = urllib.request.build_opener(NoRedirect())
        with opener.open(urllib.request.Request(API + path, headers=HEADERS, method="GET"),
                         timeout=20) as resp:
            require(resp.status == 200, "provider-status")
            raw = resp.read(2 * 1024 * 1024 + 1)
            require(len(raw) <= 2 * 1024 * 1024, "provider-size")
            return unique_json(raw)
    except (OSError, ValueError):
        raise Refused("provider-read") from None


def verify_provider(run, jobs, artifact):
    require(matches(run, {"id": RUN, "head_sha": SOURCE, "head_branch": "main",
                          "event": "workflow_dispatch", "run_attempt": 1,
                          "status": "completed", "conclusion": "success", "path": WORKFLOW}),
            "build-run")
    for key in ("actor", "triggering_actor"):
        require(matches(run.get(key), {"login": OWNER, "id": OWNER_ID}), "build-actor")
    for key in ("repository", "head_repository"):
        require(matches(run.get(key), {"full_name": REPO}), "build-repository")
    require(matches(jobs, {"total_count": 1}) and type(jobs.get("jobs")) is list
            and len(jobs["jobs"]) == 1, "build-job-inventory")
    job = jobs["jobs"][0]
    require(matches(job, {"id": JOB, "run_id": RUN, "name": "candidate",
                          "head_sha": SOURCE, "status": "completed", "conclusion": "success"}),
            "build-job")
    require(type(job.get("steps")) is list, "build-steps")
    for name in STEPS:
        rows = [s for s in job["steps"] if type(s) is dict and s.get("name") == name]
        require(len(rows) == 1 and matches(rows[0], {"status": "completed", "conclusion": "success"}),
                "build-step")
    require(matches(artifact, {"id": ARTIFACT, "name": ARTIFACT_NAME, "size_in_bytes": ARCHIVE_BYTES,
                               "digest": "sha256:" + ARCHIVE_SHA, "expired": False})
            and matches(artifact.get("workflow_run"), {"id": RUN, "head_sha": SOURCE}),
            "retained-artifact")


def archive_bytes(raw):
    require(type(raw) is bytes and len(raw) == ARCHIVE_BYTES and sha(raw) == ARCHIVE_SHA, "archive-pin")
    files = {}
    try:
        with zipfile.ZipFile(io.BytesIO(raw)) as z:
            rows = z.infolist()
            require(len(rows) == len(PINS) and {r.filename for r in rows} == set(PINS), "archive-inventory")
            for r in rows:
                expected_size, expected_sha = PINS[r.filename]
                require(r.orig_filename == r.filename and not r.is_dir() and
                        ((r.external_attr >> 16) & 0o170000) in (0, stat.S_IFREG) and
                        not r.external_attr & 0x400 and not r.flag_bits & 1 and
                        r.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED) and
                        r.file_size == expected_size, "archive-entry")
                data = z.read(r)
                require(len(data) == expected_size and sha(data) == expected_sha, "file-pin")
                files[r.filename] = data
    except (OSError, ValueError, RuntimeError, zipfile.BadZipFile, NotImplementedError):
        raise Refused("archive-unreadable") from None
    require(files[SHA_LIST] == (PINS[EXE][1] + "  " + EXE).encode("ascii") and
            matches(unique_json(files[MANIFEST]), {"version": "0.7.18", "sha256": PINS[EXE][1],
                                                   "size": PINS[EXE][0]}) and
            set(unique_json(files[MANIFEST])) == {"version", "sha256", "size"}, "manifest")
    return files


def proof_args(gh, root, path, proof):
    return [str(gh), "attestation", "verify", str(path), "--bundle", str(proof),
            "--repo", REPO, "--signer-workflow", REPO + "/" + WORKFLOW,
            "--signer-digest", SOURCE, "--source-ref", "refs/heads/main", "--source-digest", SOURCE,
            "--cert-oidc-issuer", "https://token.actions.githubusercontent.com",
            "--predicate-type", "https://slsa.dev/provenance/v1", "--deny-self-hosted-runners",
            "--hostname", "github.com", "--custom-trusted-root", str(root)]


def receipt_bytes():
    return json.dumps({"schema": 1, "version": "0.7.18", "source": SOURCE, "buildRunId": RUN,
                       "artifactId": ARTIFACT, "artifactSha256": ARCHIVE_SHA,
                       "artifactBytes": ARCHIVE_BYTES,
                       "files": {name: {"size": size, "sha256": sha256}
                                 for name, (size, sha256) in PINS.items()}},
                      separators=(",", ":"), ensure_ascii=True).encode("ascii")


def verify_trust(gh, root):
    require(gh.is_absolute() and gh.is_file() and root.is_absolute() and root.is_file()
            and gh.stat().st_size == 42445624 and root.stat().st_size == 39441
            and sha(gh.read_bytes()) == GH_SHA and sha(root.read_bytes()) == ROOT_SHA, "verifier-pin")


def run_review(gh, root, archive=None):
    verify_trust(gh, root)
    verify_provider(get(f"actions/runs/{RUN}"), get(f"actions/runs/{RUN}/jobs?filter=all&per_page=100"),
                    get(f"actions/artifacts/{ARTIFACT}"))
    # gh handles the authorized temporary artifact download redirect; its
    # authentication is supplied by the existing authorized CLI, never read here.
    with tempfile.TemporaryDirectory(prefix="CafeRunner018ReadOnlyReview-") as temp:
        directory = Path(temp)
        if archive is None:
            with (directory / "numeric.zip").open("xb") as out:
                result = subprocess.run([str(gh), "api", "--hostname", "github.com", "--method", "GET",
                                         f"repos/{REPO}/actions/artifacts/{ARTIFACT}/zip"],
                                        stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.DEVNULL,
                                        timeout=60, check=False)
            require(result.returncode == 0, "numeric-download")
            archive = directory / "numeric.zip"
        with archive.open("rb") as stream:
            files = archive_bytes(stream.read(ARCHIVE_BYTES + 1))
        for name, data in files.items():
            with (directory / name).open("xb") as out:
                out.write(data)
        for name in (EXE, SHA_LIST, MANIFEST):
            verify_trust(gh, root)
            result = subprocess.run(proof_args(gh, root, directory / name, directory / PROOF),
                                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                    stderr=subprocess.DEVNULL, timeout=60, check=False)
            require(result.returncode == 0, "cryptographic-proof")
            verify_trust(gh, root)
            # Re-read exact bytes after each proof: review scratch only, not a
            # held publisher/ACL admission or approval substitute.
            for file, data in files.items():
                require((directory / file).read_bytes() == data, "proof-input-changed")
    return {"status": "ReadOnlyCandidateVerified", "authority": "None",
            "reviewReceiptSha256": sha(receipt_bytes()), "reviewReceipt": unique_json(receipt_bytes())}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gh", type=Path, required=True, help="independently trusted exact absolute GitHub CLI")
    parser.add_argument("--trusted-root", type=Path, required=True, help="independently trusted exact absolute root")
    parser.add_argument("--archive", type=Path, help="existing retained exact ZIP; otherwise numeric GET")
    args = parser.parse_args()
    try:
        print(json.dumps(run_review(args.gh, args.trusted_root, args.archive), separators=(",", ":")))
    except (Refused, OSError, subprocess.SubprocessError) as exc:
        print(json.dumps({"status": "Refused", "authority": "None",
                          "stage": str(exc) if type(exc) is Refused else "readback-or-verifier"}))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
