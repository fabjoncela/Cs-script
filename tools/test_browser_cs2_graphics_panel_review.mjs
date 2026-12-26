// Inert DOM parity fixture, actual disposable current/history responses, no browser/app writes.
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync,mkdtempSync,unlinkSync,rmdirSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {createEditProfileDraftReview} from './browser_edit_profile_draft_review.mjs';
import {projectPublicBundleReadReview} from './browser_public_bundle_read_review.mjs';
import {mountCs2GraphicsPanelReview} from './browser_cs2_graphics_panel_review.mjs';
const HISTORY='c3b950e1b182197ba0c990d30d361de5456f0d81';assert.equal(process.argv.length,3);
const checkout=resolve(process.argv[2]),rootPath=fileURLToPath(new URL('..',import.meta.url));
const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')));
const git=(root,args)=>execFileSync('git',['--no-replace-objects','-C',root,...args],{env,maxBuffer:1024*1024});
assert.equal(git(checkout,['rev-parse','HEAD']).toString().trim(),HISTORY);
const names=['browser_strict_shared_draft_review.mjs','browser_graphics_history_draft_review.mjs'];
const strict=git(checkout,['show',HISTORY+':tools/'+names[0]]);assert(strict.equals(git(rootPath,['show','HEAD:tools/'+names[0]])));
const owned=mkdtempSync(join(tmpdir(),'cafe-cs2-panel-review-')),created=[];
try{
  const sources=[strict,git(checkout,['show',HISTORY+':tools/'+names[1]])];
  for(let i=0;i<names.length;i++){const p=join(owned,names[i]);writeFileSync(p,sources[i],{flag:'wx'});created.push(p);}
  const {createGraphicsHistoryDraftReview}=await import(pathToFileURL(created[1]).href);
  const fixture=JSON.parse(readFileSync(0,'utf8'));assert.equal(fixture.backendSource,'87ba72bc17bf553a5f7708685bb30fefd53815d4');assert.equal(fixture.cases.length,6);
  class Element{
    constructor(tag,doc){this.tagName=tag;this.ownerDocument=doc;this.children=[];this.parentNode=null;this.attributes={};this.listeners=new Map();this._text='';this.value='';this.hidden=false;this.disabled=false;}
    set textContent(v){this.replaceChildren();this._text=String(v);}
    get textContent(){return this._text+this.children.map(c=>c.textContent).join('');}
    setAttribute(k,v){this.attributes[k]=String(v);}
    append(...children){for(const c of children){if(c.parentNode)c.parentNode.removeChild(c);this.children.push(c);c.parentNode=this;}}
    removeChild(c){const i=this.children.indexOf(c);assert(i>=0);this.children.splice(i,1);c.parentNode=null;}
    replaceChildren(...children){for(const c of [...this.children])this.removeChild(c);this._text='';this.append(...children);}
    addEventListener(k,f){const list=this.listeners.get(k)??[];list.push(f);this.listeners.set(k,list);}
    removeEventListener(k,f){this.listeners.set(k,(this.listeners.get(k)??[]).filter(x=>x!==f));}
    emit(k){for(const f of this.listeners.get(k)??[])f({type:k});}
  }
  const doc={createElement:name=>new Element(name,doc)},root=doc.createElement('main'),sentinel=doc.createElement('p');sentinel.textContent='Existing content';root.append(sentinel);
  const panel=mountCs2GraphicsPanelReview(root,{catalogue:fixture.catalogue,createEditor:createEditProfileDraftReview,projectRead:projectPublicBundleReadReview,createHistory:createGraphicsHistoryDraftReview});
  const walk=n=>[n,...n.children.flatMap(walk)],nodes=()=>walk(root),get=pred=>{const n=nodes().find(pred);assert(n);return n;};
  const currentStatus=()=>get(n=>n.attributes.role==='status').textContent;
  const historySection=()=>get(n=>n.attributes['aria-label']==='Graphics history');
  const historyStatus=()=>walk(historySection()).find(n=>n.attributes.role==='status').textContent;
  const previewSection=()=>get(n=>n.attributes['aria-label']==='CS2 draft preview');
  const controls=()=>nodes().filter(n=>['input','select'].includes(n.tagName));
  const field=name=>get(n=>n.name===name&&['input','select'].includes(n.tagName));
  const button=text=>get(n=>n.tagName==='button'&&n.textContent===text);
  const update=(name,value)=>{const input=field(name);input.value=value;input.emit('input');};
  const open=async c=>{const r=panel.beginRead(c.profileId);return panel.completeRead(r,JSON.stringify(c.bundle));};
  assert(button('Preview CS2 changes').disabled&&button('Load graphics history').disabled);assert.equal(nodes().filter(n=>n.tagName==='form'||n.attributes.action||n.attributes.href).length,0);
  let currentCases=0,historyCases=0,exact=0,refused=0,partialButton=null;
  for(const c of fixture.cases){
    const ready=await open(c);const base=c.expected.base.graphics;
    assert.equal(ready.baseRevision,c.expected.base.revision);assert.equal(currentStatus(),'Profile '+c.profileId+' - current revision '+ready.baseRevision+' loaded. Preview only.');
    assert.equal(controls().length,21);for(const f of controls())assert.equal(f.parentNode.tagName,'label');
    assert.equal(field('RefreshHz').value,Object.hasOwn(base.Settings,'RefreshHz')?String(base.Settings.RefreshHz):'');assert.equal(field('RefreshPolicy').value,base.RefreshPolicy);
    assert(!controls().some(f=>['ProfileName','VoicePushToTalkKey','LaunchWebsiteUrl','CfgDownloadUrl','RawCfg'].includes(f.name)));
    const width=base.Settings.Width===1280?'1440':'1280';update('Width',width);update('Sensitivity','1.75');
    const preview=await panel.previewCurrent();assert.equal(preview.fields.graphics.Width,Number(width));assert.equal(preview.fields.graphics.Height,base.Settings.Height);assert.equal(preview.sensitivityPreview,'1.75');assert(panel.state().previewVisible);assert.match(previewSection().textContent,/Current profile draft preview/);assert(!Object.hasOwn(preview,'cfg'));
    if(!Object.hasOwn(base.Settings,'RefreshHz')){update('RefreshPolicy','Exact');await assert.rejects(panel.previewCurrent(),/invalid-draft/);assert(!panel.state().previewVisible);update('RefreshHz','300');const exactPreview=await panel.previewCurrent();assert.equal(exactPreview.fields.graphics.RefreshHz,300);assert.equal(exactPreview.fields.graphics.RefreshPolicy,'Exact');}
    else{update('RefreshPolicy','Highest');const high=await panel.previewCurrent();assert.equal(high.fields.graphics.RefreshPolicy,'Highest');assert.equal(high.fields.graphics.RefreshHz,base.Settings.RefreshHz);update('RefreshHz','');await assert.rejects(panel.previewCurrent(),/invalid-form-value/);assert(!panel.state().previewVisible);}
    panel.discard();assert.equal(field('Width').value,String(base.Settings.Width));assert.equal(field('Sensitivity').value,'');assert(!panel.state().previewVisible);
    update('Width',width);button('Load graphics history').emit('click');const load=panel.historyRequest();assert(load);assert.equal(panel.state().historyPhase,'Loading');
    const view=await panel.completeHistoryRead(load,JSON.stringify(c.history));assert.equal(view.baseRevision,c.expected.base.revision);assert(view.graphicsHeadRevision<view.baseRevision);
    assert.equal(historyStatus(),'Current profile revision '+view.baseRevision+'; current graphics last changed at revision '+view.graphicsHeadRevision+'.');assert.match(historySection().textContent,/Current graphics - revision/);
    for(const entry of view.entries.slice(1)){
      const action=button('Preview historical revision '+entry.revision);assert.equal(action.disabled,!entry.canPreviewExact);
      if(!entry.canPreviewExact){partialButton=action;assert.match(action.parentNode.textContent,/omits a currently saved setting/);await assert.rejects(panel.previewHistorical(load,entry.revision),/restore-not-representable/);assert(!panel.state().previewVisible);assert.match(currentStatus(),/Exact historical preview refused/);refused++;continue;}
      const draft=await panel.previewHistorical(load,entry.revision);assert.equal(draft.historicalRevision,entry.revision);assert.equal(draft.baseRevision,view.baseRevision);assert.deepEqual(JSON.parse(JSON.stringify(draft.graphics)),JSON.parse(JSON.stringify(entry.graphics)));assert.match(previewSection().textContent,/Historical graphics revision/);assert.match(previewSection().textContent,/Current form edits are unchanged/);assert.equal(field('Width').value,width);assert(!Object.hasOwn(draft,'cfg'));exact++;
    }
    currentCases++;historyCases++;
  }
  assert.equal(currentCases,6);assert.equal(historyCases,6);assert.equal(exact,6);assert.equal(refused,2);
  const a=fixture.cases[0],b=fixture.cases[1],empty=fixture.cases.find(c=>c.profileId===fixture.emptyProfileId);
  await open(a);const stale=panel.beginHistoryRead(),pending=panel.completeHistoryRead(stale,JSON.stringify(a.history)),old=assert.rejects(pending,/stale-history/);
  await open(b);await old;assert.equal(panel.state().historyPhase,'Closed');assert.match(currentStatus(),new RegExp(b.profileId));
  update('Width','1440');const inFlight=panel.previewCurrent(),previewOld=assert.rejects(inFlight,/stale-preview/);update('Width','1600');await previewOld;assert(!panel.state().previewVisible);
  await panel.previewCurrent();assert(panel.state().previewVisible);partialButton.emit('click');assert(panel.state().previewVisible,'old detached history button cannot invalidate current preview');
  await open(empty);const load=panel.beginHistoryRead();await assert.rejects(panel.completeHistoryRead(load,JSON.stringify(fixture.empty)),/invalid-history-response/);assert.equal(panel.state().historyPhase,'ReadRefused');assert.equal(panel.state().phase,'Ready');assert.match(historyStatus(),/Current profile remains loaded/);update('Width','1440');await panel.previewCurrent();assert(panel.state().previewVisible);
  const refusedCurrent=panel.beginRead(a.profileId);await assert.rejects(panel.completeRead(refusedCurrent,JSON.stringify({...a.bundle,status:304})),/read-unavailable/);assert.equal(panel.state().phase,'ReadRefused');assert.equal(controls().length,0);assert(button('Preview CS2 changes').disabled&&button('Load graphics history').disabled);
  assert.equal(typeof panel.save,'undefined');assert.equal(typeof panel.apply,'undefined');for(const b of nodes().filter(n=>n.tagName==='button'))assert.equal(b.type,'button');
  panel.dispose();assert.deepEqual(root.children,[sentinel]);
  console.log(`PASS: ${currentCases} current typed CS2 panels, ${historyCases} distinct history views, ${exact} exact history previews, ${refused} explicit partial-restore refusals; stale selection/input/refusal, no Save/Apply/transport.`);
}finally{for(const p of created)unlinkSync(p);rmdirSync(owned);}
