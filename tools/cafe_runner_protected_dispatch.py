"""Owner-only exact .18 dispatch. No contents/release/secret write authority."""
import json
import os
import re
import time
import urllib.error
import urllib.request

REPO = "fabjoncela/Cs-script"
API = "https://api.github.com/repos/" + REPO + "/"
RECEIPT = "e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd"
WORKFLOW = "web-runner-retained-publish.yml"
ENV = "cafe-web-runner-production"
SHA = re.compile(r"[a-f0-9]{40}\Z")


class Refused(Exception):
    pass


def need(ok, stage):
    if not ok:
        raise Refused(stage)


def typed(row, **expected):
    return type(row) is dict and all(type(row.get(k)) is type(v) and row[k] == v for k, v in expected.items())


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

    def request(self, path, data=None, *, public=False):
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
        except (OSError, ValueError, UnicodeError, RecursionError):
            raise Refused("dispatch-response-uncertain" if method == "POST" else "provider-read") from None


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
    own = api.request(own_path)
    # Normal provider list visibility may lag our just-started job. Only a
    # positively empty exact inventory permits a bounded read-only recheck.
    for _ in range(3):
        if not (typed(own, total_count=0) and own.get("workflow_runs") == []):
            break
        time.sleep(2)
        own = api.request(own_path)
    need(typed(own, total_count=1) and type(own.get("workflow_runs")) is list and len(own["workflow_runs"]) == 1 and
         typed(own["workflow_runs"][0], id=int(run_id), head_sha=source, head_branch="main", run_attempt=1,
               event="workflow_dispatch", status="in_progress"), "prior-or-uncertain-dispatcher")
    row = own["workflow_runs"][0]
    need(typed(row.get("actor"), login="fabjoncela", id=99296979) and
         typed(row.get("triggering_actor"), login="fabjoncela", id=99296979), "dispatcher-run-actor")
    # Exact workflow is newly dedicated to fixed receipt .18. Any prior run,
    # including cancelled/failed/uncertain, closes the one-shot dispatch lane.
    history = api.request("actions/workflows/" + WORKFLOW + "/runs?branch=main&event=workflow_dispatch&per_page=100")
    need(typed(history, total_count=0) and history.get("workflow_runs") == [], "prior-or-uncertain-dispatch")
    ref = api.request("git/ref/heads/main")
    need(typed(ref, ref="refs/heads/main") and typed(ref.get("object"), type="commit", sha=source), "main-source-changed")
    api.request("actions/workflows/" + WORKFLOW + "/dispatches", {"ref": "main", "inputs": {"expected_publisher_source": source, "receipt_sha256": RECEIPT}})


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
