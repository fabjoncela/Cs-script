"""Disarmed RoutineBoth admission prototype: no workflow, dispatch or publication."""
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import stat
import zipfile

from cafe_core_plan_sync_review import CORE, SETUP, bound_build_review, verify_reviewed_plan_source
from cafe_core_release_intent_prepare import ReadOnlyReview, _git, _text
from cafe_routine_releases import PLAN, REPO, SHA

# Reuse the exact existing closed pair-row validator. Never alter its owner-only
# manual invocation or exported policy; only its pure freeze function is used.
_spec = importlib.util.spec_from_file_location("routine_both_existing_freeze",
    Path(__file__).resolve().parent.parent / "launcher" / "managed" / "Read-CorePairedApproval.py")
_freeze = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_freeze)

PILOT = "cafe-core-routine-pilot.yml"
PROMOTER = "cafe-core-github-promote.yml"
PILOT_JOBS = {"prepare", "standard-user (Setup)", "standard-user (Update)",
              "standard-user (Rollback)", "receipt"}


def _positive(value):
    return type(value) is int and 0 < value < 2**63


def _owner_plan(api, repo, version, source, head, proposal, pr_number):
    """Owner-merged exact same-repository source and current plan, not actor text."""
    if not _positive(pr_number):
        raise ValueError("Exact owner plan PR required")
    row = api.get(f"pulls/{pr_number}")
    if (row.get("number") != pr_number or row.get("state") != "closed" or row.get("merged") is not True
            or row.get("merged_by", {}).get("login") != "fabjoncela"
            or row.get("merge_commit_sha") != source
            or row["base"]["ref"] != "main" or row["base"]["repo"]["full_name"] != REPO
            or row["head"]["repo"]["full_name"] != REPO
            or not SHA.fullmatch(row["head"]["sha"])):
        raise ValueError("Plan source is not the exact owner-merged source PR")
    parents = _text(repo, "rev-list", "--parents", "-1", source).split()
    if parents != [source, proposal["base"], row["head"]["sha"]]:
        raise ValueError("Plan changed outside the exact reviewed parent/source")
    if _git(repo, "show", f'{row["head"]["sha"]}:{PLAN}') != _git(repo, "show", f"{source}:{PLAN}"):
        raise ValueError("Merged plan bytes differ from exact reviewed PR head")
    if not verify_reviewed_plan_source(repo, source, version, head, proposal["base"]):
        raise ValueError("Current first-parent plan not verified")
    return row["head"]["sha"]


def _reject_unresolved(api, version):
    """An untagged or incomplete draft must not silently become an older prior."""
    for row in api.pages("releases", None):
        tag = row.get("tag_name")
        if not isinstance(tag, str) or type(row.get("draft")) is not bool:
            raise ValueError("Malformed release inventory")
        if tag in (CORE + version, SETUP + version):
            raise ValueError("Candidate release already exists")
        if row["draft"] and (tag.startswith((CORE, SETUP, "untagged-"))
                or str(row.get("name", "")).startswith("Cafe Internet Cafe core ")
                or not tag):
            raise ValueError("Unresolved or unidentified draft; inspect before another pair")


def _exact_pilot(api, repo, version, source, head, build_run, pilot_id, current_promotion_run):
    title = f"Pilot Core {version} {source} {build_run}"
    if not _positive(pilot_id):
        raise ValueError("Exact positive pilot ID required")
    rows = [r for r in api.pages(f"actions/workflows/{PILOT}/runs", "workflow_runs",
                                branch="main", event="workflow_dispatch")
            if r.get("display_title") == title]
    if len(rows) != 1 or rows[0].get("id") != pilot_id:
        raise ValueError("Missing, duplicate or mismatched routine pilot")
    run = api.get(f"actions/runs/{pilot_id}")
    def valid(r):
        return (type(r.get("id")) is int and r["id"] == pilot_id
            and r.get("display_title") == title and r.get("event") == "workflow_dispatch"
            and r.get("head_branch") == "main" and r.get("status") == "completed"
            and r.get("conclusion") == "success" and type(r.get("run_attempt")) is int
            and r["run_attempt"] == 1 and r.get("head_repository", {}).get("full_name") == REPO
            and r.get("repository", {}).get("full_name") == REPO
            and r.get("path") in (".github/workflows/"+PILOT, ".github/workflows/"+PILOT+"@refs/heads/main")
            and r.get("actor", {}).get("login") == "github-actions[bot]"
            and r.get("triggering_actor", {}).get("login") == "github-actions[bot]"
            and isinstance(r.get("head_sha"), str) and SHA.fullmatch(r["head_sha"]))
    if not valid(run) or not valid(rows[0]) or run["head_sha"] != rows[0]["head_sha"]:
        raise ValueError("Unexpected routine pilot provenance or attempt")
    ancestry = _text(repo, "rev-list", "--first-parent", "--max-count=1000", head).splitlines()
    if run["head_sha"] not in ancestry or source not in ancestry[ancestry.index(run["head_sha"]):]:
        raise ValueError("Routine pilot and candidate must be current first-parent main history")
    jobs = api.pages(f"actions/runs/{pilot_id}/attempts/1/jobs", "jobs")
    for name in PILOT_JOBS:
        matched = [j for j in jobs if j.get("name") == name]
        if len(matched) != 1 or matched[0].get("conclusion") != "success" or matched[0].get("run_attempt") != 1:
            raise ValueError("Actual routine Setup, Update, Rollback and receipt not confirmed")
    artifacts = api.pages(f"actions/runs/{pilot_id}/artifacts", "artifacts")
    matched = [a for a in artifacts if a.get("name") == "routine-core-pilot-receipt"]
    if len(matched) != 1 or not _positive(matched[0].get("id")):
        raise ValueError("Unique routine receipt archive required")
    artifact = api.get("actions/artifacts/" + str(matched[0]["id"]))
    def identity(a):
        if (not _positive(a.get("id")) or a.get("name") != "routine-core-pilot-receipt"
                or a.get("expired") is not False or type(a.get("size_in_bytes")) is not int
                or not 0 < a["size_in_bytes"] <= 16384
                or not isinstance(a.get("digest"), str)
                or not a["digest"].startswith("sha256:") or not _freeze.HEX.fullmatch(a["digest"][7:])
                or a.get("workflow_run", {}).get("id") != pilot_id
                or a.get("workflow_run", {}).get("head_sha") != run["head_sha"]):
            raise ValueError("Routine receipt archive identity differs")
        return a["id"], a["size_in_bytes"], a["digest"][7:]
    observed = identity(artifact)
    if observed != identity(matched[0]):
        raise ValueError("Routine receipt archive changed")
    # Any prior promotion of this exact version, even an unsuccessful manual
    # attempt, requires independent inspection. This prototype never retries.
    titles = {f"Promote Cafe Core {package} {version}" for package in ("Runtime","Setup","Both","RoutineBoth")}
    promotions = [r for r in api.pages(f"actions/workflows/{PROMOTER}/runs", "workflow_runs",
                 branch="main", event="workflow_dispatch") if r.get("display_title") in titles]
    if current_promotion_run is None:
        if promotions:
            raise ValueError("Previous promotion exists; inspect without replay")
    else:
        # A protected workflow's read-only admission and subsequent re-read
        # must exclude ONLY its own exact in-progress first attempt; never a
        # prior failed attempt, manual promotion or competing routine run.
        if len(promotions) != 1 or not _positive(current_promotion_run):
            raise ValueError("Expected one exact current routine pair promotion")
        marker = promotions[0]
        actual = api.get(f"actions/runs/{current_promotion_run}")
        def current(r):
            return (r.get("id") == current_promotion_run and r.get("display_title") == f"Promote Cafe Core RoutineBoth {version}"
                and r.get("head_branch") == "main" and r.get("event") == "workflow_dispatch"
                and r.get("status") in ("queued", "in_progress", "waiting", "pending", "requested")
                and r.get("conclusion") is None and r.get("run_attempt") == 1
                and r.get("repository", {}).get("full_name") == REPO
                and r.get("head_repository", {}).get("full_name") == REPO
                and r.get("actor", {}).get("login") == "github-actions[bot]"
                and r.get("triggering_actor", {}).get("login") == "github-actions[bot]"
                and r.get("path") in (".github/workflows/"+PROMOTER, ".github/workflows/"+PROMOTER+"@refs/heads/main")
                and r.get("head_sha") == head)
        if not current(marker) or not current(actual):
            raise ValueError("Previous or competing promotion exists; inspect without replay")
    return run["head_sha"], observed


def _receipt_row(blob, observed, version, bound):
    aid, size, digest = observed
    if type(blob) is not bytes or len(blob) != size or hashlib.sha256(blob).hexdigest() != digest:
        raise ValueError("Exact retained receipt bytes differ")
    try:
        with zipfile.ZipFile(io.BytesIO(blob)) as archive:
            entries = archive.infolist()
            if len(entries) != 1:
                raise ValueError("Unexpected receipt archive inventory")
            item = entries[0]
            mode = stat.S_IFMT(item.external_attr >> 16)
            if (item.filename != "routine-core-receipt.json" or item.is_dir() or mode not in (0, stat.S_IFREG)
                    or item.flag_bits & 1 or not 0 < item.file_size <= 4096):
                raise ValueError("Unexpected receipt archive member")
            raw = archive.read(item).decode("utf-8")
        # The pilot emits exactly one standalone JSON object, not a fragment
        # that could become multiple rows only after wrapping. Let freeze also
        # check original member names (including duplicate/case-folded keys).
        if type(json.loads(raw)) is not dict:
            raise ValueError("Routine receipt must be a standalone JSON object")
        canonical = _freeze.freeze("[" + raw + "]", version)
    except (zipfile.BadZipFile, RuntimeError, UnicodeError) as error:
        raise ValueError("Invalid exact routine receipt archive") from None
    row = json.loads(canonical)[0]
    if (row["source"] != bound["source"] or row["runId"] != bound["buildRun"]
            or {"runtime":{"id":row["artifactId"],"sha256":row["artifactSha256"]},
                "setup":{"id":row["setupArtifactId"],"sha256":row["setupArtifactSha256"]}} != bound["artifacts"]):
        raise ValueError("Routine receipt disagrees with exact retained candidate")
    return {"id": aid, "outerSha256": digest, "pairSha256": hashlib.sha256(canonical.encode()).hexdigest(),
            "canonicalPairRow": canonical}


def review_routine_both(api, repo, *, version, source, head, build_run, pilot_id,
                        owner_pr, proposal, receipt_archive, policy, current_promotion_run=None):
    """Return disarmed evidence only, never GITHUB_OUTPUT, dispatch or publish."""
    if policy != {"routineBuild": True, "routineBoth": True, "legacyAutoPromote": False} or any(type(v) is not bool for v in policy.values()):
        raise ValueError("Distinct RoutineBoth policy not admitted or conflicting")
    if (not _positive(build_run) or not isinstance(source, str) or not SHA.fullmatch(source)
            or not isinstance(head, str) or not SHA.fullmatch(head)):
        raise ValueError("Exact current source/build coordinates required")
    api = ReadOnlyReview(api)
    def inspect():
        api.assert_plan_current()
        pr_head = _owner_plan(api, repo, version, source, head, proposal, owner_pr)
        _reject_unresolved(api, version)
        bound = bound_build_review(api, version, source, str(build_run), head, proposal,
            lambda s,v,h,b: verify_reviewed_plan_source(repo,s,v,h,b))
        pilot_head, observed = _exact_pilot(api, repo, version, source, head, build_run, pilot_id, current_promotion_run)
        receipt = _receipt_row(receipt_archive, observed, version, bound)
        api.assert_plan_current()
        return {"sourcePr": owner_pr, "sourcePrHead": pr_head, "pilotRun": pilot_id,
                "pilotHead": pilot_head, "bound": bound, "receipt": receipt}
    evidence = inspect()
    if inspect() != evidence:
        raise ValueError("Exact routine evidence moved during read-only review")
    return {"status":"RoutineBothReviewOnlyNeedsIndependentNativeProofAndReviewer",
            "schema":1,"dispatchAuthorized":False,"publicationAuthorized":False,
            "nativeProofRequired":True,"evidence":evidence}


def compare_review_snapshots(before, after):
    """A future protected workflow must re-read again after reviewer approval."""
    def closed(snapshot):
        return (type(snapshot) is dict
                and set(snapshot) == {"status", "schema", "dispatchAuthorized",
                    "publicationAuthorized", "nativeProofRequired", "evidence"}
                and snapshot["status"] == "RoutineBothReviewOnlyNeedsIndependentNativeProofAndReviewer"
                and type(snapshot["schema"]) is int and snapshot["schema"] == 1
                and snapshot["dispatchAuthorized"] is False
                and snapshot["publicationAuthorized"] is False
                and snapshot["nativeProofRequired"] is True
                and type(snapshot["evidence"]) is dict
                and set(snapshot["evidence"]) == {"sourcePr", "sourcePrHead", "pilotRun",
                    "pilotHead", "bound", "receipt"})
    if (not closed(before) or not closed(after)
            or json.dumps(before, sort_keys=True, separators=(",", ":"), allow_nan=False)
            != json.dumps(after, sort_keys=True, separators=(",", ":"), allow_nan=False)):
        raise ValueError("RoutineBoth preflight or protected read differs")
    return True
