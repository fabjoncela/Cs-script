import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {projectPublicBundleReadReview} from './browser_public_bundle_read_review.mjs';
import {strictJson,bundleHashes,stageDraftReview} from './browser_strict_shared_draft_review.mjs';
const fixture=JSON.parse(readFileSync(0,'utf8'));
assert.equal(fixture.backendSource,'444b087fff698a17124ffcbd60d43efef8a08e9b');
const cat=fixture.catalogue, json=JSON.stringify;
assert.equal(fixture.cases.length,6);
let ok=0,refused=0;
for(const c of fixture.cases){
  const got=await projectPublicBundleReadReview(cat,c.profileId,json(c.envelope));
  assert.equal(got.status,'SnapshotProjected');assert.equal(got.reviewOnly,true);assert.equal(got.profileId,c.profileId);
  assert.equal(got.revision,c.expected.revision);assert.equal(got.createdUtc,c.expected.createdUtc);
  const {createdUtc,...snapshot}=c.expected;
  assert.deepEqual(JSON.parse(got.snapshotText),snapshot);
  const hashes=await bundleHashes(strictJson(got.snapshotText));
  const preview=await stageDraftReview(cat,got.snapshotText,json({contractVersion:1,profileId:c.profileId,baseRevision:got.revision,baseHashes:hashes,patch:{cfg:{Sensitivity:'1.75'}}}));
  assert.equal(preview.changed,true);
  assert.equal(preview.draft.cfg,snapshot.cfg.replace('"1.2"','"1.75"'));
  assert.deepEqual(JSON.parse(json(preview.draft.profile)),snapshot.profile);
  assert.deepEqual(JSON.parse(json(preview.draft.graphics)),snapshot.graphics);
  ok++;
}
const c=fixture.cases[0],e=c.envelope,name=c.profileId;
const mutateBody=edit=>{const body=JSON.parse(e.bodyText);edit(body);return {...e,bodyText:json(body)};};
const alter=(key,value)=>({...e,[key]:value});
const duplicate=e.bodyText.trim().slice(0,-1)+',"revision":'+c.expected.revision+'}';
assert.notEqual(e.bodyText.replace(/("LogitechDPI"\s*:\s*\d+)/,'$1.0'),e.bodyText);
const tests=[
  [fixture.conditional,name,'read-unavailable'],
  [fixture.missing,fixture.missingProfileId,'read-unavailable'],
  [alter('status',206),name,'read-unavailable'],
  [alter('status','200'),name,'read-unavailable'],
  [alter('method','PUT'),name,'invalid-read-route'],
  [alter('requestPath',e.requestPath+'?cache=1'),name,'invalid-read-route'],
  [alter('responsePath',e.responsePath+'/'),name,'invalid-read-route'],
  [alter('redirected',true),name,'invalid-read-route'],
  [alter('cacheMode','force-cache'),name,'invalid-read-route'],
  [alter('contentType','text/html'),name,'invalid-read-response'],
  [alter('cacheControl','public, max-age=600'),name,'invalid-read-response'],
  [alter('revisionHeader','0'+e.revisionHeader),name,'stale-read-response'],
  [alter('revisionHeader','999'),name,'stale-read-response'],
  [alter('etag','W/'+e.etag),name,'stale-read-response'],
  [alter('etag','"Other-'+e.revisionHeader+'"'),name,'stale-read-response'],
  [mutateBody(b=>{b.createdUtc='2026-02-30T12:00:00Z';}),name,'invalid-read-response'],
  [mutateBody(b=>{b.createdUtc='2026-12-26T15:00:00.123456Z\n';}),name,'invalid-read-response'],
  [mutateBody(b=>{b.createdUtc='2026-12-26T15:00:00+00:00';}),name,'invalid-read-response'],
  [mutateBody(b=>{delete b.createdUtc;}),name,'invalid-read-response'],
  [mutateBody(b=>{b.extra='unexpected';}),name,'invalid-read-response'],
  [alter('bodyText',duplicate),name,'duplicate-field'],
  [alter('bodyText',e.bodyText.replace(/("LogitechDPI"\s*:\s*\d+)/,'$1.0')),name,'invalid-snapshot'],
  [mutateBody(b=>{b.profile.ProfileName='ArliMode';}),name,'invalid-draft'],
  [mutateBody(b=>{b.cfg+='sensitivity 2\r\n';}),name,'invalid-draft'],
  [mutateBody(b=>{b.graphics.Settings.RefreshHz='360';}),name,'invalid-draft'],
  [mutateBody(b=>{b.revision=0;}),name,'invalid-read-response'],
  [{...e,extra:'unexpected'},name,'invalid-read-response'],
  [e,'NotPublished','invalid-profile'],
];
for(const [value,profileId,reason] of tests){
  await assert.rejects(projectPublicBundleReadReview(cat,profileId,json(value)),err=>err.message===reason,reason+' case '+refused);refused++;
}
console.log(`PASS: ${ok} actual disposable backend bundle GETs projected exactly; ${refused} refusal cases (including actual 304/404), no Save or authority.`);
