// Native Node driver, pure synthetic data. No browser app, network, Save or Apply.
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {formPatchReview,createEditProfileDraftReview} from './browser_edit_profile_draft_review.mjs';
const vectors=JSON.parse(readFileSync(0,'utf8'));
assert.equal(vectors.contractVersion,1);
assert.equal(vectors.backendSource,'5141f649bdf00789d9bf5d8ea76e31d2e6d6fd96');
const cat=vectors.catalogue, stringify=JSON.stringify;
const convert=o=>JSON.parse(stringify(o));
const rowsFor=patch=>{
  const rows=[];
  const add=(section,field,value)=>rows.push({section,field,value:typeof value==='number'?String(value):value});
  for(const [k,v] of Object.entries(patch.profile??{}))add('profile',k,v);
  for(const [k,v] of Object.entries(patch.graphics??{})){
    if(k==='Settings')for(const [field,value] of Object.entries(v))add('graphics',field,value);
    else add('graphics',k,v);
  }
  for(const [k,v] of Object.entries(patch.cfg??{}))add('cfg',k,v);
  return rows;
};
const project=draft=>{
  const profile={},graphics={RefreshPolicy:draft.graphics.RefreshPolicy,ScalingMode:draft.graphics.ScalingMode};
  for(const k of [...Object.keys(cat.profileNumericRules),...cat.profileBooleanFields])profile[k]=draft.profile[k];
  for(const k of Object.keys(cat.graphicsRules))if(Object.hasOwn(draft.graphics.Settings,k))graphics[k]=draft.graphics.Settings[k];
  return {profile,graphics};
};
const accepted=vectors.cases.filter(c=>c.expected.status==='accept');
assert(accepted.length>=15);
let parity=0;
for(const c of accepted){
  const req=JSON.parse(c.requestJson),form=rowsFor(req.patch),editor=createEditProfileDraftReview(cat);
  const mapped=convert(formPatchReview(cat,stringify(form)));
  // An empty section is a no-op; the form adapter does not synthesize empty groups.
  assert.deepEqual(rowsFor(mapped),form,c.id+' typed form round trip');
  const ticket=editor.beginLoad(req.profileId);
  const ready=await editor.acceptBundle(ticket,c.snapshotJson);
  assert.equal(ready.status,'Ready');
  assert.deepEqual(convert(ready.fields),project(JSON.parse(c.snapshotJson)));
  const staged=await editor.stageForm(ticket,stringify(form));
  assert.equal(staged.status,'DraftStaged');
  assert.equal(staged.reviewOnly,true);
  assert.equal(staged.baseRevision,c.expected.value.baseRevision);
  assert.equal(staged.changed,c.expected.value.changed);
  assert.deepEqual(convert(staged.fields),project(c.expected.value.draft));
  if(req.patch.cfg?.Sensitivity!==undefined)assert.equal(staged.sensitivityPreview,req.patch.cfg.Sensitivity);
  else assert(!Object.hasOwn(staged,'sensitivityPreview'));
  for(const opaque of ['cfg','draft','baseHashes','LaunchWebsiteUrl','CfgDownloadUrl','VoicePushToTalkKey']){
    assert(!Object.hasOwn(staged,opaque));assert(!Object.hasOwn(staged.fields.profile,opaque));
  }
  assert(Object.isFrozen(staged.fields.profile));assert(Object.isFrozen(staged));
  editor.close();assert.equal(editor.state().status,'Closed');parity++;
}
const base=accepted.find(c=>JSON.parse(c.requestJson).profileId==='FabMode');
assert(base);
const e=createEditProfileDraftReview(cat);
let t=e.beginLoad('FabMode');await e.acceptBundle(t,base.snapshotJson);
const row=(section,field,value)=>stringify([{section,field,value}]);
const valid=row('profile','PointerSpeed','11');
let refusals=0;
for(const [form,reason] of [
  [row('profile','PointerSpeed',' +11 '),'invalid-form-value'],
  [row('profile','PointerSpeed','11.0'),'invalid-form-value'],
  [row('profile','PointerSpeed','1e1'),'invalid-form-value'],
  [row('profile','PointerSpeed','01'),'invalid-form-value'],
  [row('profile','PointerSpeed','-0'),'invalid-form-value'],
  [row('profile','PointerSpeed',11),'invalid-form-value'],
  [row('profile','PointerSpeed','11\n'),'invalid-form-value'],
  [row('profile','PointerSpeed','9007199254740992'),'invalid-form-value'],
  [row('profile','PointerSpeed','99'),'invalid-draft'],
  [row('profile','LaunchApps','false'),'invalid-form-value'],
  [row('profile','LaunchWebsiteUrl','https://bad.invalid'),'unsupported-edit'],
  [row('profile','VoicePushToTalkKey','K'),'unsupported-edit'],
  [row('profile','ProfileName','ArliMode'),'unsupported-edit'],
  [row('profile','CfgDownloadUrl','/tmp'),'unsupported-edit'],
  [row('profile','__proto__','1'),'unsupported-edit'],
  [row('profile','Pointer\u00adspeed','11'),'unsupported-edit'],
  [row('graphics','Width','1920'),'invalid-draft'],
  [row('graphics','RefreshPolicy','highest'),'invalid-form-value'],
  [row('cfg','Sensitivity',1.25),'invalid-form-value'],
  [row('cfg','Sensitivity','1.25\n'),'invalid-draft'],
  [row('cfg','Raw','malformed'),'unsupported-edit'],
  ['[{"section":"profile","field":"PointerSpeed","field":"Hue","value":"11"}]','duplicate-field'],
  [stringify([{section:'profile',field:'PointerSpeed',value:'11'},{section:'profile',field:'PointerSpeed',value:'12'}]),'duplicate-edit'],
  ['{}','invalid-form'],
  ['['+' '.repeat(65536)+']','invalid-form'],
]){
  await e.stageForm(t,valid);assert.equal(e.state().status,'DraftStaged');
  await assert.rejects(e.stageForm(t,form),err=>err.message===reason,form.slice(0,50));
  assert.equal(e.state().status,'DraftRefused');assert(!Object.hasOwn(e.state(),'fields'));refusals++;
}
// Real asynchronous digest yields; selection, reload, closing and newer staging
// supersede both success and failure of older work. No ticket is interchangeable.
const oldStage=e.stageForm(t,valid),oldRejection=assert.rejects(oldStage,/stale-editor/);
const newStage=e.stageForm(t,row('profile','PointerSpeed','12'));
await oldRejection;assert.equal((await newStage).fields.profile.PointerSpeed,12);
const lateStage=e.stageForm(t,valid),lateRejection=assert.rejects(lateStage,/stale-editor/);
const t2=e.beginLoad('FabMode');await e.acceptBundle(t2,base.snapshotJson);await lateRejection;
assert.equal(e.state().status,'Ready');await assert.rejects(e.stageForm(t,valid),/stale-editor/);
const t3=e.beginLoad('FabMode');const pending=e.acceptBundle(t3,base.snapshotJson),pendingRejection=assert.rejects(pending,/stale-editor/);
e.close();await pendingRejection;assert.equal(e.state().status,'Closed');
const t4=e.beginLoad('ArliMode');await assert.rejects(e.acceptBundle(t4,base.snapshotJson),/invalid-draft/);assert.equal(e.state().status,'LoadRefused');
const t5=e.beginLoad('FabMode');await assert.rejects(e.stageForm(t5,valid),/not-ready/);
const pendingLoad=e.acceptBundle(t5,base.snapshotJson);await assert.rejects(e.acceptBundle(t5,base.snapshotJson),/not-loading/);await pendingLoad;
assert.equal(e.state().status,'Ready');await assert.rejects(e.acceptBundle(t5,base.snapshotJson),/not-loading/);
// Editing the caller's reviewed catalogue after construction cannot alter
// in-flight field allowlists. The private value copy stays unchanged.
const mutable=convert(cat),isolated=createEditProfileDraftReview(mutable),it=isolated.beginLoad('FabMode');
mutable.profileNumericRules.LaunchWebsiteUrl=[1,2];await isolated.acceptBundle(it,base.snapshotJson);
await assert.rejects(isolated.stageForm(it,row('profile','LaunchWebsiteUrl','1')),/unsupported-edit/);
// A valid but older snapshot or conflicting same-revision bytes cannot replace
// a previously observed canonical base within this editor instance.
const newer=JSON.parse(base.snapshotJson);newer.revision++;
const t6=e.beginLoad('FabMode');await e.acceptBundle(t6,stringify(newer));
const t7=e.beginLoad('FabMode');await assert.rejects(e.acceptBundle(t7,base.snapshotJson),/stale-base/);
const divergent=convert(newer);divergent.profile.PointerSpeed=divergent.profile.PointerSpeed===11?12:11;
const t8=e.beginLoad('FabMode');await assert.rejects(e.acceptBundle(t8,stringify(divergent)),/stale-base/);
const t9=e.beginLoad('FabMode');await e.acceptBundle(t9,stringify(newer));assert.equal(e.state().baseRevision,newer.revision);
assert.equal(typeof e.save,'undefined');assert.equal(typeof e.apply,'undefined');assert.equal(typeof e.submit,'undefined');
console.log(`PASS: ${parity} reference-accepted editor previews, ${refusals} failed-form cases, stale selection/load/stage/close and opaque-field checks. Review-only.`);
