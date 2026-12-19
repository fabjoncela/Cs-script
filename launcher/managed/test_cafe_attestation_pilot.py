from dataclasses import asdict, replace
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from cafe_attestation_pilot import Policy, VerificationError, load_policy, verify


class PilotTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.files = []
        for name in ("verifier", "root", "proof", "artifact"):
            p = self.base / name
            p.write_text("inert fixture: " + name)
            self.files.append(p)
        pins = [sha256(self.files[i].read_bytes()).hexdigest() for i in (0, 1, 3)]
        self.policy = Policy("fabjoncela/Cs-script", ".github/workflows/pilot.yml",
                             "refs/tags/pilot-v1", "a" * 40, "b" * 40, *pins)

    def test_exact_policy_and_isolated_snapshots(self):
        def check(args, **options):
            self.assertEqual(args[1:3], ["attestation", "verify"])
            flags = {
                flag: args[args.index(flag) + 1] for flag in (
                    "--repo", "--signer-workflow", "--signer-digest", "--source-ref",
                    "--source-digest", "--cert-oidc-issuer", "--predicate-type", "--hostname",
                )
            }
            self.assertEqual(flags, {
                "--repo": "fabjoncela/Cs-script",
                "--signer-workflow": "fabjoncela/Cs-script/.github/workflows/pilot.yml",
                "--signer-digest": "b" * 40,
                "--source-ref": "refs/tags/pilot-v1",
                "--source-digest": "a" * 40,
                "--cert-oidc-issuer": "https://token.actions.githubusercontent.com",
                "--predicate-type": "https://slsa.dev/provenance/v1",
                "--hostname": "github.com",
            })
            self.assertIn("--deny-self-hosted-runners", args)
            for path, source in zip((
                args[0], args[args.index("--custom-trusted-root") + 1],
                args[args.index("--bundle") + 1], args[3],
            ), self.files):
                self.assertNotEqual(Path(path), source)
                self.assertEqual(Path(path).read_bytes(), source.read_bytes())
            self.assertEqual(options["timeout"], 45)
            self.assertNotIn("GH_TOKEN", options["env"])
            self.assertNotIn("HTTP_PROXY", options["env"])
            self.assertNotIn("PATH", options["env"])
            return subprocess.CompletedProcess(args, 0)
        with patch.dict(os.environ, {"GH_TOKEN": "not-exported", "HTTP_PROXY": "not-exported"}):
            with patch("cafe_attestation_pilot.subprocess.run", side_effect=check) as run:
                verify(self.policy, *self.files)
        self.assertFalse(Path(run.call_args.args[0][0]).exists())

    def test_changed_pins_never_start_verifier(self):
        for field in ("verifier_sha256", "root_sha256", "artifact_sha256"):
            with self.subTest(field=field):
                with patch("cafe_attestation_pilot.subprocess.run") as run:
                    with self.assertRaisesRegex(VerificationError, "approved digest"):
                        verify(replace(self.policy, **{field: "0" * 64}), *self.files)
                    run.assert_not_called()

    def test_invalid_proof_and_tool_failures_do_not_succeed(self):
        with patch("cafe_attestation_pilot.subprocess.run",
                   return_value=subprocess.CompletedProcess([], 1)):
            with self.assertRaisesRegex(VerificationError, "was not verified"):
                verify(self.policy, *self.files)
        for error in (OSError(), subprocess.TimeoutExpired([], 45)):
            with self.subTest(error=type(error)):
                with patch("cafe_attestation_pilot.subprocess.run", side_effect=error):
                    with self.assertRaisesRegex(VerificationError, "could not finish"):
                        verify(self.policy, *self.files)

    def test_policy_pins_and_ref_shape(self):
        path = self.base / "policy.json"
        contents = json.dumps(asdict(self.policy))
        path.write_text(contents)
        digest = lambda: sha256(path.read_bytes()).hexdigest()
        self.assertEqual(load_policy(path, digest()), self.policy)
        with self.assertRaises(VerificationError):
            load_policy(path, "0" * 64)
        path.write_text(contents[:-1] + ', "workflow": "duplicate"}')
        with self.assertRaisesRegex(VerificationError, "Duplicate"):
            load_policy(path, digest())
        self.assertEqual(replace(self.policy, source_ref="refs/heads/main").source_ref, "refs/heads/main")
        for tag in ("refs/pull/1/merge", "refs/tags/v..1", "refs/tags/v1.lock"):
            with self.subTest(tag=tag):
                with self.assertRaises(VerificationError):
                    replace(self.policy, source_ref=tag)

    def test_empty_or_oversized_proof_is_refused_without_invocation(self):
        for data in (b"", b"x" * (4 * 1024 * 1024 + 1)):
            self.files[2].write_bytes(data)
            with patch("cafe_attestation_pilot.subprocess.run") as run:
                with self.assertRaises(VerificationError):
                    verify(self.policy, *self.files)
                run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
