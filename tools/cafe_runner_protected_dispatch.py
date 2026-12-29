"""Owner-only exact .18 dispatch. No contents/release/secret write authority."""
import hashlib
import json
import os
import re
import subprocess
import time
import urllib.error
import urllib.request

REPO = "fabjoncela/Cs-script"
API = "https://api.github.com/repos/" + REPO + "/"
RECEIPT = "e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd"
WORKFLOW = "web-runner-retained-publish.yml"
ENV = "cafe-web-runner-production"
SHA = re.compile(r"[a-f0-9]{40}\Z")
# One exceptional, independently reviewed pre-POST refusal. These are exact
# historical provider identities and raw masked-log bytes, never user inputs.
PRIOR_RUN = 52411996350
PRIOR_SOURCE = "26e4c4a9ee930d570d8fe572b03402167e3b5686"
PRIOR_JOB = 162126804112
PRIOR_LOG_BYTES = 16568
PRIOR_LOG_SHA = "969d7bcde7067c47b08971daf1b90787fc0eca9f6f8cd5f3145ee8201926c508"
PRIOR_BLOBS = {
    "tools/cafe_runner_protected_dispatch.py": "c09b53da72e2360e1efd20b223ebf4c428295f3f",
    ".github/workflows/web-runner-retained-dispatch.yml": "1c348fcfe63bcd75bcf1e14be8bcaf46e43e306c",
}
CANDIDATE_SOURCE = "2df77962b8e6b7b1b349ca9014953e39a7f3c773"
CANDIDATE_BLOBS = {
    "web-runner/CafeLauncherWebRunner.cs": "4c29122fdb30efd6641268035759ae985c17251a",
    "web-runner/CafeLauncherWebRunner.manifest": "bfab38be79ebb289937c031332da6dba5dca3737",
    "web-runner/Build-WebRunner.ps1": "a6f10b652438632ab48dd57c10560cc1997a859d",
}
TARGET_TAG = "cafelauncher-web-runner-v0.7.18"
# A second, separate exceptional lane for the exact actual partial transaction.
# Preserve its own pristine draft and tag: never a generic replay/create/delete.
RECOVERY_RUN = 52413777578
RECOVERY_SOURCE = "cfcaed314b24f11dd67ec779273ef57afad10a2d"
RECOVERY_JOB = 162132057494
FAILED_PUBLISH_RUN = 52413818344
FAILED_PUBLISH_JOB = 162132193494
CONTINUATION_DRAFT = 501645908
RECOVERY_LOG_BYTES = 16606
RECOVERY_LOG_SHA = "3fab0d8b860706d9cae0ebc815cfdee808a34bff4e2c71a82f16eb0210f21a0e"
PUBLISH_LOG_BYTES = 17653
PUBLISH_LOG_SHA = "07b5a1d0dd61c81de17e8cc406a53290703503d3a6489e8ed4fde1a5e6dcfec2"
RECOVERY_BLOBS = {
    "tools/cafe_runner_protected_dispatch.py": "24ac4e075d0073d30f474637af8b3b2f52946f9f",
    ".github/workflows/web-runner-retained-dispatch.yml": "1698353effb6666395e0327a2f38d84b1658199a",
    ".github/workflows/web-runner-retained-publish.yml": "9273ec04becca65c70adb764a94a28d1eced7c7d",
    "web-runner/retained-publisher/CafeRunnerNativePublisherReview.psm1": "5e63552af76c9ae727109cc15ac7d61ccfedb502",
}



# The actual third owner dispatcher denied a fixed private-draft GET before
# its only POST. The exact hosted diagnostic 52537793595 confirmed HTTP 403
# on that path alone; this is visibility unavailable, not release absence.
DRAFT_READ_FAILED_RUN = 52417855621
DRAFT_READ_FAILED_SOURCE = "2d2a0769ef0911740f3ba3e132a40164c5167af7"
DRAFT_READ_FAILED_JOB = 162145955678
DRAFT_READ_FAILED_LOG_BYTES = 16705
DRAFT_READ_FAILED_LOG_SHA = "ab08e48975282744a6020f7eea257cc9ed48c6db4905eac5be6207f2dd99496c"
DRAFT_READ_FAILED_BLOBS = {
    "tools/cafe_runner_protected_dispatch.py": "b9e4a970fecc39dbdba84e7b839964d66c964be4",
    ".github/workflows/web-runner-retained-dispatch.yml": "280efbcadbe4bfd77bdf9fcc9c448733bed12ce8",
}
DRAFT_VISIBILITY_UNAVAILABLE = object()


class Refused(Exception):
    pass


def need(ok, stage):
    if not ok:
        raise Refused(stage)


def typed(row, **expected):
    return type(row) is dict and all(k in row and type(row[k]) is type(v) and row[k] == v for k, v in expected.items())


def unique(pairs):
    row = {}
    folded = set()
    for key, value in pairs:
        need(key.casefold() not in folded, "metadata-duplicate")
        folded.add(key.casefold())
        row[key] = value
    return row


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise Refused("provider-redirect")


class Api:
    def __init__(self, token):
        need(isinstance(token, str) and 20 <= len(token) <= 4096 and not any(c.isspace() for c in token), "dispatch-token-unavailable")
        self.token = token
        self.opener = urllib.request.build_opener(NoRedirect())

    def request(self, path, data=None, *, public=False, missing=False):
        need(not missing or (data is None and not public and path in ("git/ref/tags/" + TARGET_TAG, f"releases/{CONTINUATION_DRAFT}")), "unexpected-missing-read")
        headers = {"Accept": "application/vnd.github+json", "User-Agent": "CafeRunner018Dispatcher", "X-GitHub-Api-Version": "2022-11-28"}
        if not public:
            headers["Authorization"] = "Bearer " + self.token
        method = "GET" if data is None else "POST"
        if data is not None:
            headers["Content-Type"] = "application/json"
        try:
            with self.opener.open(urllib.request.Request(API + path, headers=headers, method=method,
                                                        data=None if data is None else json.dumps(data, separators=(",", ":")).encode("ascii")), timeout=20) as response:
                if method == "POST":
                    # Any other response is uncertain; never repeat a dispatch.
                    need(response.status == 204 and response.read(1) == b"", "dispatch-response-uncertain")
                    return None
                need(response.status == 200, "provider-status")
                raw = response.read(2 * 1024 * 1024 + 1)
                need(len(raw) <= 2 * 1024 * 1024, "provider-size")
                return json.loads(raw.decode("utf-8"), object_pairs_hook=unique,
                                  parse_constant=lambda _: (_ for _ in ()).throw(Refused("metadata-json")))
        except urllib.error.HTTPError as exc:
            if missing and method == "GET" and not public and path == f"releases/{CONTINUATION_DRAFT}" and exc.code == 403:
                return DRAFT_VISIBILITY_UNAVAILABLE
            if missing and exc.code == 404:
                return None
            raise Refused("dispatch-response-uncertain" if method == "POST" else "provider-read") from None
        except (OSError, ValueError, UnicodeError, RecursionError):
            raise Refused("dispatch-response-uncertain" if method == "POST" else "provider-read") from None

    def prior_refusal_log(self):
        return self.fixed_history_log(PRIOR_JOB)

    def fixed_history_log(self, job):
        # Callers may only select an internally pinned provider job identity.
        lengths = {PRIOR_JOB: PRIOR_LOG_BYTES, RECOVERY_JOB: RECOVERY_LOG_BYTES, FAILED_PUBLISH_JOB: PUBLISH_LOG_BYTES, DRAFT_READ_FAILED_JOB: DRAFT_READ_FAILED_LOG_BYTES}
        need(type(job) is int and job in lengths, "prior-refusal-log-unavailable")
        # This dedicated, fixed official CLI GET may follow GitHub's signed log
        # download redirect; the general API redirect policy above is unchanged.
        # Reuse only this Actions job token, capture bytes in memory, and never
        # emit the raw log, stderr, or any credential. Hash check below refuses
        # any provider/CLI representation change, overflow or unavailable log.
        env = dict(os.environ, GH_TOKEN=self.token, GH_HOST="github.com", GH_PROMPT_DISABLED="1", GH_PAGER="cat", GH_NO_UPDATE_NOTIFIER="1")
        for alternate in ("GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"):
            env.pop(alternate, None)
        try:
            result = subprocess.run(["gh", "api", "--hostname", "github.com", "--allow-escape-sequences",
                                     f"repos/{REPO}/actions/jobs/{job}/logs"],
                                    env=env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                    timeout=20, check=False)
        except (OSError, subprocess.SubprocessError):
            raise Refused("prior-refusal-log-unavailable") from None
        need(result.returncode == 0 and len(result.stdout) == lengths[job], "prior-refusal-log-unavailable")
        return result.stdout


def validate_environment(env, branches):
    need(typed(env, id=32446897166, name=ENV, can_admins_bypass=False), "environment-policy")
    need(typed(env.get("deployment_branch_policy"), protected_branches=False, custom_branch_policies=True), "branch-policy")
    rules = env.get("protection_rules")
    need(type(rules) is list and len(rules) == 2, "environment-rules")
    reviewer = [r for r in rules if typed(r, id=78576107, type="required_reviewers", prevent_self_review=True)]
    branch = [r for r in rules if typed(r, id=78576119, type="branch_policy")]
    need(len(reviewer) == len(branch) == 1, "environment-rules")
    rows = reviewer[0].get("reviewers")
    need(type(rows) is list and len(rows) == 1 and typed(rows[0], type="User") and
         typed(rows[0].get("reviewer"), login="fabjoncela", id=99296979), "reviewer-policy")
    need(typed(branches, total_count=1) and type(branches.get("branch_policies")) is list and
         len(branches["branch_policies"]) == 1 and typed(branches["branch_policies"][0], id=73065286, name="main", type="branch"), "branch-policy")


def exact_owner(row):
    return typed(row.get("actor"), login="fabjoncela", id=99296979) and typed(row.get("triggering_actor"), login="fabjoncela", id=99296979)


def prior_dispatch_row(row):
    return typed(row, id=PRIOR_RUN, head_sha=PRIOR_SOURCE, head_branch="main", run_attempt=1,
                 event="workflow_dispatch", status="completed", conclusion="failure",
                 workflow_id=472101498, path=".github/workflows/web-runner-retained-dispatch.yml",
                 created_at="2026-12-28T23:52:27Z", updated_at="2026-12-28T23:54:16Z") and exact_owner(row)


def verify_prior_refusal(api, previous, source, *, continuation=False):
    need(prior_dispatch_row(previous) and prior_dispatch_row(api.request(f"actions/runs/{PRIOR_RUN}")), "prior-refusal-run")
    jobs = api.request(f"actions/runs/{PRIOR_RUN}/attempts/1/jobs?per_page=100")
    need(typed(jobs, total_count=1) and type(jobs.get("jobs")) is list and len(jobs["jobs"]) == 1, "prior-refusal-job")
    job = jobs["jobs"][0]
    need(typed(job, id=PRIOR_JOB, run_id=PRIOR_RUN, head_sha=PRIOR_SOURCE, head_branch="main", run_attempt=1,
               name="dispatch", status="completed", conclusion="failure",
               started_at="2026-12-28T23:54:10Z", completed_at="2026-12-28T23:54:16Z"), "prior-refusal-job")
    expected = [(1, "Set up job", "success"),
                (2, "Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "success"),
                (3, "Dispatch only exact one-shot protected candidate", "failure"),
                (6, "Post Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "success"),
                (7, "Complete job", "success")]
    steps = job.get("steps")
    need(type(steps) is list and len(steps) == len(expected) and all(
        typed(step, number=number, name=name, conclusion=result, status="completed")
        for step,(number,name,result) in zip(steps,expected)), "prior-refusal-step")
    for path, sha in PRIOR_BLOBS.items():
        need(typed(api.request(f"contents/{path}?ref={PRIOR_SOURCE}"), type="file", path=path, sha=sha), "prior-refusal-source")
    log = api.prior_refusal_log()
    need(type(log) is bytes and len(log) == PRIOR_LOG_BYTES and hashlib.sha256(log).hexdigest() == PRIOR_LOG_SHA and
         log.count(b"Runner dispatch refused: main-source-changed") == 1 and
         b"protected workflow dispatch acknowledged" not in log, "prior-refusal-log")
    # Verify the original exact receipt's still-unchanged candidate inputs and
    # retained artifact metadata. The protected publisher still repeats all
    # independent proof, policy and byte verification before any release write.
    compare = api.request(f"compare/{CANDIDATE_SOURCE}...{source}")
    need(typed(compare, status="ahead") and typed(compare.get("merge_base_commit"), sha=CANDIDATE_SOURCE), "recovery-candidate-lineage")
    for path, sha in CANDIDATE_BLOBS.items():
        need(typed(api.request(f"contents/{path}?ref={source}"), type="file", path=path, sha=sha), "recovery-candidate-input")
    run = api.request("actions/runs/52159625225")
    need(typed(run, id=52159625225, head_sha=CANDIDATE_SOURCE, head_branch="main", run_attempt=1,
               event="workflow_dispatch", status="completed", conclusion="success") and exact_owner(run), "recovery-candidate-run")
    art = api.request("actions/artifacts/17996340348")
    need(typed(art, id=17996340348, name="cafe-web-runner-0.7.18-review-not-for-install", expired=False,
               size_in_bytes=35932, digest="sha256:b5a4d858806f2ffd38298bd1dfec5ff53d68b097eca84b65eb530670bc160a56") and
         typed(art.get("workflow_run"), id=52159625225, head_sha=CANDIDATE_SOURCE, head_branch="main"), "recovery-candidate-artifact")
    artifacts = api.request("actions/runs/52159625225/artifacts?per_page=100")
    need(typed(artifacts, total_count=1) and type(artifacts.get("artifacts")) is list and len(artifacts["artifacts"]) == 1 and
         typed(artifacts["artifacts"][0], id=17996340348), "recovery-candidate-inventory")
    if continuation:
        return
    # Any occupied target (including an unpublished draft), or changed Latest
    # blocks the sole exceptional dispatch. No release or tag writes here.
    need(api.request("git/ref/tags/" + TARGET_TAG, missing=True) is None, "recovery-target-tag")
    releases = api.request("releases?per_page=100&page=1")
    need(type(releases) is list and len(releases) < 100 and all(type(r) is dict and type(r.get("id")) is int and
         type(r.get("tag_name")) is str for r in releases) and len({r["id"] for r in releases}) == len(releases) and
         not any(r["tag_name"] == TARGET_TAG for r in releases) and
         sum(typed(r, id=498859513, tag_name="cafelauncher-web-runner-v0.7.17", immutable=True,
                   draft=False, prerelease=False) for r in releases) == 1, "recovery-target-release")
    need(typed(api.request("releases/latest"), id=498859513, tag_name="cafelauncher-web-runner-v0.7.17",
               immutable=True, draft=False, prerelease=False), "recovery-prior-latest")

def recovery_dispatch_row(row):
    return typed(row, id=RECOVERY_RUN, head_sha=RECOVERY_SOURCE, head_branch="main", run_attempt=1,
                 event="workflow_dispatch", status="completed", conclusion="success",
                 workflow_id=472101498, path=".github/workflows/web-runner-retained-dispatch.yml",
                 created_at="2026-12-29T00:04:55Z", updated_at="2026-12-29T00:05:13Z") and exact_owner(row)


def failed_publish_row(row):
    return typed(row, id=FAILED_PUBLISH_RUN, head_sha=RECOVERY_SOURCE, head_branch="main", run_attempt=1,
                 event="workflow_dispatch", status="completed", conclusion="failure",
                 workflow_id=472101500, path=".github/workflows/web-runner-retained-publish.yml",
                 created_at="2026-12-29T00:05:11Z", updated_at="2026-12-29T00:06:44Z") and all(
        typed(row.get(key), login="github-actions[bot]", id=41898282) for key in ("actor", "triggering_actor"))


def fixed_job(api, run, job_id, name, result, start, end, step, step_result, *, source=RECOVERY_SOURCE):
    jobs = api.request(f"actions/runs/{run}/attempts/1/jobs?per_page=100")
    need(typed(jobs, total_count=1) and type(jobs.get("jobs")) is list and len(jobs["jobs"]) == 1, "continuation-job")
    j = jobs["jobs"][0]
    need(typed(j, id=job_id, run_id=run, head_sha=source, head_branch="main", run_attempt=1,
               name=name, status="completed", conclusion=result, started_at=start, completed_at=end), "continuation-job")
    expected = [(1, "Set up job", "success"),
                (2, "Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "success"),
                (3, step, step_result),
                (6, "Post Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "success"),
                (7, "Complete job", "success")]
    steps = j.get("steps")
    need(type(steps) is list and len(steps) == len(expected) and all(
        typed(x, number=n, name=label, conclusion=c, status="completed") for x,(n,label,c) in zip(steps,expected)),
        "continuation-job-step")


def draft_read_failed_row(row):
    return typed(row, id=DRAFT_READ_FAILED_RUN, head_sha=DRAFT_READ_FAILED_SOURCE, head_branch="main",
                 run_attempt=1, event="workflow_dispatch", status="completed", conclusion="failure",
                 workflow_id=472101498, path=".github/workflows/web-runner-retained-dispatch.yml",
                 created_at="2026-12-29T00:33:40Z", updated_at="2026-12-29T00:34:01Z") and exact_owner(row)


def verify_draft_read_refusal(api, row, source):
    need(draft_read_failed_row(row) and draft_read_failed_row(api.request(f"actions/runs/{DRAFT_READ_FAILED_RUN}")),
         "draft-read-failure-run")
    relation = api.request(f"compare/{DRAFT_READ_FAILED_SOURCE}...{source}")
    need(typed(relation, status="ahead") and typed(relation.get("merge_base_commit"), sha=DRAFT_READ_FAILED_SOURCE),
         "draft-read-failure-source-lineage")
    fixed_job(api, DRAFT_READ_FAILED_RUN, DRAFT_READ_FAILED_JOB, "dispatch", "failure",
              "2026-12-29T00:33:48Z", "2026-12-29T00:34:00Z",
              "Dispatch only exact one-shot protected candidate", "failure", source=DRAFT_READ_FAILED_SOURCE)
    for path, sha in DRAFT_READ_FAILED_BLOBS.items():
        need(typed(api.request(f"contents/{path}?ref={DRAFT_READ_FAILED_SOURCE}"), type="file", path=path, sha=sha),
             "draft-read-failure-source")
    log = api.fixed_history_log(DRAFT_READ_FAILED_JOB)
    need(type(log) is bytes and len(log) == DRAFT_READ_FAILED_LOG_BYTES and hashlib.sha256(log).hexdigest() == DRAFT_READ_FAILED_LOG_SHA and
         log.count(b"Runner dispatch refused: provider-read") == 1 and b"protected workflow dispatch acknowledged" not in log,
         "draft-read-failure-log")


def exact_empty_draft(row):
    return typed(row, id=CONTINUATION_DRAFT, tag_name=TARGET_TAG, target_commitish=CANDIDATE_SOURCE,
                 name="CafeLauncher Web Runner v0.7.18", body="Exact independently reviewed retained Web Runner release.",
                 draft=True, immutable=False, prerelease=False, published_at=None, assets=[]) and typed(
        row.get("author"), id=41898282, login="github-actions[bot]")


def verify_partial_failure(api, recovery, failed, source, *, draft_read_recovery=False):
    relation = api.request(f"compare/{RECOVERY_SOURCE}...{source}")
    need(typed(relation, status="ahead") and typed(relation.get("merge_base_commit"), sha=RECOVERY_SOURCE),
         "continuation-source-lineage")
    need(recovery_dispatch_row(recovery) and recovery_dispatch_row(api.request(f"actions/runs/{RECOVERY_RUN}")) and
         failed_publish_row(failed) and failed_publish_row(api.request(f"actions/runs/{FAILED_PUBLISH_RUN}")),
         "continuation-history")
    fixed_job(api, RECOVERY_RUN, RECOVERY_JOB, "dispatch", "success", "2026-12-29T00:05:02Z", "2026-12-29T00:05:12Z",
              "Dispatch only exact one-shot protected candidate", "success")
    fixed_job(api, FAILED_PUBLISH_RUN, FAILED_PUBLISH_JOB, "publish", "failure", "2026-12-29T00:05:59Z", "2026-12-29T00:06:44Z",
              "Acquire and hold exact retained proof, independently verify and run protected transaction", "failure")
    approval = api.request(f"actions/runs/{FAILED_PUBLISH_RUN}/approvals")
    need(type(approval) is list and len(approval) == 1 and typed(approval[0], state="approved") and
         typed(approval[0].get("user"), id=99296979, login="fabjoncela") and
         type(approval[0].get("environments")) is list and len(approval[0]["environments"]) == 1 and
         typed(approval[0]["environments"][0], id=32446897166, name=ENV), "continuation-prior-approval")
    for path, sha in RECOVERY_BLOBS.items():
        need(typed(api.request(f"contents/{path}?ref={RECOVERY_SOURCE}"), type="file", path=path, sha=sha), "continuation-history-source")
    dispatched = api.fixed_history_log(RECOVERY_JOB)
    failed_log = api.fixed_history_log(FAILED_PUBLISH_JOB)
    need(type(dispatched) is bytes and len(dispatched) == RECOVERY_LOG_BYTES and hashlib.sha256(dispatched).hexdigest() == RECOVERY_LOG_SHA and
         dispatched.count(b"Exact .18 protected workflow dispatch acknowledged") == 1 and
         type(failed_log) is bytes and len(failed_log) == PUBLISH_LOG_BYTES and hashlib.sha256(failed_log).hexdigest() == PUBLISH_LOG_SHA and
         failed_log.count(b"CafeRunnerNativePublisherReview.psm1:634") == 1 and b"Runner release inventory ambiguous." in failed_log,
         "continuation-history-log")
    tag = api.request("git/ref/tags/" + TARGET_TAG)
    need(typed(tag, ref="refs/tags/" + TARGET_TAG) and typed(tag.get("object"), type="commit", sha=CANDIDATE_SOURCE),
         "continuation-target-tag")
    releases = api.request("releases?per_page=100&page=1")
    need(type(releases) is list and len(releases) < 100 and all(type(r) is dict and type(r.get("id")) is int and
         type(r.get("tag_name")) is str for r in releases) and len({r["id"] for r in releases}) == len(releases) and
         sum(typed(r, id=498859513, tag_name="cafelauncher-web-runner-v0.7.17", immutable=True,
                   draft=False, prerelease=False) for r in releases) == 1, "continuation-inventory")
    matches = [r for r in releases if r["tag_name"] == TARGET_TAG or r["id"] == CONTINUATION_DRAFT]
    # Contents:read does not guarantee visibility of a private draft. If it
    # appears in either read, require the exact pristine row, and no contrary
    # visible target. Only the separately approved contents:write publisher
    # can authoritatively admit the fixed draft ID and complete inventory.
    draft = api.request(f"releases/{CONTINUATION_DRAFT}", missing=True)
    visibility_unknown = draft_read_recovery and draft is DRAFT_VISIBILITY_UNAVAILABLE
    need(len(matches) <= 1 and all(exact_empty_draft(r) for r in matches) and
         (draft is None or visibility_unknown or exact_empty_draft(draft)) and
         (not matches or exact_empty_draft(draft)),
         "continuation-target-draft")
    need(typed(api.request("releases/latest"), id=498859513, tag_name="cafelauncher-web-runner-v0.7.17",
               immutable=True, draft=False, prerelease=False), "continuation-prior-latest")


def dispatch(api, source, env):
    need(SHA.fullmatch(source) and typed(env, GITHUB_ACTIONS="true", RUNNER_ENVIRONMENT="github-hosted", GITHUB_REPOSITORY=REPO,
                                       GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_ACTOR="fabjoncela",
                                       GITHUB_ACTOR_ID="99296979", GITHUB_TRIGGERING_ACTOR="fabjoncela", GITHUB_RUN_ATTEMPT="1",
                                       GITHUB_WORKFLOW_REF=REPO + "/.github/workflows/web-runner-retained-dispatch.yml@refs/heads/main",
                                       CAFE_RUNNER_DISPATCH_ENABLED="true", CAFE_RUNNER_DISPATCH_RECEIPT=RECEIPT), "dispatcher-identity")
    # Public policy metadata prevents implicit creation of an unprotected
    # environment. If anonymous GET is rate-limited/unavailable, use the
    # existing job token for the same GET only; never accept caller evidence.
    # The independently scoped Administration-read credential and actual
    # approval are still mandatory inside the protected transaction.
    def policy_get(path):
        try:
            return api.request(path, public=True)
        except Refused as exc:
            if str(exc) != "provider-read":
                raise
            return api.request(path)
    validate_environment(policy_get("environments/" + ENV),
                         policy_get("environments/" + ENV + "/deployment-branch-policies?per_page=100"))
    ref = api.request("git/ref/heads/main")
    need(typed(ref, ref="refs/heads/main") and typed(ref.get("object"), type="commit", sha=source), "main-source-changed")
    # Fence dispatcher itself too: an uncertain earlier POST may not appear in
    # publisher history yet. Never admit a second request for this fixed lane.
    run_id = env.get("GITHUB_RUN_ID", "")
    need(re.fullmatch(r"[1-9][0-9]{0,18}", run_id), "dispatcher-run")
    own_path = "actions/workflows/web-runner-retained-dispatch.yml/runs?branch=main&event=workflow_dispatch&per_page=100"
    recovery = env.get("CAFE_RUNNER_RECOVERY_FAILED_RUN", "")
    continuation = env.get("CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN", "")
    draft_read_recovery = env.get("CAFE_RUNNER_DRAFT_READ_FAILED_RUN", "")
    need(recovery in ("", str(PRIOR_RUN)) and continuation in ("", str(FAILED_PUBLISH_RUN)) and
         not (recovery and continuation) and draft_read_recovery in ("", str(DRAFT_READ_FAILED_RUN)) and
         (not draft_read_recovery or bool(continuation)), "recovery-reference-refused")
    own = api.request(own_path)
    # Only bounded read-only visibility checks: original first dispatch empty,
    # or the exact known failed run alone before our new current run appears.
    for _ in range(3):
        empty = typed(own, total_count=0) and own.get("workflow_runs") == []
        prior_only = (recovery and typed(own, total_count=1) and type(own.get("workflow_runs")) is list and
                      len(own["workflow_runs"]) == 1 and prior_dispatch_row(own["workflow_runs"][0]))
        both_prior = (continuation and typed(own, total_count=2) and type(own.get("workflow_runs")) is list and
                      len(own["workflow_runs"]) == 2 and sum(prior_dispatch_row(r) for r in own["workflow_runs"]) == 1 and
                      sum(recovery_dispatch_row(r) for r in own["workflow_runs"]) == 1)
        three_prior = (draft_read_recovery and typed(own, total_count=3) and type(own.get("workflow_runs")) is list and
                       len(own["workflow_runs"]) == 3 and sum(prior_dispatch_row(r) for r in own["workflow_runs"]) == 1 and
                       sum(recovery_dispatch_row(r) for r in own["workflow_runs"]) == 1 and
                       sum(draft_read_failed_row(r) for r in own["workflow_runs"]) == 1)
        if not (empty or prior_only or both_prior or three_prior):
            break
        time.sleep(2)
        own = api.request(own_path)
    count = 4 if draft_read_recovery else (3 if continuation else (2 if recovery else 1))
    need(typed(own, total_count=count) and type(own.get("workflow_runs")) is list and
         len(own["workflow_runs"]) == count, "prior-or-uncertain-dispatcher")
    current = [row for row in own["workflow_runs"] if typed(row, id=int(run_id), head_sha=source, head_branch="main",
               run_attempt=1, event="workflow_dispatch", status="in_progress")]
    need(len(current) == 1 and exact_owner(current[0]), "dispatcher-run-actor")
    if recovery or continuation:
        previous = [row for row in own["workflow_runs"] if prior_dispatch_row(row)]
        need(len(previous) == 1 and int(run_id) != PRIOR_RUN, "prior-refusal-history")
        all_own = api.request("actions/workflows/web-runner-retained-dispatch.yml/runs?per_page=100")
        need(typed(all_own, total_count=count) and type(all_own.get("workflow_runs")) is list and
             len(all_own["workflow_runs"]) == count and
             sum(prior_dispatch_row(r) for r in all_own["workflow_runs"]) == 1 and
             sum(typed(r, id=int(run_id), head_sha=source, head_branch="main", run_attempt=1,
                       event="workflow_dispatch", status="in_progress") and exact_owner(r)
                 for r in all_own["workflow_runs"]) == 1, "prior-refusal-history")
        if continuation:
            recovered = [row for row in own["workflow_runs"] if recovery_dispatch_row(row)]
            need(len(recovered) == 1 and sum(recovery_dispatch_row(r) for r in all_own["workflow_runs"]) == 1 and
                 int(run_id) not in (PRIOR_RUN, RECOVERY_RUN), "continuation-dispatch-history")
        if draft_read_recovery:
            read_refused = [row for row in own["workflow_runs"] if draft_read_failed_row(row)]
            need(len(read_refused) == 1 and sum(draft_read_failed_row(r) for r in all_own["workflow_runs"]) == 1 and
                 int(run_id) != DRAFT_READ_FAILED_RUN, "draft-read-failure-history")
            verify_draft_read_refusal(api, read_refused[0], source)
        verify_prior_refusal(api, previous[0], source, continuation=bool(continuation))
    # Exact workflow is newly dedicated to fixed receipt .18. Any prior run,
    # including cancelled/failed/uncertain, closes the one-shot dispatch lane.
    history = api.request("actions/workflows/" + WORKFLOW + "/runs?branch=main&event=workflow_dispatch&per_page=100")
    if continuation:
        all_child = api.request("actions/workflows/" + WORKFLOW + "/runs?per_page=100")
        need(all(typed(h, total_count=1) and type(h.get("workflow_runs")) is list and len(h["workflow_runs"]) == 1 and
                 failed_publish_row(h["workflow_runs"][0]) for h in (history, all_child)), "continuation-child-history")
        verify_partial_failure(api, recovered[0], history["workflow_runs"][0], source, draft_read_recovery=bool(draft_read_recovery))
    else:
        need(typed(history, total_count=0) and history.get("workflow_runs") == [], "prior-or-uncertain-dispatch")
        if recovery:
            history = api.request("actions/workflows/" + WORKFLOW + "/runs?per_page=100")
            need(typed(history, total_count=0) and history.get("workflow_runs") == [], "prior-or-uncertain-dispatch")
    ref = api.request("git/ref/heads/main")
    need(typed(ref, ref="refs/heads/main") and typed(ref.get("object"), type="commit", sha=source), "main-source-changed")
    inputs = {"expected_publisher_source": source, "receipt_sha256": RECEIPT}
    if continuation:
        inputs["continuation_failed_publish_run"] = str(FAILED_PUBLISH_RUN)
    api.request("actions/workflows/" + WORKFLOW + "/dispatches", {"ref": "main", "inputs": inputs})


def main():
    try:
        dispatch(Api(os.environ.get("GH_TOKEN")), os.environ.get("GITHUB_SHA", ""), dict(os.environ))
    except (Refused, ValueError, TypeError, KeyError) as exc:
        print("Runner dispatch refused: " + (str(exc) if type(exc) is Refused else "invalid-input"))
        return 1
    print("Exact .18 protected workflow dispatch acknowledged; no release or reviewer approval inferred.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
