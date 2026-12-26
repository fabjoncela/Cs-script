#!/usr/bin/env python3
"""Actual pinned backend graphics history GETs on an isolated synthetic SQLite only."""
from __future__ import annotations
import argparse
import contextlib
import copy
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import urllib.error
import urllib.request
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
BACKEND = '87ba72bc17bf553a5f7708685bb30fefd53815d4'

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise RuntimeError('unexpected fixture redirect')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--backend-checkout', required=True, type=Path)
    checkout = parser.parse_args().backend_checkout.resolve()
    git_env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
    def git(*args):
        return subprocess.check_output(['git','--no-replace-objects','-C',str(checkout),*args],env=git_env)
    if git('rev-parse','HEAD').decode().strip() != BACKEND or git('status','--porcelain','--untracked-files=all').strip():
        raise SystemExit('fixture requires clean pinned backend source')
    for name in ('server.py','validation.py','error_reports.py'):
        path=checkout/name
        if path.is_symlink() or path.read_bytes().replace(b'\r\n',b'\n') != git('show',BACKEND+':'+name).replace(b'\r\n',b'\n'):
            raise SystemExit('fixture backend source mismatch')
    sys.path.insert(0,str(checkout))
    catalogue=json.loads((ROOT/'tools/fixtures/shared-schema-v1.json').read_text(encoding='utf-8'))['catalogue']
    cases=[]
    with tempfile.TemporaryDirectory(prefix='cafe-cs2-history-review-') as temp:
        safe_env={k:os.environ[k] for k in ('SYSTEMROOT','WINDIR','TEMP','TMP','PATH') if k in os.environ}
        with patch.dict(os.environ,{**safe_env,'CAFELAUNCHER_DATA_DIR':temp},clear=True),contextlib.redirect_stderr(io.StringIO()),contextlib.redirect_stdout(io.StringIO()):
            import server
            import validation
            if server._db_path()!=Path(temp).resolve()/'cafelauncher.sqlite3':
                raise SystemExit('unexpected fixture data directory')
            server._initialize()
            expected={}
            with server._connect() as connection:
                for index,name in enumerate(validation.PROFILE_CFG_FILES):
                    profile=validation.normalize_profile(name,{'SchemaVersion':1,'ProfileName':name})
                    template=json.loads((ROOT/'graphics'/(name+'.json')).read_text(encoding='utf-8'))
                    def graphics(sample,policy,refresh):
                        result=copy.deepcopy(template);result['RefreshPolicy']=policy;result['Settings']['MSAASamples']=sample
                        if refresh is None: result['Settings'].pop('RefreshHz',None)
                        else: result['Settings']['RefreshHz']=refresh
                        return validation.normalize_graphics(name,result,profile)
                    # Fab: five real graphics changes to verify the three-old limit.
                    # Other profiles alternate exact-restorable and Highest without
                    # optional refresh, which the existing patch cannot delete.
                    if index==0:
                        graphics_versions=[graphics(sample,'Exact',360) for sample in (0,2,4,8,16)]
                    else:
                        historical=graphics(4,'Highest',None) if index%2==0 else graphics(4,'Exact',300)
                        graphics_versions=[historical,graphics(2,'Highest',None) if name=='Provmode' else graphics(2,'Exact',360)]
                    cfg='// synthetic fixture\r\nsensitivity "1.2"\r\nbind r +reload\r\n'
                    cfg_new=cfg.replace('"1.2"','"1.3"')
                    validation.validate_cfg(cfg);validation.validate_cfg(cfg_new)
                    stored=[]
                    for revision,g in enumerate(graphics_versions,start=1):
                        stored.append((revision,profile,g,cfg))
                    # Two newer profile revisions with unchanged graphics, one CFG
                    # update and one profile update. Head revision != base revision.
                    head=stored[-1][0];last=graphics_versions[-1]
                    stored.append((head+1,profile,last,cfg_new))
                    profile_new=copy.deepcopy(profile);profile_new['PointerSpeed']=11 if profile['PointerSpeed']!=11 else 12
                    profile_new=validation.normalize_profile(name,profile_new)
                    stored.append((head+2,profile_new,last,cfg_new))
                    graphics_changes=[];prior=None
                    for revision,p,g,c in stored:
                        created=f'2026-12-26T15:{revision:02d}:00.123456Z'
                        p_json=json.dumps(p,sort_keys=True,separators=(',',':'))
                        g_json=json.dumps(g,sort_keys=True,separators=(',',':'))
                        connection.execute('INSERT INTO profile_revisions VALUES (?, ?, ?, ?, ?, ?)',(name,revision,created,p_json,g_json,c))
                        if g_json!=prior: graphics_changes.append({'revision':revision,'createdUtc':created,'graphics':g})
                        prior=g_json
                    expected[name]={'base':{'revision':head+2,'profile':profile_new,'graphics':last,'cfg':cfg_new,'createdUtc':f'2026-12-26T15:{head+2:02d}:00.123456Z'},'history':{'profile':name,'revisions':list(reversed(graphics_changes))[:4]}}
            httpd=server.BoundedHTTPServer(('127.0.0.1',0),server.ApiHandler)
            thread=threading.Thread(target=httpd.serve_forever,daemon=True);thread.start()
            origin=f'http://127.0.0.1:{httpd.server_address[1]}'
            opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
            def get(path,bundle=False):
                try: response=opener.open(urllib.request.Request(origin+path,method='GET',headers={'Accept':'application/json','Cache-Control':'no-cache'}),timeout=5)
                except urllib.error.HTTPError as exc: response=exc
                with response:
                    if response.geturl()!=origin+path: raise RuntimeError('fixture route changed')
                    body=response.read(4*1024*1024+1)
                    if len(body)>4*1024*1024: raise RuntimeError('fixture response oversized')
                    result={'method':'GET','requestPath':path,'responsePath':path,'redirected':False,'cacheMode':'no-store','status':response.status,'contentType':response.headers.get('Content-Type'),'cacheControl':response.headers.get('Cache-Control'),'bodyText':body.decode('utf-8','strict')}
                    if bundle: result.update(etag=response.headers.get('ETag'),revisionHeader=response.headers.get('X-Profile-Revision'))
                    return result
            try:
                for name,values in expected.items():
                    bundle=get(f'/v1/profiles/{name}/bundle',True);history=get(f'/v1/graphics/{name}/history?limit=3')
                    if bundle['status']!=200 or history['status']!=200 or json.loads(bundle['bodyText'])!=values['base'] or json.loads(history['bodyText'])!=values['history']:
                        raise RuntimeError('actual fixture GET response mismatch')
                    cases.append({'profileId':name,'bundle':bundle,'history':history,'expected':values})
                missing=cases[-1]['profileId']
                with server._connect() as connection: connection.execute('DELETE FROM profile_revisions WHERE profile_name=?',(missing,))
                empty=get(f'/v1/graphics/{missing}/history?limit=3')
                if empty['status']!=200 or json.loads(empty['bodyText'])!={'profile':missing,'revisions':[]}:raise RuntimeError('fixture empty-history response mismatch')
            finally:
                httpd.shutdown();httpd.server_close();thread.join(timeout=2)
    print(json.dumps({'backendSource':BACKEND,'catalogue':catalogue,'cases':cases,'empty':empty,'emptyProfileId':missing},ensure_ascii=True,separators=(',',':')))

if __name__=='__main__':main()
