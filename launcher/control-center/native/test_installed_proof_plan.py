"""Offline source-only generation fixtures; no proof or owner admission."""
import copy
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

import installed_proof_plan as p

REPO = Path(__file__).resolve().parents[3]


def plan(version, source, tag, release, ids, lengths, hashes, launcher):
    return {
        "schema": 1,
        "capability": "InstalledProofOnlyV1",
        "repository": p.REPO,
        "workflow": p.WORKFLOW,
        "controller": {
            "version": p.CONTROLLER, "sourceSha": p.CONTROLLER_SOURCE,
            "exeSha256": p.CONTROLLER_EXE, "proofSha256": p.CONTROLLER_PROOF,
        },
        "runtime": {
            "version": version, "sourceSha": source, "tagObjectSha": tag,
            "releaseId": release,
            "assets": [
                {"name": n, "id": i, "bytes": size, "sha256": h}
                for n, i, size, h in zip(p.ASSETS, ids, lengths, hashes)
            ],
            "agentSha256": p.OLD_AGENT, "launcherSha256": launcher,
        },
    }


HISTORIC = plan(
    p.VERSION, p.OLD_SOURCE, "5693d1cd6ecc51aac64e9f2da775446400339c0c",
    499672789, (952838818, 952838821, 952838823), (382, 310916, 12070),
    p.OLD_DIGESTS, p.OLD_LAUNCHER,
)
SUCCESSOR = plan(
    "2026.12.27.3", "0b714a60df57955614bf17aba59e5b1bd0802832",
    "ba6c2ede7fdc3c06ccb67bc9cc54ee18666f1556", 499777651,
    (953327679, 953327683, 953327680), (382, 311764, 11808),
    ("4f6b715c22a87f8e30caad57a4681bc8cef73b848bc082bbe5e07296ccc9329c",
     "6f8d1bc71742ecdacaf9f88b2bd0eba5baf142a85506296f2bed2e6e524a6422",
     "c62508b8594e8325ebf7908c7e8a9a74d9ea8c3905bfbb3542a9a4decaf66c32"),
    "11ac080ed48d6f07bfbe87e59f6ed248c16780bb9f4bbbd7f68e31d40345984f",
)


class PlanReview(unittest.TestCase):
    def approved(self, data):
        raw = p.canonical(data)
        return p.validate_plan(raw, p.digest(raw))

    def test_historic_exact_source_identity(self):
        result = p.generate(REPO, self.approved(HISTORIC))
        for path, value in result.items():
            self.assertEqual(value, p.source_bytes(REPO, path), path)

    def test_new_runtime_without_source_change(self):
        first = p.generate(REPO, self.approved(SUCCESSOR))
        second = p.generate(REPO, self.approved(SUCCESSOR))
        self.assertEqual(first, second)
        manifest = json.loads(first[p.MANIFEST])
        self.assertEqual(manifest["runtimeVersion"], "2026.12.27.3")
        self.assertEqual(manifest["runtimeSource"], SUCCESSOR["runtime"]["sourceSha"])
        self.assertEqual(manifest["launcherSha256"], SUCCESSOR["runtime"]["launcherSha256"])
        self.assertEqual(manifest["controllerVersion"], p.CONTROLLER)
        self.assertEqual(manifest["operationAuthority"], "None")
        self.assertFalse(manifest["controlsEnabled"])
        rows = p.ROW.findall(first[p.HOST].decode())
        self.assertEqual(len(rows), 19)
        self.assertEqual(p.closure([row for row in rows if row[0] != p.MANIFEST]), manifest["hostClosureSha256"])
        for path in (p.ADAPTER, p.RECEIPT, p.MANIFEST):
            self.assertIn((path, str(len(first[path])), p.digest(first[path])), rows)
        for asset in SUCCESSOR["runtime"]["assets"]:
            self.assertIn((p.PROOF_PREFIX + asset["name"], str(asset["bytes"]), asset["sha256"]), rows)
        combined = b"\n".join(first.values())
        self.assertNotIn(b"2026.12.27.1", combined)
        self.assertNotIn(b"2026\\.12\\.27\\.1", combined)
        self.assertNotIn(b"github-home-handoff.lock", first[p.ADAPTER])
        self.assertNotIn(b"Invoke-CafeCenterBoundHomeAction", first[p.ADAPTER])
        self.assertNotIn(b'"--verify-owner"', first[p.HOST])
        self.assertIn(b"2026\\.12\\.27\\.3", first[p.HOST])

    def test_distinct_active_selection_command_and_resource(self):
        for exact in (HISTORIC, SUCCESSOR):
            value = copy.deepcopy(exact)
            value["capability"] = p.ACTIVE_CAPABILITY
            first = p.generate(REPO, self.approved(value))
            self.assertEqual(first, p.generate(REPO, self.approved(value)))
            manifest = json.loads(first[p.MANIFEST])
            self.assertEqual(manifest["capability"], p.ACTIVE_CAPABILITY)
            self.assertEqual(manifest["operationAuthority"], "None")
            self.assertFalse(manifest["controlsEnabled"])
            rows = p.ROW.findall(first[p.HOST].decode())
            self.assertEqual(len(rows), 20)
            module = (REPO / p.SELECTION).read_bytes()
            self.assertIn((p.SELECTION, str(len(module)), p.digest(module)), rows)
            self.assertEqual(p.closure([r for r in rows if r[0] != p.MANIFEST]), manifest["hostClosureSha256"])
            self.assertIn(b'--verify-installed-selection', first[p.HOST])
            self.assertNotIn(b'"--verify-installed"', first[p.HOST])
            self.assertIn(b'InstalledActiveSelectionProofOnlyV1', first[p.HOST])
            self.assertIn(b'using (var selectedImage=new FileStream(assembly.Location,FileMode.Open,FileAccess.Read,FileShare.Read))', first[p.HOST])
            self.assertIn(b'CAFE_CENTER_SELECTION_NATIVE_SHA256', first[p.HOST])
            self.assertIn(b'InstalledSelectionBundleFence.Hold(held.Root,Rows)', first[p.HOST])
            self.assertEqual(first[p.HOST].count(b'if(!bundleFence.Matches()) return 72;'), 2)
            self.assertIn(b'Read-CafeCenterIndependentActiveSelection', first[p.ADAPTER])
            self.assertNotIn(b'$inventory=Get-LegacyInventory $controllerLease', first[p.ADAPTER])
            self.assertEqual(first[p.ADAPTER].count(b'Open-ExactControllerSelectionResources $f $hash $inv 41 $d'), 1)
            self.assertIn(b'HomeRuntimeVerified', first[p.HOST])
            self.assertLess(first[p.ADAPTER].index(b'$receipt=Read-CafeCenterFixedHomeStatusProcess'), first[p.ADAPTER].index(b'$fences=Open-Installed271ReadOnlyFences'))
            self.assertNotIn(b'Invoke-CafeCenterBoundHomeAction', first[p.ADAPTER])

    def test_new_status_only_selected_plan_generation(self):
        # Structural test coordinates only. No artifact or policy is generated.
        value = copy.deepcopy(SUCCESSOR)
        value["capability"] = p.STATUS_CAPABILITY
        value["selectedCompanion"] = {
            "version": "2026.12.28.99", "sourceSha": "1"*40, "tagObjectSha": "2"*40,
            "runId": 111, "artifactId": 222, "archiveBytes": 50000, "archiveSha256": "3"*64,
            "companionBytes": p.STATUS_BYTES, "companionSha256": p.STATUS_COMPANION,
            "proofBytes": 12000, "proofSha256": "4"*64,
        }
        result = p.generate(REPO, self.approved(value))
        self.assertEqual(result, p.generate(REPO, self.approved(value)))
        manifest = json.loads(result[p.MANIFEST])
        self.assertEqual(manifest["capability"], p.STATUS_CAPABILITY)
        self.assertEqual(manifest["selectedCompanion"], value["selectedCompanion"])
        self.assertEqual(tuple(manifest)[-1], "hostClosureSha256")
        self.assertFalse(manifest["controlsEnabled"])
        self.assertEqual(manifest["operationAuthority"], "None")
        rows = p.ROW.findall(result[p.HOST].decode())
        self.assertEqual(len(rows), 21)
        self.assertIn((p.STATUS_PROOF, "12000", "4"*64), rows)
        self.assertEqual(p.closure([r for r in rows if r[0] != p.MANIFEST]), manifest["hostClosureSha256"])
        self.assertIn(b'--verify-installed-status-only-selection',result[p.HOST])
        self.assertIn(b'InstalledSelectionBundleFence.HoldStatusOnly(held.Root,Rows)',result[p.HOST])
        self.assertNotIn(b'InstalledSelectionBundleFence.Hold(held.Root,Rows)',result[p.HOST])
        self.assertNotIn(b'"--verify-installed-selection"',result[p.HOST])
        self.assertIn(p.STATUS_COMPANION.encode(), result[p.ADAPTER])
        self.assertIn(b'id=$old;path=$previous', result[p.ADAPTER])
        self.assertIn(b'Get-CenterVersionTarget $directory $expected', result[p.ADAPTER])
        self.assertNotIn(b'Open-CenterBindingSelection $r $p', result[p.ADAPTER])
        self.assertNotIn(b'$script:ExpectedCompanion=', result[p.ADAPTER])
        self.assertIn(b'Read-CenterVerifiedAsset Home $i.version', result[p.ADAPTER])
        self.assertNotIn(b'Test-CafeCenterIndependentReleaseProof -Version', result[p.ADAPTER])
        if os.name == "nt":
            # Parse and compile source as a nonexecuted library only. No
            # materialized proof, resources, policy or executable host.
            native = REPO / p.NATIVE
            win = Path(os.environ["SystemRoot"])
            with tempfile.TemporaryDirectory() as tmp:
                base = Path(tmp)
                adapter = base / "adapter.ps1"; adapter.write_bytes(result[p.ADAPTER])
                host = base / "host.cs"; host.write_bytes(result[p.HOST])
                env = os.environ.copy(); env["CAFE_SOURCE_PARSE"] = str(adapter)
                subprocess.run([str(win / "System32/WindowsPowerShell/v1.0/powershell.exe"), "-NoProfile", "-NonInteractive", "-Command",
                    "$t=$null;$e=$null;$null=[Management.Automation.Language.Parser]::ParseFile($env:CAFE_SOURCE_PARSE,[ref]$t,[ref]$e);if($e.Count){$e|Out-String|Write-Error;exit 1}"], env=env, check=True, timeout=20)
                subprocess.run([str(win / "System32/WindowsPowerShell/v1.0/powershell.exe"), "-NoProfile", "-NonInteractive", "-File",
                    str(native / "Test-StatusOnlyActivityFence.ps1"), "-GeneratedAdapter", str(adapter)], check=True, timeout=30)
                subprocess.run([str(win / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"), "/nologo", "/target:library", "/platform:x64",
                    "/out:" + str(base / "source-only.dll"), str(host)] +
                    [str(native / name) for name in ("FirstAdoptionPlan.cs", "ReviewResourceClosure.cs", "HeldReviewResources.cs", "InstalledSelectionPathFence.cs")],
                    check=True, timeout=20)
        for key, wrong in (("companionBytes", 89357), ("companionSha256", "362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be"), ("runId", True), ("proofSha256", "bad"), ("version", "2026.12.24.19"), ("version", value["runtime"]["version"])):
            bad = copy.deepcopy(value); bad["selectedCompanion"][key] = wrong
            with self.assertRaises(ValueError): self.approved(bad)
        bad = copy.deepcopy(value); bad["capability"] = p.ACTIVE_CAPABILITY
        with self.assertRaises(ValueError): self.approved(bad)
        bad = copy.deepcopy(value); del bad["selectedCompanion"]
        with self.assertRaises(ValueError): self.approved(bad)

    def test_no_malformed_plan_or_self_report(self):
        for mut in (
            lambda d: d.update(schema=True),
            lambda d: d.update(capability="HomeRuntimeVerified"),
            lambda d: d.update(extra="installed"),
            lambda d: d["controller"].update(version="2026.12.27.3"),
            lambda d: d["runtime"].update(version="2026.12.27.0"),
            lambda d: d["runtime"].update(version="2026.02.31.1"),
            lambda d: d["runtime"].update(sourceSha="a"*39),
            lambda d: d["runtime"].update(releaseId=True),
            lambda d: d["runtime"].update(url="https://example.com"),
            lambda d: d["runtime"]["assets"][1].update(id=d["runtime"]["assets"][0]["id"]),
            lambda d: d["runtime"]["assets"][0].update(name="../cafe.bat"),
            lambda d: d["runtime"]["assets"][0].update(bytes=4097),
            lambda d: d["runtime"]["assets"][2].update(sha256="A"*64),
        ):
            value = copy.deepcopy(HISTORIC)
            mut(value)
            with self.assertRaises(ValueError):
                self.approved(value)
        raw = p.canonical(HISTORIC)
        for bad in (b" " + raw, raw.replace(b'"schema":1', b'"schema":1,"schema":1'), raw + b"\n"):
            with self.assertRaises(ValueError):
                p.validate_plan(bad, p.digest(bad))
        with self.assertRaises(ValueError):
            p.validate_plan(raw, "0"*64)

    def test_fresh_scratch_only(self):
        with tempfile.TemporaryDirectory() as d:
            parent = Path(d)
            source = parent / "plan.json"
            raw = p.canonical(SUCCESSOR)
            source.write_bytes(raw)
            out = parent / "generated"
            p.write_generated(REPO, source, p.digest(raw), out)
            self.assertEqual((out / "approved-plan.json").read_bytes(), raw)
            self.assertEqual(sum(1 for x in out.rglob("*") if x.is_file()), 5)
            with self.assertRaises(ValueError):
                p.write_generated(REPO, source, p.digest(raw), out)
            with self.assertRaises(ValueError):
                p.write_generated(REPO, source, p.digest(raw), REPO / "generated-for-test")


if __name__ == "__main__":
    unittest.main()
