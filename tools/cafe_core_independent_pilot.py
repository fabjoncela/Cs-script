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


def prepare_review(api,version,source,run_id,r,diagnostic=False):
    expected=("2026.12.25.2","f895bb77a3779f3283b8db49dcd044bd4a76672d") if diagnostic else ("2026.12.25.1","2073358624a6a95c0b1f8de0da93d0ad3519f7ec")
    if (version,source)!=expected or (r["tag"],r["source"],str(r["runId"]))!=("cafe-github-core-v"+version,source,run_id):
        raise ValueError("Unexpected reviewed Core startup candidate")
    info=prepare(api,version,source,run_id)
    if (info["prior_version"],info["prior_source"])!=(BASE_VERSION,BASE_SOURCE):
        raise ValueError("Expected exact immutable Core 24.8 baseline")
    if (info["artifact_id"],info["artifact_sha"],info["setup_artifact_id"],info["setup_artifact_sha"])!=(str(r["artifactId"]),r["artifactSha256"],str(r["setupArtifactId"]),r["setupArtifactSha256"]):
        raise ValueError("Candidate artifact identity changed")
    run=api.get("actions/runs/"+run_id)
    if run.get("run_attempt")!=r["runAttempt"] or run.get("actor",{}).get("login")!="fabjoncela":
        raise ValueError("Candidate attempt or dispatch identity changed")
    if api.get("releases/tags/"+r["tag"],missing=True) is not None or api.get("releases/tags/cafe-github-core-setup-v"+version,missing=True) is not None:
        raise ValueError("Independent review requires an unpublished candidate")
    for tag,pins in BASE_PINS.items():
        public=api.get("releases/tags/"+tag)
        actual={a["name"]:a["digest"] for a in public["assets"]}
        if public.get("immutable") is not True or actual!={k:"sha256:"+v for k,v in pins.items()}:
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
    result=prepare_review(api,os.environ["CORE_VERSION"],os.environ["CORE_SOURCE"],os.environ["CORE_BUILD_RUN"],r,diagnostic)
    for source in (result["source"],result["prior_source"]):
        subprocess.run(["git","merge-base","--is-ancestor",source,head],check=True)
    with open(os.environ["GITHUB_OUTPUT"],"a",encoding="utf-8") as handle:
        for key,value in result.items(): handle.write(f"{key}={value}\n")
    print("Exact unpublished Core candidate and immutable baseline verified for independent review only")


if __name__=="__main__": main()
