"""Default-off RoutineBoth route: exact owner intent, genuine pilot, protected re-read."""
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from cafe_core_plan_sync_review import reviewed_prior, verify_reviewed_plan_source
from cafe_core_release_intent_prepare import ReadOnlyReview, _git, _text
from cafe_core_routine_both_review import (
    _exact_pilot, _owner_plan, _positive, _reject_unresolved, review_routine_both,
)
from cafe_routine_releases import GitHub, REPO, SHA, VERSION, ROUTINE_BOTH_INTENT, parse_plan, unique_object

INTENT = ROUTINE_BOTH_INTENT
POLICY = {"routineBuild": True, "routineBoth": True, "legacyAutoPromote": False}
PROMOTER = "cafe-core-github-promote.yml"
MARKER_PREFIX = "cafe-core-routine-both-dispatch-v"
HEX = re.compile(r"[a-f0-9]{64}")
POSITIVE = re.compile(r"[1-9][0-9]{0,18}")
APPROVED_ENV = {
    "GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": "workflow_dispatch",
    "GITHUB_REPOSITORY": REPO, "GITHUB_REF": "refs/heads/main",
    "GITHUB_WORKFLOW_REF": REPO + "/.github/workflows/" + PROMOTER + "@refs/heads/main",
    "GITHUB_ACTOR": "github-actions[bot]", "GITHUB_TRIGGERING_ACTOR": "github-actions[bot]",
    "GITHUB_RUN_ATTEMPT": "1", "CAFE_ROUTINE_RELEASES_ENABLED": "true",
    "CAFE_CORE_ROUTINE_BOTH_ENABLED": "true", "CAFE_CORE_PAIRED_PROMOTION_ENABLED": "true",
    "REQUESTED_CORE_PACKAGE": "RoutineBoth",
}


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False)


def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()


def load_owner_intent(api, repo, version, source, head):
    """Owner-approved prebuild proposal committed with the source plan, not recomputed."""
    api = ReadOnlyReview(api)
    api.assert_plan_current()
    if not SHA.fullmatch(source) or not SHA.fullmatch(head):
        raise ValueError("Exact current Core source required")
    if _text(repo, "log", "--first-parent", "--full-history", "-1", "--format=%H", "--", INTENT) != source:
        raise ValueError("Core pair intent must belong to the current plan source")
    def regular(commit):
        return re.fullmatch(r"100644 blob [a-f0-9]{40}\t"+re.escape(INTENT), _text(repo,"ls-tree",commit,"--",INTENT))
    if not regular(source) or not regular(head):
        raise ValueError("Exact ordinary tracked owner-intent file required")
    raw = _git(repo, "show", f"{source}:{INTENT}")
    if not 0 < len(raw) <= 32768 or raw != _git(repo, "show", f"{head}:{INTENT}"):
        raise ValueError("Exact reviewed Core intent bytes changed")
    proposal = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object)
    if (type(proposal) is not dict or set(proposal) != {"status","schema","base","plan","prior"}
            or proposal["status"] != "CorePlanProposalReviewOnly" or type(proposal["schema"]) is not int
            or proposal["schema"] != 1 or not SHA.fullmatch(proposal["base"])
            or parse_plan(canonical(proposal["plan"])) != ("Core",version)):
        raise ValueError("Exact prebuild owner Core proposal required")
    associated = api.pages(f"commits/{source}/pulls", None)
    matched = [r for r in associated if r.get("merge_commit_sha") == source and _positive(r.get("number"))]
    if len(matched) != 1:
        raise ValueError("Unique owner-merged source PR required")
    pr = matched[0]["number"]
    pr_head = _owner_plan(api,repo,version,source,head,proposal,pr)
    if not regular(pr_head) or raw != _git(repo, "show", f"{pr_head}:{INTENT}"):
        raise ValueError("Merge intent bytes differ from reviewed PR")
    _reject_unresolved(api,version)
    if canonical(reviewed_prior(api,version)) != canonical(proposal["prior"]):
        raise ValueError("Prebuild owner prior immutable pair changed")
    api.assert_plan_current()
    return pr, proposal


class ArtifactRedirectBoundary(urllib.request.HTTPRedirectHandler):
    # Returning None keeps the first response as an HTTPError with headers;
    # unlike the metadata client's RejectRedirect (which raises ValueError),
    # this lets us inspect the one expected redirect without following it.
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def download_receipt_archive(token, observed, opener=None):
    """Exactly one authenticated artifact GET, one uncredentialed HTTPS redirect."""
    artifact_id, size, expected = observed
    if not token or not _positive(artifact_id) or type(size) is not int or not 0 < size <= 16384 or not HEX.fullmatch(expected):
        raise ValueError("Exact receipt archive coordinates required")
    opener = opener or urllib.request.build_opener(ArtifactRedirectBoundary())
    request = urllib.request.Request(
        f"https://api.github.com/repos/{REPO}/actions/artifacts/{artifact_id}/zip",
        headers={"Authorization":"Bearer "+token, "Accept":"application/vnd.github+json",
                 "X-GitHub-Api-Version":"2022-11-28","User-Agent":"CafeRoutineBothReview"})
    try:
        try:
            with opener.open(request, timeout=30):
                raise ValueError("Expected authenticated artifact redirect")
        except urllib.error.HTTPError as response:
            with response:
                if response.code not in (301,302,303,307,308):
                    raise ValueError("Exact artifact API redirect unavailable")
                location = response.headers.get("Location")
        parsed = urllib.parse.urlsplit(location or "")
        if parsed.scheme != "https" or not parsed.hostname or parsed.username is not None or parsed.password is not None or parsed.fragment or parsed.port not in (None,443):
            raise ValueError("Unexpected artifact storage URL")
        # Never forward the repository token to storage; no redirect chaining.
        with opener.open(urllib.request.Request(location,headers={"User-Agent":"CafeRoutineBothReview"}), timeout=30) as response:
            if response.status != 200:
                raise ValueError("Exact receipt storage read failed")
            blob = response.read(16385)
        if len(blob) != size or hashlib.sha256(blob).hexdigest() != expected:
            raise ValueError("Exact receipt archive bytes changed")
        return blob
    except (urllib.error.URLError, OSError):
        raise ValueError("Exact receipt archive download refused") from None


class RoutineBothBridge:
    def __init__(self, api, repo, head, downloader=None):
        self.api, self.repo, self.head = api, repo, head
        self.downloader = downloader or (lambda coords: download_receipt_archive(api.token,coords))

    def owner_intent(self, version, source):
        return load_owner_intent(self.api,self.repo,version,source,self.head)

    def snapshot(self, version, source, build_run, pilot_id, promotion_run=None):
        pr, proposal = self.owner_intent(version,source)
        reader=ReadOnlyReview(self.api)
        _, observed = _exact_pilot(reader,self.repo,version,source,self.head,build_run,pilot_id,promotion_run)
        blob=self.downloader(observed)
        result=review_routine_both(self.api,self.repo,version=version,source=source,head=self.head,
              build_run=build_run,pilot_id=pilot_id,owner_pr=pr,proposal=proposal,
              receipt_archive=blob,policy=POLICY,current_promotion_run=promotion_run)
        # Require the durable owner intent to survive the whole review.
        if self.owner_intent(version,source) != (pr,proposal):
            raise ValueError("Exact owner intent moved during admission")
        return result

    def marker(self,version,source):
        if not VERSION.fullmatch(version) or not SHA.fullmatch(source):
            raise ValueError("Exact routine dispatch marker coordinates required")
        tag=MARKER_PREFIX+version
        ref=self.api.get("git/ref/tags/"+tag,missing=True)
        if ref is None:
            return False
        if (ref.get("ref") != "refs/tags/"+tag or ref.get("object",{}).get("type") != "commit"
                or ref["object"].get("sha") != source):
            raise ValueError("Routine dispatch marker conflicts with exact owner source")
        return True

    def resume_marker(self,version,source):
        marked=self.marker(version,source)
        title=f"Promote Cafe Core RoutineBoth {version}"
        titles={f"Promote Cafe Core {package} {version}" for package in ("Runtime","Setup","Both","RoutineBoth")}
        previous=[r for r in self.api.pages(f"actions/workflows/{PROMOTER}/runs","workflow_runs",
                    branch="main",event="workflow_dispatch") if r.get("display_title") in titles]
        if not marked and not previous:
            return None
        if marked and len(previous)==1:
            r=previous[0]
            if (r.get("display_title")==title and _positive(r.get("id")) and type(r.get("run_attempt")) is int and r["run_attempt"]==1
                    and r.get("event")=="workflow_dispatch" and r.get("head_branch")=="main"
                    and r.get("head_sha")==self.head and r.get("repository",{}).get("full_name")==REPO
                    and r.get("head_repository",{}).get("full_name")==REPO
                    and r.get("actor",{}).get("login")=="github-actions[bot]"
                    and r.get("triggering_actor",{}).get("login")=="github-actions[bot]"
                    and r.get("path") in (".github/workflows/"+PROMOTER,".github/workflows/"+PROMOTER+"@refs/heads/main")
                    and r.get("status") in ("queued","in_progress","waiting","pending","requested")
                    and r.get("conclusion") is None):
                # Never replay or treat an in-flight route as successful.
                return "RoutineBothProtectedPromotionPending"
        raise ValueError("Prior routine dispatch marker or promotion requires owner inspection; no replay")

    def dispatch(self,version,source,build_run,pilot_id):
        existing=self.resume_marker(version,source)
        if existing:
            return existing
        snapshot=self.snapshot(version,source,build_run,pilot_id)
        pair=snapshot["evidence"]["receipt"]["pairSha256"]
        if self.resume_marker(version,source) is not None:
            raise ValueError("Routine dispatch state moved; no replay")
        self.api.assert_plan_current()
        # A single atomic create-ref, never an overwrite. The marker is
        # durable BEFORE dispatch. If GitHub accepts the dispatch but loses
        # the acknowledgment, later router wakes cannot dispatch it again.
        # This is NOT a release tag; it points to the owner-intent source.
        self.api.post("git/refs",{"ref":"refs/tags/"+MARKER_PREFIX+version,"sha":source})
        if not self.marker(version,source):
            raise ValueError("Routine dispatch marker creation unconfirmed")
        self.api.assert_plan_current()
        self.api.post(f"actions/workflows/{PROMOTER}/dispatches",{"ref":"main","inputs":{
            "version":version,"package":"RoutineBoth","paired_receipt_sha256":pair,
            "routine_pilot_run":str(pilot_id),"routine_source":source,"routine_build_run":str(build_run),
            "routine_snapshot_sha256":digest(snapshot)}})
        return "RoutineBothProtectedPromotionDispatched"


def protect_and_write(env, repo, api, downloader=None):
    """Before AND after genuine existing environment reviewer: exact same evidence."""
    if (any(env.get(k)!=v for k,v in APPROVED_ENV.items())
            or env.get("CAFE_CORE_ROUTINE_PROMOTION_ENABLED") not in ("","false",None)
            or not env.get("GITHUB_OUTPUT") or not env.get("GH_TOKEN")):
        raise ValueError("Distinct admitted routine pair workflow required")
    source=env.get("ROUTINE_SOURCE",""); head=env.get("GITHUB_SHA","")
    version=env.get("REQUESTED_CORE_VERSION","")
    numbers=[env.get(key,"") for key in ("ROUTINE_BUILD_RUN","ROUTINE_PILOT_RUN","GITHUB_RUN_ID")]
    pair=env.get("REQUESTED_PAIR_SHA256",""); frozen=env.get("ROUTINE_SNAPSHOT_SHA256","")
    if (not SHA.fullmatch(source) or not SHA.fullmatch(head) or any(not POSITIVE.fullmatch(x) for x in numbers)
            or any(not _positive(int(x)) for x in numbers) or not HEX.fullmatch(pair) or not HEX.fullmatch(frozen)):
        raise ValueError("Exact pinned routine pair admission inputs required")
    build,pilot,promotion=map(int,numbers)
    bridge=RoutineBothBridge(api,repo,head,downloader)
    if not bridge.marker(version,source):
        raise ValueError("Exact durable routine dispatch marker missing")
    snapshot=bridge.snapshot(version,source,build,pilot,promotion)
    if not bridge.marker(version,source):
        raise ValueError("Exact durable routine dispatch marker changed")
    receipt=snapshot["evidence"]["receipt"]
    if digest(snapshot)!=frozen or receipt["pairSha256"]!=pair:
        raise ValueError("Routine pair evidence differs from pinned reviewer inputs")
    api.assert_plan_current()
    with open(env["GITHUB_OUTPUT"],"a",encoding="utf-8") as output:
        output.write("receipt="+receipt["canonicalPairRow"]+"\n")
        output.write("snapshot_sha256="+frozen+"\n")
    print("Exact owner-approved Core pair evidence matched; native proof and protected reviewer still required")


if __name__ == "__main__":
    try:
        root=Path.cwd()
        env=dict(os.environ)
        protect_and_write(env,root,GitHub(env.get("GH_TOKEN"),env.get("GITHUB_SHA")))
    except (ValueError, KeyError, TypeError, OSError, UnicodeError, subprocess.SubprocessError):
        print("RoutineBoth admission refused; no publication authorized.",file=sys.stderr)
        sys.exit(1)
