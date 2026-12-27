// Source-only synthetic/shared parity fixture runner.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {crosshairPreviewReview,decodeCrosshairReview} from './browser_crosshair_preview_review.mjs';

const alphabet='ABCDEFGHJKLMNOPQRSTUVWXYZabcdefhijkmnopqrstuvwxyz23456789';
function encode(bytes,legacy){
    bytes=[...bytes];bytes[0]=bytes.slice(1).reduce((s,b)=>s+b,0)&255;
    let n=bytes.reduce((v,b)=>(v<<8n)|BigInt(b),0n),digits='';
    while(n){digits+=alphabet[Number(n%57n)];n/=57n;}
    digits=digits.padEnd(legacy?25:44,'A');
    assert.equal(digits.length,legacy?25:44,'fixture exceeds representable format');
    return legacy?'CSGO-'+digits.match(/.{5}/g).join('-'):'CS'+digits;
}
function legacy(version,values={}){
    const b=new Uint8Array(18);b[1]=version;
    for(const [i,value] of Object.entries(values))b[Number(i)]=value;
    return encode(b,true);
}
function current(values={}){
    const b=new Uint8Array(32);b[1]=1;b[2]=56;b[3]=4;b[4]=2;b[5]=255;b[8]=255;b[13]=1;b[16]=5;b[22]=90;
    for(const [i,value] of Object.entries(values))b[Number(i)]=value;
    return encode(b,false);
}
const basic='CSvbPubOq37zTGqtsPTP5QTrp5CB4xFXiKRLfzJsm49ZRe';
const quadrant='CShaXdKBo9S7q5HVUqoW2JvcJodRzmSaGBFN7TTUr6OVPH';
const legacy4='CSGO-v6fV6-wZ3a8-rj4qS-6rDsY-JcP6H';
const v1=legacy(1,{2:246,3:4,4:10,5:20,6:30,7:220,8:131,9:246,10:93,11:104,12:15,13:120,14:35});
const bits=12|(10<<7)|(4<<12)|(25<<16)|(2<<23);
const v3=legacy(3,{2:247,3:40,4:50,5:60,6:200,7:6,8:8,9:70,10:bits&255,11:(bits>>>8)&255,12:(bits>>>16)&255,13:(bits>>>24)&255,14:192,15:3});
const cases=[
    ['current-static',basic],['current-quadrant',quadrant],['legacy-v4',legacy4],['legacy-v1-fractional',v1],['legacy-v3',v3],
    ['surrounding-ascii-whitespace',' \t'+basic+'\r\n'],['native-whitespace-nel','\u0085'+basic+'\u0085'],['invalid-leading-bom','\uFEFF'+basic],['legacy-prefix-case','csgo'+legacy4.slice(4)],
    ['current-signed-negative-gap-clamped',current({14:0,15:128})],['current-positive-gap-clamped',current({14:255,15:127})],
    ['current-style-thickness-outline-cap',current({4:255,13:255})],['current-source-height-min-clamp',current({2:1,3:0})],
    ['current-zero-height',current({2:0,3:0})],['current-preview-unavailable-height',current({2:255,3:255})],
    ['current-unsigned-bits-and-ratios',current({18:255,19:255,20:255,21:255,22:255})],
    ['current-unsupported-version',current({1:2})],['legacy-unsupported-version',legacy(2)],
    ['legacy-missing-source-unavailable',legacy(4,{2:4,7:3,8:4,12:128})],
    ['bad-checksum',basic.slice(0,-1)+'A'],['invalid-shape','not-a-share-code'],
    ['invalid-character','CSGO-0AAAA-AAAAA-AAAAA-AAAAA-AAAAA'],['current-overflow','CS'+'9'.repeat(44)],
    ['legacy-overflow','CSGO-'+Array(5).fill('99999').join('-')],['truncated',basic.slice(0,-1)]
].map(([id,code])=>({id,code}));
function observe(c){
    try{return {id:c.id,status:'accept',value:crosshairPreviewReview(c.code)};}
    catch(e){return {id:c.id,status:'reject',reason:e.message};}
}
const expected=cases.map(observe);
const byId=Object.fromEntries(expected.map(c=>[c.id,c]));
const b=byId['current-static'].value;
assert.equal(b.decoded.Format,'cs2-v1');
assert.equal(b.decoded.Values.cl_crosshair_length,'5');
assert.equal(b.decoded.Values.cl_crosshaircolor_r,'255');
assert.equal(b.preview.status,'ready');
assert.deepEqual(b.preview.model.Color,[255,0,0,255]);
assert.equal(byId['current-quadrant'].value.preview.model.Style,9);
assert.equal(byId['current-quadrant'].value.preview.model.QuadrantSize,0.15);
assert.equal(byId['legacy-v4'].value.decoded.Values.cl_crosshair_gap,'3');
assert.equal(byId['legacy-v1-fractional'].value.preview.model.Length,3.5);
assert.equal(byId['legacy-v1-fractional'].value.preview.model.Gap,-1);
assert.equal(byId['legacy-v3'].value.decoded.Values.cl_crosshair_screen_height,'960');
assert.equal(byId['current-signed-negative-gap-clamped'].value.preview.model.Gap,-3840);
assert.equal(byId['current-positive-gap-clamped'].value.preview.model.Gap,3840);
assert.equal(byId['current-style-thickness-outline-cap'].value.preview.model.Style,9);
assert.equal(byId['current-style-thickness-outline-cap'].value.preview.model.Thickness,32);
assert.equal(byId['current-source-height-min-clamp'].value.preview.model.SourceHeight,240);
assert.equal(byId['current-preview-unavailable-height'].value.preview.status,'unavailable');
assert.equal(byId['legacy-missing-source-unavailable'].value.preview.status,'unavailable');
for(const id of ['current-zero-height','current-unsupported-version','legacy-unsupported-version','bad-checksum','invalid-shape','invalid-character','current-overflow','legacy-overflow','truncated','invalid-leading-bom'])assert.equal(byId[id].status,'reject',id);
assert.throws(()=>decodeCrosshairReview(' '.repeat(129)+basic),/Enter/);
assert.throws(()=>decodeCrosshairReview({toString:()=>basic}),/Enter/);
assert.equal(Object.keys(b).sort().join(','),'decoded,preview,reviewOnly');
assert.equal(b.reviewOnly,true);
if(process.argv[2]==='--emit'){
    console.log(JSON.stringify({schema:1,cases}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
}else if(process.argv[2]==='--native'){
    const actual=JSON.parse(readFileSync(process.argv[3],'utf8').replace(/^\uFEFF/,''));
    assert(Array.isArray(actual));
    assert.deepEqual(actual.map(c=>c.id),cases.map(c=>c.id));
    for(let i=0;i<actual.length;i++)assert.deepEqual(actual[i],expected[i],cases[i].id);
    console.log('PASS: '+cases.length+' identical-input actual native Windows / pure browser decoded values, approximate models, warnings and refusals.');
}else{
    assert.equal(process.argv.length,2,'unexpected arguments');
    console.log('PASS: '+cases.length+' browser review synthetic vectors; native parity remains required.');
}
