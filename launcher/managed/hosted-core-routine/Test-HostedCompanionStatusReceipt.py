import json
import unittest
from pathlib import Path
import importlib.util

spec = importlib.util.spec_from_file_location("receipt", Path(__file__).with_name("Resolve-HostedCompanionStatusReceipt.py"))
receipt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(receipt)


class ReceiptTests(unittest.TestCase):
    def setUp(self):
        self.good = dict(version="2026.12.24.19", source="a" * 40, runId=1, runAttempt=1, artifactId=2, artifactSha256="b" * 64, companionSha256="c" * 64, proofSha256="d" * 64)

    def test_exact_shape(self):
        self.assertEqual(receipt.decode_receipt(json.dumps(self.good)), self.good)

    def test_bad_receipts(self):
        for bad in (dict(self.good, path="bad"), dict(self.good, source=receipt.BASE_SOURCE), dict(self.good, version="2026.12.24.18"), dict(self.good, runId=True), dict(self.good, artifactId=0), dict(self.good, companionSha256="short"), dict(self.good, source="A" * 40)):
            with self.assertRaises(ValueError):
                receipt.decode_receipt(json.dumps(bad))
        with self.assertRaises(ValueError):
            receipt.decode_receipt(json.dumps(self.good)[:-1] + ',"runId":2}')


if __name__ == "__main__":
    unittest.main()
