"""One-off exact .24.6 companion promotion; deliberately no generic version input."""
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import zipfile

REPO = "fabjoncela/Cs-script"
SOURCE = "ad7327355cc9477966617d6fa0c154fe4a3ab6bd"
BUILD = 51675387056
SMOKE = 51784643086
SMOKE_SOURCE = "1beddf55cb7d133a71d5d09877cfc84867ecebae"
BUILD_WORKFLOW = ".github/workflows/cafe-core-repair-handoff-review.yml"
SMOKE_WORKFLOW = ".github/workflows/cafe-core-repair-handoff-smoke.yml"
APPROVAL = f"publish-core-24.6-repair-and-restore:{SOURCE}:{BUILD}:{SMOKE}"
LATEST = "cafelauncher-web-runner-v0.7.15"
PROOF = "repair-companion-proof.jsonl"
# Restore first. A partial promotion cannot expose Upgrade without Restore.
OPS = (
    ("Restore", 17805175335, "e8cc79c2691e2c16da777735d4f686f5b4f39d0678d87625ecc961f1840aa157",
     "4c459cb36d9e97a4ac1c35211eb9c677296504f16723d0bea987714585268bca", "d3fae06754ee58292f885678d14e547e6ea4923a35c8bc65f9e5660774773df5"),
    ("Upgrade", 17805020660, "596c15919024575c3b23a72af58f8eed56ea1e64367090b5c17ed1f86a18bc9e",
     "644e821e943cc3d02c260f2a1f57a593f62d71a9b6e9f943f607193e2027735e", "4204f59ba85db4fba6daf9a30b0fa273715c3be50f5359107b2da3bbf5737713"),
)
BASELINE_TAGS = tuple(f"cafe-github-core{kind}-v2026.12.24.{version}"
                      for version in (5, 6, 8) for kind in ("", "-setup")) + (LATEST,)


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def gh(*args):
    return subprocess.check_output(["gh", *args])


def api(endpoint, *args):
    return json.loads(gh("api", "--hostname", "github.com", f"repos/{REPO}/{endpoint}", *args))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check_context():
    expected = {"GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": "workflow_dispatch",
                "GITHUB_REPOSITORY": REPO, "GITHUB_REF": "refs/heads/main",
                "GITHUB_WORKFLOW_REF": f"{REPO}/.github/workflows/cafe-core-repair6-promote.yml@refs/heads/main",
                "CAFE_CORE_REPAIR6_APPROVED": APPROVAL}
    require(all(os.environ.get(k) == v for k, v in expected.items()) and os.environ.get("GH_TOKEN"),
            "Explicit protected exact-pair approval required")
    for sha in (SOURCE, SMOKE_SOURCE):
        subprocess.check_call(["git", "merge-base", "--is-ancestor", sha, "HEAD"])


def check_run(run_id, source, workflow):
    r = api(f"actions/runs/{run_id}")
    require(r["id"] == run_id and r["run_attempt"] == 1 and r["head_sha"] == source
            and r["head_branch"] == "main" and r["event"] == "workflow_dispatch"
            and r["status"] == "completed" and r["conclusion"] == "success"
            and r["repository"]["full_name"] == r["head_repository"]["full_name"] == REPO
            and r["path"] in (workflow, workflow+"@refs/heads/main"), "Exact hosted run mismatch")
    return api(f"actions/runs/{run_id}/attempts/1/jobs")["jobs"]


def successful_step(jobs, job, step):
    matched = [j for j in jobs if j["name"] == job]
    require(len(matched) == 1 and matched[0]["conclusion"] == "success"
            and matched[0]["run_attempt"] == 1 and sum(s["name"] == step and s["conclusion"] == "success"
                for s in matched[0]["steps"]) == 1, "Missing exact successful hosted step")


def names(op):
    action = "Repair" if op == "Upgrade" else "Restore"
    return (f"cafe-github-core-entry-{action.lower()}-v2026.12.24.6-to-2026.12.24.8",
            f"{action}-Managed-Cafe-2026.12.24.6-to-2026.12.24.8.cmd")


def check_policy():
    age = time.time() - int(os.environ["CAFE_REPO_IMMUTABILITY_CHECK_AT"])
    require(0 <= age <= 600, "Repository immutability check expired")
    require(api("releases/latest")["tag_name"] == LATEST, "Latest changed; re-review")


def release_snapshot():
    result = {}
    for tag in BASELINE_TAGS:
        r = api("releases/tags/"+tag)
        require(r["tag_name"] == tag and not r["draft"] and r["published_at"], "Baseline not public")
        if tag != LATEST:
            require(r["immutable"] is True and r["prerelease"] is True, "Core baseline not locked prerelease")
        result[tag] = (r["id"], r["target_commitish"], r["immutable"], r["prerelease"],
                       sorted((a["id"], a["name"], a["digest"], a["size"]) for a in r["assets"]),
                       api("git/ref/tags/"+tag)["object"])
    return result


def verify_proof(subject, proof):
    gh("attestation", "verify", str(subject), "--bundle", str(proof), "--repo", REPO,
       "--signer-workflow", f"{REPO}/{BUILD_WORKFLOW}", "--signer-digest", SOURCE,
       "--source-ref", "refs/heads/main", "--source-digest", SOURCE,
       "--cert-oidc-issuer", "https://token.actions.githubusercontent.com",
       "--predicate-type", "https://slsa.dev/provenance/v1", "--deny-self-hosted-runners", "--hostname", "github.com")


def extract_exact(raw, files, out):
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        entries = archive.infolist()
        require(len(entries) == len(files) and set(e.filename for e in entries) == set(files),
                "Archive inventory mismatch")
        for e in entries:
            require(not e.is_dir() and not (e.external_attr >> 16 & 0o170000 == 0o120000)
                    and 0 < e.file_size <= (4*1024**2 if e.filename == PROOF else 128*1024), "Invalid archive file")
            data = archive.read(e)
            require(digest(data) == files[e.filename], "Exact artifact file digest mismatch")
            (out/e.filename).write_bytes(data)


def acquire(op, artifact_id, archive_sha, cmd_sha, proof_sha, root, listed):
    tag, cmd = names(op)
    expected_name = f"cafe-core-repair-2026.12.24.6-{op}-not-for-install"
    a = api(f"actions/artifacts/{artifact_id}")
    matched = [x for x in listed if x["name"] == expected_name]
    require(len(matched) == 1 and matched[0]["id"] == artifact_id and matched[0]["digest"] == a["digest"]
            and a["id"] == artifact_id and a["name"] == expected_name and a["expired"] is False
            and a["digest"] == "sha256:"+archive_sha and 0 < a["size_in_bytes"] <= 256*1024
            and a["workflow_run"]["id"] == BUILD and a["workflow_run"]["head_sha"] == SOURCE,
            "Exact retained artifact mismatch")
    raw = gh("api", "--hostname", "github.com", f"repos/{REPO}/actions/artifacts/{artifact_id}/zip")
    require(len(raw) == a["size_in_bytes"] and digest(raw) == archive_sha, "Archive digest mismatch")
    out = root/op
    out.mkdir()
    files = {cmd: cmd_sha, PROOF: proof_sha}
    extract_exact(raw, files, out)
    verify_proof(out/cmd, out/PROOF)
    return tag, cmd, files, out


def check_release(r, tag, files, out, public):
    require(r["tag_name"] == tag and r["target_commitish"] == SOURCE and r["prerelease"] is True
            and r["draft"] is not public and (not public or r["immutable"] is True and r["published_at"]),
            "Release identity mismatch")
    assets = r["assets"]
    require(len(assets) == len(files) and set(a["name"] for a in assets) == set(files), "Release inventory mismatch")
    for a in assets:
        n = a["name"]
        require(a["state"] == "uploaded" and a["digest"] == "sha256:"+files[n]
                and a["size"] == (out/n).stat().st_size, "Release asset metadata mismatch")
    target = api("git/ref/tags/"+tag)
    require(target["ref"] == "refs/tags/"+tag and target["object"]["type"] == "commit"
            and target["object"]["sha"] == SOURCE, "Wrong direct companion tag")


def redownload(tag, cmd, files, root, public):
    root.mkdir()
    if public:
        for n in files:
            subprocess.check_call(["curl", "--disable", "--fail", "--silent", "--show-error", "--location",
                "--max-redirs", "3", "--proto", "=https", "--proto-redir", "=https", "--max-time", "60",
                "--max-filesize", str(4*1024**2), "--output", str(root/n),
                f"https://github.com/{REPO}/releases/download/{tag}/{n}"])
    else:
        gh("release", "download", tag, "--repo", REPO, "--dir", str(root))
    require(set(p.name for p in root.iterdir()) == set(files), "Downloaded release inventory mismatch")
    for n, sha in files.items():
        require(digest((root/n).read_bytes()) == sha, "Downloaded release digest mismatch")
    verify_proof(root/cmd, root/PROOF)


def main():
    check_context()
    check_policy()
    baseline = release_snapshot()
    build_jobs = check_run(BUILD, SOURCE, BUILD_WORKFLOW)
    smoke_jobs = check_run(SMOKE, SMOKE_SOURCE, SMOKE_WORKFLOW)
    successful_step(smoke_jobs, "prepare", "Validate exact hosted build and retained artifact identities")
    successful_step(smoke_jobs, "smoke", "Real disposable standard-user repair No Yes and Restore")
    for op, *_ in OPS:
        successful_step(build_jobs, f"handoff (2026.12.24.6, {op})", "Verify exact handoff proof (no installation)")
    receipt = gh("run", "view", str(SMOKE), "--repo", REPO, "--attempt", "1", "--log")
    require(b"PASS: exact repair No, Yes and Restore preserved the selected Core runtime and existing shortcut." in receipt,
            "Exact final genuine smoke receipt absent")
    listed = api(f"actions/runs/{BUILD}/artifacts?per_page=100")["artifacts"]
    require(len(listed) == 4, "Unexpected reviewed build inventory")
    with tempfile.TemporaryDirectory(prefix="CafeRepair6Promotion-") as directory:
        root = Path(directory)
        ready = [acquire(*op, root, listed) for op in OPS]
        # Abort rather than update or reuse any pre-existing public/draft release/tag.
        releases = json.loads(gh("api", "--hostname", "github.com", "--paginate", "--slurp", f"repos/{REPO}/releases?per_page=100"))
        tags = json.loads(gh("api", "--hostname", "github.com", "--paginate", "--slurp", f"repos/{REPO}/tags?per_page=100"))
        for tag, *_ in ready:
            require(not any(r["tag_name"] == tag for page in releases for r in page)
                    and not any(r["name"] == tag for page in tags for r in page), "Companion already exists; re-review")
        drafts = []
        for tag, cmd, files, out in ready:
            check_policy()
            require(release_snapshot() == baseline, "Baseline release changed")
            api("git/refs", "--method", "POST", "-f", "ref=refs/tags/"+tag, "-f", "sha="+SOURCE)
            gh("release", "create", tag, "--repo", REPO, "--verify-tag", "--target", SOURCE,
               "--title", tag, "--draft", "--prerelease", "--latest=false",
               "--notes", f"Attended regular Managed Cafe .24.6 entry only. Retains selected runtime, settings and shortcut. "
                          f"Not for Home, Web Runner or .24.5. Exact independent owner approval still required before execution. "
                          f"Build {BUILD}; successful hosted receipt https://github.com/{REPO}/actions/runs/{SMOKE}.")
            gh("release", "upload", tag, str(out/cmd), str(out/PROOF), "--repo", REPO)
            rows = json.loads(gh("api", "--hostname", "github.com", "--paginate", "--slurp", f"repos/{REPO}/releases?per_page=100"))
            matching = [r for page in rows for r in page if r["tag_name"] == tag]
            require(len(matching) == 1, "Draft identity not unique")
            r = api(f"releases/{matching[0]['id']}")
            check_release(r, tag, files, out, False)
            redownload(tag, cmd, files, root/(tag+"-draft"), False)
            drafts.append((r["id"], tag, cmd, files, out))
        for release_id, tag, cmd, files, out in drafts:
            check_policy()
            require(release_snapshot() == baseline, "Baseline release changed")
            r = api(f"releases/{release_id}")
            check_release(r, tag, files, out, False)
            api(f"releases/{release_id}", "--method", "PATCH", "-F", "draft=false", "-F", "prerelease=true", "-f", "make_latest=false")
            r = api("releases/tags/"+tag)
            require(r["id"] == release_id, "Published ID mismatch")
            check_release(r, tag, files, out, True)
            redownload(tag, cmd, files, root/(tag+"-public"), True)
            check_policy()
            require(release_snapshot() == baseline, "Baseline release changed")
            print(f"Verified public immutable non-Latest companion: {tag}")


if __name__ == "__main__":
    main()
