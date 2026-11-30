import test from 'node:test';
import assert from 'node:assert/strict';
import {validateManifest,validateResult,validateSurface} from '../lib/contract.mjs';
const manifest=()=>validateManifest({id:'com.example.files',name:'Files',version:'1.0.0',author:'Example',description:'Scoped file browser',license:'MIT',symbol:'folder',apiVersion:12,sizes:['wide'],refreshSeconds:30,
  permissions:{fileAccess:true,fileManagement:true,filePermanentDelete:true,notifications:true,processControl:true},presentation:{card:'standard',workspace:'app',islandActivity:true},subscriptions:['files']});
const result=effects=>({view:{title:'Files',value:'Ready'},state:{},effects});
test('file queries accept typed search without authorizing mutations',()=>{
  const m=manifest(),event={id:'search',value:'cache',origin:'input'};
  assert.doesNotThrow(()=>validateResult(result([{type:'files.query',value:'{"query":"cache"}'}]),m,null,event));
  assert.throws(()=>validateResult(result([{type:'files.apply',value:'{"ids":["a"]}'}]),m,null,event));
  assert.throws(()=>validateResult(result([{type:'files.authorize',value:'{}'}]),m,null,event));
});
test('batch removal and notification permissions are independently gated',()=>{
  const m=manifest();m.permissions.filePermanentDelete=false;
  assert.throws(()=>validateResult(result([{type:'files.apply',value:JSON.stringify({plan:[{id:'file_a',mode:'remove'}]})}]),m,'apply'));
  assert.doesNotThrow(()=>validateResult(result([{type:'files.apply',value:JSON.stringify({plan:[{id:'file_a',mode:'trash'}]})}]),m,'apply'));
  m.permissions.notifications=false;
  assert.throws(()=>validateResult(result([{type:'files.scan',value:'{"notify":true}'}]),m,'scan'));
  m.permissions.processControl=false;
  assert.throws(()=>validateResult(result([{type:'files.terminate',value:'{"pid":123}'}]),m,'terminate'));
});
test('progress is a non-timer activity with an explicit stop action',()=>{
  const m=manifest(),r=result([]);r.view.actions=[{id:'cancel',title:'Stop'}];
  r.view.activity={id:'file_job',runId:'job_1',template:'progress',state:'running',title:'Scanning',value:'128 files',progress:.25,open:{container:'workspace'},actions:[{id:'cancel',label:'Stop',symbol:'stop.fill',placement:'inline'}]};
  assert.doesNotThrow(()=>validateResult(r,m,null));
  const old=structuredClone(m);old.apiVersion=11;assert.throws(()=>validateResult(r,old,null));
  r.view.activity.clock={durationSeconds:60};assert.throws(()=>validateResult(r,m,null));
});
test('virtualized lists and paired readings require API12',()=>{
  const rows={id:'rows',kind:'checklist',label:'Files',event:'toggle',secondaryEvent:'detail',items:[{id:'file_a',title:'A',disabled:true,group:'Read only',badge:'Protected'}]};
  assert.doesNotThrow(()=>validateSurface(rows,12));assert.throws(()=>validateSurface(rows,11));
  const m=manifest(),r=result([]);r.view.readings=[{label:'Available',value:'10 GB'},{label:'Candidates',value:'2 GB'}];
  assert.doesNotThrow(()=>validateResult(r,m,null));m.apiVersion=11;assert.throws(()=>validateResult(r,m,null));
});
