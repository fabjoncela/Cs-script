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
# Fixed splash comparison lane; exact independently verified retained owner
# build 52361556144. Review only; this receipt never confers publication.
SPLASH_VERSION="2026.12.28.3"
SPLASH_SOURCE="75374d24dc44967bd4273fb01dd5d3f04715636a"
# Independent next lane; never overwrite the failed 28.3 artifact history.
INLINE_SPLASH_VERSION="2026.12.28.4"
INLINE_SPLASH_SOURCE="b06dada5f4ddfb99d2c0775122f2371801d10ba8"
INLINE_SPLASH_RECEIPT={
    "tag":"cafe-github-core-v"+INLINE_SPLASH_VERSION,"source":INLINE_SPLASH_SOURCE,"runId":52369275326,"runAttempt":1,
    "artifactId":18081032503,"artifactSha256":"cbe56bac8ecfbf5fb320c53e0e3fd58e504bc4bb7f620d230b6151c6e96f7eca",
    "manifestSha256":"a85b603e89c207ba35a9df3628668deb37f44fa0fb5a9ef0f08e9f2c59eb023f",
    "runtimeSha256":"10117ba90021a6ee8f7c525d1425d4f39c6ce8268c2b3912eb738cd299bd6433",
    "proofSha256":"d54c10f236a7ee47dbdca86f9bea1d5c5116e4c6d152487dcb3ef02a6cb53aee",
    "setupArtifactId":18082300734,"setupArtifactSha256":"85e1c323cfa8f1a0396af4e4c3e09918599feb9d79269633bd98f848ae0376e4",
    "setupSha256":"fd43884e2de0d0cd8941649dd2315e617cf8d7ec8470eab8f723624eb0b91d50",
    "setupProofSha256":"92267c4988964b0f8073bd21a693ba203c1403310c85a5db733c5cf98bfcbf7a",
}
# Fixed managed native FC comparison: only the independently verified owner build.
MANAGED_SPLASH_VERSION="2026.12.29.1"
MANAGED_SPLASH_SOURCE="1e6552b007500252e623d8bafd2402e7745ea643"
MANAGED_SPLASH_RECEIPT={
    "tag":"cafe-github-core-v"+MANAGED_SPLASH_VERSION,"source":MANAGED_SPLASH_SOURCE,"runId":52410265135,"runAttempt":1,
    "artifactId":18098536053,"artifactSha256":"888142d0c048d2e6d68af9f37cb0e4f20e7829a5eaaab291a8f86dfeadf8a11e",
    "manifestSha256":"685365a2cf1f98c8f0ca0b5470d516101b1effad3fdfd1fd40861c692ae23bae",
    "runtimeSha256":"050c13b079241272fae110d6ac39e3f1f92a90e3d4289bf1967eebc2f8858853",
    "proofSha256":"9b3f5d839b41c57fd646948d86e07800548028bea879d9bac95945686a87f8bb",
    "setupArtifactId":18097592404,"setupArtifactSha256":"181cfb079dde33b32a19945d12800c967878a2428f6a38c499e7c9dbd9a22695",
    "setupSha256":"150b6e02e8e5cf63e04f87f0383d4211edc83e2c56321f42754e213b97b982af",
    "setupProofSha256":"686095d27d93e1e433c4a362c604e10e14c1cc6d02acdcc60df36523894ce248",
}
MANAGED_SPLASH_BASE_VERSION=INLINE_SPLASH_VERSION
MANAGED_SPLASH_BASE_SOURCE=INLINE_SPLASH_SOURCE
# Actual public immutable .28.4 bytes independently read back and verified.
MANAGED_SPLASH_BASE_PINS={
    "cafe-github-core-v"+MANAGED_SPLASH_BASE_VERSION:{"cafe-core-runtime.manifest.json":INLINE_SPLASH_RECEIPT["manifestSha256"],"cafe-core-runtime.zip":INLINE_SPLASH_RECEIPT["runtimeSha256"],"runtime-proof.jsonl":INLINE_SPLASH_RECEIPT["proofSha256"]},
    "cafe-github-core-setup-v"+MANAGED_SPLASH_BASE_VERSION:{"cafe-core-setup.zip":INLINE_SPLASH_RECEIPT["setupSha256"],"core-setup-proof.jsonl":INLINE_SPLASH_RECEIPT["setupProofSha256"]},
}
MANAGED_SPLASH_BASE_IDS={"cafe-github-core-v"+MANAGED_SPLASH_BASE_VERSION:501442772,"cafe-github-core-setup-v"+MANAGED_SPLASH_BASE_VERSION:501443487}
MANAGED_SPLASH_JOB_STEPS={
    "fixture-center-starter":("Disposable Center, release-locator and Starter fixtures",),
    "fixture-package":("Disposable package, proof and first-install fixtures",),
    "fixture-home-lifecycle":("Disposable Home lifecycle, update and settings fixtures",),
    "fixture-core-extra":("Review only Internet Cafe setup, foreground update and release separation",),
    "fixtures":("Verify exact fixture inventory and aggregate refusal behavior","Require every selected fixture family to succeed"),
    "candidate":("Build exact family and version from reviewed source","Attest exact manifest and runtime ZIP","Verify genuine GitHub proofs and exercise rejection","Build the exact setup closure only for the Core tag","Attest the Core setup archive independently of the runtime","Verify the setup archive without enrolling or installing","Retain the independently verified Core setup candidate separately","Build exact Control Center companion from reviewed source","Attest exact Control Center companion","Verify exact companion proof","Retain verified Control Center candidate separately","Retain only verified review inputs"),
}
MANAGED_SPLASH_SKIPPED_JOBS=("center-status-only-candidate","continue-routine","publish-home")

def assert_managed_splash_jobs(jobs):
    expected={**{name:"success" for name in MANAGED_SPLASH_JOB_STEPS},**{name:"skipped" for name in MANAGED_SPLASH_SKIPPED_JOBS}}
    if len(jobs)!=len(expected): raise ValueError("Exact managed splash build job inventory changed")
    for name,conclusion in expected.items():
        rows=[j for j in jobs if j.get("name")==name]
        if len(rows)!=1 or rows[0].get("run_attempt")!=1 or rows[0].get("status")!="completed" or rows[0].get("conclusion")!=conclusion:
            raise ValueError("Exact managed splash build job evidence changed")
        for step in MANAGED_SPLASH_JOB_STEPS.get(name,()):
            if len([v for v in rows[0].get("steps",[]) if v.get("name")==step and v.get("conclusion")=="success"])!=1:
                raise ValueError("Exact managed splash fixture or proof step absent")

SPLASH_BASE_VERSION="2026.12.28.2"
SPLASH_BASE_SOURCE="b32b7c1bc2d9e2c480c648de003afd355829b31d"
SPLASH_BASE_PINS={
    "cafe-github-core-v"+SPLASH_BASE_VERSION:{
        "cafe-core-runtime.manifest.json":"74a8612dc8a95affb5b56c7b75dd979828901ef9da0e42dadbb869fb47de3a72",
        "cafe-core-runtime.zip":"4041756a4ee7c86ed17eb58fc080ca68b7002d7cd0d226d11753a73d820f6aa2",
        "runtime-proof.jsonl":"d827509e69716560297debe3a20336ce5d7d665c3cfcf5fcd439af8929dd349d"},
    "cafe-github-core-setup-v"+SPLASH_BASE_VERSION:{
        "cafe-core-setup.zip":"c69f7f2496088730e638df392280e3b0014adac96edad8cb2bdf3e13c322c595",
        "core-setup-proof.jsonl":"8c58686777279fb9e86946b86c547340ab9dd2991d6623152208357a7d0480b1"},
}
SPLASH_RECEIPT={
    "tag":"cafe-github-core-v"+SPLASH_VERSION,"source":SPLASH_SOURCE,"runId":52361556144,"runAttempt":1,
    "artifactId":18079315222,"artifactSha256":"5a0e22a252dee322737aa55f6b2225411ba64f3737feeea1f141484662570cc5",
    "manifestSha256":"dace44ac88d3ded02fad8b2c427e4291789d8bcd280426cae959278d3c5b4159",
    "runtimeSha256":"69caec61c103b9ce9cf9b7ff641f916ce9a1b197bb9f10f6a8c66eae32dae16f",
    "proofSha256":"e43c1f818a13c5092a0d7a2d92aaa33302a55563553bb3f27199faa1b59f9c1b",
    "setupArtifactId":18077128536,"setupArtifactSha256":"24e5c7e0b8551a2d3fff623133534a9a28aaad78da70d2465fd365635f893173",
    "setupSha256":"7416d4378db507549d9b4083180cca0368a9d684c6f2197186202fbe614b88af",
    "setupProofSha256":"27a05e55300850e87cd42292eaff1c345c714a357e3e6f0eadb2d6a83a961fcf",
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


def prepare_review(api,version,source,run_id,r,diagnostic=False,comparison=False,functional=False,post370=False,splash=False):
    if splash and (not diagnostic or comparison or functional or post370):
        raise ValueError("Splash comparison requires its separate diagnostic Setup mode")
    managed_splash=splash and version==MANAGED_SPLASH_VERSION
    if splash:
        if managed_splash:
            splash_source,splash_receipt=MANAGED_SPLASH_SOURCE,MANAGED_SPLASH_RECEIPT
        elif version==SPLASH_VERSION:
            splash_source,splash_receipt=SPLASH_SOURCE,SPLASH_RECEIPT
        elif version==INLINE_SPLASH_VERSION:
            splash_source,splash_receipt=INLINE_SPLASH_SOURCE,INLINE_SPLASH_RECEIPT
        else:
            raise ValueError("Unexpected exact splash comparison version")
        if not SHA.fullmatch(splash_source) or splash_receipt is None or r!=splash_receipt or r["runAttempt"]!=1:
            raise ValueError("Exact independently verified splash build receipt not admitted")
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
    if splash:
        expected=(version,splash_source)
    if (version,source)!=expected or (r["tag"],r["source"],str(r["runId"]))!=("cafe-github-core-v"+version,source,run_id):
        raise ValueError("Unexpected reviewed Core startup candidate")
    info=prepare(api,version,source,run_id)
    baseline=(MANAGED_SPLASH_BASE_VERSION,MANAGED_SPLASH_BASE_SOURCE) if managed_splash else (SPLASH_BASE_VERSION,SPLASH_BASE_SOURCE) if splash else (COMPARISON_VERSION,COMPARISON_SOURCE) if post370 or compile_layout else (BASE_VERSION,BASE_SOURCE)
    if (info["prior_version"],info["prior_source"])!=baseline:
        raise ValueError("Expected exact immutable Core baseline")
    if (info["artifact_id"],info["artifact_sha"],info["setup_artifact_id"],info["setup_artifact_sha"])!=(str(r["artifactId"]),r["artifactSha256"],str(r["setupArtifactId"]),r["setupArtifactSha256"]):
        raise ValueError("Candidate artifact identity changed")
    run=api.get("actions/runs/"+run_id)
    if run.get("run_attempt")!=r["runAttempt"] or run.get("actor",{}).get("login")!="fabjoncela":
        raise ValueError("Candidate attempt or dispatch identity changed")
    if api.get("releases/tags/"+r["tag"],missing=True) is not None or api.get("releases/tags/cafe-github-core-setup-v"+version,missing=True) is not None:
        raise ValueError("Independent review requires an unpublished candidate")
    if splash and run.get("triggering_actor",{}).get("login")!="fabjoncela":
        raise ValueError("Splash build triggering owner changed")
    if post370 or compile_layout or splash:
        jobs=api.pages("actions/runs/"+run_id+"/jobs","jobs")
        if managed_splash: assert_managed_splash_jobs(jobs)
        for name in ("fixtures","candidate"):
            found=[j for j in jobs if j["name"]==name]
            if len(found)!=1 or found[0].get("run_attempt")!=r["runAttempt"] or found[0].get("conclusion")!="success":
                raise ValueError("Post370 build attempt evidence changed")
        if compile_layout or lazy_tools or lazy_settings or splash:
            for name in ("publish-home","continue-routine"):
                found=[j for j in jobs if j["name"]==name]
                if len(found)!=1 or found[0].get("run_attempt")!=r["runAttempt"] or found[0].get("conclusion")!="skipped":
                    raise ValueError("Detailed diagnostic candidate must be build-only")
        # Authenticated inventory includes drafts that tag lookup can omit.
        occupied={r["tag"],"cafe-github-core-setup-v"+version}
        if any(item["tag_name"] in occupied for item in api.pages("releases",None)):
            raise ValueError("Post370 candidate release destination is occupied")
    for tag,pins in (MANAGED_SPLASH_BASE_PINS if managed_splash else SPLASH_BASE_PINS if splash else POST370_BASE_PINS if post370 or compile_layout else BASE_PINS).items():
        public=api.get("releases/tags/"+tag)
        if managed_splash and (public.get("id")!=MANAGED_SPLASH_BASE_IDS[tag] or public.get("tag_name")!=tag or public.get("draft") is not False or public.get("prerelease") is not True or not public.get("published_at")):
            raise ValueError("Exact managed splash public baseline identity changed")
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
    splash=os.environ.get("SPLASH_COMPARISON_REVIEW")=="true"
    if splash and (not diagnostic or matched or comparison or functional or post370 or
                   os.environ.get("GITHUB_TRIGGERING_ACTOR")!="fabjoncela" or os.environ.get("GITHUB_RUN_ATTEMPT")!="1"):
        raise ValueError("Only first-attempt exact owner splash diagnostic comparison")
    result=prepare_review(api,os.environ["CORE_VERSION"],os.environ["CORE_SOURCE"],os.environ["CORE_BUILD_RUN"],r,diagnostic,comparison,functional,post370,splash)
    if splash:
        managed_splash=result["version"]==MANAGED_SPLASH_VERSION
        baseline_version,baseline_source,baseline_pins=(MANAGED_SPLASH_BASE_VERSION,MANAGED_SPLASH_BASE_SOURCE,MANAGED_SPLASH_BASE_PINS) if managed_splash else (SPLASH_BASE_VERSION,SPLASH_BASE_SOURCE,SPLASH_BASE_PINS)
        result["comparison_receipt"]=json.dumps({"version":baseline_version,"source":baseline_source,"assets":baseline_pins},separators=(",",":"))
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
