# Fixed hosted read-only reproduction of the closed Runner dispatcher provider
# reads. This file has no release, credential, approval or dispatch write route.
import hashlib
import json
import os
import re
import subprocess
import urllib.error
import urllib.request

REPO = "fabjoncela/Cs-script"
API = "https://api.github.com/repos/" + REPO + "/"
CONFIRM = "diagnose-runner-52417855621-read-only"
FAILED_SOURCE = "2d2a0769ef0911740f3ba3e132a40164c5167af7"
INITIAL_SOURCE = "26e4c4a9ee930d570d8fe572b03402167e3b5686"
RECOVERY_SOURCE = "cfcaed314b24f11dd67ec779273ef57afad10a2d"
CANDIDATE_SOURCE = "2df77962b8e6b7b1b349ca9014953e39a7f3c773"
ENVIRONMENT = "cafe-web-runner-production"
WORKFLOW = ".github/workflows/web-runner-provider-read-diagnostic.yml"
CAP = 2 * 1024 * 1024
# Label, fixed read path, expected JSON root, anonymous.
ROWS = (
    ("policy-public", "environments/" + ENVIRONMENT, dict, True),
    ("policy-authenticated", "environments/" + ENVIRONMENT, dict, False),
    ("branch-public", "environments/" + ENVIRONMENT + "/deployment-branch-policies?per_page=100", dict, True),
    ("branch-authenticated", "environments/" + ENVIRONMENT + "/deployment-branch-policies?per_page=100", dict, False),
    ("main", "git/ref/heads/main", dict, False),
    ("owner-dispatch-filtered", "actions/workflows/web-runner-retained-dispatch.yml/runs?branch=main&event=workflow_dispatch&per_page=100", dict, False),
    ("owner-dispatch-all", "actions/workflows/web-runner-retained-dispatch.yml/runs?per_page=100", dict, False),
    ("initial-run", "actions/runs/52411996350", dict, False),
    ("initial-job", "actions/runs/52411996350/attempts/1/jobs?per_page=100", dict, False),
    ("initial-dispatch-source", "contents/tools/cafe_runner_protected_dispatch.py?ref=" + INITIAL_SOURCE, dict, False),
    ("initial-workflow-source", "contents/.github/workflows/web-runner-retained-dispatch.yml?ref=" + INITIAL_SOURCE, dict, False),
    ("candidate-compare", "compare/" + CANDIDATE_SOURCE + "..." + FAILED_SOURCE, dict, False),
    ("candidate-runner-source", "contents/web-runner/CafeLauncherWebRunner.cs?ref=" + FAILED_SOURCE, dict, False),
    ("candidate-manifest-source", "contents/web-runner/CafeLauncherWebRunner.manifest?ref=" + FAILED_SOURCE, dict, False),
    ("candidate-build-source", "contents/web-runner/Build-WebRunner.ps1?ref=" + FAILED_SOURCE, dict, False),
    ("candidate-run", "actions/runs/52159625225", dict, False),
    ("candidate-artifact", "actions/artifacts/17996340348", dict, False),
    ("candidate-inventory", "actions/runs/52159625225/artifacts?per_page=100", dict, False),
    ("child-filtered", "actions/workflows/web-runner-retained-publish.yml/runs?branch=main&event=workflow_dispatch&per_page=100", dict, False),
    ("child-all", "actions/workflows/web-runner-retained-publish.yml/runs?per_page=100", dict, False),
    ("continuation-compare", "compare/" + RECOVERY_SOURCE + "..." + FAILED_SOURCE, dict, False),
    ("recovery-run", "actions/runs/52413777578", dict, False),
    ("failed-publisher-run", "actions/runs/52413818344", dict, False),
    ("recovery-job", "actions/runs/52413777578/attempts/1/jobs?per_page=100", dict, False),
    ("failed-publisher-job", "actions/runs/52413818344/attempts/1/jobs?per_page=100", dict, False),
    ("failed-publisher-approval", "actions/runs/52413818344/approvals", list, False),
    ("recovery-dispatch-source", "contents/tools/cafe_runner_protected_dispatch.py?ref=" + RECOVERY_SOURCE, dict, False),
    ("recovery-workflow-source", "contents/.github/workflows/web-runner-retained-dispatch.yml?ref=" + RECOVERY_SOURCE, dict, False),
    ("recovery-publisher-workflow-source", "contents/.github/workflows/web-runner-retained-publish.yml?ref=" + RECOVERY_SOURCE, dict, False),
    ("recovery-publisher-native-source", "contents/web-runner/retained-publisher/CafeRunnerNativePublisherReview.psm1?ref=" + RECOVERY_SOURCE, dict, False),
    ("original-target-tag", "git/ref/tags/cafelauncher-web-runner-v0.7.18", dict, False),
    ("available-release-inventory", "releases?per_page=100&page=1", list, False),
    ("private-draft-numeric", "releases/501645908", dict, False),
    ("latest", "releases/latest", dict, False),
)
LOGS = (
    ("initial-log", 162126804112, 16568, "969d7bcde7067c47b08971daf1b90787fc0eca9f6f8cd5f3145ee8201926c508"),
    ("recovery-log", 162132057494, 16606, "3fab0d8b860706d9cae0ebc815cfdee808a34bff4e2c71a82f16eb0210f21a0e"),
    ("failed-publisher-log", 162132193494, 17653, "07b5a1d0dd61c81de17e8cc406a53290703503d3a6489e8ed4fde1a5e6dcfec2"),
)


class RedirectRefused(Exception):
    pass


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise RedirectRefused()


def unique(pairs):
    row = {}
    folded = set()
    for key, value in pairs:
        if key.casefold() in folded:
            raise ValueError("duplicate")
        folded.add(key.casefold())
        row[key] = value
    return row


def identity(e):
    fixed = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_REPOSITORY": REPO,
             "GITHUB_REF": "refs/heads/main", "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_ACTOR": "fabjoncela",
             "GITHUB_ACTOR_ID": "99296979", "GITHUB_TRIGGERING_ACTOR": "fabjoncela", "GITHUB_RUN_ATTEMPT": "1",
             "GITHUB_WORKFLOW_REF": REPO + "/" + WORKFLOW + "@refs/heads/main", "CAFE_RUNNER_DIAGNOSTIC_CONFIRM": CONFIRM}
    source = e.get("GITHUB_SHA", "")
    token = e.get("GH_TOKEN", "")
    return (all(e.get(k) == v for k, v in fixed.items()) and
            re.fullmatch(r"[a-f0-9]{40}", source) is not None and e.get("CAFE_RUNNER_DIAGNOSTIC_SOURCE") == source and
            re.fullmatch(r"[1-9][0-9]{0,18}", e.get("GITHUB_RUN_ID", "")) is not None and
            isinstance(token, str) and 20 <= len(token) <= 4096 and not any(c.isspace() for c in token))


def get_status(opener, row, token):
    # The only allowed destinations are the exact compiled-in read labels.
    if row not in ROWS:
        return "REFUSED-LABEL"
    _, path, root, public = row
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "CafeRunner018Dispatcher",
               "X-GitHub-Api-Version": "2022-11-28"}
    if not public:
        headers["Authorization"] = "Bearer " + token
    try:
        with opener.open(urllib.request.Request(API + path, headers=headers, method="GET"), timeout=20) as response:
            status = response.status
            if type(status) is not int or not 100 <= status <= 599:
                return "INVALID-STATUS"
            if status != 200:
                return "HTTP-" + str(status)
            raw = response.read(CAP + 1)
            if len(raw) > CAP:
                return "HTTP-200-SIZE-REFUSED"
            try:
                parsed = json.loads(raw.decode("utf-8"), object_pairs_hook=unique,
                                    parse_constant=lambda _: (_ for _ in ()).throw(ValueError("constant")))
            except (ValueError, UnicodeError, RecursionError):
                return "HTTP-200-JSON-REFUSED"
            return "HTTP-200-EXPECTED-ROOT" if type(parsed) is root else "HTTP-200-ROOT-REFUSED"
    except urllib.error.HTTPError as exc:
        code = exc.code
        return "HTTP-" + str(code) if type(code) is int and 100 <= code <= 599 else "INVALID-STATUS"
    except RedirectRefused:
        return "REDIRECT-REFUSED"
    except (OSError, ValueError, UnicodeError, RecursionError):
        return "TRANSPORT-REFUSED"


def log_status(row, token):
    # Same fixed CLI read semantics as the production dispatcher, but output
    # only closed match/mismatch/refused labels; no log content or stderr.
    if row not in LOGS:
        return "REFUSED-LABEL"
    _, job, length, digest = row
    env = dict(os.environ, GH_TOKEN=token, GH_HOST="github.com", GH_PROMPT_DISABLED="1", GH_PAGER="cat",
               GH_NO_UPDATE_NOTIFIER="1")
    for alternate in ("GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"):
        env.pop(alternate, None)
    try:
        p = subprocess.run(["gh", "api", "--hostname", "github.com", "--allow-escape-sequences",
                            f"repos/{REPO}/actions/jobs/{job}/logs"], env=env, stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, timeout=20, check=False)
    except (OSError, subprocess.SubprocessError):
        return "CLI-REFUSED"
    if p.returncode != 0:
        return "CLI-REFUSED"
    return "EXACT-PIN" if len(p.stdout) == length and hashlib.sha256(p.stdout).hexdigest() == digest else "PIN-REFUSED"


def main():
    e = dict(os.environ)
    if not identity(e):
        print("DIAGNOSTIC-IDENTITY-REFUSED")
        return 1
    token = e["GH_TOKEN"]
    opener = urllib.request.build_opener(NoRedirect())
    for row in ROWS:
        print("READ", row[0], get_status(opener, row, token), flush=True)
    for row in LOGS:
        print("READ", row[0], log_status(row, token), flush=True)
    # Completion labels record observations, not successful reads or authority.
    print("DIAGNOSTIC-COMPLETE", len(ROWS) + len(LOGS), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
