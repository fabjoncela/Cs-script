"""Read-only independent hosted Core review, never a routine-promotion receipt."""
import json
import os
import re
import subprocess
from cafe_core_routine_pilot import prepare
from cafe_routine_releases import GitHub, REPO, SHA

WORKFLOW=REPO+"/.github/workflows/cafe-core-independent-startup-review.yml@refs/heads/main"
BASE_VERSION="2026.12.24.8"
BASE_SOURCE="8a22583c9fc90ba2295300de1d1a23c18636175c"
BASE_PINS={
    "cafe-github-core-v"+BASE_VERSION:{"cafe-core-runtime.manifest.json":"432531e7a0fae55b539dc631b04d681b730c5c0940d2b37d6c3e49080b93e332","cafe-core-runtime.zip":"7b792519ec3c666cc58ed34f3386677a64554592e442da078a669a20ad2ff55c","runtime-proof.jsonl":"856281628f7adddbd89cb70a558c549c4bd842d9699c7389ef23f69b78ab850a"},
    "cafe-github-core-setup-v"+BASE_VERSION:{"cafe-core-setup.zip":"597aa77adedefe4ac89ad878e3327f2828808536009e65819a8421b3ba29c0b8","core-setup-proof.jsonl":"311fca6334c9806561c9a4f6ad26f11c02bea1cc60bcce47b8063e7c755654f6"},
}
HEX64=re.compile(r"[a-f0-9]{64}")
PINS={"artifactSha256","setupArtifactSha256","manifestSha256","runtimeSha256","proofSha256","setupSha256","setupProofSha256"}
IDS={"artifactId","setupArtifactId","runId","runAttempt"}
COMPARISON_VERSION="2026.12.25.3"
COMPARISON_SOURCE="e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea"
POST370_VERSION="2026.12.26.1"
POST370_SOURCE="2a20e9f41fdb992a6cea383fd09bf736663f08a9"
COMPILE_LAYOUT_VERSION="2026.12.26.2"
COMPILE_LAYOUT_SOURCE="c097715a23a9bccab2628000fdd68d9982bd74cf"
LAZY_TOOLS_VERSION="2026.12.26.3"
LAZY_TOOLS_SOURCE="8c127422582ccfcbebfbd13122978ac5445adf22"
LAZY_SETTINGS_VERSION="2026.12.26.4"
LAZY_SETTINGS_SOURCE="f5965f5388204b7ad6e7909cc6d5fa71f897e79b"
POST370_BASE_PINS={
    "cafe-github-core-v"+COMPARISON_VERSION:{"cafe-core-runtime.manifest.json":"0ec4c87a0906516b45c70d2fc83ab6bb4939d9a640330c6ace0f25c9a8c84e22","cafe-core-runtime.zip":"7ae7409f23b784632155fa98ab50187c05c9a6529ee56a6e1cdb5a6df5736939","runtime-proof.jsonl":"0c056ec85ba16f91379e6ed0a48be02ccf1d04f961cf6a59313fdebb82a0fe28"},
    "cafe-github-core-setup-v"+COMPARISON_VERSION:{"cafe-core-setup.zip":"7f19f20263635214239315d827a580d12bda6ef24229c3cd95f26ba2d6173db5","core-setup-proof.jsonl":"c42b125a7096f85ddffb7354ef912dcf7082cb2e5af5848209f91dde8805e94f"},
}
COMPARISON_BASELINE={'tag': 'cafe-github-core-v2026.12.25.2', 'source': 'f895bb77a3779f3283b8db49dcd044bd4a76672d', 'runId': 51791598700, 'runAttempt': 1, 'artifactId': 17850413052, 'artifactSha256': '3172e258720047664548f231be1fc88422fda75efe815c60a41c32722d3a9cec', 'setupArtifactId': 17851445312, 'setupArtifactSha256': '9fbc74f338697216f6a24bef928aaedcb3dbe930ebb1865a1c522292434bc2e1', 'manifestSha256': '42461e4d97f8fae7ac1ed861952a3d710024b7d9596b5d0919c430cce967846a', 'runtimeSha256': '8136f083d55f750eb30ff837f2a2661b264cb8aa0d7120d17a45f59cdf9a0108', 'proofSha256': '4d6c8aa1803042660d56ce209be7aabb313f534cbeaa37741ae2a0e962eda0e4', 'setupSha256': '131ac5238c4a9d9f4ead3fd2acec45363bcd9a1be96d1ffdc03c597a0ec9f489', 'setupProofSha256': 'eeea765017bd40bd9c9e9de0c25701297ff7a8df5d06375285843cca8bb2bc32'}


def decode_receipt(raw):
    def pairs(items):
        result={}
        for k,v in items:
            if k in result: raise ValueError("Duplicate receipt field")
            result[k]=v
        return result
    r=json.loads(raw,object_pairs_hook=pairs)
    if not isinstance(r,dict) or set(r)!=PINS|IDS|{"tag","source"}:
        raise ValueError("Exact review receipt fields required")
    if not isinstance(r["tag"],str) or not isinstance(r["source"],str) or not SHA.fullmatch(r["source"]):
        raise ValueError("Invalid tag or source")
    if any(not isinstance(r[k],str) or not HEX64.fullmatch(r[k]) for k in PINS):
        raise ValueError("Invalid file or archive pin")
    if any(type(r[k]) is not int or not 0<r[k]<2**63 for k in IDS):
        raise ValueError("Invalid exact run identity")
    return r


def prepare_review(api,version,source,run_id,r,diagnostic=False,comparison=False,functional=False,post370=False):
    compile_layout=(version,source)==(COMPILE_LAYOUT_VERSION,COMPILE_LAYOUT_SOURCE)
    lazy_tools=(version,source)==(LAZY_TOOLS_VERSION,LAZY_TOOLS_SOURCE)
    lazy_settings=(version,source)==(LAZY_SETTINGS_VERSION,LAZY_SETTINGS_SOURCE)
    if (lazy_tools or lazy_settings) and (not post370 or not diagnostic or comparison or functional):
        raise ValueError("Lazy tab review requires exact same-host diagnostic comparison")
    if compile_layout and (not diagnostic or comparison or functional or post370):
        raise ValueError("Compile/layout review requires its separate diagnostic Setup mode")
    expected=("2026.12.25.2","f895bb77a3779f3283b8db49dcd044bd4a76672d") if diagnostic else ("2026.12.25.1","2073358624a6a95c0b1f8de0da93d0ad3519f7ec")
    if comparison:
        if not diagnostic: raise ValueError("Comparison requires diagnostic stages")
        expected=(COMPARISON_VERSION,COMPARISON_SOURCE)
    if functional:
        if diagnostic or comparison: raise ValueError("Functional combined review must be separate")
        expected=(COMPARISON_VERSION,COMPARISON_SOURCE)
    if post370:
        if not diagnostic or comparison or functional:
            raise ValueError("Post370 review requires its separate diagnostic Setup mode")
        expected=(LAZY_SETTINGS_VERSION,LAZY_SETTINGS_SOURCE) if lazy_settings else (LAZY_TOOLS_VERSION,LAZY_TOOLS_SOURCE) if lazy_tools else (POST370_VERSION,POST370_SOURCE)
    if compile_layout:
        expected=(COMPILE_LAYOUT_VERSION,COMPILE_LAYOUT_SOURCE)
    if (version,source)!=expected or (r["tag"],r["source"],str(r["runId"]))!=("cafe-github-core-v"+version,source,run_id):
        raise ValueError("Unexpected reviewed Core startup candidate")
    info=prepare(api,version,source,run_id)
    baseline=(COMPARISON_VERSION,COMPARISON_SOURCE) if post370 or compile_layout else (BASE_VERSION,BASE_SOURCE)
    if (info["prior_version"],info["prior_source"])!=baseline:
        raise ValueError("Expected exact immutable Core baseline")
    if (info["artifact_id"],info["artifact_sha"],info["setup_artifact_id"],info["setup_artifact_sha"])!=(str(r["artifactId"]),r["artifactSha256"],str(r["setupArtifactId"]),r["setupArtifactSha256"]):
        raise ValueError("Candidate artifact identity changed")
    run=api.get("actions/runs/"+run_id)
    if run.get("run_attempt")!=r["runAttempt"] or run.get("actor",{}).get("login")!="fabjoncela":
        raise ValueError("Candidate attempt or dispatch identity changed")
    if api.get("releases/tags/"+r["tag"],missing=True) is not None or api.get("releases/tags/cafe-github-core-setup-v"+version,missing=True) is not None:
        raise ValueError("Independent review requires an unpublished candidate")
    if post370 or compile_layout:
        jobs=api.pages("actions/runs/"+run_id+"/jobs","jobs")
        for name in ("fixtures","candidate"):
            found=[j for j in jobs if j["name"]==name]
            if len(found)!=1 or found[0].get("run_attempt")!=r["runAttempt"] or found[0].get("conclusion")!="success":
                raise ValueError("Post370 build attempt evidence changed")
        if compile_layout or lazy_tools or lazy_settings:
            for name in ("publish-home","continue-routine"):
                found=[j for j in jobs if j["name"]==name]
                if len(found)!=1 or found[0].get("run_attempt")!=r["runAttempt"] or found[0].get("conclusion")!="skipped":
                    raise ValueError("Detailed diagnostic candidate must be build-only")
        # Authenticated inventory includes drafts that tag lookup can omit.
        occupied={r["tag"],"cafe-github-core-setup-v"+version}
        if any(item["tag_name"] in occupied for item in api.pages("releases",None)):
            raise ValueError("Post370 candidate release destination is occupied")
    for tag,pins in (POST370_BASE_PINS if post370 or compile_layout else BASE_PINS).items():
        public=api.get("releases/tags/"+tag)
        actual={a["name"]:a["digest"] for a in public["assets"]}
        if len(public["assets"])!=len(pins) or public.get("immutable") is not True or actual!={k:"sha256:"+v for k,v in pins.items()}:
            raise ValueError("Baseline asset identity changed")
    return info


def main():
    if (os.environ.get("GITHUB_ACTIONS"),os.environ.get("GITHUB_REPOSITORY"),os.environ.get("GITHUB_EVENT_NAME"),os.environ.get("GITHUB_REF"),os.environ.get("GITHUB_WORKFLOW_REF"))!=("true",REPO,"workflow_dispatch","refs/heads/main",WORKFLOW):
        raise ValueError("Only exact read-only independent main review may prepare")
    if os.environ.get("GITHUB_ACTOR")!="fabjoncela": raise ValueError("Expected explicit owner dispatch")
    head=subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()
    api=GitHub(os.environ.get("GH_TOKEN"),head)
    r=decode_receipt(os.environ["CORE_REVIEW_RECEIPT"])
    matched=os.environ.get("MATCHED_STARTUP_REVIEW")=="true"
    diagnostic=os.environ.get("DIAGNOSTIC_STAGE_REVIEW")=="true"
    if matched and diagnostic: raise ValueError("Conflicting independent review modes")
    comparison=os.environ.get("COMPARISON_STAGE_REVIEW")=="true"
    if comparison and (not diagnostic or matched): raise ValueError("Comparison requires diagnostic Setup review")
    functional=os.environ.get("COMBINED_FUNCTIONAL_REVIEW")=="true"
    if functional and (matched or diagnostic or comparison): raise ValueError("Combined functional review must be independent Update and Rollback")
    post370=os.environ.get("POST370_COMPARISON_REVIEW")=="true"
    if post370 and (not diagnostic or matched or comparison or functional):
        raise ValueError("Post370 comparison requires its separate diagnostic Setup review")
    result=prepare_review(api,os.environ["CORE_VERSION"],os.environ["CORE_SOURCE"],os.environ["CORE_BUILD_RUN"],r,diagnostic,comparison,functional,post370)
    if post370 or (result["version"],result["source"])==(COMPILE_LAYOUT_VERSION,COMPILE_LAYOUT_SOURCE):
        result["comparison_receipt"]=json.dumps({"version":COMPARISON_VERSION,"source":COMPARISON_SOURCE,"assets":POST370_BASE_PINS},separators=(",",":"))
    if comparison:
        baseline=COMPARISON_BASELINE
        old=prepare_review(api,"2026.12.25.2",baseline["source"],str(baseline["runId"]),baseline,True)
        subprocess.run(["git","merge-base","--is-ancestor",old["source"],head],check=True)
        result["comparison_receipt"]=json.dumps(baseline,separators=(",",":"))
    for source in (result["source"],result["prior_source"]):
        subprocess.run(["git","merge-base","--is-ancestor",source,head],check=True)
    with open(os.environ["GITHUB_OUTPUT"],"a",encoding="utf-8") as handle:
        for key,value in result.items(): handle.write(f"{key}={value}\n")
    print("Exact unpublished Core candidate and immutable baseline verified for independent review only")


if __name__=="__main__": main()
