import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {validateManifest,validateResult,preview,defaultContext} from '../lib/protocol.mjs';
const fixtures=JSON.parse(await readFile(new URL('./island-activity-fixtures.json',import.meta.url)));
for(const fixture of fixtures)test('island contract: '+fixture.name,()=>{
 const check=()=>{const manifest=validateManifest(fixture.manifest);return validateResult({view:fixture.view,state:{},effects:[]},manifest,null);};
 if(fixture.valid)check();else assert.throws(check);
});
test('page preparation cannot trigger notification authorization or another window route',()=>{
 const manifest=validateManifest(fixtures[0].manifest);
 for(const effect of [{type:'notification.authorize',value:''},{type:'surface.open',value:'workspace'}]){
  const script=`defineWidget({render(){return {title:'计时',value:'准备'}},onEvent(){return {effects:[${JSON.stringify(effect)}]}}});`;
  assert.throws(()=>preview({manifest,script},defaultContext(manifest),null,{id:'quick',value:'',origin:'navigation',source:'island'}),/user action/);
 }
});
