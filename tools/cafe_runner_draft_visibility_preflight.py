# Genuine same-token preflight of the exact retained .18 dispatcher guards.
# This entry point never invokes dispatch() or supplies release authority.
import os
import re
import cafe_runner_protected_dispatch as d
import cafe_runner_dispatch_read_diagnostic as diagnostic

WORKFLOW = ".github/workflows/web-runner-draft-visibility-preflight.yml"
CONFIRM = "preflight-runner-52417855621-read-only"
OWN = "actions/workflows/web-runner-retained-dispatch.yml/runs"
CHILD = "actions/workflows/" + d.WORKFLOW + "/runs"
FILTERED = "?branch=main&event=workflow_dispatch&per_page=100"
ALL = "?per_page=100"
DRAFT = f"releases/{d.CONTINUATION_DRAFT}"
INVENTORY = "releases?per_page=100&page=1"


def identity(e):
    fixed = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
             "GITHUB_REPOSITORY": d.REPO, "GITHUB_REF": "refs/heads/main",
             "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_ACTOR": "fabjoncela",
             "GITHUB_ACTOR_ID": "99296979", "GITHUB_TRIGGERING_ACTOR": "fabjoncela",
             "GITHUB_RUN_ATTEMPT": "1",
             "GITHUB_WORKFLOW_REF": d.REPO + "/" + WORKFLOW + "@refs/heads/main",
             "CAFE_RUNNER_PREFLIGHT_CONFIRM": CONFIRM}
    source = e.get("GITHUB_SHA", "")
    return (all(e.get(k) == v for k,v in fixed.items()) and
            d.SHA.fullmatch(source) is not None and e.get("CAFE_RUNNER_PREFLIGHT_SOURCE") == source and
            re.fullmatch(r"[1-9][0-9]{0,18}", e.get("GITHUB_RUN_ID", "")) is not None)


class ReadOnlyApi:
    """Closed GET adapter, even if an accidentally supplied caller requests POST."""
    def __init__(self, token, source):
        d.need(d.SHA.fullmatch(source) is not None, "preflight-source")
        self.api = d.Api(token)
        self.allowed = {r[1] for r in diagnostic.ROWS}
        self.allowed.update(f"compare/{prior}...{source}" for prior in
                            (d.CANDIDATE_SOURCE,d.RECOVERY_SOURCE,d.DRAFT_READ_FAILED_SOURCE))
        self.allowed.update(f"contents/{path}?ref={source}" for path in d.CANDIDATE_BLOBS)
        self.allowed.update(f"contents/{path}?ref={d.DRAFT_READ_FAILED_SOURCE}" for path in d.DRAFT_READ_FAILED_BLOBS)
        self.allowed.update((f"actions/runs/{d.DRAFT_READ_FAILED_RUN}",
                             f"actions/runs/{d.DRAFT_READ_FAILED_RUN}/attempts/1/jobs?per_page=100"))
        self.inventory = self.draft = "not-read"

    def request(self, path, data=None, *, public=False, missing=False):
        d.need(data is None and path in self.allowed, "preflight-get-only")
        row = self.api.request(path, public=public, missing=missing)
        if path == INVENTORY:
            d.need(type(row) is list, "preflight-inventory-root")
            matches = [r for r in row if type(r) is dict and
                       (r.get("id") == d.CONTINUATION_DRAFT or r.get("tag_name") == d.TARGET_TAG)]
            self.inventory = ("no-visible-target" if not matches else
                              "exact-visible-target" if len(matches) == 1 and d.exact_empty_draft(matches[0])
                              else "contradictory-target")
        if path == DRAFT:
            self.draft = ("visibility-unavailable-403" if row is d.DRAFT_VISIBILITY_UNAVAILABLE else
                          "not-visible-404" if row is None else
                          "exact-visible-draft" if d.exact_empty_draft(row) else "contradictory-draft")
        return row

    def prior_refusal_log(self):
        return self.api.prior_refusal_log()

    def fixed_history_log(self, job):
        d.need(type(job) is int and job in (d.PRIOR_JOB, d.RECOVERY_JOB, d.FAILED_PUBLISH_JOB,
                                            d.DRAFT_READ_FAILED_JOB), "preflight-log-path")
        return self.api.fixed_history_log(job)


def closed_history(payload, predicates):
    d.need(d.typed(payload, total_count=len(predicates)) and type(payload.get("workflow_runs")) is list
           and len(payload["workflow_runs"]) == len(predicates)
           and all(sum(predicate(r) for r in payload["workflow_runs"]) == 1 for predicate in predicates),
           "preflight-history")
    return [next(r for r in payload["workflow_runs"] if pred(r)) for pred in predicates]


def preflight(api, source):
    def policy_get(path):
        try:
            return api.request(path, public=True)
        except d.Refused as exc:
            if str(exc) != "provider-read":
                raise
            return api.request(path)
    def main_fence():
        ref = api.request("git/ref/heads/main")
        d.need(d.typed(ref, ref="refs/heads/main") and d.typed(ref.get("object"),type="commit",sha=source),
               "main-source-changed")
    d.validate_environment(policy_get("environments/" + d.ENV),
                           policy_get("environments/" + d.ENV + "/deployment-branch-policies?per_page=100"))
    main_fence()
    predicates = (d.prior_dispatch_row, d.recovery_dispatch_row, d.draft_read_failed_row)
    previous,recovery,read_refused = closed_history(api.request(OWN+FILTERED), predicates)
    closed_history(api.request(OWN+ALL), predicates)
    d.verify_draft_read_refusal(api, read_refused, source)
    d.verify_prior_refusal(api, previous, source, continuation=True)
    failed, = closed_history(api.request(CHILD+FILTERED), (d.failed_publish_row,))
    closed_history(api.request(CHILD+ALL), (d.failed_publish_row,))
    d.verify_partial_failure(api,recovery,failed,source,draft_read_recovery=True)
    main_fence()


def main():
    e = dict(os.environ)
    if not identity(e):
        print("PREFLIGHT-IDENTITY-REFUSED")
        return 1
    try:
        api = ReadOnlyApi(e.get("GH_TOKEN"), e["GITHUB_SHA"])
        preflight(api,e["GITHUB_SHA"])
    except d.Refused as exc:
        # All shared guard categories are fixed source constants, never response
        # content. Restrict the observable vocabulary to a closed token.
        category = str(exc)
        print("PREFLIGHT-REFUSED", category if re.fullmatch(r"[a-z-]{1,64}", category) else "unknown")
        return 1
    except (ValueError,TypeError,KeyError):
        print("PREFLIGHT-REFUSED invalid-shape")
        return 1
    print("PREFLIGHT-INVENTORY",api.inventory)
    print("PREFLIGHT-NUMERIC-DRAFT",api.draft)
    print("PREFLIGHT-EXACT-HISTORICAL-GUARDS-PASSED-NO-DISPATCH-NO-AUTHORITY")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
