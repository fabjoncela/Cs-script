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
    if (tag != "cafe-github-core-v2026.12.27.3" or source != MANUAL_PRIOR_SOURCE or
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
MANUAL_RECEIPT={"tag":"cafe-github-core-v2026.12.28.2","source":"b32b7c1bc2d9e2c480c648de003afd355829b31d","runId":52308715080,"artifactId":18055962544,"artifactSha256":"bc6435770c2f53d6abd0da7b7b40c745b521baf0c4e93375f746770799ab8c4c","manifestSha256":"74a8612dc8a95affb5b56c7b75dd979828901ef9da0e42dadbb869fb47de3a72","runtimeSha256":"4041756a4ee7c86ed17eb58fc080ca68b7002d7cd0d226d11753a73d820f6aa2","proofSha256":"d827509e69716560297debe3a20336ce5d7d665c3cfcf5fcd439af8929dd349d","setupArtifactId":18056192024,"setupArtifactSha256":"7c73ec35a85f701a1ade778d641fa5063e7ce66357c22a6ecdccc23d59dc5a6c","setupSha256":"c69f7f2496088730e638df392280e3b0014adac96edad8cb2bdf3e13c322c595","setupProofSha256":"8c58686777279fb9e86946b86c547340ab9dd2991d6623152208357a7d0480b1"}
MANUAL_PRIOR_SOURCE="0b714a60df57955614bf17aba59e5b1bd0802832"
MANUAL_PRIOR_PINS={
    "cafe-github-core-v2026.12.27.3": {
        "cafe-core-runtime.manifest.json": "b9e188b688bc20d63280521ae46b2af9ea39cd97f7d4a5c2165bcdee90dcd9ae",
        "cafe-core-runtime.zip": "dbc09dde7f1760e7526d60798f8e3d99037deaa5639b294facd5e04facd8db25",
        "runtime-proof.jsonl": "22e8da0686c565444d2923778829177f188be7894acebed61666b697493f221d"
    },
    "cafe-github-core-setup-v2026.12.27.3": {
        "cafe-core-setup.zip": "2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154",
        "core-setup-proof.jsonl": "e5782bf84918e3cfc5ced3fb5b9532af9bd008102a0c691dbc9043a4648403c4"
    }
}
MANUAL_PRIOR_OBJECTS={
    "cafe-github-core-v2026.12.27.3": ("tag", MANUAL_TAG_OBJECT),
    "cafe-github-core-setup-v2026.12.27.3": ("commit", MANUAL_PRIOR_SOURCE),
}


# Exact independently verified splash review; no routine/publication authority.
MANUAL_283_RECEIPT={"tag":"cafe-github-core-v2026.12.28.3","source":"75374d24dc44967bd4273fb01dd5d3f04715636a","runId":52361556144,"artifactId":18079315222,"artifactSha256":"5a0e22a252dee322737aa55f6b2225411ba64f3737feeea1f141484662570cc5","manifestSha256":"dace44ac88d3ded02fad8b2c427e4291789d8bcd280426cae959278d3c5b4159","runtimeSha256":"69caec61c103b9ce9cf9b7ff641f916ce9a1b197bb9f10f6a8c66eae32dae16f","proofSha256":"e43c1f818a13c5092a0d7a2d92aaa33302a55563553bb3f27199faa1b59f9c1b","setupArtifactId":18077128536,"setupArtifactSha256":"24e5c7e0b8551a2d3fff623133534a9a28aaad78da70d2465fd365635f893173","setupSha256":"7416d4378db507549d9b4083180cca0368a9d684c6f2197186202fbe614b88af","setupProofSha256":"27a05e55300850e87cd42292eaff1c345c714a357e3e6f0eadb2d6a83a961fcf"}
MANUAL_283_PRIOR_SOURCE="b32b7c1bc2d9e2c480c648de003afd355829b31d"
MANUAL_283_PRIOR_PINS={
    "cafe-github-core-v2026.12.28.2": {
        "cafe-core-runtime.manifest.json":"74a8612dc8a95affb5b56c7b75dd979828901ef9da0e42dadbb869fb47de3a72",
        "cafe-core-runtime.zip":"4041756a4ee7c86ed17eb58fc080ca68b7002d7cd0d226d11753a73d820f6aa2",
        "runtime-proof.jsonl":"d827509e69716560297debe3a20336ce5d7d665c3cfcf5fcd439af8929dd349d",
    },
    "cafe-github-core-setup-v2026.12.28.2": {
        "cafe-core-setup.zip":"c69f7f2496088730e638df392280e3b0014adac96edad8cb2bdf3e13c322c595",
        "core-setup-proof.jsonl":"8c58686777279fb9e86946b86c547340ab9dd2991d6623152208357a7d0480b1",
    },
}
MANUAL_283_PRIOR_OBJECTS={tag:("commit",MANUAL_283_PRIOR_SOURCE) for tag in MANUAL_283_PRIOR_PINS}


def validate_manual_selection(env):
    if (env.get("GITHUB_ACTOR")!="fabjoncela" or env.get("GITHUB_TRIGGERING_ACTOR")!="fabjoncela" or env.get("GITHUB_RUN_ATTEMPT")!="1"):
        raise ValueError("Only exact owner-selected retained Core review is admitted")
    selected=(env.get("CORE_VERSION"),env.get("CORE_SOURCE"),env.get("CORE_BUILD_RUN"))
    for version, receipt, prior_version, prior_source, pins, objects in (
        ("2026.12.28.2",MANUAL_RECEIPT,"2026.12.27.3",MANUAL_PRIOR_SOURCE,MANUAL_PRIOR_PINS,MANUAL_PRIOR_OBJECTS),
        ("2026.12.28.3",MANUAL_283_RECEIPT,"2026.12.28.2",MANUAL_283_PRIOR_SOURCE,MANUAL_283_PRIOR_PINS,MANUAL_283_PRIOR_OBJECTS),
    ):
        if selected==(version,receipt["source"],str(receipt["runId"])):
            return version,receipt,prior_version,prior_source,pins,objects
    raise ValueError("Only exact owner-selected retained Core review is admitted")


def prepare_manual(api, env):
    version,receipt,prior_version,prior_source,pins,objects=validate_manual_selection(env)
    info=prepare(api,version,receipt["source"],str(receipt["runId"]),allow_prior_annotation=True)
    expected={"version":version,"source":receipt["source"],"build_run":str(receipt["runId"]),
        "prior_version":prior_version,"prior_source":prior_source,
        "artifact_id":str(receipt["artifactId"]),"artifact_sha":receipt["artifactSha256"],
        "setup_artifact_id":str(receipt["setupArtifactId"]),"setup_artifact_sha":receipt["setupArtifactSha256"]}
    if info!=expected: raise ValueError("Manual review artifact or prior identity changed")
    run=api.get("actions/runs/"+info["build_run"])
    if run.get("run_attempt")!=1 or run.get("actor",{}).get("login")!="fabjoncela" or run.get("triggering_actor",{}).get("login")!="fabjoncela":
        raise ValueError("Manual review retained build attempt or owner changed")
    for tag,asset_pins in pins.items():
        release=api.get("releases/tags/"+tag)
        identity=immutable_prior_tag_identity(api,release,allow_annotation=True)
        if (identity["type"],identity["objectSha"])!=objects[tag] or identity["source"]!=prior_source:
            raise ValueError("Manual review exact prior tag identity changed")
        if {a["name"]:a["digest"] for a in release["assets"]}!={name:"sha256:"+digest for name,digest in asset_pins.items()}:
            raise ValueError("Manual review prior immutable asset changed")
    tags={receipt["tag"],"cafe-github-core-setup-v"+version}
    if any(release["tag_name"] in tags for release in api.pages("releases",None)):
        raise ValueError("Manual review candidate release already exists")
    return {**info,"manual_review":"true","expected_receipt":json.dumps(receipt,separators=(",",":")),"expected_prior":json.dumps(pins,separators=(",",":"))}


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
