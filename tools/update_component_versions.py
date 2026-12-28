"""Refresh a README-only inventory from fixed-repository GitHub metadata.

This reports published release metadata and successful verified *build* jobs;
it never downloads or executes release assets, installs anything, or claims
which version is running on a particular PC.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from cafe_managed_fixture_evidence import verified_managed_fixtures

REPOSITORY = "fabjoncela/Cs-script"
URL = "https://github.com/" + REPOSITORY
BEGIN = "<!-- BEGIN GENERATED COMPONENT VERSIONS -->"
END = "<!-- END GENERATED COMPONENT VERSIONS -->"
SHA = re.compile(r"[0-9a-f]{40}")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")


class GitHub:
    """Use the runner's trusted GitHub CLI, with its normal authentication."""

    def __init__(self, executable: str = "gh") -> None:
        self.executable = executable

    def get(self, path: str) -> Any:
        # All endpoint paths originate in this module and validated tag/ID
        # values. The repository and host never come from a workflow payload.
        result = subprocess.run(
            [self.executable, "api", "--hostname", "github.com", "--method", "GET",
             f"repos/{REPOSITORY}/{path}"],
            capture_output=True, encoding="utf-8", check=False,
        )
        if result.returncode:
            # A historical build tag can be deleted. A missing tag is not
            # evidence of a genuine current tagged build; other API failures
            # must stop the refresh instead of erasing known metadata.
            if path.startswith(("git/ref/tags/", "git/tags/")) and "(HTTP 404)" in result.stderr:
                return None
            raise RuntimeError(f"GitHub metadata request failed: {path} (exit {result.returncode})")
        return json.loads(result.stdout)


def paginate(api: Any, path: str, key: str | None = None) -> list[dict]:
    """Read the entire bounded API result or fail without rewriting README."""
    items = []
    for page in range(1, 11):
        sep = "&" if "?" in path else "?"
        raw = api.get(f"{path}{sep}per_page=100&page={page}")
        if key is not None and not isinstance(raw, dict):
            raise ValueError(f"Unexpected paginated metadata: {path}")
        values = raw.get(key) if key is not None else raw
        if not isinstance(values, list) or any(not isinstance(x, dict) for x in values):
            raise ValueError(f"Unexpected list metadata: {path}")
        items.extend(values)
        # GitHub's filtered workflow-runs endpoint caps results at 1,000.
        # Do not silently truncate a growing project.
        if key is not None and isinstance(raw, dict) and raw.get("total_count", 0) > 1000:
            raise ValueError(f"Metadata pagination exceeds the safe bound: {path}")
        if len(values) < 100:
            return items
    raise ValueError(f"Metadata pagination exceeded the safe bound: {path}")


def version_key(tag: Any, prefix: str, web: bool = False) -> tuple[int, ...] | None:
    if not isinstance(tag, str) or not tag.startswith(prefix):
        return None
    version = tag[len(prefix):]
    if web:
        if not re.fullmatch(r"(?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2}", version):
            return None
    else:
        if not re.fullmatch(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}", version):
            return None
        try:
            dt.date(*map(int, version.split(".")[:3]))
        except ValueError:
            return None
    return tuple(map(int, version.split(".")))


def positive_int(value: Any) -> bool:
    return type(value) is int and value > 0


def digest_ok(value: Any) -> bool:
    return isinstance(value, str) and DIGEST.fullmatch(value) is not None


@dataclass(frozen=True)
class ReleasePolicy:
    component: str
    prefix: str
    assets: frozenset[str]
    immutable: bool = True
    web: bool = False
    prerelease_only: bool = False


CORE = ReleasePolicy("Managed Cafe runtime (regular PCs)", "cafe-github-core-v",
                     frozenset({"cafe-core-runtime.manifest.json", "cafe-core-runtime.zip", "runtime-proof.jsonl"}))
SETUP = ReleasePolicy("Core first-time setup", "cafe-github-core-setup-v",
                      frozenset({"cafe-core-setup.zip", "core-setup-proof.jsonl"}))
HOME = ReleasePolicy("Managed Home runtime / Home Agent", "cafe-github-home-v",
                     frozenset({"cafe-home-runtime.manifest.json", "cafe-home-runtime.zip", "runtime-proof.jsonl"}))
STARTER = ReleasePolicy("Home Starter", "cafe-github-starter-v",
                        frozenset({"cafe-starter-runtime.manifest.json", "cafe-starter-runtime.zip", "runtime-proof.jsonl"}))
CENTER = ReleasePolicy("Cafe Control Center", "cafe-github-control-center-v",
                       frozenset({"CafeControlCenter.ps1", "control-center-proof.jsonl"}),
                       prerelease_only=True)
WEB = ReleasePolicy("Web Runner", "cafelauncher-web-runner-v",
                    frozenset({"CafeLauncherWebRunner.exe", "CafeLauncherWebRunner.exe.sha256",
                               "CafeLauncherWebRunner.release.json"}), immutable=False, web=True)


@dataclass(frozen=True)
class Row:
    component: str
    version: str
    status: str
    url: str = ""


def release_row(releases: list[dict], policy: ReleasePolicy) -> Row | None:
    candidates = []
    for release in releases:
        tag = release.get("tag_name")
        key = version_key(tag, policy.prefix, policy.web)
        if key is None or release.get("draft") is not False or not release.get("published_at"):
            continue
        if policy.immutable and release.get("immutable") is not True:
            continue
        if policy.web and release.get("prerelease") is not False:
            continue
        if policy.prerelease_only and release.get("prerelease") is not True:
            continue
        assets = release.get("assets")
        if not isinstance(assets, list) or len(assets) != len(policy.assets):
            continue
        if not all(isinstance(a, dict) and isinstance(a.get("name"), str)
                   and a.get("state") == "uploaded" and positive_int(a.get("size"))
                   and digest_ok(a.get("digest")) for a in assets):
            continue
        if {a["name"] for a in assets} != policy.assets:
            continue
        candidates.append((key, tag))
    if not candidates:
        return None
    _, tag = max(candidates)
    status = "Published immutable release" if policy.immutable else "Published release"
    return Row(policy.component, tag[len(policy.prefix):], status, f"{URL}/releases/tag/{tag}")


@dataclass(frozen=True)
class BuildPolicy:
    component: str
    prefix: str
    workflow: str
    artifact: str
    required_steps: tuple[str, ...]
    fixture_step: str
    preflight_step: str = ""
    run_scoped_artifact: bool = False


CONTROLLER = BuildPolicy(
    "Managed Home controller", HOME.prefix, "cafe-managed-github-release.yml",
    "cafe-github-home-controller-not-activated",
    ("Build the native Home controller from the same source",
     "Attest the exact Home controller separately from the runtime",
     "Verify controller build proof",
     "Retain independently verified Home controller for pilot review"),
    "Disposable release and rollback fixtures",
)
STARTER_BUILD = BuildPolicy(
    STARTER.component, STARTER.prefix, "cafe-starter-github-release.yml",
    "cafe-github-starter-pilot-inputs",
    ("Produce the exact native Starter payload from reviewed main",
     "Verify genuine proof and modified package rejection"),
    "Run Windows Starter policy fixtures",
)

CENTER_BUILD = BuildPolicy(
    CENTER.component, CENTER.prefix, "cafe-control-center-github-release-review.yml",
    "cafe-control-center-independent-review-not-installed",
    ("Build exact independent companion from reviewed tag",
     "Attest the exact independent Control Center subject",
     "Verify fixed independent family proof",
     "Retain exact build-only independent companion proof"),
    "Test independent proof and disposable selection review",
    preflight_step="Validate approved tag and committed companion",
    run_scoped_artifact=True,
)


def valid_run(run: dict, policy: BuildPolicy) -> bool:
    repo = run.get("repository")
    head_repo = run.get("head_repository")
    return (
        version_key(run.get("head_branch"), policy.prefix) is not None
        and run.get("event") == "workflow_dispatch"
        and run.get("status") == "completed"
        and run.get("conclusion") == "success"
        and run.get("path") == ".github/workflows/" + policy.workflow
        and isinstance(run.get("head_sha"), str)
        and SHA.fullmatch(run["head_sha"]) is not None
        and positive_int(run.get("id")) and positive_int(run.get("run_attempt"))
        and isinstance(repo, dict) and repo.get("full_name") == REPOSITORY
        and positive_int(repo.get("id"))
        and isinstance(head_repo, dict) and head_repo.get("full_name") == REPOSITORY
        and head_repo.get("id") == repo.get("id")
    )


def tag_commit(api: Any, tag: str) -> str | None:
    # Validated tag grammar disallows slash, query strings and shell syntax.
    ref = api.get(f"git/ref/tags/{tag}")
    if not isinstance(ref, dict) or ref.get("ref") != "refs/tags/" + tag:
        return None
    obj = ref.get("object")
    for _ in range(5):
        if not isinstance(obj, dict) or not isinstance(obj.get("sha"), str) or not SHA.fullmatch(obj["sha"]):
            return None
        if obj.get("type") == "commit":
            return obj["sha"]
        if obj.get("type") != "tag":
            return None
        annotated = api.get(f"git/tags/{obj['sha']}")
        if not isinstance(annotated, dict) or annotated.get("sha") != obj["sha"]:
            return None
        obj = annotated.get("object")
    return None


def successful_job(jobs: list[dict], name: str, required_steps: tuple[str, ...]) -> bool:
    matches = [j for j in jobs if j.get("name") == name]
    if len(matches) != 1 or matches[0].get("conclusion") != "success" or matches[0].get("status") != "completed":
        return False
    steps = matches[0].get("steps")
    if not isinstance(steps, list) or any(not isinstance(s, dict) for s in steps):
        return False
    return all(sum(1 for s in steps if s.get("name") == step and s.get("conclusion") == "success") == 1
               and sum(1 for s in steps if s.get("name") == step) == 1 for step in required_steps)


def verified_artifact(artifacts: list[dict], run: dict, policy: BuildPolicy) -> dict | None:
    name = f"{policy.artifact}-{run['id']}" if policy.run_scoped_artifact else policy.artifact
    matches = [a for a in artifacts if a.get("name") == name]
    if len(matches) != 1:
        return None
    artifact = matches[0]
    binding = artifact.get("workflow_run")
    if (
        not isinstance(binding, dict)
        or binding.get("id") != run["id"]
        or binding.get("head_sha") != run["head_sha"]
        or binding.get("head_branch") != run["head_branch"]
        or binding.get("repository_id") != run["repository"]["id"]
        or binding.get("head_repository_id") != run["head_repository"]["id"]
        or not positive_int(artifact.get("id"))
        or not positive_int(artifact.get("size_in_bytes"))
        or not digest_ok(artifact.get("digest"))
        or type(artifact.get("expired")) is not bool
    ):
        return None
    return artifact


def build_row(api: Any, policy: BuildPolicy) -> Row | None:
    runs = paginate(api, f"actions/workflows/{policy.workflow}/runs?event=workflow_dispatch&status=success",
                    "workflow_runs")
    candidates = sorted(
        (r for r in runs if valid_run(r, policy)),
        key=lambda r: (version_key(r["head_branch"], policy.prefix), r["id"]),
        reverse=True,
    )
    for run in candidates:
        tag = run["head_branch"]
        sha = run["head_sha"]
        if tag_commit(api, tag) != sha:
            continue
        compare = api.get(f"compare/{sha}...main")
        if not isinstance(compare, dict) or compare.get("status") not in ("ahead", "identical") or type(compare.get("behind_by")) is not int or compare["behind_by"] != 0:
            continue
        jobs = paginate(api, f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs", "jobs")
        if policy.workflow == "cafe-managed-github-release.yml":
            if not verified_managed_fixtures(jobs, run["run_attempt"], False):
                continue
        elif not successful_job(jobs, "fixtures", (policy.fixture_step,)):
            continue
        if policy.preflight_step and not successful_job(jobs, "preflight", (policy.preflight_step,)):
            continue
        if not successful_job(jobs, "candidate", policy.required_steps):
            continue
        artifacts = paginate(api, f"actions/runs/{run['id']}/artifacts", "artifacts")
        artifact = verified_artifact(artifacts, run, policy)
        if artifact is None:
            continue
        state = "Verified build-only; artifact expired" if artifact["expired"] else "Verified build-only"
        return Row(policy.component, tag[len(policy.prefix):], state, f"{URL}/actions/runs/{run['id']}")
    return None


def collect_rows(api: Any) -> list[Row]:
    releases = paginate(api, "releases")
    rows = [
        release_row(releases, p) or Row(p.component, "—", "No matching complete published release")
        for p in (CORE, SETUP, HOME)
    ]
    rows.append(build_row(api, CONTROLLER) or Row(CONTROLLER.component, "—", "No verified artifact-backed build found"))
    starter = release_row(releases, STARTER)
    rows.append(starter or build_row(api, STARTER_BUILD) or Row(STARTER.component, "—", "No verified release or artifact-backed build found"))
    center = release_row(releases, CENTER)
    rows.append(center or build_row(api, CENTER_BUILD) or Row(CENTER.component, "—", "No verified release or artifact-backed build found"))
    rows.append(release_row(releases, WEB) or Row(WEB.component, "—", "No matching complete published release"))
    return rows


def replace_block(readme: str, rows: list[Row]) -> str:
    if readme.count(BEGIN) != 1 or readme.count(END) != 1:
        raise ValueError("README must contain exactly one component versions block")
    match = re.search(r"(?ms)^" + re.escape(BEGIN) + r"\r?\n.*?^" + re.escape(END) + r"(?=\r?$)", readme)
    if match is None:
        raise ValueError("README component versions block has invalid boundaries")
    newline = "\r\n" if "\r\n" in readme else "\n"
    lines = [
        BEGIN,
        "| Component | Latest version | Distribution status |",
        "| --- | --- | --- |",
    ]
    for row in rows:
        version = f"[{row.version}]({row.url})" if row.url else row.version
        lines.append(f"| {row.component} | {version} | {row.status} |")
    lines.extend([
        "",
        "Published rows report GitHub's release and asset metadata, not a fresh installation check. "
        "Build-only rows link successful tagged workflows that verified their artifact proof; they do not mean "
        "the component was published, installed, or activated. Versions are independent per component.",
        END,
    ])
    return readme[:match.start()] + newline.join(lines) + readme[match.end():]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gh", default="gh", help="Trusted GitHub CLI executable")
    parser.add_argument("--check", action="store_true", help="Read metadata and fail if README is stale; never write")
    options = parser.parse_args()
    path = Path(__file__).resolve().parent.parent / "README.md"
    original = path.read_bytes().decode("utf-8")
    rows = collect_rows(GitHub(options.gh))
    updated = replace_block(original, rows)
    if updated == original:
        print("README component versions are current.")
        return 0
    if options.check:
        print("README component versions are stale.")
        return 1
    path.write_bytes(updated.encode("utf-8"))
    for row in rows:
        print(f"{row.component}: {row.version} — {row.status}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())