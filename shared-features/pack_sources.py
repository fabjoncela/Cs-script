"""Refresh the embedded feature sources while preserving Cafe's package budget."""

import argparse
import base64
import gzip
import re
from pathlib import Path


FEATURES = {
    "ConvertTo-CafeGraphicsPreset": ("Invoke-GraphicsPresetValidation.ps1", "GraphicsPresetV1.cs"),
    "Initialize-CafeGraphicsHistoryValidation": (
        "Invoke-GraphicsHistoryValidation.ps1", "Get-PinnedProfileRevision.ps1", "GraphicsHistoryV1.cs"
    ),
    "Get-CafeCS2CfgSensitivity": ("CfgSensitivityV1.cs",),
    "New-CafeGraphicsHistoryWorker": ("GraphicsHistoryBackgroundWorker.cs",),
    "New-CafeProfileHistoryWorker": ("ProfileHistoryBackgroundWorker.cs",),
}

# Leave room for the existing portable-to-managed transition seed metadata.
MAX_LAUNCHER_BYTES = 999_139


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Refuse stale embedded bytes without writing')
    args = parser.parse_args()
    sources = Path(__file__).resolve().parent
    launcher = sources.parent / "cafe.bat"
    original = launcher.read_bytes()
    text = original.decode("utf-8")
    for name, filenames in FEATURES.items():
        source = "\0".join((sources / filename).read_text(encoding="utf-8").rstrip() for filename in filenames)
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
        if args.check:
            raise SystemExit('Embedded source bytes differ; regenerate and review the BAT.')
        launcher.write_bytes(updated)
    print(f"Embedded sources are current ({len(updated)} launcher bytes).")


if __name__ == "__main__":
    main()
