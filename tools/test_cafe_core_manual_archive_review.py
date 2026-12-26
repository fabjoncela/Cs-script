import copy
import io
import json
import unittest
import zipfile
import warnings
from cafe_core_manual_archive_review import qualify_closed_archive_bytes, sha, SETUP_CLOSURE, checked_zip
import test_cafe_core_manual_pilot_receipt_review as receipt_fixture
from test_cafe_core_plan_sync_review import V,SOURCE


def archive(entries):
    b=io.BytesIO()
    with zipfile.ZipFile(b,'w',compression=zipfile.ZIP_DEFLATED) as z:
        for name,data in entries.items(): z.writestr(name,data)
    return b.getvalue()


class ArchiveReviewTests(unittest.TestCase):
    def fixture(self, change=None):
        r=receipt_fixture.ManualReceiptTests(); r.setUp(); row=copy.deepcopy(r.row)
        bat=('# CAFE_RELEASE='+V+'\r\nfixture').encode()
        pkg=archive({'cafe.bat':bat})
        manifest={"schema":2,"version":V,"distribution":"InternetCafe","packageSha256":sha(pkg),"packageBytes":len(pkg),"files":[{"name":"cafe.bat","sha256":sha(bat),"bytes":len(bat)}]}
        meta={"schema":1,"scope":"CafeInternetCafeCoreSetup","version":V,"sourceSha":SOURCE}
        closure={name:b"inert" for name in SETUP_CLOSURE}
        if change: change(manifest, meta, closure)
        closure["core-setup.json"]=json.dumps(meta).encode()
        runtime={"cafe-core-runtime.manifest.json":json.dumps(manifest).encode(),"cafe-core-runtime.zip":pkg,"runtime-proof.jsonl":b"inert unverified proof"}
        setup={"cafe-core-setup.zip":archive(closure),"core-setup-proof.jsonl":b"inert unverified proof"}
        for key,name in (("manifestSha256","cafe-core-runtime.manifest.json"),("runtimeSha256","cafe-core-runtime.zip"),("proofSha256","runtime-proof.jsonl")):row["candidate"][key]=sha(runtime[name])
        for key,name in (("setupSha256","cafe-core-setup.zip"),("setupProofSha256","core-setup-proof.jsonl")):row["candidate"][key]=sha(setup[name])
        a,b=archive(runtime),archive(setup)
        row["candidate"].update(artifactSha256=sha(a),setupArtifactSha256=sha(b))
        return row,a,b

    def test_exact_bytes_not_proof_authority(self):
        row,a,b=self.fixture()
        result=qualify_closed_archive_bytes(json.dumps(row),a,b)
        self.assertEqual(result["status"],"CoreArchiveBytesReviewOnlyNeedsNativeAttestationAndPilot")
        self.assertEqual(result["candidate"],row["candidate"])
        self.assertEqual(set(result["setupClosure"]),SETUP_CLOSURE)

    def test_changed_outer_or_inner_rejected(self):
        row,a,b=self.fixture()
        with self.assertRaises(ValueError): qualify_closed_archive_bytes(json.dumps(row),a+b'x',b)
        row["candidate"]["proofSha256"]="0"*64
        with self.assertRaises(ValueError): qualify_closed_archive_bytes(json.dumps(row),a,b)

    def test_family_scope_inventory_and_manifest_rejected_even_with_hashes(self):
        changes=(lambda m,s,c:m.update(distribution="Home"),
                 lambda m,s,c:m.update(packageBytes=True),
                 lambda m,s,c:m["files"][0].update(sha256="0"*64),
                 lambda m,s,c:s.update(sourceSha="0"*40),
                 lambda m,s,c:s.update(scope="Home"),
                 lambda m,s,c:c.update({"../outside":b"x"}),
                 lambda m,s,c:c.pop("launcher/managed/CafeManagedShortcut.psm1"))
        for change in changes:
            row,a,b=self.fixture(change)
            with self.assertRaises(ValueError): qualify_closed_archive_bytes(json.dumps(row),a,b)


    def test_duplicate_symlink_and_oversize_entry_rejected(self):
        b=io.BytesIO()
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            with zipfile.ZipFile(b,"w") as z:
                z.writestr("fixed",b"one");z.writestr("fixed",b"two")
        with self.assertRaises(ValueError): checked_zip(b.getvalue(),{"fixed":10})
        meta=zipfile.ZipInfo("fixed");meta.create_system=3;meta.external_attr=(0o120777 << 16)
        b=io.BytesIO()
        with zipfile.ZipFile(b,"w") as z: z.writestr(meta,b"elsewhere")
        with self.assertRaises(ValueError): checked_zip(b.getvalue(),{"fixed":100})
        with self.assertRaises(ValueError): checked_zip(archive({"fixed":b"12345"}),{"fixed":4})

if __name__ == "__main__": unittest.main()
