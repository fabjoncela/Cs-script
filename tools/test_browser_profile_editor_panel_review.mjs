// Inert DOM contract fixture. Does not launch a browser or edit an actual profile.
import {readFileSync,writeFileSync,mkdtempSync,unlinkSync,rmdirSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
import {mountProfileEditorPanelReview} from './browser_profile_editor_panel_review.mjs';
const EDITOR='ce3486fc36c6e1643e014c066341cb45bdc75545',READ='22f1474e7b605a00032b941dc3badd3fff2ae3ad';
assert.equal(process.argv.length,4);
const editor=resolve(process.argv[2]),read=resolve(process.argv[3]);
const env=Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')));
const git=(root,args)=>execFileSync('git',['--no-replace-objects','-C',root,...args],{env,maxBuffer:1024*1024});
for(const [root,commit] of [[editor,EDITOR],[read,READ]])assert.equal(git(root,['rev-parse','HEAD']).toString().trim(),commit);
const filenames=['browser_strict_shared_draft_review.mjs','browser_edit_profile_draft_review.mjs','browser_public_bundle_read_review.mjs'];
const blob=(root,commit,file)=>git(root,['show',commit+':tools/'+file]);
const strict=blob(editor,EDITOR,filenames[0]);assert(strict.equals(blob(read,READ,filenames[0])));
const owned=mkdtempSync(join(tmpdir(),'cafe-panel-review-')),created=[];
try{
  const sources=[strict,blob(editor,EDITOR,filenames[1]),blob(read,READ,filenames[2])];
  for(let i=0;i<filenames.length;i++){const p=join(owned,filenames[i]);writeFileSync(p,sources[i],{flag:'wx'});created.push(p);}
  const {createEditProfileDraftReview}=await import(pathToFileURL(created[1]).href);
  const {projectPublicBundleReadReview}=await import(pathToFileURL(created[2]).href);
  const fixture=JSON.parse(readFileSync(0,'utf8'));assert.equal(fixture.backendSource,'444b087fff698a17124ffcbd60d43efef8a08e9b');assert.equal(fixture.cases.length,6);
  // Minimal inert DOM surface exercising actual shell's documented element and
  // listener contract. Deliberately not a visual/accessibility browser claim.
  class Element{
    constructor(tag,doc){this.tagName=tag;this.ownerDocument=doc;this.parentNode=null;this.children=[];this.attributes={};this.listeners=new Map();this.hidden=false;this.disabled=false;this.value='';this.checked=false;this._text='';}
    set textContent(v){this.replaceChildren();this._text=String(v);}
    get textContent(){return this._text+this.children.map(c=>c.textContent).join('');}
    setAttribute(k,v){this.attributes[k]=String(v);}
    append(...children){for(const c of children){if(c.parentNode)c.parentNode.removeChild(c);this.children.push(c);c.parentNode=this;}}
    removeChild(c){const i=this.children.indexOf(c);assert(i>=0);this.children.splice(i,1);c.parentNode=null;}
    replaceChildren(...children){for(const c of [...this.children])this.removeChild(c);this._text='';this.append(...children);}
    addEventListener(name,fn){const list=this.listeners.get(name)??[];list.push(fn);this.listeners.set(name,list);}
    removeEventListener(name,fn){this.listeners.set(name,(this.listeners.get(name)??[]).filter(f=>f!==fn));}
    emit(name){for(const fn of this.listeners.get(name)??[])fn({type:name});}
  }
  const doc={createElement(name){return new Element(name,doc);}};
  const traverse=n=>[n,...n.children.flatMap(traverse)];
  const root=doc.createElement('main'),sentinel=doc.createElement('p');sentinel.textContent='Existing content';root.append(sentinel);
  const panel=mountProfileEditorPanelReview(root,{catalogue:fixture.catalogue,createEditor:createEditProfileDraftReview,projectRead:projectPublicBundleReadReview});
  const nodes=()=>traverse(root),get=(pred)=>{const match=nodes().find(pred);assert(match,'expected review element');return match;};
  const status=()=>get(n=>n.attributes.role==='status').textContent;
  const previewButton=()=>get(n=>n.tagName==='button'&&n.textContent==='Preview changes');
  const field=name=>get(n=>n.tagName==='input'&&n.name===name);
  const previewList=()=>get(n=>n.tagName==='ul');
  assert.equal(root.children[0],sentinel);assert(previewButton().disabled);
  assert.equal(nodes().filter(n=>n.tagName==='form'||'action' in n.attributes||'href' in n.attributes).length,0);
  for(const button of nodes().filter(n=>n.tagName==='button'))assert.equal(button.type,'button');
  let accepted=0;
  for(const c of fixture.cases){
    const req=panel.beginRead(c.profileId);assert.equal(status(),'Loading selected profile...');assert(previewButton().disabled);assert.equal(nodes().filter(n=>n.tagName==='input').length,0);
    const ready=await panel.completeRead(req,JSON.stringify(c.envelope));
    assert.equal(ready.baseRevision,c.expected.revision);assert.equal(status(),'Profile '+c.profileId+' - revision '+c.expected.revision+' loaded. Preview only.');assert(!previewButton().disabled);
    const inputs=nodes().filter(n=>n.tagName==='input');assert.equal(inputs.length,12);
    for(const input of inputs){assert.equal(input.parentNode.tagName,'label');assert(input.parentNode._text.length>2);assert(['checkbox','text'].includes(input.type));}
    for(const name of ['LaunchWebsiteUrl','VoicePushToTalkKey','CfgDownloadUrl','ProfileName','Sensitivity'])assert(!inputs.some(n=>n.name===name));
    assert.equal(field('PointerSpeed').value,String(c.expected.profile.PointerSpeed));
    assert.equal(field('LaunchApps').checked,c.expected.profile.LaunchApps);
    const change=c.expected.profile.PointerSpeed===12?'11':'12';field('PointerSpeed').value=change;field('PointerSpeed').emit('input');
    const staged=await panel.preview();assert.equal(staged.fields.profile.PointerSpeed,Number(change));assert(staged.changed);assert(panel.state().previewVisible);assert.match(previewList().textContent,new RegExp('Pointer speed: '+change));
    field('PointerSpeed').value='11.0';field('PointerSpeed').emit('input');assert(!panel.state().previewVisible);
    await assert.rejects(panel.preview(),/invalid-form-value/);assert(!panel.state().previewVisible);assert.match(status(),/Draft not valid/);
    panel.discard();assert.equal(field('PointerSpeed').value,String(c.expected.profile.PointerSpeed));assert(!panel.state().previewVisible);accepted++;
  }
  const a=fixture.cases[0],b=fixture.cases[1];
  const prior=panel.beginRead(a.profileId),late=panel.completeRead(prior,JSON.stringify(a.envelope)),lateReject=assert.rejects(late,/stale-panel/);
  const newer=panel.beginRead(b.profileId);await panel.completeRead(newer,JSON.stringify(b.envelope));await lateReject;assert.match(status(),new RegExp(b.profileId));
  const input=field('PointerSpeed');input.value='11';input.emit('input');const pending=panel.preview(),old=assert.rejects(pending,/stale-preview/);input.value='12';input.emit('input');await old;assert(!panel.state().previewVisible);assert.equal(status(),'Changes not previewed.');
  await panel.preview();assert(panel.state().previewVisible);
  const removedInput=input,current=panel.beginRead(a.profileId);await assert.rejects(panel.completeRead(current,JSON.stringify(fixture.conditional)),/read-unavailable/);
  assert.equal(panel.state().phase,'ReadRefused');assert(previewButton().disabled);assert.equal(nodes().filter(n=>n.tagName==='input').length,0);await assert.rejects(panel.preview(),/not-ready/);
  const again=panel.beginRead(b.profileId);await panel.completeRead(again,JSON.stringify(b.envelope));await panel.preview();removedInput.emit('input');assert(panel.state().previewVisible,'detached old input cannot change current preview');
  const closing=panel.beginRead(a.profileId),closingPending=panel.completeRead(closing,JSON.stringify(a.envelope)),closeReject=assert.rejects(closingPending,/stale-panel/);panel.close();await closeReject;assert.equal(panel.state().phase,'Closed');assert(previewButton().disabled);
  assert.equal(typeof panel.save,'undefined');assert.equal(typeof panel.apply,'undefined');panel.dispose();assert.deepEqual(root.children,[sentinel]);
  console.log(`PASS: ${accepted} actual disposable bundle-to-panel read/typed-preview fixtures, semantic labels/status, stale load/input, invalid edit/discard/refusal and no Save/network form.`);
}finally{for(const path of created)unlinkSync(path);rmdirSync(owned);}
