"""Disposable canonical source and version-writer tests; no live BAT execution."""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import cafe_portable_source as source
from cafe_portable_source_review import split_bytes


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


class CanonicalPortableSourceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = source.check()

    def fixture(self):
        temporary = tempfile.TemporaryDirectory(prefix="CafeCanonicalFixture-")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        shutil.copytree(source.ROOT / source.SOURCE_DIR, root / source.SOURCE_DIR)
        (root / "cafe.bat").write_bytes(self.original)
        (root / ".gitattributes").write_bytes(b"*.bat -text\nlauncher/portable-source/*.part -text\n"
                                             b"shared-features/GitHubDeviceFlowWorker.cs -text\n"
                                             b"shared-features/NvidiaLowLatencyHelper.ps1 -text\n")
        return root

    def init_repo(self, root):
        git(root, "init", "-q")
        git(root, "config", "user.name", "Disposable fixture")
        git(root, "config", "user.email", "fixture@example.invalid")
        git(root, "config", "core.hooksPath", str(root / "unused-hooks"))
        git(root, "add", ".")
        git(root, "commit", "-qm", "fixture baseline")
        return git(root, "rev-parse", "HEAD").decode().strip()

    def test_same_bytes_and_canonical_inventory(self):
        self.assertEqual(source.read_sources(source.ROOT), self.original)
        root = self.fixture()
        extra = root / source.SOURCE_DIR / "extra.part"
        extra.write_bytes(b"extra")
        with self.assertRaisesRegex(ValueError, "inventory"):
            source.check(root)

    def test_part_only_requires_regeneration_and_bat_only_refused(self):
        root = self.fixture()
        header = root / source.SOURCE_DIR / source.HEADER
        original = header.read_bytes()
        changed = original
        # Add one blank line after a complete section, within the exact budget.
        header.write_bytes(changed + b"\r\n")
        with self.assertRaisesRegex(ValueError, "stale"):
            source.check(root)
        generated = source.generate(root)
        self.assertEqual(generated, source.read_sources(root))
        self.assertEqual(header.read_bytes(), changed + b"\r\n")
        (root / "cafe.bat").write_bytes(self.original)
        with self.assertRaisesRegex(ValueError, "stale"):
            source.check(root)
        self.assertEqual(source.generate(root), generated)

    def test_staged_mismatch_refused_even_when_working_files_match(self):
        root = self.fixture()
        self.init_repo(root)
        self.assertEqual(source.check_index(root), self.original)
        before = source.RELEASE.findall(self.original)[0].decode()
        after = before.rsplit(".", 1)[0] + "." + str(int(before.rsplit(".", 1)[1]) + 1)
        source.bump(root, before, after)
        git(root, "add", "cafe.bat")
        source.check(root)
        with self.assertRaisesRegex(ValueError, "Staged cafe.bat"):
            source.check_index(root)
        git(root, "add", f"{source.SOURCE_DIR}/{source.HEADER}")
        self.assertEqual(source.check_index(root), source.check(root))

    def test_version_has_one_source_and_guard(self):
        root = self.fixture()
        before = source.RELEASE.findall(self.original)[0].decode()
        after = before.rsplit(".", 1)[0] + "." + str(int(before.rsplit(".", 1)[1]) + 1)
        snapshot = split_bytes(self.original)
        with self.assertRaisesRegex(ValueError, "expected marker"):
            source.bump(root, "2000.01.01.1", after)
        self.assertEqual(source.check(root), self.original)
        generated = source.bump(root, before, after)
        self.assertEqual(source.RELEASE.findall(generated), [after.encode()])
        changed = [name for name, data in split_bytes(generated).items() if data != snapshot[name]]
        self.assertEqual(changed, [source.HEADER])
        self.assertEqual(source.check(root), generated)

    @unittest.skipUnless(os.name == "nt", "WinPS5.1 version writer fixture")
    def test_actual_auto_bump_dry_run_and_write_in_disposable_git(self):
        root = self.fixture()
        (root / "tools").mkdir()
        for name in ("cafe_portable_source.py", "cafe_portable_source_review.py",
                     "Auto-Bump-CafeRelease.ps1", "Update-Context.ps1"):
            shutil.copyfile(source.ROOT / "tools" / name, root / "tools" / name)
        for name in ("README.md", "context.md"):
            shutil.copyfile(source.ROOT / name, root / name)
        previous = self.init_repo(root)
        header = root / source.SOURCE_DIR / source.HEADER
        header.write_bytes(header.read_bytes() + b"\r\n")
        changed = source.generate(root)
        git(root, "add", ".")
        git(root, "commit", "-qm", "fixture change without bump")
        event = git(root, "rev-parse", "HEAD").decode().strip()
        command = [r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe", "-NoProfile",
                   "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(root / "tools/Auto-Bump-CafeRelease.ps1"),
                   "-PreviousCommit", previous, "-EventCommit", event]
        before_files = {name: (root / name).read_bytes() for name in ("cafe.bat", "README.md", "context.md", f"{source.SOURCE_DIR}/{source.HEADER}")}
        dry = subprocess.run(command + ["-DryRun"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertIn(b"Would bump", dry.stdout)
        for name, data in before_files.items():
            self.assertEqual((root / name).read_bytes(), data)
        self.assertEqual(git(root, "status", "--porcelain"), b"")
        subprocess.run(command, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        generated = source.check(root)
        self.assertNotEqual(source.RELEASE.findall(generated), source.RELEASE.findall(changed))
        git(root, "add", f"{source.SOURCE_DIR}/{source.HEADER}", "cafe.bat", "README.md", "context.md")
        self.assertEqual(source.check_index(root), generated)
        git(root, "commit", "-qm", "fixture generated release metadata")
        self.assertEqual(git(root, "status", "--porcelain"), b"")

    def test_packer_writes_canonical_source_then_generated_bat(self):
        root = self.fixture()
        (root / "tools").mkdir()
        for name in ("cafe_portable_source.py", "cafe_portable_source_review.py"):
            shutil.copyfile(source.ROOT / "tools" / name, root / "tools" / name)
        shutil.copytree(source.ROOT / "shared-features", root / "shared-features")
        packer = [sys.executable, "-B", str(root / "shared-features/pack_sources.py")]
        subprocess.run(packer + ["--check"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.init_repo(root)
        subprocess.run(packer + ["--check-index"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        # The extracted legacy C# literal is intentionally unlike the other
        # normalized shared sources: its canonical/index bytes are exact CRLF.
        device_path = "shared-features/GitHubDeviceFlowWorker.cs"
        device = root / device_path
        exact = device.read_bytes()
        self.assertEqual(git(root, "show", ":" + device_path), exact)
        device.write_bytes(exact.replace(b"\r\n", b"\n"))
        git(root, "add", device_path)
        for mode in ("--check", "--check-index"):
            refused = subprocess.run(packer + [mode], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertNotEqual(refused.returncode, 0)
            self.assertIn(b"Invalid exact GitHub device-flow literal encoding", refused.stderr)
        device.write_bytes(exact)
        git(root, "add", device_path)
        subprocess.run(packer + ["--check-index"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        helper_path = "shared-features/NvidiaLowLatencyHelper.ps1"
        helper = root / helper_path
        exact = helper.read_bytes()
        self.assertEqual(git(root, "show", ":" + helper_path), exact)
        helper.write_bytes(exact.replace(b"\r\n", b"\n"))
        git(root, "add", helper_path)
        for mode in ("--check", "--check-index"):
            refused = subprocess.run(packer + [mode], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertNotEqual(refused.returncode, 0)
            self.assertIn(b"Invalid exact NVIDIA low-latency helper literal encoding", refused.stderr)
        helper.write_bytes(exact)
        git(root, "add", helper_path)
        subprocess.run(packer + ["--check-index"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        feature = root / "shared-features/GraphicsHistoryV1.cs"
        previous = feature.read_bytes()
        feature.write_bytes(previous.replace(b"revision > 0", b"revision >= 1", 1))
        self.assertNotEqual(feature.read_bytes(), previous)
        git(root, "add", "shared-features/GraphicsHistoryV1.cs")
        staged_rejected = subprocess.run(packer + ["--check-index"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertNotEqual(staged_rejected.returncode, 0)
        rejected = subprocess.run(packer + ["--check"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertNotEqual(rejected.returncode, 0)
        self.assertEqual(source.check(root), self.original)
        subprocess.run(packer, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        new = source.check(root)
        self.assertNotEqual(new, self.original)
        subprocess.run(packer + ["--check"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        git(root, "add", source.SOURCE_DIR, "cafe.bat")
        subprocess.run(packer + ["--check-index"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(source.check(), self.original)


if __name__ == "__main__":
    unittest.main()
