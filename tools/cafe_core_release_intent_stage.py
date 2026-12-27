"""Stage only a separately approved review plan in the future source PR checkout."""
import argparse
import difflib
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True

from cafe_core_release_intent_prepare import prepare_review_intent, _git, _text
from cafe_routine_releases import GitHub, PLAN

HEX = re.compile(r"[a-f0-9]{64}\Z")


def _canonical_review_sha(result):
    raw = json.dumps(result, separators=(",", ":"), ensure_ascii=True, sort_keys=True) + "\n"
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def _plan_patch(repo, intent, base, source):
    # Existing plan is tracked in both exact trees, not an untrusted symlink,
    # executable, renamed path or caller-controlled file.
    for commit in (base, source):
        entry = _text(repo, "ls-tree", commit, "--", PLAN)
        if not re.fullmatch(r"100644 blob [a-f0-9]{40}\t" + re.escape(PLAN), entry):
            raise ValueError("Exact ordinary tracked plan required")
    target = Path(repo).resolve() / PLAN
    if target.resolve() != target or not target.is_file():
        raise ValueError("Exact local plan path required")
    old = _git(repo, "show", f"{source}:{PLAN}")
    new = intent["planUtf8"].encode("utf-8")
    if (hashlib.sha256(old).hexdigest() != intent["existingPlanSha256"]
            or hashlib.sha256(new).hexdigest() != intent["planSha256"]
            or old == new or not old.endswith(b"\n") or b"\r" in old or b"\x00" in old):
        raise ValueError("Unexpected committed plan bytes")
    old_sha = _text(repo, "rev-parse", f"{source}:{PLAN}")
    patch = (
        f"diff --git a/{PLAN} b/{PLAN}\n"
        + f"index {old_sha}..{_blob_sha(new)} 100644\n"
        + "".join(difflib.unified_diff(old.decode("utf-8").splitlines(keepends=True),
             new.decode("utf-8").splitlines(keepends=True),
             fromfile="a/" + PLAN, tofile="b/" + PLAN, n=1000))
    )
    return patch.encode("utf-8"), new


def _blob_sha(data):
    # Git uses SHA-1 for this repository's blob identity. Approval and exact
    # plan contents additionally use SHA-256, independent of the blob ID.
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def _apply(repo, patch, *, check):
    # Do not use force, 3-way merge, rejects, context relaxation, git add or
    # checkout. --index validates both worktree and index and locks the index.
    args = ["git", "--no-optional-locks", "-C", str(repo), "apply", "--index", "--whitespace=error"]
    if check:
        args.append("--check")
    subprocess.run([*args, "-"], input=patch, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, check=True, timeout=30)


def stage_review_intent(api, repo, *, version, base, source, pr_number,
                        approved_intent_sha256, stage_exact_plan):
    """Only owner-approved exact plan bytes may enter the *local* PR index.

    The digest identifies the separately reviewed proposal; it is not owner
    authentication or release permission. The caller must obtain owner approval
    before invoking this explicit local mutation.
    """
    if stage_exact_plan is not True or not isinstance(approved_intent_sha256, str) or not HEX.fullmatch(approved_intent_sha256):
        raise ValueError("Separately approved exact intent SHA-256 required")
    repo = Path(repo).resolve()
    args = dict(version=version, base=base, source=source, pr_number=pr_number)
    intent = prepare_review_intent(api, repo, **args)
    if _canonical_review_sha(intent) != approved_intent_sha256:
        raise ValueError("Review digest differs from approved intent")
    patch, new = _plan_patch(repo, intent, base, source)
    _apply(repo, patch, check=True)
    # Full second remote and local preflight after patch validation. Git apply
    # itself requires the exact existing worktree/index plan immediately before
    # applying. No rollback or forced retry after an uncertain concurrent edit.
    if prepare_review_intent(api, repo, **args) != intent:
        raise ValueError("Reviewed intent changed before local stage")
    _apply(repo, patch, check=False)
    # Read back the exact single local staged path and bytes. If another editor
    # or Git command races the operation, retain evidence and stop, never commit
    # or try to restore/overwrite unknown state.
    if (_text(repo, "rev-parse", "HEAD") != source
            or _git(repo, "diff", "--cached", "--name-only", "-z") != PLAN.encode() + b"\0"
            or _git(repo, "diff", "--name-only", "-z")
            or _git(repo, "ls-files", "--others", "--exclude-standard", "-z")
            or _git(repo, "show", ":" + PLAN) != new):
        raise ValueError("Local staging readback differs; stop and inspect")
    return {
        "status": "CorePlanStagedLocallyReviewOnlyNotCommitted",
        "schema": 1, "sourcePr": pr_number, "source": source,
        "approvedIntentSha256": approved_intent_sha256,
        "planSha256": intent["planSha256"],
        "path": PLAN,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--base", required=True)
    parser.add_argument("--source", required=True)
    parser.add_argument("--pr-number", type=int, required=True)
    parser.add_argument("--approved-intent-sha256", required=True)
    parser.add_argument("--stage-exact-plan", action="store_true")
    args = parser.parse_args(argv)
    try:
        result = stage_review_intent(GitHub(os.environ.get("GH_TOKEN"), args.base),
            args.repo, version=args.version, base=args.base, source=args.source,
            pr_number=args.pr_number, approved_intent_sha256=args.approved_intent_sha256,
            stage_exact_plan=args.stage_exact_plan)
        print(json.dumps(result, separators=(",", ":"), sort_keys=True))
        return 0
    except (ValueError, TypeError, KeyError, OSError, subprocess.SubprocessError):
        print("Core plan staging refused or unconfirmed. Inspect exact local state before any new action.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
