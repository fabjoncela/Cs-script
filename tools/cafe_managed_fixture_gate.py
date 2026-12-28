"""Fail-closed result gate for the historical managed-release `fixtures` job."""
import os

REQUIRED = ("CENTER_STARTER_RESULT", "PACKAGE_RESULT", "HOME_LIFECYCLE_RESULT")


def accepted(env):
    """No missing/cancelled/failed/unexpected skips become release evidence."""
    if any(env.get(key) != "success" for key in REQUIRED):
        return False
    core_required = env.get("CORE_EXTRA_REQUIRED")
    if core_required not in ("true", "false"):
        return False
    return env.get("CORE_EXTRA_RESULT") == ("success" if core_required == "true" else "skipped")


if __name__ == "__main__":
    if not accepted(os.environ):
        print("Managed release fixture gate refused: a selected shard failed, was skipped, or was unavailable.")
        raise SystemExit(1)
    print("PASS: every selected managed-release fixture family completed successfully.")
