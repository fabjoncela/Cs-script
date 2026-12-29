"""Refresh the embedded feature sources while preserving Cafe's package budget."""

import argparse
import base64
import gzip
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from cafe_portable_source import check, check_index, staged_blob, read_sources, replace_source_bytes, generate


FEATURES = {
    "ConvertTo-CafeGraphicsPreset": ("Invoke-GraphicsPresetValidation.ps1", "GraphicsPresetV1.cs"),
    "Initialize-CafeGraphicsHistoryValidation": (
        "Invoke-GraphicsHistoryValidation.ps1", "Get-PinnedProfileRevision.ps1", "GraphicsHistoryV1.cs"
    ),
    "Get-CafeCS2CfgSensitivity": ("CfgSensitivityV1.cs",),
    "New-CafeGraphicsHistoryWorker": ("GraphicsHistoryBackgroundWorker.cs",),
    "New-CafeProfileHistoryWorker": ("ProfileHistoryBackgroundWorker.cs",),
    "New-CafeGitHubDeviceFlowWorker": ("GitHubDeviceFlowWorker.cs",),
    "Set-CafeCs2DriverLowLatencyUltra": ("NvidiaLowLatencyHelper.ps1",),
}

# Leave room for the existing portable-to-managed transition seed metadata.
MAX_LAUNCHER_BYTES = 999_139


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--check', action='store_true', help='Refuse stale embedded bytes without writing')
    mode.add_argument('--check-index', action='store_true', help='Verify staged shared sources and canonical BAT')
    args = parser.parse_args()
    sources = Path(__file__).resolve().parent
    root = sources.parent
    original = check_index(root) if args.check_index else check(root) if args.check else read_sources(root)
    text = original.decode("utf-8")
    for name, filenames in FEATURES.items():
        if name in ("New-CafeGitHubDeviceFlowWorker", "Set-CafeCs2DriverLowLatencyUltra"):
            # This extracted literal has exact CRLF and no final newline.
            source_bytes = (staged_blob(root, "shared-features/" + filenames[0], MAX_LAUNCHER_BYTES)
                            if args.check_index else (sources / filenames[0]).read_bytes())
            if (not source_bytes or source_bytes.endswith(b"\r\n") or b"\x00" in source_bytes
                    or b"\r" in source_bytes.replace(b"\r\n", b"")
                    or b"\n" in source_bytes.replace(b"\r\n", b"")):
                raise ValueError("Invalid exact GitHub device-flow literal encoding" if name == "New-CafeGitHubDeviceFlowWorker"
                                 else "Invalid exact NVIDIA low-latency helper literal encoding")
            source_bytes.decode("utf-8", errors="strict")
        elif args.check_index:
            source = "\0".join(staged_blob(root, "shared-features/" + filename, MAX_LAUNCHER_BYTES)
                               .decode("utf-8").replace("\r\n", "\n").replace("\r", "\n").rstrip()
                               for filename in filenames)
        else:
            source = "\0".join((sources / filename).read_text(encoding="utf-8").rstrip() for filename in filenames)
        if name not in ("New-CafeGitHubDeviceFlowWorker", "Set-CafeCs2DriverLowLatencyUltra"):
            source_bytes = source.encode("utf-8")
        start = text.index(f"function {name} {{\r\n")
        end = text.index("\r\nfunction ", start)
        matches = list(re.finditer(r"Expand-CafeFeatureSource '([A-Za-z0-9+/=]+)'", text[start:end]))
        if len(matches) != 1:
            raise SystemExit(f"Expected one embedded source in {name}.")

        match = matches[0]
        if gzip.decompress(base64.b64decode(match[1])) == source_bytes:
            continue
        payload = base64.b64encode(gzip.compress(source_bytes, mtime=0)).decode("ascii")
        text = text[: start + match.start(1)] + payload + text[start + match.end(1) :]

    updated = text.encode("utf-8")
    if len(updated) > MAX_LAUNCHER_BYTES:
        raise SystemExit(f"Packed launcher would exceed the {MAX_LAUNCHER_BYTES:,}-byte seed budget ({len(updated):,}).")
    if updated != original:
        if args.check or args.check_index:
            raise SystemExit('Embedded source bytes differ; regenerate and review the BAT.')
        replace_source_bytes(root, original, updated)
    elif not (args.check or args.check_index):
        generate(root)
    print(f"Embedded sources are current ({len(updated)} launcher bytes).")


if __name__ == "__main__":
    main()
