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


def immutable_prior_tag_identity(api,release,*,allow_annotation=False):
    """Exact already-immutable prior tag; never an exception for a candidate."""
    tag=release.get("tag_name")
    match=re.fullmatch(r"cafe-github-core(?:-setup)?-v(.+)",tag or "")
    if type(allow_annotation) is not bool or not match or not VERSION.fullmatch(match[1]):
        raise ValueError("Invalid immutable Core prior tag")
    # Existing release/closed asset validation is mandatory before peeling.
    safe_release(release,tag)
    expected="refs/tags/"+tag
    ref=api.get("git/ref/tags/"+tag)
    obj=ref.get("object",{})
    kind=obj.get("type");object_sha=obj.get("sha")
    if ref.get("ref")!=expected or not isinstance(object_sha,str) or not SHA.fullmatch(object_sha):
        raise ValueError("Immutable Core prior tag reference differs")
    if kind=="commit":
        source=object_sha
    elif kind=="tag" and allow_annotation:
        annotation=api.get("git/tags/"+object_sha)
        peeled=annotation.get("object",{})
        source=peeled.get("sha")
        if (annotation.get("sha")!=object_sha or annotation.get("tag")!=tag
                or peeled.get("type")!="commit" or not isinstance(source,str) or not SHA.fullmatch(source)):
            raise ValueError("Immutable Core prior annotation is not an exact one-hop commit")
    else:
        raise ValueError("Immutable Core prior tag has an unexpected object type")
    return {"ref":expected,"type":kind,"objectSha":object_sha,"source":source}


def prepare(api, version, source, build_id, exact_annotation=None, *, allow_prior_annotation=False):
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
    if type(allow_prior_annotation) is not bool:
        raise ValueError("Invalid immutable prior mode")
    if allow_prior_annotation:
        # Future routine mode must not silently skip a newer unpaired
        # runtime/setup, even if an older complete immutable pair exists.
        versions=set(runtime)|set(setup)
        if not versions:
            raise ValueError("No existing paired immutable Core setup/runtime for routine trial")
        prior=max(versions,key=version_key)
        if prior not in runtime or prior not in setup:
            raise ValueError("Latest Core release pair is partial")
    else:
        # Preserve exact existing manual/independent historical selection.
        if not (runtime.keys() & setup.keys()):
            raise ValueError("No existing paired immutable Core setup/runtime for routine trial")
        prior=max(runtime.keys() & setup.keys(),key=version_key)
    old_run=runtime[prior];old_setup=setup[prior]
    safe_release(old_run,old_run["tag_name"]);safe_release(old_setup,old_setup["tag_name"])
    identities=[immutable_prior_tag_identity(api,release,allow_annotation=allow_prior_annotation)
                for release in (old_run,old_setup)]
    prior_source=identities[0]["source"]
    if any(row["source"]!=prior_source for row in identities):
        raise ValueError("Prior runtime/setup do not point to same reviewed source")
    return {
        "version":version,"source":source,"build_run":build_id,"prior_version":prior,"prior_source":prior_source,
        "artifact_id":str(selected[0]["id"]),"artifact_sha":selected[0]["digest"][7:],
        "setup_artifact_id":str(selected[1]["id"]),"setup_artifact_sha":selected[1]["digest"][7:],
    }


# Fixed retained build review, not publication authority.
MANUAL_TAG_OBJECT="989e191ea24a41542c00f902153519a99a944625"
MANUAL_RECEIPT={"tag":"cafe-github-core-v2026.12.27.3","source":"0b714a60df57955614bf17aba59e5b1bd0802832","runId":52134106328,"artifactId":17986056330,"artifactSha256":"8552e31811d96693f50543771ab71f745e2982c21deadd26b5f00002f3fa0354","manifestSha256":"b9e188b688bc20d63280521ae46b2af9ea39cd97f7d4a5c2165bcdee90dcd9ae","runtimeSha256":"dbc09dde7f1760e7526d60798f8e3d99037deaa5639b294facd5e04facd8db25","proofSha256":"22e8da0686c565444d2923778829177f188be7894acebed61666b697493f221d","setupArtifactId":17985003950,"setupArtifactSha256":"376972c78ada5a67c60ed48e215493da0c337d228ad9ba71ed9bf5f21852e4d9","setupSha256":"2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154","setupProofSha256":"e5782bf84918e3cfc5ced3fb5b9532af9bd008102a0c691dbc9043a4648403c4"}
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
            ("2026.12.27.3",MANUAL_RECEIPT["source"],str(MANUAL_RECEIPT["runId"]))):
        raise ValueError("Only exact owner-selected retained Core review is admitted")

def prepare_manual(api, env):
    validate_manual_selection(env)
    info=prepare(api,env["CORE_VERSION"],env["CORE_SOURCE"],env["CORE_BUILD_RUN"],MANUAL_TAG_OBJECT)
    expected={"version":"2026.12.27.3","source":MANUAL_RECEIPT["source"],"build_run":str(MANUAL_RECEIPT["runId"]),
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
    tags={MANUAL_RECEIPT["tag"],"cafe-github-core-setup-v2026.12.27.3"}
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
        # New routine candidates still require a lightweight source tag;
        # only a previously published immutable pair may have a one-hop tag.
        info=prepare(api,os.environ["CORE_VERSION"],os.environ["CORE_SOURCE"],os.environ["CORE_BUILD_RUN"],allow_prior_annotation=True)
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
