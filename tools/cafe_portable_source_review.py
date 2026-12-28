"""Stage-1 read-only split/join review of the exact portable BAT.

Parts are byte ranges, not independently runnable PowerShell modules. No path
can be used to overwrite cafe.bat. Generated output is review-only, not proof.
"""
import argparse
import hashlib
import json
import re
import stat
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAX_BYTES = 999_139  # same transition-seed budget as shared-features/pack_sources.py
LAYOUT = (
    ("00-batch.part", None),
    ("01-bootstrap.part", b"# POWERSHELL_GUI"),
    ("02-timing-logging.part", b"function Start-CafeTimingOperation {"),
    ("03-apps-hardware.part", b"function Find-App {"),
    ("04-steam-cfg-home-safety.part", b"function Get-SteamLibraryCachePath {"),
    ("05-update-app-launch.part", b"function Get-GitBlobSha {"),
    ("06-graphics-capture-history.part", b"function ConvertTo-CafeGraphicsPreset {"),
    ("07-faceit.part", b"function Get-FaceitAutomationSettings {"),
    ("08-profile-storage-sync.part", b"function Export-ProfileValues {"),
    ("09-profile-editor-logitech.part", b"function New-EditorLabel {"),
    ("10-actions.part", b"function Get-CafeDashboardEvidenceState {"),
    ("11-dashboard-startup.part", b"function New-CafeLabel {"),
)
NAMES = tuple(name for name, _ in LAYOUT)
MANIFEST = "manifest.json"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def require_regular(path, directory=False):
    mode = path.lstat()
    check = stat.S_ISDIR if directory else stat.S_ISREG
    if not check(mode.st_mode) or getattr(mode, "st_file_attributes", 0) & 0x400:
        raise ValueError(f"Non-regular or redirected review entry: {path.name}")
    return mode


def read_bounded(path, limit):
    if require_regular(path).st_size > limit:
        raise ValueError(f"Oversized review entry: {path.name}")
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"Oversized review entry: {path.name}")
    return data


def split_bytes(data):
    if not (0 < len(data) <= MAX_BYTES and data.startswith(b"@echo off\r\n") and data.endswith(b"\r\n")):
        raise ValueError("Invalid portable size or envelope")
    if b"\x00" in data:
        raise ValueError("Portable BAT cannot contain NUL bytes")
    data.decode("utf-8", errors="strict")
    if b"\n" in data.replace(b"\r\n", b"") or b"\r" in data.replace(b"\r\n", b""):
        raise ValueError("Portable BAT must contain only CRLF line endings")
    lines = data.split(b"\r\n")
    for marker in (b"# POWERSHELL_GUI", b"# CAFE_SHARED_MANAGED_V1", b"# CAFE_HOME_REMOTE_V1"):
        if lines.count(marker) != 1 or marker not in lines[:32]:
            raise ValueError("Invalid portable header marker")
    release_markers = [line for line in lines if line.startswith(b"# CAFE_RELEASE=")]
    if len(release_markers) != 1 or release_markers[0] not in lines[:32] or not re.fullmatch(rb"# CAFE_RELEASE=\d{4}\.\d{2}\.\d{2}\.\d+", release_markers[0]):
        raise ValueError("Expected exactly one portable release marker")
    starts = [0]
    for name, anchor in LAYOUT[1:]:
        matches = list(re.finditer(rb"(?m)^" + re.escape(anchor) + rb"\r$", data))
        if len(matches) != 1 or matches[0].start() <= starts[-1]:
            raise ValueError(f"Missing, duplicate or reordered boundary: {name}")
        starts.append(matches[0].start())
    ends = starts[1:] + [len(data)]
    return {name: data[a:b] for name, a, b in zip(NAMES, starts, ends)}


def manifest_for(data, parts):
    return {"schema": 1, "layout": "portable-source-review-v1", "bytes": len(data),
            "sha256": digest(data), "parts": [{"name": name, "bytes": len(parts[name]),
                                               "sha256": digest(parts[name])} for name in NAMES]}


def write_new(path, data):
    with path.open("xb") as stream:
        stream.write(data)


def export_parts(data, bundle):
    parts = split_bytes(data)
    require_regular(bundle, directory=True)
    if any(bundle.iterdir()):
        raise ValueError("Review bundle must be fresh and empty")
    for name, payload in parts.items():
        write_new(bundle / name, payload)
    manifest = manifest_for(data, parts)
    write_new(bundle / MANIFEST, (json.dumps(manifest, indent=2) + "\n").encode("utf-8"))
    return manifest


def unique_object(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError("Duplicate manifest key")
        result[key] = value
    return result


def join_parts(bundle):
    require_regular(bundle, directory=True)
    if set(p.name for p in bundle.iterdir()) != set(NAMES) | {MANIFEST}:
        raise ValueError("Unexpected review bundle inventory")
    raw = read_bounded(bundle / MANIFEST, 8192)
    manifest = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object)
    if not isinstance(manifest, dict) or type(manifest.get("schema")) is not int or type(manifest.get("bytes")) is not int:
        raise ValueError("Invalid review manifest")
    entries = manifest.get("parts")
    if not isinstance(entries, list) or len(entries) != len(NAMES):
        raise ValueError("Invalid part inventory")
    parts = {}
    total = 0
    for name, entry in zip(NAMES, entries):
        if not isinstance(entry, dict) or entry.get("name") != name or type(entry.get("bytes")) is not int:
            raise ValueError("Unexpected part manifest entry")
        length = entry["bytes"]
        if not 0 < length <= MAX_BYTES - total:
            raise ValueError("Invalid part length")
        payload = read_bounded(bundle / name, length)
        if len(payload) != length or digest(payload) != entry.get("sha256"):
            raise ValueError(f"Part digest/size mismatch: {name}")
        parts[name] = payload
        total += length
    data = b"".join(parts.values())
    if manifest != manifest_for(data, parts) or split_bytes(data) != parts:
        raise ValueError("Bundle digest, schema or exact section boundary mismatch")
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check", help="Round-trip current checkout in disposable temporary output")
    sub.add_parser("anchors", help="List function boundaries for the native parser fixture")
    sub.add_parser("split", help="Export current checkout to a fresh OS temporary directory")
    join = sub.add_parser("join", help="Reassemble a closed review bundle in a fresh OS temporary directory")
    join.add_argument("bundle", type=Path)
    args = parser.parse_args()
    if args.command == "anchors":
        for _, anchor in LAYOUT[2:]:
            print(anchor.decode("ascii").split()[1])
    elif args.command == "join":
        data = join_parts(args.bundle)
        out = Path(tempfile.mkdtemp(prefix="CafePortableJoined-")) / "cafe.review.bat"
        write_new(out, data)
        print(out, len(data), digest(data))
    else:
        original = read_bounded(ROOT / "cafe.bat", MAX_BYTES)
        if args.command == "split":
            bundle = Path(tempfile.mkdtemp(prefix="CafePortableParts-"))
            export_parts(original, bundle)
            print(bundle, len(original), digest(original))
        else:
            with tempfile.TemporaryDirectory(prefix="CafePortableReview-") as temporary:
                bundle = Path(temporary) / "parts"
                bundle.mkdir()
                export_parts(original, bundle)
                rebuilt = Path(temporary) / "cafe.review.bat"
                write_new(rebuilt, join_parts(bundle))
                if read_bounded(rebuilt, MAX_BYTES) != original:
                    raise ValueError("Exact portable round-trip differs")
            print(f"Exact portable round-trip PASS: {len(original)} bytes, {digest(original)}")


if __name__ == "__main__":
    main()
