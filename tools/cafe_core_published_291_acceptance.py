"""Owner-only, read-only coordinates for the exact *already published* Core 28.4→29.1 pilot."""
import json
import os
import subprocess
from cafe_core_routine_pilot import prepare, verify_build_tag
from cafe_routine_releases import GitHub, REPO, safe_release
from cafe_core_independent_pilot import (
    MANAGED_SPLASH_VERSION as VERSION, MANAGED_SPLASH_SOURCE as SOURCE,
    MANAGED_SPLASH_RECEIPT as RECEIPT, MANAGED_SPLASH_BASE_VERSION as PRIOR_VERSION,
    MANAGED_SPLASH_BASE_SOURCE as PRIOR_SOURCE, MANAGED_SPLASH_BASE_PINS as PRIOR_PINS,
    MANAGED_SPLASH_BASE_IDS as PRIOR_IDS, assert_managed_splash_jobs,
)

WORKFLOW = REPO + "/.github/workflows/cafe-core-published-291-acceptance.yml@refs/heads/main"
# Exact numeric identities, current public immutable byte lengths and digests.
# Reuse independently verified build receipt PINs; this is not a new release receipt.
PAIRS = {
    "cafe-github-core-v" + PRIOR_VERSION: (
        PRIOR_IDS["cafe-github-core-v" + PRIOR_VERSION], PRIOR_SOURCE, "runtime-public", {
            "cafe-core-runtime.manifest.json": (960761627, 295),
            "cafe-core-runtime.zip": (960762062, 234665),
            "runtime-proof.jsonl": (960762411, 11804),
        }, PRIOR_PINS["cafe-github-core-v" + PRIOR_VERSION]),
    "cafe-github-core-setup-v" + PRIOR_VERSION: (
        PRIOR_IDS["cafe-github-core-setup-v" + PRIOR_VERSION], PRIOR_SOURCE, "setup-public", {
            "cafe-core-setup.zip": (960764367, 41133),
            "core-setup-proof.jsonl": (960764747, 11769),
        }, PRIOR_PINS["cafe-github-core-setup-v" + PRIOR_VERSION]),
    "cafe-github-core-v" + VERSION: (
        501649329, SOURCE, "next-runtime-public", {
            "cafe-core-runtime.manifest.json": (961685943, 295),
            "cafe-core-runtime.zip": (961686428, 238254),
            "runtime-proof.jsonl": (961686927, 11710),
        }, {"cafe-core-runtime.manifest.json": RECEIPT["manifestSha256"],
            "cafe-core-runtime.zip": RECEIPT["runtimeSha256"],
            "runtime-proof.jsonl": RECEIPT["proofSha256"]}),
    "cafe-github-core-setup-v" + VERSION: (
        501650027, SOURCE, "next-setup-public", {
            "cafe-core-setup.zip": (961689240, 41132),
            "core-setup-proof.jsonl": (961689690, 11534),
        }, {"cafe-core-setup.zip": RECEIPT["setupSha256"],
            "core-setup-proof.jsonl": RECEIPT["setupProofSha256"]}),
}


def require_owner(env):
    if tuple(env.get(k) for k in (
            "GITHUB_ACTIONS", "GITHUB_REPOSITORY", "GITHUB_EVENT_NAME", "GITHUB_REF",
            "GITHUB_WORKFLOW_REF", "GITHUB_ACTOR", "GITHUB_TRIGGERING_ACTOR", "GITHUB_RUN_ATTEMPT",
    )) != ("true", REPO, "workflow_dispatch", "refs/heads/main", WORKFLOW,
           "fabjoncela", "fabjoncela", "1"):
        raise ValueError("Only this exact first-attempt owner-dispatched published Core review is admitted")


def verify_published(api):
    # Keep the existing independently identified build-only artifact and exact
    # prior selection checks; unlike a prepublication pilot, BOTH release pairs
    # must already be published immutable. No generic mode or write operation.
    run_id = str(RECEIPT["runId"])
    info = prepare(api, VERSION, SOURCE, run_id)
    if info != {
        "version": VERSION, "source": SOURCE, "build_run": run_id,
        "prior_version": PRIOR_VERSION, "prior_source": PRIOR_SOURCE,
        "artifact_id": str(RECEIPT["artifactId"]), "artifact_sha": RECEIPT["artifactSha256"],
        "setup_artifact_id": str(RECEIPT["setupArtifactId"]), "setup_artifact_sha": RECEIPT["setupArtifactSha256"],
    }:
        raise ValueError("Exact original Core build or prior identity changed")
    run = api.get("actions/runs/" + run_id)
    if (type(run.get("run_attempt")) is not int or run["run_attempt"] != 1
            or run.get("actor", {}).get("login") != "fabjoncela"
            or run.get("triggering_actor", {}).get("login") != "fabjoncela"):
        raise ValueError("Exact original Core build attempt or owner changed")
    assert_managed_splash_jobs(api.pages("actions/runs/" + run_id + "/jobs", "jobs"))
    batches = []
    for tag, (release_id, source, folder, numeric, digests) in PAIRS.items():
        verify_build_tag(api, tag, source)
        if set(numeric) != set(digests):
            raise ValueError("Unexpected pinned asset inventory")
        expected = {name: (asset_id, nbytes, "sha256:" + digests[name])
                    for name, (asset_id, nbytes) in numeric.items()}
        # Verify both fixed tag and numeric identities, without trusting a
        # dynamic download URL. The Windows stage fetches only these tag paths.
        for endpoint in ("releases/tags/" + tag, "releases/" + str(release_id)):
            release = api.get(endpoint)
            safe_release(release, tag)
            if (type(release.get("id")) is not int or release["id"] != release_id
                    or any(type(a.get("id")) is not int for a in release["assets"])
                    or {a["name"]: (a["id"], a["size"], a["digest"]) for a in release["assets"]} != expected):
                raise ValueError("Exact published Core release or asset identity changed")
        batches.append({"tag": tag, "folder": folder, "assets": [
            {"name": name, "bytes": nbytes, "sha256": digests[name]}
            for name, (_, nbytes) in numeric.items()
        ]})
    return batches


def main():
    require_owner(os.environ)
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if head != os.environ.get("GITHUB_SHA"):
        raise ValueError("Reviewed main checkout differs from dispatch")
    api = GitHub(os.environ.get("GH_TOKEN"), head)
    batches = verify_published(api)
    for source in (PRIOR_SOURCE, SOURCE):
        subprocess.run(["git", "merge-base", "--is-ancestor", source, head], check=True)
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as handle:
        handle.write("batches=" + json.dumps(batches, separators=(",", ":")) + "\n")
    print("Exact immutable Core 28.4 and 29.1 pairs verified for disposable review only")


if __name__ == "__main__":
    main()
