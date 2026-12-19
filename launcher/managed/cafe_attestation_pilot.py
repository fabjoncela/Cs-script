"""Verification-only GitHub build provenance pilot. Never activates Cafe."""
import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile


class VerificationError(Exception):
    """A policy, file-integrity, or proof failure."""


@dataclass(frozen=True)
class Policy:
    repository: str
    workflow: str
    source_ref: str
    source_sha: str
    signer_sha: str
    verifier_sha256: str
    root_sha256: str
    artifact_sha256: str

    def __post_init__(self):
        for name, pattern in (
            ("repository", r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+"),
            ("workflow", r"\.github/workflows/[A-Za-z0-9_-]+\.ya?ml"),
            ("source_ref", r"refs/(?:tags|heads)/[A-Za-z0-9][A-Za-z0-9_.-]*"),
            ("source_sha", r"[0-9a-f]{40}"),
            ("signer_sha", r"[0-9a-f]{40}"),
            ("verifier_sha256", r"[0-9a-f]{64}"),
            ("root_sha256", r"[0-9a-f]{64}"),
            ("artifact_sha256", r"[0-9a-f]{64}"),
        ):
            value = getattr(self, name)
            if not isinstance(value, str) or not re.fullmatch(pattern, value):
                raise VerificationError(f"Invalid policy field: {name}.")
        if ".." in self.source_ref or self.source_ref.endswith((".", ".lock")):
            raise VerificationError("Invalid source ref.")


def snapshot(source, target, max_size, expected=None):
    path = Path(source)
    if not stat.S_ISREG(path.lstat().st_mode):
        raise VerificationError("Expected a regular input file.")
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as src, target.open("xb") as dest:
        if not stat.S_ISREG(os.fstat(src.fileno()).st_mode):
            raise VerificationError("Expected a regular open input file.")
        while block := src.read(1024 * 1024):
            size += len(block)
            if size > max_size:
                raise VerificationError("Input exceeds its size limit.")
            digest.update(block)
            dest.write(block)
    if not size or (expected is not None and digest.hexdigest() != expected):
        raise VerificationError("Input is empty or differs from its approved digest.")


def load_policy(path, expected):
    if not re.fullmatch(r"[0-9a-f]{64}", expected):
        raise VerificationError("The approved policy digest is required.")
    with tempfile.TemporaryDirectory(prefix="cafe-attestation-policy-") as temp:
        copy = Path(temp) / "policy.json"
        snapshot(path, copy, 8192, expected)

        def unique(pairs):
            result = {}
            for key, value in pairs:
                if key in result:
                    raise VerificationError("Duplicate policy key.")
                result[key] = value
            return result

        data = json.loads(copy.read_text(encoding="utf-8"), object_pairs_hook=unique)
        if not isinstance(data, dict) or set(data) != set(Policy.__dataclass_fields__):
            raise VerificationError("Unexpected policy fields.")
        return Policy(**data)


def verify(policy, verifier, root, bundle, artifact):
    # Never use PATH lookup, caller GitHub config, caller credentials or a verifier
    # coming from the untrusted release bundle. Verify and use the same snapshots.
    with tempfile.TemporaryDirectory(prefix="cafe-attestation-") as temp:
        work = Path(temp)
        exe = work / ("gh.exe" if os.name == "nt" else "gh")
        inputs = work / "inputs"
        inputs.mkdir()
        root_copy, bundle_copy, artifact_copy = (
            inputs / "root.jsonl", inputs / "proof.jsonl", inputs / "artifact.bin"
        )
        snapshot(verifier, exe, 128 * 1024 * 1024, policy.verifier_sha256)
        exe.chmod(0o700)
        snapshot(root, root_copy, 2 * 1024 * 1024, policy.root_sha256)
        snapshot(bundle, bundle_copy, 4 * 1024 * 1024)
        snapshot(artifact, artifact_copy, 128 * 1024 * 1024, policy.artifact_sha256)
        env = {key: os.environ[key] for key in ("SystemRoot", "WINDIR") if key in os.environ}
        env.update({
            "GH_CONFIG_DIR": str(work / "gh-config"),
            "GH_PROMPT_DISABLED": "1",
            "GH_NO_UPDATE_NOTIFIER": "1",
            "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1",
            "HOME": str(work),
            "USERPROFILE": str(work),
            "TMPDIR": str(work),
            "TEMP": str(work),
            "TMP": str(work),
        })
        call = [
            str(exe), "attestation", "verify", str(artifact_copy),
            "--bundle", str(bundle_copy), "--custom-trusted-root", str(root_copy),
            "--repo", policy.repository,
            "--signer-workflow", f"{policy.repository}/{policy.workflow}",
            "--signer-digest", policy.signer_sha,
            "--source-ref", policy.source_ref, "--source-digest", policy.source_sha,
            "--cert-oidc-issuer", "https://token.actions.githubusercontent.com",
            "--predicate-type", "https://slsa.dev/provenance/v1",
            "--deny-self-hosted-runners", "--hostname", "github.com",
        ]
        try:
            result = subprocess.run(
                call, env=env, cwd=work, timeout=45,
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired) as error:
            raise VerificationError("The approved GitHub verifier could not finish.") from error
        if result.returncode:
            raise VerificationError("GitHub build provenance was not verified.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for field in ("policy", "policy-sha256", "verifier", "root", "bundle", "artifact"):
        parser.add_argument("--" + field, required=True)
    args = parser.parse_args(argv)
    try:
        verify(load_policy(args.policy, args.policy_sha256),
               args.verifier, args.root, args.bundle, args.artifact)
    except (VerificationError, OSError, ValueError) as error:
        message = str(error) if isinstance(error, VerificationError) else "Invalid or unreadable pilot input."
        parser.exit(1, f"Verification refused: {message}\n")
    print("GitHub build provenance verified. Nothing was installed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
