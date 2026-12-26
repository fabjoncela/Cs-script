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
MANUAL_RECEIPT={"tag":"cafe-github-core-v2026.12.26.10","source":"d02cce218c6dd93d3a8d885b1a891c10ec77b261","runId":52015460234,"artifactId":17938367439,"artifactSha256":"8d29aaf8edea0ea3ff9d308fb6b36e8f7dda19477b1d355c4bdb329cb63e8b71","manifestSha256":"a795940c54cb13f72d8eab0caad2f5609792db09ae8a57eeb43522bdfabbb284","runtimeSha256":"1570e63ced24eb65f742ebd33d419e6d5d876ff9ae0d6ccf66da4a404d7e2ff4","proofSha256":"a550c93d663a46fc1fd41782860067a5ea7a2d264cfa7b108c74e1233802ca41","setupArtifactId":17938756030,"setupArtifactSha256":"612da4eed8f1a54c36094f18247d6854250e75ecaabafb66af44d8dc56b331e2","setupSha256":"2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05","setupProofSha256":"0db1cdd7e39d2ef5596a62c1ee97320674792f70830010d0c70d3881f1a0250b"}
MANUAL_PRIOR_SOURCE="f5d23f0eeb2f4033e01aafaebd042ee256ee72ee"
MANUAL_PRIOR_PINS={
    "cafe-github-core-v2026.12.26.8": {
        "cafe-core-runtime.manifest.json": "69f99575cfd503023737dd010d079c3adfc57fb5dd1d9ef2f2b8c0ba97bf6fee",
        "cafe-core-runtime.zip": "b0bae5be043472c3be98cff0f91acba5402f02708b70c6a4bd615a6aad47538e",
        "runtime-proof.jsonl": "2f3f5ca5eab597b2e14a894e4b871bda56177ea6305059e8b0f8b20e7d82637c"
    },
    "cafe-github-core-setup-v2026.12.26.8": {
        "cafe-core-setup.zip": "bd5d5cb66912cccdf4c2f5bd3966fff25aed39329e757f667c2cb97d1a2f3800",
        "core-setup-proof.jsonl": "fd903fa8857007faf8f41821aac27ad28df0c5a87b8ba90ff64fd7b63d67233b"
    }
}

def validate_manual_selection(env):
    if (env.get("GITHUB_ACTOR")!="fabjoncela" or env.get("GITHUB_TRIGGERING_ACTOR")!="fabjoncela" or
            (env.get("CORE_VERSION"),env.get("CORE_SOURCE"),env.get("CORE_BUILD_RUN"))!=
            ("2026.12.26.10",MANUAL_RECEIPT["source"],str(MANUAL_RECEIPT["runId"]))):
        raise ValueError("Only exact owner-selected retained Core review is admitted")

def prepare_manual(api, env):
    validate_manual_selection(env)
    info=prepare(api,env["CORE_VERSION"],env["CORE_SOURCE"],env["CORE_BUILD_RUN"])
    expected={"version":"2026.12.26.10","source":MANUAL_RECEIPT["source"],"build_run":str(MANUAL_RECEIPT["runId"]),
        "prior_version":"2026.12.26.8","prior_source":MANUAL_PRIOR_SOURCE,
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
    tags={MANUAL_RECEIPT["tag"],"cafe-github-core-setup-v2026.12.26.10"}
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
