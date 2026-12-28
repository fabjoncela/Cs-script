"""Synthetic negative-only tests; no actual release or Windows action."""
import unittest
import cafe_runner_published_acceptance_receipt as a

RID = 900001
def fixture():
    assets = []
    for i, name in enumerate(a.PUBLIC):
        size, digest = a.review.PINS[name]
        assets.append({"id": 900100+i, "name": name, "size": size, "state": "uploaded",
                       "digest": "sha256:"+digest,
                       "browser_download_url": f"https://github.com/{a.review.REPO}/releases/download/{a.TAG}/{name}"})
    row = {"id": RID, "tag_name": a.TAG, "target_commitish": a.review.SOURCE,
           "immutable": True, "draft": False, "prerelease": False,
           "published_at": "2026-12-28T20:59:00Z", "assets": assets}
    tag = {"ref":"refs/tags/"+a.TAG,"object":{"type":"commit","sha":a.review.SOURCE}}
    return row, tag

class Tests(unittest.TestCase):
    def test_exact_fixed_receipt(self):
        row, tag = fixture()
        get = lambda path: tag if path.startswith("git/ref/") else row
        receipt = a.review.unique_json(a.published_receipt(get, RID))
        self.assertEqual(receipt["releaseId"], RID)
        self.assertEqual(set(receipt["assets"]), set(a.PUBLIC))
        self.assertEqual(receipt["proofSha256"], a.review.PINS[a.review.PROOF][1])

    def test_wrong_immutable_id_source_or_flags(self):
        for key, val in (("id", str(RID)), ("immutable", "true"), ("draft", True),
                         ("source", "0"*40), ("target_commitish", "0"*40), ("prerelease", True)):
            if key == "source":
                continue
            row, tag = fixture()
            row[key] = val
            with self.assertRaises(a.review.Refused):
                a.published_receipt(lambda p: tag if p.startswith("git/ref/") else row, RID)

    def test_wrong_asset_or_duplicate(self):
        for key, val in (("id", 900101), ("size", True), ("digest", "sha256:"+"0"*64),
                         ("state", "new"), ("browser_download_url", "https://bad.invalid/")):
            row, tag = fixture()
            row["assets"][0][key] = val
            with self.assertRaises(a.review.Refused):
                a.published_receipt(lambda p: tag if p.startswith("git/ref/") else row, RID)

    def test_latest_mismatch(self):
        row, tag = fixture()
        def get(path):
            if path.startswith("git/ref/"):
                return tag
            if path == "releases/latest":
                latest, _ = fixture()
                latest["assets"][0]["id"] = 900105
                return latest
            return row
        with self.assertRaises(a.review.Refused):
            a.published_receipt(get, RID)

    def test_tag_source_mismatch(self):
        row, tag = fixture()
        tag["object"]["sha"] = "0" * 40
        with self.assertRaises(a.review.Refused):
            a.published_receipt(lambda p: tag if p.startswith("git/ref/") else row, RID)

if __name__ == "__main__":
    unittest.main()
