import contextlib
import hashlib
import io
import os
from pathlib import Path
import subprocess
import unittest
import urllib.error
from unittest.mock import patch
import cafe_runner_dispatch_read_diagnostic as d


class Response:
    def __init__(self, status=200, raw=b"{}"):
        self.status, self.raw, self.read_bound = status, raw, None
    def __enter__(self): return self
    def __exit__(self,*args): return False
    def read(self,n):
        self.read_bound=n
        return self.raw[:n]


class Opener:
    def __init__(self, response):
        self.response=response; self.requests=[]
    def open(self,request,timeout):
        self.requests.append((request,timeout))
        if isinstance(self.response,Exception):raise self.response
        return self.response


class ReadDiagnosticTests(unittest.TestCase):
    def setUp(self):
        self.token="synthetic-test-token-no-live-authority"
        self.source="a"*40
        self.env={"GITHUB_ACTIONS":"true","RUNNER_ENVIRONMENT":"github-hosted","GITHUB_REPOSITORY":d.REPO,
                  "GITHUB_REF":"refs/heads/main","GITHUB_EVENT_NAME":"workflow_dispatch","GITHUB_ACTOR":"fabjoncela",
                  "GITHUB_ACTOR_ID":"99296979","GITHUB_TRIGGERING_ACTOR":"fabjoncela","GITHUB_RUN_ATTEMPT":"1",
                  "GITHUB_WORKFLOW_REF":d.REPO+"/"+d.WORKFLOW+"@refs/heads/main","CAFE_RUNNER_DIAGNOSTIC_CONFIRM":d.CONFIRM,
                  "GITHUB_SHA":self.source,"CAFE_RUNNER_DIAGNOSTIC_SOURCE":self.source,"GITHUB_RUN_ID":"123456789",
                  "GH_TOKEN":self.token}

    def test_exact_identity_and_no_reads_on_refusal(self):
        self.assertTrue(d.identity(self.env))
        for key in self.env:
            e=dict(self.env);e[key]="bad"
            self.assertFalse(d.identity(e),key)
            with patch.dict(os.environ,e,clear=True),patch.object(d.urllib.request,"build_opener") as opener,contextlib.redirect_stdout(io.StringIO()) as output:
                self.assertEqual(d.main(),1)
                opener.assert_not_called()
                self.assertEqual(output.getvalue(),"DIAGNOSTIC-IDENTITY-REFUSED\n")

    def test_all_fixed_paths_are_get_only_and_no_body(self):
        self.assertEqual(len(d.ROWS),34)
        self.assertEqual(len({r[0] for r in d.ROWS}),34)
        for row in d.ROWS:
            root=row[2]; sentinel=b'{"private":"never print synthetic"}' if root is dict else b'["never print synthetic"]'
            response=Response(raw=sentinel);opener=Opener(response)
            self.assertEqual(d.get_status(opener,row,self.token),"HTTP-200-EXPECTED-ROOT")
            req,timeout=opener.requests[0]
            self.assertEqual(req.full_url,d.API+row[1])
            self.assertEqual(req.get_method(),"GET")
            self.assertIsNone(req.data)
            self.assertEqual(timeout,20)
            self.assertEqual(response.read_bound,d.CAP+1)
            self.assertEqual(req.get_header("Authorization"),None if row[3] else "Bearer "+self.token)
        opener=Opener(Response())
        self.assertEqual(d.get_status(opener,("arbitrary","releases",dict,False),self.token),"REFUSED-LABEL")
        self.assertEqual(opener.requests,[])

    def test_closed_error_status_and_no_redirect(self):
        row=d.ROWS[1]
        tests=((Response(403),"HTTP-403"),(Response(404),"HTTP-404"),
               (Response(raw=b'{"x":1,"X":2}'),"HTTP-200-JSON-REFUSED"),
               (Response(raw=b"[]"),"HTTP-200-ROOT-REFUSED"),
               (Response(raw=b"x"*(d.CAP+1)),"HTTP-200-SIZE-REFUSED"),
               (urllib.error.HTTPError("https://example.invalid/private",403,"never print",{},None),"HTTP-403"),
               (d.RedirectRefused(),"REDIRECT-REFUSED"),(OSError("never print"),"TRANSPORT-REFUSED"))
        for response,wanted in tests:
            self.assertEqual(d.get_status(Opener(response),row,self.token),wanted)
        with self.assertRaises(d.RedirectRefused):d.NoRedirect().redirect_request(None,None,302,"secret",{},"https://example.invalid")

    def test_fixed_log_cli_never_outputs_raw_or_alternate_credentials(self):
        row=d.LOGS[0]; raw=b"do not display synthetic"
        with patch.dict(os.environ,{"GITHUB_TOKEN":"alternate","GH_ENTERPRISE_TOKEN":"alternate","GITHUB_ENTERPRISE_TOKEN":"alternate"}),patch.object(d.subprocess,"run",return_value=subprocess.CompletedProcess([],0,raw)) as call:
            self.assertEqual(d.log_status(row,self.token),"PIN-REFUSED")
            argv,kw=call.call_args
            self.assertEqual(argv[0],["gh","api","--hostname","github.com","--allow-escape-sequences",f"repos/{d.REPO}/actions/jobs/{row[1]}/logs"])
            self.assertEqual(kw["env"]["GH_TOKEN"],self.token)
            for name in ("GITHUB_TOKEN","GH_ENTERPRISE_TOKEN","GITHUB_ENTERPRISE_TOKEN"):self.assertNotIn(name,kw["env"])
            self.assertEqual(kw["stdout"],subprocess.PIPE);self.assertEqual(kw["stderr"],subprocess.DEVNULL)
        with patch.object(d,"LOGS",(("test",row[1],len(raw),hashlib.sha256(raw).hexdigest()),)),patch.object(d.subprocess,"run",return_value=subprocess.CompletedProcess([],0,raw)):
            self.assertEqual(d.log_status(d.LOGS[0],self.token),"EXACT-PIN")
        self.assertEqual(d.log_status(("arbitrary",1,1,"x"),self.token),"REFUSED-LABEL")

    def test_hosted_workflow_has_same_permission_and_narrow_manual_guard(self):
        root=Path(__file__).resolve().parent.parent
        w=(root/d.WORKFLOW).read_text()
        self.assertIn("workflow_dispatch:",w)
        self.assertNotIn("pull_request:",w)
        self.assertNotIn("push:",w)
        self.assertIn("contents: read\n      actions: write",w)
        self.assertNotIn("contents: write",w)
        self.assertNotIn("secrets.",w)
        self.assertNotIn("environment:",w)
        for term in ("github.actor_id == '99296979'","github.run_attempt == 1","inputs.expected_source == github.sha",d.CONFIRM,"persist-credentials: false","python3 -B tools/cafe_runner_dispatch_read_diagnostic.py"):
            self.assertIn(term,w)
        self.assertNotIn("uses: ./",w)

if __name__=="__main__":unittest.main()
