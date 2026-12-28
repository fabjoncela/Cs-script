from pathlib import Path
import tempfile
import subprocess
import unittest
from unittest.mock import patch
import cafe_ci_path_plan as plan

A, B, C, D = ("a"*40, "b"*40, "c"*40, "d"*40)
RECORD = f":100644 100644 {A} {B} M".encode()
def raw(path=b"context.md", record=RECORD):
    return record + b"\0" + path + b"\0"

class TestPlan(unittest.TestCase):
    def test_closed_raw(self):
        self.assertTrue(plan.only_docs(raw()+raw(b"README.md")))
        for invalid in (b"", raw()[:-1], raw()+raw(), raw(b"docs/NEW.md"),
                        raw(b"AGENTS.md"), raw(b".github/workflows/cafe-syntax.yml"),
                        raw(b"tools/doc.md"), raw(b"launcher/managed/README.md"),
                        raw(b"context.md\n"), raw(b"CONTEXT.md"),
                        raw(record=RECORD.replace(b" M", b" A")),
                        raw(record=RECORD.replace(b"100644", b"100755")),
                        raw(record=RECORD.replace(b"100644", b"120000"))):
            self.assertFalse(plan.only_docs(invalid), invalid)

    def test_generated_metadata(self):
        content=b"<!-- BEGIN GENERATED LAUNCHER STATE -->release<!-- END GENERATED LAUNCHER STATE -->"
        self.assertTrue(plan.generated_unchanged(b"context.md",content,b"intro"+content))
        self.assertFalse(plan.generated_unchanged(b"context.md",content,content.replace(b"release",b"new")))
        self.assertFalse(plan.generated_unchanged(b"context.md",content,content+content))
        with patch.object(plan,"git",side_effect=[content,content+b"after"]):
            self.assertTrue(plan.only_docs(raw(),True))
        with patch.object(plan,"git",side_effect=[content,b"deleted"]):
            self.assertFalse(plan.only_docs(raw(),True))

    def test_exact_event(self):
        event={"pull_request":{"base":{"sha":A,"ref":"main"},"head":{"sha":B}}}
        good=[C.encode()+b"\n", f"{C} {A} {B}\n".encode(), D.encode(), raw(b"docs/CAFE-MAINTENANCE.md"), raw(b"docs/CAFE-MAINTENANCE.md")]
        with patch.object(plan, "git", side_effect=good):
            self.assertEqual(plan.mode("pull_request",event,C), "docs")
        for event_name in ("push","workflow_dispatch","pull_request_target","merge_group"):
            with patch.object(plan,"git",side_effect=AssertionError):
                self.assertEqual(plan.mode(event_name,event,C),"full")
        for index, replacement in ((0,A.encode()),(1,f"{C} {B} {A}".encode()),
                                   (2,f"{A}\n{D}".encode()),(3,raw(b"cafe.bat")),
                                   (4,raw(b"tools/shared.py"))):
            bad=good[:]; bad[index]=replacement
            with patch.object(plan,"git",side_effect=bad):
                self.assertEqual(plan.mode("pull_request",event,C),"full")
        with patch.object(plan,"git",side_effect=subprocess.CalledProcessError(1,"git")):
            self.assertEqual(plan.mode("pull_request",event,C),"full")
        self.assertEqual(plan.mode("pull_request",{},C),"full")
        self.assertEqual(plan.mode("pull_request",event,"HEAD"),"full")

    def test_real_event_merge(self):
        with tempfile.TemporaryDirectory() as d:
            def git(*args):
                return subprocess.check_output(["git","-C",d,*args],stderr=subprocess.DEVNULL)
            git("init");git("config","user.name","disposable");git("config","user.email","fixture@example.invalid")
            content="<!-- BEGIN GENERATED LAUNCHER STATE -->release<!-- END GENERATED LAUNCHER STATE -->"
            (Path(d)/"context.md").write_text(content,encoding="utf-8")
            git("add",".");git("commit","-m","base")
            base=git("rev-parse","HEAD").decode().strip()
            git("checkout","-b","docs")
            (Path(d)/"context.md").write_text("intro"+content,encoding="utf-8")
            git("commit","-am","docs")
            head=git("rev-parse","HEAD").decode().strip()
            git("checkout","--detach",base);git("merge","--no-ff","-m","synthetic merge",head)
            merge=git("rev-parse","HEAD").decode().strip()
            event={"pull_request":{"base":{"sha":base,"ref":"main"},"head":{"sha":head}}}
            with patch.object(plan,"git",side_effect=git):
                self.assertEqual(plan.mode("pull_request",event,merge),"docs")
                self.assertEqual(plan.mode("pull_request",event,head),"full")
            git("checkout","docs")
            (Path(d)/"context.md").write_text(content.replace("release","changed"),encoding="utf-8")
            git("commit","-am","generated metadata")
            head=git("rev-parse","HEAD").decode().strip()
            event["pull_request"]["head"]["sha"]=head
            git("checkout","--detach",base);git("merge","--no-ff","-m","synthetic merge",head)
            merge=git("rev-parse","HEAD").decode().strip()
            with patch.object(plan,"git",side_effect=git):
                self.assertEqual(plan.mode("pull_request",event,merge),"full")

    def test_real_git_raw(self):
        with tempfile.TemporaryDirectory() as d:
            def run(*args):
                return subprocess.check_output(["git","-C",d,*args],stderr=subprocess.DEVNULL).strip()
            run("init")
            run("config","user.name","disposable");run("config","user.email","fixture@example.invalid")
            for name in ("README.md","context.md","cafe.bat"):
                (Path(d)/name).write_text("before", encoding="utf-8")
            run("add",".");run("commit","-m","base")
            base=run("rev-parse","HEAD").decode()
            (Path(d)/"context.md").write_text("after",encoding="utf-8")
            run("commit","-am","docs")
            head=run("rev-parse","HEAD").decode()
            self.assertTrue(plan.only_docs(run("diff","--raw","--no-renames","--no-abbrev","-z",base,head)))
            (Path(d)/"cafe.bat").write_text("after",encoding="utf-8")
            run("commit","-am","source")
            self.assertFalse(plan.only_docs(run("diff","--raw","--no-renames","--no-abbrev","-z",base,"HEAD")))

if __name__=="__main__":
    unittest.main()
