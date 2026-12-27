// Actual isolated headless browser acceptance of the review-only panel. No user
// profile, live backend request, public app integration, authority, Save or Apply.
import assert from 'node:assert/strict';
import {readFileSync,mkdtempSync,mkdirSync,realpathSync,rmSync,existsSync} from 'node:fs';
import {spawn,execFileSync} from 'node:child_process';
import {createServer,get} from 'node:http';
import {tmpdir} from 'node:os';
import {join,resolve,relative,sep,basename} from 'node:path';
const EDITOR='ce3486fc36c6e1643e014c066341cb45bdc75545',READ='22f1474e7b605a00032b941dc3badd3fff2ae3ad',PANEL='d45b5e833355dbcb8e3aa6a13cb8c605f90ceefb';
assert.equal(process.argv.length,6,'editor/read/panel exact checkout paths and Chrome executable required');
const [editor,read,panel,chrome]=process.argv.slice(2).map(p=>resolve(p));assert(existsSync(chrome));assert(['chrome.exe','google-chrome','google-chrome-stable','chromium','chromium-browser'].includes(basename(chrome).toLowerCase()),'expected known isolated Chromium executable');
const gitEnv=Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')));
const git=(root,args)=>execFileSync('git',['--no-replace-objects','-C',root,...args],{env:gitEnv,maxBuffer:1024*1024});
for(const [root,commit] of [[editor,EDITOR],[read,READ],[panel,PANEL]])assert.equal(git(root,['rev-parse','HEAD']).toString().trim(),commit);
const names=['browser_strict_shared_draft_review.mjs','browser_edit_profile_draft_review.mjs','browser_public_bundle_read_review.mjs','browser_profile_editor_panel_review.mjs'];
const blob=(root,commit,name)=>git(root,['show',commit+':tools/'+name]);
const strict=blob(editor,EDITOR,names[0]);assert(strict.equals(blob(read,READ,names[0]))&&strict.equals(blob(panel,PANEL,names[0])));
const fixture=JSON.parse(readFileSync(0,'utf8'));assert.equal(fixture.backendSource,'444b087fff698a17124ffcbd60d43efef8a08e9b');assert.equal(fixture.cases.length,6);
const html=`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Inert Cafe editor fixture</title><link rel="stylesheet" href="/fixture.css"></head><body><main id="mount"><p id="sentinel">Existing fixture content</p></main><script type="module" src="/fixture.mjs"></script></body></html>`;
// Fixture-only representative responsive layout; production CSS is not tested.
const css=`*{box-sizing:border-box}body{margin:0;padding:12px;font:16px/1.5 system-ui,sans-serif;color:#111;background:#fff}main{max-width:720px;margin:auto}fieldset{min-inline-size:0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px;padding:12px}label{display:flex;flex-wrap:wrap;gap:6px;align-items:center;min-width:0}input[type=text]{width:100%;max-width:100%;min-width:0;padding:6px;font:inherit}input[type=checkbox]{width:20px;height:20px}button{padding:8px;margin:8px 8px 0 0;font:inherit}input:focus-visible,button:focus-visible{outline:3px solid #0844b0;outline-offset:2px}[hidden]{display:none!important}@media(max-width:480px){fieldset{grid-template-columns:1fr}button{max-width:100%;white-space:normal}}`;
const app=`import {createEditProfileDraftReview} from '/${names[1]}';\nimport {projectPublicBundleReadReview} from '/${names[2]}';\nimport {mountProfileEditorPanelReview} from '/${names[3]}';\nconst fixture=await (await fetch('/fixture.json',{cache:'no-store',credentials:'omit',redirect:'error'})).json();\nconst panel=mountProfileEditorPanelReview(document.getElementById('mount'),{catalogue:fixture.catalogue,createEditor:createEditProfileDraftReview,projectRead:projectPublicBundleReadReview});\nwindow.review=Object.freeze({async load(i){const c=fixture.cases[i];const r=panel.beginRead(c.profileId);await panel.completeRead(r,JSON.stringify(c.envelope));return panel.state();},async unavailable(){const r=panel.beginRead(fixture.cases[0].profileId);try{await panel.completeRead(r,JSON.stringify(fixture.conditional));}catch{return panel.state();}throw Error('unexpected accepted 304');},async race(){const a=fixture.cases[0],b=fixture.cases[1];const old=panel.beginRead(a.profileId);const p=panel.completeRead(old,JSON.stringify(a.envelope)).then(()=>false,()=>true);const current=panel.beginRead(b.profileId);await panel.completeRead(current,JSON.stringify(b.envelope));return {oldRefused:await p,state:panel.state()};},state:panel.state,close:panel.close,dispose:panel.dispose});`;
const payloads=new Map([['/',['text/html; charset=utf-8',html]],['/fixture.css',['text/css; charset=utf-8',css]],['/fixture.mjs',['text/javascript; charset=utf-8',app]],['/fixture.json',['application/json; charset=utf-8',JSON.stringify(fixture)]],...names.map((name,i)=>['/'+name,['text/javascript; charset=utf-8',[strict,blob(editor,EDITOR,names[1]),blob(read,READ,names[2]),blob(panel,PANEL,names[3])][i]]])]);
const requests=[];let blockedProxy=0;
const server=createServer((req,res)=>{
  if(req.method!=='GET'||!payloads.has(req.url)){
    if(req.url==='/favicon.ico'&&req.method==='GET'){res.writeHead(204);res.end();return;}
    blockedProxy++;res.writeHead(404);res.end();return;
  }
  requests.push(req.url);const [type,body]=payloads.get(req.url);
  res.writeHead(200,{'Content-Type':type,'Cache-Control':'no-store','Content-Security-Policy':"default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; form-action 'none'; base-uri 'none'",'X-Content-Type-Options':'nosniff'});res.end(body);
});
server.on('connect',(_req,socket)=>{blockedProxy++;socket.destroy();});
const pause=ms=>new Promise(r=>setTimeout(r,ms));
async function until(fn,message,ms=10000){const end=Date.now()+ms;while(Date.now()<end){try{const result=await fn();if(result)return result;}catch{}await pause(80);}throw Error(message);}
const tempBase=realpathSync(tmpdir()),owned=mkdtempSync(join(tempBase,'cafe-native-editor-'));const profile=join(owned,'profile');mkdirSync(profile);
let child,ws,exited=false,stderr='';
const pending=new Map();let seq=0;
function cdp(method,params={}){
  if(!ws||ws.readyState!==WebSocket.OPEN)return Promise.reject(Error('fixture CDP closed'));
  const id=++seq;return new Promise((resolve,reject)=>{const timer=setTimeout(()=>{pending.delete(id);reject(Error('fixture CDP timeout: '+method));},10000);pending.set(id,{resolve,reject,timer});ws.send(JSON.stringify({id,method,params}));});
}
async function ev(expression){const x=await cdp('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(x.exceptionDetails)throw Error('fixture browser expression refused');return x.result.value;}
async function key(key,code,vk){await cdp('Input.dispatchKeyEvent',{type:key==='Enter'?'keyDown':'rawKeyDown',key,code,windowsVirtualKeyCode:vk,...(key==='Enter'?{text:'\r',unmodifiedText:'\r'}:{})});await cdp('Input.dispatchKeyEvent',{type:'keyUp',key,code,windowsVirtualKeyCode:vk});}
function loopbackJson(port,path){return new Promise((resolve,reject)=>{const req=get({host:'127.0.0.1',port,path,timeout:1000},res=>{let body='';res.on('data',d=>{body+=d;if(body.length>1024*1024)req.destroy(Error('oversized fixture CDP reply'));});res.on('end',()=>{try{resolve(JSON.parse(body));}catch(e){reject(e);}});});req.on('error',reject);req.on('timeout',()=>req.destroy(Error('fixture CDP HTTP timeout')));});}
try{
  await new Promise((r,j)=>{server.once('error',j);server.listen(0,'127.0.0.1',r);});const port=server.address().port,origin=`http://127.0.0.1:${port}`;
  // Environment deliberately excludes service credentials and user browser data.
  const env={};for(const k of ['SYSTEMROOT','SystemRoot','WINDIR','TEMP','TMP','PATH','LANG','LC_ALL','USERPROFILE','LOCALAPPDATA','APPDATA','HOMEDRIVE','HOMEPATH','ProgramFiles','ProgramFiles(x86)','ProgramData'])if(process.env[k])env[k]=process.env[k];
  Object.assign(env,{HOME:owned,XDG_CONFIG_HOME:owned,XDG_CACHE_HOME:owned});
  child=spawn(chrome,['--headless=new','--no-first-run','--no-default-browser-check','--disable-background-networking','--disable-quic','--disable-component-update','--disable-extensions','--disable-sync','--disable-dev-shm-usage','--remote-debugging-address=127.0.0.1','--remote-debugging-port=0','--user-data-dir='+profile,'--proxy-server='+origin,'--proxy-bypass-list=127.0.0.1','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1','about:blank'],{env,windowsHide:true,stdio:['ignore','ignore','pipe']});
  child.on('exit',()=>{exited=true;});child.on('error',()=>{exited=true;});child.stderr.on('data',b=>{if(stderr.length<4000)stderr+=b.toString();});
  const debug=await until(()=>{if(exited)throw Error('fixture browser exited');const data=readFileSync(join(profile,'DevToolsActivePort'),'utf8');const p=Number(data.split(/\r?\n/)[0]);return p>0&&p<=65535?p:null;},'isolated browser debugger unavailable',15000);
  const target=await until(async()=>{const pages=await loopbackJson(debug,'/json/list');return pages.find(p=>p.type==='page'&&p.url==='about:blank');},'isolated browser page missing');
  const socketUrl=new URL(target.webSocketDebuggerUrl);assert.equal(socketUrl.protocol,'ws:');assert(['127.0.0.1','localhost'].includes(socketUrl.hostname));assert.equal(Number(socketUrl.port),debug);assert(socketUrl.pathname.startsWith('/devtools/page/'));
  ws=new WebSocket(socketUrl);await new Promise((r,j)=>{const timer=setTimeout(()=>j(Error('isolated debugger handshake timeout')),5000);ws.addEventListener('open',()=>{clearTimeout(timer);r();},{once:true});ws.addEventListener('error',()=>{clearTimeout(timer);j(Error('isolated debugger handshake failed'));},{once:true});});
  ws.addEventListener('message',event=>{const m=JSON.parse(String(event.data));if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);clearTimeout(p.timer);if(m.error)p.reject(Error('fixture CDP command failed'));else p.resolve(m.result);}});
  const browserVersion=await cdp('Browser.getVersion');assert.match(browserVersion.product,/^(Chrome|Chromium)\//);
  await cdp('Page.enable');await cdp('Accessibility.enable');await cdp('Page.navigate',{url:origin+'/'});
  await until(()=>ev('typeof window.review === "object"'),'fixture page did not initialize');
  for(let i=0;i<fixture.cases.length;i++){
    await ev('window.review.load('+i+')');const expected=fixture.cases[i];
    assert.equal(await ev('document.querySelector("[role=status]").textContent'),'Profile '+expected.profileId+' - revision '+expected.expected.revision+' loaded. Preview only.');
    assert.equal(await ev('document.querySelector(\"input[name=PointerSpeed]\").value'),String(expected.expected.profile.PointerSpeed));
  }
  await ev('window.review.load(0)');
  assert.equal(await ev('document.querySelectorAll("input").length'),12);assert.equal(await ev('document.querySelectorAll("form").length'),0);
  const ax=await cdp('Accessibility.getFullAXTree'),named=(role,name)=>ax.nodes.some(n=>!n.ignored&&n.role?.value===role&&n.name?.value===name);
  assert(named('textbox','Pointer speed'));assert(named('checkbox','Launch apps'));assert(named('button','Preview changes'));assert(named('button','Discard edits'));assert(ax.nodes.some(n=>n.role?.value==='status'));
  await ev('document.querySelector("input[name=PointerSpeed]").focus()');await key('Tab','Tab',9);
  assert.equal(await ev('document.activeElement.name'),'LogitechDPI');assert.equal(await ev('getComputedStyle(document.activeElement).outlineStyle'), 'solid');
  await ev('document.querySelector("input[name=PointerSpeed]").focus();document.activeElement.select()');await cdp('Input.insertText',{text:'12'});
  await ev('[...document.querySelectorAll("button")].find(b=>b.textContent==="Preview changes").focus()');await key('Enter','Enter',13);
  await until(()=>ev('window.review.state().previewVisible'),'keyboard preview did not appear');assert.match(await ev('document.querySelector("ul").textContent'),/Pointer speed: 12/);
  assert.equal(await ev('location.origin'),origin);assert.equal(await ev('location.pathname'),'/');
  await ev('document.querySelector("input[name=PointerSpeed]").focus();document.activeElement.select()');await cdp('Input.insertText',{text:'11.0'});
  assert.equal(await ev('window.review.state().previewVisible'),false);
  await ev('[...document.querySelectorAll("button")].find(b=>b.textContent==="Preview changes").focus()');await key('Enter','Enter',13);
  await until(()=>ev('document.querySelector("[role=status]").textContent.includes("Draft not valid")'),'invalid typed input was not refused');
  await ev('[...document.querySelectorAll("button")].find(b=>b.textContent==="Discard edits").focus()');await key('Enter','Enter',13);
  assert.equal(await ev('document.querySelector("input[name=PointerSpeed]").value'),String(fixture.cases[0].expected.profile.PointerSpeed));
  const race=await ev('window.review.race()');assert.equal(race.oldRefused,true);assert.equal(race.state.phase,'Ready');
  assert.match(await ev('document.querySelector("[role=status]").textContent'),new RegExp(fixture.cases[1].profileId));
  const refused=await ev('window.review.unavailable()');assert.equal(refused.phase,'ReadRefused');assert.equal(await ev('document.querySelectorAll("input").length'),0);
  assert.equal(await ev('[...document.querySelectorAll("button")].every(b=>b.disabled)'),true);
  // Actual responsive fixture layout at 360px CSS viewport. Not production CSS.
  await ev('window.review.load(2)');await cdp('Emulation.setDeviceMetricsOverride',{width:360,height:740,deviceScaleFactor:1,mobile:true});
  const layout=await ev('({width:innerWidth,scroll:document.documentElement.scrollWidth,controls:[...document.querySelectorAll("input,button")].every(e=>{const r=e.getBoundingClientRect();return r.left>=0&&r.right<=innerWidth+1&&r.width>0&&r.height>0;})})');assert.equal(layout.width,360);assert(layout.scroll<=360&&layout.controls);
  assert.equal(await ev('document.querySelectorAll("[type=submit],form,a").length'),0);
  assert.equal(await ev('typeof window.review.save'), 'undefined');assert.equal(await ev('typeof window.review.apply'),'undefined');
  await ev('window.review.dispose()');assert.equal(await ev('document.getElementById("mount").children.length'),1);assert.equal(await ev('document.getElementById("sentinel").textContent'),'Existing fixture content');
  for(const path of ['/',...names.map(n=>'/'+n),'/fixture.json'])assert(requests.includes(path));
  console.log('PASS: '+browserVersion.product+' actual isolated Chromium accessibility tree, Tab/Enter keyboard preview/discard, invalid raw input, stale/read refusal, 360px fixture layout, owned dispose; no Save/navigation.');
}catch(e){console.error('isolated browser fixture failed: '+(stderr.includes('requires a non-default data directory')?'browser rejected the nondefault profile':'see bounded assertion'));throw e;}finally{
  if(ws?.readyState===WebSocket.OPEN){try{await cdp('Browser.close');}catch{}try{ws.close();}catch{}}
  for(const p of pending.values()){clearTimeout(p.timer);p.reject(Error('fixture debugger closed'));}pending.clear();
  if(child&&!exited){try{await until(()=>exited,'wait',3000);}catch{child.kill();try{await until(()=>exited,'wait',3000);}catch{}}}
  server.closeAllConnections?.();await new Promise(r=>server.close(r));
  // Exact owned scratch only, after our isolated process exited. Do not remove
  // a computed path or touch any existing Chrome user data.
  const actual=realpathSync(owned),rel=relative(tempBase,actual);
  if((!child||exited)&&rel.startsWith('cafe-native-editor-')&&!rel.includes(sep)&&actual===owned)rmSync(owned,{recursive:true,force:true});
  else throw Error('isolated browser scratch retained for safety');
}
