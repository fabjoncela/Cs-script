"""Byte-preserving review tool tests; no launcher execution or installed paths."""
import json
import tempfile
import unittest
from pathlib import Path

import cafe_portable_source_review as review


class PortableSourceReviewTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = (review.ROOT / "cafe.bat").read_bytes()

    def with_bundle(self):
        temp = tempfile.TemporaryDirectory(prefix="CafePortableFixture-")
        self.addCleanup(temp.cleanup)
        bundle = Path(temp.name)
        review.export_parts(self.original, bundle)
        return bundle

    def test_actual_exact_round_trip_and_determinism(self):
        first = self.with_bundle()
        second = self.with_bundle()
        self.assertEqual(review.join_parts(first), self.original)
        self.assertEqual(review.join_parts(second), self.original)
        for name in (*review.NAMES, review.MANIFEST):
            self.assertEqual((first / name).read_bytes(), (second / name).read_bytes())
        self.assertEqual((review.ROOT / "cafe.bat").read_bytes(), self.original)

    def test_reject_noncanonical_portable_bytes(self):
        anchor = review.LAYOUT[2][1]
        for data in (
            self.original.replace(b"\r\n", b"\n", 1),
            b"\xef\xbb\xbf" + self.original,
            self.original[:-2],
            self.original + b"x" * review.MAX_BYTES,
            self.original.replace(anchor, b"function ChangedBoundary {", 1),
            self.original.replace(anchor, anchor + b"\r\n" + anchor, 1),
            self.original.replace(b"# CAFE_RELEASE=", b"# OLD_RELEASE=", 1),
        ):
            with self.subTest(length=len(data)):
                with self.assertRaises(ValueError):
                    review.split_bytes(data)

    def test_reject_nul_in_otherwise_exact_source(self):
        mutated = self.original.replace(b"# POWERSHELL_GUI\r\n", b"# POWERSHELL_GUI\r\n\x00", 1)
        with self.assertRaisesRegex(ValueError, "NUL"):
            review.split_bytes(mutated)

    def test_reject_layout_errors_independent_of_size(self):
        # Minimal non-executable byte fixture tests only layout, not launcher behavior.
        anchors = [anchor for _, anchor in review.LAYOUT[2:]]
        header = [b"@echo off", b"# POWERSHELL_GUI", b"# CAFE_RELEASE=2026.12.28.1",
                  b"# CAFE_SHARED_MANAGED_V1", b"# CAFE_HOME_REMOTE_V1"]
        def data(boundaries):
            return b"\r\n".join(header + boundaries + [b""])
        review.split_bytes(data(anchors))
        for invalid in (anchors[1:], [anchors[0]] + anchors, list(reversed(anchors))):
            with self.assertRaisesRegex(ValueError, "boundary"):
                review.split_bytes(data(invalid))

    def test_reject_inventory_or_modified_part(self):
        bundle = self.with_bundle()
        extra = bundle / "extra.part"
        extra.write_bytes(b"unexpected")
        with self.assertRaisesRegex(ValueError, "inventory"):
            review.join_parts(bundle)
        extra.unlink()
        part = bundle / review.NAMES[0]
        old = part.read_bytes()
        part.write_bytes(old[:-1] + b"X")
        with self.assertRaisesRegex(ValueError, "digest"):
            review.join_parts(bundle)
        part.unlink()
        with self.assertRaisesRegex(ValueError, "inventory"):
            review.join_parts(bundle)

    def test_reject_duplicate_key_and_wrong_order(self):
        bundle = self.with_bundle()
        manifest_path = bundle / review.MANIFEST
        original = manifest_path.read_bytes()
        manifest_path.write_bytes(original.replace(b'"schema": 1', b'"schema": 1, "schema": 1'))
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            review.join_parts(bundle)
        manifest = json.loads(original)
        manifest["parts"][0], manifest["parts"][1] = manifest["parts"][1], manifest["parts"][0]
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Unexpected part"):
            review.join_parts(bundle)

    def test_reject_shifted_boundary_even_with_all_digests_recomputed(self):
        bundle = self.with_bundle()
        parts = review.split_bytes(self.original)
        left, right = review.NAMES[:2]
        length = parts[left].rfind(b"\r\n", 0, -2) + 2
        parts[right] = parts[left][length:] + parts[right]
        parts[left] = parts[left][:length]
        for name in (left, right):
            (bundle / name).write_bytes(parts[name])
        (bundle / review.MANIFEST).write_text(json.dumps(review.manifest_for(self.original, parts)), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "boundary"):
            review.join_parts(bundle)

    def test_reject_existing_export_destination(self):
        bundle = self.with_bundle()
        with self.assertRaisesRegex(ValueError, "fresh and empty"):
            review.export_parts(self.original, bundle)


if __name__ == "__main__":
    unittest.main()
