"""Deterministic, disarmed installed-only host resource generation.

Input is an independently reviewed exact immutable release plan and its
externally approved digest, not Latest, installed-state self-report or a URL.
This tool never downloads, signs, compiles, invokes, admits, or installs a host.
The complete build must separately verify exact API metadata and real proof.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import re
from pathlib import Path

REPO = "fabjoncela/Cs-script"
WORKFLOW = ".github/workflows/cafe-managed-github-release.yml"
VERSION = "2026.12.27.1"
CONTROLLER = "2026.12.26.6"
CONTROLLER_SOURCE = "555e0cb0227683f16892f19279eb5c94f964e2f0"
CONTROLLER_EXE = "93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894"
CONTROLLER_PROOF = "2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1"
ROOT = "launcher/control-center/"
NATIVE = ROOT + "native/"
ADAPTER = NATIVE + "NativeInstalled271Adapter.ps1"
RECEIPT = ROOT + "CafeCenterInstalled271ReceiptReview.psm1"
SELECTION = ROOT + "CafeCenterIndependentActiveSelectionReview.psm1"
ACTIVE_CAPABILITY = "InstalledActiveSelectionProofOnlyV1"
HOST = NATIVE + "NativeInstalled271Capture.cs"
MANIFEST = NATIVE + "installed-proof-271.review.json"
PROOF_PREFIX = "proof/HomeRuntime271/"
ASSETS = ("cafe-home-runtime.manifest.json", "cafe-home-runtime.zip", "runtime-proof.jsonl")
OLD_DIGESTS = (
    "be4501b8788d0549b378e1ff278910228a39a461b037928c6b7743c13cdfe530",
    "459ac1dc953704ec48164ef0016f37a68f35a18e24e4438265d744fe79b1b3b2",
    "d17884e66acf05207263533dd8326c5bc1d301088ceadbc2c0b365de6503e1eb",
)
OLD_SOURCE = "8f53b2a87694ecf1dbb0303f1e35a24d92ee56eb"
OLD_AGENT = "ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98"
OLD_LAUNCHER = "67dfefce74b47d5277435ab5bc376ef0bdb1f4c1956006782398dfc0a0938754"
ROW = re.compile(r'new \[\] \{"([^"]+)", "([0-9]+)", "([a-f0-9]{64})"\}')
ROWS_BLOCK = re.compile(r'(internal static readonly string\[\]\[\] Rows = \{\n).*?(\n        \};)', re.S)


def canonical(value: object) -> bytes:
    return json.dumps(value, separators=(",", ":"), ensure_ascii=True).encode("ascii")


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def key_order(record: object, keys: tuple[str, ...]) -> None:
    if type(record) is not dict or tuple(record) != keys:
        raise ValueError("unexpected plan fields/order")


def hexvalue(value: object, count: int) -> str:
    if type(value) is not str or not re.fullmatch(r"[a-f0-9]{%d}" % count, value):
        raise ValueError("invalid exact digest")
    return value


def number(value: object, ceiling: int = (1 << 53) - 1) -> int:
    if type(value) is not int or not 1 <= value <= ceiling:
        raise ValueError("invalid exact numeric identity")
    return value


def version(value: object) -> str:
    if type(value) is not str or not re.fullmatch(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}", value):
        raise ValueError("invalid runtime version")
    d = datetime.date.fromisoformat(value[:10].replace(".", "-"))
    if (d, int(value[11:])) < (datetime.date(2026, 12, 27), 1):
        raise ValueError("runtime below independently reviewed floor")
    return value


def validate_plan(raw: bytes, approved_sha256: str) -> dict:
    if not 1 <= len(raw) <= 8192 or digest(raw) != hexvalue(approved_sha256, 64):
        raise ValueError("plan digest mismatch")
    value = json.loads(raw.decode("ascii"))
    if raw != canonical(value):
        raise ValueError("noncanonical plan bytes")
    key_order(value, ("schema", "capability", "repository", "workflow", "controller", "runtime"))
    if type(value["schema"]) is not int or value["schema"] != 1 or (
        value["repository"], value["workflow"]
    ) != (REPO, WORKFLOW) or value["capability"] not in ("InstalledProofOnlyV1", ACTIVE_CAPABILITY):
        raise ValueError("wrong installed-only plan capability")
    ctrl = value["controller"]
    key_order(ctrl, ("version", "sourceSha", "exeSha256", "proofSha256"))
    if tuple(ctrl.values()) != (CONTROLLER, CONTROLLER_SOURCE, CONTROLLER_EXE, CONTROLLER_PROOF):
        raise ValueError("unsupported controller identity; requires separate review")
    current = value["runtime"]
    key_order(current, ("version", "sourceSha", "tagObjectSha", "releaseId", "assets", "agentSha256", "launcherSha256"))
    version(current["version"])
    hexvalue(current["sourceSha"], 40)
    hexvalue(current["tagObjectSha"], 40)
    number(current["releaseId"])
    hexvalue(current["agentSha256"], 64)
    hexvalue(current["launcherSha256"], 64)
    if type(current["assets"]) is not list or len(current["assets"]) != len(ASSETS):
        raise ValueError("wrong closed asset inventory")
    seen = set()
    for expected, asset in zip(ASSETS, current["assets"]):
        key_order(asset, ("name", "id", "bytes", "sha256"))
        if asset["name"] != expected:
            raise ValueError("wrong exact asset identity")
        aid = number(asset["id"])
        number(asset["bytes"], 4096 if expected.endswith(".manifest.json") else 2 * 1024 * 1024)
        hexvalue(asset["sha256"], 64)
        if aid in seen:
            raise ValueError("duplicate asset id")
        seen.add(aid)
    return value


def source_bytes(repo: Path, path: str) -> bytes:
    if path not in (ADAPTER, RECEIPT, HOST, MANIFEST):
        raise ValueError("not a fixed generated source path")
    value = (repo / path).read_bytes()
    # Source files use canonical LF here; the native wrapper template is not
    # a resource. Windows checkout may use CRLF for that template.
    return value.replace(b"\r\n", b"\n")


def closure(rows: list[tuple[str, str, str]]) -> str:
    return digest("".join("|".join(row) + "\n" for row in sorted(rows)).encode("ascii"))


def generate(repo: Path, plan: dict) -> dict[str, bytes]:
    """Generate only four fixed in-memory source blobs. No runtime proof."""
    current = plan["runtime"]
    old_manifest_bytes = source_bytes(repo, MANIFEST)
    old_manifest = json.loads(old_manifest_bytes)
    old_host = source_bytes(repo, HOST).decode("utf-8")
    rows = ROW.findall(old_host)
    if len(rows) != 19 or len({r[0] for r in rows}) != 19:
        raise ValueError("unexpected template row closure")
    original = {r[0]: r for r in rows}
    fixed_runtime = {
        "runtimeVersion": VERSION, "runtimeSource": OLD_SOURCE,
        "agentSha256": OLD_AGENT, "launcherSha256": OLD_LAUNCHER,
        "runtimeManifestSha256": OLD_DIGESTS[0], "runtimeZipSha256": OLD_DIGESTS[1],
        "runtimeProofSha256": OLD_DIGESTS[2],
    }
    if any(old_manifest.get(k) != v for k, v in fixed_runtime.items()):
        raise ValueError("reviewed template identity changed")
    if old_manifest.get("operationAuthority") != "None" or old_manifest.get("controlsEnabled") is not False:
        raise ValueError("reviewed template authority changed")
    if closure([r for r in rows if r[0] != MANIFEST]) != old_manifest["hostClosureSha256"]:
        raise ValueError("template closure mismatch")
    for path in (ADAPTER, RECEIPT, MANIFEST):
        data = source_bytes(repo, path)
        if original.get(path) != (path, str(len(data)), digest(data)):
            raise ValueError("template resource digest mismatch")
    for name, sha in zip(ASSETS, OLD_DIGESTS):
        if original.get(PROOF_PREFIX + name, (None, None, None))[2] != sha:
            raise ValueError("template proof identity changed")

    replacement = {
        VERSION: current["version"],
        re.escape(VERSION): re.escape(current["version"]),
        OLD_SOURCE: current["sourceSha"],
        OLD_AGENT: current["agentSha256"],
        OLD_LAUNCHER: current["launcherSha256"],
        **{old: asset["sha256"] for old, asset in zip(OLD_DIGESTS, current["assets"])},
    }
    substitution = re.compile("|".join(re.escape(key) for key in sorted(replacement, key=len, reverse=True)))
    render = lambda s: substitution.sub(lambda m: replacement[m.group(0)], s)
    adapter = render(source_bytes(repo, ADAPTER).decode("utf-8")).encode("utf-8")
    receipt = render(source_bytes(repo, RECEIPT).decode("utf-8")).encode("utf-8")
    active = plan["capability"] == ACTIVE_CAPABILITY
    if active:
        def exact_replace(text: str, old: str, new: str) -> str:
            if text.count(old) != 1:
                raise ValueError("active-selection reviewed insertion point changed")
            return text.replace(old, new)
        text = adapter.decode("utf-8")
        text = exact_replace(text, "$observation=Import-Module", "$selectionReader=Import-Module (Join-Path $centerSource 'CafeCenterIndependentActiveSelectionReview.psm1') -PassThru -DisableNameChecking\n$observation=Import-Module")
        text = exact_replace(text, "$a=[IO.FileStream]::new($ap,'Open','Read','None')", "$a=[IO.FileStream]::new($ap,'Open','ReadWrite','None')")
        text = exact_replace(text, "$inventory=Get-LegacyInventory $controllerLease", """$selectionResources=& $selectionReader {param($f,$hash,$inv,$d) Open-ExactControllerSelectionResources $f $hash $inv 41 $d (Get-HeldSelectionFenceType)} $controllerLease $ApprovedControllerSha256 $legacyInventoryPin $bundleRoot
    try{""")
        text = exact_replace(text, "    }finally{if($again){$again.Held.Dispose()}}", "    }finally{if($again){$again.Held.Dispose()}}\n    }finally{if($selectionResources){$selectionResources.Dispose()}}")
        old = "$stage='Projection';$result=& $observation {param($r,$s,$o,$a,$b) Get-CafeCenterInstalled271ReceiptReview $r $s $o $a $b} $receipt $started $observed $scopeBefore $scopeAfter"
        new = """$stage='Projection'
        $scopeExact=& $observation {param($a,$b) Test-CafeCenterInstalled271ScopeReview $a $b} $scopeBefore $scopeAfter
        if($scopeExact -isnot [bool] -or -not $scopeExact){return 'ScopeRecheck'}
        $activeSelection=& $selectionReader {param($resources,$f,$r,$owner,$ctrl,$pair,$version,$source) Read-CafeCenterIndependentActiveSelection $resources $f $r $owner $ctrl $pair $version $source} $selectionResources $activity $managed $actor.User.Value $ApprovedControllerSha256 $bound.Pair $runtimeVersion $runtimeSource
        if($activeSelection -cne 'ActiveSelectionVerifiedReviewOnly'){return 'SelectionProof'}
        if(-not(Test-NoIndependentState) -or -not(Test-CafeCenterHomeTransportMode $root) -or -not(Test-OwnerDesktop) -or (Read-CommitSnapshot) -cne $afterSnapshot){return 'ScopeRecheck'}
        $observed=[DateTime]::UtcNow.Ticks
        $result=& $selectionReader {param($s,$old,$ctrl,$cv,$rv,$agent,$launcher,$verified,$start,$observed,$now) Get-IndependentInstalledSelectionReceipt $s $old $ctrl $cv $rv $agent $launcher $verified $start $observed $now} $activeSelection $receipt $ApprovedControllerSha256 $controllerVersion $runtimeVersion '__AGENT__' '__LAUNCHER__' $scopeExact $started $observed ([DateTime]::UtcNow.Ticks)""".replace("__AGENT__", current["agentSha256"]).replace("__LAUNCHER__", current["launcherSha256"])
        text = exact_replace(text, old, new)
        text = exact_replace(text, "if($result -ceq 'InstalledProofUnavailable')", "if($result -ceq 'InstalledSelectionUnavailable')")
        text = exact_replace(text, '"status":"InstalledProofOnlyV1"', '"status":"InstalledActiveSelectionProofOnlyV1"')
        text = exact_replace(text, '","observedUtcTicks":[1-9][0-9]{17}', '","nativeStatus":"(?:Unknown|HomeRuntimeVerified)","observedUtcTicks":[1-9][0-9]{17}')
        text = exact_replace(text, "'ScopeFence','ScopeRecheck','Projection'", "'ScopeFence','ScopeRecheck','Projection','SelectionProof'")
        adapter = text.encode("utf-8")
    new_rows = []
    proof_rows = {PROOF_PREFIX + a["name"]: a for a in current["assets"]}
    for path, size, sha in rows:
        if path == MANIFEST:
            continue
        if path in (ADAPTER, RECEIPT):
            data = adapter if path == ADAPTER else receipt
            size, sha = str(len(data)), digest(data)
        elif path in proof_rows:
            asset = proof_rows[path]
            size, sha = str(asset["bytes"]), asset["sha256"]
        new_rows.append((path, size, sha))
    if active:
        selection = (repo / SELECTION).read_bytes()
        if selection != selection.replace(b"\r\n", b"\n"):
            raise ValueError("active selection resource must be exact LF")
        new_rows.append((SELECTION, str(len(selection)), digest(selection)))
        old_manifest["capability"] = ACTIVE_CAPABILITY
    old_manifest.update(
        runtimeVersion=current["version"],
        runtimeRef="refs/tags/cafe-github-home-v" + current["version"],
        runtimeSource=current["sourceSha"],
        runtimeManifestSha256=current["assets"][0]["sha256"],
        runtimeZipSha256=current["assets"][1]["sha256"],
        runtimeProofSha256=current["assets"][2]["sha256"],
        agentSha256=current["agentSha256"], launcherSha256=current["launcherSha256"],
        hostClosureSha256=closure(new_rows),
    )
    manifest = canonical(old_manifest)
    new_rows.append((MANIFEST, str(len(manifest)), digest(manifest)))
    body = "\n".join('            new [] {"%s", "%s", "%s"},' % row for row in new_rows)
    # Substitute remaining fixed literals in the wrapper only after replacing
    # the rows, so generated new values cannot be recursively interpreted.
    # Work on the non-row portions independently to prevent cascading inputs.
    match = ROWS_BLOCK.search(old_host)
    if not match or len(ROWS_BLOCK.findall(old_host)) != 1:
        raise ValueError("reviewed host row block changed")
    old_closure = json.loads(old_manifest_bytes)["hostClosureSha256"]
    outside_before = render(old_host[:match.start()])
    outside_after = render(old_host[match.end():]).replace(old_closure, old_manifest["hostClosureSha256"])
    if active:
        outside_after = exact_replace(outside_after, 'args[0] != "--verify-installed"', 'args[0] != "--verify-installed-selection"')
        outside_after = exact_replace(outside_after, '""InstalledProofOnlyV1""', '""InstalledActiveSelectionProofOnlyV1""')
        outside_after = exact_replace(outside_after, '",""observedUtcTicks"":([1-9][0-9]{17})', '",""nativeStatus"":""(?:Unknown|HomeRuntimeVerified)"",""observedUtcTicks"":([1-9][0-9]{17})')
        outside_after = exact_replace(outside_after, '|ScopeRecheck|Projection)', '|ScopeRecheck|Projection|SelectionProof)')
        outside_after = exact_replace(outside_after, 'using (var held=new HeldReviewResources(assembly,Rows)) {', '''using (var selectedImage=new FileStream(assembly.Location,FileMode.Open,FileAccess.Read,FileShare.Read))
                using (var held=new HeldReviewResources(assembly,Rows))
                using (var bundleFence=InstalledSelectionBundleFence.Hold(held.Root,Rows)) {
                    RequireSafeExecutable(assembly.Location);
                    if(selectedImage.Length<1 || selectedImage.Length>4*1024*1024) return 72;
                    string selectedSha;
                    using (var sha=System.Security.Cryptography.SHA256.Create()) selectedSha=BitConverter.ToString(sha.ComputeHash(selectedImage)).Replace("-","").ToLowerInvariant();
                    selectedImage.Position=0;''')
        outside_after = exact_replace(outside_after, 'using (var child=Process.Start(info)) {', 'if(!bundleFence.Matches()) return 72;\n                    using (var child=Process.Start(info)) {')
        outside_after = exact_replace(outside_after, 'string response=new string(buffer,0,count);', 'if(!bundleFence.Matches()) return 72;\n                        string response=new string(buffer,0,count);')
        outside_after = exact_replace(outside_after, 'env.Clear();', 'env.Clear();\n                    env["CAFE_CENTER_SELECTION_NATIVE_PATH"]=assembly.Location;\n                    env["CAFE_CENTER_SELECTION_NATIVE_SHA256"]=selectedSha;')
    host = (outside_before + match[1] + body + match[2] + outside_after).encode("utf-8")
    return {ADAPTER: adapter, RECEIPT: receipt, HOST: host, MANIFEST: manifest}


def write_generated(repo: Path, source: Path, expected: str, output: Path) -> None:
    raw = source.read_bytes()
    plan = validate_plan(raw, expected)
    generated = generate(repo, plan)
    # Fresh caller-selected scratch only; never overwrite checkout or existing
    # state. All output names are fixed by the reviewed source.
    output = output.resolve()
    repo = repo.resolve()
    if output == repo or repo in output.parents or output.exists():
        raise ValueError("fresh outside-repository scratch required")
    output.mkdir(parents=False, exist_ok=False)
    for name, data in generated.items():
        p = output / name
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("xb") as stream:
            stream.write(data)
    with (output / "approved-plan.json").open("xb") as stream:
        stream.write(raw)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=Path, required=True)
    parser.add_argument("--plan", type=Path, required=True)
    parser.add_argument("--approved-sha256", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    write_generated(args.repo, args.plan, args.approved_sha256, args.output)
    print("Generated exact source-only installed-proof review closure; no host built or admitted.")


if __name__ == "__main__":
    main()
