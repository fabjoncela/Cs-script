"""Recognize the historical managed fixture job or the exact parallel layout.
This is read-only provenance interpretation; never substitute a partial shard
set for a historical fixture job or infer success from an aggregate alone.
"""

LEGACY_BASE = "Disposable release and rollback fixtures"
LEGACY_CORE = "Review only Internet Cafe setup, foreground update and release separation"
SHARDS = {
    "fixture-center-starter": "Disposable Center, release-locator and Starter fixtures",
    "fixture-package": "Disposable package, proof and first-install fixtures",
    "fixture-home-lifecycle": "Disposable Home lifecycle, update and settings fixtures",
    "fixture-core-extra": LEGACY_CORE,
}
AGGREGATE = ("Verify exact fixture inventory and aggregate refusal behavior",
             "Require every selected fixture family to succeed")
NEW_JOBS = frozenset((*SHARDS, "fixtures", "candidate", "center-status-only-candidate", "continue-routine", "publish-home"))


def exact_job(jobs, name, attempt=None, conclusion="success", steps=(), completed=True):
    rows = [j for j in jobs if j.get("name") == name]
    if len(rows) != 1:
        return False
    row = rows[0]
    if row.get("conclusion") != conclusion or (completed and row.get("status") != "completed"):
        return False
    if attempt is not None and (type(row.get("run_attempt")) is not int or row["run_attempt"] != attempt):
        return False
    if not steps:
        return True
    actual = row.get("steps")
    if type(actual) is not list or any(type(s) is not dict for s in actual):
        return False
    for step in steps:
        matches = [s for s in actual if s.get("name") == step]
        if len(matches) != 1 or matches[0].get("conclusion") != "success":
            return False
    return True


def verified_managed_fixtures(jobs, attempt, core_required, *, historical_attempt=False, historical_completed=True):
    if type(jobs) is not list or any(type(j) is not dict or type(j.get("name")) is not str for j in jobs):
        return False
    if type(attempt) is not int or attempt < 1 or type(core_required) is not bool:
        return False
    names = [j["name"] for j in jobs]
    # Any shard-like job or new aggregate marker selects the strict new
    # layout, including malformed or partial inventories. Never downgrade
    # such evidence to the legacy route.
    aggregate_rows = [j for j in jobs if j["name"] == "fixtures"]
    markers = any(type(j.get("steps")) is list and any(type(s) is dict and s.get("name") in AGGREGATE for s in j["steps"])
                  for j in aggregate_rows)
    if any(n.startswith("fixture-") for n in names) or markers:
        if len(names) != len(NEW_JOBS) or set(names) != NEW_JOBS:
            return False
        if not exact_job(jobs,"fixtures",attempt,steps=AGGREGATE):
            return False
        for name, step in SHARDS.items():
            if name == "fixture-core-extra" and not core_required:
                if not exact_job(jobs,name,attempt,"skipped"):
                    return False
            elif not exact_job(jobs,name,attempt,steps=(step,)):
                return False
        return True
    # Exact existing legacy step names remain the historical contract.
    # The caller's original attempt/completion requirement is retained.
    return exact_job(jobs,"fixtures",attempt if historical_attempt else None,
                     steps=(LEGACY_BASE,LEGACY_CORE) if core_required else (LEGACY_BASE,),
                     completed=historical_completed)
