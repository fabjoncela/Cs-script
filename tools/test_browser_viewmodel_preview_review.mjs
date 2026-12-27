import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {viewmodelPreviewReview} from './browser_viewmodel_preview_review.mjs';
const cases=[
 ['custom-fov','viewmodel_fov 68'],
 ['bounds','viewmodel_fov 60;viewmodel_offset_x 2.5;viewmodel_offset_y -2;viewmodel_offset_z 2'],
 ['lexical-number','viewmodel_fov 060.0;viewmodel_offset_x -0'],
 ['out-of-range-fov','viewmodel_fov 59.9'],
 ['out-of-range-x','viewmodel_offset_x 2.5001'],
 ['out-of-range-y','viewmodel_offset_y 2.001'],
 ['out-of-range-z','viewmodel_offset_z -2.1'],
 ['explicit-custom','viewmodel_presetpos 0; viewmodel_fov 65'],
 ['builtin-preset-one','viewmodel_presetpos 1'],
 ['builtin-preset-two','viewmodel_presetpos 2;cl_prefer_lefthanded true'],
 ['builtin-custom-conflict','viewmodel_presetpos 2;viewmodel_offset_x 1'],
 ['duplicate-convar-last-wins','viewmodel_fov 63;viewmodel_fov 64'],
 ['duplicate-preset-last-wins','viewmodel_presetpos 2;viewmodel_presetpos 0;viewmodel_fov 65'],
 ['bind-only','bind "mouse4" "switchhands"'],
 ['bind-unquoted','bind V switchhands'],
 ['bind-duplicate','bind v switchhands; bind V switchhands'],
 ['bind-refusal-before-convar','viewmodel_fov 59; bind v switchhands; bind V switchhands'],
 ['bind-invalid-action','bind v "exec unrelated"'],
 ['bind-invalid-key','bind "a-b" switchhands'],
 ['bind-too-long-key','bind '+ 'a'.repeat(25)+' switchhands'],
 ['handed-false','cl_prefer_lefthanded 0'],
 ['handed-true','cl_prefer_lefthanded TRUE'],
 ['mixed-lines','VIEWMODEL_FOV 67\r\nviewmodel_offset_z -1.5; BIND MOUSE5 SWITCHHANDS'],
 ['nel-whitespace','viewmodel_fov\u008565'],
 ['bom-invalid','\uFEFFviewmodel_fov 65'],
 ['scientific-refused','viewmodel_fov 6.5e1'],
 ['plus-refused','viewmodel_fov +65'],
 ['comma-refused','viewmodel_offset_x 1,5'],
 ['integer-overflow','viewmodel_fov '+'9'.repeat(380)],
 ['unknown-command','exec fake.cfg'],
 ['invalid-preset','viewmodel_presetpos 3'],
 ['invalid-handed','cl_prefer_lefthanded 2'],
 ['empty-whitespace',' \r\n ;\t'],
 ['too-long',' '.repeat(4097)]
].map(([id,text])=>({id,text}));
function observe(c){try{return {id:c.id,status:'accept',value:viewmodelPreviewReview(c.text)}}catch(e){return {id:c.id,status:'reject',reason:e.message}}}
const expected=cases.map(observe),get=id=>expected.find(x=>x.id===id);
assert.deepEqual(get('custom-fov').value,{reviewOnly:true,convars:{viewmodel_fov:{kind:'set',value:'68'},viewmodel_presetpos:{kind:'set',value:'0'}},binds:{}});
assert.deepEqual(get('builtin-preset-one').value.convars,{viewmodel_presetpos:{kind:'set',value:'1'},viewmodel_fov:{kind:'restore-default'},viewmodel_offset_x:{kind:'restore-default'},viewmodel_offset_y:{kind:'restore-default'},viewmodel_offset_z:{kind:'restore-default'}});
assert.equal(get('duplicate-convar-last-wins').value.convars.viewmodel_fov.value,'64');
assert.deepEqual(get('bind-only').value.binds,{MOUSE4:{action:'switchhands'}});
assert.equal(get('lexical-number').value.convars.viewmodel_fov.value,'060.0');
assert.equal(get('lexical-number').value.convars.viewmodel_offset_x.value,'-0');
assert.equal(get('handed-true').value.convars.cl_prefer_lefthanded.value,'true');
assert.equal(get('handed-false').value.convars.cl_prefer_lefthanded.value,'false');
for(const [id,reason] of [['out-of-range-fov','out-of-range'],['out-of-range-x','out-of-range'],['out-of-range-y','out-of-range'],['out-of-range-z','out-of-range'],['builtin-custom-conflict','preset-conflict'],['bind-duplicate','duplicate-bind'],['bind-refusal-before-convar','duplicate-bind'],['bind-invalid-action','unsupported-command'],['bind-invalid-key','unsupported-command'],['bind-too-long-key','unsupported-command'],['bom-invalid','unsupported-command'],['scientific-refused','unsupported-command'],['plus-refused','unsupported-command'],['comma-refused','unsupported-command'],['integer-overflow','invalid-number'],['unknown-command','unsupported-command'],['invalid-preset','unsupported-command'],['invalid-handed','unsupported-command'],['empty-whitespace','empty'],['too-long','too-long']])assert.deepEqual(get(id),{id,status:'reject',reason});
assert.throws(()=>viewmodelPreviewReview({toString:()=> 'viewmodel_fov 65'}),/invalid-input/);
assert.throws(()=>viewmodelPreviewReview('credential-looking fixture never echoed'),/^Error: unsupported-command$/);
if(process.argv[2]==='--emit')console.log(JSON.stringify({schema:1,cases}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
else if(process.argv[2]==='--native'){
 const actual=JSON.parse(readFileSync(process.argv[3],'utf8').replace(/^\uFEFF/,''));
 assert.deepEqual(actual.map(c=>c.id),cases.map(c=>c.id));
 for(let i=0;i<actual.length;i++)assert.deepEqual(actual[i],expected[i],cases[i].id);
 console.log('PASS: '+cases.length+' actual native/browser viewmodel typed preview or fixed refusal vectors.');
}else{assert.equal(process.argv.length,2);console.log('PASS: '+cases.length+' synthetic browser review vectors; native parity remains required.');}
