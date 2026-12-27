// Actual isolated headless browser acceptance of the review-only panel. No user
// profile, live backend request, public app integration, authority, Save or Apply.
import assert from 'node:assert/strict';
import {readFileSync,mkdtempSync,mkdirSync,realpathSync,rmSync,existsSync} from 'node:fs';
import {spawn,execFileSync} from 'node:child_process';
import {createServer,get} from 'node:http';
import {tmpdir} from 'node:os';
import {join,resolve,relative,sep,basename} from 'node:path';
const HISTORY='c3b950e1b182197ba0c990d30d361de5456f0d81',PANEL='bcf69637e029a2784d9fbb9d9d4ae18bff74502c';
assert.equal(process.argv.length,5,'history/panel exact checkout paths and Chrome executable required');
const [history,panel,chrome]=process.argv.slice(2).map(p=>resolve(p));assert(existsSync(chrome));assert(['chrome.exe','google-chrome','google-chrome-stable','chromium','chromium-browser'].includes(basename(chrome).toLowerCase()),'expected known isolated Chromium executable');
const gitEnv=Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')));
const git=(root,args)=>execFileSync('git',['--no-replace-objects','-C',root,...args],{env:gitEnv,maxBuffer:1024*1024});
for(const [root,commit] of [[history,HISTORY],[panel,PANEL]])assert.equal(git(root,['rev-parse','HEAD']).toString().trim(),commit);
const names=['browser_strict_shared_draft_review.mjs','browser_edit_profile_draft_review.mjs','browser_public_bundle_read_review.mjs','browser_graphics_history_draft_review.mjs','browser_cs2_graphics_panel_review.mjs'];
const blob=(root,commit,name)=>git(root,['show',commit+':tools/'+name]);
const strict=blob(history,HISTORY,names[0]);assert(strict.equals(blob(panel,PANEL,names[0])));
const sources=[strict,blob(panel,PANEL,names[1]),blob(panel,PANEL,names[2]),blob(history,HISTORY,names[3]),blob(panel,PANEL,names[4])];
const fixture=JSON.parse(readFileSync(0,'utf8'));assert.equal(fixture.backendSource,'87ba72bc17bf553a5f7708685bb30fefd53815d4');assert.equal(fixture.cases.length,6);
const html=`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Inert Cafe CS2 editor fixture</title><link rel="stylesheet" href="/fixture.css"></head><body><main id="mount"><p id="sentinel">Existing fixture content</p></main><script type="module" src="/fixture.mjs"></script></body></html>`;
// Fixture-only representative responsive layout; production CSS is not tested.
const css=`*{box-sizing:border-box}body{margin:0;padding:12px;font:16px/1.5 system-ui,sans-serif;color:#111;background:#fff}main{max-width:720px;margin:auto}fieldset{min-inline-size:0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px;padding:12px}label{display:flex;flex-wrap:wrap;gap:6px;align-items:center;min-width:0}input[type=text],select{width:100%;max-width:100%;min-width:0;padding:6px;font:inherit}input[type=checkbox]{width:20px;height:20px}button{padding:8px;margin:8px 8px 0 0;font:inherit}input:focus-visible,button:focus-visible{outline:3px solid #0844b0;outline-offset:2px}[hidden]{display:none!important}@media(max-width:480px){fieldset{grid-template-columns:1fr}button{max-width:100%;white-space:normal}}`;
const app=`import {createEditProfileDraftReview} from '/${names[1]}';\nimport {projectPublicBundleReadReview} from '/${names[2]}';\nimport {createGraphicsHistoryDraftReview} from '/${names[3]}';\nimport {mountCs2GraphicsPanelReview} from '/${names[4]}';\nconst fixture=await (await fetch('/fixture.json',{cache:'no-store',credentials:'omit',redirect:'error'})).json();\nconst panel=mountCs2GraphicsPanelReview(document.getElementById('mount'),{catalogue:fixture.catalogue,createEditor:createEditProfileDraftReview,projectRead:projectPublicBundleReadReview,createHistory:createGraphicsHistoryDraftReview});\nwindow.review=Object.freeze({async load(i){const c=fixture.cases[i];const r=panel.beginRead(c.profileId);await panel.completeRead(r,JSON.stringify(c.bundle));return panel.state();},async completeHistory(i){const r=panel.historyRequest();if(!r)throw Error('no pending history request');await panel.completeHistoryRead(r,JSON.stringify(fixture.cases[i].history));return panel.state();},async unavailable(){const i=fixture.cases.findIndex(c=>c.profileId===fixture.emptyProfileId);const c=fixture.cases[i];const r=panel.beginRead(c.profileId);await panel.completeRead(r,JSON.stringify(c.bundle));const h=panel.beginHistoryRead();try{await panel.completeHistoryRead(h,JSON.stringify(fixture.empty));}catch{return panel.state();}throw Error('unexpected accepted empty history');},async race(){const a=fixture.cases[0],b=fixture.cases[1],r=panel.beginRead(a.profileId);await panel.completeRead(r,JSON.stringify(a.bundle));const h=panel.beginHistoryRead();const old=panel.completeHistoryRead(h,JSON.stringify(a.history)).then(()=>false,()=>true);const current=panel.beginRead(b.profileId);await panel.completeRead(current,JSON.stringify(b.bundle));return {oldRefused:await old,state:panel.state()};},async directPartial(i,revision){const c=fixture.cases[i],r=panel.beginRead(c.profileId);await panel.completeRead(r,JSON.stringify(c.bundle));const h=panel.beginHistoryRead();await panel.completeHistoryRead(h,JSON.stringify(c.history));try{await panel.previewHistorical(h,revision);}catch(e){return {reason:e.message,state:panel.state()};}throw Error('partial preview unexpectedly accepted');},state:panel.state,close:panel.close,dispose:panel.dispose});`;
const payloads=new Map([['/',['text/html; charset=utf-8',html]],['/fixture.css',['text/css; charset=utf-8',css]],['/fixture.mjs',['text/javascript; charset=utf-8',app]],['/fixture.json',['application/json; charset=utf-8',JSON.stringify(fixture)]],...names.map((name,i)=>['/'+name,['text/javascript; charset=utf-8',sources[i]]])]);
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
const tempBase=realpathSync(tmpdir()),owned=mkdtempSync(join(tempBase,'cafe-native-cs2-'));const profile=join(owned,'profile');mkdirSync(profile);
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
  const currentStatus=()=>ev('document.querySelector("[role=status]").textContent');
  const readText=selector=>ev('document.querySelector('+JSON.stringify(selector)+').textContent');const historyStatus=()=>readText('[aria-label="Graphics history"] [role=status]');
  const previewText=()=>readText('[aria-label="CS2 draft preview"]');
  const focusButton=label=>ev('[...document.querySelectorAll("button")].find(b=>b.textContent==='+JSON.stringify(label)+').focus()');
  const keyboardButton=async label=>{await focusButton(label);await key('Enter','Enter',13);};
  const input=async(name,value)=>{await ev('document.querySelector('+JSON.stringify('input[name="'+name+'"]')+').focus();document.activeElement.select()');await cdp('Input.insertText',{text:value});};
  for(let i=0;i<fixture.cases.length;i++){
    await ev('window.review.load('+i+')');const c=fixture.cases[i];
    assert.equal(await currentStatus(),'Profile '+c.profileId+' - current revision '+c.expected.base.revision+' loaded. Preview only.');
    assert.equal(await ev('document.querySelectorAll("input,select").length'),21);
    assert.equal(await ev('document.querySelector("[name=RefreshHz]").value'),Object.hasOwn(c.expected.base.graphics.Settings,'RefreshHz')?String(c.expected.base.graphics.Settings.RefreshHz):'');
    await keyboardButton('Load graphics history');await ev('window.review.completeHistory('+i+')');
    assert.equal(await historyStatus(),'Current profile revision '+c.expected.base.revision+'; current graphics last changed at revision '+c.expected.history.revisions[0].revision+'.');
  }
  await ev('window.review.load(0)');
  const ax=await cdp('Accessibility.getFullAXTree'),named=(role,name)=>ax.nodes.some(n=>!n.ignored&&n.role?.value===role&&n.name?.value===name);
  assert(named('textbox','CS2 resolution width'));assert(named('textbox','CS2 resolution height'));assert(named('combobox','CS2 refresh policy'));assert(named('button','Preview CS2 changes'));assert(named('button','Discard CS2 edits'));assert(named('button','Load graphics history'));assert(ax.nodes.some(n=>n.role?.value==='status'));
  await ev('document.querySelector("input[name=Width]").focus()');await key('Tab','Tab',9);assert.equal(await ev('document.activeElement.name'),'Height');assert.equal(await ev('getComputedStyle(document.activeElement).outlineStyle'),'solid');
  const changedWidth=fixture.cases[0].expected.base.graphics.Settings.Width===1440?'1280':'1440';
  await input('Width',changedWidth);await input('Sensitivity','1.75');await keyboardButton('Preview CS2 changes');await until(()=>ev('window.review.state().previewVisible'),'keyboard current preview did not appear');
  assert.match(await previewText(),new RegExp('CS2 resolution width: '+changedWidth));assert.match(await previewText(),/New sensitivity: 1.75/);assert.match(await previewText(),/not saved or applied/);
  await keyboardButton('Discard CS2 edits');assert.equal(await ev('document.querySelector("input[name=Width]").value'),String(fixture.cases[0].expected.base.graphics.Settings.Width));assert.equal(await ev('window.review.state().previewVisible'),false);
  const noHz=fixture.cases.findIndex(c=>!Object.hasOwn(c.expected.base.graphics.Settings,'RefreshHz'));assert(noHz>=0);
  await ev('window.review.load('+noHz+')');assert.equal(await ev('document.querySelector("input[name=RefreshHz]").value'),'');
  await ev('document.querySelector("select[name=RefreshPolicy]").focus()');await key('End','End',35);assert.equal(await ev('document.querySelector("select[name=RefreshPolicy]").value'),'Exact');
  await keyboardButton('Preview CS2 changes');await until(()=>ev('document.querySelector("[role=status]").textContent.includes("CS2 draft refused")'),'missing exact refresh was not refused');
  await input('RefreshHz','300');await keyboardButton('Preview CS2 changes');await until(()=>ev('window.review.state().previewVisible'),'exact typed preview did not appear');assert.match(await previewText(),/Saved CS2 refresh \(Hz\): 300/);
  const partial=fixture.cases.findIndex(c=>c.expected.history.revisions.slice(1).some(e=>!Object.hasOwn(e.graphics.Settings,'RefreshHz')&&Object.hasOwn(c.expected.base.graphics.Settings,'RefreshHz')));assert(partial>=0);
  const pastPartial=fixture.cases[partial].expected.history.revisions.slice(1).find(e=>!Object.hasOwn(e.graphics.Settings,'RefreshHz'));
  await ev('window.review.load('+partial+')');await keyboardButton('Load graphics history');await ev('window.review.completeHistory('+partial+')');
  const partialLabel='Preview historical revision '+pastPartial.revision;
  assert.equal(await ev('[...document.querySelectorAll("button")].find(b=>b.textContent==='+JSON.stringify(partialLabel)+').disabled'),true);
  const partialAx=await cdp('Accessibility.getFullAXTree');assert(partialAx.nodes.some(n=>n.role?.value==='button'&&n.name?.value===partialLabel&&n.properties?.some(p=>p.name==='disabled'&&p.value?.value===true)));
  assert.match(await readText('[aria-label="Graphics history"]'),/omits a currently saved setting/);
  const denied=await ev('window.review.directPartial('+partial+','+pastPartial.revision+')');assert.equal(denied.reason,'restore-not-representable');assert.equal(denied.state.previewVisible,false);
  const exactCase=fixture.cases.findIndex(c=>c.expected.history.revisions.slice(1).some(e=>Object.keys(c.expected.base.graphics.Settings).every(k=>Object.hasOwn(e.graphics.Settings,k))));assert(exactCase>=0);
  const exactPast=fixture.cases[exactCase].expected.history.revisions.slice(1).find(e=>Object.keys(fixture.cases[exactCase].expected.base.graphics.Settings).every(k=>Object.hasOwn(e.graphics.Settings,k)));
  await ev('window.review.load('+exactCase+')');await input('Width','1600');await keyboardButton('Load graphics history');await ev('window.review.completeHistory('+exactCase+')');await keyboardButton('Preview historical revision '+exactPast.revision);
  await until(()=>ev('window.review.state().previewVisible'),'keyboard historical preview did not appear');assert.match(await previewText(),new RegExp('Historical graphics revision '+exactPast.revision));assert.match(await previewText(),/Current form edits are unchanged/);assert.equal(await ev('document.querySelector("input[name=Width]").value'),'1600');
  const race=await ev('window.review.race()');assert.equal(race.oldRefused,true);assert.equal(race.state.phase,'Ready');assert.equal(race.state.historyPhase,'Closed');
  const refused=await ev('window.review.unavailable()');assert.equal(refused.phase,'Ready');assert.equal(refused.historyPhase,'ReadRefused');assert.equal(await ev('document.querySelectorAll("input,select").length'),21);assert.match(await historyStatus(),/Current profile remains loaded/);
  await ev('window.review.load('+partial+')');await keyboardButton('Load graphics history');await ev('window.review.completeHistory('+partial+')');await cdp('Emulation.setDeviceMetricsOverride',{width:360,height:740,deviceScaleFactor:1,mobile:true});
  const layout=await ev('({width:innerWidth,scroll:document.documentElement.scrollWidth,controls:[...document.querySelectorAll("input,select,button")].every(e=>{const r=e.getBoundingClientRect();return r.left>=0&&r.right<=innerWidth+1&&r.width>0&&r.height>0;})})');assert.equal(layout.width,360);assert(layout.scroll<=360&&layout.controls);
  assert.equal(await ev('document.querySelectorAll("[type=submit],form,a").length'),0);assert.equal(await ev('location.origin'),origin);assert.equal(await ev('location.pathname'),'/');
  assert.equal(await ev('typeof window.review.save'),'undefined');assert.equal(await ev('typeof window.review.apply'),'undefined');
  await ev('window.review.dispose()');assert.equal(await ev('document.getElementById("mount").children.length'),1);assert.equal(await ev('document.getElementById("sentinel").textContent'),'Existing fixture content');
  for(const path of ['/',...names.map(n=>'/'+n),'/fixture.json'])assert(requests.includes(path));
  console.log('PASS: '+browserVersion.product+' actual isolated Chromium: six current/history profiles, AX labels/disabled partial restore, Tab/Enter, typed CS2/sensitivity and exact history preview, stale/read refusal, 360px fixture layout, dispose; no Save/Apply/navigation.');
}catch(e){console.error('isolated browser fixture failed: '+(stderr.includes('requires a non-default data directory')?'browser rejected the nondefault profile':'see bounded assertion'));throw e;}finally{
  if(ws?.readyState===WebSocket.OPEN){try{await cdp('Browser.close');}catch{}try{ws.close();}catch{}}
  for(const p of pending.values()){clearTimeout(p.timer);p.reject(Error('fixture debugger closed'));}pending.clear();
  if(child&&!exited){try{await until(()=>exited,'wait',3000);}catch{child.kill();try{await until(()=>exited,'wait',3000);}catch{}}}
  server.closeAllConnections?.();await new Promise(r=>server.close(r));
  // Exact owned scratch only, after our isolated process exited. Do not remove
  // a computed path or touch any existing Chrome user data.
  const actual=realpathSync(owned),rel=relative(tempBase,actual);
  if((!child||exited)&&rel.startsWith('cafe-native-cs2-')&&!rel.includes(sep)&&actual===owned)rmSync(owned,{recursive:true,force:true});
  else throw Error('isolated browser scratch retained for safety');
}
