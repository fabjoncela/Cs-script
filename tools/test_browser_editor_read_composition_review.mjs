// Combined source-only review of two independently pinned contracts, using actual
// disposable backend GET evidence. No production UI, network, Save or authority.
import {readFileSync,writeFileSync,mkdtempSync,unlinkSync,rmdirSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const EDITOR='ce3486fc36c6e1643e014c066341cb45bdc75545';
const READ='22f1474e7b605a00032b941dc3badd3fff2ae3ad';
const BACKEND='444b087fff698a17124ffcbd60d43efef8a08e9b';
assert.equal(process.argv.length,4,'expected exact editor and read checkout paths');
const editorCheckout=resolve(process.argv[2]),readCheckout=resolve(process.argv[3]);
const gitEnv=Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')));
const git=(root,args)=>execFileSync('git',['--no-replace-objects','-C',root,...args],{env:gitEnv,maxBuffer:1024*1024});
for(const [root,commit] of [[editorCheckout,EDITOR],[readCheckout,READ]])assert.equal(git(root,['rev-parse','HEAD']).toString().trim(),commit);
const filenames=['browser_strict_shared_draft_review.mjs','browser_edit_profile_draft_review.mjs','browser_public_bundle_read_review.mjs'];
const blob=(root,commit,file)=>git(root,['show',commit+':tools/'+file]);
const strict=blob(editorCheckout,EDITOR,filenames[0]);
assert(strict.equals(blob(readCheckout,READ,filenames[0])),'shared strict module bytes must match');
const owned=mkdtempSync(join(tmpdir(),'cafe-editor-composition-'));
const files=[strict,blob(editorCheckout,EDITOR,filenames[1]),blob(readCheckout,READ,filenames[2])];
const created=[];
try{
  for(let i=0;i<filenames.length;i++){
    const path=join(owned,filenames[i]);writeFileSync(path,files[i],{flag:'wx'});created.push(path);
  }
  const {bundleHashes,stageDraftReview,strictJson}=await import(pathToFileURL(created[0]).href);
  const {createEditProfileDraftReview}=await import(pathToFileURL(created[1]).href);
  const {projectPublicBundleReadReview}=await import(pathToFileURL(created[2]).href);
  const fixture=JSON.parse(readFileSync(0,'utf8'));
  assert.equal(fixture.backendSource,BACKEND);assert.equal(fixture.cases.length,6);
  const cat=fixture.catalogue, json=JSON.stringify, normal=v=>JSON.parse(json(v));

  // Test-only composition caller. Correlation object is not authorization. A
  // refused read closes the current draft; an old read must never close the new
  // selection. The actual future UI may render a bounded ReadRefused message.
  function composer(){
    const editor=createEditProfileDraftReview(cat);let active=null,phase='Closed';
    const requireCurrent=r=>{if(!r||r!==active)throw new Error('stale-composition');};
    return {
      begin(profileId){active=null;phase='Closed';const ticket=editor.beginLoad(profileId);active=Object.freeze({profileId,ticket});phase='Loading';return active;},
      close(){active=null;phase='Closed';editor.close();},
      state:()=>({phase,editor:editor.state()}),
      async complete(r,envelope){
        requireCurrent(r);if(phase!=='Loading')throw new Error('not-loading');phase='Reading';
        try{
          const read=await projectPublicBundleReadReview(cat,r.profileId,json(envelope));
          requireCurrent(r);const ready=await editor.acceptBundle(r.ticket,read.snapshotText);requireCurrent(r);
          phase='Ready';return ready;
        }catch(e){if(r===active){phase='ReadRefused';editor.close();}throw e;}
      },
      async stage(r,rows){requireCurrent(r);if(phase!=='Ready')throw new Error('not-ready');return editor.stageForm(r.ticket,json(rows));}
    };
  }
  function project(draft){
    const profile={},graphics={RefreshPolicy:draft.graphics.RefreshPolicy,ScalingMode:draft.graphics.ScalingMode};
    for(const k of [...Object.keys(cat.profileNumericRules),...cat.profileBooleanFields])profile[k]=draft.profile[k];
    for(const k of Object.keys(cat.graphicsRules))if(Object.hasOwn(draft.graphics.Settings,k))graphics[k]=draft.graphics.Settings[k];
    return {profile,graphics};
  }
  const rows=[{section:'profile',field:'PointerSpeed',value:'12'},{section:'graphics',field:'Width',value:'1280'},{section:'graphics',field:'Height',value:'960'},{section:'cfg',field:'Sensitivity',value:'1.75'}];
  const patch={profile:{PointerSpeed:12},graphics:{Settings:{Width:1280,Height:960}},cfg:{Sensitivity:'1.75'}};
  let ok=0;
  for(const c of fixture.cases){
    const ui=composer(),r=ui.begin(c.profileId);
    assert.equal(ui.state().phase,'Loading');await assert.rejects(ui.stage(r,rows),/not-ready/);
    const ready=await ui.complete(r,c.envelope);
    assert.equal(ready.profileId,c.profileId);assert.equal(ready.baseRevision,c.expected.revision);assert.deepEqual(normal(ready.fields),project(c.expected));
    await assert.rejects(ui.complete(r,c.envelope),/not-loading/);assert.equal(ui.state().phase,'Ready');
    const got=await ui.stage(r,rows),{createdUtc,...base}=c.expected,baseText=json(base);
    const hashes=await bundleHashes(strictJson(baseText));
    const expected=await stageDraftReview(cat,baseText,json({contractVersion:1,profileId:c.profileId,baseRevision:base.revision,baseHashes:hashes,patch}));
    assert.equal(got.reviewOnly,true);assert.equal(got.changed,expected.changed);assert.deepEqual(normal(got.fields),project(expected.draft));
    assert.equal(got.sensitivityPreview,'1.75');assert.equal(expected.draft.cfg,base.cfg.replace('"1.2"','"1.75"'));
    for(const key of ['cfg','snapshotText','draft','baseHashes','request','createdUtc','LaunchWebsiteUrl','CfgDownloadUrl','VoicePushToTalkKey'])assert(!Object.hasOwn(got,key)&&!Object.hasOwn(got.fields.profile,key));
    assert.equal(typeof ui.save,'undefined');assert.equal(typeof ui.apply,'undefined');ui.close();assert.equal(ui.state().editor.status,'Closed');ok++;
  }
  const a=fixture.cases[0],b=fixture.cases[1],ui=composer();
  const stale=ui.begin(a.profileId),stalePromise=ui.complete(stale,a.envelope),oldReject=assert.rejects(stalePromise,/stale-composition/);
  const now=ui.begin(b.profileId);await ui.complete(now,b.envelope);await oldReject;assert.equal(ui.state().editor.profileId,b.profileId);assert.equal(ui.state().phase,'Ready');
  await assert.rejects(ui.complete(stale,{...a.envelope,status:404}),/stale-composition/);assert.equal(ui.state().phase,'Ready');
  // A current refused response must clear the previous preview; no cached 304 or 404 base.
  const current=ui.begin(a.profileId);await assert.rejects(ui.complete(current,fixture.conditional),/read-unavailable/);assert.equal(ui.state().phase,'ReadRefused');assert.equal(ui.state().editor.status,'Closed');await assert.rejects(ui.stage(current,rows),/not-ready/);
  const missing=ui.begin(fixture.missingProfileId);await assert.rejects(ui.complete(missing,fixture.missing),/read-unavailable/);assert.equal(ui.state().editor.status,'Closed');
  const wrong=ui.begin(a.profileId);await assert.rejects(ui.complete(wrong,b.envelope),/invalid-read-route/);assert.equal(ui.state().phase,'ReadRefused');
  const r=ui.begin(a.profileId);await ui.complete(r,a.envelope);const olderBody=JSON.parse(a.envelope.bodyText);olderBody.revision--;
  const older={...a.envelope,bodyText:json(olderBody),revisionHeader:String(olderBody.revision),etag:'"'+a.profileId+'-'+olderBody.revision+'"'};
  const lower=ui.begin(a.profileId);await assert.rejects(ui.complete(lower,older),/stale-base/);assert.equal(ui.state().editor.status,'Closed');
  const conflictBody=JSON.parse(a.envelope.bodyText);conflictBody.profile.PointerSpeed=conflictBody.profile.PointerSpeed===11?12:11;
  const conflict=ui.begin(a.profileId);await assert.rejects(ui.complete(conflict,{...a.envelope,bodyText:json(conflictBody)}),/stale-base/);assert.equal(ui.state().editor.status,'Closed');
  const same=ui.begin(a.profileId);await ui.complete(same,a.envelope);assert.equal(ui.state().phase,'Ready');
  await ui.stage(same,rows);await assert.rejects(ui.stage(same,[{section:'profile',field:'LaunchWebsiteUrl',value:'https://forbidden.invalid/'}]),/unsupported-edit/);assert.equal(ui.state().editor.status,'DraftRefused');assert(!Object.hasOwn(ui.state().editor,'fields'));
  const closing=ui.begin(a.profileId),closePending=ui.complete(closing,a.envelope),closeReject=assert.rejects(closePending,/stale-composition/);ui.close();await closeReject;assert.equal(ui.state().editor.status,'Closed');
  console.log(`PASS: ${ok} actual disposable read-to-editor staged parity cases; current refusal, 304/404, wrong/stale selection, lower/conflicting revision, duplicate read, close and opaque authority guards.`);
}finally{
  for(const file of created)unlinkSync(file);
  rmdirSync(owned);
}
