"""Review-only exact byte qualification for retained Core manual-pilot inputs.

Never extracts, executes, installs, issues a proof, or authorizes publication.
A genuine native offline attestation and protected standard-user pilot still
must independently verify these exact bytes before any later promotion.
"""
import hashlib
import io
import json
import re
import stat
import zipfile
from cafe_core_manual_pilot_receipt_review import read_receipt

LIMIT = 8 * 1024 * 1024
RUNTIME = {
    "cafe-core-runtime.manifest.json": ("manifestSha256", 8192),
    "cafe-core-runtime.zip": ("runtimeSha256", LIMIT),
    "runtime-proof.jsonl": ("proofSha256", 4 * 1024 * 1024),
}
SETUP = {
    "cafe-core-setup.zip": ("setupSha256", 2 * 1024 * 1024),
    "core-setup-proof.jsonl": ("setupProofSha256", 4 * 1024 * 1024),
}
SETUP_CLOSURE = {
    "core-setup.json", "launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1",
    "launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1",
    "launcher/managed/CafeManagedGitHubReleaseLocator.psm1",
    "launcher/managed/CafeManagedInstallerAttestation.psm1",
    "launcher/managed/CafeManagedShortcut.psm1", "home-remote/managed/CafeManagedCore.psm1",
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def closed_json(raw):
    def unique(items):
        out = {}
        for key, value in items:
            if key in out:
                raise ValueError("Duplicate metadata key")
            out[key] = value
        return out
    return json.loads(raw.decode("utf-8"), object_pairs_hook=unique)


def checked_zip(data, limits):
    if type(data) is not bytes or not 1 <= len(data) <= LIMIT:
        raise ValueError("Unexpected exact archive size/type")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        entries = archive.infolist()
        if len(entries) != len(limits) or {i.filename for i in entries} != set(limits):
            raise ValueError("Unexpected exact archive inventory")
        result = {}
        for i in entries:
            mode = stat.S_IFMT(i.external_attr >> 16)
            if i.is_dir() or mode not in (0, stat.S_IFREG) or i.flag_bits & 1 or not 1 <= i.file_size <= limits[i.filename]:
                raise ValueError("Unsafe or oversized archive entry")
            with archive.open(i) as stream:
                data = stream.read(limits[i.filename] + 1)
            if len(data) != i.file_size:
                raise ValueError("Archive size mismatch")
            result[i.filename] = data
        return result


def qualify_closed_archive_bytes(raw_receipt, runtime_archive, setup_archive):
    """Check only the reviewed receipt and bounded, exact immutable archive bytes.

    Receipt provenance, fresh metadata, real cryptographic proof, owner approval
    and actual Windows tests remain separate. This helper has no action path.
    """
    c = read_receipt(raw_receipt)["candidate"]
    for data, key in ((runtime_archive, "artifactSha256"), (setup_archive, "setupArtifactSha256")):
        if type(data) is not bytes or not 1 <= len(data) <= LIMIT or sha(data) != c[key]:
            raise ValueError("Outer archive digest differs from reviewed receipt")
    runtime = checked_zip(runtime_archive, {key: limit for key, (_, limit) in RUNTIME.items()})
    setup = checked_zip(setup_archive, {key: limit for key, (_, limit) in SETUP.items()})
    for entries, specs in ((runtime, RUNTIME), (setup, SETUP)):
        for key, (pin, _) in specs.items():
            if sha(entries[key]) != c[pin]:
                raise ValueError("Inner archive bytes differ from reviewed receipt")
    if not c["tag"].startswith("cafe-github-core-v"):
        raise ValueError("Not an Internet Cafe family receipt")
    version = c["tag"].removeprefix("cafe-github-core-v")
    if not re.fullmatch(r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}", version):
        raise ValueError("Invalid exact Core version")
    m = closed_json(runtime["cafe-core-runtime.manifest.json"])
    package = runtime["cafe-core-runtime.zip"]
    if not isinstance(m, dict) or set(m) != {"schema","version","packageSha256","packageBytes","files","distribution"} or type(m["schema"]) is not int or m["schema"] != 2 or m["version"] != version or m["distribution"] != "InternetCafe" or m["packageSha256"] != sha(package) or type(m["packageBytes"]) is not int or m["packageBytes"] != len(package):
        raise ValueError("Unexpected exact Core manifest")
    content = checked_zip(package, {"cafe.bat": 2 * 1024 * 1024})["cafe.bat"]
    files = m["files"]
    if not isinstance(files, list) or len(files) != 1 or not isinstance(files[0], dict) or set(files[0]) != {"name","sha256","bytes"} or type(files[0]["bytes"]) is not int or files[0] != {"name": "cafe.bat", "sha256": sha(content), "bytes": len(content)}:
        raise ValueError("Core launcher bytes differ from manifest")
    markers = re.findall(rb"(?m)^# CAFE_RELEASE=([^\r\n]+)\r?$", content)
    if markers != [version.encode("ascii")]:
        raise ValueError("Core launcher version differs from receipt")
    closure = checked_zip(setup["cafe-core-setup.zip"], {name: 8192 if name=="core-setup.json" else 2*1024*1024 for name in SETUP_CLOSURE})
    meta = closed_json(closure["core-setup.json"])
    if not isinstance(meta, dict) or type(meta.get("schema")) is not int or meta != {"schema":1,"scope":"CafeInternetCafeCoreSetup","version":version,"sourceSha":c["source"]}:
        raise ValueError("Core setup scope/version/source differs from receipt")
    return {"status":"CoreArchiveBytesReviewOnlyNeedsNativeAttestationAndPilot", "schema":1,
            "candidate":c, "runtimeLauncherSha256":sha(content),
            "setupClosure":{name:sha(data) for name,data in sorted(closure.items())}}
