"""Only the protected Core workflow may read this fixed repository policy."""
import datetime
import os
import subprocess
import sys

SCOPE = {
    "GITHUB_ACTIONS": "true",
    "GITHUB_EVENT_NAME": "workflow_dispatch",
    "GITHUB_REPOSITORY": "fabjoncela/Cs-script",
    "GITHUB_REF": "refs/heads/main",
}


def verify_and_write(environment):
    if any(environment.get(key) != value for key, value in SCOPE.items()):
        raise RuntimeError("Protected Core workflow scope required.")
    if environment.get("GITHUB_WORKFLOW_REF") not in {
        "fabjoncela/Cs-script/.github/workflows/" + name + "@refs/heads/main"
        for name in ("cafe-core-github-promote.yml", "cafe-core-repair6-promote.yml", "cafe-core-protected-lock-review.yml")
    }:
        raise RuntimeError("Unexpected Core lock workflow identity.")
    if not environment.get("GH_TOKEN") or not environment.get("GITHUB_OUTPUT"):
        raise RuntimeError("Protected Core release policy credential/output unavailable.")
    result = subprocess.run(
        ["gh", "api", "--hostname", "github.com", "--method", "GET",
         "repos/fabjoncela/Cs-script/immutable-releases", "--jq", ".enabled"],
        env=environment, capture_output=True, text=True, timeout=30,
    )
    if result.returncode != 0 or result.stdout.strip() != "true":
        raise RuntimeError("Repository release immutability is not confirmed.")
    now = datetime.datetime.now(datetime.timezone.utc)
    with open(environment["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        stamp = now.strftime("%Y-%m-%dT%H:%M:%S.%f") + "0+00:00"
        output.write(f"iso={stamp}\nepoch={int(now.timestamp())}\n")


if __name__ == "__main__":
    try:
        verify_and_write(dict(os.environ))
    except (RuntimeError, subprocess.SubprocessError, OSError):
        print("Core release policy check refused; no publication authorized.", file=sys.stderr)
        sys.exit(1)
