"""Conservative PR-only planner for the CafeLauncher syntax workflow."""
import json
import os
from pathlib import Path
import re
import subprocess

# Allow only modifications of these known, non-runtime prose files.
# New documents, policy, release/proof docs, and all other paths use full CI.
DOCS = {b"README.md", b"context.md", b"docs/CAFE-MAINTENANCE.md",
        b"docs/CSHARP-MIGRATION.md"}
SHA = re.compile(r"[0-9a-f]{40}")
RAW = re.compile(rb":100644 100644 ([0-9a-f]{40}) ([0-9a-f]{40}) M")
GENERATED = {
    b"README.md": (b"LAUNCHER RELEASE", b"COMPONENT VERSIONS"),
    b"context.md": (b"LAUNCHER STATE",),
}


def generated_unchanged(path, before, after):
    for label in GENERATED.get(path, ()):
        start, end = b"<!-- BEGIN GENERATED " + label + b" -->", b"<!-- END GENERATED " + label + b" -->"
        pattern = re.compile(re.escape(start) + rb".*?" + re.escape(end), re.DOTALL)
        old, new = pattern.findall(before), pattern.findall(after)
        if (before.count(start) != 1 or before.count(end) != 1
                or after.count(start) != 1 or after.count(end) != 1
                or len(old) != 1 or old != new):
            return False
    return True


def git(*args):
    return subprocess.check_output(["git", *args], stderr=subprocess.DEVNULL)


def only_docs(raw, verify_generated=False):
    fields = raw.split(b"\0")
    if fields[-1:] != [b""] or len(fields) < 3 or len(fields) % 2 != 1:
        return False
    seen = set()
    for meta, path in zip(fields[0:-1:2], fields[1:-1:2]):
        match = RAW.fullmatch(meta)
        if not match or path not in DOCS or path in seen:
            return False
        if verify_generated and path in GENERATED:
            before, after = (git("cat-file", "blob", value.decode("ascii")) for value in match.groups())
            if not generated_unchanged(path, before, after):
                return False
        seen.add(path)
    return bool(seen)


def mode(event_name, event, checkout_sha):
    if event_name != "pull_request":
        return "full"
    try:
        pr = event["pull_request"]
        base, head = pr["base"]["sha"], pr["head"]["sha"]
        if not all(isinstance(x, str) and SHA.fullmatch(x)
                   for x in (base, head, checkout_sha)):
            return "full"
        if pr["base"]["ref"] != "main":
            return "full"
        # The checked-out synthetic merge must be the exact event's two-parent
        # merge. Never infer a PR diff from a movable ref or incomplete history.
        actual = git("rev-parse", "HEAD").decode("ascii").strip()
        parents = git("rev-list", "--parents", "-n", "1", checkout_sha).decode("ascii").split()
        if actual != checkout_sha or parents != [checkout_sha, base, head]:
            return "full"
        common = git("merge-base", "--all", base, head).decode("ascii").split()
        if len(common) != 1 or not SHA.fullmatch(common[0]):
            return "full"
        # Classify both submitted changes and actual tested merge tree. A
        # rename, delete, new file, executable bit, nonregular file, empty
        # diff, or unknown path makes the optimization ineligible.
        def diff(a, b):
            return git("diff", "--raw", "--no-renames", "--no-abbrev",
                       "-z", a, b, "--")
        if only_docs(diff(common[0], head), True) and only_docs(diff(base, checkout_sha), True):
            return "docs"
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        pass
    return "full"


if __name__ == "__main__":
    decision = "full"
    try:
        if os.environ.get("GITHUB_EVENT_NAME") == "pull_request":
            event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
            decision = mode("pull_request", event, os.environ.get("GITHUB_SHA"))
    except (OSError, ValueError, KeyError, TypeError):
        pass
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        output.write(f"mode={decision}\n")
    print(f"CI plan: {decision}")
