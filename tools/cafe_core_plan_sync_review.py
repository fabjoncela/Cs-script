"""Read-only proposal/validation for automatic Core version-plan synchronization.

This is deliberately not an active router, plan writer, proof issuance or
publisher. The existing reviewed schema-1 plan still must be merged with its
intended release source. Only actual standard-user pilot and protected review
may authorize promotion.
"""
import json
import re
import subprocess

from cafe_core_routine_pilot import prepare, immutable_prior_tag_identity
from cafe_managed_fixture_evidence import verified_managed_fixtures
from cafe_routine_releases import PLAN, SHA, VERSION, exact_run, parse_plan, safe_release, version_key, tagged_dispatch_runs

CORE = "cafe-github-core-v"
SETUP = "cafe-github-core-setup-v"
BUILD = "cafe-managed-github-release.yml"
REQUIRED_STEPS = {
    "fixtures": {"Disposable release and rollback fixtures", "Review only Internet Cafe setup, foreground update and release separation"},
    "candidate": {"Build exact family and version from reviewed source", "Attest exact manifest and runtime ZIP", "Verify genuine GitHub proofs and exercise rejection", "Build the exact setup closure only for the Core tag", "Attest the Core setup archive independently of the runtime", "Verify the setup archive without enrolling or installing", "Retain the independently verified Core setup candidate separately", "Retain only verified review inputs"},
}


def checked_version(value):
    raw = json.dumps({"schema": 1, "family": "Core", "version": value})
    if parse_plan(raw) != ("Core", value):
        raise ValueError("Invalid managed Core version")
    return version_key(value)


def reviewed_prior(api, target):
    """Exact latest complete immutable Core pair, never skip a partial release."""
    target_key = checked_version(target)
    families = {CORE: {}, SETUP: {}}
    for release in api.pages("releases", None):
        name = release.get("tag_name")
        if not isinstance(name, str):
            raise ValueError("Malformed release listing")
        for prefix, rows in families.items():
            if name.startswith(prefix):
                version = name[len(prefix):]
                checked_version(version)
                if version in rows:
                    raise ValueError("Duplicate Core release")
                rows[version] = release
    versions = set(families[CORE]) | set(families[SETUP])
    if not versions:
        raise ValueError("No prior immutable Core pair")
    prior = max(versions, key=version_key)
    if version_key(prior) >= target_key:
        raise ValueError("Intended Core version is stale or already published")
    result = {"version": prior, "source": None, "releases": {}}
    for prefix, rows in families.items():
        if prior not in rows:
            raise ValueError("Latest Core release pair is partial")
        tag = prefix + prior
        release = api.get("releases/tags/" + tag)
        safe_release(release, tag)
        safe_release(rows[prior], tag)
        def exact_release_identity(row):
            if type(row.get("id")) is not int or row["id"] < 1:
                raise ValueError("Prior release identity missing")
            return (row["id"], row["tag_name"], row["published_at"], {a["name"]: (a["digest"],a["size"],a["state"]) for a in row["assets"]})
        if exact_release_identity(release) != exact_release_identity(rows[prior]):
            raise ValueError("Prior release identity or assets changed")
        identity=immutable_prior_tag_identity(api,release,allow_annotation=True)
        source=identity["source"]
        if result["source"] is not None and result["source"] != source:
            raise ValueError("Prior runtime/setup source differs")
        result["source"] = source
        result["releases"][tag] = {"id":release["id"],"tagRef":identity,
            "assets":{a["name"]:{"sha256":a["digest"][7:],"bytes":a["size"]} for a in release["assets"]}}
    return result


def initial_plan_proposal(api, version, reviewed_head):
    """Propose exact schema-1 plan bytes for the same reviewed source PR.

    The caller's explicit managed release intent selects the version; neither
    portable Cafe version nor README/build metadata can choose a family.
    The returned object is not itself an active release plan.
    """
    if not SHA.fullmatch(reviewed_head) or getattr(api, "expected_head", None) != reviewed_head:
        raise ValueError("Exact current reviewed main base required")
    checked_version(version)
    api.assert_plan_current()
    prior = reviewed_prior(api, version)
    for prefix in (CORE, SETUP):
        if api.get("git/ref/tags/" + prefix + version, missing=True) is not None:
            raise ValueError("Target version tag already exists; inspect retained build instead")
    if tagged_dispatch_runs(api, BUILD, CORE + version):
        raise ValueError("Target version has prior tagged dispatch history; inspect retained build instead")
    api.assert_plan_current()
    return {"status": "CorePlanProposalReviewOnly", "schema": 1, "base": reviewed_head,
            "plan": {"schema": 1, "family": "Core", "version": version}, "prior": prior}


def verify_reviewed_plan_source(repo, source, version, head, base):
    """Same first-parent source rule as the ordinary router and pilot."""
    checked_version(version)
    if not SHA.fullmatch(source) or not SHA.fullmatch(head) or not SHA.fullmatch(base) or base == source:
        raise ValueError("Exact plan source/head required")
    def git(*args):
        return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()
    if git("rev-parse", "HEAD") != head:
        raise ValueError("Stale reviewed checkout")
    if base not in git("rev-list", "--first-parent", source).splitlines():
        raise ValueError("Proposed review base is not a first-parent ancestor")
    plan_source = git("log", "--first-parent", "--full-history", "-1", "--format=%H", "--", PLAN)
    if source != plan_source or parse_plan(git("show", f"{source}:{PLAN}")) != ("Core", version) or parse_plan(git("show", f"{head}:{PLAN}")) != ("Core", version):
        raise ValueError("Core build source/version is not the reviewed first-parent plan commit")
    return True


def bound_build_review(api, version, source, build_id, reviewed_head, proposal, verify_plan):
    """Read-only exact candidate/pilot proposal after a reviewed plan build.

    `verify_plan` is the fixed local first-parent verifier supplied by the
    review workflow, not a publisher authorization callback. Build-step and
    archive metadata are checked but never substituted for actual signature
    and byte validation in the genuine pilot.
    """
    checked_version(version)
    if not SHA.fullmatch(source) or not SHA.fullmatch(reviewed_head) or getattr(api, "expected_head", None) != reviewed_head or not re.fullmatch(r"[1-9][0-9]{0,18}", build_id):
        raise ValueError("Exact source/build required")
    if (not isinstance(proposal, dict) or set(proposal) != {"status","schema","base","plan","prior"} or proposal["status"] != "CorePlanProposalReviewOnly" or type(proposal["schema"]) is not int or proposal["schema"] != 1 or not SHA.fullmatch(proposal["base"]) or proposal["base"] == source or parse_plan(json.dumps(proposal["plan"])) != ("Core",version)):
        raise ValueError("Exact pre-build Core plan proposal required")
    base = proposal["base"]
    if verify_plan(source, version, reviewed_head, base) is not True:
        raise ValueError("Reviewed version plan not verified")
    api.assert_plan_current()
    prior = reviewed_prior(api, version)
    if prior != proposal["prior"]:
        raise ValueError("Prior immutable pair changed since the plan proposal")
    if api.get("git/ref/tags/" + SETUP + version, missing=True) is not None:
        raise ValueError("Unexpected Setup tag before protected promotion")
    info = prepare(api,version,source,build_id,allow_prior_annotation=True)
    if info["prior_version"] != prior["version"] or info["prior_source"] != prior["source"]:
        raise ValueError("Pilot prior pair differs from the exact latest immutable pair")
    # The reviewed source has exactly one build of this managed family/tag.
    tag = CORE + version
    runs = tagged_dispatch_runs(api, BUILD, tag)
    if len(runs) != 1 or str(runs[0].get("id")) != build_id or not exact_run(runs[0], source, tag, BUILD):
        raise ValueError("Missing or ambiguous retained Core build")
    run = api.get("actions/runs/" + build_id)
    attempt = run.get("run_attempt")
    if type(attempt) is not int or attempt != 1:
        raise ValueError("Rebuilt/ambiguous Core attempt requires review")
    jobs = api.pages("actions/runs/" + build_id + "/jobs", "jobs")
    if not verified_managed_fixtures(jobs, attempt, True, historical_attempt=True, historical_completed=False):
        raise ValueError("Missing exact successful Core fixture layout")
    for name, expected in (("candidate", REQUIRED_STEPS["candidate"]),):
        matched = [j for j in jobs if j.get("name") == name and j.get("conclusion") == "success"]
        if len(matched) != 1 or matched[0].get("run_attempt") != attempt:
            raise ValueError("Missing exact Core candidate/fixture job")
        steps = matched[0].get("steps")
        if not isinstance(steps, list):
            raise ValueError("Missing exact proof step evidence")
        for step in expected:
            rows = [s for s in steps if s.get("name") == step]
            if len(rows) != 1 or rows[0].get("conclusion") != "success":
                raise ValueError("Exact Core proof/fixture step did not succeed")
    if any(re.search("publish|promote", j.get("name", "")) and j.get("conclusion") != "skipped" for j in jobs):
        raise ValueError("Core candidate run was not build-only")
    # Nothing may have published or changed while inspecting the exact build.
    if reviewed_prior(api, version) != prior:
        raise ValueError("Prior immutable evidence changed during review")
    if prepare(api,version,source,build_id,allow_prior_annotation=True) != info or api.get("git/ref/tags/" + SETUP + version, missing=True) is not None or tagged_dispatch_runs(api, BUILD, tag) != runs:
        raise ValueError("Exact retained build or target Setup tag changed during review")
    if verify_plan(source, version, reviewed_head, base) is not True:
        raise ValueError("Reviewed plan moved during review")
    api.assert_plan_current()
    return {"status": "CorePlanBuildReviewOnlyNeedsIndependentProofAndPilot", "schema": 2,
            "head": reviewed_head, "base": base, "source": source, "version": version, "buildRun": int(build_id),
            "runAttempt": attempt, "prior": prior,
            "artifacts": {"runtime": {"id": int(info["artifact_id"]), "sha256": info["artifact_sha"]},
                          "setup": {"id": int(info["setup_artifact_id"]), "sha256": info["setup_artifact_sha"]}}}
