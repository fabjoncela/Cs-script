#!/usr/bin/env python3
"""Pack the reviewed, exact UTF-8 CRLF FACEIT helper into the portable BAT."""
from pathlib import Path
import base64
import gzip
import io
import re
import sys

root = Path(__file__).resolve().parents[1]
bat = root / "cafe.bat"
source = (root / "faceit-helper/FaceitLogin.ahk").read_bytes()
if not source or b"\n" in source.replace(b"\r\n", b"") or source.endswith(b"\r\n"):
    raise SystemExit("FACEIT helper must match the previous here-string CRLF/no trailing newline bytes")
source.decode("utf-8", errors="strict")
raw = bat.read_bytes()
pattern = rb"(    \$packed=')[A-Za-z0-9+/=]+(' # FACEIT_HELPER_GZIP_V1)"
match = re.search(pattern, raw)
if match is None or len(re.findall(pattern, raw)) != 1:
    raise SystemExit("Missing/duplicate exact FACEIT helper pack marker")
buffer = io.BytesIO()
with gzip.GzipFile(filename='', mode='wb', compresslevel=9, fileobj=buffer, mtime=0) as archive:
    archive.write(source)
packed = base64.b64encode(buffer.getvalue())
updated = raw[:match.start()] + match.group(1) + packed + match.group(2) + raw[match.end():]
if len(updated) > 999139:
    raise SystemExit("Portable transition seed ceiling exceeded")
if "--check" in sys.argv:
    if gzip.decompress(base64.b64decode(match.group(0).split(b"'")[1], validate=True)) != source:
        raise SystemExit("Embedded FACEIT helper differs from canonical source")
else:
    bat.write_bytes(updated)
