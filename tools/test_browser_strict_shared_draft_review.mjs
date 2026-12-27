// Node-only test harness. Browser module itself imports no Node/DOM/network API.
import {readFileSync} from "node:fs";
import assert from "node:assert/strict";
import {stageDraftReview,strictJson} from "./browser_strict_shared_draft_review.mjs";
const vectors=JSON.parse(readFileSync(0,"utf8"));
assert.equal(vectors.contractVersion,1);
assert.equal(vectors.backendSource,"5141f649bdf00789d9bf5d8ea76e31d2e6d6fd96");
let passed=0;
for(const c of vectors.cases){
  let observed;
  try{const value=await stageDraftReview(vectors.catalogue,c.snapshotJson,c.requestJson);
      observed={status:"accept", value:JSON.parse(JSON.stringify(value))};}
  catch(e){observed={status:"reject",reason:e.message};}
  assert.deepEqual(observed,c.expected,c.id);
  passed++;
}
for(const c of vectors.transportCases){
  let observed;
  try{strictJson(c.text);observed={status:"accept"};}catch(e){observed={status:"reject",reason:e.message};}
  assert.deepEqual(observed,c.expected,c.id);passed++;
}
// Decode-then-duplicate name, prototype key, exact integer lexeme.
assert.throws(()=>strictJson('{"x":1,"\\u0078":2}'),/duplicate-field/);
assert.equal(Object.getPrototypeOf(strictJson('{"__proto__":1}')),null);
const first=vectors.cases.find(c=>c.expected.status==="accept");
const req=JSON.parse(first.requestJson);
req.patch={cfg:{Sensitivity:"1\n"}};
await assert.rejects(stageDraftReview(vectors.catalogue,first.snapshotJson,JSON.stringify(req)),/invalid-draft/);
req.patch={};req.baseHashes.cfg+="\n";
await assert.rejects(stageDraftReview(vectors.catalogue,first.snapshotJson,JSON.stringify(req)),/invalid-request/);

console.log("PASS: "+passed+" exact shared typed draft/transport vectors, browser DOM-free review only; no Save authority.");
