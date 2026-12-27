"""Review-only Core release intent presenter. No plan file writes or dispatch."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

# The command must not write import caches into the reviewed source checkout.
sys.dont_write_bytecode = True

from cafe_core_plan_sync_review import initial_plan_proposal, checked_version
from cafe_routine_releases import GitHub, PLAN, REPO, SHA, parse_plan


class ReadOnlyReview:
    """Expose only the fixed existing GitHub reader operations."""
    def __init__(self, api):
        self._api = api
        self.expected_head = api.expected_head

    def get(self, endpoint, missing=False):
        return self._api.get(endpoint, missing=missing)

    def pages(self, endpoint, field, **query):
        return self._api.pages(endpoint, field, **query)

    def assert_plan_current(self):
        return self._api.assert_plan_current()


def _git(repo, *args):
    return subprocess.check_output(
        ["git", "--no-optional-locks", "-C", str(repo), *args],
        stderr=subprocess.DEVNULL,
        timeout=30,
    )


def _text(repo, *args):
    return _git(repo, *args).decode("utf-8").strip()


def _source_snapshot(repo, base, source):
    """Refuse dirty/switching source and an already edited routine plan."""
    repo = Path(repo).resolve()
    if Path(_text(repo, "rev-parse", "--show-toplevel")).resolve() != repo:
        raise ValueError("Exact source repository root required")
    if _text(repo, "rev-parse", "HEAD") != source:
        raise ValueError("Local source HEAD differs")
    if _git(repo, "status", "--porcelain=v1", "--untracked-files=all"):
        raise ValueError("Source checkout is not clean")
    ancestry = _text(repo, "rev-list", "--first-parent", "--max-count=1000", source).splitlines()
    if base not in ancestry[1:]:
        raise ValueError("Reviewed base is not a bounded first-parent ancestor")
    prior_plan = _git(repo, "show", f"{base}:{PLAN}")
    if _git(repo, "show", f"{source}:{PLAN}") != prior_plan:
        raise ValueError("Source already changed the routine plan")
    parse_plan(prior_plan.decode("utf-8"))
    tree = _text(repo, "rev-parse", source + "^{tree}")
    if not SHA.fullmatch(tree):
        raise ValueError("Invalid source tree")
    return tree, hashlib.sha256(prior_plan).hexdigest()


def _review_pr(api, pr_number, base, source):
    """Require a current open same-repository source PR, not an arbitrary ref."""
    row = api.get(f"pulls/{pr_number}")
    if (type(row.get("number")) is not int or row["number"] != pr_number
            or row.get("state") != "open" or row.get("merged") is not False
            or row["base"]["repo"]["full_name"] != REPO
            or row["head"]["repo"]["full_name"] != REPO
            or row["base"]["ref"] != "main" or row["base"]["sha"] != base
            or not isinstance(row["head"]["ref"], str) or not row["head"]["ref"]
            or row["head"]["ref"] == "main" or row["head"]["sha"] != source):
        raise ValueError("Exact current source PR required")
    return row["head"]["ref"]


def prepare_review_intent(api, repo, *, version, base, source, pr_number):
    """Generate plan bytes and review evidence only; no release authority."""
    if (not isinstance(base, str) or not SHA.fullmatch(base)
            or not isinstance(source, str) or not SHA.fullmatch(source) or base == source
            or type(pr_number) is not int or not 0 < pr_number < 2**31):
        raise ValueError("Exact source, base and PR coordinates required")
    checked_version(version)
    api = ReadOnlyReview(api)
    api.assert_plan_current()
    ref = _review_pr(api, pr_number, base, source)
    snapshot = _source_snapshot(repo, base, source)
    proposal = initial_plan_proposal(api, version, base)
    # Re-observe independently to reject changes of prior release, new tags,
    # source branch, source checkout or main during this review.
    if initial_plan_proposal(api, version, base) != proposal:
        raise ValueError("Core release evidence changed during review")
    if _review_pr(api, pr_number, base, source) != ref:
        raise ValueError("Source PR ref changed during review")
    if _source_snapshot(repo, base, source) != snapshot:
        raise ValueError("Local reviewed source changed during review")
    api.assert_plan_current()
    plan = json.dumps(proposal["plan"], separators=(",", ":"), ensure_ascii=True) + "\n"
    if parse_plan(plan) != ("Core", version):
        raise ValueError("Unexpected plan serialization")
    return {
        "status": "CoreSourceIntentReviewOnlyNeedsSeparatePlanApproval",
        "schema": 1, "repository": REPO, "sourcePr": pr_number,
        "source": source, "sourceTree": snapshot[0],
        "existingPlanSha256": snapshot[1],
        "planUtf8": plan, "planSha256": hashlib.sha256(plan.encode("utf-8")).hexdigest(),
        "proposal": proposal,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, help="Exact clean checkout root of the intended source PR")
    parser.add_argument("--version", required=True, help="Explicit owner-selected managed Core version")
    parser.add_argument("--base", required=True, help="Exact independently reviewed current main SHA")
    parser.add_argument("--source", required=True, help="Exact independently reviewed source PR head SHA")
    parser.add_argument("--pr-number", required=True, type=int)
    args = parser.parse_args(argv)
    try:
        # Use the existing fixed-repository read transport. Do not pass a token
        # in a command argument, read any other credentials, or print errors.
        result = prepare_review_intent(GitHub(os.environ.get("GH_TOKEN"), args.base),
            args.repo, version=args.version, base=args.base, source=args.source,
            pr_number=args.pr_number)
        print(json.dumps(result, separators=(",", ":"), ensure_ascii=True, sort_keys=True))
        return 0
    except (ValueError, KeyError, TypeError, OSError, UnicodeError, subprocess.SubprocessError):
        print("Core release intent review refused; recheck exact reviewed source and release evidence.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
