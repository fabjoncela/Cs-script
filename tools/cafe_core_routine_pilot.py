"""Read-only coordinates for the trusted hosted Core routine pilot."""
import json
import os
import re
import subprocess
from cafe_routine_releases import GitHub, REPO, PLAN, VERSION, SHA, exact_run, safe_release, version_key, parse_plan


def verify_build_tag(api, tag, source, exact_annotation=None):
    ref = api.get("git/ref/tags/" + tag)
    if ref.get("ref") != "refs/tags/" + tag:
        raise ValueError("Build tag differs from source")
    obj=ref.get("object", {})
    if exact_annotation is None:
        if obj.get("type") != "commit" or obj.get("sha") != source:
            raise ValueError("Build tag differs from source")
        return
    if (tag != MANUAL_RECEIPT["tag"] or source != MANUAL_RECEIPT["source"] or
            exact_annotation != MANUAL_TAG_OBJECT or obj.get("type") != "tag" or obj.get("sha") != exact_annotation):
        raise ValueError("Manual build annotation differs from exact review")
    annotation=api.get("git/tags/"+exact_annotation)
    target=annotation.get("object", {})
    if (annotation.get("sha") != exact_annotation or annotation.get("tag") != tag or
            target.get("type") != "commit" or target.get("sha") != source):
        raise ValueError("Manual build annotation differs from exact review")


def prepare(api, version, source, build_id, exact_annotation=None):
    if not VERSION.fullmatch(version) or not SHA.fullmatch(source) or not re.fullmatch(r"[1-9][0-9]{0,18}", build_id):
        raise ValueError("Unexpected exact Core build coordinates")
    tag = "cafe-github-core-v" + version
    verify_build_tag(api, tag, source, exact_annotation)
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
MANUAL_TAG_OBJECT="73fb005b22ec262bcb8bfba36bd1e3ae27e102d3"
MANUAL_RECEIPT={"tag":"cafe-github-core-v2026.12.27.1","source":"8f53b2a87694ecf1dbb0303f1e35a24d92ee56eb","runId":52125012255,"artifactId":17981608882,"artifactSha256":"1736d7e123f446514327e971cfcd17b110aac4242026bee2bb6c83e2d8b71bf3","manifestSha256":"e7593057085daccd9d259d62e3f262941ef53ab96ba9821a8d0f011c0ed5f0e9","runtimeSha256":"43dbb931fb6b1e572793c86d6f4a5cbc2c46fb30d8307cf684d9b2e7f88e6a07","proofSha256":"8c8b5a50054c6b58c047524b54729b23202e0603733306a56a4c008a265911e6","setupArtifactId":17982590989,"setupArtifactSha256":"564ccb71407dba15974e6741109e4e0e5dd665ae5042d63d53daa64cd6ab03a2","setupSha256":"d3d55faac09ca9590a9e3d767d0d8ecc40730acba1e52bb3559315dc2604844f","setupProofSha256":"bed1e03cbe3371cf4d92efad7792439ebe716d4d9c9cd905bc93a130a804c019"}
MANUAL_PRIOR_SOURCE="d02cce218c6dd93d3a8d885b1a891c10ec77b261"
MANUAL_PRIOR_PINS={
    "cafe-github-core-v2026.12.26.10": {
        "cafe-core-runtime.manifest.json": "a795940c54cb13f72d8eab0caad2f5609792db09ae8a57eeb43522bdfabbb284",
        "cafe-core-runtime.zip": "1570e63ced24eb65f742ebd33d419e6d5d876ff9ae0d6ccf66da4a404d7e2ff4",
        "runtime-proof.jsonl": "a550c93d663a46fc1fd41782860067a5ea7a2d264cfa7b108c74e1233802ca41"
    },
    "cafe-github-core-setup-v2026.12.26.10": {
        "cafe-core-setup.zip": "2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05",
        "core-setup-proof.jsonl": "0db1cdd7e39d2ef5596a62c1ee97320674792f70830010d0c70d3881f1a0250b"
    }
}

def validate_manual_selection(env):
    if (env.get("GITHUB_ACTOR")!="fabjoncela" or env.get("GITHUB_TRIGGERING_ACTOR")!="fabjoncela" or
            (env.get("CORE_VERSION"),env.get("CORE_SOURCE"),env.get("CORE_BUILD_RUN"))!=
            ("2026.12.27.1",MANUAL_RECEIPT["source"],str(MANUAL_RECEIPT["runId"]))):
        raise ValueError("Only exact owner-selected retained Core review is admitted")

def prepare_manual(api, env):
    validate_manual_selection(env)
    info=prepare(api,env["CORE_VERSION"],env["CORE_SOURCE"],env["CORE_BUILD_RUN"],MANUAL_TAG_OBJECT)
    expected={"version":"2026.12.27.1","source":MANUAL_RECEIPT["source"],"build_run":str(MANUAL_RECEIPT["runId"]),
        "prior_version":"2026.12.26.10","prior_source":MANUAL_PRIOR_SOURCE,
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
    tags={MANUAL_RECEIPT["tag"],"cafe-github-core-setup-v2026.12.27.1"}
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
