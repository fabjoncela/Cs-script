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
STATUS_CAPABILITY = "InstalledStatusOnlySelectionV1"
STATUS_COMPANION = "2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20"
STATUS_BYTES = 113793
STATUS_PROOF = "proof/SelectedStatusOnly/control-center-proof.jsonl"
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
    if type(value) is not dict:
        raise ValueError("unexpected plan")
    status = value.get("capability") == STATUS_CAPABILITY
    keys = ("schema", "capability", "repository", "workflow", "controller", "runtime")
    key_order(value, keys + (("selectedCompanion",) if status else ()))
    if type(value["schema"]) is not int or value["schema"] != 1 or (
        value["repository"], value["workflow"]
    ) != (REPO, WORKFLOW) or value["capability"] not in ("InstalledProofOnlyV1", ACTIVE_CAPABILITY, STATUS_CAPABILITY):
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
    if status:
        selected = value["selectedCompanion"]
        key_order(selected, ("version", "sourceSha", "tagObjectSha", "runId", "artifactId", "archiveBytes", "archiveSha256", "companionBytes", "companionSha256", "proofBytes", "proofSha256"))
        version(selected["version"])
        if selected["version"] == current["version"]:
            raise ValueError("selected companion requires a distinct Home version tag")
        for name in ("sourceSha", "tagObjectSha"):
            hexvalue(selected[name], 40)
        for name in ("archiveSha256", "proofSha256"):
            hexvalue(selected[name], 64)
        for name in ("runId", "artifactId"):
            number(selected[name])
        number(selected["archiveBytes"], 4 * 1024 * 1024)
        number(selected["proofBytes"], 4 * 1024 * 1024)
        if number(selected["companionBytes"], 128 * 1024) != STATUS_BYTES or selected["companionSha256"] != STATUS_COMPANION:
            raise ValueError("selected status-only companion must match exact reviewed subject")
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
    status = plan["capability"] == STATUS_CAPABILITY
    active = plan["capability"] in (ACTIVE_CAPABILITY, STATUS_CAPABILITY)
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
        if status:
            # Only this successor status-only host waits for the existing
            # activity lock briefly. The historical 19/20-row hosts remain
            # byte-identical. This is one capture, not an operation replay.
            text = exact_replace(text, "function Open-Installed271ReadOnlyFences(", """function Open-StatusOnlyActivityFence([string]$Path,[scriptblock]$Eligible){
    $clock=[Diagnostics.Stopwatch]::StartNew()
    do{
        if(-not (& $Eligible)){throw 'Status-only eligibility changed.'}
        $held=$null
        try{$held=[IO.FileStream]::new($Path,'Open','ReadWrite','None')}
        catch{
            $e=$_.Exception
            while($e.InnerException){$e=$e.InnerException}
            if($e -isnot [IO.IOException] -or $e.HResult -ne -2147024864){throw}
        }
        if($held){
            $keep=$false
            try{
                if($clock.ElapsedMilliseconds -gt 2500 -or -not (& $Eligible)){throw 'Status-only eligibility or deadline changed.'}
                $keep=$true
                return ,$held
            }finally{if(-not $keep){$held.Dispose()}}
        }
        $left=2500-$clock.ElapsedMilliseconds
        if($left -le 0){break}
        Start-Sleep -Milliseconds ([int][Math]::Min(125,$left))
    }while($clock.ElapsedMilliseconds -lt 2500)
    throw 'Existing status-only activity lock remained busy.'
}
function Open-Installed271ReadOnlyFences(""")
            text = exact_replace(text, "$a=[IO.FileStream]::new($ap,'Open','ReadWrite','None')", """$a=Open-StatusOnlyActivityFence $ap {
            & $install {param($p) Assert-CenterInstallPath $p $false} $ap
            (Test-NoIndependentState) -and (Test-CafeCenterHomeTransportMode $root) -and (Test-OwnerDesktop)
        }""")
            selected = plan["selectedCompanion"]
            text = exact_replace(text, "$Independent20ProofPath=Join-Path $bundleRoot 'proof/Independent20/control-center-proof.jsonl'", "$SelectedStatusOnlyProofPath=Join-Path $bundleRoot '" + STATUS_PROOF + "'")
            text = exact_replace(text, "$new=[ordered]@{family='ControlCenter';version='2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';companion=$old.companion;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'}", "$new=[ordered]@{family='Home';version='%s';source='%s';companion='%s';proof='%s'}" % (selected["version"], selected["sourceSha"], STATUS_COMPANION, selected["proofSha256"]))
            text = exact_replace(text, "$null=Hold-Exact $Independent20ProofPath 'control-center-proof.jsonl' 4MB $new.proof", "$null=Hold-Exact $SelectedStatusOnlyProofPath 'control-center-proof.jsonl' 4MB $new.proof")
            text = exact_replace(text, "$owned=& $install {param($r,$p) Open-CenterBindingSelection $r $p} $root $paths.Programs", """$owned=& $install {
        param($r,$p,$expected)
        # Separate read-only selected slot lookup. Canonical installer pin
        # and its normal binding path are never altered or temporarily set.
        $directory=Join-Path $r 'ControlCenter'
        Assert-CenterInstallPath $r $true
        Assert-CenterInstallPath $p $true
        Assert-CenterInstallPath $directory $true
        $slot=Get-CenterVersionTarget $directory $expected
        Assert-CenterInstallPath $slot $false
        $link=Join-Path $p 'Cafe Control Center.lnk'
        Assert-CenterInstallPath $link $false
        $file=$null;$linkFile=$null;$shell=$null;$keep=$false
        try{
            $file=[IO.FileStream]::new($slot,'Open','Read','Read')
            $bytes=Read-CenterInstallHeld $file
            if((Get-CenterInstallDigest $bytes) -cne $expected){throw 'Selected status-only companion digest mismatch.'}
            $linkFile=[IO.FileStream]::new($link,'Open','Read','Read')
            $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\\v1.0\\powershell.exe'
            $shell=New-Object -ComObject WScript.Shell
            if(-not (Test-CenterShortcut $shell $link $powershell (New-CenterShortcutArguments $slot $expected) $directory)){throw 'Selected status-only shortcut mismatch.'}
            $keep=$true
            return @{Path=$slot;Bytes=$bytes;Held=$file;LinkHeld=$linkFile}
        }finally{
            if(-not $keep){foreach($h in @($file,$linkFile)){if($h){$h.Dispose()}}}
            if($shell -and [Runtime.InteropServices.Marshal]::IsComObject($shell)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
        }
    } $root $paths.Programs $new.companion""")
            text = exact_replace(text, "$linkDigest=DigestHeld $owned.LinkHeld", "$linkDigest=DigestHeld $owned.LinkHeld\n    $previous=Join-Path $center ('Slots\\'+$old.companion+'\\CafeControlCenter.ps1')\n    $null=Hold-Exact $previous 'CafeControlCenter.ps1' 128KB $old.companion")
            text = exact_replace(text, "id=$old;path=$owned.Path;bundle=$SelectedHome19ProofPath", "id=$old;path=$previous;bundle=$SelectedHome19ProofPath")
            start = text.index("    $verify=Test-CafeCenterIndependentReleaseProof ")
            end = text.index("    $stage='ControllerProof'", start)
            text = text[:start] + """    $verified=& $install {param($i,$p,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)} $new $owned.Path $SelectedStatusOnlyProofPath $verifier $trustedRoot $verifierPin $rootPin
    if((DigestBytes $verified) -cne $new.companion){throw 'Exact selected status-only companion proof rejected.'}
""" + text[end:]
            text = exact_replace(text, "        return $result\n    }finally", "        return $result.Replace('InstalledActiveSelectionProofOnlyV1','InstalledStatusOnlySelectionV1')\n    }finally")
            text = exact_replace(text, '"status":"InstalledActiveSelectionProofOnlyV1"', '"status":"InstalledStatusOnlySelectionV1"')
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
        old_manifest["capability"] = plan["capability"]
    if status:
        new_rows.append((STATUS_PROOF, str(selected["proofBytes"]), selected["proofSha256"]))
        old_manifest["selectedCompanion"] = selected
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
    # Native wrapper requires the closure field to be last.
    old_manifest["hostClosureSha256"] = old_manifest.pop("hostClosureSha256")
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
    if status:
        outside_after = exact_replace(outside_after, 'InstalledSelectionBundleFence.Hold(held.Root,Rows)', 'InstalledSelectionBundleFence.HoldStatusOnly(held.Root,Rows)')
        outside_after = exact_replace(outside_after, '--verify-installed-selection', '--verify-installed-status-only-selection')
        outside_after = exact_replace(outside_after, 'InstalledActiveSelectionProofOnlyV1', STATUS_CAPABILITY)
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
