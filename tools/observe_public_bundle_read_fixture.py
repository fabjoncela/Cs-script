#!/usr/bin/env python3
"""Read actual pinned backend GET responses on a disposable loopback DB only."""
from __future__ import annotations

import argparse
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import urllib.error
import urllib.request
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
BACKEND_SOURCE = "444b087fff698a17124ffcbd60d43efef8a08e9b"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise RuntimeError("unexpected fixture redirect")


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--backend-checkout", required=True, type=Path)
    backend = args.parse_args().backend_checkout.resolve()
    def git(*argv):
        return subprocess.check_output(["git", "--no-replace-objects", "-C", str(backend), *argv])
    if git("rev-parse", "HEAD").decode().strip() != BACKEND_SOURCE or git("status", "--porcelain", "--untracked-files=all").strip():
        raise SystemExit("fixture requires clean tracked pinned backend source")
    for name in ("server.py", "validation.py", "error_reports.py"):
        path = backend / name
        if path.is_symlink() or path.read_bytes().replace(b"\r\n", b"\n") != git("show", BACKEND_SOURCE + ":" + name).replace(b"\r\n", b"\n"):
            raise SystemExit("backend fixture source differs from exact revision")
    sys.path.insert(0, str(backend))
    catalogue = json.loads((ROOT / "tools/fixtures/shared-schema-v1.json").read_text(encoding="utf-8"))["catalogue"]
    cases = []
    # Clear inherited service credentials and proxy configuration. No production
    # endpoint can be selected; seed only this temporary SQLite, no API write.
    with tempfile.TemporaryDirectory(prefix="cafe-public-bundle-review-") as temp:
        safe_env = {k: os.environ[k] for k in ("SYSTEMROOT", "WINDIR", "TEMP", "TMP", "PATH") if k in os.environ}
        with patch.dict(os.environ, {**safe_env, "CAFELAUNCHER_DATA_DIR": temp}, clear=True), contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
            import server
            import validation
            if server._db_path() != Path(temp).resolve() / "cafelauncher.sqlite3":
                raise SystemExit("unexpected fixture data directory")
            server._initialize()
            expected = {}
            with server._connect() as connection:
                for index, name in enumerate(validation.PROFILE_CFG_FILES, start=1):
                    profile = validation.normalize_profile(name, {"SchemaVersion": 1, "ProfileName": name})
                    graphics = json.loads((ROOT / "graphics" / (name + ".json")).read_text(encoding="utf-8"))
                    graphics = validation.normalize_graphics(name, graphics, profile)
                    cfg = '// synthetic fixture\r\nsensitivity "1.2"\r\nbind r +reload\r\n'
                    validation.validate_cfg(cfg)
                    revision = index + 1
                    created = "2026-12-26T15:00:00.123456Z"
                    # Multiple stored revisions demonstrate actual latest GET.
                    for rev in (1, revision):
                        connection.execute("INSERT INTO profile_revisions VALUES (?, ?, ?, ?, ?, ?)",
                                           (name, rev, created, json.dumps(profile), json.dumps(graphics), cfg))
                    expected[name] = {"revision": revision, "profile": profile, "graphics": graphics, "cfg": cfg, "createdUtc": created}
            server_instance = server.BoundedHTTPServer(("127.0.0.1", 0), server.ApiHandler)
            thread = threading.Thread(target=server_instance.serve_forever, daemon=True)
            thread.start()
            opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
            origin = f"http://127.0.0.1:{server_instance.server_address[1]}"
            def get(name, headers=None):
                path = f"/v1/profiles/{name}/bundle"
                request = urllib.request.Request(origin + path, method="GET", headers={"Accept": "application/json", "Cache-Control": "no-cache", **(headers or {})})
                try:
                    response = opener.open(request, timeout=5)
                except urllib.error.HTTPError as exc:
                    response = exc
                with response:
                    if response.geturl() != origin + path:
                        raise RuntimeError("fixture route changed")
                    body = response.read(4 * 1024 * 1024 + 1)
                    if len(body) > 4 * 1024 * 1024:
                        raise RuntimeError("fixture response oversized")
                    return {"method":"GET", "requestPath":path, "responsePath":path, "redirected":False,
                            "cacheMode":"no-store", "status":response.status, "contentType":response.headers.get("Content-Type"),
                            "cacheControl":response.headers.get("Cache-Control"), "etag":response.headers.get("ETag"),
                            "revisionHeader":response.headers.get("X-Profile-Revision"), "bodyText":body.decode("utf-8", "strict")}
            try:
                for name, payload in expected.items():
                    e = get(name)
                    if e["status"] != 200 or json.loads(e["bodyText"]) != payload:
                        raise RuntimeError("actual backend GET response mismatch")
                    cases.append({"profileId":name, "envelope":e, "expected":payload})
                first = cases[0]
                conditional = get(first["profileId"], {"If-None-Match":first["envelope"]["etag"]})
                last = cases[-1]["profileId"]
                with server._connect() as connection:
                    connection.execute("DELETE FROM profile_revisions WHERE profile_name = ?", (last,))
                missing = get(last)
                if conditional["status"] != 304 or missing["status"] != 404:
                    raise RuntimeError("actual backend refusal fixtures mismatch")
            finally:
                server_instance.shutdown()
                server_instance.server_close()
                thread.join(timeout=2)
    print(json.dumps({"backendSource":BACKEND_SOURCE,"catalogue":catalogue,"cases":cases,"conditional":conditional,"missing":missing,"missingProfileId":last}, ensure_ascii=True, separators=(",", ":")))

if __name__ == "__main__":
    main()
