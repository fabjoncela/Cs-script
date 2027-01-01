"""Read-only recent GitHub release dashboard (Markdown or JSON).

No release mutation, asset download, repository writes, local device reads,
credential discovery, or admission authority. Unknown is deliberate.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from datetime import datetime, timezone
from functools import lru_cache
import json
import os
import re
import subprocess
from typing import Any

import update_component_versions as versions
from cafe_managed_fixture_evidence import verified_managed_fixtures, exact_job
from cafe_runner_hosted_materialize import review as runner_review, RECEIPT as RUNNER_RECEIPT

REPO, URL = versions.REPOSITORY, versions.URL
RECENT = 50
OBSERVATION_ERRORS = (RuntimeError, ValueError, OSError, subprocess.SubprocessError, TypeError, KeyError)
MANAGED = "cafe-managed-github-release.yml"
RUNTIME_STEPS = (
    "Build exact family and version from reviewed source",
    "Attest exact manifest and runtime ZIP",
    "Verify genuine GitHub proofs and exercise rejection",
    "Retain only verified review inputs",
)
SETUP_STEPS = RUNTIME_STEPS + (
    "Build the exact setup closure only for the Core tag",
    "Attest the Core setup archive independently of the runtime",
    "Verify the setup archive without enrolling or installing",
    "Retain the independently verified Core setup candidate separately",
)
CORE_BUILD = versions.BuildPolicy(versions.CORE.component, versions.CORE.prefix, MANAGED,
    "cafe-github-runtime-review-not-for-install", RUNTIME_STEPS, "Disposable release and rollback fixtures")
SETUP_BUILD = versions.BuildPolicy(versions.SETUP.component, versions.CORE.prefix, MANAGED,
    "cafe-github-core-setup-not-activated", SETUP_STEPS, "Disposable release and rollback fixtures")
HOME_BUILD = versions.BuildPolicy(versions.HOME.component, versions.HOME.prefix, MANAGED,
    "cafe-github-runtime-review-not-for-install", RUNTIME_STEPS, "Disposable release and rollback fixtures")

@dataclass(frozen=True)
class Component:
    key: str
    label: str
    release: Any
    build: Any
    promotion: str | None
    environment: str | None
    title: str | None

DATE = r"([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})"
CORE_PROMOTE = "cafe-core-github-promote.yml"
HOME_PROMOTE = "cafe-home-github-promote.yml"
RUNNER_DISPATCH = "web-runner-retained-dispatch.yml"
RUNNER_DISPATCH_TITLE = "Request protected Runner 0.7.18 retained publisher"
RUNNER_DISPATCH_STEP = "Dispatch only exact one-shot protected candidate"
COMPONENTS = (
    Component("core", "Managed Cafe", versions.CORE, CORE_BUILD, CORE_PROMOTE, "cafe-core-production", r"Promote Cafe Core (?:Runtime|Both|RoutineBoth) " + DATE),
    Component("setup", "Core setup", versions.SETUP, SETUP_BUILD, CORE_PROMOTE, "cafe-core-production", r"Promote Cafe Core (?:Setup|Both|RoutineBoth) " + DATE),
    Component("home", "Home / Agent", versions.HOME, HOME_BUILD, HOME_PROMOTE, "cafe-home-production", r"Promote Cafe Home " + DATE),
    Component("controller", "Home Controller", None, versions.CONTROLLER, None, None, None),
    Component("starter", "Home Starter", versions.STARTER, versions.STARTER_BUILD, "cafe-starter-github-promote.yml", "cafe-starter-production", r"Promote Cafe Starter " + DATE),
    Component("center", "Control Center", versions.CENTER, versions.CENTER_BUILD, None, None, None),
    Component("runner", "Web Runner", versions.WEB, None, "web-runner-retained-publish.yml", "cafe-web-runner-production", r"Runner (0\.7\.18) retained receipt " + RUNNER_RECEIPT),
)

class ReadOnlyGitHub:
    """Use existing gh authorization. All requests are fixed-repo bounded GETs."""
    def __init__(self, executable="gh"):
        self.executable = executable

    @lru_cache(maxsize=128)
    def get(self, path):
        if not isinstance(path, str) or not re.fullmatch(r"[A-Za-z0-9_./?=&-]{1,220}", path) or ".." in path.replace("...", ""):
            raise ValueError("Invalid observation endpoint")
        env = dict(os.environ, GH_PROMPT_DISABLED="1", GIT_TERMINAL_PROMPT="0")
        result = subprocess.run([self.executable, "api", "--hostname", "github.com", "--method", "GET", f"repos/{REPO}/{path}"],
                                capture_output=True, encoding="utf-8", timeout=20, env=env)
        if result.returncode:
            if path.startswith(("git/ref/tags/", "git/tags/")) and "(HTTP 404)" in result.stderr:
                return None
            raise RuntimeError("GitHub metadata unavailable")
        return json.loads(result.stdout)


def unknown(reason="No exact evidence in observation scope"):
    return {"state": "Unknown", "reason": reason}


def fixed_time(value):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", value):
        return None
    try:
        datetime.fromisoformat(value.replace("Z", "+00:00"))
        return value
    except ValueError:
        return None


def observed_run(run, workflow, branch):
    path = ".github/workflows/" + workflow
    ref = "refs/heads/main" if branch == "main" else "refs/tags/" + branch
    return (run.get("event") == "workflow_dispatch" and run.get("head_branch") == branch
            and run.get("path") in (path, path + "@" + ref)
            and versions.positive_int(run.get("id")) and versions.positive_int(run.get("run_attempt"))
            and isinstance(run.get("head_sha"), str) and versions.SHA.fullmatch(run["head_sha"]) is not None
            and isinstance(run.get("repository"), dict) and isinstance(run.get("head_repository"), dict)
            and run["repository"].get("full_name") == REPO and run["head_repository"].get("full_name") == REPO
            and versions.positive_int(run["repository"].get("id"))
            and run["head_repository"].get("id") == run["repository"]["id"])


def run_projection(run, version, state):
    return {"version": version, "state": state, "run_id": run["id"], "attempt": run["run_attempt"],
            "source": run["head_sha"], "updated_at": fixed_time(run.get("updated_at")),
            "run_conclusion": run.get("conclusion") if run.get("conclusion") in ("success", "failure", "cancelled", "skipped", "timed_out", "action_required") else None,
            "url": f"{URL}/actions/runs/{run['id']}"}


def current_run_state(run):
    if run.get("status") != "completed":
        return {"queued": "Queued", "in_progress": "InProgress", "waiting": "Waiting", "pending": "Pending",
                "requested": "Queued"}.get(run.get("status"), "Unknown")
    return {"success": "RunSucceededUnverified", "failure": "Failed", "cancelled": "Cancelled",
            "skipped": "Skipped", "timed_out": "Failed", "action_required": "NeedsInspection"}.get(run.get("conclusion"), "Unknown")


def recent_runs(api, workflow):
    try:
        raw = api.get(f"actions/workflows/{workflow}/runs?event=workflow_dispatch&per_page={RECENT}&page=1")
        values = raw.get("workflow_runs") if isinstance(raw, dict) else None
        if not isinstance(values, list) or len(values) > RECENT or any(not isinstance(row, dict) for row in values):
            return None
        return values
    except OBSERVATION_ERRORS:
        return None


def published(api, releases, policy):
    if policy is None:
        return unknown("No matching public release policy for this component")
    if releases is None:
        return unknown("Release inventory unavailable")
    row = versions.release_row(releases, policy)
    if row is None:
        return unknown("No matching complete published release observed")
    tag = policy.prefix + row.version
    matched = [r for r in releases if r.get("tag_name") == tag]
    if len(matched) != 1:
        return unknown("Ambiguous release metadata")
    release = matched[0]
    if not versions.positive_int(release.get("id")) or fixed_time(release.get("published_at")) is None:
        return unknown("Release identity unavailable")
    try:
        source = versions.tag_commit(api, tag)
    except OBSERVATION_ERRORS:
        source = None
    if source is None:
        return unknown("Exact tag source unavailable")
    return {"version": row.version, "state": "PublishedImmutableMetadata" if release.get("immutable") is True else "PublishedMetadata",
            "release_id": release["id"], "source": source, "published_at": release["published_at"], "url": row.url}


def candidate(api, component, runs):
    policy = component.build
    if runs is None:
        return unknown("Build workflow inventory unavailable")
    exact = []
    for run in runs:
        tag = run.get("head_branch")
        key = versions.version_key(tag, policy.prefix)
        if key and observed_run(run, policy.workflow, tag) and not str(run.get("display_title", "")).startswith("Center status-only review "):
            exact.append((key, run["id"], run))
    if not exact:
        return unknown()
    _, _, run = max(exact, key=lambda item: (item[0], item[1]))
    tag = run["head_branch"]
    out = run_projection(run, tag[len(policy.prefix):], current_run_state(run))
    if run.get("status") != "completed":
        if component.key == "controller":
            out["state"] = "HomeBuildPendingControllerUnknown"
        return out
    try:
        jobs = versions.paginate(api, f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs", "jobs")
        candidate_jobs = [j for j in jobs if j.get("name") == "candidate"]
        if len(candidate_jobs) != 1:
            out["state"] = "UnknownCandidateJob"
            return out
        if candidate_jobs[0].get("conclusion") == "skipped":
            out["state"] = "CandidateSkipped"
            return out
        if out["state"] != "RunSucceededUnverified":
            return out
        if not exact_job(jobs, "candidate", run["run_attempt"], steps=policy.required_steps):
            steps = candidate_jobs[0].get("steps")
            if component.key == "controller" and isinstance(steps, list) and all(
                sum(1 for step in steps if isinstance(step, dict) and step.get("name") == name and step.get("conclusion") == "skipped") == 1
                for name in policy.required_steps):
                out["state"] = "ControllerNotBuiltInAttempt"
            else:
                out["state"] = "CandidateStepsNotVerified"
            return out
        if policy.workflow == MANAGED:
            if not verified_managed_fixtures(jobs, run["run_attempt"], component.key in ("core", "setup")):
                out["state"] = "FixtureEvidenceNotVerified"
                return out
        elif not versions.successful_job(jobs, "fixtures", (policy.fixture_step,)):
            return out
        if policy.preflight_step and not versions.successful_job(jobs, "preflight", (policy.preflight_step,)):
            return out
        if versions.tag_commit(api, tag) != run["head_sha"]:
            out["state"] = "TagSourceMismatch"
            return out
        compare = api.get(f"compare/{run['head_sha']}...main")
        if (not isinstance(compare, dict) or compare.get("status") not in ("ahead", "identical") or
                type(compare.get("behind_by")) is not int or compare["behind_by"] != 0 or
                not isinstance(compare.get("merge_base_commit"), dict) or compare["merge_base_commit"].get("sha") != run["head_sha"]):
            out["state"] = "ReviewLineageNotVerified"
            return out
        artifacts = versions.paginate(api, f"actions/runs/{run['id']}/artifacts", "artifacts")
        artifact = versions.verified_artifact(artifacts, run, policy)
        if artifact is not None:
            out.update(state="VerifiedBuildMetadataExpired" if artifact["expired"] else "VerifiedBuildMetadata",
                       artifact_id=artifact["id"], artifact_sha256=artifact["digest"], artifact_bytes=artifact["size_in_bytes"],
                       artifact_expires_at=fixed_time(artifact.get("expires_at")))
        else:
            out["state"] = "ArtifactEvidenceNotVerified"
    except OBSERVATION_ERRORS:
        out["state"] = "UnknownCandidateEvidence"
    return out


def runner_candidate(api):
    try:
        row = api.get(f"actions/runs/{runner_review.RUN}")
        jobs = api.get(f"actions/runs/{runner_review.RUN}/attempts/1/jobs")
        artifact = api.get(f"actions/artifacts/{runner_review.ARTIFACT}")
        if (isinstance(artifact, dict) and artifact.get("id") == runner_review.ARTIFACT and
                artifact.get("digest") == "sha256:" + runner_review.ARCHIVE_SHA and artifact.get("expired") is True and
                row.get("id") == runner_review.RUN and row.get("head_sha") == runner_review.SOURCE):
            return run_projection(row, "0.7.18", "RetainedArtifactExpired")
        runner_review.verify_provider(row, jobs, artifact)
        out = run_projection(row, "0.7.18", "VerifiedBuildMetadata")
        out.update(artifact_id=artifact["id"], artifact_sha256=artifact["digest"], artifact_bytes=artifact["size_in_bytes"],
                   artifact_expires_at=fixed_time(artifact.get("expires_at")))
        return out
    except (runner_review.Refused, RuntimeError, ValueError, OSError, subprocess.SubprocessError, KeyError, TypeError):
        return unknown("Exact retained Runner 0.7.18 evidence unavailable, expired, or changed")


def promotion(api, component, runs):
    if not component.promotion or not component.title:
        return unknown("No active exact promotion observation route for this component")
    if runs is None:
        return unknown("Promotion workflow inventory unavailable")
    exact = []
    for run in runs:
        title = run.get("display_title")
        match = re.fullmatch(component.title, title) if isinstance(title, str) else None
        if not match or not observed_run(run, component.promotion, "main"):
            continue
        version = match.group(1)
        if not versions.version_key("v" + version, "v", component.key == "runner"):
            continue
        exact.append((run["id"], version, run))
    if not exact:
        return unknown("No matching promotion in recent dispatch scope")
    _, version, run = max(exact, key=lambda item: item[0])
    out = run_projection(run, version, current_run_state(run))
    out["workflow_source"] = out.pop("source")
    # A green workflow can still have a skipped protected publisher. Check
    # the exact component-specific protected job; publication remains separate.
    job_name = "publish" if component.key == "runner" else "promote"
    if component.key in ("core", "setup"):
        package = run["display_title"].split(" ")[3]
        job_name = {"Both": "publish-pair", "RoutineBoth": "publish-routine-pair"}.get(package, "promote")
    job = None
    if out["state"] == "RunSucceededUnverified" or run.get("status") in ("waiting", "pending", "in_progress", "queued"):
        try:
            jobs = versions.paginate(api, f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs", "jobs")
            selected = [row for row in jobs if row.get("name") == job_name]
            if len(selected) == 1 and type(selected[0].get("run_attempt")) is int and selected[0]["run_attempt"] == run["run_attempt"]:
                job = selected[0]
        except OBSERVATION_ERRORS:
            pass
    if out["state"] == "RunSucceededUnverified":
        if job is not None and job.get("status") == "completed":
            if job.get("conclusion") == "success":
                out["state"] = "PromotionRunSucceeded"
            elif job.get("conclusion") == "skipped":
                out["state"] = "PromotionJobSkipped"
            else:
                out["state"] = "PromotionJobNotVerified"
        else:
            out["state"] = "UnknownPromotionJobEvidence"
    if run.get("status") in ("waiting", "pending", "in_progress", "queued"):
        try:
            pending = api.get(f"actions/runs/{run['id']}/pending_deployments")
            if isinstance(pending, list) and len(pending) == 1 and isinstance(pending[0], dict):
                environment = pending[0].get("environment")
                reviewers = pending[0].get("reviewers")
                owner_review = isinstance(reviewers, list) and any(
                    isinstance(r, dict) and r.get("type") == "User" and isinstance(r.get("reviewer"), dict)
                    and r["reviewer"].get("login") == "fabjoncela" and r["reviewer"].get("id") == 99296979 for r in reviewers)
                if isinstance(environment, dict) and environment.get("name") == component.environment and owner_review and job is not None and job.get("status") in ("waiting", "pending", "queued"):
                    out.update(state="AwaitingProtectedReview", review_url=out["url"])
            # Never derive approval from current_user_can_approve or expose reviewers.
        except OBSERVATION_ERRORS:
            if out["state"] == "Waiting":
                out["state"] = "WaitingReviewUnverified"
    return out


def runner_dispatcher(api, runs):
    """Separate owner dispatch evidence; never infer child admission or cause."""
    if runs is None:
        return unknown("Runner dispatcher inventory unavailable")
    def owner(row):
        return isinstance(row, dict) and row.get("login") == "fabjoncela" and row.get("id") == 99296979
    exact = [r for r in runs if observed_run(r, RUNNER_DISPATCH, "main")
             and r.get("display_title") == RUNNER_DISPATCH_TITLE and r["run_attempt"] == 1
             and owner(r.get("actor")) and owner(r.get("triggering_actor"))]
    if not exact:
        return unknown("No exact recent owner dispatcher observed")
    run = max(exact, key=lambda row: row["id"])
    state = current_run_state(run)
    out = run_projection(run, "0.7.18", "Dispatcher" + state)
    out["workflow_source"] = out.pop("source")
    if state not in ("Failed", "RunSucceededUnverified"):
        return out
    try:
        jobs = versions.paginate(api, f"actions/runs/{run['id']}/attempts/1/jobs", "jobs")
        selected = [j for j in jobs if j.get("name") == "dispatch"]
        if len(selected) != 1 or type(selected[0].get("run_attempt")) is not int or selected[0]["run_attempt"] != 1:
            return out
        job = selected[0]
        steps = job.get("steps")
        if job.get("status") != "completed" or not isinstance(steps, list):
            return out
        step = [x for x in steps if isinstance(x, dict) and x.get("name") == RUNNER_DISPATCH_STEP]
        if len(step) == 1 and step[0].get("status") == "completed":
            if state == "Failed" and job.get("conclusion") == "failure" and step[0].get("conclusion") == "failure":
                out["state"] = "DispatcherStepFailed"
            elif state == "RunSucceededUnverified" and job.get("conclusion") == "success" and step[0].get("conclusion") == "success":
                out["state"] = "DispatcherSucceeded"
    except OBSERVATION_ERRORS:
        pass
    return out


def previous_independent_build(api, component, runs, current):
    # A runtime-only Home dispatch may omit the Controller, and an independent
    # Center attempt may fail or remain pending. Keep newest attempts honest
    # while retaining separately verified build metadata for the same family.
    if component.key not in ("controller", "center"):
        return unknown("No independent build history policy for this component")
    if current.get("state") in ("VerifiedBuildMetadata", "VerifiedBuildMetadataExpired"):
        return current
    if runs is None:
        return unknown("Independent build workflow inventory unavailable")
    exact = [(versions.version_key(r.get("head_branch"), component.build.prefix), r) for r in runs]
    exact = [(key, r) for key, r in exact if key and observed_run(r, component.build.workflow, r["head_branch"])
             and r.get("status") == "completed" and r.get("conclusion") == "success"
             and not str(r.get("display_title", "")).startswith("Center status-only review ")]
    for _, run in sorted(exact, key=lambda pair: (pair[0], pair[1]["id"]), reverse=True)[:8]:
        if current.get("run_id") == run["id"]:
            continue
        result = candidate(api, component, [run])
        if result.get("state") in ("VerifiedBuildMetadata", "VerifiedBuildMetadataExpired"):
            return result
    return unknown("No previous verified independent build in bounded recent observations")

def collect(api, now=None):
    workflows = sorted({c.build.workflow for c in COMPONENTS if c.build} | {c.promotion for c in COMPONENTS if c.promotion} | {RUNNER_DISPATCH})
    with ThreadPoolExecutor(max_workers=5) as pool:
        runs_f = {w: pool.submit(recent_runs, api, w) for w in workflows}
        releases_f = pool.submit(versions.paginate, api, "releases")
        runs = {w: f.result() for w, f in runs_f.items()}
        try:
            releases = releases_f.result()
        except OBSERVATION_ERRORS:
            releases = None
        def row(c):
            # Public metadata cannot prove a private or current installed version.
            observed = runner_candidate(api) if c.key == "runner" else candidate(api, c, runs[c.build.workflow])
            result = {"component": c.key, "label": c.label, "candidate": observed,
                      "promotion": promotion(api, c, runs.get(c.promotion)),
                      "published": published(api, releases, c.release),
                      "installed": unknown("GitHub has no fresh independently verified paired-PC observation")}
            if c.key == "runner":
                result["dispatcher"] = runner_dispatcher(api, runs[RUNNER_DISPATCH])
            if c.key in ("controller", "center"):
                result["last_verified_build"] = previous_independent_build(api, c, runs[c.build.workflow], observed)
            return result
        rows = list(pool.map(row, COMPONENTS))
    now = now or datetime.now(timezone.utc)
    return {"schema": 1, "repository": REPO, "checked_at": now.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "scope": f"Latest version among up to {RECENT} recent tagged build dispatches per workflow; latest matching promotion dispatch; exact retained Runner 0.7.18 and separate owner dispatch; full bounded published metadata inventory. Metadata only, no device/install/proof-byte acceptance.",
            "components": rows}


def markdown(report):
    def field(item):
        title = (item.get("version", "") + " " + re.sub(r"(?<=[a-z])(?=[A-Z])", " ", item["state"])).strip()
        if item["state"] == "CandidateSkipped" and item.get("run_conclusion") == "failure":
            title += " (run failed)"
        if item.get("url"):
            title = f"[{title}]({item['url']})"
        if item.get("review_url"):
            title += f" ([Review protected job]({item['review_url']}))"
        return title
    lines = ["# Cafe release status", "", "Checked: " + report["checked_at"] + " UTC", "", report["scope"], "",
             "| Component | Candidate | Promotion | Published | Installed |", "| --- | --- | --- | --- | --- |"]
    for row in report["components"]:
        values = [field(row[key]) for key in ("candidate", "promotion", "published", "installed")]
        dispatch = row.get("dispatcher")
        if dispatch and dispatch.get("run_id"):
            values[1] += "; request: " + field(dispatch)
        prior = row.get("last_verified_build")
        if prior and prior.get("run_id") != row["candidate"].get("run_id"):
            values[0] += "; last verified: " + field(prior)
        lines.append("| " + " | ".join([row["label"]] + values) + " |")
    lines += ["", "Candidate and promotion versions can differ. A green workflow with a skipped candidate is not a build. Published metadata is not cryptographic readback or installed-PC acceptance. Never copy private device evidence into this public report."]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--format", choices=("markdown", "json"), default="markdown")
    parser.add_argument("--gh", default="gh", help="Existing authorized trusted GitHub CLI")
    args = parser.parse_args()
    report = collect(ReadOnlyGitHub(args.gh))
    print(json.dumps(report, indent=2, ensure_ascii=True) if args.format == "json" else markdown(report))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
