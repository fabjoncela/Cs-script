"""Read-only coordinates for the trusted hosted Core routine pilot."""
import json
import os
import re
import subprocess
from cafe_routine_releases import GitHub, REPO, PLAN, VERSION, SHA, exact_run, safe_release, version_key, parse_plan


def prepare(api, version, source, build_id):
    if not VERSION.fullmatch(version) or not SHA.fullmatch(source) or not re.fullmatch(r"[1-9][0-9]{0,18}", build_id):
        raise ValueError("Unexpected exact Core build coordinates")
    tag = "cafe-github-core-v" + version
    ref = api.get("git/ref/tags/" + tag)
    if ref["ref"] != "refs/tags/" + tag or ref["object"]["type"] != "commit" or ref["object"]["sha"] != source:
        raise ValueError("Build tag differs from source")
    run = api.get("actions/runs/" + build_id)
    if str(run["id"]) != build_id or not exact_run(run,source,tag,"cafe-managed-github-release.yml") or run["status"] != "completed" or run["conclusion"] != "success":
        raise ValueError("Unexpected Core build run")
    jobs = api.pages(f"actions/runs/{build_id}/jobs","jobs")
    for name in ("fixtures","candidate"):
        if len([j for j in jobs if j["name"]==name and j["conclusion"]=="success"])!=1:
            raise ValueError("Build fixture/candidate absent")
    if any(j["conclusion"]!="skipped" for j in jobs if re.search("publish|promote",j["name"])):
        raise ValueError("Source run was not build-only")
    names = ("cafe-github-runtime-review-not-for-install","cafe-github-core-setup-not-activated")
    artifacts = api.pages(f"actions/runs/{build_id}/artifacts","artifacts")
    selected=[]
    for name in names:
        match=[a for a in artifacts if a["name"]==name]
        if len(match)!=1 or match[0]["expired"] is not False or not re.fullmatch("sha256:[a-f0-9]{64}",match[0].get("digest") or ""):
            raise ValueError("Retained candidate archive unavailable")
        item=match[0]
        if type(item["id"]) is not int or item["id"] <= 0 or item["workflow_run"]["id"] != int(build_id) or item["workflow_run"]["head_sha"] != source:
            raise ValueError("Candidate archive differs from build run")
        selected.append(item)
    releases=api.pages("releases",None)
    runtime={};setup={}
    for release in releases:
        name=release["tag_name"]
        for prefix,table in (("cafe-github-core-v",runtime),("cafe-github-core-setup-v",setup)):
            if name.startswith(prefix):
                v=name[len(prefix):]
                if VERSION.fullmatch(v) and version_key(v)<version_key(version):
                    if v in table:
                        raise ValueError("Ambiguous prior release")
                    table[v]=release
    if not (runtime.keys() & setup.keys()):
        raise ValueError("No existing paired immutable Core setup/runtime for routine trial")
    prior=max(runtime.keys() & setup.keys(),key=version_key)
    old_run=runtime[prior];old_setup=setup[prior]
    safe_release(old_run,old_run["tag_name"]);safe_release(old_setup,old_setup["tag_name"])
    refs=[api.get("git/ref/tags/"+release["tag_name"]) for release in (old_run,old_setup)]
    prior_source=refs[0]["object"]["sha"]
    if not SHA.fullmatch(prior_source) or any(r["object"]["type"]!="commit" or r["object"]["sha"]!=prior_source for r in refs):
        raise ValueError("Prior runtime/setup do not point to same reviewed source")
    return {
        "version":version,"source":source,"build_run":build_id,"prior_version":prior,"prior_source":prior_source,
        "artifact_id":str(selected[0]["id"]),"artifact_sha":selected[0]["digest"][7:],
        "setup_artifact_id":str(selected[1]["id"]),"setup_artifact_sha":selected[1]["digest"][7:],
    }


# Fixed retained build review, not publication authority.
MANUAL_RECEIPT={"tag":"cafe-github-core-v2026.12.26.6","source":"acfe56a3e125648884865758f8805f37050a1c89","runId":52000475676,"artifactId":17932357724,"artifactSha256":"de9f849edd85ed4b93467daad1306a3b7c70ed0e2c627e25731b2efc0e0468bc","manifestSha256":"9349a3407045a7756a28b2bebba1ce01cf5ed83a2975282cfa5543ff0abe7a05","runtimeSha256":"c4c8516eefb362463ace817ef7c51694bbc5c69502d893751d115bd5a87e3fbe","proofSha256":"e200c803f5f6e437e5f40f3f04ec038476fb536372d49d0ef19648dd92d4ff1b","setupArtifactId":17932956002,"setupArtifactSha256":"56d22be8bc071609c6500f98fa01a38b3810ef453f06090efa7b9c1a55211d42","setupSha256":"5ab2666a94cac53ef5eb1127d5c237f928d81504e28f17910b0d306dde00fd89","setupProofSha256":"d7d498e60aca51c4e2dc83434b7516ccda9ae349ad57850f1f4ed297b4e95b41"}
MANUAL_PRIOR_SOURCE="da2ab2d4aa14ed4b8a744c86ca7be1a1e4b08f07"
MANUAL_PRIOR_PINS={
    "cafe-github-core-v2026.12.26.5": {
        "cafe-core-runtime.manifest.json": "2a29b094ce05c79fbe254f917a42007204b8fd078e80e8e2396f0b368377baa0",
        "cafe-core-runtime.zip": "84d47c0cc43325923d056e21ab4637ba2fc87274cb978edcce4ebaa86a31e584",
        "runtime-proof.jsonl": "3981f9bcfd03f498f47e199421abf69f9922856d0ebde2d4cf8ef13262efd219"
    },
    "cafe-github-core-setup-v2026.12.26.5": {
        "cafe-core-setup.zip": "b8d962ad400a09d7fc6d83e920d9935e195d56788d1f12fdd4c68c997b1b8062",
        "core-setup-proof.jsonl": "e193e20c1fefb9c934de05c26f26efca6f6ec9b3d312270c8ccedff98f7fd85a"
    }
}

def validate_manual_selection(env):
    if (env.get("GITHUB_ACTOR")!="fabjoncela" or env.get("GITHUB_TRIGGERING_ACTOR")!="fabjoncela" or
            (env.get("CORE_VERSION"),env.get("CORE_SOURCE"),env.get("CORE_BUILD_RUN"))!=
            ("2026.12.26.6",MANUAL_RECEIPT["source"],str(MANUAL_RECEIPT["runId"]))):
        raise ValueError("Only exact owner-selected retained Core review is admitted")

def prepare_manual(api, env):
    validate_manual_selection(env)
    info=prepare(api,env["CORE_VERSION"],env["CORE_SOURCE"],env["CORE_BUILD_RUN"])
    expected={"version":"2026.12.26.6","source":MANUAL_RECEIPT["source"],"build_run":str(MANUAL_RECEIPT["runId"]),
        "prior_version":"2026.12.26.5","prior_source":MANUAL_PRIOR_SOURCE,
        "artifact_id":str(MANUAL_RECEIPT["artifactId"]),"artifact_sha":MANUAL_RECEIPT["artifactSha256"],
        "setup_artifact_id":str(MANUAL_RECEIPT["setupArtifactId"]),"setup_artifact_sha":MANUAL_RECEIPT["setupArtifactSha256"]}
    if info!=expected: raise ValueError("Manual review artifact or prior identity changed")
    run=api.get("actions/runs/"+info["build_run"])
    if run.get("run_attempt")!=1 or run.get("actor",{}).get("login")!="fabjoncela" or run.get("triggering_actor",{}).get("login")!="fabjoncela":
        raise ValueError("Manual review retained build attempt or owner changed")
    for tag,pins in MANUAL_PRIOR_PINS.items():
        release=api.get("releases/tags/"+tag)
        safe_release(release,tag)
        if {a["name"]:a["digest"] for a in release["assets"]}!={name:"sha256:"+digest for name,digest in pins.items()}:
            raise ValueError("Manual review prior immutable asset changed")
    tags={MANUAL_RECEIPT["tag"],"cafe-github-core-setup-v2026.12.26.6"}
    if any(release["tag_name"] in tags for release in api.pages("releases",None)):
        raise ValueError("Manual review candidate release already exists")
    return {**info,"manual_review":"true","expected_receipt":json.dumps(MANUAL_RECEIPT,separators=(",",":")),"expected_prior":json.dumps(MANUAL_PRIOR_PINS,separators=(",",":"))}


def main():
    if os.environ.get("GITHUB_ACTIONS")!="true" or os.environ.get("GITHUB_REPOSITORY")!=REPO or os.environ.get("GITHUB_EVENT_NAME")!="workflow_dispatch" or os.environ.get("GITHUB_REF")!="refs/heads/main" or os.environ.get("GITHUB_WORKFLOW_REF")!=REPO+"/.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main":
        raise ValueError("Only trusted enabled main pilot may prepare")
    head=subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()
    api=GitHub(os.environ.get("GH_TOKEN"),head)
    manual=os.environ.get("CORE_MANUAL_REVIEW","false")
    if manual=="true":
        info=prepare_manual(api,os.environ)
    elif manual=="false":
        if os.environ.get("CAFE_ROUTINE_RELEASES_ENABLED")!="true":
            raise ValueError("Only trusted enabled main pilot may prepare")
        plan_source=subprocess.check_output(["git","log","--first-parent","--full-history","-1","--format=%H","--",PLAN],text=True).strip()
        with open(PLAN,encoding="utf-8") as handle:
            if parse_plan(handle.read()) != ("Core",os.environ["CORE_VERSION"]) or plan_source != os.environ["CORE_SOURCE"]:
                raise ValueError("Routine pilot does not match reviewed Core version plan")
        info=prepare(api,os.environ["CORE_VERSION"],os.environ["CORE_SOURCE"],os.environ["CORE_BUILD_RUN"])
        info.update(manual_review="false",expected_receipt="",expected_prior="")
    else:
        raise ValueError("Unknown Core pilot mode")
    for source in (info["source"],info["prior_source"]):
        subprocess.run(["git","merge-base","--is-ancestor",source,head],check=True)
    with open(os.environ["GITHUB_OUTPUT"],"a",encoding="utf-8") as handle:
        for key,value in info.items():
            handle.write(f"{key}={value}\n")
    print("Exact Core candidate and prior immutable setup/runtime verified")


if __name__=="__main__":
    main()
