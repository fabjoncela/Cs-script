"""Canonical portable source generation. Writes only this development checkout."""
import argparse
import os
import re
import subprocess
import tempfile
from pathlib import Path

from cafe_portable_source_review import MAX_BYTES, NAMES, read_bounded, require_regular, split_bytes

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = "launcher/portable-source"
HEADER = "01-bootstrap.part"
RELEASE = re.compile(rb"(?m)^# CAFE_RELEASE=(\d{4}\.\d{2}\.\d{2}\.\d+)\r$")
VERSION = re.compile(r"\d{4}\.\d{2}\.\d{2}\.\d+", re.ASCII)


def assemble(parts):
    if tuple(parts) != NAMES or sum(map(len, parts.values())) > MAX_BYTES:
        raise ValueError("Invalid canonical part inventory or size")
    data = b"".join(parts.values())
    if split_bytes(data) != parts:
        raise ValueError("Canonical part boundaries differ from the fixed layout")
    if len(RELEASE.findall(parts[HEADER])) != 1:
        raise ValueError("Release marker must belong to the canonical bootstrap section")
    return data


def read_sources(root):
    require_regular(root, directory=True)
    require_regular(root / "launcher", directory=True)
    directory = root / SOURCE_DIR
    require_regular(directory, directory=True)
    if {p.name for p in directory.iterdir()} != set(NAMES):
        raise ValueError("Unexpected canonical source file inventory")
    parts = {}
    remaining = MAX_BYTES
    for name in NAMES:
        payload = read_bounded(directory / name, remaining)
        parts[name] = payload
        remaining -= len(payload)
    return assemble(parts)


def check(root=ROOT):
    data = read_sources(root)
    if read_bounded(root / "cafe.bat", MAX_BYTES) != data:
        raise ValueError("Generated cafe.bat is stale or directly edited; regenerate from canonical source")
    return data


def git_bytes(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], check=True, stdout=subprocess.PIPE).stdout


def staged_blob(root, path, limit):
    size = int(git_bytes(root, "cat-file", "-s", f":{path}").strip())
    if not 0 < size <= limit:
        raise ValueError("Oversized or empty staged source blob")
    data = git_bytes(root, "show", f":{path}")
    if len(data) != size:
        raise ValueError("Staged source changed while reading")
    return data


def check_index(root=ROOT):
    entries = git_bytes(root, "ls-files", "--stage", "-z", "--", SOURCE_DIR, "cafe.bat").decode("utf-8").split("\0")[:-1]
    paths = []
    for entry in entries:
        metadata, path = entry.split("\t", 1)
        mode, _, stage = metadata.split()
        if mode != "100644" or stage != "0":
            raise ValueError("Unexpected staged source mode or unresolved stage")
        paths.append(path)
    required = {f"{SOURCE_DIR}/{name}" for name in NAMES} | {"cafe.bat"}
    if set(paths) != required or len(paths) != len(required):
        raise ValueError("Unexpected staged canonical source inventory")
    parts = {}
    remaining = MAX_BYTES
    for name in NAMES:
        payload = staged_blob(root, f"{SOURCE_DIR}/{name}", remaining)
        parts[name] = payload
        remaining -= len(payload)
    data = assemble(parts)
    if staged_blob(root, "cafe.bat", MAX_BYTES) != data:
        raise ValueError("Staged cafe.bat differs from staged canonical source; stage both")
    return data


def replace_file(path, data):
    # All destination paths are fixed checkout files. A failure leaves parity
    # checks failing; no partial output may be treated as a valid generated BAT.
    require_regular(path)
    with tempfile.NamedTemporaryFile(prefix=".cafe-source-", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        stream.write(data)
    try:
        os.replace(temporary, path)
    finally:
        if temporary.exists():
            temporary.unlink()


def generate(root=ROOT):
    data = read_sources(root)
    output = root / "cafe.bat"
    if read_bounded(output, MAX_BYTES) != data:
        replace_file(output, data)
    return check(root)


def replace_source_bytes(root, expected, updated):
    # For existing source-derived writers only (version and embedded features).
    # Validate the full candidate before touching any file; do not reverse-import
    # cafe.bat or accept caller-selected output paths.
    if read_sources(root) != expected:
        raise ValueError("Canonical source changed during preparation")
    before, after = split_bytes(expected), split_bytes(updated)
    assemble(after)
    for name in NAMES:
        if before[name] != after[name]:
            replace_file(root / SOURCE_DIR / name, after[name])
    return generate(root)


def bump(root, expected_version, next_version):
    if not VERSION.fullmatch(expected_version) or not VERSION.fullmatch(next_version):
        raise ValueError("Invalid version marker")
    original = check(root)
    marker = RELEASE.findall(original)
    if marker != [expected_version.encode("ascii")]:
        raise ValueError("Canonical release version does not match the expected marker")
    next_marker = b"# CAFE_RELEASE=" + next_version.encode("ascii") + b"\r"
    updated = RELEASE.sub(lambda _: next_marker, original, count=1)
    return replace_source_bytes(root, original, updated)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    verify = sub.add_parser("check")
    verify.add_argument("--index", action="store_true")
    sub.add_parser("generate")
    marker = sub.add_parser("bump-marker")
    marker.add_argument("expected")
    marker.add_argument("next")
    args = parser.parse_args()
    if args.command == "check":
        data = check_index() if args.index else check()
    elif args.command == "generate":
        data = generate()
    else:
        data = bump(ROOT, args.expected, args.next)
    print(f"Canonical portable source {args.command} PASS: {len(data)} bytes")


if __name__ == "__main__":
    main()
