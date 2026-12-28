"""Opt-in routing only: exact existing build and protected promotion workflows."""
import datetime
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

REPO = "fabjoncela/Cs-script"
PLAN = ".github/cafe-routine-release.json"
ROUTINE_BOTH_INTENT = ".github/cafe-core-routine-both-intent.json"
FAMILIES = {
    "Core": ("core", "cafe-managed-github-release.yml", "publish_home"),
    "Home": ("home", "cafe-managed-github-release.yml", "publish_home"),
    "Controller": ("home", "cafe-managed-github-release.yml", "publish_home"),
    "Starter": ("starter", "cafe-starter-github-release.yml", "publish_starter"),
}
VERSION = re.compile(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\Z")
SHA = re.compile(r"[a-f0-9]{40}\Z")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate JSON key")
        result[key] = value
    return result


def parse_plan(raw):
    plan = json.loads(raw, object_pairs_hook=unique_object)
    if not isinstance(plan, dict) or set(plan) != {"schema", "family", "version"} or type(plan["schema"]) is not int or plan["schema"] != 1:
        raise ValueError("Unexpected routine release plan schema")
    family, version = plan["family"], plan["version"]
    if family == "None" and version == "":
        return family, version
    if family not in (*FAMILIES, "ControlCenter") or not isinstance(version, str) or not VERSION.fullmatch(version):
        raise ValueError("Unexpected routine release family/version")
    datetime.date.fromisoformat(version[:10].replace(".", "-"))
    return family, version


def safe_release(release, tag):
    if release["tag_name"] != tag or release["draft"] is not False or release["prerelease"] is not True or release.get("immutable") is not True or not release.get("published_at"):
        raise ValueError("Existing release is draft, mutable or conflicting")
    if tag.startswith("cafe-github-core-setup-v"):
        expected = {"cafe-core-setup.zip", "core-setup-proof.jsonl"}
    else:
        stem = tag.split("-")[2]
        expected = {f"cafe-{stem}-runtime.manifest.json", f"cafe-{stem}-runtime.zip", "runtime-proof.jsonl"}
    assets = release.get("assets")
    if not isinstance(assets, list) or len(assets) != len(expected) or {a.get("name") for a in assets} != expected or any(
            a.get("state") != "uploaded" or type(a.get("size")) is not int or a["size"] < 1
            or not re.fullmatch(r"sha256:[a-f0-9]{64}", a.get("digest") or "") for a in assets):
        raise ValueError("Existing immutable release has unexpected asset inventory")
    return True


def exact_run(run, source, tag, workflow):
    return (run["head_sha"] == source and run["head_branch"] == tag
            and run["event"] == "workflow_dispatch"
            and not (run.get("display_title") or "").startswith("Center status-only review ")
            and run["path"] in (".github/workflows/" + workflow, ".github/workflows/" + workflow + "@refs/tags/" + tag)
            and run["repository"]["full_name"] == REPO and run["head_repository"]["full_name"] == REPO)


def tagged_dispatch_runs(api, workflow, tag):
    # Query the exact tag, not the expected source: a moved/deleted tag can
    # have historical dispatches at a different commit. Those are a conflict,
    # never absence of a prior build. Do not discard unexpected returned refs.
    return api.pages(f"actions/workflows/{workflow}/runs", "workflow_runs",
                     branch=tag, event="workflow_dispatch")


def version_key(value):
    return tuple(map(int, value.split(".")))


def wait_for_continuation(api, family, version, source, wait_id, is_reviewed,
                          timeout=120, sleep=time.sleep, clock=time.monotonic):
    """Wait only for the exact current plan's trusted continuation source."""
    if family not in FAMILIES or not re.fullmatch(r"[1-9][0-9]{0,18}", wait_id):
        raise ValueError("Invalid routine continuation coordinates")
    stem, workflow, _ = FAMILIES[family]
    tag = f"cafe-github-{stem}-v{version}"
    deadline = clock() + timeout
    while True:
        run = api.get("actions/runs/" + wait_id)
        if (str(run["id"]) != wait_id or run["event"] != "workflow_dispatch"
                or run["repository"]["full_name"] != REPO or run["head_repository"]["full_name"] != REPO):
            raise ValueError("Unexpected continuation workflow identity")
        valid = exact_run(run, source, tag, workflow)
        if not valid and family == "Core" and run["head_branch"] == "main" and SHA.fullmatch(run["head_sha"]) and is_reviewed(run["head_sha"]):
            path = run["path"]
            title = run.get("display_title") or ""
            valid = (
                path in (".github/workflows/cafe-core-routine-pilot.yml", ".github/workflows/cafe-core-routine-pilot.yml@refs/heads/main")
                and re.fullmatch(re.escape(f"Pilot Core {version} {source} ") + r"[1-9][0-9]{0,18}", title)
            ) or (
                path in (".github/workflows/cafe-core-github-promote.yml", ".github/workflows/cafe-core-github-promote.yml@refs/heads/main")
                and title == f"Promote Cafe Core Runtime {version}"
            )
        if not valid:
            raise ValueError("Continuation source is not the current reviewed plan")
        if run["status"] == "completed":
            if run["conclusion"] != "success":
                raise ValueError("Continuation source did not succeed; no automatic progression")
            return True
        if clock() >= deadline:
            return False
        sleep(5)


def route(api, family, version, source, ready, auto_core_publish=False, routine_both=None):
    if family == "None":
        return "NoRoutineReleaseRequested"
    if family == "ControlCenter":
        return "ControlCenterNoReviewedProductionWorkflow"
    if not SHA.fullmatch(source):
        raise ValueError("Invalid reviewed source")
    if routine_both is not None and (family != "Core" or auto_core_publish or ready):
        raise ValueError("Conflicting routine pair or legacy Core policy")
    stem, workflow, build_flag = FAMILIES[family]
    tag = f"cafe-github-{stem}-v{version}"
    setup = f"cafe-github-core-setup-v{version}"
    release_list = api.pages("releases", None)
    by_tag = {}
    prefixes = [f"cafe-github-{stem}-v"]
    if family == "Core":
        prefixes.append("cafe-github-core-setup-v")
    for release in release_list:
        name = release["tag_name"]
        for prefix in prefixes:
            if name.startswith(prefix) and VERSION.fullmatch(name[len(prefix):]):
                other = name[len(prefix):]
                if version_key(other) > version_key(version):
                    raise ValueError("Requested version is older than a release or draft")
                if name in by_tag:
                    raise ValueError("Duplicate release tag")
                by_tag[name] = release
    # Validate every relevant existing release before any write. A partial draft
    # never gets reused or deleted by this router.
    for name in ([tag, setup] if family == "Core" else [tag]):
        if name in by_tag:
            safe_release(by_tag[name], name)

    if routine_both is not None:
        # No fallback into sequential or old-ready-ptr publication after a
        # partial result. The committed owner intent must qualify before any
        # new tag, build, pilot, or protected pair dispatch.
        if (tag in by_tag) != (setup in by_tag):
            raise ValueError("Prior partial routine pair requires inspection")
        if tag not in by_tag:
            routine_both.owner_intent(version,source)
            existing=routine_both.resume_marker(version,source)
            if existing:
                return existing
    ref = api.get("git/ref/tags/" + tag, missing=True)
    if ref is None:
        if by_tag:
            # Existing older versions are fine, but a release for this exact
            # version cannot exist without its source tag.
            if tag in by_tag or setup in by_tag:
                raise ValueError("Release exists without its exact tag")
        if tagged_dispatch_runs(api, workflow, tag):
            raise ValueError("Existing tagged workflow run has no current source tag")
        api.assert_plan_current()
        api.post("git/refs", {"ref": "refs/tags/" + tag, "sha": source})
        ref = api.get("git/ref/tags/" + tag)
    if ref["ref"] != "refs/tags/" + tag or (ref["object"]["type"] != "commit" or ref["object"]["sha"] != source):
        raise ValueError("Existing tag differs from reviewed source or is not a lightweight commit tag")
    if family == "Core" and setup in by_tag:
        if tag not in by_tag:
            raise ValueError("Setup exists before matching runtime")
        sr = api.get("git/ref/tags/" + setup)
        if sr["ref"] != "refs/tags/" + setup or sr["object"]["type"] != "commit" or sr["object"]["sha"] != source:
            raise ValueError("Existing setup tag differs from reviewed source")

    if family == "Controller":
        # The Home candidate contains a separately attested controller artifact;
        # controller-only requests never publish the bundled Home runtime.
        if tag in by_tag:
            raise ValueError("Controller build-only version is already a Home release")
    elif tag in by_tag and (family != "Core" or setup in by_tag):
        return "ExistingImmutableReleaseNotRepublished"

    runs = tagged_dispatch_runs(api, workflow, tag)
    build_runs = [run for run in runs if exact_run(run, source, tag, workflow)]
    if runs and len(build_runs) != len(runs):
        raise ValueError("Conflicting tagged workflow run")
    # Once a tagged build exists, never automatically rebuild it, even on a
    # failed or expired artifact. A reviewed new version or explicit recovery
    # is necessary, preserving the exact original run.
    if not build_runs:
        api.assert_plan_current()
        api.post(f"actions/workflows/{workflow}/dispatches", {"ref": tag, "inputs": {build_flag: "false"}})
        return "BuildOnlyDispatched"
    if len(build_runs) != 1:
        raise ValueError("Ambiguous exact tagged runs")
    run = build_runs[0]
    if run["status"] != "completed":
        return "BuildOnlyPending"
    if run["conclusion"] != "success":
        raise ValueError("Tagged build failed; no automatic retry")
    jobs = api.pages(f"actions/runs/{run['id']}/jobs", "jobs")
    for name in ("fixtures", "candidate"):
        if len([job for job in jobs if job["name"] == name and job["conclusion"] == "success"]) != 1:
            raise ValueError("Required tagged Windows jobs did not pass")
    if any(job["conclusion"] != "skipped" for job in jobs if re.search("publish|promote",job["name"])):
        raise ValueError("Expected build-only run")
    names = {
        "Core": {"cafe-github-runtime-review-not-for-install", "cafe-github-core-setup-not-activated"},
        "Home": {"cafe-github-runtime-review-not-for-install"},
        "Controller": {"cafe-github-home-controller-not-activated"},
        "Starter": {"cafe-github-starter-pilot-inputs"},
    }[family]
    artifacts = api.pages(f"actions/runs/{run['id']}/artifacts", "artifacts")
    for name in names:
        matches = [row for row in artifacts if row["name"] == name]
        if len(matches) != 1 or matches[0]["expired"] is not False or not re.fullmatch(r"sha256:[a-f0-9]{64}", matches[0].get("digest") or ""):
            raise ValueError("Exact retained proof artifact unavailable")
    if family == "Controller":
        return "ControllerBuildOnlyAwaitingLocalPilot"

    # A version bump may build automatically. Promotion still needs a separate
    # exact, owner/pilot-approved ready pointer and the original protected
    # environment's full receipt. The pointer is routing metadata, not approval
    # or proof; the existing publisher enforces the real receipt, exact hashes
    # and immutability before publication.
    pointer = f"{family}|{version}|{source}|{run['id']}"
    core_pilot = None
    if family == "Core" and (routine_both is not None or ready != pointer):
        # Ordinary Core has an independently enrolled previous public release
        # and a repeatable real standard-user hosted pilot, so it can produce
        # its own exact receipt. This does not enroll or touch an owner PC.
        title = f"Pilot Core {version} {source} {run['id']}"
        pilots = [r for r in api.pages("actions/workflows/cafe-core-routine-pilot.yml/runs", "workflow_runs", branch="main", event="workflow_dispatch")
                  if r.get("display_title") == title]
        if not pilots:
            api.assert_plan_current()
            api.post("actions/workflows/cafe-core-routine-pilot.yml/dispatches",
                     {"ref":"main", "inputs":{"version":version,"source":source,"build_run":str(run["id"])}})
            return "RoutineCorePilotDispatched"
        if len(pilots) != 1:
            raise ValueError("Ambiguous routine Core pilot runs")
        pilot = pilots[0]
        if pilot["event"] != "workflow_dispatch" or pilot["repository"]["full_name"] != REPO or pilot["head_repository"]["full_name"] != REPO or pilot["head_branch"] != "main" or pilot["path"] not in (".github/workflows/cafe-core-routine-pilot.yml",".github/workflows/cafe-core-routine-pilot.yml@refs/heads/main"):
            raise ValueError("Unexpected routine Core pilot provenance")
        if pilot["status"] != "completed":
            return "RoutineCorePilotPending"
        if pilot["conclusion"] != "success":
            raise ValueError("Routine Core pilot failed; no publication")
        core_pilot = str(pilot["id"])
        if not re.fullmatch("[1-9][0-9]{0,18}", core_pilot):
            raise ValueError("Invalid retained routine pilot ID")
        if routine_both is not None:
            return routine_both.dispatch(version,source,run["id"],int(core_pilot))
        if not auto_core_publish:
            return "RoutineCorePilotVerifiedAwaitingOwnerPolicy"
    elif ready != pointer:
        return "AwaitingExactProtectedPilotReceipt"
    if family == "Starter":
        # The new protected main-only retained-artifact promoter is mandatory.
        # Never dispatch the legacy tagged publication route.
        promo_workflow, promo_ref, inputs = "cafe-starter-github-promote.yml", "main", {"version": version}
        resolved = api.get("actions/workflows/" + promo_workflow, missing=True)
        if not resolved or resolved.get("path") != ".github/workflows/" + promo_workflow or resolved.get("state") != "active":
            return "StarterProtectedPromoterUnavailable"
        title = f"Promote Cafe Starter {version}"
    elif family == "Home":
        promo_workflow, promo_ref, inputs = "cafe-home-github-promote.yml", "main", {"version": version}
        title = f"Promote Cafe Home {version}"
    else:
        package = "Setup" if tag in by_tag else "Runtime"
        promo_workflow, promo_ref, inputs = "cafe-core-github-promote.yml", "main", {"version": version, "package": package}
        if core_pilot is not None:
            inputs["routine_pilot_run"] = core_pilot
        title = f"Promote Cafe Core {package} {version}"
    already = [r for r in api.pages(f"actions/workflows/{promo_workflow}/runs", "workflow_runs", branch=promo_ref, event="workflow_dispatch")
               if r.get("display_title") == title]
    if already:
        if any(r["status"] != "completed" for r in already):
            return "ProtectedPromotionPending"
        # Never auto retry even on failure or a success without expected release.
        raise ValueError("Prior promotion attempt exists; inspect before retry")
    api.assert_plan_current()
    api.post(f"actions/workflows/{promo_workflow}/dispatches", {"ref": promo_ref, "inputs": inputs})
    return "ProtectedPromotionDispatched"


class RejectRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Unexpected GitHub API redirect")


class GitHub:
    def __init__(self, token, expected_head):
        self.token = token
        self.expected_head = expected_head

    def request(self, endpoint, payload=None, missing=False):
        if not self.token:
            raise ValueError("Workflow credential unavailable")
        url = f"https://api.github.com/repos/{REPO}/{endpoint}"
        data = None if payload is None else json.dumps(payload).encode()
        req = urllib.request.Request(url, data=data, headers={"Authorization": "Bearer " + self.token,
            "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "CafeRoutineReleaseRouter", "Content-Type": "application/json"})
        try:
            with urllib.request.build_opener(RejectRedirect()).open(req, timeout=30) as response:
                body = response.read(8 * 1024 * 1024 + 1)
                if len(body) > 8 * 1024 * 1024:
                    raise ValueError("Oversized GitHub response")
                if payload is not None and response.status not in (201,204):
                    raise ValueError("Unexpected GitHub write status")
                return json.loads(body) if body else None
        except urllib.error.HTTPError as exc:
            if missing and exc.code == 404:
                return None
            raise ValueError(f"GitHub request failed: HTTP {exc.code}") from None

    def get(self, endpoint, missing=False):
        return self.request(endpoint, missing=missing)

    def post(self, endpoint, body):
        return self.request(endpoint, payload=body)

    def pages(self, endpoint, field, **query):
        rows = []
        expected_runs = None
        for page in range(1, 21):
            data = self.get(endpoint + "?" + urllib.parse.urlencode(dict(query, per_page=100, page=page)))
            if field == "workflow_runs":
                count = data.get("total_count")
                if type(count) is not int or count < 0 or (expected_runs is not None and count != expected_runs):
                    raise ValueError("Invalid or changed workflow run inventory count")
                expected_runs = count
            if field is not None and type(data.get("total_count")) is int and data["total_count"] > 1000:
                # GitHub search caps filtered run inventories at 1,000 results.
                # Never interpret a truncated history as absence of a prior run.
                raise ValueError("GitHub inventory exceeds filtered search bound")
            batch = data if field is None else data[field]
            if not isinstance(batch, list) or len(batch) > 100:
                raise ValueError("Invalid bounded GitHub inventory")
            rows.extend(batch)
            if len(batch) < 100:
                if expected_runs is not None and (len(rows) != expected_runs or
                        any(not isinstance(row, dict) or type(row.get("id")) is not int or row["id"] < 1 for row in rows) or
                        len({row["id"] for row in rows}) != expected_runs):
                    raise ValueError("Incomplete or duplicate workflow run inventory")
                return rows
        raise ValueError("GitHub inventory exceeded bounded page count")

    def assert_plan_current(self):
        if self.get("git/ref/heads/main")["object"]["sha"] != self.expected_head:
            raise ValueError("Main moved; retry only against newly reviewed plan")


def main():
    if (os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("GITHUB_REPOSITORY") != REPO
            or os.environ.get("GITHUB_REF") != "refs/heads/main" or
            os.environ.get("GITHUB_WORKFLOW_REF") != REPO + "/.github/workflows/cafe-routine-releases.yml@refs/heads/main"):
        raise ValueError("Only reviewed main routine release workflow may route releases")
    if os.environ.get("CAFE_ROUTINE_RELEASES_ENABLED") != "true":
        print("Routine release routing disabled")
        return
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    source = subprocess.check_output(["git", "log", "--first-parent", "--full-history", "-1", "--format=%H", "--", PLAN], text=True).strip()
    raw = subprocess.check_output(["git", "show", f"{source}:{PLAN}"], text=True)
    with open(PLAN, encoding="utf-8") as handle:
        if parse_plan(raw) != parse_plan(handle.read()):
            raise ValueError("Plan differs from its reviewed first-parent source")
    api = GitHub(os.environ.get("GH_TOKEN"), head)
    api.assert_plan_current()
    family, version = parse_plan(raw)
    wait_id = os.environ.get("CAFE_ROUTINE_WAIT_RUN", "")
    if wait_id:
        if os.environ.get("GITHUB_EVENT_NAME") != "workflow_dispatch":
            raise ValueError("Continuation is restricted to explicit workflow dispatch")
        if not wait_for_continuation(api, family, version, source, wait_id,
                                     lambda sha: subprocess.run(["git","merge-base","--is-ancestor",sha,head],
                                                                check=False).returncode == 0):
            print("ContinuationSourceStillPending; scheduled fallback will recheck")
            return
        api.assert_plan_current()
    bridge=None
    pair_policy=os.environ.get("CAFE_CORE_ROUTINE_BOTH_ENABLED","")
    legacy_policy=os.environ.get("CAFE_CORE_ROUTINE_PROMOTION_ENABLED","")
    ready=os.environ.get("CAFE_ROUTINE_PROMOTION_READY","")
    if family == "Core":
        if pair_policy not in ("","false","true"):
            raise ValueError("Unknown routine pair policy")
        if pair_policy == "true":
            if legacy_policy not in ("","false") or ready or os.environ.get("CAFE_CORE_PAIRED_PROMOTION_ENABLED") != "true":
                raise ValueError("Conflicting or unavailable protected routine pair policy")
            from cafe_core_routine_both_bridge import RoutineBothBridge
            bridge=RoutineBothBridge(api,".",head)
    print(route(api,family,version,source,ready,
                auto_core_publish=legacy_policy=="true",routine_both=bridge))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        # Do not print request URLs, credentials, response bodies or untrusted
        # release metadata. Known ValueError text is fixed by this script.
        print("Routine release router refused the request: " + type(error).__name__, file=sys.stderr)
        if type(error) is ValueError and len(error.args) == 1 and isinstance(error.args[0], str) and error.args[0].startswith(("GitHub request failed: HTTP ", "Existing ", "Prior ", "Tagged ", "Required ", "Ambiguous ", "Requested ", "Expected ", "Exact retained ", "Main moved")):
            print(error.args[0], file=sys.stderr)
        sys.exit(1)
