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
from cafe_routine_releases import GitHub, PLAN, ROUTINE_BOTH_INTENT, unique_object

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


def _routine_intent_patch(repo,intent,base,source):
    path=ROUTINE_BOTH_INTENT
    target=Path(repo).resolve()/path
    if target.resolve()!=target or not target.parent.is_dir():
        raise ValueError("Exact local routine intent path required")
    base_entry=_text(repo,"ls-tree",base,"--",path)
    source_entry=_text(repo,"ls-tree",source,"--",path)
    if base_entry!=source_entry:
        raise ValueError("Source already changed the routine intent file")
    new=(json.dumps(intent["proposal"],sort_keys=True,separators=(",",":"),ensure_ascii=True)+"\n").encode("utf-8")
    if not base_entry:
        if target.exists() or target.is_symlink():
            raise ValueError("Unexpected local routine intent destination")
        header=f"diff --git a/{path} b/{path}\nnew file mode 100644\nindex {'0'*40}..{_blob_sha(new)}\n"
        old=b""; fromfile="/dev/null"
    else:
        if not re.fullmatch(r"100644 blob [a-f0-9]{40}\t"+re.escape(path),base_entry) or not target.is_file():
            raise ValueError("Exact ordinary prior intent file required")
        old=_git(repo,"show",f"{source}:{path}")
        previous=json.loads(old.decode("utf-8"),object_pairs_hook=unique_object)
        if (type(previous) is not dict or set(previous)!={"status","schema","base","plan","prior"}
                or previous["status"]!="CorePlanProposalReviewOnly" or type(previous["schema"]) is not int
                or previous["schema"]!=1 or not old.endswith(b"\n") or b"\r" in old or b"\x00" in old or old==new):
            raise ValueError("Prior routine intent bytes differ")
        header=f"diff --git a/{path} b/{path}\nindex {_blob_sha(old)}..{_blob_sha(new)} 100644\n"
        fromfile="a/"+path
    patch=header+"".join(difflib.unified_diff(old.decode("utf-8").splitlines(keepends=True),
        new.decode("utf-8").splitlines(keepends=True),fromfile=fromfile,tofile="b/"+path,n=1000))
    return patch.encode("utf-8"),new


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
                        approved_intent_sha256, stage_exact_plan, stage_routine_both_intent=False):
    """Only owner-approved exact plan bytes may enter the *local* PR index.

    The digest identifies the separately reviewed proposal; it is not owner
    authentication or release permission. The caller must obtain owner approval
    before invoking this explicit local mutation.
    """
    if (stage_exact_plan is not True or type(stage_routine_both_intent) is not bool
            or not isinstance(approved_intent_sha256,str) or not HEX.fullmatch(approved_intent_sha256)):
        raise ValueError("Separately approved exact intent SHA-256 required")
    repo = Path(repo).resolve()
    args = dict(version=version, base=base, source=source, pr_number=pr_number)
    intent = prepare_review_intent(api, repo, **args)
    if _canonical_review_sha(intent) != approved_intent_sha256:
        raise ValueError("Review digest differs from approved intent")
    patch, new = _plan_patch(repo, intent, base, source)
    staged={PLAN:new}
    if stage_routine_both_intent:
        intent_patch,intent_bytes=_routine_intent_patch(repo,intent,base,source)
        patch+=intent_patch
        staged[ROUTINE_BOTH_INTENT]=intent_bytes
    _apply(repo, patch, check=True)
    # Full second remote and local preflight after patch validation. Git apply
    # itself requires the exact existing worktree/index plan immediately before
    # applying. No rollback or forced retry after an uncertain concurrent edit.
    if prepare_review_intent(api,repo,**args)!=intent:
        raise ValueError("Reviewed intent changed before local stage")
    if stage_routine_both_intent and _routine_intent_patch(repo,intent,base,source)!=(intent_patch,intent_bytes):
        raise ValueError("Routine intent destination changed before local stage")
    _apply(repo,patch,check=False)
    # Read back the exact single local staged path and bytes. If another editor
    # or Git command races the operation, retain evidence and stop, never commit
    # or try to restore/overwrite unknown state.
    if (_text(repo, "rev-parse", "HEAD") != source
            or _git(repo,"diff","--cached","--name-only","-z")!=b"".join(p.encode()+b"\0" for p in sorted(staged))
            or _git(repo,"diff","--name-only","-z")
            or _git(repo,"ls-files","--others","--exclude-standard","-z")
            or any(_git(repo,"show",":"+path)!=content for path,content in staged.items())):
        raise ValueError("Local staging readback differs; stop and inspect")
    result = {
        "status": "CorePlanStagedLocallyReviewOnlyNotCommitted",
        "schema": 1, "sourcePr": pr_number, "source": source,
        "approvedIntentSha256": approved_intent_sha256,
        "planSha256": intent["planSha256"],
        "path": PLAN,
    }
    if stage_routine_both_intent:
        result.update(status="CorePlanAndRoutineBothIntentStagedLocallyReviewOnlyNotCommitted",
            routineIntentPath=ROUTINE_BOTH_INTENT,routineIntentSha256=hashlib.sha256(intent_bytes).hexdigest())
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--base", required=True)
    parser.add_argument("--source", required=True)
    parser.add_argument("--pr-number", type=int, required=True)
    parser.add_argument("--approved-intent-sha256", required=True)
    parser.add_argument("--stage-exact-plan", action="store_true")
    parser.add_argument("--stage-routine-both-intent", action="store_true")
    args = parser.parse_args(argv)
    try:
        result = stage_review_intent(GitHub(os.environ.get("GH_TOKEN"), args.base),
            args.repo, version=args.version, base=args.base, source=args.source,
            pr_number=args.pr_number, approved_intent_sha256=args.approved_intent_sha256,
            stage_exact_plan=args.stage_exact_plan,stage_routine_both_intent=args.stage_routine_both_intent)
        print(json.dumps(result, separators=(",", ":"), sort_keys=True))
        return 0
    except (ValueError, TypeError, KeyError, OSError, subprocess.SubprocessError):
        print("Core plan staging refused or unconfirmed. Inspect exact local state before any new action.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
