// Actual disposable GET evidence plus already merged strict editor contracts. No Save/Apply.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createGraphicsHistoryDraftReview} from './browser_graphics_history_draft_review.mjs';
import {strictJson,bundleHashes,stageDraftReview} from './browser_strict_shared_draft_review.mjs';
import {formPatchReview} from './browser_edit_profile_draft_review.mjs';
import {projectPublicBundleReadReview} from './browser_public_bundle_read_review.mjs';
const fixture=JSON.parse(readFileSync(0,'utf8'));assert.equal(fixture.backendSource,'87ba72bc17bf553a5f7708685bb30fefd53815d4');assert.equal(fixture.cases.length,6);
const cat=fixture.catalogue,json=JSON.stringify,normal=v=>JSON.parse(json(v));
const project=g=>({RefreshPolicy:g.RefreshPolicy,ScalingMode:g.ScalingMode,Settings:g.Settings});
const bases=new Map();let histories=0,restores=0,unrepresentable=0,typed=0;
for(const c of fixture.cases){
  const base=await projectPublicBundleReadReview(cat,c.profileId,json(c.bundle));bases.set(c.profileId,base.snapshotText);
  const reviewer=createGraphicsHistoryDraftReview(cat);const view=await reviewer.inspect(c.profileId,base.snapshotText,json(c.history));
  assert.equal(view.reviewOnly,true);assert.equal(view.baseRevision,c.expected.base.revision);assert(view.graphicsHeadRevision<view.baseRevision,'CFG/profile-only revisions are not the graphics head');
  assert.equal(view.graphicsHeadRevision,c.expected.history.revisions[0].revision);assert.equal(view.entries.length,c.expected.history.revisions.length);assert(view.entries.length<=4);
  for(let i=0;i<view.entries.length;i++){
    const entry=view.entries[i],expected=c.expected.history.revisions[i];
    assert.equal(entry.revision,expected.revision);assert.equal(entry.createdUtc,expected.createdUtc);assert.deepEqual(normal(entry.graphics),project(expected.graphics));assert.equal(entry.currentGraphics,i===0);
    const can=i>0&&Object.keys(c.expected.base.graphics.Settings).every(k=>Object.hasOwn(expected.graphics.Settings,k));assert.equal(entry.canPreviewExact,can);
    assert(Object.isFrozen(entry.graphics.Settings));assert(!Object.hasOwn(entry,'cfg')&&!Object.hasOwn(entry,'profile')&&!Object.hasOwn(entry,'graphicsHash'));
    if(i===0){await assert.rejects(reviewer.previewHistorical(view.ticket,c.profileId,base.snapshotText,entry.revision),/not-historical/);continue;}
    if(!can){await assert.rejects(reviewer.previewHistorical(view.ticket,c.profileId,base.snapshotText,entry.revision),/restore-not-representable/);unrepresentable++;continue;}
    const preview=await reviewer.previewHistorical(view.ticket,c.profileId,base.snapshotText,entry.revision);assert.equal(preview.reviewOnly,true);assert.equal(preview.status,'HistoryDraftStaged');assert.equal(preview.baseRevision,base.revision);assert.deepEqual(normal(preview.graphics),project(expected.graphics));
    for(const key of ['cfg','profile','baseHashes','request','draft','snapshotText'])assert(!Object.hasOwn(preview,key));restores++;
  }
  const parsed=strictJson(base.snapshotText),hashes=await bundleHashes(parsed);
  const staged=async rows=>stageDraftReview(cat,base.snapshotText,json({contractVersion:1,profileId:c.profileId,baseRevision:base.revision,baseHashes:hashes,patch:formPatchReview(cat,json(rows))}));
  const row=(section,field,value)=>({section,field,value});
  const high=await staged([row('graphics','RefreshPolicy','Highest'),row('graphics','Width','1280'),row('graphics','Height','960'),row('cfg','Sensitivity','1.75')]);
  assert.equal(high.draft.graphics.RefreshPolicy,'Highest');assert.equal(high.draft.graphics.Settings.RefreshHz,c.expected.base.graphics.Settings.RefreshHz);assert.equal(high.draft.cfg,c.expected.base.cfg.replace('"1.3"','"1.75"'));assert.deepEqual(normal(high.draft.profile),c.expected.base.profile);
  if(!Object.hasOwn(c.expected.base.graphics.Settings,'RefreshHz'))await assert.rejects(staged([row('graphics','RefreshPolicy','Exact')]),/invalid-draft/);
  const exact=await staged([row('graphics','RefreshPolicy','Exact'),row('graphics','RefreshHz','300')]);assert.equal(exact.draft.graphics.RefreshPolicy,'Exact');assert.equal(exact.draft.graphics.Settings.RefreshHz,300);assert.equal(exact.draft.cfg,c.expected.base.cfg);
  await assert.rejects(staged([row('graphics','Width','1280')]),/invalid-draft/);await assert.rejects(staged([row('graphics','RefreshHz','300.0')]),/invalid-form-value/);await assert.rejects(staged([row('graphics','RefreshHz',null)]),/invalid-form-value/);await assert.rejects(staged([row('cfg','Raw','sensitivity 2')]),/unsupported-edit/);typed++;
  reviewer.close();await assert.rejects(reviewer.previewHistorical(view.ticket,c.profileId,base.snapshotText,1),/stale-history/);histories++;
}
assert.equal(histories,6);assert(restores>=6&&unrepresentable>=2);assert.equal(fixture.cases[0].expected.history.revisions.length,4);
const a=fixture.cases[0],b=fixture.cases[1],base=bases.get(a.profileId),e=a.history;
const editBody=fn=>{const body=JSON.parse(e.bodyText);fn(body);return {...e,bodyText:json(body)};};
const alter=(k,v)=>({...e,[k]:v});const duplicate=e.bodyText.trim().slice(0,-1)+',"profile":"'+a.profileId+'"}';
const bad=[
  [alter('status',304),'history-unavailable'],[alter('status',404),'history-unavailable'],[alter('method','PUT'),'invalid-history-route'],[alter('requestPath',e.requestPath+'&x=1'),'invalid-history-route'],[alter('responsePath',e.responsePath.replace('limit=3','limit=4')),'invalid-history-route'],[alter('redirected',true),'invalid-history-route'],[alter('cacheMode','force-cache'),'invalid-history-route'],[alter('contentType','text/plain'),'invalid-history-response'],[alter('cacheControl','public'),'invalid-history-response'],
  [editBody(x=>x.profile='ArliMode'),'invalid-history-response'],[editBody(x=>x.revisions=[]),'invalid-history-response'],[editBody(x=>x.revisions.push(normal(x.revisions[1]))),'invalid-history-response'],[editBody(x=>x.revisions[0].revision=a.expected.base.revision+1),'invalid-history-response'],[editBody(x=>x.revisions[1].revision=x.revisions[0].revision),'invalid-history-response'],[editBody(x=>x.revisions[1].revision=0),'invalid-history-response'],[editBody(x=>x.revisions[1].revision=9007199254740992),'invalid-json'],
  [editBody(x=>x.revisions[1].createdUtc='2026-02-30T00:00:00Z'),'invalid-history-response'],[editBody(x=>x.revisions[1].createdUtc='2026-12-26T15:00:00Z\n'),'invalid-history-response'],[editBody(x=>x.revisions[1].graphics.ProfileName='ArliMode'),'invalid-draft'],[editBody(x=>x.revisions[1].graphics.RefreshPolicy='PreserveCurrent'),'invalid-draft'],[editBody(x=>x.revisions[1].graphics.DisplayPolicy='PreserveCurrent'),'invalid-snapshot'],[editBody(x=>x.revisions[0].graphics.Settings.MSAASamples=8),'stale-history'],[editBody(x=>x.revisions[1].graphics=normal(x.revisions[0].graphics)),'invalid-history-response'],[editBody(x=>x.revisions[1].cfg='unexpected'),'invalid-history-response'],[alter('bodyText',duplicate),'duplicate-field'],[alter('bodyText',e.bodyText.replace(/("MSAASamples"\s*:\s*\d+)/,'$1.0')),'invalid-snapshot'],[{...e,extra:'x'},'invalid-history-response']
];
let refusals=0;for(const [envelope,why] of bad){const x=createGraphicsHistoryDraftReview(cat);await assert.rejects(x.inspect(a.profileId,base,json(envelope)),err=>err.message===why,why+' '+refusals);refusals++;}
const empty=createGraphicsHistoryDraftReview(cat);await assert.rejects(empty.inspect(fixture.emptyProfileId,bases.get(fixture.emptyProfileId),json(fixture.empty)),/invalid-history-response/);refusals++;
const r=createGraphicsHistoryDraftReview(cat);let v=await r.inspect(a.profileId,base,json(e));const historyRev=v.entries[1].revision;
const changed=JSON.parse(base);changed.cfg=changed.cfg.replace('"1.3"','"1.4"');
await assert.rejects(r.previewHistorical(v.ticket,a.profileId,json(changed),historyRev),/stale-base/);await assert.rejects(r.previewHistorical(v.ticket,a.profileId,base,historyRev),/stale-history/);
v=await r.inspect(a.profileId,base,json(e));const advanced=JSON.parse(base);advanced.revision++;
await assert.rejects(r.previewHistorical(v.ticket,a.profileId,json(advanced),historyRev),/stale-base/);
v=await r.inspect(a.profileId,base,json(e));const pending=r.previewHistorical(v.ticket,a.profileId,base,v.entries[1].revision),late=assert.rejects(pending,/stale-preview/);await r.previewHistorical(v.ticket,a.profileId,base,v.entries[2].revision);await late;
const old=r.inspect(a.profileId,base,json(e)),oldReject=assert.rejects(old,/stale-history/);const next=await r.inspect(b.profileId,bases.get(b.profileId),json(b.history));await oldReject;assert.equal(next.profileId,b.profileId);
assert.equal(typeof r.save,'undefined');assert.equal(typeof r.apply,'undefined');
console.log(`PASS: ${histories} actual current/history GET pairs, ${restores} exact historical previews, ${unrepresentable} refused optional-field deletions, ${typed} typed CS2+CFG preview sets, ${refusals} invalid read cases, stale/reload/close guards; no Save or Apply.`);
